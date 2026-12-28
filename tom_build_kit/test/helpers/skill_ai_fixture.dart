/// The fixture of the area `ai`'s tests: temporary roots with their own git
/// configuration (a hermetic `GIT_CONFIG_GLOBAL`), the area's commands run
/// in-process, and the skills' scripts and library functions run on the
/// same kind of tree for the parity cases.
///
/// External inputs the cases need are found here and named when missing
/// (a named skip, never a pass): the skills (`.claude/skills`), the real
/// `_ai` (`TOM_AI_DIR`, else the root's `_ai`: its guard, hook and corpus
/// validator), the built `_ai` merge drivers (tom_binaries of the real
/// root) with Node, and Python with PyYAML / jsonschema.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_driver_probe.dart'
    show resolveBuildkit;
import 'package:tom_build_kit/src/v2/skill/ai/ai_commands.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_git.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/skill_repos.dart';

/// `.claude/skills` above this package, or null.
final String? aiSkills = () {
  var dir = Directory.current.absolute.path;
  while (true) {
    final candidate = p.join(dir, '.claude', 'skills');
    if (File(p.join(candidate, '_lib', 'ai_quests.py')).existsSync()) {
      return candidate;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}();

/// The real root (the skills' parent's parent), or null.
final String? aiRealRoot = aiSkills == null
    ? null
    : p.dirname(p.dirname(aiSkills!));

/// The skip reason without the skills.
final String? aiSkillsSkip = aiSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : null;

/// Whether the skills' scripts can run here (bash, python3 with PyYAML).
final bool aiScriptsRun = () {
  if (Platform.isWindows || aiSkills == null) return false;
  try {
    return Process.runSync('python3', ['-c', 'import yaml']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

/// The skip reason of a parity case.
final String? aiScriptSkip =
    aiSkillsSkip ??
    (aiScriptsRun ? null : 'bash or python3 with PyYAML is not here');

/// Whether Python has pyyaml and jsonschema (the validator's, the guard's).
final bool aiPyDeps = () {
  try {
    return Process.runSync('python3', [
          '-c',
          'import yaml, jsonschema',
        ]).exitCode ==
        0;
  } on ProcessException {
    return false;
  }
}();

/// The real `_ai`: `TOM_AI_DIR`, else the real root's `_ai`; null when
/// neither exists.
final String? aiStateDir = () {
  final given = Platform.environment['TOM_AI_DIR'] ?? '';
  if (given.isNotEmpty) return Directory(given).existsSync() ? given : null;
  if (aiRealRoot == null) return null;
  final ai = p.join(aiRealRoot!, '_ai');
  return Directory(ai).existsSync() ? ai : null;
}();

/// The skip reason of a case that needs the real `_ai`'s guard and hook.
final String? aiGuardSkip =
    aiStateDir != null &&
        File(p.join(aiStateDir!, 'schemas', 'todo_schema_guard.py'))
            .existsSync() &&
        File(p.join(aiStateDir!, '.githooks', 'pre-commit')).existsSync()
    ? (aiPyDeps ? null : 'NOT MEASURED: python3 lacks pyyaml/jsonschema')
    : 'NOT MEASURED: no _ai guard under TOM_AI_DIR (or the root\'s _ai)';

/// The skip reason of a case that needs the real corpus validator.
final String? aiValidatorSkip =
    aiStateDir != null &&
        File(p.join(aiStateDir!, 'schemas', 'validate_todo_corpus.py'))
            .existsSync()
    ? (aiPyDeps ? null : 'NOT MEASURED: python3 lacks pyyaml/jsonschema')
    : 'NOT MEASURED: no validator under TOM_AI_DIR (or the root\'s _ai)';

/// The built `_ai` merge drivers of the real root's tom_binaries, or null.
final String? aiBundle = () {
  if (aiRealRoot == null) return null;
  final manifest = p.join(aiRealRoot!, 'repos.yaml');
  if (!File(manifest).existsSync()) return null;
  try {
    final rows = SkillReposQuery(
      manifestFile: manifest,
      root: aiRealRoot,
      allHosts: true,
      kinds: const ['binaries'],
    ).run('entries');
    for (final r in rows) {
      final f = r.split('\t');
      final b = p.join(f[0], 'merge_drivers', 'ai_merge_drivers.cjs');
      if (File(b).existsSync()) return b;
    }
  } on Object {
    return null;
  }
  return null;
}();

/// Whether a buildkit runs the merge drivers here (the PATH's).
final bool aiBuildkit = resolveBuildkit() != null;

/// The skip reason of a case that merges through the real drivers: they run
/// through buildkit, in the commands and in the scripts (the bash library
/// registers the same lines); the scripts' probe needs python3.
final String? aiDriversSkip =
    aiSkillsSkip ??
    (!aiBuildkit
        ? 'NOT MEASURED: no buildkit on the PATH to run the merge drivers'
        : !aiScriptsRun
        ? 'NOT MEASURED: python3 (the scripts\' probe) is not here'
        : null);

/// The origins' url prefix (`insteadOf` the fixture's `origin/`).
const aiUrlBase = 'git@fxais:';

/// What one command run printed and how it ended.
typedef AiRun = ({int exit, String out, String err});

/// One temporary folder with its own git configuration.
class AiFixture {
  AiFixture._(this.base, this.env);

  /// The temporary folder (deleted by [dispose]).
  final String base;

  /// The environment of git and the commands: the hermetic configuration.
  final Map<String, String> env;

  /// A fresh fixture.
  static AiFixture create([String prefix = 'bk_ais_']) {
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
[url "$base/origin/"]
\tinsteadOf = $aiUrlBase
''');
    final env = {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': config.path,
      'GIT_CONFIG_NOSYSTEM': '1',
      'TOM_FIXTURE_HERMETIC_GITCONFIG': config.path,
      // The `_ai` pre-commit hook runs `buildkit :check --scope _ai --staged`;
      // the fixture's `_ai` has no workspace above it, so buildkit would
      // write its run record into the repository (an untracked testlog/).
      // Live, the record goes to the Tom root's testlog/.
      'TOM_NO_RUN_RECORD': '1',
    };
    for (final k in [
      'TOM_WS_ROOT',
      'TOM_REPOS_HOST',
      'TOM_FR_FLEET_RUN',
      'TOM_TODO_SWEEP_NOW',
      'TOM_TODO_SWEEP_INTERVAL_MIN',
    ]) {
      env.remove(k);
    }
    return AiFixture._(base, env);
  }

  /// Removes the temporary folder.
  void dispose() => Directory(base).deleteSync(recursive: true);

  /// git in [dir]; throws when it fails unless [check] is false.
  ProcessResult git(String dir, List<String> args, {bool check = true}) {
    final r = Process.runSync(
      'git',
      args,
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

  /// The url repos.yaml names the origin [name] by (`git@fxais:<name>.git`,
  /// a form its schema takes; the hermetic configuration maps it onto
  /// `origin/<name>.git`).
  String url(String name) => '$aiUrlBase$name.git';

  /// A path under the fixture.
  String at(String rel) => p.join(base, rel);

  /// A root at [rel]: the marker, `.tom/machine_id` and `.tom/fleet.yaml`
  /// naming [host], and [reposYaml] when given.
  String root(String rel, {String host = 'testhost', String? reposYaml}) {
    final r = at(rel);
    write(p.join(r, '.tom', 'tom_root.yaml'), 'version: 1\n');
    write(p.join(r, '.tom', 'machine_id'), '$host\n');
    write(
      p.join(r, '.tom', 'fleet.yaml'),
      'version: 1\ndriver: $host\nhosts:\n  - id: $host\n'
      '    hostnames: ["fixture-$host"]\n    root: "$r"\n    shell: bash\n'
      '    ai: true\n',
    );
    if (reposYaml != null) write(p.join(r, 'repos.yaml'), reposYaml);
    return r;
  }

  /// A bare origin [name] under `origin/` seeded by [seed] (in a work tree,
  /// committed as [message]).
  String origin(
    String name,
    void Function(String work) seed, {
    String message = 'base',
  }) {
    final work = at('seed/$name');
    Directory(work).createSync(recursive: true);
    git(work, ['init', '-q', '-b', 'main']);
    seed(work);
    git(work, ['add', '-A']);
    if (out(work, ['status', '--porcelain']).isNotEmpty) {
      git(work, ['commit', '-q', '-m', message]);
    }
    final bare = at('origin/$name.git');
    Directory(p.dirname(bare)).createSync(recursive: true);
    git(base, ['clone', '-q', '--bare', work, bare]);
    return bare;
  }

  /// Runs a bash snippet with the skills' library sourced against [root]
  /// (`lib <root> <code>` of the fixtures).
  AiRun lib(String root, String code) {
    final r = Process.runSync(
      'bash',
      [
        '-c',
        '. "\$1/_lib/tom_lib.sh"; TOM_DRY_RUN=0; TOM_QUIET=1; $code',
        '_',
        aiSkills!,
      ],
      workingDirectory: root,
      environment: {...env, 'TOM_WS_ROOT': root, 'TOM_QUIET': '1'},
    );
    return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
  }

  /// Runs the skill script [skill] in [root].
  AiRun script(
    String root,
    String skill, {
    Map<String, String> extraEnv = const {},
  }) {
    final r = Process.runSync(
      'bash',
      [p.join(aiSkills!, skill, '$skill.sh')],
      workingDirectory: root,
      environment: {
        ...env,
        'TOM_WS_ROOT': root,
        'TOM_FR_FLEET_RUN': '1',
        'TOM_NO_EDITOR': '1',
        ...extraEnv,
      },
    );
    return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
  }
}

/// Writes [text] to [path] (folders made).
void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

/// Runs one of the area's commands in-process: [args] parsed by buildkit's
/// own parser with `-R` [root], then the executor without the traversal.
/// Argument errors of the parser end with 1.
Future<AiRun> runAi(
  AiFixture fx,
  String root,
  List<String> args, {
  Map<String, String> extraEnv = const {},
  AiDriverCheck? driverCheck,
  String? hostname,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final env = {
    ...fx.env,
    'TOM_WS_ROOT': root,
    'TOM_FR_FLEET_RUN': '1',
    ...extraEnv,
  };
  final cli = CliArgParser(toolDefinition: buildkitTool)
      .parse(['-R', root, ...args]);
  if (cli.argumentErrors.isNotEmpty) {
    return (exit: 1, out: '', err: cli.argumentErrors.join('\n'));
  }
  final lib = p.join(aiSkills ?? root, '_lib');
  SkillAiSyncExecutor sync(AiSkill s) => SkillAiSyncExecutor(
    s,
    out: out,
    err: err,
    environment: env,
    skillsLib: lib,
    driverCheck: driverCheck,
    hotFiles: (_) async => '',
    snapshotHost: hostname,
  );
  final CommandExecutor executor = switch (args.first) {
    ':skill-pull-ai' => sync(AiSkill.pull),
    ':skill-push-ai' => sync(AiSkill.push),
    ':skill-reconcile-ai' => sync(AiSkill.reconcile),
    ':skill-ai-quests' => SkillAiQuestsExecutor(out: out, err: err),
    _ => SkillTodoCorpusSweepExecutor(out: out, environment: env),
  };
  final result = await executor.executeWithoutTraversal(cli);
  return (exit: result.exitCode, out: '$out', err: '$err');
}

/// A [SkillLog] writing into the two buffers.
SkillLog aiLog(StringBuffer out, StringBuffer err, {bool dryRun = false}) =>
    SkillLog(out: out, err: err, dryRun: dryRun);

/// The parts of an AI skill run on [root] as [host], logging into the
/// buffers.
AiPaths aiPaths(
  AiFixture fx,
  String root,
  StringBuffer out,
  StringBuffer err, {
  String host = 'testhost',
  bool dryRun = false,
}) => AiPaths(
  root: root,
  host: host,
  git: SkillGit(
    aiLog(out, err, dryRun: dryRun),
    environment: {...fx.env, 'TOM_WS_ROOT': root},
    root: root,
  ),
);
