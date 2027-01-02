/// `buildkit :skill-repos` (build_tom 04_wst1): the fleet skills' reads and
/// checks of `repos.yaml`, ported from `.claude/skills/_lib/repos.py` (the
/// queries the shell library `repos_lib.sh` asks) and `tom_repos.py` (the
/// skill tom_repos: `--check`, `--apply`, `--split`). Each answers on stdout
/// what the script printed, byte for byte, so a skill calls it in place of
/// the script.
///
/// The view is composed (repos.yaml version 2): the root's file and the file
/// of every workspace cloned here, each path prefixed with its workspace's
/// (tom_build_base `ReposManifest.read`). A workspace that is not cloned is
/// only its own entry; nothing below it is in the view.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/commands.dart'
    show blockWritten, wssetupBlockBegin, wssetupBlockEnd;
import 'skill_fleet.dart';

/// The queries of `repos.py`.
const skillReposQueries = [
  'entries',
  'links',
  'unknown',
  'validate',
  'workspaces',
  'ai-rows',
  'binaries',
  'root-branch',
  'root-url',
  'ai-url',
  'ai-plain',
  'binaries-url',
];

/// The entry kinds `--kind` takes.
const skillReposKinds = [
  'code',
  'fork',
  'ai',
  'binaries',
  'upstream',
  'workspace',
];

/// A field as the rows write it: `-` for none.
String _val(Object? v) => v == null || v == '' ? '-' : '$v';

/// Whether [e] is for [host]: an entry without `hosts:` is for every host,
/// and without a host nothing is left out.
bool skillForHost(RepoEntry e, String host) =>
    e.hosts == null || host.isEmpty || e.hosts!.contains(host);

/// Whether [kind] is one of [kinds]: `code` takes a workspace too.
bool _kindIn(RepoKind kind, List<String> kinds) =>
    kinds.contains(kind.name) ||
    (kind == RepoKind.workspace && kinds.contains('code'));

/// The `_ai` clone (tom_agent_state): the `kind: ai` entry whose folder is
/// named `_ai`.
bool _isAgentState(RepoEntry e) =>
    e.kind == RepoKind.ai && e.path.split('/').last == '_ai';

int _depth(String rel) => '/'.allMatches(rel).length;

int _deepestFirst(RepoEntry a, RepoEntry b) {
  final d = _depth(b.path).compareTo(_depth(a.path));
  return d != 0 ? d : a.path.compareTo(b.path);
}

/// The answer of one query (`repos.py <repos.yaml> [options] <query>`).
class SkillReposQuery {
  SkillReposQuery({
    required this.manifestFile,
    this.root,
    this.host = '',
    this.kinds,
    this.allHosts = false,
    this.allWorkspaces = false,
    this.withWorkspace = false,
  });

  /// The root's `repos.yaml`.
  final String manifestFile;

  /// The tree's root (default: the folder of [manifestFile]).
  final String? root;
  final String host;
  final List<String>? kinds;
  final bool allHosts;
  final bool allWorkspaces;
  final bool withWorkspace;

  String get _root {
    final r = root ?? p.dirname(p.absolute(manifestFile));
    final n = p.normalize(p.absolute(r));
    return n.length > 1 && n.endsWith('/') ? n.substring(0, n.length - 1) : n;
  }

  /// The lines of [query]; throws [ReposManifestException] for an invalid
  /// view and [FileSystemException] for an unreadable file.
  List<String> run(String query) {
    final root = _root;
    final view = ReposManifest.read(manifestFile, root: root);
    String join(String rel) => root == '/' ? '/$rel' : '$root/$rel';
    final present = view.presentEntries;
    switch (query) {
      case 'entries':
        final pool = allWorkspaces ? view.entries : present;
        final mine = [
          for (final e in pool)
            if ((allHosts || skillForHost(e, host)) &&
                (kinds == null || kinds!.isEmpty || _kindIn(e.kind, kinds!)))
              e,
        ]..sort(_deepestFirst);
        return [
          for (final e in mine)
            [
              join(e.path),
              e.path,
              e.kind.name,
              _val(e.branch),
              _val(e.pin),
              e.url,
              if (withWorkspace) e.workspace.isEmpty ? '.' : e.workspace,
            ].join('\t'),
        ];
      case 'workspaces':
        final ws = [
          for (final e in view.entries)
            if (e.kind == RepoKind.workspace) e,
        ]..sort(_deepestFirst);
        return [
          for (final e in ws)
            [
              join(e.path),
              e.path,
              e.present ? 'present' : 'absent',
              _val(e.branch),
              e.url,
              e.workspace.isEmpty ? '.' : e.workspace,
            ].join('\t'),
        ];
      case 'links':
        return [
          for (final l in view.links) '${join(l.path)}\t${l.path}\t${l.target}',
        ];
      case 'unknown':
        return skillUnknownNestedRepos(
          root,
          known: {for (final e in view.entries) e.path},
          unmanaged: view.unmanaged.toSet(),
          aiPaths: [
            for (final e in present)
              if (e.kind == RepoKind.ai) e.path,
          ],
        );
      case 'ai-rows':
        return [
          for (final e in present)
            if (_isAgentState(e) && skillForHost(e, host)) '${e.path}\t',
          for (final l in view.links) '${l.path}\t${l.target}',
        ];
      case 'root-branch':
        return [view.rootBranch];
      case 'root-url':
        return [view.rootUrl];
      case 'ai-url':
        return [
          for (final e in present)
            if (_isAgentState(e)) e.url,
        ].take(1).toList();
      case 'ai-plain':
        return [
          for (final e in present)
            if (e.kind == RepoKind.ai &&
                !_isAgentState(e) &&
                skillForHost(e, host))
              '${e.path}\t${e.url}\t${_val(e.branch)}',
        ];
      case 'binaries-url':
        return [
          for (final e in present)
            if (e.kind == RepoKind.binaries) e.url,
        ].take(1).toList();
      case 'binaries':
        return [
          for (final e in present)
            if (e.kind == RepoKind.binaries && skillForHost(e, host)) e.path,
        ];
      case 'validate':
        return const [];
    }
    throw ArgumentError.value(query, 'query', 'no query of :skill-repos');
  }
}

/// Folder names the unknown-repository walk never enters (generated output,
/// tool state); a folder starting with `ztmp` and a symlink neither.
const _unknownSkip = {
  'node_modules',
  '.dart_tool',
  '.worktrees',
  '.git',
  'build',
};

/// Whether the `.git` FILE [gitFile] is a linked worktree's (it points into
/// `<repo>/.git/worktrees/<name>`; a submodule's points into `.git/modules/`
/// and that IS a repository).
bool skillIsWorktree(String gitFile) {
  try {
    final first = File(gitFile).readAsLinesSync().firstOrNull ?? '';
    final at = first.indexOf('gitdir:');
    final target = at < 0
        ? ''
        : first.substring(at + 7).trim().replaceAll(r'\', '/');
    return target.contains('/worktrees/');
  } on FileSystemException {
    return false;
  } on FormatException {
    return false;
  }
}

/// Whether [rel] is `<ai entry>/quests/<id>` (or below): a repo-based quest
/// of that `_ai`, no unknown repository of the tree.
bool _isQuestCheckout(String rel, List<String> aiPaths) {
  for (final ai in aiPaths) {
    if (!rel.startsWith('$ai/')) continue;
    final rest = rel.substring(ai.length + 1);
    if (rest.startsWith('quests/') && rest.split('/').length >= 2) return true;
  }
  return false;
}

/// Every folder under [root] holding a `.git` that is neither in [known]
/// (entries of any host) nor inside [unmanaged]: the `unknown` query (the
/// skills' `tom_unknown_nested_repos`). Not entered: `ztmp*`,
/// [_unknownSkip], symlinked folders, a repo-based quest of an `_ai`.
List<String> skillUnknownNestedRepos(
  String root, {
  required Set<String> known,
  required Set<String> unmanaged,
  List<String> aiPaths = const [],
}) {
  final found = <String>[];
  void walk(String dir, String rel) {
    if (rel.isNotEmpty) {
      if (_isQuestCheckout(rel, aiPaths)) return;
      final git = p.join(dir, '.git');
      final type = FileSystemEntity.typeSync(git, followLinks: false);
      final isRepo =
          type == FileSystemEntityType.directory ||
          (type == FileSystemEntityType.file && !skillIsWorktree(git));
      if (isRepo && !known.contains(rel)) found.add(rel);
    }
    final List<FileSystemEntity> children;
    try {
      children = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    final names = [
      for (final c in children)
        if (c is Directory) p.basename(c.path),
    ]..sort();
    for (final name in names) {
      final childRel = rel.isEmpty ? name : '$rel/$name';
      if (_unknownSkip.contains(name) ||
          name.startsWith('ztmp') ||
          unmanaged.contains(childRel)) {
        continue;
      }
      walk(p.join(dir, name), childRel);
    }
  }

  walk(root, '');
  return found;
}

// ─── tom_repos: --check, --apply, --split ──────────────────────────────────

/// One finding of `tom_repos --check`.
typedef SkillReposFinding = ({String kind, String message});

/// One row of the composed view with where it is written: the file listing
/// it (relative to the root) and its workspace's path ('' the root's file).
class _Row {
  _Row(this.path, this.file, this.ws, {this.entry, this.target});
  final String path;
  final String file;
  final String ws;
  final RepoEntry? entry;
  final String? target;
  bool present = true;
}

/// Whether two remote URLs name the same remote (on Windows a local path
/// handed over as `/c/...` is stored as `C:/...`).
bool skillSameUrl(String? a, String? b) {
  if (a == b) return true;
  if (!Platform.isWindows || a == null || b == null) return false;
  String native(String u) {
    var v = u.replaceAll(r'\', '/');
    final m = RegExp(r'^/([A-Za-z])(/.*)?$').firstMatch(v);
    if (m != null) v = '${m[1]}:${m[2] ?? '/'}';
    if (RegExp(r'^[A-Za-z]:/').hasMatch(v)) {
      v = v[0].toLowerCase() + v.substring(1);
    }
    return v;
  }

  return native(a) == native(b);
}

String? _git(String path, List<String> args) {
  try {
    final r = Process.runSync('git', ['-C', path, ...args]);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
  } on ProcessException {
    return null;
  }
}

bool _isRepo(String path) =>
    FileSystemEntity.typeSync(p.join(path, '.git')) !=
    FileSystemEntityType.notFound;

String _norm(String rel) {
  var r = rel.replaceAll(r'\', '/');
  while (r.startsWith('/')) {
    r = r.substring(1);
  }
  while (r.endsWith('/')) {
    r = r.substring(0, r.length - 1);
  }
  return r;
}

/// Python's `repr` of a string (or `None`), as the findings quote values.
String _repr(String? s) => s == null ? 'None' : "'${s.replaceAll("'", r"\'")}'";

/// Python's `str` of a list of strings, as the block findings write them.
String _pyList(List<String> l) => '[${l.map(_repr).join(', ')}]';

/// The folder of the root's repos.yaml at or above [start]; a workspace's own
/// file is passed over.
String? skillFindReposRoot(String start) => findReposRoot(start);

/// `tom_repos`: the tree against repos.yaml.
class SkillReposCheck {
  SkillReposCheck({
    required this.root,
    required this.manifestFile,
    this.host,
    StringSink? out,
    StringSink? err,
  }) : out = out ?? stdout,
       err = err ?? stderr;

  final String root;
  final String manifestFile;
  final String? host;
  final StringSink out;
  final StringSink err;

  final _findings = <SkillReposFinding>[];
  final _notes = <String>[];

  void _finding(String kind, String message) =>
      _findings.add((kind: kind, message: message));

  /// The findings of the last [check].
  List<SkillReposFinding> get findings => List.unmodifiable(_findings);

  /// Reads the file and composes the view: entries, links, unmanaged, each
  /// row with its file; null when the root's file does not read (findings
  /// then name why).
  ({
    List<_Row> entries,
    List<_Row> links,
    List<_Row> unmanaged,
    ReposManifest top,
  })?
  _compose() {
    final ReposManifest top;
    try {
      top = ReposManifest.parse(File(manifestFile).readAsStringSync());
    } on ReposManifestException catch (e) {
      for (final q in e.problems) {
        _finding('schema', q);
      }
      return null;
    }
    final entries = <_Row>[];
    final links = <_Row>[];
    final unmanaged = <_Row>[];
    final listedIn = <String, String>{};
    bool claim(String path, String label) {
      final before = listedIn[path];
      if (before != null && before != label) {
        _finding(
          'duplicate',
          '$path: listed in two files ($before and $label)',
        );
        return false;
      }
      listedIn[path] = label;
      return true;
    }

    void add(ReposManifest m, String ws, String label) {
      String full(String rel) => ws.isEmpty ? rel : '$ws/$rel';
      for (final e in m.entries) {
        final path = full(e.path);
        if (!claim(path, label)) continue;
        final row = _Row(path, label, ws, entry: e);
        entries.add(row);
        if (e.kind != RepoKind.workspace) continue;
        row.present = _isRepo(p.join(root, path));
        if (!row.present) {
          _notes.add('$path: workspace not on this host');
          continue;
        }
        final nested = File(p.join(root, path, kReposManifestFile));
        if (!nested.existsSync()) continue;
        final nlabel = '$path/$kReposManifestFile';
        final ReposManifest sub;
        try {
          final text = nested.readAsStringSync();
          final doc = loadYaml(text);
          if (doc is YamlMap && !doc.containsKey('workspace')) {
            _finding(
              'schema',
              "$nlabel: a workspace's file has `workspace:` instead of `root:`",
            );
            continue;
          }
          sub = ReposManifest.parse(text, workspaceFile: true);
        } on ReposManifestException catch (x) {
          for (final q in x.problems) {
            _finding('schema', '$nlabel: $q');
          }
          continue;
        } on YamlException catch (x) {
          _finding('schema', '$nlabel: cannot be read: ${x.message}');
          continue;
        }
        add(sub, path, nlabel);
      }
      for (final l in m.links) {
        final path = full(l.path);
        if (claim(path, label)) {
          links.add(_Row(path, label, ws, target: l.target));
        }
      }
      for (final u in m.unmanaged) {
        final path = full(u);
        if (claim(path, label)) unmanaged.add(_Row(path, label, ws));
      }
    }

    add(top, '', kReposManifestFile);
    final workspaces = [
      for (final e in entries)
        if (e.entry!.kind == RepoKind.workspace) e.path,
    ];
    final absent = [
      for (final e in entries)
        if (e.entry!.kind == RepoKind.workspace && !e.present) e.path,
    ];
    for (final row in [...entries, ...links, ...unmanaged]) {
      var home = '';
      for (final w in workspaces) {
        if (row.path.startsWith('$w/') && w.length > home.length) home = w;
      }
      if (home != row.ws) {
        _finding(
          'placement',
          '${row.path}: listed in ${row.file}, belongs into $home/repos.yaml',
        );
      }
    }
    List<_Row> kept(List<_Row> rows) => [
      for (final r in rows)
        if (!absent.any((a) => r.path.startsWith('$a/'))) r,
    ];
    return (
      entries: kept(entries),
      links: kept(links),
      unmanaged: kept(unmanaged),
      top: top,
    );
  }

  /// The parent → anchored ignore lines of its direct children.
  static Map<String, List<String>> _expectedBlocks(
    List<_Row> entries,
    List<_Row> links,
  ) {
    final paths = [for (final e in entries) e.path];
    String parentOf(String path) {
      var best = '';
      for (final e in paths) {
        if (path.startsWith('$e/') && e.length > best.length) best = e;
      }
      return best;
    }

    final blocks = <String, Set<String>>{};
    for (final e in entries) {
      final par = parentOf(e.path);
      final rel = par.isEmpty ? e.path : e.path.substring(par.length + 1);
      (blocks[par] ??= {}).add('/$rel/');
    }
    for (final l in links) {
      final par = parentOf(l.path);
      final rel = par.isEmpty ? l.path : l.path.substring(par.length + 1);
      (blocks[par] ??= {}).add('/$rel');
    }
    return {for (final b in blocks.entries) b.key: (b.value.toList()..sort())};
  }

  /// The lines of a `.gitignore`'s generated block, or null without one.
  static List<String>? readBlock(String gitignore) {
    final f = File(gitignore);
    if (!f.existsSync()) return null;
    final lines = const LineSplitter().convert(f.readAsStringSync());
    final i = lines.indexOf(wssetupBlockBegin);
    if (i < 0) return null;
    final end = lines.indexOf(wssetupBlockEnd, i);
    final j = end >= 0 ? end : lines.length;
    return [
      for (final l in lines.sublist(i + 1, j))
        if (l.trim().isNotEmpty) l,
    ];
  }

  static bool _writeBlock(String gitignore, List<String> wanted) {
    final f = File(gitignore);
    final text = f.existsSync() ? f.readAsStringSync() : '';
    final next = blockWritten(text, wanted);
    if (next == text) return false;
    f.writeAsStringSync(next);
    return true;
  }

  String _dir(String rel) =>
      rel.isEmpty ? root : p.join(root, p.joinAll(rel.split('/')));

  /// `--check` (or `--apply` with [apply]); answers the exit code: 0 clean,
  /// 1 a finding, 2 usage (an unreadable file, no fleet setup).
  int run({bool apply = false}) {
    final mode = apply ? 'apply' : 'check';
    if (!File(manifestFile).existsSync()) {
      err.writeln('tom_repos: no manifest at $manifestFile');
      return 2;
    }
    final view = _compose();
    if (view == null) return _report(mode, null);
    final entries = view.entries;
    final links = view.links;
    final unmanaged = [for (final u in view.unmanaged) u.path];
    final paths = [for (final e in entries) e.path];
    final byPath = {for (final e in entries) e.path: e};

    List<String> ids;
    String me;
    try {
      final data = fleetLoad(root);
      ids = fleetIds(data);
      me =
          host ??
          (Platform.environment['TOM_REPOS_HOST']?.isNotEmpty ?? false
              ? Platform.environment['TOM_REPOS_HOST']!
              : fleetMachine(root, data: data));
    } on FleetSetupMissing catch (e) {
      err.writeln('tom_repos: $e');
      return 2;
    }
    if (!ids.contains(me)) {
      _finding(
        'host',
        "this host '$me' is no host of .tom/fleet.yaml (${ids.join(', ')}); "
            'give --host or add it ($fleetSetupHint)',
      );
    }
    final seen = <String>{};
    for (final path in [...paths, ...unmanaged]) {
      if (!seen.add(path)) _finding('duplicate', '$path: listed twice');
    }
    if ((view.top.rootDescription ?? '').trim().isEmpty) {
      _finding('description', 'root: no description');
    }
    for (final e in entries) {
      if ((e.entry!.description ?? '').trim().isEmpty) {
        _finding('description', '${e.path}: entry without description');
      }
    }

    final blocks = _expectedBlocks(entries, links);
    if (apply) {
      var changed = 0;
      for (final parent in blocks.keys.toList()..sort()) {
        final wanted = blocks[parent]!;
        final dir = _dir(parent);
        if (!Directory(dir).existsSync()) continue;
        if (_writeBlock(p.join(dir, '.gitignore'), wanted)) {
          changed++;
          out.writeln(
            'wrote  ${parent.isEmpty ? '.' : parent}/.gitignore '
            '(${wanted.length} line(s))',
          );
        }
      }
      for (final path in ['', ...paths]) {
        final gi = p.join(_dir(path), '.gitignore');
        if (!blocks.containsKey(path) && readBlock(gi) != null) {
          if (_writeBlock(gi, const [])) {
            changed++;
            out.writeln(
              'wrote  ${path.isEmpty ? '.' : path}/.gitignore (block removed)',
            );
          }
        }
      }
      out.writeln(
        'tom_repos --apply: $changed .gitignore file(s) changed; commit each '
        'in its own repository.',
      );
      return 0;
    }

    // Presence, remote, branch, pin.
    for (final row in entries) {
      final e = row.entry!;
      final full = _dir(row.path);
      if (!row.present) continue;
      final wantedHere = e.hosts == null || e.hosts!.contains(me);
      if (!_isRepo(full)) {
        if (wantedHere) _finding('missing', '${row.path}: not cloned on $me');
        continue;
      }
      final origin = _git(full, ['config', '--get', 'remote.origin.url']);
      if (!skillSameUrl(origin, e.url)) {
        _finding(
          'url',
          '${row.path}: origin is ${_repr(origin)}, repos.yaml says '
              '${_repr(e.url)}',
        );
      }
      final head = _git(full, ['rev-parse', 'HEAD']);
      if (e.kind == RepoKind.upstream) {
        if (head != e.pin) {
          _finding('pin', '${row.path}: HEAD $head is not the pin ${e.pin}');
        }
      } else {
        final branch = _git(full, ['symbolic-ref', '-q', '--short', 'HEAD']);
        if (branch != e.branch) {
          final tip = _git(full, [
            'rev-parse',
            'refs/remotes/origin/${e.branch}',
          ]);
          final atTip = branch == null && head != null && head == tip;
          if (!atTip) {
            _finding(
              'branch',
              '${row.path}: on ${branch ?? 'a detached HEAD'}, repos.yaml '
                  'says ${e.branch}',
            );
          }
        }
      }
    }

    // Links.
    for (final l in links) {
      final full = _dir(l.path);
      if (!FileSystemEntity.isLinkSync(full)) {
        if (Directory(p.dirname(full)).existsSync()) {
          _finding(
            'link',
            '${l.path}: missing or not a symlink (wants -> ${l.target})',
          );
        }
        continue;
      }
      final target = _norm(Link(full).targetSync()).replaceAll('//?/', '');
      if (target != _norm(l.target!)) {
        _finding(
          'link',
          '${l.path}: points at $target, repos.yaml says ${l.target}',
        );
      } else if (FileSystemEntity.typeSync(full) ==
          FileSystemEntityType.notFound) {
        _finding(
          'link',
          '${l.path}: does not resolve (on Windows: a file symlink to a folder?)',
        );
      }
    }

    // Nested repositories on disk.
    final aiPaths = [
      for (final e in entries)
        if (e.entry!.kind == RepoKind.ai) e.path,
    ];
    final onDisk = [
      for (final r in skillWalkRepos(root, prune: unmanaged.toSet()))
        if (!aiPaths.any((a) => r.startsWith('$a/quests/'))) r,
    ];
    for (final r in [...onDisk]..sort()) {
      if (!byPath.containsKey(r)) {
        _finding('unknown', '$r: a repository that is no entry of repos.yaml');
      }
    }
    final disk = onDisk.toSet();
    for (final path in paths) {
      final parts = path.split('/');
      for (var i = 1; i < parts.length; i++) {
        final anc = parts.take(i).join('/');
        if (disk.contains(anc) && !byPath.containsKey(anc)) {
          _finding(
            'nesting',
            '$path: inside $anc, a repository that is no entry',
          );
          break;
        }
      }
    }

    // The parents' ignore entries.
    for (final parent in blocks.keys.toList()..sort()) {
      final wanted = blocks[parent]!;
      final dir = _dir(parent);
      if (!_isRepo(dir)) continue;
      final have = readBlock(p.join(dir, '.gitignore'));
      final label = '${parent.isEmpty ? '.' : parent}/.gitignore';
      if (have != null) {
        if (!_sameList(have, wanted)) {
          _finding(
            'block',
            '$label: generated block differs (has ${_pyList(have)}, wants '
                '${_pyList(wanted)})',
          );
        }
        continue;
      }
      _finding(
        'block',
        '$label: no generated block (wants ${_pyList(wanted)}); run --apply',
      );
    }
    for (final path in ['', ...paths]) {
      final dir = _dir(path);
      final block = readBlock(p.join(dir, '.gitignore'));
      if (!blocks.containsKey(path) &&
          _isRepo(dir) &&
          block != null &&
          block.isNotEmpty) {
        _finding(
          'block',
          '${path.isEmpty ? '.' : path}/.gitignore: a generated block, but no '
              'children in repos.yaml',
        );
      }
    }
    return _report(mode, me);
  }

  static bool _sameList(List<String> a, List<String> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  int _report(String mode, String? me) {
    out.writeln(
      'tom_repos --$mode: root $root${me != null ? ', host $me' : ''}, mode full',
    );
    for (final n in _notes) {
      out.writeln('NOTE    $n');
    }
    for (final f in _findings) {
      out.writeln('FINDING ${f.kind.padRight(10)} ${f.message}');
    }
    out.writeln(
      _findings.isEmpty
          ? 'tom_repos: clean'
          : 'tom_repos: ${_findings.length} finding(s)',
    );
    return _findings.isEmpty ? 0 : 1;
  }
}

/// Folder names `tom_repos`' walk never enters.
const _walkSkip = {'ztmp', 'node_modules', '.dart_tool', '.git', 'build'};

/// Every folder under [root] holding a `.git` (folder or file), relative,
/// symlinks not followed; the folders of [prune] (unmanaged clones) are not
/// entered.
List<String> skillWalkRepos(String root, {Set<String> prune = const {}}) {
  final found = <String>[];
  void walk(String dir, String rel) {
    if (rel.isNotEmpty &&
        FileSystemEntity.typeSync(p.join(dir, '.git'), followLinks: false) !=
            FileSystemEntityType.notFound) {
      found.add(rel);
    }
    final List<FileSystemEntity> children;
    try {
      children = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final c in children) {
      if (c is! Directory) continue;
      final name = p.basename(c.path);
      final childRel = rel.isEmpty ? name : '$rel/$name';
      if (_walkSkip.contains(name) || prune.contains(childRel)) continue;
      walk(c.path, childRel);
    }
  }

  walk(root, '');
  return found;
}

// ─── --split ───────────────────────────────────────────────────────────────

final _rowLine = RegExp(r'^(\s*)-\s+(\{.*\})\s*(#.*)?$');
final _sectionLine = RegExp(r'^([A-Za-z_][A-Za-z0-9_]*):(.*)$');
const _splitSections = ['repos', 'links', 'unmanaged'];

/// The row [line] with its `path:` value [old] replaced by [replacement].
String skillWithPath(String line, String old, String replacement) {
  final re = RegExp(
    r'''(\bpath:\s*)(["']?)''' + RegExp.escape(old) + r'''\2(?=\s*[,}])''',
  );
  final m = re.firstMatch(line);
  if (m == null) {
    throw FormatException('cannot rewrite the path of: ${line.trim()}');
  }
  return line.replaceRange(m.start, m.end, '${m[1]}${m[2]}$replacement${m[2]}');
}

/// One group of rows: the comment lines above them, and the rows.
class _Group {
  _Group(this.comments);
  final List<String> comments;
  final rows = <String>[];
}

List<String> _renderSection(String name, List<_Group> groups) {
  final lines = ['$name:'];
  for (final g in groups) {
    if (g.rows.isEmpty) continue;
    for (var i = 0; i < g.comments.length; i++) {
      final c = g.comments[i];
      lines.add(
        i == g.comments.length - 1
            ? c.replaceFirst(RegExp(r'\((\d+)\)'), '(${g.rows.length})')
            : c,
      );
    }
    lines.addAll(g.rows);
  }
  return lines.length > 1 ? lines : const [];
}

/// `tom_repos --split [--apply]`: every row of the root's repos.yaml below a
/// `kind: workspace` entry moves into that workspace's own repos.yaml (the
/// deepest wins), its path relative to the workspace. Answers the exit code.
int skillReposSplit(
  String root,
  String manifestFile, {
  required bool apply,
  StringSink? out,
  StringSink? err,
}) {
  final o = out ?? stdout;
  final e = err ?? stderr;
  final text = File(manifestFile).readAsStringSync();
  final lines = const LineSplitter().convert(text);
  final data = loadYaml(text) as YamlMap;
  final repos = [
    for (final r in (data['repos'] as YamlList?) ?? YamlList()) r as YamlMap,
  ];
  final workspaces = [
    for (final r in repos)
      if (r['kind'] == 'workspace') '${r['path']}',
  ]..sort((a, b) => b.length.compareTo(a.length));
  if (workspaces.isEmpty) {
    o.writeln(
      'tom_repos --split: no `kind: workspace` entry in repos.yaml; nothing '
      'to split.',
    );
    return 0;
  }
  String home(String path) =>
      workspaces.firstWhere((w) => path.startsWith('$w/'), orElse: () => '');

  final header = <String>[];
  final order = <String>[];
  final other = <String, String>{};
  final groups = <String, List<_Group>>{};
  String? section;
  var comments = <String>[];
  var moved = 0;
  var afterRow = false;
  for (var line in lines) {
    final m = _sectionLine.firstMatch(line);
    if (m != null) {
      section = m[1];
      comments = [];
      afterRow = false;
      order.add(section!);
      if (!_splitSections.contains(section)) other[section] = line;
      continue;
    }
    if (section == null) {
      header.add(line);
      continue;
    }
    if (!_splitSections.contains(section)) {
      other[section] = '${other[section]}\n$line';
      continue;
    }
    if (RegExp(r'^\s*#').hasMatch(line)) {
      comments = afterRow ? [line] : [...comments, line];
      afterRow = false;
      continue;
    }
    if (line.trim().isEmpty) continue;
    final row = _rowLine.firstMatch(line);
    if (row == null) {
      e.writeln(
        'tom_repos --split: $section: not a one-line `- {...}` row: '
        '${line.trim()}',
      );
      return 2;
    }
    final path = '${(loadYaml(row[2]!) as YamlMap)['path']}';
    final target = home(path);
    if (target.isNotEmpty) {
      line = skillWithPath(line, path, path.substring(target.length + 1));
      moved++;
    }
    final bucket = groups['$section|$target'] ??= [];
    if (bucket.isEmpty || !identical(bucket.last.comments, comments)) {
      bucket.add(_Group(comments));
    }
    bucket.last.rows.add(line);
    afterRow = true;
  }
  if (moved == 0) {
    o.writeln(
      'tom_repos --split: every row is in the file of its workspace already; '
      'nothing to split.',
    );
    return 0;
  }
  final byWs = {
    for (final r in repos)
      if (r['kind'] == 'workspace') '${r['path']}': r,
  };
  final files = <String, String>{};
  for (final target in [
    '',
    ...([...workspaces]..sort()),
  ]) {
    final body = <String>[
      for (final name in _splitSections)
        ..._renderSection(name, groups['$name|$target'] ?? const []),
    ];
    if (target.isEmpty) {
      final outLines = [...header];
      for (final name in order) {
        if (_splitSections.contains(name)) {
          final rendered = _renderSection(name, groups['$name|'] ?? const []);
          outLines.addAll(
            rendered.isNotEmpty
                ? rendered
                : (name == 'repos' ? ['$name: []'] : const <String>[]),
          );
        } else if (name == 'version') {
          outLines.add('version: 2');
        } else {
          outLines.add(other[name]!);
        }
      }
      files[kReposManifestFile] = '${outLines.join('\n')}\n';
      continue;
    }
    var b = body;
    if (b.isEmpty) {
      b = ['repos: []'];
    } else if (!b.any((x) => x.startsWith('repos:'))) {
      b = ['repos: []', ...b];
    }
    final up = List.filled('/'.allMatches(target).length + 1, '..').join('/');
    final desc = byWs[target]?['description'] ?? target;
    files['$target/$kReposManifestFile'] =
        '${['# yaml-language-server: \$schema=$up/.tom/json-schema/repos/repos.schema.json', '#', '# repos.yaml of the workspace $target (version 2): the repositories, links and', "# unmanaged clones below this folder, paths relative to it. The root's repos.yaml lists", '# this workspace; tom_repos composes the files (.claude/skills/_lib/repos.py).', 'version: 2', 'workspace: {description: ${jsonEncode('$desc')}}', ...b].join('\n')}\n';
  }
  final exists = [
    for (final f in files.keys)
      if (f != kReposManifestFile && File(p.join(root, f)).existsSync()) f,
  ];
  if (exists.isNotEmpty) {
    e.writeln(
      'tom_repos --split: a workspace has a repos.yaml already (merge by '
      'hand): ${exists.join(', ')}',
    );
    return 1;
  }
  final missing = [
    for (final w in workspaces)
      if (files.containsKey('$w/$kReposManifestFile') &&
          !_isRepo(p.join(root, w)))
        w,
  ];
  if (apply && missing.isNotEmpty) {
    e.writeln(
      'tom_repos --split: not cloned here, so its file cannot be written: '
      '${missing.join(', ')}',
    );
    return 1;
  }
  for (final MapEntry(key: f, value: content) in files.entries) {
    if (apply) {
      File(p.join(root, f)).writeAsStringSync(content);
      o.writeln('wrote  $f');
    } else {
      o.writeln('=== $f\n$content');
    }
  }
  o.writeln(
    'tom_repos --split${apply ? ' --apply' : ''}: $moved row(s) moved into '
    '${files.length - 1} workspace file(s)'
    '${apply ? '; commit each in its own repository.' : ' (dry run: --split --apply writes them).'}',
  );
  return 0;
}
