/// One run of `buildkit :skill-fleet-status`: the port of
/// `.claude/skills/tom_fleet_status/tom_fleet_status.sh` (build_tom
/// 04_wst2). It asks every fleet host how far behind it is: per host one
/// probe (one SSH round-trip; in-process for the host it runs on), per host
/// and layer (`ai`, `code`) one row with the aggregate verdict, then every
/// repository that is not level, the workspaces per host, the unmerged run
/// branches, the old trees, and how each host was probed.
///
/// Exit 0 iff every registry host (every one `--hosts` names) was probed and
/// none is stale, sitting on old unpushed work, missing a clone or off a
/// pin; 1 otherwise ("could not probe" included).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../skill_repos.dart';
import 'fleet_skill_support.dart';
import 'fleet_status_probe.dart';
import 'fleet_status_verdicts.dart';
import 'fleet_walk.dart';

/// The options of a run (the skill's flags).
class FleetStatusOptions {
  /// The options; the defaults are the skill's.
  const FleetStatusOptions({
    this.maxLagHours = 24,
    this.maxSyncDays = 14,
    this.layer = 'all',
    this.findings,
    this.onlyHosts,
  });

  /// `--max-lag-hours`: past it a repository missing work is STALE.
  final int maxLagHours;

  /// `--max-sync-days`: a host without a sync in it is listed.
  final int maxSyncDays;

  /// `--layer`: ai, code or all.
  final String layer;

  /// `--findings`: the file the findings are written to.
  final String? findings;

  /// `--hosts`: the hosts asked (comma-separated); null: every one.
  final String? onlyHosts;
}

/// One run over the fleet (see the library comment).
class FleetStatusRun {
  /// A run of the root [root] from the host [localId].
  FleetStatusRun({
    required this.root,
    required this.localId,
    required this.setup,
    required this.walk,
    required this.log,
    required this.out,
    this.options = const FleetStatusOptions(),
    this.suffix = '',
    this.oldTreeSeconds,
    this.environment,
    int? now,
  }) : now = now ?? fleetNow();

  /// The root (`WS`).
  final String root;

  /// The fleet id of this host.
  final String localId;

  /// The parsed `.tom/fleet.yaml`.
  final Map<String, Object?> setup;

  /// The walk: ssh, the Git Bash wrap, reachability.
  final FleetWalk walk;

  /// The log lines.
  final FleetLog log;

  /// stdout (the table, the lists).
  final StringSink out;

  /// The options.
  final FleetStatusOptions options;

  /// `TOM_FLEET_WS_SUFFIX`: probe each host's test root instead.
  final String suffix;

  /// `TFS_OLD_DU_SECONDS`, passed on to every probe.
  final String? oldTreeSeconds;

  /// The environment of git and of the probes (tests).
  final Map<String, String>? environment;

  /// Now, unix seconds.
  final int now;

  String get _manifest => p.join(root, kReposManifestFile);

  int _stale = 0, _holes = 0, _rows = 0, _seen = 0;
  int _abandoned = 0, _incomplete = 0, _lagging = 0;
  final _unsynced = <String>[];
  final _details = <String>[];
  final _runBranches = <String>[];
  final _oldTrees = <String>[];
  final _viaBuildkit = <String>[];
  final _notProbed = <String>[];
  final _workspaces = <String>[];
  late final List<String> _wsPaths = _workspacePaths();
  late final String _quests = fleetAiQuests(root, localId);

  void _row(List<String> f) => out.writeln(
    '  ${fleetPadRight(f[0], 14)} ${fleetPadRight(f[1], 9)} '
    '${fleetPadRight(f[2], 5)} ${fleetPadRight(f[3], 10)} '
    '${fleetPadLeft(f[4], 7)} ${fleetPadRight(f[5], 11)} '
    '${fleetPadRight(f[6], 11)} ${f[7]}',
  );

  /// The run; answers the exit code (0 or 1).
  Future<int> run() async {
    _startFindings();
    log.step(
      'fleet status — is every host looking at the same corpus? (every '
      'repository of repos.yaml)',
    );
    if (suffix.isNotEmpty) {
      log.warn(
        '  TEST ROOTS: TOM_FLEET_WS_SUFFIX=$suffix — each host is probed in '
        '<parent>$suffix/<root folder>',
      );
    }
    out.writeln();
    _row(const [
      'HOST',
      'NETWORK',
      'LAYER',
      'HEAD',
      'BEHIND',
      'LAG',
      'SYNCED',
      'VERDICT',
    ]);
    final hosts = fleetHostsOf(setup);
    for (final h in hosts) {
      await _host(h);
    }
    out.writeln();
    _lists();
    return _verdict(fleetExpectedHosts(setup));
  }

  void _startFindings() {
    final f = options.findings;
    if (f == null || f.isEmpty) return;
    try {
      File(f).writeAsStringSync('');
      fleetFinding(f, ['threshold', options.maxLagHours]);
    } on FileSystemException catch (e) {
      log.error('$f: ${e.osError?.message ?? e.message}');
    }
  }

  void _finding(List<Object?> fields) {
    try {
      fleetFinding(options.findings, fields);
    } on FileSystemException {
      // `>>` into a file that cannot be written: bash says so and goes on.
    }
  }

  /// The root probed on a host (`_tfs_host_root`).
  String _hostRoot(String registryRoot) {
    final r = registryRoot.endsWith('/')
        ? registryRoot.substring(0, registryRoot.length - 1)
        : registryRoot;
    if (suffix.isEmpty) return r;
    final slash = r.lastIndexOf('/');
    final parent = slash < 0 ? r : r.substring(0, slash);
    final name = slash < 0 ? r : r.substring(slash + 1);
    return '$parent$suffix/$name';
  }

  /// The buildkit of a peer's tree (`_tfs_host_buildkit`): by the binaries
  /// entry of repos.yaml for that host and its platform; empty when it
  /// cannot be told (the probe then looks on the host's PATH).
  String _hostBuildkit(FleetHost h, String hostRoot) {
    if (h.platform.isEmpty || h.platform == '-') return '';
    String? rel;
    try {
      final rows = SkillReposQuery(
        manifestFile: _manifest,
        host: h.id,
        kinds: const ['binaries'],
      ).run('entries');
      for (final r in rows) {
        final f = r.split('\t');
        if (f.length > 1) {
          rel = f[1];
          break;
        }
      }
    } on Object {
      rel = null;
    }
    if (rel == null || rel.isEmpty) return '';
    final exe = h.platform.startsWith('win32-') ? '.exe' : '';
    return '$hostRoot/$rel/tom/${h.platform}/buildkit$exe';
  }

  List<String> _workspacePaths() {
    try {
      return [
        for (final r in SkillReposQuery(
          manifestFile: _manifest,
          root: root,
        ).run('workspaces'))
          if (r.split('\t').length > 1 && r.split('\t')[1].isNotEmpty)
            r.split('\t')[1],
      ];
    } on Object {
      return const [];
    }
  }

  /// The probe's output for one host (`_tfs_run_probe`).
  Future<String> _probe(FleetHost h, String hostRoot) {
    if (walk.isLocal(h)) {
      return fleetLocalProbe(
        root: hostRoot,
        host: h.id,
        quests: _quests,
        environment: environment,
        oldTreeSeconds: int.tryParse(oldTreeSeconds ?? '') ?? 45,
      );
    }
    return walk.runStdin(
      h,
      fleetProbeScript(
        root: hostRoot,
        quests: _quests,
        host: h.id,
        buildkit: _hostBuildkit(h, hostRoot),
        oldTreeSeconds: oldTreeSeconds,
      ),
    );
  }

  void _hole(FleetHost h, String net, String why) {
    _row([h.id, net, '-', '?', '?', '-', '-', why]);
    _holes++;
    _rows++;
  }

  Future<void> _host(FleetHost h) async {
    var hostRoot = _hostRoot(h.root);
    if (walk.isLocal(h) && suffix.isEmpty) hostRoot = root;
    _seen++;
    final only = options.onlyHosts;
    if (only != null && only.isNotEmpty && !',$only,'.contains(',${h.id},')) {
      _row([h.id, '-', '-', '-', '-', '-', '-', 'not asked (--hosts)']);
      return;
    }
    final net = (await walk.network(h)).name;
    if (net == 'offline') {
      _row([h.id, 'offline', '-', '?', '?', '-', '-', 'unreachable']);
      _holes++;
      _rows++;
      return;
    }
    final payload = await _probe(h, hostRoot);
    final lines = payload.split('\n');
    if (payload.contains('VIA\tbuildkit')) _viaBuildkit.add(h.id);
    final noskill = _firstField(lines, 'NOSKILL', 1);
    if (noskill != null && noskill.isNotEmpty) {
      _hole(h, net, 'not probed: buildkit there has no :skill-status');
      _notProbed.add(
        '${h.id}: found $noskill - run tom_pull_binaries there (buildkit '
        '1.40.1 or later)',
      );
      return;
    }
    if (!payload.contains('PROBED\t')) {
      var why = payload.contains('NOROOT')
          ? 'no tree at $hostRoot'
          : 'probe failed';
      if (payload.contains('PROBEFAILED\t')) {
        final f = lines
            .firstWhere((l) => l.split('\t').first == 'PROBEFAILED')
            .split('\t');
        why =
            'buildkit :skill-status refused there: exit '
            '${f.length > 1 ? f[1] : ''}, ${f.length > 2 ? f[2] : ''}';
      }
      _hole(h, net, why);
      return;
    }
    for (final layer in const ['ai', 'code']) {
      if (options.layer != 'all' && options.layer != layer) continue;
      if (layer == 'ai' && !h.ai) continue;
      _layer(h, net, layer, payload);
    }
    final wl = _workspacesLine(h.id, lines);
    if (wl.isNotEmpty) _workspaces.add(wl);
    _extras(h.id, lines);
  }

  String? _firstField(List<String> lines, String tag, int n) {
    for (final l in lines) {
      final f = l.split('\t');
      if (f.first == tag) return f.length > n ? f[n] : '';
    }
    return null;
  }

  void _layer(FleetHost h, String net, String layer, String payload) {
    final s = fleetLayerSummary(layer, options.maxLagHours, payload, now);
    if (s.repos == 0) {
      _row([
        h.id,
        net,
        layer,
        '?',
        '?',
        '-',
        '-',
        'no repository of this layer in repos.yaml for this host',
      ]);
      _holes++;
      _rows++;
      return;
    }
    final verdict = s.verdict;
    if (s.bad) _stale++;
    if (verdict.contains('UNCOMMITTED')) _abandoned++;
    if (verdict.contains('MISSING') ||
        verdict.contains('OFF PIN') ||
        verdict.contains('NO BRANCH')) {
      _incomplete++;
    }
    if (verdict.startsWith('STALE') || verdict.contains('UNPUSHED')) {
      _lagging++;
    }
    var lag = fleetAge(s.lagAt, now);
    if (lag.isEmpty) lag = '—';
    if (verdict.startsWith('STALE')) {
      _finding(['stale', h.id, layer, s.behind, lag, verdict]);
    }
    String synced;
    if (walk.isLocal(h)) {
      synced = 'here';
    } else {
      final age = fleetAge(s.syncAt, now);
      synced = age.isNotEmpty ? '$age ago' : 'none';
      if (fleetSyncIsOld(s.syncAt, options.maxSyncDays, now)) {
        _unsynced.add('${h.id}/$layer');
      }
    }
    _row([
      h.id,
      net,
      layer,
      s.head.isEmpty ? '?' : s.head,
      '${s.behind}',
      lag,
      synced,
      '$verdict  [${s.repos} repos]',
    ]);
    _rows++;
    for (final d in s.details.split('\n')) {
      if (d.isNotEmpty) _details.add('${h.id} $layer  $d');
    }
  }

  /// `<id>  <present ones>   not on <id>: <others>` (last path segments);
  /// empty when repos.yaml lists no workspace (`_tfs_workspaces_line`).
  String _workspacesLine(String id, List<String> lines) {
    if (_wsPaths.isEmpty) return '';
    final on = <String>[], off = <String>[];
    for (final w in _wsPaths) {
      final present = lines.any((l) {
        final f = l.split('\t');
        return f.length > 2 &&
            f[0] == 'REPO' &&
            f[1] == w &&
            f[2] == 'workspace';
      });
      (present ? on : off).add(w.split('/').last);
    }
    final offText = off.isEmpty ? '' : '   not on $id: ${off.join(', ')}';
    return '$id  ${on.isEmpty ? '(none)' : on.join(', ')}$offText';
  }

  void _extras(String id, List<String> lines) {
    for (final l in lines) {
      final f = fleetReadFields(l, 5);
      switch (f[0]) {
        case 'RUNBRANCH':
          _runBranches.add(
            "$id  ${f[1]}: run branch '${f[2]}' has ${f[3]} commit(s) not "
            'merged (${f[4]})',
          );
        case 'OLDTREE':
          final b = f[2];
          final String size;
          if (RegExp(r'^[0-9]+$').hasMatch(b)) {
            final kib = int.parse(b);
            size = '${kib ~/ 1048576}.${(kib % 1048576) * 10 ~/ 1048576} GiB';
          } else {
            size = 'size not measured (took too long)';
          }
          _oldTrees.add('$id  ${f[1]} — $size');
      }
    }
  }

  void _list(String heading, List<String> items, {bool warn = false}) {
    if (items.isEmpty) return;
    warn ? log.warn(heading) : log.info(heading);
    for (final d in items) {
      out.writeln('    $d');
    }
  }

  void _lists() {
    _list('repositories that are not level:', _details);
    _list(
      'workspaces per host (each is covered where it is cloned; a host '
      'without one is not behind on it):',
      _workspaces,
    );
    _list(
      'run branches not merged (.worktrees/): their work is on one host only '
      'until the run is merged',
      _runBranches,
    );
    _list(
      'old trees beside the root (the tree before the cutover; deleted once '
      'the new one has proven itself):',
      _oldTrees,
    );
    if (_viaBuildkit.isNotEmpty) {
      log.info(
        "probed by the host's buildkit (:skill-status): "
        '${_viaBuildkit.join(',')}',
      );
    }
    _list(
      'not probed (buildkit there has no :skill-status):',
      _notProbed,
      warn: true,
    );
  }

  int _verdict(int expected) {
    if (_rows == 0) {
      log.error('no fleet host was probed — nothing was checked');
      return 1;
    }
    if (!fleetCoverageOk(_seen, expected)) {
      log.error(
        'walked $_seen of $expected registry hosts — the sweep is incomplete '
        'and its verdict means nothing',
      );
      return 1;
    }
    final maxH = options.maxLagHours;
    if (_unsynced.isNotEmpty) {
      log.info(
        'no sync in the last ${options.maxSyncDays} days: '
        '${_unsynced.join(',')}',
      );
      log.info(
        '  its merge drivers have not been checked since; the next sync '
        'checks them before it merges',
      );
    }
    if (_stale == 0 && _holes == 0) {
      final only = options.onlyHosts;
      if (only != null && only.isNotEmpty) {
        log.step(
          'LEVEL — the hosts asked ($only) are level (threshold ${maxH}h); '
          'the others were not asked',
        );
      } else {
        log.step('CONVERGED — every host is level (threshold ${maxH}h)');
      }
      return 0;
    }
    if (_lagging > 0) {
      final d = setup['driver'];
      final driver = d == null || d == '' || d == false
          ? 'see .tom/fleet.yaml'
          : '$d';
      log.error(
        '$_lagging host/layer(s) past the ${maxH}h threshold — the user '
        'starts /tom_full_reconcile from the driver ($driver)',
      );
    }
    if (_incomplete > 0) {
      log.error(
        '$_incomplete host/layer(s) have a clone MISSING, an upstream OFF its '
        'PIN or a branch origin does not have — /tom_pull_code on that host '
        'clones and re-pins; `tom_repos --check` names each difference',
      );
    }
    if (_abandoned > 0) {
      log.warn(
        '$_abandoned stale host/layer(s) hold UNCOMMITTED work — look at it '
        'on the host before anything fast-forwards that tree',
      );
    }
    if (_holes > 0) {
      log.warn(
        '$_holes host/layer(s) could not be probed — their state is UNKNOWN, '
        'not fine',
      );
    }
    return 1;
  }
}
