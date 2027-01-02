/// The stand-ins of the fleet run's engine tests (build_tom 04_wst2): the
/// four-host registry of fleet_fx_fleet_run_plan_test.dart and a [FleetRun] whose
/// network primitives are replaced (`stub_live`): the plan, the passes, the
/// ledger and the report are real; nothing leaves this machine.
library;

import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_run/fleet_run_commands.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

/// The registry of fleet_fx_fleet_run_plan_test.dart's `each_fleet_host` stand-in.
const fleetRunTestRegistry = <FleetHost>[
  FleetHost(
    id: 'mac1',
    ssh: 'me@10.20.30.7',
    root: '/Users/me/Code/myroot',
    ai: true,
    build: true,
    platform: 'darwin-arm64',
  ),
  FleetHost(
    id: 'linux2',
    ssh: 'user2@10.20.30.9',
    root: '/srv/fleet/myroot',
    ai: true,
    platform: 'linux-x64',
  ),
  FleetHost(
    id: 'linux1',
    ssh: 'user2@10.20.30.1',
    root: '/srv/fleet/myroot',
    ai: true,
    build: true,
    platform: 'linux-x64',
  ),
  FleetHost(
    id: 'win1',
    ssh: 'user3@10.20.30.6',
    root: '/c/work/myroot',
    shell: 'gitbash',
    build: true,
    platform: 'win32-x64',
  ),
];

/// A fleet run over [fleetRunTestRegistry] from mac1 with its output in
/// [out] / [err] (stdout / stderr).
class FleetRunTestBed {
  /// A bed; [options] default the script's `reset_run`.
  FleetRunTestBed({FleetRunOptions? options, this.driverRoot})
    : options =
          options ?? const FleetRunOptions(from: 'mac1', noStaleness: true);

  /// The settings.
  final FleetRunOptions options;

  /// The driver's root (`tom_root`).
  final String? driverRoot;

  /// stdout.
  final out = StringBuffer();

  /// stderr.
  final err = StringBuffer();

  /// Both, stdout first.
  String get all => '$out$err';

  /// The log of the run.
  SkillLog get log => SkillLog(
    out: out,
    err: err,
    dryRun: options.dryRun,
    quiet: options.quiet,
  );

  /// The real engine (dry runs, the suffix renderings); with
  /// [processes] it starts real local processes (never ssh: no peer is
  /// run), else every process is refused.
  FleetRun real({Map<String, String>? environment, bool processes = false}) =>
      FleetRun(
        options: options,
        log: log,
        registry: fleetRunTestRegistry,
        localId: 'mac1',
        driverRoot: driverRoot,
        environment: environment,
        runner: processes ? null : fleetRunNoProcess,
      );

  /// The engine with its network primitives replaced.
  StubbedFleetRun stubbed() => StubbedFleetRun(this);
}

/// `stub_live`: the primitives that would leave this machine replaced.
class StubbedFleetRun extends FleetRun {
  /// A stubbed run of [bed].
  StubbedFleetRun(FleetRunTestBed bed)
    : super(
        options: bed.options,
        log: bed.log,
        registry: fleetRunTestRegistry,
        localId: 'mac1',
        driverRoot: bed.driverRoot,
        runner: fleetRunNoProcess,
      );

  /// The ids offline (`OFFLINE`, default linux2).
  Set<String> offline = {'linux2'};

  /// `sub@id#<call number>` that fails (`FAIL_ON`).
  Set<String> failOn = {};

  /// What the dirty-work preflight answers (`DIRTY_RC`).
  int dirtyRc = 0;

  /// Whether the busy preflight finds a peer writing (its ids refused).
  Set<String> busy = {};

  /// A `TOM_CONFLICT` line `sub@id` prints in a pass.
  Map<String, String> conflictOn = {};

  /// The targets recorded (`head`, `origin`).
  final targets = <String>[];

  /// The sub-skill calls with their flags (`sub@id flags`).
  final withFlags = <String>[];

  /// The sub-skill calls (`CALLS`), and `sweep`.
  final calls = <String>[];

  /// How often the dirty-work preflight ran.
  int dirtyCalls = 0;

  /// How often the todo-corpus sweep ran.
  int sweeps = 0;

  @override
  Future<bool> vpnPreflight() async {
    vpnState = 'up';
    vpnDetail = 'stand-in';
    return true;
  }

  @override
  Future<bool> reachable(FleetHost h) async => !offline.contains(h.id);

  @override
  Future<int> runOnHost(
    FleetHost h,
    String sub, [
    List<String> flags = const [],
    SkillLog? via,
    StringBuffer? capture,
  ]) async {
    calls.add('$sub@${h.id}');
    withFlags.add('$sub@${h.id} ${flags.join(' ')}'.trimRight());
    if (conflictOn['$sub@${h.id}'] case final line?) capture?.writeln(line);
    return failOn.contains('$sub@${h.id}#${calls.length}') ? 1 : 0;
  }

  @override
  Future<String> probeHead(FleetHost h, String subpath) async => 'abc1234';

  @override
  Future<List<String>> probeWorkspaces(FleetHost h, List<String> paths) async =>
      [for (final _ in paths) 'abc1234'];

  @override
  Future<bool> mergeDriverPreflight(String layer) async => true;

  @override
  Future<void> skillDriftPreflight() async {}

  @override
  Future<bool> busyPreflight() async {
    preflightRefused = [
      for (final i in plan.order)
        if (busy.contains(plan.hosts[i].id)) plan.hosts[i].id,
    ];
    return preflightRefused.isEmpty;
  }

  @override
  Future<bool> recordTargets(String mode, [String? previous]) async {
    targets.add(mode);
    targetsFile = 'ztmp/targets_$mode.tsv';
    peerFlags = ['--targets=$targetsFile'];
    calls.add('target:$mode');
    return true;
  }

  @override
  Future<int> dirtyPreflight(String skill) async {
    dirtyCalls++;
    return dirtyRc;
  }

  @override
  Future<void> advisoryTodoCorpus() async {
    sweeps++;
    calls.add('sweep');
  }
}

/// A [FleetProcessRunner] that refuses every process.
Future<FleetProcessResult> fleetRunNoProcess(
  String executable,
  List<String> arguments, {
  String? stdin,
  Map<String, String>? environment,
  String? workingDirectory,
}) async => throw StateError('no process: $executable $arguments');
