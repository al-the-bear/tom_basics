/// `tom_dirty_work --fleet`: every reachable host of the fleet setup
/// scanned, ONE decision document for all of them (`_fr_build_plan` and
/// `_fr_dirty_preflight` of `fleet_run_lib.sh` with `--dirty=ask`, the
/// staleness sweep off). The plan here is the dirty-work part of the fleet
/// run's: the hosts of `.tom/fleet.yaml` (`--hosts` keeps those named), this
/// host first, then every peer that answers; the fleet run's VPN preflight,
/// its plan print and its run report are the fleet-run orchestrator's.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../code/skill_log.dart';
import '../skill_fleet.dart';
import 'dirty_apply.dart';
import 'dirty_preflight.dart';

/// The flags of a fleet run that `--fleet` takes (`_fr_parse_args`).
class DwFleetOptions {
  /// `--hosts`, `--from`, `--strict`.
  const DwFleetOptions({this.hosts = '', this.from = '', this.strict = false});

  /// `--hosts a,b`: only these hosts ('' all).
  final String hosts;

  /// `--from <id>`: the id this host goes by ('' `current_machine`).
  final String from;

  /// `--strict`: an unreachable peer stops the run.
  final bool strict;

  bool wanted(String id) => hosts.isEmpty || ',$hosts,'.contains(',$id,');
}

/// This host's scan rows (`tom_dirty_work --scan` run locally): the rows
/// with their `SCANNED` line, or null when the scan did not finish.
typedef DwLocalScan = Future<List<String>?> Function();

/// Whether a peer answers (`_fr_reachable`).
typedef DwReachable = Future<bool> Function(DwFleetHost host);

/// The default [DwReachable]: `ssh <dest> true` (batch mode, 5 s
/// timeout) exits 0.
Future<bool> dwSshReachable(DwFleetHost host) async {
  try {
    final r = await Process.run('ssh', [
      '-n',
      '-o',
      'BatchMode=yes',
      '-o',
      'ConnectTimeout=5',
      host.ssh,
      'true',
    ]);
    return r.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// The plan: the hosts to scan (this host first) and the unreachable ones.
typedef DwFleetPlan = ({List<DwFleetHost> order, List<String> unreachable});

/// `_fr_build_plan 0` for the dirty-work run: null (after its error line)
/// when the setup names no host, none is reachable, or `--strict` met an
/// unreachable peer.
Future<DwFleetPlan?> dwFleetPlan(
  Map<String, Object?> setup, {
  required String me,
  required DwFleetOptions options,
  required DwReachable reachable,
  required SkillLog log,
  String suffix = '',
}) async {
  final hosts = <DwFleetHost>[];
  for (final row in fleetRows(setup)) {
    if (!options.wanted(row[0])) {
      log.info('  skip ${row[0]} — not named by --hosts ${options.hosts}');
      continue;
    }
    hosts.add((
      id: row[0],
      ssh: row[1],
      root: dwSuffixedRoot(row[2], suffix),
      shell: row[3],
    ));
  }
  if (hosts.isEmpty) {
    log.error('tom_dirty_work: no hosts in fleet_hosts registry');
    return null;
  }
  final order = [...hosts.where((h) => h.id == me)];
  if (order.isEmpty) {
    log.warn(
      "  driver '$me' is not in the registry (or filtered out) — running "
      'peers only',
    );
  }
  final unreachable = <String>[];
  for (final h in hosts.where((h) => h.id != me)) {
    if (log.dryRun || await reachable(h)) {
      order.add(h);
    } else {
      unreachable.add(h.id);
      log.warn('  unreachable — skipping: ${h.id} (${h.ssh})');
    }
  }
  if (order.isEmpty) {
    log.error('tom_dirty_work: no reachable hosts');
    return null;
  }
  if (unreachable.isNotEmpty && options.strict) {
    log.error(
      'tom_dirty_work: strict mode — ${unreachable.length} host(s) '
      'unreachable (${unreachable.join(' ')}); aborting',
    );
    return null;
  }
  return (order: order, unreachable: unreachable);
}

/// `_fr_suffixed_root`: the registry's root, or with a test suffix
/// `<its parent><suffix>/<its folder>`.
String dwSuffixedRoot(String root, String suffix) {
  final r = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
  if (suffix.isEmpty) return r;
  final i = r.lastIndexOf('/');
  return '${r.substring(0, i < 0 ? 0 : i)}$suffix/${r.substring(i + 1)}';
}

final _scanRow = RegExp(
  r'^(DIRTY|GROUP|OWNER|IGNORED|STAMP|UNKNOWN|SCANNED)\t',
);

/// `_fr_dirty_preflight tom_dirty_work` with `--dirty=ask`: scans every
/// host of [plan] and, with uncommitted work on any, renders the document
/// and announces it. Answers 0 (nothing to decide, or the dry run), 3
/// (decision needed), 1 (the document could not be rendered); the notes for
/// the closing lines are added to [notes].
Future<int> dwFleetPreflight(
  DwFleetPlan plan, {
  required String root,
  required String me,
  required DwLocalScan localScan,
  required DwRemoteRun remote,
  required SkillLog log,
  required List<String> notes,
  String skill = 'tom_dirty_work',
  DateTime? now,
}) async {
  if (log.dryRun) {
    log.info('  dirty-work preflight: skipped (--dry-run)');
    return 0;
  }
  final at = now ?? DateTime.now();
  final tsv = dwScanTsvPath(root, at);
  Directory(p.dirname(tsv)).createSync(recursive: true);
  final buffer = StringBuffer();
  log.step(
    '  dirty-work preflight — uncommitted work on the hosts this run will walk',
  );
  final notScanned = <String>[];
  final blind = <String>[];
  for (final h in plan.order) {
    final (rows, exit) = await _scanHost(h, me, localScan, remote);
    if (rows == null) {
      notScanned.add(
        exit == 2
            ? '${h.id}=refused: its buildkit has no :skill-dirty-scan (run '
                  'tom_pull_binaries there)'
            : '${h.id}=no scan result (exit $exit; its checkout may have no '
                  'tom_dirty_work yet: reconcile it once)',
      );
      blind.add(h.id);
      continue;
    }
    buffer.write(
      dwScanTsv(h.id, [
        for (final r in rows)
          if (_scanRow.hasMatch(r)) r,
      ]),
    );
  }
  File(tsv).writeAsStringSync('$buffer');
  for (final u in plan.unreachable) {
    notScanned.add('$u=offline');
  }
  if (blind.isNotEmpty) {
    _note(
      notes,
      'dirty-work: NOT scanned on ${blind.join(' ')} — uncommitted work '
      'there was not asked about, and an old reconcile there may still '
      'commit it',
    );
  }
  return _decide(tsv, '$buffer', notScanned, skill, at, log, notes);
}

Future<(List<String>?, int)> _scanHost(
  DwFleetHost h,
  String me,
  DwLocalScan localScan,
  DwRemoteRun remote,
) async {
  if (h.id == me) {
    final rows = await localScan();
    return (rows, rows == null ? 1 : 0);
  }
  final r = await remote(h, const ['--scan']);
  final rows = r.out.split('\n');
  if (!rows.any((l) => l.startsWith('SCANNED'))) return (null, r.exit);
  return (rows, r.exit);
}

void _note(List<String> notes, String text) {
  if (!notes.contains(text)) notes.add(text);
}

Future<int> _decide(
  String tsv,
  String text,
  List<String> notScanned,
  String skill,
  DateTime at,
  SkillLog log,
  List<String> notes,
) async {
  final rows = [
    for (final l in text.split('\n'))
      if (l.isNotEmpty) l.split('\t'),
  ];
  final unknown = [
    for (final r in rows)
      if (r.length > 3 && r[1] == 'UNKNOWN') '${r[0]}:${r[3]}',
  ];
  if (unknown.isNotEmpty) {
    _note(
      notes,
      'unknown nested repositories (no entry of repos.yaml; not reconciled): '
      '${unknown.join(' ')}',
    );
  }
  final dirty = [
    for (final r in rows)
      if (r.length > 1 && r[1] == 'DIRTY') r,
  ];
  if (dirty.isEmpty) {
    log.info(
      '  dirty-work preflight: nothing uncommitted on the scanned hosts',
    );
    File(tsv).deleteSync();
    return 0;
  }
  final groups = rows.where((r) => r.length > 1 && r[1] == 'GROUP').length;
  final hosts = {for (final r in dirty) r[0]}.toList()..sort();
  final String doc;
  try {
    doc = skillDirtyRenderDecisionDoc(
      tsv: tsv,
      skill: skill,
      notScanned: notScanned,
      now: at,
    );
  } on Object {
    log.error('  dirty-work preflight: could not render the decision document');
    return 1;
  }
  skillDirtyAnnounce(
    log,
    doc: doc,
    files: dirty.length,
    groups: groups,
    hosts: hosts.join(' '),
    skill: skill,
    fleet: true,
  );
  return 3;
}
