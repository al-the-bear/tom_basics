/// The pure decisions behind `buildkit :skill-fleet-status`: the port of
/// `.claude/skills/_lib/status_probe_lib.sh` (build_tom 04_wst2). No ssh, no
/// git: they read the rows a host's `buildkit :skill-status --rows` prints.
///
/// A host has one REPO row per repository of its repos.yaml, so the verdict
/// of a host and layer is an aggregate ([fleetLayerSummary]): it names the
/// WORST repository and how many are stale.
library;

import 'dart:io';

/// Now as unix seconds: `TFS_NOW_OVERRIDE` when set (tests), else the clock
/// (`_tfs_now`).
int fleetNow() =>
    int.tryParse(Platform.environment['TFS_NOW_OVERRIDE'] ?? '') ??
    DateTime.now().millisecondsSinceEpoch ~/ 1000;

bool _noTime(String? ts) => ts == null || ts.isEmpty || ts == '0' || ts == '-';

int _arith(String s) => int.tryParse(s.trim()) ?? 0;

/// The age of the unix time [ts] at [now]: `46d 9h`, `3h 12m` or `6m`;
/// empty for an empty, `0` or `-` time (`_tfs_age`).
String fleetAge(String? ts, int now) {
  if (_noTime(ts)) return '';
  var secs = now - _arith(ts!);
  if (secs < 0) secs = 0;
  final d = secs ~/ 86400;
  final h = (secs % 86400) ~/ 3600;
  final m = (secs % 3600) ~/ 60;
  if (d > 0) return '${d}d ${h}h';
  if (h > 0) return '${h}h ${m}m';
  return '${m}m';
}

/// Whole hours since [ts] (truncated toward zero); 0 for an empty, `0` or
/// `-` time (`_tfs_hours_since`).
int fleetHoursSince(String? ts, int now) {
  if (_noTime(ts)) return 0;
  return (now - _arith(ts!)) ~/ 3600;
}

/// Whether the last sync [ts] is older than [maxDays], or there is none on
/// record (a reflog keeps ninety days: a clone with no sync in it has not
/// synced for at least that long) (`_tfs_sync_is_old`).
bool fleetSyncIsOld(String? ts, int maxDays, int now) {
  if (ts == null || ts.isEmpty || ts == '-') return true;
  return fleetHoursSince(ts, now) >= maxDays * 24;
}

/// One tab-separated findings record ([fields] joined), appended to [file];
/// nothing when [file] is null or empty (`_tfs_finding`).
void fleetFinding(String? file, List<Object?> fields) {
  if (file == null || file.isEmpty) return;
  File(file).writeAsStringSync('${fields.join('\t')}\n', mode: FileMode.append);
}

/// The last two segments of a repository path, `the root` for `.`
/// (`_tfs_short`).
String fleetShort(String rel) {
  if (rel == '.') return 'the root';
  final parts = rel.split('/');
  return parts.length >= 2 ? '${parts[parts.length - 2]}/${parts.last}' : rel;
}

final _digits = RegExp(r'^[0-9]+$');

int _count(String? v) => v != null && _digits.hasMatch(v) ? int.parse(v) : 0;

/// The verdict of one repository and whether it needs attention
/// (`_tfs_repo_verdict`).
///
/// LAG IS NOT THE AGE OF HEAD: behind 0 is `current` however old HEAD is; a
/// repository is STALE when it has been missing work for [maxHours] or
/// longer. Uncommitted work is named only on a stale clone; work sitting
/// unpushed past [maxHours] is UNPUSHED.
({String verdict, bool bad}) fleetRepoVerdict({
  required String state,
  String? behind,
  String? lagAt,
  String? ahead,
  String? unpushedAt,
  int maxHours = 24,
  String? dirty,
  required int now,
}) {
  switch (state) {
    case 'missing':
      return (verdict: 'MISSING', bad: true);
    case 'offpin':
      return (verdict: 'OFF PIN', bad: true);
    case 'nobranch':
      return (verdict: 'NO BRANCH ON ORIGIN', bad: true);
  }
  final b = _count(behind);
  final a = _count(ahead);
  final d = _count(dirty);
  var out = 'current';
  var bad = false;
  var stale = false;
  if (b > 0) {
    if (fleetHoursSince(lagAt, now) >= maxHours) {
      out = 'STALE';
      bad = true;
      stale = true;
    } else {
      out = 'behind';
    }
  }
  if (stale && d > 0) out = '$out + UNCOMMITTED $d';
  if (a > 0) {
    if (fleetHoursSince(unpushedAt, now) >= maxHours) {
      out = '$out + UNPUSHED $a';
      bad = true;
    } else {
      out = '$out + ahead $a';
    }
  }
  return (verdict: out, bad: bad);
}

/// The kinds of repos.yaml that make up a layer (`_tfs_layer_kinds`):
/// `ai` is `ai` and `quest`; every other layer (`code`) the root, code,
/// workspace, fork and upstream. `binaries` is in neither.
Set<String> fleetLayerKinds(String layer) => layer == 'ai'
    ? const {'ai', 'quest'}
    : const {'root', 'code', 'workspace', 'fork', 'upstream'};

/// The aggregate of one host and layer (the `TFS_L_*` values of
/// `_tfs_layer_summary`).
class FleetLayerSummary {
  /// Repositories of the layer in the probe.
  int repos = 0;

  /// One line: the worst repository and the counts.
  String verdict = '';

  /// Whether the layer needs attention.
  bool bad = false;

  /// Commits behind, summed over the layer.
  int behind = 0;

  /// The oldest lag time among the repositories that are behind ('' none).
  String lagAt = '';

  /// HEAD of the layer's lead repository (the root; `_ai`).
  String head = '?';

  /// The last sync of the lead repository ('' none).
  String syncAt = '';

  /// Repositories that are STALE.
  int stale = 0;

  /// One line per repository that is not `current`, each ending in `\n`.
  String details = '';

  /// Uncommitted files of the stale repositories.
  int uncommitted = 0;
}

/// The REPO rows of [payload] of the layer [layer] aggregated, with the
/// threshold [maxHours] (`_tfs_layer_summary`).
FleetLayerSummary fleetLayerSummary(
  String layer,
  int maxHours,
  String payload,
  int now,
) {
  final kinds = fleetLayerKinds(layer);
  final s = FleetLayerSummary();
  var nBehind = 0, nUnpushed = 0, nAhead = 0;
  var nMissing = 0, nOffpin = 0, nNobranch = 0;
  var worst = '', worstBehind = '0', worstLagAt = '', worstUnpushed = '';
  var firstMissing = '', firstOffpin = '', firstNobranch = '';
  for (final line in payload.split('\n')) {
    final f = _readFields(line, 11);
    if (f[0] != 'REPO') continue;
    final rel = f[1], kind = f[2], state = f[3], head = f[4];
    final lagAt = f[6], dirty = f[9], sync = f[10];
    var behind = f[5];
    if (!kinds.contains(kind)) continue;
    s.repos++;
    if (kind == 'root' || (kind == 'ai' && rel.split('/').last == '_ai')) {
      s.head = head;
      s.syncAt = sync;
    }
    final v = fleetRepoVerdict(
      state: state,
      behind: behind,
      lagAt: lagAt,
      ahead: f[7],
      unpushedAt: f[8],
      maxHours: maxHours,
      dirty: dirty,
      now: now,
    );
    if (v.bad) s.bad = true;
    switch (v.verdict) {
      case 'MISSING':
        nMissing++;
        if (firstMissing.isEmpty) firstMissing = rel;
      case 'OFF PIN':
        nOffpin++;
        if (firstOffpin.isEmpty) firstOffpin = rel;
      case 'NO BRANCH ON ORIGIN':
        nNobranch++;
        if (firstNobranch.isEmpty) firstNobranch = rel;
    }
    if (!_digits.hasMatch(behind)) behind = '0';
    final b = int.parse(behind);
    if (b > 0) {
      nBehind++;
      s.behind += b;
      if (_digits.hasMatch(lagAt) &&
          (s.lagAt.isEmpty || int.parse(lagAt) < int.parse(s.lagAt))) {
        s.lagAt = lagAt;
      }
    }
    if (v.verdict.startsWith('STALE')) {
      s.stale++;
      final worstAt = int.parse(worstLagAt.isEmpty ? '9999999999' : worstLagAt);
      if (worst.isEmpty ||
          (_digits.hasMatch(lagAt) && int.parse(lagAt) < worstAt)) {
        worst = rel;
        worstBehind = behind;
        worstLagAt = lagAt;
      }
      if (_digits.hasMatch(dirty)) s.uncommitted += int.parse(dirty);
    }
    if (v.verdict.contains('UNPUSHED')) {
      nUnpushed++;
      if (worstUnpushed.isEmpty) worstUnpushed = rel;
    } else if (v.verdict.contains(' + ahead ')) {
      nAhead++;
    }
    if (v.verdict != 'current') {
      final extra = b > 0 ? ' ($b behind, oldest ${fleetAge(lagAt, now)})' : '';
      s.details = '${s.details}$rel: ${v.verdict}$extra\n';
    }
  }
  String out;
  if (s.stale > 0) {
    out =
        'STALE ${s.stale}/${s.repos}, worst ${fleetShort(worst)} '
        '($worstBehind behind, ${fleetAge(worstLagAt, now)})';
    if (s.uncommitted > 0) out = '$out + UNCOMMITTED ${s.uncommitted}';
  } else if (nBehind > 0) {
    out = 'behind $nBehind/${s.repos}';
  } else {
    out = 'current';
  }
  if (nUnpushed > 0) {
    out = '$out + UNPUSHED in $nUnpushed (${fleetShort(worstUnpushed)})';
  }
  if (nAhead > 0) out = '$out + ahead in $nAhead';
  if (nMissing > 0) {
    out = '$out + MISSING $nMissing (${fleetShort(firstMissing)})';
  }
  if (nOffpin > 0) out = '$out + OFF PIN $nOffpin (${fleetShort(firstOffpin)})';
  if (nNobranch > 0) {
    out =
        '$out + NO BRANCH ON ORIGIN $nNobranch (${fleetShort(firstNobranch)})';
  }
  s.verdict = out;
  return s;
}

/// [line] split as bash `IFS=$'\t' read -r` with [n] variables splits it: a
/// tab is whitespace to `read`, so runs of tabs count as one and leading or
/// trailing tabs vanish; the last variable takes the rest of the line.
/// Missing fields are empty.
List<String> _readFields(String line, int n) {
  final parts = line.split('\t').where((p) => p.isNotEmpty).toList();
  if (parts.length > n) {
    parts.replaceRange(n - 1, parts.length, [parts.sublist(n - 1).join('\t')]);
  }
  while (parts.length < n) {
    parts.add('');
  }
  return parts;
}

/// [line] split as `IFS=$'\t' read -r` into [n] fields (see the library):
/// exported for the run, which reads the probe's other rows the same way.
List<String> fleetReadFields(String line, int n) => _readFields(line, n);
