/// The one way to walk the fleet and run something on it: the port of
/// `.claude/skills/_lib/fleet_walk_lib.sh` (build_tom 04_wst2).
///
/// The hosts come from `.tom/fleet.yaml` ([fleetLoad] / [fleetRows] of
/// `skill_fleet.dart`), in file order. Each is reached over ssh at its
/// `ssh:` destination; a Windows host (`shell: gitbash`) gets its command
/// wrapped for Git Bash ([fleetWinBash]), because `bash` over ssh there is
/// WSL. The host the walk runs on is never dialled: its command runs here.
///
/// Two properties were learned the hard way and hold for every caller:
///
/// * `-n` on every ssh that sends nothing on stdin ([fleetSshOptions]): an
///   ssh that inherits a host loop's stdin swallows the rest of the walk.
///   [FleetWalk.runStdin] sends a script on stdin and so leaves `-n` out
///   ([fleetSshOptionsStdin]).
/// * An unreachable host is a RESULT, never a subtraction: a walk counts the
///   hosts it visited and checks them against the registry
///   ([fleetCoverageOk], [fleetExpectedHosts]).
///
/// Every process goes through a [FleetProcessRunner], so a test replaces
/// ssh with a stand-in and no real host is ever dialled.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../skill_fleet.dart';

/// The ssh options of a walk: `-n` (above), batch mode, a connect timeout,
/// and keepalives that bound a wedged link without capping a slow but alive
/// payload (minutes on a Windows peer).
const fleetSshOptions = <String>[
  '-n',
  '-o',
  'BatchMode=yes',
  '-o',
  'ConnectTimeout=10',
  '-o',
  'ServerAliveInterval=10',
  '-o',
  'ServerAliveCountMax=3',
  '-o',
  'StrictHostKeyChecking=accept-new',
];

/// [fleetSshOptions] without `-n`: for a script sent on stdin.
final List<String> fleetSshOptionsStdin = [
  for (final o in fleetSshOptions)
    if (o != '-n') o,
];

/// The Git Bash launcher on a Windows host, taking one command string
/// (`-lc "<command>"`).
const fleetWinBash = r'& "C:\Program Files\Git\bin\bash.exe" -lc';

/// The Git Bash launcher on a Windows host that reads its script on stdin.
const fleetWinBashStdin = r'& "C:\Program Files\Git\bin\bash.exe" -s';

/// What a reachability probe prints and looks for.
const fleetReachableMarker = 'TOM_FW_OK';

/// The first line of a script sent on stdin to a Git Bash host
/// (`TOM_PROBE_STDIN_BOOTSTRAP` of status_probe_lib.sh, fsprobe1): it is read
/// alone, `cat` drains the rest of the script at once into a temporary file,
/// and bash runs that file, so the PowerShell that forwards stdin is never
/// left blocked while the script runs.
const fleetStdinBootstrap =
    r'_tfs_s=$(mktemp) && cat > "$_tfs_s" && { "$BASH" "$_tfs_s"; '
    r'_tfs_rc=$?; rm -f "$_tfs_s"; exit "$_tfs_rc"; }';

/// One host of `.tom/fleet.yaml`, as `each_fleet_host` prints it.
class FleetHost {
  /// A host with its fields.
  const FleetHost({
    required this.id,
    required this.ssh,
    required this.root,
    this.shell = 'bash',
    this.ai = false,
    this.build = false,
    this.platform = '',
  });

  /// A host from one row of [fleetRows]: id, ssh, root, shell, ai, build,
  /// platform.
  factory FleetHost.fromRow(List<String> row) => FleetHost(
    id: row[0],
    ssh: row[1],
    root: row[2],
    shell: row[3],
    ai: row[4] == 'true',
    build: row[5] == 'true',
    platform: row.length > 6 ? row[6] : '',
  );

  /// The fleet id.
  final String id;

  /// The ssh destination `user@address` (`TBD` when not set).
  final String ssh;

  /// The Tom root as that host's shell sees it (`TBD` when not set).
  final String root;

  /// `bash` or `gitbash` (a Windows host).
  final String shell;

  /// Whether the host carries the `ai` layer (`_ai`).
  final bool ai;

  /// Whether the host builds the binaries of its platform.
  final bool build;

  /// The binaries platform it builds (`darwin-arm64`, ...; empty: none).
  final String platform;

  /// Whether commands reach it through Git Bash.
  bool get gitBash => shell == 'gitbash';
}

/// The hosts of [setup] (a parsed `.tom/fleet.yaml`), in file order.
List<FleetHost> fleetHostsOf(Map<String, Object?> setup) => [
  for (final row in fleetRows(setup)) FleetHost.fromRow(row),
];

/// The hosts of the root [root]; throws [FleetSetupMissing].
List<FleetHost> fleetHosts(String root) => fleetHostsOf(fleetLoad(root));

/// How many hosts the registry of [setup] holds: the denominator a walk
/// must cover (`tom_fw_expected_hosts`).
int fleetExpectedHosts(Map<String, Object?> setup) => fleetRows(setup).length;

/// Whether a walk visited every registry host (`tom_fw_coverage_ok`). A
/// sweep that quietly checked three of four hosts produces a green somebody
/// believes: counted, never assumed.
bool fleetCoverageOk(int seen, int expected) => seen == expected;

/// [script] as one line for Git Bash behind PowerShell: its lines joined
/// with `;` (PowerShell takes one string; it must hold no `$(...)` and no
/// `$NAME`, which PowerShell expands on the driver).
String fleetGitBashOneLine(String script) => script.replaceAll('\n', ';');

/// The result of one process.
class FleetProcessResult {
  /// A result.
  const FleetProcessResult(this.exitCode, this.stdout, [this.stderr = '']);

  /// The exit code (-1 when the process could not be started).
  final int exitCode;

  /// What it wrote on stdout.
  final String stdout;

  /// What it wrote on stderr.
  final String stderr;
}

/// Runs [executable] with [arguments], [stdin] written to its standard
/// input (closed at once when null), and answers its result. The walk's
/// only door to processes: a test injects one that never dials a host.
typedef FleetProcessRunner =
    Future<FleetProcessResult> Function(
      String executable,
      List<String> arguments, {
      String? stdin,
      Map<String, String>? environment,
      String? workingDirectory,
    });

/// The real [FleetProcessRunner]: [Process.start], stdin written and closed,
/// output decoded as UTF-8 (malformed bytes kept). A process that cannot be
/// started answers exit -1 and the reason on stderr.
Future<FleetProcessResult> fleetRunProcess(
  String executable,
  List<String> arguments, {
  String? stdin,
  Map<String, String>? environment,
  String? workingDirectory,
}) async {
  final Process proc;
  try {
    proc = await Process.start(
      executable,
      arguments,
      environment: environment,
      workingDirectory: workingDirectory,
    );
  } on ProcessException catch (e) {
    return FleetProcessResult(-1, '', e.message);
  }
  const text = Utf8Decoder(allowMalformed: true);
  final out = proc.stdout.transform(text).join();
  final err = proc.stderr.transform(text).join();
  try {
    if (stdin != null) proc.stdin.write(stdin);
    await proc.stdin.close();
  } on Object {
    // The process ended before it read everything: what it printed counts.
  }
  final code = await proc.exitCode;
  return FleetProcessResult(code, await out, await err);
}

/// The network state of a host in a walk.
enum FleetNetwork {
  /// The host the walk runs on.
  local,

  /// A peer that answered the reachability probe.
  online,

  /// A peer that did not answer: its state is unknown.
  offline,
}

/// The outcome of one host of a walk: its network state and what its
/// command printed (null when it was not run: offline).
class FleetHostOutcome {
  /// An outcome.
  const FleetHostOutcome(this.host, this.network, this.output);

  /// The host.
  final FleetHost host;

  /// local | online | offline.
  final FleetNetwork network;

  /// The command's stdout (`\r` removed), or null for an offline host.
  final String? output;
}

/// A walk over the fleet from the host [localId] (see the library comment).
class FleetWalk {
  /// A walk; [runner] defaults to [fleetRunProcess], [ssh] to `ssh`.
  FleetWalk({
    required this.localId,
    FleetProcessRunner? runner,
    this.ssh = 'ssh',
    this.sshOptions = fleetSshOptions,
    List<String>? sshOptionsStdin,
    this.localShell = 'bash',
    this.environment,
  }) : runner = runner ?? fleetRunProcess,
       sshOptionsStdin = sshOptionsStdin ?? fleetSshOptionsStdin;

  /// The fleet id of the host the walk runs on.
  final String localId;

  /// The process runner every command goes through.
  final FleetProcessRunner runner;

  /// The ssh client.
  final String ssh;

  /// The options of an ssh that sends nothing on stdin.
  final List<String> sshOptions;

  /// The options of an ssh that sends a script on stdin.
  final List<String> sshOptionsStdin;

  /// The shell that runs a command on the local host.
  final String localShell;

  /// The environment of every process (null: this process's).
  final Map<String, String>? environment;

  /// Whether [host] is the host the walk runs on.
  bool isLocal(FleetHost host) => host.id == localId;

  /// The ssh arguments that run [command] on [host] (the Git Bash wrap on a
  /// Windows host): `<options> <dest> <remote command>`.
  List<String> sshArguments(FleetHost host, String command) => [
    ...sshOptions,
    host.ssh,
    host.gitBash ? '$fleetWinBash "$command"' : command,
  ];

  /// Whether [host] answers a one-shot command (`tom_fw_reachable`).
  Future<bool> reachable(FleetHost host) async {
    final r = await runner(
      ssh,
      sshArguments(host, 'echo $fleetReachableMarker'),
      environment: environment,
    );
    return r.stdout.contains(fleetReachableMarker);
  }

  /// [FleetNetwork.local] for the local host, else online or offline by
  /// [reachable].
  Future<FleetNetwork> network(FleetHost host) async {
    if (isLocal(host)) return FleetNetwork.local;
    return await reachable(host) ? FleetNetwork.online : FleetNetwork.offline;
  }

  /// [script] (multi-line shell) on [host], its stdout; stderr is dropped
  /// (`tom_fw_run`). Locally `bash -c <script>`; on a Git Bash host the
  /// script as one line ([fleetGitBashOneLine]) behind [fleetWinBash].
  Future<String> run(FleetHost host, String script) async {
    final FleetProcessResult r;
    if (isLocal(host)) {
      r = await runner(localShell, ['-c', script], environment: environment);
    } else if (host.gitBash) {
      r = await runner(
        ssh,
        sshArguments(host, fleetGitBashOneLine(script)),
        environment: environment,
      );
    } else {
      r = await runner(
        ssh,
        sshArguments(host, script),
        environment: environment,
      );
    }
    return r.stdout;
  }

  /// [script] sent on stdin to [host]'s shell, its stdout with `\r`
  /// removed; stderr is dropped. Locally `bash -s`; a bash peer
  /// `ssh <dest> 'bash -s'`; a Git Bash peer [fleetWinBashStdin] with
  /// [fleetStdinBootstrap] as the script's first line.
  Future<String> runStdin(FleetHost host, String script) async {
    final FleetProcessResult r;
    if (isLocal(host)) {
      r = await runner(
        localShell,
        ['-s'],
        stdin: script,
        environment: environment,
      );
    } else if (host.gitBash) {
      r = await runner(
        ssh,
        [...sshOptionsStdin, host.ssh, fleetWinBashStdin],
        stdin: '$fleetStdinBootstrap\n$script',
        environment: environment,
      );
    } else {
      r = await runner(
        ssh,
        [...sshOptionsStdin, host.ssh, 'bash -s'],
        stdin: script,
        environment: environment,
      );
    }
    return r.stdout.replaceAll('\r', '');
  }

  /// Every host of [hosts] in order: its network state, and for a host that
  /// is not offline what [command] answers for it ([command] decides how it
  /// runs, e.g. with [run] or [runStdin]). One outcome per host, offline
  /// ones included: the caller counts them against [fleetExpectedHosts].
  Stream<FleetHostOutcome> walk(
    List<FleetHost> hosts,
    Future<String> Function(FleetHost host, FleetNetwork network) command,
  ) async* {
    for (final h in hosts) {
      final net = await network(h);
      if (net == FleetNetwork.offline) {
        yield FleetHostOutcome(h, net, null);
        continue;
      }
      yield FleetHostOutcome(
        h,
        net,
        (await command(h, net)).replaceAll('\r', ''),
      );
    }
  }
}
