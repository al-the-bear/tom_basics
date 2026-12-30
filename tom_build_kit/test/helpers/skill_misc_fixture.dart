/// The fixture of the area `misc`'s tests: the area `code`'s fleet of
/// independent clones ([CodeFleet], `make_fixture_repos.sh`), the area's
/// commands run in-process (parsed by buildkit's own parser), and the
/// skills' scripts run on the same kind of tree for the parity cases.
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit_base/src/v2/executors/locks_executor.dart';
import 'package:tom_build_kit/src/v2/skill/misc/misc_commands.dart';

import 'skill_code_fixture.dart';

export 'skill_code_fixture.dart';

/// What one run printed and how it ended.
typedef MiscRun = ({int exit, String out, String err});

/// Both streams of [r].
String miscAll(MiscRun r) => '${r.out}${r.err}';

/// The skills' library above this package.
String get miscLib => p.join(codeSkills!, '_lib');

/// Whether gitleaks, git and grep are here (the release's real tools).
bool miscHas(String program) {
  try {
    return Process.runSync('which', [program]).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// Runs one of the area's commands in-process: [args] (the command and its
/// options) parsed by buildkit's parser with `-R` [root] when given, then
/// the executor without the traversal.
Future<MiscRun> runMisc(
  Map<String, String> env,
  List<String> args, {
  String? root,
  String? cwd,
  LocksProcessRunner? locksRunner,
  SkillReleasePull? pull,
  ({String platform, String exe})? platform,
  bool platformGiven = false,
  String? skillsLib,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final cli = CliArgParser(toolDefinition: buildkitTool).parse([
    if (root != null) ...['-R', root],
    ...args,
  ]);
  if (cli.argumentErrors.isNotEmpty) {
    return (exit: 1, out: '', err: cli.argumentErrors.join('\n'));
  }
  final CommandExecutor executor = switch (args.first) {
    ':skill-clone' => SkillCloneExecutor(
      out: out,
      err: err,
      environment: env,
      workingDirectory: cwd,
      skillsLib: skillsLib ?? miscLib,
      platform: platform,
      platformGiven: platformGiven,
    ),
    ':skill-release' => SkillReleaseExecutor(
      out: out,
      err: err,
      environment: env,
      workingDirectory: cwd,
      pull: pull,
      skillsLib: skillsLib ?? miscLib,
    ),
    ':skill-pull-binaries' => SkillPullBinariesExecutor(
      out: out,
      err: err,
      environment: env,
    ),
    _ => SkillAppLocksExecutor(
      out: out,
      err: err,
      environment: env,
      workingDirectory: cwd,
      locksRunner: locksRunner,
    ),
  };
  final result = await executor.executeWithoutTraversal(cli);
  return (exit: result.exitCode, out: '$out', err: '$err');
}

/// Runs the skill script [skill] in [cwd] with [env].
MiscRun runMiscScript(
  Map<String, String> env,
  String skill,
  List<String> args, {
  required String cwd,
}) {
  final r = Process.runSync(
    'bash',
    [p.join(codeSkills!, skill, '$skill.sh'), ...args],
    workingDirectory: cwd,
    environment: env,
  );
  return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
}

/// A pub runner for the tests: the command run with [stub] first on PATH,
/// its output as `:locks`' runner answers it.
LocksProcessRunner miscStubRunner(String stub, Map<String, String> env) =>
    (command, cwd) async {
      final path = '$stub:${env['PATH'] ?? ''}';
      final exe = File(p.join(stub, command.first)).existsSync()
          ? p.join(stub, command.first)
          : command.first;
      try {
        final r = await Process.run(
          exe,
          command.sublist(1),
          workingDirectory: cwd,
          environment: {...env, 'PATH': path},
        );
        return (r.exitCode, '${r.stderr}\n${r.stdout}');
      } on ProcessException catch (e) {
        return (127, e.message);
      }
    };

/// Writes the executable script [name] into [dir] with [body].
void miscStub(String dir, String name, String body) {
  final f = File(p.join(dir, name))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(body);
  Process.runSync('chmod', ['+x', f.path]);
}

/// git in [dir] with [env]; throws when it fails unless [check] is false.
ProcessResult miscGit(
  Map<String, String> env,
  String dir,
  List<String> args, {
  bool check = true,
}) {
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
String miscGitOut(Map<String, String> env, String dir, List<String> args) {
  final r = miscGit(env, dir, args, check: false);
  return r.exitCode == 0 ? '${r.stdout}'.trim() : '';
}
