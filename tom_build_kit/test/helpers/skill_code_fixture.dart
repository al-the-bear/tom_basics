/// The fixture of the area `code`'s tests: the skills' fleet of independent
/// clones (`.claude/skills/_lib/fixtures/make_fixture_repos.sh`) built in a
/// temporary folder with its own git configuration, buildkit's code
/// commands run in-process on one of its hosts, and the skills' scripts run
/// on the same kind of tree for the parity cases.
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit_base/src/v2/executors/locks_executor.dart';
import 'package:tom_build_kit/src/v2/skill/code/code_commands.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_code_push.dart';
import 'fixture_paths.dart';

/// `.claude/skills` above this package, or null.
final String? codeSkills = () {
  var dir = Directory.current.absolute.path;
  while (true) {
    final candidate = p.join(dir, '.claude', 'skills');
    if (File(
      p.join(candidate, '_lib', 'fixtures', 'make_fixture_repos.sh'),
    ).existsSync()) {
      return candidate;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}();

/// The skip reason without the skills.
final String? codeSkip = codeSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : null;

/// Whether the skills' scripts can run here (bash, python3 with PyYAML).
final bool codeScriptsRun = () {
  if (Platform.isWindows) return false;
  try {
    return Process.runSync('python3', ['-c', 'import yaml']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

/// The patch branch of the fixture's fork.
const codeForkBranch = 'tom/1.0-patches';

/// One fixture fleet with its own git configuration.
class CodeFleet {
  CodeFleet._(this.base, this.dest, this.env);

  /// The temporary folder (deleted by [dispose]).
  final String base;

  /// The fleet's folder (`remotes/`, `hosts/`).
  final String dest;

  /// The environment of git and the commands: the hermetic configuration.
  final Map<String, String> env;

  String get remotes => p.join(dest, 'remotes');
  String get hosts => p.join(dest, 'hosts');

  /// The root of host [n].
  String h(int n) => p.join(hosts, 'host$n');

  /// The values of `manifest.env` (FIXTURE_URLBASE, FIXTURE_UP_PIN, ...).
  late final Map<String, String> manifest = {
    for (final l in File(p.join(dest, 'manifest.env')).readAsLinesSync())
      if (l.contains('='))
        l.substring(0, l.indexOf('=')): l
            .substring(l.indexOf('=') + 1)
            .replaceAll(RegExp(r"^'|'$"), ''),
  };

  /// The name an origin is given by (`git@fx<id>:`).
  String get urlBase => manifest['FIXTURE_URLBASE']!;

  /// Builds a fleet of [hosts] hosts.
  static CodeFleet build({int hosts = 2, String prefix = 'bk_csk_'}) {
    final base = Directory(
      Directory.systemTemp.createTempSync(prefix).resolveSymbolicLinksSync(),
    ).path;
    final config = File(p.join(base, 'gitconfig'))
      ..writeAsStringSync('''
[user]
\tname = fixture
\temail = fixture@local
[init]
\tdefaultBranch = main
[protocol "file"]
\tallow = always
''');
    final env = {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': config.path,
      'GIT_CONFIG_NOSYSTEM': '1',
      'TOM_FIXTURE_HERMETIC_GITCONFIG': config.path,
      'TOM_FIXTURE_GIT_URLS': '1',
    };
    for (final k in ['TOM_WS_ROOT', 'TOM_REPOS_HOST', 'TOM_FR_FLEET_RUN']) {
      env.remove(k);
    }
    final dest = p.join(base, 'fleet');
    final built = Process.runSync(fixtureBash, [
      fixturePath(p.join(codeSkills!, '_lib', 'fixtures', 'make_fixture_repos.sh')),
      fixturePath(dest),
      '--hosts',
      '$hosts',
    ], environment: env);
    if (built.exitCode != 0) {
      throw StateError('fixture: ${built.stderr}${built.stdout}');
    }
    return CodeFleet._(base, dest, env);
  }

  /// Removes the temporary folder.
  void dispose() => Directory(base).deleteSync(recursive: true);

  /// git in [dir]; throws when it fails unless [check] is false.
  ProcessResult git(String dir, List<String> args, {bool check = true}) {
    final r = Process.runSync(
      'git',
      ['-c', 'protocol.file.allow=always', ...args],
      workingDirectory: dir,
      environment: env,
    );
    if (check && r.exitCode != 0) {
      throw StateError('git $args in $dir: ${r.stderr}');
    }
    return r;
  }

  /// git's trimmed stdout ('' when it fails).
  String out(String dir, List<String> args) {
    final r = git(dir, args, check: false);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : '';
  }

  /// `cf <repo> <file> <content> <msg>`: a commit of one file.
  void commitFile(String repo, String file, String content, String msg) {
    write(p.join(repo, file), '$content\n');
    git(repo, ['add', '--', file]);
    git(repo, ['commit', '-q', '-m', msg]);
  }

  /// The tip of [branch] on the bare remote [name] ('' when absent).
  String tip(String name, String branch) => out(p.join(remotes, '$name.git'), [
    'rev-parse',
    '--verify',
    '--quiet',
    'refs/heads/$branch',
  ]);

  /// The subjects of [branch] of the bare remote [name].
  List<String> subjects(String name, [String branch = 'main']) => out(
    p.join(remotes, '$name.git'),
    ['log', '--format=%s', branch],
  ).split('\n');

  /// The HEAD of [repo].
  String head(String repo) => out(repo, ['rev-parse', 'HEAD']);

  /// The branch [repo] is on ('' when detached).
  String branchOf(String repo) =>
      out(repo, ['symbolic-ref', '-q', '--short', 'HEAD']);

  /// The porcelain of [repo] (optionally one path).
  String status(String repo, [String? path]) {
    final r = git(repo, [
      'status',
      '--porcelain',
      if (path != null) ...['--', path],
    ], check: false);
    return '${r.stdout}';
  }

  /// Rewrites [root]'s repos.yaml with [edit], commits and pushes it.
  void editYaml(String root, String Function(String) edit, String msg) {
    final f = File(p.join(root, 'repos.yaml'));
    f.writeAsStringSync(edit(f.readAsStringSync()));
    git(root, ['commit', '-qam', msg]);
    git(root, ['push', '-q', 'origin', 'HEAD:main']);
  }

  /// A new bare origin [name] with one commit on main.
  void bare(String name) {
    final seed = p.join(base, 'seed_$name');
    git(base, ['init', '-q', '-b', 'main', seed]);
    write(p.join(seed, 'README.md'), '$name\n');
    git(seed, ['add', '-A']);
    git(seed, ['commit', '-qm', 'seed $name']);
    git(base, ['clone', '-q', '--bare', seed, p.join(remotes, '$name.git')]);
  }

  /// Registers stand-in merge drivers (`true` as the driver) so the
  /// commands' driver check passes without the real ones.
  void standInDrivers() {
    for (final d in ['generated-newer-wins', 'pubspec-lock-last-changed']) {
      git(base, ['config', '--global', 'merge.$d.driver', 'true']);
    }
  }
}

/// Writes [text] to [path] (folders made).
void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

/// What one command run printed and how it ended.
typedef CodeRun = ({int exit, String out, String err});

/// Runs one of the area's commands in-process: [args] (the command and its
/// options) parsed by buildkit's own parser with `-R` [root], then the
/// executor without the traversal — the current folder is the process's,
/// and the test files run side by side. Argument errors of the parser end
/// with 1, as `ToolRunner` ends them.
Future<CodeRun> runCode(
  CodeFleet fleet,
  String root,
  List<String> args, {
  Map<String, String> extraEnv = const {},
  SkillDirtyPreflight? preflight,
  LocksProcessRunner? locksRunner,
  String? skillsLib,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final env = {...fleet.env, 'TOM_WS_ROOT': root, ...extraEnv};
  final lib = skillsLib ?? p.join(codeSkills!, '_lib');
  final cli = CliArgParser(
    toolDefinition: buildkitTool,
  ).parse(['-R', root, ...args]);
  if (cli.argumentErrors.isNotEmpty) {
    // As ToolRunner ends it: the command's usageExitCode, else the tool's.
    final exit =
        buildkitTool.findCommand(args.first.substring(1))?.usageExitCode ??
        buildkitTool.usageErrorExitCode;
    return (exit: exit, out: '', err: cli.argumentErrors.join('\n'));
  }
  final CommandExecutor executor = switch (args.first) {
    ':skill-pull-code' => SkillPullCodeExecutor(
      out: out,
      err: err,
      environment: env,
      skillsLib: lib,
      locksRunner: locksRunner,
    ),
    ':skill-push-code' => SkillPushCodeExecutor(
      out: out,
      err: err,
      environment: env,
      skillsLib: lib,
      locksRunner: locksRunner,
    ),
    _ => SkillLocalPushExecutor(
      out: out,
      err: err,
      environment: env,
      skillsLib: lib,
      locksRunner: locksRunner,
      preflight: preflight ?? skillNoDirtyPreflight,
    ),
  };
  final result = await executor.executeWithoutTraversal(cli);
  return (exit: result.exitCode, out: '$out', err: '$err');
}

/// Runs the skill script [skill] (`tom_pull_code`, ...) in [root].
CodeRun runScript(
  CodeFleet fleet,
  String root,
  String skill,
  List<String> args, {
  Map<String, String> extraEnv = const {},
}) {
  final r = Process.runSync(
    fixtureBash,
    [fixturePath(p.join(codeSkills!, skill, '$skill.sh')), ...args],
    workingDirectory: root,
    environment: {...fleet.env, 'TOM_WS_ROOT': root, ...extraEnv},
  );
  return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
}
