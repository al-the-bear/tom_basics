/// The fleet run: the port of `.claude/skills/_lib/fleet_run_lib.sh`
/// (build_tom 04_wst2) — a single-host sub-skill driven on EVERY host of
/// `.tom/fleet.yaml`, over the VPN, by the symmetric double round-trip.
///
/// [FleetRun] is the public engine. One instance is one run (its ledger and
/// notes span every plan it builds, so a composite has ONE report):
///
/// * the plan ([FleetRun.buildPlan], `_fr_build_plan`): the registry,
///   `--hosts`, the VPN preflight, the reachability sweep, the online /
///   offline split and the plan printed before the walk, the staleness
///   preflight;
/// * the preflights: the test-tree guard on every host, skill drift
///   (advisory), merge drivers (blocks), uncommitted work (exit 3 with ONE
///   decision document; `--dirty=hold`);
/// * the passes ([FleetRun.runPass], [FleetRun.symmetricPasses]), the
///   convergence check ([FleetRun.convergenceReport]), the per-host report
///   ([FleetRun.runReport]);
/// * the todo-corpus sweep once on the driver after an AI layer's passes;
/// * for `tom_create_all_binaries`: the builder election
///   ([FleetRun.electBuilders]), a plain command on a host
///   ([FleetRun.runCmdOnHost], [FleetRun.captureCmdOnHost]) and the build
///   watchdog (`watchdogSeconds` of [FleetRun.runCmdOnHost];
///   [fleetRunWithWatchdog]).
///
/// The entrypoints are [FleetRun.run] (`tom_fleet_run`) and
/// [FleetRun.runComposite] (`tom_fleet_run_composite`).
///
/// **On each host the sub-skill runs as the script does today**: the
/// host's own skill script `<root>/.claude/skills/<sub>/<sub>.sh`, started
/// with `bash` (the driver's row locally, a peer's over ssh after `cd`
/// into its root), with `TOM_FR_FLEET_RUN=1` in the command line. The
/// script there may be a one-line `exec buildkit :skill-<name>`, or the
/// bash skill of a host whose buildkit predates the port: both work, and a
/// host with an older buildkit is never handed a command it does not know.
///
/// Every process goes through the walk's [FleetProcessRunner] (probes,
/// captured output) or a [FleetRunStreamer] (what streams to the
/// terminal); a test injects them, and no real host is dialled.
library;

import 'dart:convert';
import 'dart:io';

import '../ai/ai_drift.dart' as ai;
import '../ai/ai_todo_corpus.dart' show AiTodoCorpus;
import '../code/skill_git.dart' show SkillGit;
import '../code/skill_log.dart';
import '../dirty/dirty_doc.dart' show dwCovered, dwReadScan;
import '../dirty/dirty_preflight.dart';
import '../fleet_status/fleet_skill_support.dart' show fleetPadRight;
import '../fleet_status/fleet_verify_verdicts.dart' show fleetSweepVerdict;
import '../fleet_status/fleet_walk.dart';
import '../skill_repos.dart' show SkillReposQuery;
import 'fleet_run_decisions.dart';
import 'fleet_run_process.dart';

/// The local IPv4 addresses of this machine (`_fr_local_ipv4_addrs`); an
/// empty list means "could not enumerate" (UNKNOWN, never DOWN).
typedef FleetRunLocalAddresses = Future<List<String>> Function();

/// The todo-corpus sweep (`tom_check_todo_corpus <ai dir> <root>`): its
/// output, stdout and stderr together. The sweep itself belongs to the
/// area `ai`; the fleet run only reads its verdict ([fleetSweepVerdict]).
typedef FleetRunTodoCorpusSweep = Future<String> Function(
  String aiDir,
  String root,
);

/// One plan (`FR_*`): the hosts of this layer (their roots as this run uses
/// them: the test roots under `TOM_FLEET_WS_SUFFIX`), the walk order
/// (driver first, then the reachable peers; indexes into [hosts]) and the
/// unreachable ones.
class FleetRunPlan {
  /// A plan.
  FleetRunPlan({
    required this.me,
    List<FleetHost>? hosts,
    List<int>? order,
    List<String>? unreachable,
  }) : hosts = hosts ?? [],
       order = order ?? [],
       unreachable = unreachable ?? [];

  /// The id this machine goes by (`FR_ME`).
  final String me;

  /// The hosts of the plan in registry order (`FR_IDS`, `FR_SSHS`, ...).
  final List<FleetHost> hosts;

  /// The walk order (`FR_ORDER`).
  final List<int> order;

  /// The ids of the peers that did not answer (`FR_UNREACHABLE`).
  final List<String> unreachable;

  /// Whether the driver is a host of the plan (`FR_HAVE_LOCAL`).
  bool get haveLocal => order.any((i) => hosts[i].id == me);

  /// The hosts walked, in order.
  List<FleetHost> get online => [for (final i in order) hosts[i]];

  /// Whether the host at [index] is walked (`_fr_in_plan`).
  bool inPlan(int index) => order.contains(index);
}

/// How a process runs on a host: the executable and its arguments, the
/// environment and folder, the `DRY-RUN` line, or the error that stops it.
typedef FleetRunCall = ({
  String executable,
  List<String> arguments,
  Map<String, String> environment,
  String? workingDirectory,
  String dryLine,
  String? error,
});

/// The fleet run (see the library comment).
class FleetRun {
  /// A run over [registry] (every host of `.tom/fleet.yaml`, registry
  /// roots) as the host [localId] (`_fr_local_id`: `--from`, else
  /// `current_machine`).
  ///
  /// * [driverRoot]: the root this process runs in (`tom_root`); the
  ///   driver's row works there (unless test roots), and the preflights,
  ///   the decision document and the `_ai` sweep read it.
  /// * [host]: the machine whose entries of repos.yaml are read (default
  ///   [localId]).
  /// * [runner]: the walk's process runner (default the real one); with it
  ///   and no [streamer], the streamed output goes through it too.
  /// * [environment]: what every process runs with (default this
  ///   process's).
  /// * [ssh]: the ssh client (default `ssh`; a test's stand-in).
  /// * [localAddresses], [todoCorpusSweep], [now]: tests.
  FleetRun({
    required this.options,
    required this.log,
    required this.registry,
    required this.localId,
    this.driverRoot,
    String? host,
    FleetProcessRunner? runner,
    FleetRunStreamer? streamer,
    this.environment,
    FleetRunLocalAddresses? localAddresses,
    FleetRunTodoCorpusSweep? todoCorpusSweep,
    this.now,
    String ssh = 'ssh',
  }) : host = host ?? localId,
       walk = FleetWalk(
         localId: localId,
         runner: runner,
         ssh: ssh,
         sshOptions: fleetRunSshOptions,
         sshOptionsStdin: [
           for (final o in fleetRunSshOptions)
             if (o != '-n') o,
         ],
         environment: environment,
       ),
       _streamRunner = runner,
       _streamerOverride = streamer,
       streamer =
           streamer ??
           (runner != null
               ? fleetRunStreamerOf(runner, log.out, log.err)
               : fleetRunStreamProcess(log.out, log.err)),
       _localAddresses = localAddresses ?? fleetRunLocalIpv4Addrs,
       _sweep = todoCorpusSweep;

  /// The settings of the run.
  final FleetRunOptions options;

  /// The run's log (`tom_log`).
  final SkillLog log;

  /// Every host of the registry, in file order, with its registry root.
  final List<FleetHost> registry;

  /// The id this machine goes by.
  final String localId;

  /// The root this process runs in, or null.
  final String? driverRoot;

  /// The machine whose repos.yaml entries are read.
  final String host;

  /// The environment of every process (null: this process's).
  final Map<String, String>? environment;

  /// The walk the probes and the ssh arguments come from.
  final FleetWalk walk;

  /// What streams a sub-skill's or a build's output.
  final FleetRunStreamer streamer;

  final FleetProcessRunner? _streamRunner;
  final FleetRunStreamer? _streamerOverride;

  /// A streamer onto [out] and [err] (another log's sinks, e.g. a builder's
  /// prefixed lines): the injected streamer when there is one, else one
  /// through the injected runner, else real processes.
  FleetRunStreamer streamerOn(StringSink out, StringSink err) =>
      _streamerOverride ??
      (_streamRunner != null
          ? fleetRunStreamerOf(_streamRunner, out, err)
          : fleetRunStreamProcess(out, err));

  /// Now (the decision document's name).
  final DateTime? now;

  final FleetRunLocalAddresses _localAddresses;
  final FleetRunTodoCorpusSweep? _sweep;

  /// The run ledger: one row per registry host, for the whole run.
  final ledger = FleetRunLedger();

  /// The advisory notes of the run.
  final notes = FleetRunNotes();

  /// The current plan (empty until [buildPlan]).
  late FleetRunPlan plan = FleetRunPlan(me: localId);

  /// The hosts whose sub-skill failed in the last [runPass]
  /// (`FR_PASS_FAILED`).
  List<String> passFailed = [];

  /// The hosts a blocking preflight refused (`FR_PREFLIGHT_REFUSED`).
  List<String> preflightRefused = [];

  /// The VPN state: up, down, unknown, bypassed or dry-run
  /// (`_FR_VPN_STATE`), and its detail.
  String vpnState = 'unknown';

  /// `_FR_VPN_DETAIL`.
  String vpnDetail = '';
  bool _vpnChecked = false;
  bool _stalenessUnmeasured = false;

  /// Each host's workspaces as the convergence check found them
  /// (`FR_WS_*`): host, workspace path, short HEAD / `absent` / `?`.
  List<({String host, String path, String head})> workspaceHeads = [];

  Map<String, String> get _env => environment ?? Platform.environment;

  /// `_fr_who`: the skill that drives.
  String get who => options.skillName;

  /// Whether [h] is the host this run drives from.
  bool isLocal(FleetHost h) => h.id == localId;

  /// `_fr_local_root <plan root>`: where the driver's row runs — this
  /// process's root, or with test roots the plan's.
  String localRoot(String planRoot) {
    final r = planRoot.endsWith('/')
        ? planRoot.substring(0, planRoot.length - 1)
        : planRoot;
    return options.suffix.isNotEmpty ? r : (driverRoot ?? planRoot);
  }

  String _testEnv(String root) =>
      fleetRunTestEnv(root, options.suffix, options.testGitconfig);

  String _testEnvExport(String root) =>
      fleetRunTestEnvExport(root, options.suffix, options.testGitconfig);

  Map<String, String> _testVars(String root) => options.suffix.isEmpty
      ? const {}
      : {
          'TOM_WS_ROOT': root,
          'GIT_CONFIG_GLOBAL': fleetRunTestGitconfig(
            root,
            options.testGitconfig,
          ),
        };

  // --- running on a host ----------------------------------------------------

  /// How the sub-skill [sub] runs on [h] with [flags] (`_fr_run_on_host`):
  /// the driver's row
  /// `TOM_FR_FLEET_RUN=1 TOM_FR_ROLE=driver bash <root>/.claude/skills/<sub>/<sub>.sh <flags>`
  /// (with the test root's environment); a peer the same with
  /// `TOM_FR_ROLE=peer` (repo_skills.md § 2.4, rule 4) after `cd '<root>'`
  /// over ssh, inside the Git Bash launcher on a `gitbash` host.
  FleetRunCall subSkillCall(FleetHost h, String sub, List<String> flags) {
    final f = flags.join(' ');
    if (isLocal(h)) {
      final lroot = localRoot(h.root);
      final lscript = '$lroot/.claude/skills/$sub/$sub.sh';
      final ok = _executable(lscript);
      return (
        executable: 'bash',
        arguments: [lscript, ...flags],
        environment: {
          ..._env,
          ..._testVars(lroot),
          'TOM_FR_FLEET_RUN': '1',
          'TOM_FR_ROLE': 'driver',
        },
        workingDirectory: null,
        dryLine:
            'DRY-RUN [${h.id} local]: ${_testEnv(lroot)}TOM_FR_FLEET_RUN=1 '
            'TOM_FR_ROLE=driver bash $lscript $f',
        error: ok ? null : '${h.id}: local sub-skill not executable: $lscript',
      );
    }
    final script = '${h.root}/.claude/skills/$sub/$sub.sh';
    final inner =
        "cd '${h.root}' && ${_testEnv(h.root)}TOM_FR_FLEET_RUN=1 "
        "TOM_FR_ROLE=peer bash '$script' $f";
    return _sshCall(h, inner);
  }

  /// How the plain command [cmd] runs on [h] with its root as the folder
  /// (`_fr_run_cmd_on_host`): the caller tailors [cmd] to the host's shell.
  FleetRunCall commandCall(FleetHost h, String cmd) {
    if (isLocal(h)) {
      final lroot = localRoot(h.root);
      final texp = _testEnvExport(lroot);
      return (
        executable: 'bash',
        arguments: ['-c', '$texp$cmd'],
        environment: _env,
        workingDirectory: lroot,
        dryLine: "DRY-RUN [${h.id} local]: ( cd '$lroot' && $texp$cmd )",
        error: null,
      );
    }
    return _sshCall(h, "cd '${h.root}' && ${_testEnvExport(h.root)}$cmd");
  }

  FleetRunCall _sshCall(FleetHost h, String inner) {
    final args = walk.sshArguments(h, inner);
    return (
      executable: walk.ssh,
      arguments: args,
      environment: _env,
      workingDirectory: null,
      dryLine: 'DRY-RUN [${h.id} ssh ${h.ssh}]: ${args.last}',
      error: null,
    );
  }

  /// Runs [call] with its output streamed; under the dry run only its
  /// `DRY-RUN` line. [watchdogSeconds] > 0 puts it under the watchdog
  /// labelled [label] (124 when it fired). [via] logs and streams through
  /// another log than the run's (default [log]).
  Future<int> runCall(
    FleetRunCall call, {
    int watchdogSeconds = 0,
    String label = '',
    SkillLog? via,
    StringBuffer? capture,
  }) async {
    final l = via ?? log;
    if (options.dryRun) {
      l.info(call.dryLine);
      return 0;
    }
    if (call.error != null) {
      l.error(call.error!);
      return 1;
    }
    final out = via?.out ?? log.out;
    final stream = capture != null
        ? streamerOn(_TeeSink(out, capture), via?.err ?? log.err)
        : via == null
        ? streamer
        : streamerOn(via.out, via.err);
    return fleetRunWithWatchdog(
      watchdogSeconds,
      label,
      (kill) => stream(
        call.executable,
        call.arguments,
        environment: call.environment,
        workingDirectory: call.workingDirectory,
        kill: kill,
      ),
      warn: l.warn,
    );
  }

  /// Runs [call] and answers what it printed (the script's `$( ... )`);
  /// under the dry run the `DRY-RUN` line it would log, as its stdout.
  Future<FleetProcessResult> captureCall(FleetRunCall call) async {
    if (options.dryRun) {
      return FleetProcessResult(
        0,
        options.quiet ? '' : '[info] ${call.dryLine}\n',
      );
    }
    if (call.error != null) {
      return FleetProcessResult(1, '', '[err]  ${call.error}\n');
    }
    final r = await walk.runner(
      call.executable,
      call.arguments,
      environment: call.environment,
      workingDirectory: call.workingDirectory,
    );
    return FleetProcessResult(
      r.exitCode < 0 ? 127 : r.exitCode,
      r.stdout,
      r.stderr,
    );
  }

  /// `_fr_run_on_host <id> <ssh> <root> <shell> <sub> [flags...]`, its
  /// output streamed; the exit code.
  Future<int> runOnHost(
    FleetHost h,
    String sub, [
    List<String> flags = const [],
    SkillLog? via,
    StringBuffer? capture,
  ]) => runCall(subSkillCall(h, sub, flags), via: via, capture: capture);

  /// `$(_fr_run_on_host ...)`: the sub-skill's captured output.
  Future<FleetProcessResult> captureOnHost(
    FleetHost h,
    String sub, [
    List<String> flags = const [],
  ]) => captureCall(subSkillCall(h, sub, flags));

  /// `_fr_run_cmd_on_host <id> <ssh> <root> <shell> <cmd>`, streamed; with
  /// [watchdogSeconds] > 0 under the build watchdog
  /// (`_fr_run_with_watchdog <budget> <label> _fr_run_cmd_on_host ...`).
  Future<int> runCmdOnHost(
    FleetHost h,
    String cmd, {
    int watchdogSeconds = 0,
    String? label,
    SkillLog? via,
  }) => runCall(
    commandCall(h, cmd),
    watchdogSeconds: watchdogSeconds,
    label: label ?? h.id,
    via: via,
  );

  /// `$(_fr_run_cmd_on_host ... 2>&1)`: the command's captured output.
  Future<FleetProcessResult> captureCmdOnHost(FleetHost h, String cmd) =>
      captureCall(commandCall(h, cmd));

  static bool _executable(String path) {
    final s = FileStat.statSync(path);
    return s.type == FileSystemEntityType.file && s.mode & 0x49 != 0;
  }

  // --- probes ---------------------------------------------------------------

  /// `_fr_reachable <dest> <shell>`: whether a one-shot `echo TOM_FR_OK`
  /// answers.
  Future<bool> reachable(FleetHost h) async {
    final r = await walk.runner(
      walk.ssh,
      walk.sshArguments(h, 'echo $fleetRunReachableMarker'),
      environment: _env,
    );
    return r.stdout.contains(fleetRunReachableMarker);
  }

  /// `_fr_probe_head <id> <ssh> <root> <shell> <subpath>`: the short HEAD of
  /// the root ([subpath] '') or of `<root>/<subpath>`, or `?`.
  Future<String> probeHead(FleetHost h, String subpath) async {
    final FleetProcessResult r;
    if (isLocal(h)) {
      final lroot = localRoot(h.root);
      final lpath = subpath.isEmpty ? lroot : '$lroot/$subpath';
      r = await walk.runner('git', [
        '-C',
        lpath,
        'rev-parse',
        '--short',
        'HEAD',
      ], environment: _env);
    } else {
      final path = subpath.isEmpty ? h.root : '${h.root}/$subpath';
      r = await walk.runner(
        walk.ssh,
        walk.sshArguments(h, "git -C '$path' rev-parse --short HEAD"),
        environment: _env,
      );
    }
    final out = r.stdout.replaceAll('\r', '').trim();
    return out.isEmpty ? '?' : out;
  }

  /// `_fr_probe_workspaces <id> <ssh> <root> <shell> <workspace>...`: per
  /// workspace its short HEAD there, `absent`, or `?` (no answer); one
  /// round-trip per host.
  Future<List<String>> probeWorkspaces(FleetHost h, List<String> paths) async {
    final root = isLocal(h) ? localRoot(h.root) : h.root;
    final cmd = StringBuffer();
    for (final ws in paths) {
      cmd.write(
        "if test -e '$root/$ws/.git'; then git -C '$root/$ws' rev-parse "
        "--short HEAD 2>/dev/null || echo '?'; else echo absent; fi; ",
      );
    }
    final FleetProcessResult r = isLocal(h)
        ? await walk.runner('bash', ['-c', '$cmd'], environment: _env)
        : await walk.runner(
            walk.ssh,
            walk.sshArguments(h, '$cmd'),
            environment: _env,
          );
    final lines = [
      for (final l in r.stdout.replaceAll('\r', '').split('\n'))
        if (l.isNotEmpty) l,
    ];
    if (lines.length != paths.length) return [for (final _ in paths) '?'];
    return lines;
  }

  // --- the VPN preflight ----------------------------------------------------

  /// `_fr_vpn_preflight`: false (after the refusal) only when the VPN is
  /// positively down on this machine; memoised per run.
  Future<bool> vpnPreflight() async {
    if (_vpnChecked) return vpnState != 'down';
    _vpnChecked = true;
    if (options.dryRun) {
      vpnState = 'dry-run';
      vpnDetail = 'not probed (--dry-run)';
      return true;
    }
    if (options.noVpnCheck) {
      vpnState = 'bypassed';
      vpnDetail = 'check skipped (--no-vpn-check)';
      log.warn(
        '  VPN check bypassed (--no-vpn-check) — unreachable peers will be '
        'skipped silently',
      );
      return true;
    }
    final prefix = fleetRunVpnPrefix([
      for (final h in registry)
        if (h.ssh.isNotEmpty) h.ssh,
    ]);
    if (prefix == null) {
      vpnState = 'unknown';
      vpnDetail = 'no IPv4 destination in the registry';
      log.warn(
        '  VPN check skipped — no fleet_hosts destination is an IPv4 literal',
      );
      return true;
    }
    final addrs = await _localAddresses();
    final v = fleetRunVpnVerdict(prefix, addrs);
    switch (v.verdict) {
      case FleetRunVpn.up:
        vpnState = 'up';
        vpnDetail = 'local ${v.address} in ${prefix}0/24';
        log.info('  VPN up — this machine holds ${v.address} in ${prefix}0/24');
        return true;
      case FleetRunVpn.unknown:
        vpnState = 'unknown';
        vpnDetail = 'could not enumerate local addresses';
        log.warn(
          '  VPN check inconclusive — no ip/ifconfig/ipconfig to enumerate '
          'local addresses; continuing',
        );
        return true;
      case FleetRunVpn.down:
        vpnState = 'down';
        vpnDetail = 'no local address in ${prefix}0/24';
        _vpnDown(prefix, addrs);
        return false;
    }
  }

  void _vpnDown(String prefix, List<String> addrs) {
    final found = addrs.where((a) => a.isNotEmpty).join(' ');
    for (final line in [
      '$who: the fleet VPN is DOWN on this machine ($localId)',
      '  No local interface holds an address in the fleet subnet ${prefix}0/24.',
      '  Found instead: ${found.isEmpty ? 'none' : found}',
      '  Every fleet host is dialled over the OpenVPN tunnel at ${prefix}x, so '
          'with the tunnel',
      '  down all peers are unreachable and this run would sync only this '
          'machine —',
      '  then report it as CONVERGED. Refusing to start on that false green.',
      '  Bring the VPN up, then re-run:',
      '    macOS   — connect the profile in Tunnelblick / OpenVPN Connect',
      '    Linux   — sudo systemctl start openvpn-client@<profile>  (or: sudo '
          'openvpn --config <profile>.ovpn)',
      '    Windows — connect the profile in OpenVPN GUI / OpenVPN Connect',
      '  If you really do mean to operate on this machine alone, pass '
          '--no-vpn-check.',
    ]) {
      log.error(line);
    }
  }

  // --- the plan ---------------------------------------------------------------

  /// `_fr_build_plan <ai_only>`: the plan of one layer ([aiOnly]: only the
  /// hosts with `ai: true`). False (after its error line) when the VPN is
  /// down, no host is left, none is reachable, or `--strict` met an
  /// unreachable peer.
  Future<bool> buildPlan(bool aiOnly) async {
    if (!await vpnPreflight()) return false;
    plan = FleetRunPlan(me: localId);
    for (final h in registry) {
      if (options.hosts.isNotEmpty && !options.wanted(h.id)) {
        ledger.result(h.id, 'skipped');
        log.info('  skip ${h.id} — not named by --hosts ${options.hosts}');
        continue;
      }
      if (aiOnly && !h.ai) {
        ledger.result(h.id, 'skipped');
        log.info('  skip ${h.id} — host flagged ai:false (no _ai mounts)');
        continue;
      }
      plan.hosts.add(
        _withRoot(h, fleetRunSuffixedRoot(h.root, options.suffix)),
      );
    }
    if (plan.hosts.isEmpty) {
      log.error('$who: no hosts in fleet_hosts registry');
      return false;
    }
    await _sweepReachability();
    _networkStatus();
    printPlan();
    await stalenessPreflight(aiOnly);
    if (plan.order.isEmpty) {
      log.error('$who: no reachable hosts');
      return false;
    }
    if (plan.unreachable.isNotEmpty && options.strict) {
      log.error(
        '$who: strict mode — ${plan.unreachable.length} host(s) unreachable '
        '(${plan.unreachable.join(' ')}); aborting',
      );
      return false;
    }
    return true;
  }

  static FleetHost _withRoot(FleetHost h, String root) => FleetHost(
    id: h.id,
    ssh: h.ssh,
    root: root,
    shell: h.shell,
    ai: h.ai,
    build: h.build,
    platform: h.platform,
  );

  Future<void> _sweepReachability() async {
    for (var i = 0; i < plan.hosts.length; i++) {
      if (plan.hosts[i].id == plan.me) {
        plan.order.add(i);
        ledger.net(plan.hosts[i].id, 'local');
      }
    }
    if (!plan.haveLocal) {
      log.warn(
        "  driver '${plan.me}' is not in the registry (or filtered out) — "
        'running peers only',
      );
    }
    for (var i = 0; i < plan.hosts.length; i++) {
      final h = plan.hosts[i];
      if (h.id == plan.me) continue;
      if (options.dryRun || await reachable(h)) {
        plan.order.add(i);
        ledger.net(h.id, 'online');
      } else {
        plan.unreachable.add(h.id);
        ledger.net(h.id, 'offline');
        log.warn('  unreachable — skipping: ${h.id} (${h.ssh})');
      }
    }
  }

  void _networkStatus() {
    final online = [for (final h in plan.online) h.id];
    final off = plan.unreachable;
    log.info(
      '  network: ${online.length} online '
      '(${online.isEmpty ? 'none' : online.join(' ')})'
      '${off.isEmpty ? '' : ', ${off.length} offline (${off.join(' ')})'}',
    );
  }

  /// `_fr_print_plan`: one line per host the run will walk, with the root
  /// it will work in, before the walk.
  void printPlan() {
    for (final h in plan.online) {
      final local = h.id == plan.me;
      log.info(
        '  plan: ${h.id} (${local ? 'local' : 'ssh ${h.ssh}'}) root '
        '${local ? localRoot(h.root) : h.root}',
      );
    }
    if (options.suffix.isNotEmpty) {
      log.warn(
        '  TEST ROOTS: TOM_FLEET_WS_SUFFIX=${options.suffix} — every host is '
        'walked in its test root, with GIT_CONFIG_GLOBAL=<test folder>/'
        '${options.testGitconfig}',
      );
    }
  }

  /// `_fr_elect_builders` on the current plan: one builder per binaries
  /// platform ([fleetRunElectBuilders]); `elected[i]` refers to
  /// `plan.hosts[i]`.
  FleetRunElection electBuilders() => fleetRunElectBuilders([
    for (final h in plan.hosts)
      (id: h.id, build: h.build, platform: h.platform),
  ], plan.order.toSet());

  // --- the preflights -------------------------------------------------------

  /// `_fr_staleness_preflight <ai_only>`: how far behind each host is before
  /// the run (advisory): `tom_fleet_status --layer <code|ai> --findings`
  /// on the driver; a stub note when that skill does not exist.
  Future<void> stalenessPreflight(bool aiOnly) async {
    if (options.noStaleness || options.dryRun || _stalenessUnmeasured) return;
    final ws = driverRoot ?? '';
    final script = '$ws/.claude/skills/tom_fleet_status/tom_fleet_status.sh';
    if (!_executable(script)) {
      _stalenessUnmeasured = true;
      log.warn(
        '  staleness preflight: NOT MEASURED - tom_fleet_status does not '
        'exist yet',
      );
      notes.add(
        'staleness: not measured (tom_fleet_status does not exist yet) - how '
        'far behind the hosts were when this run started is unknown',
      );
      return;
    }
    final layer = aiOnly ? 'ai' : 'code';
    log.step(
      '  staleness preflight (--layer $layer) — how far behind is the fleet '
      'right now?',
    );
    String? findings = '$ws/ztmp/fleet_staleness_$pid.tsv';
    try {
      Directory('$ws/ztmp').createSync(recursive: true);
    } on FileSystemException {
      findings = null;
    }
    await streamer('bash', [
      script,
      '--layer',
      layer,
      if (findings != null) ...['--findings', findings],
    ], environment: _env);
    if (findings == null) return;
    final f = File(findings);
    if (f.existsSync()) {
      fleetRunStalenessNotes(f.readAsStringSync()).forEach(notes.add);
      f.deleteSync();
    }
  }

  /// `_fr_skill_drift_preflight`: warns (never fails) when a host's root
  /// HEAD differs from the driver's: a BOOTSTRAP run of changed skills.
  Future<void> skillDriftPreflight() async {
    if (options.dryRun) return;
    var driverHead = '';
    final pairs = <(String, String)>[];
    for (final h in plan.online) {
      final head = await probeHead(h, '');
      if (h.id == localId) {
        driverHead = head;
      } else {
        pairs.add((h.id, head));
      }
    }
    if (driverHead.isEmpty || driverHead == '?') return;
    final drifted = fleetRunSkillDriftList(driverHead, pairs);
    if (drifted.isEmpty) return;
    log.warn(
      "$who: PRE-FLIGHT — the root's HEAD differs on ${drifted.length} "
      'host(s) vs driver $localId=$driverHead:',
    );
    for (final line in drifted) {
      log.warn('    $line');
    }
    log
      ..warn(
        '  Each host runs the reconcile skills checked out on IT at run start. '
        'If the skills',
      )
      ..warn(
        '  themselves just changed this is a BOOTSTRAP run (F22): peers execute '
        'their current',
      )
      ..warn(
        '  copy this pass; the new behaviour fully takes effect only after the '
        'first pass delivers the',
      )
      ..warn(
        '  new skills fleet-wide. Judge acceptance/idempotency on the SECOND '
        'run, not this one.',
      );
  }

  /// `_fr_merge_driver_preflight <code|ai|all>`: `check_merge_drivers.sh`
  /// on every host of the plan; false when a host may not merge (the pass
  /// must not start), its id in [preflightRefused].
  Future<bool> mergeDriverPreflight(String layer) async {
    if (options.noDriverCheck) {
      log.warn('$who: merge-driver preflight SKIPPED (--no-driver-check)');
      notes.add('merge drivers: not checked (--no-driver-check)');
      return true;
    }
    if (options.dryRun) {
      log.info(
        'DRY-RUN: merge-driver preflight ($layer) on ${plan.order.length} '
        'host(s)',
      );
      return true;
    }
    var blocked = false;
    preflightRefused = [];
    for (final h in plan.online) {
      final r = await captureCmdOnHost(
        h,
        'bash .claude/skills/_lib/check_merge_drivers.sh $layer',
      );
      final out = _combined(r);
      switch (fleetRunDriverVerdict(layer, r.exitCode, out)) {
        case 'ok':
          log.info('  merge drivers ($layer) on ${h.id}: ok');
        case 'unmeasured':
          log.warn(
            '  merge drivers ($layer) on ${h.id}: NOT MEASURED — its checkout '
            'predates the check; its skills register the driver themselves',
          );
          notes.add(
            'merge drivers: ${h.id} not measured (checkout predates the check)',
          );
        case 'unmeasured-block':
          log
            ..error(
              '  merge drivers ($layer) on ${h.id}: NOT MEASURED — its checkout '
              'predates the check, and its own skills would',
            )
            ..error(
              '    merge with the old probe, which skipped Windows. Reconcile '
              'the code layer first (the composite',
            )
            ..error(
              '    delivers the skills before the AI pass), or pass '
              '--no-driver-check deliberately.',
            );
          preflightRefused.add(h.id);
          blocked = true;
        default:
          log.error(
            '  merge drivers ($layer) on ${h.id}: FAILED — refusing to start '
            'the pass:',
          );
          _errorLines(out);
          preflightRefused.add(h.id);
          blocked = true;
      }
    }
    return !blocked;
  }

  /// `_fr_test_tree_guard_preflight <skill>` (only with
  /// [FleetRunOptions.guardHosts]): `test_tree_guard.sh` on every host of
  /// the plan, from the root and with the environment the passes will
  /// have; false when a host may not be worked in.
  Future<bool> testTreeGuardPreflight(String skill) async {
    if (!options.guardHosts) return true;
    var blocked = false;
    preflightRefused = [];
    log.step('  test-tree guard on every host of the plan');
    for (final h in plan.online) {
      final r = await captureCmdOnHost(
        h,
        'bash .claude/skills/_lib/test_tree_guard.sh $skill',
      );
      final out = _combined(r);
      if (options.dryRun) {
        log.echo(out);
        continue;
      }
      final verdict = fleetRunGuardVerdict(r.exitCode, out);
      switch (verdict) {
        case 'ok':
          log.info('  test-tree guard on ${h.id}: ok');
        case 'unmeasured' when options.suffix.isNotEmpty:
          log.error(
            '  test-tree guard on ${h.id}: its test root has no '
            '_lib/test_tree_guard.sh — refusing a test run that cannot be '
            'checked',
          );
          preflightRefused.add(h.id);
          blocked = true;
        case 'unmeasured':
          log.warn(
            '  test-tree guard on ${h.id}: NOT CHECKED — its checkout predates '
            'the guard script',
          );
          notes.add(
            'test-tree guard: ${h.id} not checked (its checkout predates '
            '_lib/test_tree_guard.sh)',
          );
        default:
          log.error(
            '  test-tree guard on ${h.id}: $verdict — refusing to start:',
          );
          _errorLines(out);
          preflightRefused.add(h.id);
          blocked = true;
      }
    }
    if (blocked) notes.add('test-tree guard: a host refused — nothing was run');
    return !blocked;
  }

  /// `$(... 2>&1)`: stdout then stderr, the trailing newlines cut.
  static String _combined(FleetProcessResult r) =>
      '${r.stdout}${r.stderr}'.replaceFirst(RegExp(r'\n+$'), '');

  void _errorLines(String out) {
    for (final line in out.split('\n')) {
      if (line.isNotEmpty) log.error('    $line');
    }
  }

  /// `_fr_mark_refused`: the hosts a blocking preflight refused are
  /// `failed` in the report (sticky).
  void markRefused() {
    for (final id in preflightRefused) {
      ledger.result(id, 'failed');
    }
  }

  /// `_fr_busy_preflight` — rule 11: no run on a peer that is writing. A
  /// peer of the plan where a binaries build runs (`busy_probe.sh` there) or
  /// where a queue run holds an active lease (renewed within 30 minutes, in
  /// the lease table of a repository on origin: `lease_probe.py` here) stops
  /// the run before anything moves; `--hosts` leaves it out,
  /// `--no-busy-check` skips the check. The driver keeps working (rule 3)
  /// and is not checked. True (quiet, or not checked) or false (a peer is
  /// writing; its id in [preflightRefused]).
  Future<bool> busyPreflight() async {
    preflightRefused = [];
    if (options.dryRun) {
      log.info('  busy preflight: skipped (--dry-run)');
      return true;
    }
    if (options.noBusyCheck) {
      log.warn('  busy preflight: skipped (--no-busy-check)');
      notes.add(
        'busy preflight skipped (--no-busy-check): a peer may have been '
        'writing during the run',
      );
      return true;
    }
    log.step(
      "  busy preflight — a binaries build or a queue run's lease on a peer "
      '(rule 11)',
    );
    final ws = driverRoot;
    if (ws == null) return true;
    final repos = [
      ws,
      for (final row in _repos('entries', kinds: const ['code', 'fork']))
        if (row.split('\t').first case final abs
            when FileSystemEntityType.notFound !=
                FileSystemEntity.typeSync('$abs/.git'))
          abs,
    ];
    final probe = await walk.runner('python3', [
      '$ws/.claude/skills/_lib/lease_probe.py',
      '--root',
      ws,
      ...repos,
    ], environment: _env);
    final leases = [
      for (final l in probe.stdout.replaceAll('\r', '').split('\n'))
        l.split('\t'),
    ];
    final unread = [
      for (final f in leases)
        if (f.first == 'UNREAD' && f.length > 1) f[1],
    ];
    if (unread.isNotEmpty) {
      notes.add(
        'busy preflight: the lease table of ${unread.join(' ')} could not be '
        'read',
      );
    }
    final reasons = <String>[];
    for (final h in plan.online) {
      if (h.id == plan.me) continue;
      final why = <String>[
        for (final f in leases)
          if (f.first == 'LEASE' && f.length > 6 && f[1] == h.id)
            'lease of ${f[4]} on ${f[3]} (todo ${f[5]}, renewed ${f[6]})',
      ];
      final out = (await captureCmdOnHost(
        h,
        'bash .claude/skills/_lib/busy_probe.sh',
      )).stdout.replaceAll('\r', '');
      final lines = out.split('\n');
      if (!lines.contains('PROBED')) {
        notes.add(
          'busy preflight: no process probe on ${h.id} (its checkout has no '
          'busy_probe.sh yet) - a running build there was not looked for',
        );
      }
      for (final l in lines) {
        final f = l.split('\t');
        if (f.first != 'BUSY' || f.length < 3) continue;
        final cmd = f.sublist(2).join('\t');
        why.add(
          'a binaries build runs (pid ${f[1]}: '
          '${cmd.length > 80 ? cmd.substring(0, 80) : cmd})',
        );
      }
      if (why.isNotEmpty) {
        reasons.add('${h.id}: ${why.join('; ')}');
        preflightRefused.add(h.id);
      }
    }
    if (reasons.isEmpty) {
      log.info('  busy preflight: no peer is writing');
      return true;
    }
    for (final line in reasons) {
      log.error('  busy preflight: $line');
    }
    log.error(
      '  a peer that is writing is not pulled or reconciled (rule 11): wait '
      'for it, or leave it out with --hosts <the others>',
    );
    return false;
  }

  static final _scanRow = RegExp(
    r'^(DIRTY|GROUP|OWNER|IGNORED|STAMP|UNKNOWN|SCANNED)\t',
  );

  /// `_fr_dirty_preflight <skill>`: uncommitted work on every host of the
  /// plan, scanned once (`tom_dirty_work --scan` there) into ONE decision
  /// document. 0 (nothing to decide, or `--dirty=hold`: noted), 3 (decision
  /// needed: announced with `TOM_DIRTY_DECISION_DOC=<doc>`), 1 (the
  /// document could not be rendered).
  ///
  /// The scan and the document are the area `dirty`'s ([dwScanTsv],
  /// [dwScanTsvPath], [skillDirtyRenderDecisionDoc], [skillDirtyAnnounce]);
  /// `dwFleetPreflight` is not used because it knows no `--dirty=hold` and
  /// scans the driver in-process, where the fleet run runs the driver's own
  /// skill as it does on every host.
  Future<int> dirtyPreflight(String skill) async {
    if (options.dryRun) {
      log.info('  dirty-work preflight: skipped (--dry-run)');
      return 0;
    }
    final ws = driverRoot;
    if (ws == null) return 0;
    final at = now ?? DateTime.now();
    final tsv = dwScanTsvPath(ws, at);
    Directory('$ws/ztmp').createSync(recursive: true);
    log.step(
      '  dirty-work preflight — uncommitted work on the hosts this run will '
      'walk',
    );
    final buffer = StringBuffer();
    final notScanned = <String>[];
    final blind = <String>[];
    for (final h in plan.online) {
      final r = await captureOnHost(h, 'tom_dirty_work', const ['--scan']);
      final lines = r.stdout.split('\n');
      if (!lines.any((l) => l.startsWith('SCANNED'))) {
        notScanned.add(
          r.exitCode == 2
              ? '${h.id}=refused: its buildkit has no :skill-dirty-scan (run '
                    'tom_pull_binaries there)'
              : '${h.id}=no scan result (exit ${r.exitCode}; its checkout may '
                    'have no tom_dirty_work yet: reconcile it once)',
        );
        blind.add(h.id);
        continue;
      }
      buffer.write(dwScanTsv(h.id, [...lines.where(_scanRow.hasMatch)]));
    }
    File(tsv).writeAsStringSync('$buffer');
    notScanned.addAll([for (final u in plan.unreachable) '$u=offline']);
    if (blind.isNotEmpty) {
      notes.add(
        'dirty-work: NOT scanned on ${blind.join(' ')} — uncommitted work '
        'there was not asked about, and an old reconcile there may still '
        'commit it',
      );
    }
    return _dirtyDecide(tsv, '$buffer', notScanned, skill, at);
  }

  Future<int> _dirtyDecide(
    String tsv,
    String text,
    List<String> notScanned,
    String skill,
    DateTime at,
  ) async {
    final rows = [
      for (final l in text.split('\n'))
        if (l.isNotEmpty) l.split('\t'),
    ];
    final unknown = [
      for (final r in rows)
        if (r.length > 1 && r[1] == 'UNKNOWN')
          '${r[0]}:${r.length > 3 ? r[3] : ''}',
    ];
    if (unknown.isNotEmpty) {
      notes.add(
        'unknown nested repositories (no entry of repos.yaml; not '
        'reconciled): ${unknown.join(' ')}',
      );
    }
    final dirty = rows.where((r) => r.length > 1 && r[1] == 'DIRTY').toList();
    if (dirty.isEmpty) {
      log.info(
        '  dirty-work preflight: nothing uncommitted on the scanned hosts',
      );
      File(tsv).deleteSync();
      return 0;
    }
    final groups = rows.where((r) => r.length > 1 && r[1] == 'GROUP').length;
    final hosts = ({for (final r in dirty) r[0]}.toList()..sort()).join(' ');
    final String doc;
    try {
      doc = skillDirtyRenderDecisionDoc(
        tsv: tsv,
        skill: skill,
        notScanned: notScanned,
        now: at,
      );
    } on Object {
      log.error(
        '  dirty-work preflight: could not render the decision document',
      );
      return 1;
    }
    if (options.dirty == 'usual') {
      // The usual rules (the root's repo_skills.md § 2.5).
      final c = dwCovered(dwReadScan(text));
      if (c.covered) {
        log.info(
          '  dirty-work preflight: --dirty=usual - every group is covered by '
          'the usual rules; they stay where they are',
        );
        c.lines.forEach(log.info);
        notes.add(
          'uncommitted work held by the usual rules: ${dirty.length} '
          'file(s) in $groups group(s) on $hosts',
        );
        return 0;
      }
      c.lines.where((l) => l.contains('NOT COVERED')).forEach(log.warn);
    }
    if (options.dirty == 'hold') {
      log.info(
        '  dirty-work preflight: --dirty=hold — ${dirty.length} uncommitted '
        'file(s) stay where they are',
      );
      notes.add(
        'uncommitted work held, not committed: ${dirty.length} file(s) in '
        '$groups group(s) on $hosts — decide with: $doc',
      );
      return 0;
    }
    skillDirtyAnnounce(
      log,
      doc: doc,
      files: dirty.length,
      groups: groups,
      hosts: hosts,
      skill: skill,
      fleet: true,
    );
    return 3;
  }

  // --- the passes -------------------------------------------------------------

  /// `_fr_run_pass <label> <sub> <driver_only> [flags...]`: [sub] on every
  /// host of the plan, best-effort; false when a host failed (its id in
  /// [passFailed], its ledger row `failed`). [phase] 1 walks only the
  /// driver, 2 every host but the driver (a fleet pull, a target's peers),
  /// 0 all. A peer also gets [peerFlags] (the run's `--targets` file, rule 3
  /// of repo_skills.md § 2.4); the `TOM_CONFLICT` lines a host prints (a
  /// conflict of real changes, aborted) are collected for the run's one
  /// decision document (rule 5).
  Future<bool> runPass(
    String label,
    String sub, {
    int phase = 0,
    List<String> flags = const [],
  }) async {
    var ok = true;
    passFailed = [];
    for (final h in plan.online) {
      final driver = h.id == plan.me;
      if (phase == 1 && !driver) continue;
      if (phase == 2 && driver) continue;
      final where = driver ? 'local' : 'ssh ${h.ssh}';
      final hflags = [...flags, if (!driver) ...peerFlags];
      log.info('  [$label] ${h.id} ($where) → $sub ${hflags.join(' ')}');
      final out = StringBuffer();
      final rc = await runOnHost(h, sub, hflags, null, out);
      _collectConflicts(h.id, '$out');
      if (rc == 0) {
        log.info('  [$label] ${h.id}: ok');
        ledger.result(h.id, 'ok');
      } else {
        log.warn('  [$label] ${h.id}: sub-skill returned non-zero');
        passFailed.add(h.id);
        ledger.result(h.id, 'failed');
        ok = false;
      }
    }
    return ok;
  }

  /// `_fr_takes_targets <sub>`: the sub-skills that follow the target of a
  /// run (rule 9 of repo_skills.md § 2.4).
  static bool takesTargets(String sub) =>
      sub == 'tom_reconcile_code' || sub == 'tom_pull_code';

  /// The flags every peer gets in a pass (`FR_PEER_FLAGS`: `--targets=...`).
  List<String> peerFlags = [];

  /// The target file of the run (`FR_TARGETS_FILE`), null before one.
  String? targetsFile;

  /// Whether the passes follow a target (`_FR_USE_TARGETS`).
  bool useTargets = false;

  /// `_fr_symmetric_passes <sub> [flags...]`: [FleetRunOptions.rounds]
  /// rounds over the online hosts. Round 1: each host merges what was
  /// pushed so far and pushes, the last holds the union; round 2 brings
  /// every earlier host to it.
  ///
  /// A sub-skill that follows the target ([useTargets]): in each round the
  /// driver runs first, then the target is recorded — in round 1 the
  /// driver's committed revisions after its own pass, in a later round what
  /// origin holds when the round starts (the peers' pushes), never a commit
  /// the driver made since — and the peers take it.
  Future<bool> symmetricPasses(String sub, List<String> flags) async {
    var ok = true;
    peerFlags = [];
    targetsFile = null;
    for (var round = 1; round <= options.rounds; round++) {
      log.step('$who: ===== round $round / ${options.rounds} =====');
      if (useTargets) {
        // A later round's target is read before the driver's pass: after
        // it, the driver holds the peers' commits and they could not be
        // told from its own.
        if (round > 1 && targetsFile != null) {
          if (!await recordTargets('origin', targetsFile)) peerFlags = [];
        }
        if (!await runPass('r$round', sub, phase: 1, flags: flags)) ok = false;
        if (round == 1 || targetsFile == null) {
          if (!await recordTargets('head')) {
            notes.add(
              'round $round: the target could not be recorded - the peers '
              'merge origin',
            );
            peerFlags = [];
          }
        }
        if (!await runPass('r$round', sub, phase: 2, flags: flags)) ok = false;
      } else {
        if (!await runPass('r$round', sub, flags: flags)) ok = false;
      }
    }
    peerFlags = [];
    return ok;
  }

  /// `_fr_record_targets [head|origin <previous file>]` — rule 3: the target
  /// of a run.
  ///
  /// * `head` (the default): the committed revision of every repository on
  ///   the driver (the root `.` and each code and fork entry cloned here);
  ///   its uncommitted work is not part of it, nor are commits made here
  ///   later.
  /// * `origin`: a later round's target — per repository of [previous],
  ///   what origin holds now, unless that holds a commit made here since the
  ///   previous target: then the previous target stays for that repository
  ///   and the report says so.
  ///
  /// Written to `ztmp/tom_fleet_targets_<ts>_<mode>.tsv`, one
  /// `<repository path> TAB <commit>` line each, and copied to every peer of the plan under the
  /// same name; sets [peerFlags] and [targetsFile]. A peer the copy does
  /// not reach runs without it (it merges origin), and the report says so.
  /// False only when nothing could be recorded.
  Future<bool> recordTargets(String mode, [String? previous]) async {
    peerFlags = [];
    if (options.dryRun) {
      log.info(
        '  target ($mode): recorded here and copied to the peers (--dry-run)',
      );
      peerFlags = ['--targets=ztmp/tom_fleet_targets_DRYRUN.tsv'];
      return true;
    }
    final ws = driverRoot;
    if (ws == null) return false;
    Directory('$ws/ztmp').createSync(recursive: true);
    final name = 'tom_fleet_targets_${_stamp(now ?? DateTime.now())}_$mode.tsv';
    final file = '$ws/ztmp/$name';
    final rows = StringBuffer();
    var n = 0;
    Future<String> git(String dir, List<String> args) async {
      final r = await walk.runner('git', [
        '-C',
        dir,
        ...args,
      ], environment: _env);
      return r.exitCode == 0 ? r.stdout.trim() : '';
    }

    Future<bool> unpushed(String dir) async =>
        (int.tryParse(await git(dir, ['rev-list', '--count', '@{u}..HEAD'])) ??
            0) >
        0;
    if (mode == 'origin') {
      final kept = <String>[];
      for (final line in File(previous!).readAsLinesSync()) {
        final f = line.split('\t');
        if (f.length < 2 || f[0].isEmpty || f[1].isEmpty) continue;
        final rel = f[0], old = f[1];
        final abs = rel == '.' ? ws : '$ws/$rel';
        var tip = '';
        final fetch = await walk.runner('git', [
          '-C',
          abs,
          'fetch',
          '-q',
          'origin',
        ], environment: _env);
        if (fetch.exitCode == 0) {
          tip = await git(abs, ['rev-parse', '--verify', '-q', '@{u}']);
        }
        if (tip.isEmpty) {
          rows.writeln('$rel\t$old');
          continue;
        }
        final all = await git(abs, ['rev-list', '--count', tip, '^$old']);
        final extra = await git(abs, [
          'rev-list',
          '--count',
          tip,
          '^$old',
          '^HEAD',
        ]);
        if ((all.isEmpty ? '0' : all) != (extra.isEmpty ? '0' : extra)) {
          kept.add(rel);
          rows.writeln('$rel\t$old');
        } else {
          rows.writeln('$rel\t$tip');
        }
        n++;
      }
      File(file).writeAsStringSync('$rows');
      log.info(
        '  target (round): what origin holds now, for $n repositories ($file)',
      );
      if (kept.isNotEmpty) {
        notes.add(
          "target: ${kept.join(' ')} keep the previous round's target - "
          'origin holds a commit made on this host since (C-4); the peers '
          'take it in a later run',
        );
      }
    } else {
      final head = await git(ws, ['rev-parse', '--verify', '-q', 'HEAD']);
      if (head.isEmpty) {
        log.error('  target: the root has no commit');
        return false;
      }
      rows.writeln('.\t$head');
      final notPushed = <String>[if (await unpushed(ws)) '.'];
      for (final row in _repos('entries', kinds: const ['code', 'fork'])) {
        final f = row.split('\t');
        if (f.length < 2) continue;
        final abs = f[0], rel = f[1];
        if (FileSystemEntity.typeSync('$abs/.git') ==
            FileSystemEntityType.notFound) {
          continue;
        }
        final sha = await git(abs, ['rev-parse', '--verify', '-q', 'HEAD']);
        if (sha.isEmpty) continue;
        rows.writeln('$rel\t$sha');
        n++;
        if (await unpushed(abs)) notPushed.add(rel);
      }
      File(file).writeAsStringSync('$rows');
      log.info(
        '  target: the committed revision of the root and $n repositories '
        'recorded here ($file)',
      );
      if (notPushed.isNotEmpty) {
        notes.add(
          'target: unpushed commits here in ${notPushed.join(' ')} - a peer '
          'takes origin there until they are pushed',
        );
      }
    }
    targetsFile = file;
    final b64 = base64.encode(File(file).readAsBytesSync());
    for (final h in plan.online) {
      if (h.id == plan.me) continue;
      final r = await captureCmdOnHost(
        h,
        "mkdir -p ztmp && printf %s '$b64' | base64 -d > ztmp/$name",
      );
      if (r.exitCode != 0) {
        notes.add(
          'target: could not copy the target to ${h.id} - it merges origin '
          'instead (repo_skills.md § 2.4, rule 3)',
        );
      }
    }
    peerFlags = ['--targets=ztmp/$name'];
    return true;
  }

  static String _stamp(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}${two(d.month)}${two(d.day)}'
        '_${two(d.hour)}${two(d.minute)}${two(d.second)}';
  }

  // --- the conflicts of real changes (rule 5) -------------------------------

  /// `FR_CONFLICTS_TSV`: the conflicts the hosts reported in this run.
  String? conflictsTsv;

  /// `FR_DECISION_DOC`: the run's decision document on them, null when none.
  String? decisionDoc;

  /// `_fr_conflicts_reset`: a fresh conflicts file for the run, in the
  /// driver's `ztmp/` (the name `tom_dirty_work --apply` expects).
  void conflictsReset() {
    decisionDoc = null;
    final ws = driverRoot;
    if (ws == null || options.dryRun) {
      conflictsTsv = null;
      return;
    }
    Directory('$ws/ztmp').createSync(recursive: true);
    conflictsTsv =
        '$ws/ztmp/tom_dirty_work_${_stamp(now ?? DateTime.now())}_conflicts.tsv';
    File(conflictsTsv!).writeAsStringSync('');
  }

  void _collectConflicts(String hostId, String out) {
    final tsv = conflictsTsv;
    if (tsv == null) return;
    final rows = StringBuffer();
    for (final line in out.replaceAll('\r', '').split('\n')) {
      final f = line.split('\t');
      if (f.first != 'TOM_CONFLICT') continue;
      rows.writeln([hostId, 'CONFLICT', ...f.skip(1)].join('\t'));
    }
    if (rows.isNotEmpty) {
      File(tsv).writeAsStringSync('$rows', mode: FileMode.append);
    }
  }

  /// `_fr_conflicts_render <skill>` — rule 5: every conflict of real
  /// changes the hosts reported in this run, in ONE decision document
  /// ([decisionDoc]). False when it could not be rendered.
  bool conflictsRender(String skill) {
    final tsv = conflictsTsv;
    if (tsv == null) return true;
    final file = File(tsv);
    if (!file.existsSync() || file.lengthSync() == 0) {
      if (file.existsSync()) file.deleteSync();
      return true;
    }
    // A conflict reported in round 1 and again in round 2 is one question.
    final seen = <String>{};
    final lines = [
      for (final l in file.readAsLinesSync())
        if (l.isNotEmpty && seen.add(l)) l,
    ];
    file.writeAsStringSync(lines.map((l) => '$l\n').join());
    final repos = {
      for (final l in lines)
        '${l.split('\t').first}\t${l.split('\t').length > 2 ? l.split('\t')[2] : ''}',
    };
    final hosts = ({
      for (final l in lines) l.split('\t').first,
    }.toList()..sort()).join(' ');
    try {
      decisionDoc = skillDirtyRenderDecisionDoc(
        tsv: tsv,
        skill: skill,
        now: now,
      );
    } on Object {
      decisionDoc = null;
      return false;
    }
    notes.add(
      'conflicts of real changes: ${repos.length} repository(ies) on $hosts - '
      'aborted, nothing changed; decide in $decisionDoc',
    );
    return true;
  }

  /// `_fr_conflicts_announce <skill>` — the stop message after the report;
  /// true when there is a decision document.
  bool conflictsAnnounce(String skill) {
    final doc = decisionDoc;
    if (doc == null) return false;
    log
      ..warn(
        '$skill: DECISION NEEDED — conflicts of real changes, aborted, '
        'nothing changed. Decide each in:',
      )
      ..warn('    $doc')
      ..warn(
        "  then: tom_dirty_work --apply '$doc'   (the incoming side, the "
        "host's own side, or both kept for a merge by hand)",
      )
      ..echo('TOM_DIRTY_DECISION_DOC=$doc');
    return true;
  }

  // --- the convergence check ------------------------------------------------

  /// `_fr_ai_subpath`: the `_ai` clone's path relative to the root (the
  /// `kind: ai` entry whose folder is `_ai`), else `_ai`.
  String aiSubpath() {
    for (final row in _repos('entries', kinds: const ['ai'])) {
      final f = row.split('\t');
      if (f.length > 1 && f[1].split('/').last == '_ai') return f[1];
    }
    return '_ai';
  }

  List<String> _repos(String query, {List<String>? kinds, String? root}) {
    final r = root ?? driverRoot;
    if (r == null || !File('$r/repos.yaml').existsSync()) return const [];
    try {
      return SkillReposQuery(
        manifestFile: '$r/repos.yaml',
        root: r,
        host: host,
        kinds: kinds,
      ).run(query);
    } on Object {
      return const [];
    }
  }

  /// `_fr_driver_ai_dir`: the driver's `_ai` clone, or null.
  String? driverAiDir() {
    final root = driverRoot;
    if (root == null) return null;
    final dir = '$root/${aiSubpath()}';
    return FileSystemEntity.typeSync('$dir/.git') ==
            FileSystemEntityType.notFound
        ? null
        : dir;
  }

  /// `_fr_ai_drift_ffable <ai dir> <head>...`: whether every probed `_ai`
  /// head is an ancestor of the fleet's union (origin/main after a fetch):
  /// the accepted live-driver lag (F21), never a side branch. The area
  /// `ai`'s [ai.aiDriftFastForwardable], with this run's environment.
  Future<bool> aiDriftFastForwardable(String aiDir, List<String> heads) =>
      ai.aiDriftFastForwardable(aiDir, heads, environment: _env);

  /// `_fr_driver_root`: the driver's root as this run uses it.
  String? _driverRootOfRun() {
    for (final h in plan.online) {
      if (h.id == localId) return localRoot(h.root);
    }
    return driverRoot;
  }

  /// `_fr_workspace_paths`: the workspaces of the driver's composed view
  /// (cloned on the driver or not), root-relative.
  List<String> workspacePaths() {
    final root = _driverRootOfRun();
    if (root == null || !File('$root/repos.yaml').existsSync()) return const [];
    try {
      return [
        for (final l in SkillReposQuery(
          manifestFile: '$root/repos.yaml',
          root: root,
        ).run('workspaces'))
          if (l.split('\t').length > 1) l.split('\t')[1],
      ];
    } on Object {
      return const [];
    }
  }

  /// `_fr_workspace_convergence`: every workspace's HEAD compared between
  /// the hosts that have it (presence decides); fills [workspaceHeads].
  /// False when two hosts that have one differ, or one did not answer.
  Future<bool> workspaceConvergence() async {
    workspaceHeads = [];
    final paths = workspacePaths();
    if (paths.isEmpty) return true;
    for (final h in plan.online) {
      final heads = await probeWorkspaces(h, paths);
      for (var k = 0; k < paths.length; k++) {
        workspaceHeads.add((host: h.id, path: paths[k], head: heads[k]));
      }
    }
    var drift = false;
    for (final ws in paths) {
      String? first;
      final on = <String>[];
      final off = <String>[];
      for (final e in workspaceHeads.where((e) => e.path == ws)) {
        if (e.head == 'absent') {
          off.add(e.host);
          continue;
        }
        on.add('${e.host}=${e.head}');
        if (first == null) {
          first = e.head;
        } else if (e.head != first) {
          drift = true;
        }
        if (e.head == '?') drift = true;
      }
      log.echo(
        '  ${fleetPadRight('workspace', 14)} $ws: '
        '${on.isEmpty ? '(on no host)' : on.join(', ')}'
        '${off.isEmpty ? '' : '   (not on ${off.join(', ')})'}',
      );
    }
    return !drift;
  }

  /// `_fr_workspaces_of <host> <absent|present>`: the workspaces (last path
  /// segment) the convergence check found on [hostId], or not on it.
  String workspacesOf(String hostId, {required bool present}) => [
    for (final e in workspaceHeads)
      if (e.host == hostId && (e.head == 'absent') != present)
        e.path.split('/').last,
  ].join(', ');

  /// `_fr_convergence_report <ai_only>`: each host's HEAD (the `_ai` clone,
  /// or the root and the workspaces), and whether they agree. Skipped
  /// (true) under the dry run.
  Future<bool> convergenceReport(bool aiOnly) async {
    if (options.dryRun) return true;
    log.step('$who: convergence check');
    final sub = aiOnly ? aiSubpath() : '';
    final label = aiOnly ? '_ai' : 'root';
    String? first;
    var mism = false;
    final heads = <String>[];
    for (final h in plan.online) {
      final head = await probeHead(h, sub);
      log.echo('  ${fleetPadRight(h.id, 14)} $label = $head');
      heads.add(head);
      if (first == null) {
        first = head;
      } else if (head != first || head == '?') {
        mism = true;
      }
    }
    if (!aiOnly && !await workspaceConvergence()) mism = true;
    if (!aiOnly && !options.entriesCompared) {
      notes.add(
        "convergence: only the root repository's HEAD was compared; the "
        "entries of repos.yaml were not (tom_fleet_status's probe)",
      );
    }
    if (!mism && first != '?') {
      log.step(
        '$who: CONVERGED — all reachable hosts at $label ${first ?? ''}',
      );
      return true;
    }
    if (aiOnly) return _aiDrift(heads);
    log.warn('$who: heads differ or unknown — another round may be needed');
    return false;
  }

  Future<bool> _aiDrift(List<String> heads) async {
    final dir = driverAiDir();
    if (dir != null && await aiDriftFastForwardable(dir, heads)) {
      log
        ..step(
          '$who: _ai heads differ but every head is fast-forwardable to the '
          'fleet union',
        )
        ..info(
          '  This is the accepted live-driver lag (F21): the agent session '
          'driving the reconcile',
        )
        ..info(
          '  keeps mutating _ai in-run, so the first-visited host ends one '
          'round behind the last',
        )
        ..info(
          '  peer. It is a pure ancestor gap — the next pull/reconcile '
          'fast-forwards it. Not a failure.',
        );
      return true;
    }
    log
      ..warn(
        '$who: _ai heads differ AND at least one is NOT fast-forwardable to '
        'the fleet',
      )
      ..warn(
        '  union — this is genuine L3 divergence, not the accepted live-driver '
        'lag. Investigate the',
      )
      ..warn(
        '  off-union host (a side branch, or an unreachable/absent HEAD) '
        'before re-running.',
      );
    return false;
  }

  // --- the todo-corpus sweep ------------------------------------------------

  /// The driver's `_ai` clone to sweep from (`each_ai_clone | head -1`).
  String? _aiClone() {
    final root = driverRoot;
    if (root == null) return null;
    for (final row in _repos('ai-rows')) {
      final f = row.split('\t');
      if (f.length < 2 || f[1].isEmpty) return '$root/${f[0]}';
    }
    return null;
  }

  /// `_fr_advisory_todo_corpus`: the todo-corpus sweep ONCE, on the driver,
  /// after an AI layer's passes (the sub-skills stand down under
  /// `TOM_FR_FLEET_RUN=1`); its verdict becomes an advisory note.
  Future<void> advisoryTodoCorpus() async {
    if (options.dryRun) return;
    final root = driverRoot;
    final ai = _aiClone();
    if (ai == null || !Directory('$ai/.git').existsSync() || root == null) {
      notes.add(
        'todo-corpus: not swept — this driver has no _ai clone to sweep from',
      );
      return;
    }
    log.step(
      '  todo-corpus sweep (once, on the driver, over the converged corpus)',
    );
    final out = await (_sweep ?? _defaultSweep)(ai, root);
    log.echo(out.replaceFirst(RegExp(r'\n+$'), ''));
    final verdict = fleetSweepVerdict(out).verdict;
    switch (verdict) {
      case 'ran':
        break;
      case 'defect':
        notes
          ..add(
            'todo-corpus: the corpus does NOT validate — see the sweep above',
          )
          ..add(
            '             detail: python3 _ai/schemas/validate_todo_corpus.py -v',
          );
      default:
        notes.add(
          "todo-corpus: NOT swept ($verdict) — the fleet's todo files went "
          'unchecked this run',
        );
    }
  }

  /// The default sweep: the area `ai`'s `tom_check_todo_corpus`
  /// ([AiTodoCorpus.check]) in-process on the driver, its log lines (stdout
  /// and stderr, as `2>&1`) captured for the verdict.
  Future<String> _defaultSweep(String aiDir, String root) async {
    final buffer = StringBuffer();
    final log = SkillLog(out: buffer, err: buffer, quiet: options.quiet);
    await AiTodoCorpus(
      SkillGit(log, environment: _env, root: root),
      environment: _env,
    ).check(aiDir, root);
    return '$buffer';
  }

  // --- the report -----------------------------------------------------------

  /// `_fr_render_run_report <label>`: the VPN status, one row per registry
  /// host with its network state and result, each host's workspaces, the
  /// covered / NOT covered lists and the ADVISORY section.
  void renderRunReport(String label) {
    final covered = <String>[];
    final uncovered = <String>[];
    var ok = 0, failed = 0, skipped = 0;
    log.step('$label: ===== FLEET RUN REPORT =====');
    log.echo(
      '  driver: $localId'
      '${options.suffix.isEmpty ? '' : '   (test roots: <parent>${options.suffix}/<root>)'}',
    );
    log.echo('  VPN: $vpnState${vpnDetail.isEmpty ? '' : ' — $vpnDetail'}');
    log.echo('');
    log.echo(
      '  ${fleetPadRight('HOST', 14)} ${fleetPadRight('NETWORK', 9)} RESULT',
    );
    for (final id in ledger.ids) {
      final net = ledger.netOf(id);
      var res = ledger.resultOf(id);
      if (net == 'offline' && res == 'pending') res = 'not-run';
      switch (res) {
        case 'ok':
          ok++;
          covered.add(id);
        case 'failed':
          failed++;
          covered.add(id);
        case 'skipped':
          skipped++;
        default:
          uncovered.add(id);
      }
      log.echo('  ${fleetPadRight(id, 14)} ${fleetPadRight(net, 9)} $res');
    }
    _workspaceRows();
    log.echo('');
    log.echo(
      '  covered     : ${covered.length} — '
      '${covered.isEmpty ? '(none)' : covered.join(' ')}',
    );
    if (uncovered.isNotEmpty) {
      log.echo('  NOT covered : ${uncovered.length} — ${uncovered.join(' ')}');
    }
    if (skipped > 0) {
      log.echo('  skipped     : $skipped (filtered out of this run by design)');
    }
    log.echo('  result      : $ok ok, $failed failed');
    if (notes.all.isNotEmpty) {
      log.echo('');
      log.echo('  ADVISORY (does not affect the result above):');
      for (final n in notes.all) {
        log.echo('    * $n');
      }
    }
  }

  void _workspaceRows() {
    if (workspaceHeads.isEmpty) return;
    log.echo('');
    log.echo(
      '  ${fleetPadRight('HOST', 14)} WORKSPACES (covered where cloned)',
    );
    for (final id in ledger.ids) {
      final on = workspacesOf(id, present: true);
      final off = workspacesOf(id, present: false);
      if (on.isEmpty && off.isEmpty) continue;
      log.echo(
        '  ${fleetPadRight(id, 14)} ${on.isEmpty ? '(none)' : on}'
        '${off.isEmpty ? '' : '   not on $id: $off'}',
      );
    }
  }

  /// `_fr_run_report <label>`: the report and its verdict (true: every
  /// registry host covered, none failed).
  bool runReport(String label) {
    renderRunReport(label);
    return ledger.verdictOk;
  }

  // --- the entrypoints ------------------------------------------------------

  /// `_fr_layer_passes <sub> <ai_only> <skill> [flags...]`: one layer —
  /// plan, preflights, passes, convergence check (no note reset, no
  /// report). 0, 1 (a failure, an uncovered host, drift) or 3 (decision
  /// needed).
  Future<int> layerPasses(
    String sub,
    bool aiOnly,
    String skill,
    List<String> flags,
  ) async {
    if (!await buildPlan(aiOnly)) return 1;
    final layer = aiOnly ? 'ai' : 'code';
    if (!await testTreeGuardPreflight(skill)) {
      notes.add('$layer pass not run: the test-tree guard refused a host');
      markRefused();
      return 1;
    }
    await skillDriftPreflight();
    if (!await mergeDriverPreflight(layer)) {
      notes.add(
        "$layer pass not run: a host's merge drivers failed the preflight",
      );
      markRefused();
      return 1;
    }
    if (!aiOnly) {
      if (!await busyPreflight()) {
        notes.add('$layer pass not run: a peer is writing (rule 11)');
        markRefused();
        return 1;
      }
      // The AI skills commit every change in `_ai` (machine-written state);
      // only the code layer holds work somebody may still be writing.
      switch (await dirtyPreflight(skill)) {
        case 0:
          break;
        case 3:
          return 3;
        default:
          return 1;
      }
    }
    var rc = 0;
    conflictsReset();
    useTargets = !aiOnly && takesTargets(sub);
    if (!await symmetricPasses(sub, flags)) rc = 1;
    useTargets = false;
    if (!conflictsRender(skill)) rc = 1;
    if (!await convergenceReport(aiOnly)) rc = 1;
    if (aiOnly) await advisoryTodoCorpus();
    return rc;
  }

  /// `tom_fleet_run <sub> <ai_only> [flags...]`: one layer with its report.
  /// 0 every host covered and ok, 1 a failure / an uncovered host / drift,
  /// 3 a decision about uncommitted work is needed.
  Future<int> run(
    String sub,
    bool aiOnly, [
    List<String> flags = const [],
  ]) async {
    log.info(
      '$who: driver=$localId sub=$sub ai_only=${aiOnly ? 1 : 0} '
      'rounds=${options.rounds}',
    );
    notes.reset();
    var rc = await layerPasses(sub, aiOnly, options.skillName, flags);
    if (rc == 3) return 3;
    if (ledger.isEmpty) return 1;
    if (!runReport('$who ($sub)')) rc = 1;
    if (conflictsAnnounce(options.skillName)) return 3;
    return rc;
  }

  /// `tom_fleet_run_composite <code sub> <ai sub> [flags...]`: code over
  /// ALL hosts, then AI over the `ai: true` hosts, ONE report.
  Future<int> runComposite(
    String codeSub,
    String aiSub, [
    List<String> flags = const [],
  ]) async {
    log.info(
      '$who: driver=$localId composite ($codeSub, then $aiSub) '
      'rounds=${options.rounds}',
    );
    notes.reset();
    final codeRc = await layerPasses(codeSub, false, options.skillName, flags);
    if (codeRc == 3) return 3;
    if (ledger.isEmpty) return 1;
    var rc = codeRc != 0 ? 1 : 0;
    final codeDoc = decisionDoc;
    final aiRc = await layerPasses(aiSub, true, options.skillName, flags);
    if (aiRc != 0) {
      rc = 1;
      if (plan.order.isEmpty) {
        notes.add(
          'todo-corpus: not swept — this run reached no AI-capable host',
        );
      }
    }
    if (!runReport(who)) rc = 1;
    decisionDoc = codeDoc;
    if (conflictsAnnounce(options.skillName)) return 3;
    return rc;
  }
}

/// A sink writing to [a] and keeping a copy in [b] (the shell's `tee`).
class _TeeSink implements StringSink {
  _TeeSink(this.a, this.b);
  final StringSink a;
  final StringBuffer b;

  @override
  void write(Object? obj) {
    a.write(obj);
    b.write(obj);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    a.writeAll(objects, separator);
    b.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    a.writeCharCode(charCode);
    b.writeCharCode(charCode);
  }

  @override
  void writeln([Object? obj = '']) {
    a.writeln(obj);
    b.writeln(obj);
  }
}

/// `_fr_local_ipv4_addrs`: this machine's IPv4 addresses from `ip`, else
/// `ifconfig`, else `ipconfig` (the first that exists); empty when none
/// could be read.
Future<List<String>> fleetRunLocalIpv4Addrs() async {
  Future<String?> out(String exe, List<String> args) async {
    try {
      final r = await Process.run(exe, args);
      return '${r.stdout}';
    } on ProcessException {
      return null;
    }
  }

  final ip = await out('ip', ['-4', '-o', 'addr', 'show']);
  if (ip != null) return fleetRunParseIpAddrs(ip);
  final ifc = await out('ifconfig', const []);
  if (ifc != null) return fleetRunParseIfconfigAddrs(ifc);
  final ipc = await out('ipconfig', const []);
  if (ipc != null) return fleetRunParseIpconfigAddrs(ipc);
  return const [];
}
