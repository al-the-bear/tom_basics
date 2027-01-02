/// The pure decisions of the fleet run: the port of the side-effect-free
/// functions of `.claude/skills/_lib/fleet_run_lib.sh` (build_tom 04_wst2).
///
/// No ssh, no git, no file: every function here takes what the script
/// probed and answers what it decides, so each is pinned by unit tests the
/// way the skills' fixture tests pin the bash functions:
///
/// * the orchestrator flags ([fleetRunParseArgs], `_fr_parse_args`) and
///   [FleetRunOptions];
/// * the test roots ([fleetRunSuffixedRoot], [fleetRunTestGitconfig],
///   [fleetRunTestEnv], [fleetRunTestEnvExport]);
/// * the VPN preflight's parts ([fleetRunVpnPrefix],
///   [fleetRunParseIpAddrs], [fleetRunParseIfconfigAddrs],
///   [fleetRunParseIpconfigAddrs], [fleetRunVpnVerdict]);
/// * the run ledger ([FleetRunLedger]) and the advisory notes
///   ([FleetRunNotes]);
/// * the verdicts of the preflights ([fleetRunSkillDriftList],
///   [fleetRunDriverVerdict], [fleetRunGuardVerdict]);
/// * the builder election ([fleetRunElectBuilders]).
library;

/// The ssh options of the fleet run (`TOM_FR_SSH_OPTS`): `-n` (no stdin:
/// an ssh inside a loop must not swallow its stream), batch mode so a
/// missing key fails fast, a connect timeout, and a keepalive every 30 s
/// with 4 misses, so a host that drops off the network mid-command is given
/// up after about two minutes instead of at the build watchdog's budget.
/// Not the walk's own options ([fleetSshOptions] of `fleet_walk.dart`): the
/// fleet run's keepalive is longer, a sub-skill may be silent a while.
const fleetRunSshOptions = <String>[
  '-n',
  '-o',
  'BatchMode=yes',
  '-o',
  'ConnectTimeout=10',
  '-o',
  'StrictHostKeyChecking=accept-new',
  '-o',
  'ServerAliveInterval=30',
  '-o',
  'ServerAliveCountMax=4',
];

/// What the fleet run's reachability probe prints and looks for.
const fleetRunReachableMarker = 'TOM_FR_OK';

/// The skill name a message starts with when none is set
/// (`TOM_FR_SKILL_NAME`).
const fleetRunDefaultSkill = 'tom_fleet_run';

// --- the orchestrator flags -------------------------------------------------

/// The settings of one fleet run: the orchestrator flags (`_fr_parse_args`)
/// and the environment the script reads (`TOM_FLEET_WS_SUFFIX`, ...).
class FleetRunOptions {
  /// The settings; every default is the script's.
  const FleetRunOptions({
    this.rounds = 2,
    this.strict = false,
    this.from = '',
    this.hosts = '',
    this.noVpnCheck = false,
    this.noStaleness = false,
    this.noDriverCheck = false,
    this.noBusyCheck = false,
    this.dirty = 'ask',
    this.guardHosts = false,
    this.skillName = fleetRunDefaultSkill,
    this.suffix = '',
    this.testGitconfig = 'gitconfig',
    this.entriesCompared = false,
    this.dryRun = false,
    this.quiet = false,
  });

  /// `--rounds <N>`: passes over the hosts (2: the round-trip).
  final int rounds;

  /// `--strict`: an unreachable peer stops the run.
  final bool strict;

  /// `--from <id>`: the id this machine goes by ('' `current_machine`).
  final String from;

  /// `--hosts a,b`: only these hosts are walked ('' all).
  final String hosts;

  /// `--no-vpn-check` (`TOM_FR_NO_VPN_CHECK=1`).
  final bool noVpnCheck;

  /// `--no-staleness-check` (`TOM_FR_NO_STALENESS=1`).
  final bool noStaleness;

  /// `--no-driver-check` (`TOM_FR_NO_DRIVER_CHECK=1`).
  final bool noDriverCheck;

  /// `--no-busy-check` (`TOM_FR_NO_BUSY_CHECK=1`): no stop for a peer that
  /// is writing (repo_skills.md § 2.4, rule 11).
  final bool noBusyCheck;

  /// `--dirty=ask|hold` (`TOM_FR_DIRTY`).
  final String dirty;

  /// `TOM_FR_GUARD_HOSTS=1`: the test-tree guard runs on every host of the
  /// plan (the skills that may walk test roots set it).
  final bool guardHosts;

  /// `TOM_FR_SKILL_NAME`: the skill that drives, first word of a message.
  final String skillName;

  /// `TOM_FLEET_WS_SUFFIX` (e.g. `_wsnew`): every host walked in its test
  /// root. Read from the environment, never from a flag.
  final String suffix;

  /// `TOM_FLEET_TEST_GITCONFIG`: the test folder's git configuration file.
  final String testGitconfig;

  /// `TOM_FR_ENTRIES_COMPARED=1`: a caller compared the entries of
  /// repos.yaml, so the convergence check says nothing about them.
  final bool entriesCompared;

  /// `--dry-run`.
  final bool dryRun;

  /// `--quiet`.
  final bool quiet;

  /// Whether `--hosts` names [id] (or `--hosts` was not given:
  /// `_fr_host_wanted`).
  bool wanted(String id) => hosts.isEmpty || ',$hosts,'.contains(',$id,');

  /// A copy with the fields given replaced.
  FleetRunOptions copyWith({
    int? rounds,
    bool? strict,
    String? from,
    String? hosts,
    bool? noVpnCheck,
    bool? noStaleness,
    bool? noDriverCheck,
    bool? noBusyCheck,
    String? dirty,
    bool? guardHosts,
    String? skillName,
    String? suffix,
    String? testGitconfig,
    bool? entriesCompared,
    bool? dryRun,
    bool? quiet,
  }) => FleetRunOptions(
    rounds: rounds ?? this.rounds,
    strict: strict ?? this.strict,
    from: from ?? this.from,
    hosts: hosts ?? this.hosts,
    noVpnCheck: noVpnCheck ?? this.noVpnCheck,
    noStaleness: noStaleness ?? this.noStaleness,
    noDriverCheck: noDriverCheck ?? this.noDriverCheck,
    noBusyCheck: noBusyCheck ?? this.noBusyCheck,
    dirty: dirty ?? this.dirty,
    guardHosts: guardHosts ?? this.guardHosts,
    skillName: skillName ?? this.skillName,
    suffix: suffix ?? this.suffix,
    testGitconfig: testGitconfig ?? this.testGitconfig,
    entriesCompared: entriesCompared ?? this.entriesCompared,
    dryRun: dryRun ?? this.dryRun,
    quiet: quiet ?? this.quiet,
  );

  /// [base] with what the environment says (`TOM_FLEET_WS_SUFFIX`,
  /// `TOM_FLEET_TEST_GITCONFIG`, `TOM_FR_NO_VPN_CHECK`,
  /// `TOM_FR_NO_STALENESS`, `TOM_FR_NO_DRIVER_CHECK`,
  /// `TOM_FR_NO_BUSY_CHECK`, `TOM_FR_DIRTY`,
  /// `TOM_FR_ENTRIES_COMPARED`), as the library's tunables read it.
  static FleetRunOptions fromEnvironment(
    Map<String, String> env, [
    FleetRunOptions base = const FleetRunOptions(),
  ]) {
    bool one(String k, bool d) => env.containsKey(k) ? env[k] == '1' : d;
    final cfg = env['TOM_FLEET_TEST_GITCONFIG'] ?? '';
    return base.copyWith(
      suffix: env['TOM_FLEET_WS_SUFFIX'] ?? base.suffix,
      testGitconfig: cfg.isEmpty ? base.testGitconfig : cfg,
      noVpnCheck: one('TOM_FR_NO_VPN_CHECK', base.noVpnCheck),
      noStaleness: one('TOM_FR_NO_STALENESS', base.noStaleness),
      noDriverCheck: one('TOM_FR_NO_DRIVER_CHECK', base.noDriverCheck),
      noBusyCheck: one('TOM_FR_NO_BUSY_CHECK', base.noBusyCheck),
      dirty: (env['TOM_FR_DIRTY'] ?? '').isEmpty
          ? base.dirty
          : env['TOM_FR_DIRTY'],
      entriesCompared: one('TOM_FR_ENTRIES_COMPARED', base.entriesCompared),
    );
  }
}

/// What [fleetRunParseArgs] answers: the settings, the arguments it left
/// (for the caller's "unknown argument(s)"), and the error line when the
/// flags are refused (the skill exits 2).
typedef FleetRunArgs = ({
  FleetRunOptions options,
  List<String> remaining,
  String? error,
});

final _digits = RegExp(r'^[0-9]+$');

/// `_fr_parse_args`: takes the orchestrator flags out of [args] (the
/// arguments `tom_parse_flags` left) onto [base]. `--no-lock` and
/// `--force-lock` are refused (there is no fleet lock); `--dirty` must be
/// ask, hold or usual; `--rounds` a positive integer.
FleetRunArgs fleetRunParseArgs(
  List<String> args, {
  FleetRunOptions base = const FleetRunOptions(),
}) {
  var o = base;
  var rounds = '${base.rounds}';
  final rest = <String>[];
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    String next() => ++i < args.length ? args[i] : '';
    switch (a) {
      case '--rounds':
        final v = next();
        rounds = v.isEmpty ? '2' : v;
      case '--strict':
        o = o.copyWith(strict: true);
      case '--from':
        o = o.copyWith(from: next());
      case '--no-lock' || '--force-lock':
        return (
          options: o,
          remaining: rest,
          error:
              '$a: this skill takes no fleet lock (no repository depends on '
              "another's commit); drop the flag",
        );
      case '--hosts':
        o = o.copyWith(hosts: next());
      case '--no-vpn-check':
        o = o.copyWith(noVpnCheck: true);
      case '--no-staleness-check':
        o = o.copyWith(noStaleness: true);
      case '--no-driver-check':
        o = o.copyWith(noDriverCheck: true);
      case '--no-busy-check':
        o = o.copyWith(noBusyCheck: true);
      default:
        if (a.startsWith('--hosts=')) {
          o = o.copyWith(hosts: a.substring(8));
        } else if (a.startsWith('--dirty=')) {
          o = o.copyWith(dirty: a.substring(8));
        } else {
          rest.add(a);
        }
    }
  }
  if (o.dirty != 'ask' && o.dirty != 'hold' && o.dirty != 'usual') {
    return (
      options: o,
      remaining: rest,
      error: "--dirty must be ask, hold or usual (got '${o.dirty}')",
    );
  }
  final n = _digits.hasMatch(rounds) ? int.tryParse(rounds) : null;
  if (n == null || n < 1) {
    return (
      options: o,
      remaining: rest,
      error: "--rounds must be a positive integer (got '$rounds')",
    );
  }
  return (options: o.copyWith(rounds: n), remaining: rest, error: null);
}

// --- the test roots ---------------------------------------------------------

String _noTrailingSlash(String s) =>
    s.endsWith('/') ? s.substring(0, s.length - 1) : s;

/// `_fr_suffixed_root`: the root this run uses on a host — the registry's
/// [root], or with [suffix] the test root
/// `<its parent><suffix>/<its folder>`.
String fleetRunSuffixedRoot(String root, String suffix) {
  final r = _noTrailingSlash(root);
  if (suffix.isEmpty) return r;
  final i = r.lastIndexOf('/');
  final parent = i < 0 ? r : r.substring(0, i);
  final folder = r.substring(i + 1);
  return '$parent$suffix/$folder';
}

/// `_fr_test_gitconfig`: the git configuration of the test folder holding
/// [root]: `<its parent>/<file>`.
String fleetRunTestGitconfig(String root, [String file = 'gitconfig']) {
  final r = _noTrailingSlash(root);
  final i = r.lastIndexOf('/');
  return '${i < 0 ? r : r.substring(0, i)}/$file';
}

/// `_fr_test_env`: the environment prefix of a `bash <script>` run in a
/// test root (`TOM_WS_ROOT='x' GIT_CONFIG_GLOBAL='y' `), '' without a
/// [suffix].
String fleetRunTestEnv(
  String root,
  String suffix, [
  String file = 'gitconfig',
]) => suffix.isEmpty
    ? ''
    : "TOM_WS_ROOT='${_noTrailingSlash(root)}' "
          "GIT_CONFIG_GLOBAL='${fleetRunTestGitconfig(root, file)}' ";

/// `_fr_test_env_export`: the same for an arbitrary command line
/// (`export A='x' B='y' && `).
String fleetRunTestEnvExport(
  String root,
  String suffix, [
  String file = 'gitconfig',
]) => suffix.isEmpty
    ? ''
    : "export TOM_WS_ROOT='${_noTrailingSlash(root)}' "
          "GIT_CONFIG_GLOBAL='${fleetRunTestGitconfig(root, file)}' && ";

// --- the VPN preflight ------------------------------------------------------

final _ipv4ish = RegExp(r'[^0-9.]');

/// `_fr_vpn_prefix_from_dests`: the /24 prefix (`10.20.30.`) of the first
/// destination (`user@address`) that is a bare IPv4 literal, or null when
/// none is. A hostname carries no subnet and is skipped.
String? fleetRunVpnPrefix(Iterable<String> dests) {
  for (final dest in dests) {
    final at = dest.lastIndexOf('@');
    final ip = at < 0 ? dest : dest.substring(at + 1);
    if (ip.isEmpty || _ipv4ish.hasMatch(ip)) continue;
    final parts = ip.split('.');
    if (parts.length != 4 || parts.any((x) => x.isEmpty)) continue;
    return '${parts[0]}.${parts[1]}.${parts[2]}.';
  }
  return null;
}

/// `_fr_parse_ip_addrs`: Linux `ip -4 -o addr show` → bare IPv4 addresses
/// (the fourth field, without the prefix length).
List<String> fleetRunParseIpAddrs(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty)
      () {
        final f = line.trim().split(RegExp(r'\s+'));
        return f.length > 3 ? f[3].split('/').first : '';
      }(),
];

final _ifconfigInet = RegExp(r'^[ \t]*inet ');

/// `_fr_parse_ifconfig_addrs`: macOS `ifconfig` → the address of every
/// `inet` row (never an `inet6` row), an `addr:` prefix removed.
List<String> fleetRunParseIfconfigAddrs(String text) => [
  for (final line in text.split('\n'))
    if (_ifconfigInet.hasMatch(line))
      () {
        final f = line.trim().split(RegExp(r'\s+'));
        final a = f.length > 1 ? f[1] : '';
        return a.startsWith('addr:') ? a.substring(5) : a;
      }(),
];

final _ipconfigV4 = RegExp(r'IPv4[^:]*: *([0-9][0-9.]*)');

/// `_fr_parse_ipconfig_addrs`: Windows `ipconfig` → the IPv4 addresses,
/// CRLF stripped, matched on the locale-invariant token `IPv4` and the
/// value after the colon (a German Windows says `IPv4-Adresse`).
List<String> fleetRunParseIpconfigAddrs(String text) => [
  for (final line in text.replaceAll('\r', '').split('\n'))
    if (_ipconfigV4.firstMatch(line) case final m?) m[1]!,
];

/// The VPN state of this machine against the fleet subnet.
enum FleetRunVpn {
  /// An address in the subnet (code 0).
  up,

  /// Addresses enumerated, none in the subnet (code 1).
  down,

  /// Nothing enumerable: fail open (code 2).
  unknown,
}

/// `_fr_vpn_verdict <prefix> <addr>...`: up (with the matching address),
/// down (addresses present, none in the subnet) or unknown (none
/// enumerable). The match is anchored and octet-aware: what follows the
/// prefix must be a numeric final octet.
({FleetRunVpn verdict, String? address}) fleetRunVpnVerdict(
  String prefix,
  Iterable<String> addrs,
) {
  var seen = false;
  for (final a in addrs) {
    if (a.isEmpty) continue;
    seen = true;
    if (!a.startsWith(prefix)) continue;
    final tail = a.substring(prefix.length);
    if (tail.isEmpty || !_digits.hasMatch(tail)) continue;
    return (verdict: FleetRunVpn.up, address: a);
  }
  return (
    verdict: seen ? FleetRunVpn.down : FleetRunVpn.unknown,
    address: null,
  );
}

// --- the run ledger and the advisory notes ----------------------------------

/// The network state of a ledger row: `local`, `online`, `offline` or
/// `unknown` (never probed).
typedef FleetRunNet = String;

/// The run ledger (`FR_LEDGER_*`): per host id, for the whole run (a
/// composite builds two plans), its network state and result. A new row is
/// `unknown` / `pending`; a failure is sticky; `skipped` never downgrades a
/// real result.
class FleetRunLedger {
  final _ids = <String>[];
  final _net = <String, String>{};
  final _result = <String, String>{};

  /// The host ids, in the order they were first recorded.
  List<String> get ids => List.unmodifiable(_ids);

  /// Whether nothing was recorded (no plan at all).
  bool get isEmpty => _ids.isEmpty;

  void _touch(String id) {
    if (_net.containsKey(id)) return;
    _ids.add(id);
    _net[id] = 'unknown';
    _result[id] = 'pending';
  }

  /// `_fr_ledger_net`: the last probe wins.
  void net(String id, String state) {
    _touch(id);
    _net[id] = state;
  }

  /// `_fr_ledger_result <id> <ok|failed|skipped>`.
  void result(String id, String state) {
    _touch(id);
    final cur = _result[id]!;
    if (cur == 'failed') return;
    if (state == 'skipped' && cur != 'pending') return;
    _result[id] = state;
  }

  /// `_fr_ledger_get_net` (a new row: `unknown`).
  String netOf(String id) {
    _touch(id);
    return _net[id]!;
  }

  /// `_fr_ledger_get_result` (a new row: `pending`).
  String resultOf(String id) {
    _touch(id);
    return _result[id]!;
  }

  /// `_fr_report_verdict`: true when no host failed and every host was
  /// covered (a `pending` host is a coverage hole; `skipped` is not).
  bool get verdictOk =>
      _ids.every((id) => _result[id] != 'failed' && _result[id] != 'pending');
}

/// The advisory notes (`FR_NOTES`): findings that do not move the verdict
/// and are re-printed at the foot of the report; one is never repeated.
class FleetRunNotes {
  final _notes = <String>[];

  /// The notes in order.
  List<String> get all => List.unmodifiable(_notes);

  /// `_fr_note`.
  void add(String text) {
    if (!_notes.contains(text)) _notes.add(text);
  }

  /// `_fr_note_reset`.
  void reset() => _notes.clear();
}

/// `_fr_note_staleness`: the notes for one findings file of
/// `tom_fleet_status --findings` ([text]: `threshold <h>` rows and
/// `stale <host> <layer> <behind> <lag> <verdict>` rows).
List<String> fleetRunStalenessNotes(String text) {
  var threshold = '?';
  final notes = <String>[];
  for (final line in text.split('\n')) {
    final f = line.split('\t');
    String at(int i) => i < f.length ? f[i] : '';
    switch (f.first) {
      case 'threshold':
        threshold = at(1);
      case 'stale':
        notes.add(
          'staleness: ${at(1)} (${at(2)}) was ${at(3)} commit(s) behind when '
          'this run started; the oldest had waited ${at(4)} '
          '(threshold ${threshold}h)',
        );
        final e = f.length > 5 ? f.sublist(5).join('\t') : '';
        if (e.contains('UNCOMMITTED')) {
          final i = e.indexOf('+ ');
          notes.add(
            '           ${at(1)} (${at(2)}) also held uncommitted work: '
            '${i < 0 ? e : e.substring(i + 2)}',
          );
        }
    }
  }
  return notes;
}

// --- the preflights' verdicts -----------------------------------------------

/// `_fr_skill_drift_list <driver_head> <id=head>...`: each host whose root
/// HEAD differs from [driverHead] as `id(head)`, in order; an empty or `?`
/// head (unreachable) is skipped. The count is the list's length.
List<String> fleetRunSkillDriftList(
  String driverHead,
  Iterable<(String, String)> heads,
) => [
  for (final (id, head) in heads)
    if (head.isNotEmpty && head != '?' && head != driverHead) '$id($head)',
];

/// `_fr_driver_verdict <code|ai|all> <rc> [<output>]`: `ok`, `failed`,
/// `unmeasured` (the host's checkout predates check_merge_drivers.sh: rc
/// 127, or bash's "No such file" through PowerShell) or, on a pass that
/// merges `_ai`, `unmeasured-block`.
String fleetRunDriverVerdict(String layer, int rc, [String out = '']) {
  if (rc == 0) return 'ok';
  if (rc == 127 || out.contains('check_merge_drivers.sh: No such file')) {
    return layer == 'code' ? 'unmeasured' : 'unmeasured-block';
  }
  return 'failed';
}

/// `_fr_guard_verdict <rc> <output>`: `ok` (rc 0 and the OK line),
/// `refused` (rc 2), `unmeasured` (no `_lib/test_tree_guard.sh` there) or
/// `failed`.
String fleetRunGuardVerdict(int rc, [String out = '']) {
  if (rc == 0 && out.contains('TOM_TEST_TREE_GUARD_OK')) return 'ok';
  if (rc == 2) return 'refused';
  if (rc == 127 || out.contains('test_tree_guard.sh: No such file')) {
    return 'unmeasured';
  }
  return 'failed';
}

// --- the builder election ---------------------------------------------------

/// One host as the election reads it.
typedef FleetRunCandidate = ({String id, bool build, String platform});

/// What [fleetRunElectBuilders] answers: per host index whether it builds,
/// and one line per platform naming its builder.
typedef FleetRunElection = ({List<bool> elected, List<String> lines});

/// `_fr_elect_builders`: ONE builder per binaries platform from the hosts
/// in the plan ([inPlan]: the indexes reachable in this run). Per platform,
/// in registry order: the first host in the plan flagged `build: true`;
/// else the first host of the platform in the plan (named as a fallback);
/// else nobody, and the platform is named NOT BUILT. A host without a
/// platform never builds. Registry order, not the plan's (driver first), so
/// the election is the same whichever host drives.
FleetRunElection fleetRunElectBuilders(
  List<FleetRunCandidate> hosts,
  Set<int> inPlan,
) {
  final elected = List<bool>.filled(hosts.length, false);
  final lines = <String>[];
  final platforms = <String>[];
  for (final h in hosts) {
    if (h.platform.isNotEmpty && !platforms.contains(h.platform)) {
      platforms.add(h.platform);
    }
  }
  int? first(bool Function(FleetRunCandidate h) test) {
    for (var i = 0; i < hosts.length; i++) {
      if (test(hosts[i]) && inPlan.contains(i)) return i;
    }
    return null;
  }

  for (final plat in platforms) {
    var builder = first((h) => h.platform == plat && h.build);
    if (builder != null) {
      lines.add('$plat: ${hosts[builder].id}');
    } else {
      builder = first((h) => h.platform == plat);
      lines.add(
        builder != null
            ? '$plat: ${hosts[builder].id} (its preferred builder is offline)'
            : '$plat: NOT BUILT - no reachable host of this platform',
      );
    }
    if (builder != null) elected[builder] = true;
  }
  return (elected: elected, lines: lines);
}
