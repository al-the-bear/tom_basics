/// The scratch folders `:publish` writes under the workspace's `ztmp/`, and
/// how it keeps them from growing: probes and archives are compiled or
/// resolved projects of hundreds of megabytes, so each run removes what it
/// made once it has its answer, and what an earlier run left when it starts.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// The folder of a dependents check's logs, inside its work folder.
const logsFolder = 'logs';

/// The verdicts whose probe keeps a log: the ones a person reads further.
bool probeKeepsLog(String verdict) => const {
  'BREAKS',
  'BROKEN BEFORE',
  'ERROR',
  'NOT ADMITTED',
}.contains(verdict);

/// Removes [path] and everything below it; nothing when it is not there.
void removeTree(String path) {
  final d = Directory(path);
  if (d.existsSync()) d.deleteSync(recursive: true);
}

/// The start of a run in [work]: removes [work] as an earlier run left it,
/// and the sibling folders (other candidates' work folders) whose own
/// modification time is older than [staleAfter] - what an aborted run of
/// another candidate left. A sibling written to more recently may belong to a
/// run going on beside this one and stays.
void clearScratch(
  String work, {
  required Duration staleAfter,
  DateTime Function() clock = DateTime.now,
}) {
  removeTree(work);
  final parent = Directory(p.dirname(work));
  if (parent.existsSync()) {
    final limit = clock().subtract(staleAfter);
    for (final e in parent.listSync(followLinks: false)) {
      if (e is! Directory || p.equals(e.path, work)) continue;
      if (e.statSync().modified.isBefore(limit)) removeTree(e.path);
    }
  }
  Directory(work).createSync(recursive: true);
}

/// The end of a run in [work]: everything but the logs goes; a run without
/// logs leaves no folder at all.
void tidyScratch(String work) {
  final d = Directory(work);
  if (!d.existsSync()) return;
  for (final e in d.listSync(followLinks: false)) {
    if (p.basename(e.path) == logsFolder) continue;
    if (e is Directory) {
      e.deleteSync(recursive: true);
    } else {
      e.deleteSync();
    }
  }
  final logs = Directory(p.join(work, logsFolder));
  if (!logs.existsSync() || logs.listSync().isEmpty) {
    d.deleteSync(recursive: true);
  }
}

/// Copies of an earlier run's folder made by hand beside [work]
/// (`<work>_<yyyymmdd>_<hhmmss>`, e.g. `published_tests_20261202_063315`)
/// that are older than [staleAfter]: removed when a run starts, so only the
/// newest run is kept.
List<String> removeOldRunCopies(
  String work, {
  Duration staleAfter = const Duration(hours: 1),
  DateTime Function() clock = DateTime.now,
}) {
  final parent = Directory(p.dirname(work));
  if (!parent.existsSync()) return const [];
  final copy = RegExp('^${RegExp.escape(p.basename(work))}_\\d{8}_\\d{6}\$');
  final limit = clock().subtract(staleAfter);
  final removed = <String>[];
  for (final e in parent.listSync(followLinks: false)) {
    if (e is! Directory || !copy.hasMatch(p.basename(e.path))) continue;
    if (!e.statSync().modified.isBefore(limit)) continue;
    e.deleteSync(recursive: true);
    removed.add(e.path);
  }
  return removed;
}

/// The archive folders of [name] in [scratch] other than [keep]'s
/// (`<name>-<version>`): an older version's archive is not read again.
void removeOtherVersions(String scratch, String name, String keep) {
  final d = Directory(scratch);
  if (!d.existsSync()) return;
  final prefix = '$name-';
  for (final e in d.listSync(followLinks: false)) {
    final base = p.basename(e.path);
    if (e is! Directory || base == p.basename(keep)) continue;
    if (!base.startsWith(prefix)) continue;
    // `tom_build-...` must not take `tom_build_base-2.0.0`: a version follows.
    final rest = base.substring(prefix.length);
    if (rest.isEmpty || !RegExp(r'^\d').hasMatch(rest)) continue;
    e.deleteSync(recursive: true);
  }
}
