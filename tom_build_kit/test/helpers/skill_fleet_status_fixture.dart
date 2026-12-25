/// The fixture of the `fleet_status` area's tests (build_tom 04_wst2): a
/// fixture fleet from the skills' `make_fixture_repos.sh` under a temporary
/// folder with its own git configuration, buildkit run in-process, and a
/// stand-in for ssh that never dials a host: it runs the remote command
/// with the local bash.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_status_commands.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

/// The fleet skills folder (`.claude/skills`) above this package, or null.
final String? fleetSkills = () {
  var dir = Directory.current.absolute.path;
  while (true) {
    final c = p.join(dir, '.claude', 'skills');
    if (File(
      p.join(c, '_lib', 'fixtures', 'make_fixture_repos.sh'),
    ).existsSync()) {
      return c;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}();

/// Whether the skills' Python helpers can run (python3 with PyYAML and
/// jsonschema): the parity cases need them.
final bool fleetPython = () {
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

/// A fixture fleet: its folders and the hermetic environment.
class FleetFixture {
  FleetFixture._(this.base, this.env, this.remotes, this.hosts, this.upPin);

  /// The temporary folder holding everything.
  final Directory base;

  /// The hermetic environment (own git configuration).
  final Map<String, String> env;

  /// `<dest>/remotes`: the bare origins.
  final String remotes;

  /// `<dest>/hosts`: one root per host.
  final String hosts;

  /// The pin of the upstream `up/up`.
  final String upPin;

  /// The root of host [n].
  String host(int n) => p.join(hosts, 'host$n');

  /// A fleet of [count] hosts.
  static FleetFixture build({int count = 1}) {
    final base = Directory(
      Directory.systemTemp.createTempSync('bk_fst_').resolveSymbolicLinksSync(),
    );
    final config = File(p.join(base.path, 'gitconfig'))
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
    }..remove('TOM_REPOS_HOST');
    env.remove('TOM_WS_ROOT');
    env.remove('TOM_FLEET_WS_SUFFIX');
    env.remove('TFS_NOW_OVERRIDE');
    final dest = p.join(base.path, 'fleet');
    final r = Process.runSync('bash', [
      p.join(fleetSkills!, '_lib', 'fixtures', 'make_fixture_repos.sh'),
      dest,
      '--hosts',
      '$count',
    ], environment: env);
    if (r.exitCode != 0) throw StateError('fixture: ${r.stderr}');
    final manifest = File(p.join(dest, 'manifest.env')).readAsStringSync();
    final pin = RegExp(
      r'^FIXTURE_UP_PIN=(\S+)$',
      multiLine: true,
    ).firstMatch(manifest)![1]!;
    return FleetFixture._(
      base,
      env,
      p.join(dest, 'remotes'),
      p.join(dest, 'hosts'),
      pin,
    );
  }

  /// git in [dir] with the hermetic environment (and [extra]); throws on
  /// failure.
  String git(String dir, List<String> args, {Map<String, String>? extra}) {
    final r = Process.runSync(
      'git',
      ['-c', 'protocol.file.allow=always', ...args],
      workingDirectory: dir,
      environment: {...env, ...?extra},
    );
    if (r.exitCode != 0) throw StateError('git $args in $dir: ${r.stderr}');
    return '${r.stdout}'.trim();
  }

  /// A commit on origin's [branch] of the repository [name] with author and
  /// committer date [secondsAgo] before [now] (`push_backdated`).
  void pushBackdated(
    String name,
    String branch,
    int secondsAgo,
    String file,
    int now,
  ) {
    final w = p.join(base.path, 'push_$name');
    if (!Directory(w).existsSync()) {
      git(base.path, [
        'clone',
        '-q',
        '--branch',
        branch,
        p.join(remotes, '$name.git'),
        w,
      ]);
    }
    File(p.join(w, file)).writeAsStringSync('$file\n');
    git(w, ['add', file]);
    final when = '@${now - secondsAgo} +0000';
    git(
      w,
      ['commit', '-q', '-m', file],
      extra: {'GIT_AUTHOR_DATE': when, 'GIT_COMMITTER_DATE': when},
    );
    git(w, ['push', '-q', 'origin', branch]);
  }

  /// Writes `<root>/.tom/fleet.yaml` with [hosts] (each `{id, ssh?, root,
  /// shell?, ai?, platform?}`), the driver `host1`.
  void fleetYaml(String root, List<Map<String, Object>> hosts) {
    final b = StringBuffer('version: 1\ndriver: host1\nhosts:\n');
    for (final h in hosts) {
      b.writeln('  - id: ${h['id']}');
      b.writeln('    hostnames: ["fixture-${h['id']}"]');
      if (h['ssh'] != null) b.writeln('    ssh: ${h['ssh']}');
      b.writeln('    root: ${h['root']}');
      b.writeln('    shell: ${h['shell'] ?? 'bash'}');
      b.writeln('    ai: ${h['ai'] ?? true}');
      if (h['platform'] != null) b.writeln('    platform: ${h['platform']}');
    }
    File(p.join(root, '.tom', 'fleet.yaml')).writeAsStringSync('$b');
  }

  /// Deletes the fixture.
  void dispose() {
    for (final d in [base, Directory('${host(1)}_old')]) {
      if (d.existsSync()) d.deleteSync(recursive: true);
    }
  }
}

/// A stand-in for ssh (and the local shell): `ssh ... <dest> <command>`
/// runs `<command>` with the local bash instead, `<dest>` must be in
/// [reachable] (else ssh fails, exit 255). The Git Bash launchers are
/// unwrapped: `& "...bash.exe" -lc "<cmd>"` runs `bash -c <cmd>`, `& "...
/// bash.exe" -s` runs `bash -s`. [calls] records every call.
class FleetStandInSsh {
  FleetStandInSsh({this.reachable = const {}, this.env, this.remoteEnv});

  /// The destinations that answer.
  final Set<String> reachable;

  /// The environment of the local commands.
  final Map<String, String>? env;

  /// The environment of the "remote" commands (default [env]).
  final Map<String, String>? remoteEnv;

  /// Every call: the executable and its arguments.
  final calls = <List<String>>[];

  /// The stdin of every call (null: none).
  final stdins = <String?>[];

  /// The runner to inject.
  Future<FleetProcessResult> call(
    String executable,
    List<String> arguments, {
    String? stdin,
    Map<String, String>? environment,
    String? workingDirectory,
  }) async {
    calls.add([executable, ...arguments]);
    stdins.add(stdin);
    if (executable != 'ssh') {
      return fleetRunProcess(
        executable,
        arguments,
        stdin: stdin,
        environment: env ?? environment,
      );
    }
    final command = arguments.last;
    final dest = arguments[arguments.length - 2];
    if (!reachable.contains(dest)) {
      return const FleetProcessResult(255, '', 'ssh: connect timed out');
    }
    const lc = r'& "C:\Program Files\Git\bin\bash.exe" -lc "';
    const s = r'& "C:\Program Files\Git\bin\bash.exe" -s';
    final List<String> args;
    if (command == s || command == 'bash -s') {
      args = ['-s'];
    } else if (command.startsWith(lc) && command.endsWith('"')) {
      args = ['-c', command.substring(lc.length, command.length - 1)];
    } else {
      args = ['-c', command];
    }
    return fleetRunProcess(
      'bash',
      args,
      stdin: stdin,
      environment: remoteEnv ?? env ?? environment,
    );
  }
}

/// Runs buildkit in-process with this area's executors given [stand] as the
/// process runner; stdout, stderr and the exit code.
Future<({int exit, String out, String err})> fleetBk(
  String cwd,
  List<String> args, {
  required Map<String, String> env,
  FleetStandInSsh? stand,
  int? now,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final previous = Directory.current;
  Directory.current = cwd;
  try {
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        ...createBuildkitExecutors(),
        'skill-fleet-status': SkillFleetStatusExecutor(
          out: out,
          err: err,
          runner: stand?.call,
          environment: env,
          now: now,
        ),
        'skill-fleet-verify': SkillFleetVerifyExecutor(
          out: out,
          err: err,
          runner: stand?.call,
          environment: env,
        ),
      },
      output: StringBuffer(),
    ).run(args);
    return (exit: result.exitCode, out: '$out', err: '$err');
  } finally {
    Directory.current = previous;
  }
}

/// Runs a script with bash: stdout, stderr, exit code.
({int exit, String out, String err}) fleetBash(
  List<String> args, {
  required Map<String, String> env,
  String? cwd,
}) {
  final r = Process.runSync(
    'bash',
    args,
    environment: env,
    workingDirectory: cwd,
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );
  return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
}

/// [script] piped into `bash -s` (with [env]): stdout with `\r` removed.
Future<String> fleetBashStdin(String script, Map<String, String> env) async =>
    (await fleetRunProcess(
      'bash',
      ['-s'],
      stdin: script,
      environment: env,
    )).stdout.replaceAll('\r', '');
