/// The fixture of the fleet run's command tests (build_tom 04_wst2): a
/// fixture fleet of `make_fixture_repos.sh` (through the `fleet_status`
/// area's [FleetFixture]) with the skills linked into every host, a fleet
/// setup naming `hostN@fixture`, and the stand-in `ssh` of
/// fleet_fx_symmetric_code_convergence_test.dart: `ssh ... <hostN@fixture> <command>`
/// runs the command with the local bash in that host's tree, never leaving
/// this machine. It is on the PATH of every process (a sub-skill or
/// tom_fleet_status that calls ssh itself gets it) and the runner injected
/// into the commands maps `ssh` to it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_run/fleet_run_commands.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

import 'skill_fleet_status_fixture.dart';

export 'skill_fleet_status_fixture.dart'
    show FleetFixture, fleetSkills, fleetPython;

/// The stand-in ssh of fleet_fx_symmetric_code_convergence_test.dart.
const _standInSsh = r'''#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in
    -o) shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
dest="$1"; shift
host="${dest%@fixture}"
[ -n "${FIXTURE_SSH_HOSTS:-}" ] && [ -d "$FIXTURE_SSH_HOSTS/$host" ] || { echo "ssh: $dest: unknown host" >&2; exit 255; }
cd "$FIXTURE_SSH_HOSTS/$host" || exit 255
TOM_WS_ROOT="$FIXTURE_SSH_HOSTS/$host" exec bash -c "$*"
''';

/// A fixture fleet set up for fleet runs.
class FleetRunFixture {
  FleetRunFixture._(this.fx, this.bin, this.count);

  /// The fixture fleet.
  final FleetFixture fx;

  /// The folder holding the stand-in `ssh`.
  final String bin;

  /// How many hosts.
  final int count;

  /// The hosts' folder (it moves in the suffix cases).
  late String hosts = fx.hosts;

  /// The bare origins.
  String get remotes => fx.remotes;

  /// The root of host [n].
  String host(int n) => p.join(hosts, 'host$n');

  /// A fleet of [count] hosts, each with `.claude/skills` linked to the
  /// skills and a fleet setup naming every host `hostN@fixture`.
  static FleetRunFixture build({int count = 3}) {
    final fx = FleetFixture.build(count: count);
    final bin = p.join(fx.base.path, 'bin');
    Directory(bin).createSync();
    final ssh = File(p.join(bin, 'ssh'))..writeAsStringSync(_standInSsh);
    Process.runSync('chmod', ['+x', ssh.path]);
    final f = FleetRunFixture._(fx, bin, count);
    for (var n = 1; n <= count; n++) {
      final h = f.host(n);
      Directory(p.join(h, '.claude')).createSync();
      Link(p.join(h, '.claude', 'skills')).createSync(fleetSkills!);
      File(
        p.join(h, '.git', 'info', 'exclude'),
      ).writeAsStringSync('/.claude/\n', mode: FileMode.append);
    }
    f.writeRegistry(f.hosts);
    return f;
  }

  /// `write_registry <parent>`: `.tom/fleet.yaml` on every host, the roots
  /// `<parent>/hostN`.
  /// [builders]: every host `build: true` with the platform `plat<N>`;
  /// [extra]: more hosts, as fleet.yaml lines.
  void writeRegistry(
    String parent, {
    List<String>? into,
    bool builders = false,
    String extra = '',
  }) {
    final b = StringBuffer(
      '# A fixture fleet.\nversion: 1\ndriver: host1\nhosts:\n',
    );
    for (var m = 1; m <= count; m++) {
      b
        ..writeln('  - id: host$m')
        ..writeln('    hostnames: ["fixture-host$m"]')
        ..writeln('    ssh: host$m@fixture')
        ..writeln('    root: "${p.join(parent, 'host$m')}"')
        ..writeln('    shell: bash')
        ..writeln('    ai: true');
      if (builders) {
        b
          ..writeln('    build: true')
          ..writeln('    platform: plat$m');
      }
    }
    b.write(extra);
    for (final root in into ?? [for (var n = 1; n <= count; n++) host(n)]) {
      Directory(p.join(root, '.tom')).createSync(recursive: true);
      File(p.join(root, '.tom', 'fleet.yaml')).writeAsStringSync('$b');
    }
  }

  /// The environment of a run from [driver] with the ssh peers resolved in
  /// [sshHosts] (default [hosts]): the stand-in first on PATH, no progress
  /// log (`TOM_LOG_FILE` set), [extra] added.
  Map<String, String> envFor(
    String driver, {
    String? sshHosts,
    Map<String, String> extra = const {},
  }) => {
    ...fx.env,
    'PATH': '$bin:${fx.env['PATH']}',
    'FIXTURE_SSH_HOSTS': sshHosts ?? hosts,
    'TOM_WS_ROOT': driver,
    'TOM_LOG_FILE': p.join(fx.base.path, 'progress.log'),
    // Started from `dart test`, the hosts' buildkit writes its run records
    // into each host root's testlog/results/ (untracked files the dirty-work
    // preflight then stops on); the bash fixture's runs leave none.
    'TOM_NO_RUN_RECORD': '1',
    ...extra,
  }..remove('TOM_FR_FLEET_RUN');

  /// The runner the commands get: `ssh` is the stand-in; every process with
  /// exactly the environment given.
  FleetProcessRunner get runner =>
      (exe, args, {stdin, environment, workingDirectory}) async {
        try {
          final r = await Process.run(
            exe == 'ssh' ? p.join(bin, 'ssh') : exe,
            args,
            environment: environment,
            includeParentEnvironment: environment == null,
            workingDirectory: workingDirectory,
            stdoutEncoding: const Utf8Codec(allowMalformed: true),
            stderrEncoding: const Utf8Codec(allowMalformed: true),
          );
          return FleetProcessResult(r.exitCode, '${r.stdout}', '${r.stderr}');
        } on ProcessException catch (e) {
          return FleetProcessResult(-1, '', e.message);
        }
      };

  /// The stand-in ssh's path.
  String get ssh => p.join(bin, 'ssh');

  /// A commit of [file] in [repo] (`commit_file`).
  void commit(String repo, String file, String content, String message) {
    File(p.join(repo, file)).writeAsStringSync('$content\n');
    fx.git(repo, ['add', '--', file]);
    fx.git(repo, ['commit', '-q', '-m', message]);
  }

  /// HEAD of [repo], or ''.
  String head(String repo) {
    final r = Process.runSync('git', ['-C', repo, 'rev-parse', 'HEAD']);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : '';
  }

  /// origin's main of the remote [name].
  String originHead(String name) => fx.git(remotes, [
    '--git-dir',
    '$name.git',
    'rev-parse',
    'refs/heads/main',
  ]);

  /// The subjects on origin's main of [name].
  List<String> subjects(String name) => fx
      .git(remotes, ['--git-dir', '$name.git', 'log', '--format=%s', 'main'])
      .split('\n');

  /// `level <rel> <remote>`: every host and origin at the same commit.
  bool level(String rel, String remote) {
    final o = originHead(remote);
    return [
      for (var n = 1; n <= count; n++) head(p.join(host(n), rel)),
    ].every((h) => h == o);
  }

  /// `all_level`: the four diverged repositories level everywhere.
  bool allLevel() =>
      level('libs/lib', 'lib') &&
      level('code/app', 'app') &&
      level('code/app/inner', 'inner') &&
      level('.', 'root');

  /// `diverge`: the unpushed commits of the converge case.
  void diverge() {
    commit(
      p.join(host(1), 'libs/lib'),
      'from_host1.txt',
      'host1',
      'lib: host1',
    );
    commit(
      p.join(host(3), 'libs/lib'),
      'from_host3.txt',
      'host3',
      'lib: host3',
    );
    commit(
      p.join(host(2), 'code/app'),
      'from_host2.txt',
      'host2',
      'app: host2',
    );
    commit(
      p.join(host(3), 'code/app/inner'),
      'from_host3.txt',
      'host3',
      'inner: host3',
    );
    commit(host(2), 'notes_host2.txt', 'host2', 'root: host2');
  }

  /// Every diverged repository's head on every host.
  List<String> snapshot() => [
    for (var n = 1; n <= count; n++)
      for (final rel in ['.', 'libs/lib', 'code/app', 'code/app/inner'])
        head(p.join(host(n), rel)),
  ];

  /// Deletes the fixture.
  void dispose() => fx.dispose();
}

/// Runs buildkit in-process from [cwd] with the area's executors given
/// [env] and [runner]; stdout, stderr and the exit code.
Future<({int exit, String out, String err})> fleetRunBk(
  String cwd,
  List<String> args, {
  required Map<String, String> env,
  FleetProcessRunner? runner,
  String? skillsDir,
  String ssh = 'ssh',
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
        'skill-pull': SkillPullExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
          skillsDir: skillsDir,
        ),
        'skill-push': SkillPushExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
          skillsDir: skillsDir,
        ),
        'skill-reconcile': SkillReconcileExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
          skillsDir: skillsDir,
        ),
        'skill-full-reconcile': SkillFullReconcileExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
        ),
        'skill-full-reconcile-code': SkillFullReconcileCodeExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
        ),
        'skill-full-reconcile-ai': SkillFullReconcileAiExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
        ),
        'skill-create-all-binaries': SkillCreateAllBinariesExecutor(
          out: out,
          err: err,
          environment: env,
          runner: runner,
          ssh: ssh,
        ),
      },
      output: StringBuffer(),
      errorOutput: err,
    ).run(args);
    return (exit: result.exitCode, out: '$out', err: '$err');
  } finally {
    Directory.current = previous;
  }
}

/// The real tree's built `_ai` merge drivers (the AI layer's merge-driver
/// preflight needs them in each host's tom_binaries), or null.
final String? fleetRunMergeDriverBundle = () {
  final skills = fleetSkills;
  if (skills == null) return null;
  final real = p.dirname(p.dirname(skills));
  final f = File(
    p.join(
      real,
      'inhouse',
      'second_wind',
      'enterprise_flutter',
      'tom_agent_container',
      'tom_binaries',
      'merge_drivers',
      'ai_merge_drivers.cjs',
    ),
  );
  return f.existsSync() ? f.path : null;
}();
