/// The executors of `:skill-repos`, `:skill-workspaces` and
/// `:skill-setup-workspace` (build_tom 04_wst1): each runs over the whole
/// tree without the traversal and answers what its script answered, on the
/// same streams, with the same exit codes.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'misc/misc_commands.dart'
    show
        skillSetupRequestOf,
        skillSetupWorkspaceRun,
        skillWorkspacesIsSkillLine,
        skillWorkspacesRequestOf,
        skillWorkspacesRun;
import 'skill_fleet.dart';
import 'skill_repos.dart';
import 'skill_workspaces.dart';

ToolResult _exit(int code, String what) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(what, exitCode: code);

Future<ItemResult> _noTraversal(CommandContext context, String command) async =>
    ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':$command runs over the whole tree, without the traversal',
    );

String? _str(Object? v) => v == null || v == '' || v == false ? null : '$v';

/// `buildkit :skill-repos`.
class SkillReposExecutor extends CommandExecutor {
  SkillReposExecutor({this.out, this.err});
  final StringSink? out;
  final StringSink? err;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'skill-repos');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final o = out ?? stdout;
    final e = err ?? stderr;
    final opts = args.optionsFor('skill-repos');
    final query = _str(opts['query']);
    final branchOf = _str(opts['branch-of']);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final manifest = args.manifest != null
        ? p.normalize(p.absolute(args.manifest!))
        : null;

    if (query != null || branchOf != null) {
      final file =
          manifest ??
          (() {
            final root = skillFindReposRoot(start);
            return root == null ? null : p.join(root, kReposManifestFile);
          })();
      if (file == null) {
        e.writeln(
          'skill-repos: no repos.yaml at or above $start (give --manifest)',
        );
        return _exit(2, 'no repos.yaml');
      }
      final kinds = _str(
        opts['kind'],
      )?.split(',').where((k) => k.isNotEmpty).toList();
      if (query != null && !skillReposQueries.contains(query)) {
        e.writeln(
          'skill-repos: no query $query (${skillReposQueries.join(', ')})',
        );
        return _exit(2, 'usage');
      }
      if (kinds != null && kinds.any((k) => !skillReposKinds.contains(k))) {
        e.writeln('skill-repos: --kind takes ${skillReposKinds.join(', ')}');
        return _exit(2, 'usage');
      }
      final q = SkillReposQuery(
        manifestFile: file,
        root: args.root != null && manifest != null ? start : null,
        host: _str(opts['host']) ?? '',
        kinds: kinds,
        allHosts: opts['all-hosts'] == true,
        allWorkspaces: opts['all-workspaces'] == true,
        withWorkspace: opts['with-workspace'] == true,
      );
      try {
        if (branchOf != null) {
          return _branchOf(q, branchOf, o);
        }
        final lines = q.run(query!);
        for (final l in lines) {
          o.writeln(l);
        }
        return const ToolResult.success();
      } on ReposManifestException catch (x) {
        for (final problem in x.problems) {
          e.writeln('skill-repos: $problem');
        }
        return _exit(3, 'repos.yaml is not valid');
      } on FileSystemException catch (x) {
        e.writeln('skill-repos: $file cannot be read: ${x.message}');
        return _exit(3, 'repos.yaml cannot be read');
      }
    }

    // tom_repos: --check (default), --apply, --split [--apply]. The root:
    // `--root` (the skill's option), `-R`, else the Tom root the folder
    // started in lies in — the skill checks the root that holds
    // `.claude/skills` from any folder (tom_repos.sh) — else the nearest
    // repos.yaml (tom_repos.py run on its own).
    final givenRoot = _str(opts['root']);
    final root = givenRoot != null
        ? p.normalize(p.absolute(givenRoot))
        : args.root != null
        ? start
        : findTomRootMarker(start) ?? skillFindReposRoot(start);
    if (root == null) {
      e.writeln('tom_repos: no repos.yaml found (give --root)');
      return _exit(2, 'no repos.yaml');
    }
    final file = manifest ?? p.join(root, kReposManifestFile);
    if (!File(file).existsSync()) {
      e.writeln('tom_repos: no manifest at $file');
      return _exit(2, 'no manifest');
    }
    final apply = opts['apply'] == true;
    if (opts['split'] == true) {
      final code = skillReposSplit(root, file, apply: apply, out: o, err: e);
      return _exit(code, 'tom_repos --split');
    }
    final code = SkillReposCheck(
      root: root,
      manifestFile: file,
      host: _str(opts['host']),
      out: o,
      err: e,
    ).run(apply: apply);
    return _exit(code, 'tom_repos');
  }

  /// The skills' `tom_repo_branch`: the branch an entry follows, by its
  /// relative or absolute path; exit 1 for an upstream (it has a pin) and a
  /// path that is no entry.
  ToolResult _branchOf(SkillReposQuery q, String path, StringSink o) {
    final rows = q.run('entries');
    final root = q.root ?? p.dirname(p.absolute(q.manifestFile));
    final rel = p.isAbsolute(path)
        ? p
              .relative(p.normalize(path), from: p.normalize(root))
              .replaceAll(r'\', '/')
        : path;
    for (final row in rows) {
      final f = row.split('\t');
      if (f[1] != rel) continue;
      if (f[3] == '-') return _exit(1, '$rel has no branch');
      o.writeln(f[3]);
      return const ToolResult.success();
    }
    return _exit(1, '$rel is no entry');
  }
}

/// `buildkit :skill-workspaces`.
class SkillWorkspacesExecutor extends CommandExecutor {
  SkillWorkspacesExecutor({this.out, this.err});
  final StringSink? out;
  final StringSink? err;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'skill-workspaces');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final o = out ?? stdout;
    final e = err ?? stderr;
    final opts = args.optionsFor('skill-workspaces');
    // The skill's command line (`--list`, `--add`, a positional, or nothing):
    // tom_workspaces.sh as it is, its entry point
    // `exec buildkit :skill-workspaces "$@"` (build_tom 04_wst2).
    final skillLine = skillWorkspacesRequestOf(args);
    if (skillWorkspacesIsSkillLine(skillLine)) {
      return skillWorkspacesRun(args, skillLine, out: o, err: e);
    }
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = args.root != null ? start : skillFindReposRoot(start);
    if (root == null) {
      e.writeln(
        'tom_workspaces: no repos.yaml at or above $start (give --root)',
      );
      return _exit(2, 'no repos.yaml');
    }
    final ws = SkillWorkspaces(root, out: o, err: e);
    try {
      final register = _str(opts['register']);
      final remove = _str(opts['remove']);
      final resolve = _str(opts['resolve']);
      if ([register, remove, resolve].whereType<String>().length > 1) {
        e.writeln(
          'tom_workspaces: give one of --register, --remove, --resolve',
        );
        return _exit(2, 'usage');
      }
      if (register != null) {
        final url = _str(opts['url']);
        if (url == null) {
          e.writeln('tom_workspaces: --register needs --url');
          return _exit(2, 'usage');
        }
        final code = ws.register(
          register,
          url,
          description: _str(opts['description']),
          branch: _str(opts['branch']) ?? 'main',
          dryRun: args.dryRun,
        );
        return _exit(code, 'tom_workspaces --register');
      }
      if (remove != null) {
        final code = ws.remove(
          remove,
          yesDelete: opts['yes-delete'] is String
              ? opts['yes-delete'] as String
              : null,
          dryRun: args.dryRun,
        );
        return _exit(code, 'tom_workspaces --remove');
      }
      if (resolve != null) {
        o.writeln(ws.resolve(ws.view(), resolve).path);
        return const ToolResult.success();
      }
      final code = ws.list(
        json: opts['json'] == true,
        host: _str(opts['host']) ?? '',
      );
      return _exit(code, 'tom_workspaces');
    } on SkillWorkspacesRefused catch (x) {
      e.writeln(x.message);
      return _exit(x.exitCode, x.message);
    }
  }
}

/// `buildkit :skill-setup-workspace`.
class SkillSetupWorkspaceExecutor extends CommandExecutor {
  SkillSetupWorkspaceExecutor({this.out, this.err, this.hostname});
  final StringSink? out;
  final StringSink? err;

  /// The host name to match (tests); default this machine's.
  final String? hostname;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'skill-setup-workspace');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final o = out ?? stdout;
    final e = err ?? stderr;
    // Every mode but `--query` is tom_setup_workspace.sh as it is, its entry
    // point `exec buildkit :skill-setup-workspace "$@"` (build_tom 04_wst2).
    final skillLine = skillSetupRequestOf(args);
    if (skillLine != null) {
      return skillSetupWorkspaceRun(
        args,
        skillLine,
        out: o,
        err: e,
        hostname: hostname,
      );
    }
    final opts = args.optionsFor('skill-setup-workspace');
    final root = p.normalize(
      p.absolute(
        args.root ??
            (() {
              final found = findTomRootMarker(Directory.current.path);
              return found ?? Directory.current.path;
            })(),
      ),
    );
    final write = _str(opts['write']);
    final query = _str(opts['query']);
    if ((write == null) == (query == null)) {
      e.writeln(
        'skill-setup-workspace: give --query machine|hosts|driver|check|'
        'private-re, or --write <json>',
      );
      return _exit(2, 'usage');
    }
    try {
      if (write != null) {
        final Map<String, Object?> data;
        try {
          data = fleetFromJson(write);
        } on FormatException catch (x) {
          e.writeln('skill-setup-workspace: --write: ${x.message}');
          return _exit(2, 'usage');
        }
        final problems = [
          for (final q in fleetFindings(root, data, hostname: hostname))
            if (!q.contains('matches no `hostnames`')) q,
        ];
        if (problems.isNotEmpty) {
          e.writeln(problems.join('\n'));
          return _exit(3, 'the setup is not valid');
        }
        o.writeln(fleetWrite(root, data));
        return const ToolResult.success();
      }
      final data = fleetLoad(root);
      switch (query) {
        case 'machine':
          o.writeln(fleetMachine(root, data: data, hostname: hostname));
        case 'hosts':
          for (final r in fleetRows(data)) {
            o.writeln(r.join('\t'));
          }
        case 'driver':
          final driver = _str(data['driver']);
          if (driver == null) {
            throw FleetSetupMissing(
              '${fleetSetupPath(root)} names no `driver` - $fleetSetupHint',
            );
          }
          o.writeln(driver);
        case 'private-re':
          o.writeln(fleetPrivateRe(data));
        case 'check':
          final found = fleetFindings(root, data, hostname: hostname);
          for (final line in found) {
            o.writeln(line);
          }
          return _exit(found.isEmpty ? 0 : 3, 'the setup has findings');
        default:
          e.writeln(
            'skill-setup-workspace: no query $query (machine, hosts, driver, '
            'check, private-re)',
          );
          return _exit(2, 'usage');
      }
    } on FleetSetupMissing catch (x) {
      e.writeln(x.message);
      return _exit(3, x.message);
    }
    return const ToolResult.success();
  }
}

/// The Tom root at or above [start]: the nearest folder holding
/// `.tom/tom_root.yaml`, or null.
String? findTomRootMarker(String start) {
  var dir = p.normalize(p.absolute(start));
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}
