/// The queue of the machine's windows — the Dart side of the TypeScript
/// API's `queue` module, in the extension's formats
/// (`src/storage/queueFileStorage.ts`, `src/utils/questInbox.ts`):
///
/// - queue entries `_ai/queue/<host>_<workspace>_<yymmdd_hhmmss>[-<token>]_<quest>.<kind>.entry.queue.yaml`
///   and the settings `_ai/queue/queue-settings.yaml`, running state written
///   by [lockedRewrite] (the lock, the revision stamp, a stale writer
///   refused, decision DP-part-ts-api-4);
/// - the quest inbox `*.inbox.queue.yaml`, created atomically (a dot file
///   linked into place, never over an existing file) and claimed by an atomic
///   rename to `<file>.claimed-<claimant>`: of two windows claiming one file,
///   exactly one gets it;
/// - [RunningStateWatch], which reports the running-state files whose content
///   changed, so a host reloads them (the files are the truth).
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

import 'locked_write.dart';
import 'record_files.dart';

/// The suffix of a queue entry file.
const queueEntrySuffix = '.entry.queue.yaml';

/// The suffix of an inbox file.
const queueInboxSuffix = '.inbox.queue.yaml';

/// The queue settings file, in the queue folder.
const queueSettingsFile = 'queue-settings.yaml';

const _claimMark = '.claimed-';
const _rejectedSuffix = '.rejected';

/// A claim older than this was left by a window that stopped mid-way; it is
/// taken again.
const staleInboxClaim = Duration(minutes: 2);

/// The schema line of an entry file, relative to the queue folder.
const queueEntrySchemaLine =
    r'# yaml-language-server: $schema=../../_ai/schemas/yaml/queue-entry.schema.json';

final _queueEntryCodec = RecordCodec<QueueEntry>(
  QueueEntry.fromJson,
  (r) => r.validate(),
);
final _queueSettingsCodec = RecordCodec<QueueSettings>(
  QueueSettings.fromJson,
  (r) => r.validate(),
);
final _queueInboxCodec = RecordCodec<QueueInboxItem>(
  QueueInboxItem.fromJson,
  (r) => r.validate(),
);

// ── File names ───────────────────────────────────────────────────────────────

/// A host name as file names carry it: lower case, every character but
/// `a-z`, `0-9`, `_`, `-` replaced by `_`.
String queueFileHost(String host) {
  final h = host.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
  return h.isEmpty ? 'unknown' : h;
}

/// A part of a file name: every character but letters, digits, `_`, `-`
/// replaced by `_`, lower case.
String queueFilePart(String value) =>
    value.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_').toLowerCase();

String _two(int n) => '$n'.padLeft(2, '0');

/// `yymmdd_hhmmss` of [time] in local time.
String queueFileStamp(DateTime time) {
  final t = time.toLocal();
  return '${_two(t.year % 100)}${_two(t.month)}${_two(t.day)}_'
      '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';
}

/// The prefix every queue file of [workspace]'s windows on [host] starts
/// with.
String queueFilePrefix(String host, String workspace) =>
    '${queueFileHost(host)}_${queueFilePart(workspace.isEmpty ? 'default' : workspace)}_';

/// An entry's file name:
/// `<host>_<workspace>_<yymmdd_hhmmss>[-<token>]_<quest>.<kind>.entry.queue.yaml`.
String queueEntryFileName({
  required String host,
  required String workspace,
  required DateTime time,
  String? quest,
  String? kind,
  String? token,
}) {
  final t = token == null || token.isEmpty ? '' : '-${queueFilePart(token)}';
  final q = queueFilePart(quest == null || quest.isEmpty ? 'default' : quest);
  final k = queueFilePart(kind == null || kind.isEmpty ? 'prompt' : kind);
  return '${queueFilePrefix(host, workspace)}${queueFileStamp(time)}$t'
      '_$q.$k$queueEntrySuffix';
}

/// An inbox file's name:
/// `<host>_<workspace>_<yymmdd_hhmmss>-<token>.inbox.queue.yaml`.
String queueInboxFileName(
  String host,
  String workspace,
  DateTime time,
  String token,
) =>
    '${queueFilePrefix(host, workspace)}${queueFileStamp(time)}'
    '-${queueFilePart(token)}$queueInboxSuffix';

/// The inbox file name a (possibly claimed) file name started as.
String unclaimedInboxName(String fileName) {
  final at = fileName.indexOf('$queueInboxSuffix$_claimMark');
  return at < 0
      ? fileName
      : fileName.substring(0, at + queueInboxSuffix.length);
}

// ── The queue ────────────────────────────────────────────────────────────────

/// What an inbox write or claim did.
class InboxResult {
  const InboxResult({required this.ok, this.code, this.error, this.path});

  final bool ok;

  /// `invalid`, `exists`, `taken` (another window claimed it first), `io`.
  final String? code;
  final String? error;

  /// The file written, or the claimed file.
  final String? path;
}

/// The queue folder `_ai/queue` of [aiFolder], written for [host].
class PomQueue {
  /// The queue of the `_ai` folder [aiFolder]; [host] names this machine
  /// (the default host of the listings and the lock holder).
  PomQueue(String aiFolder, {required this.host})
    : folder = p.join(aiFolder, 'queue');

  /// `_ai/queue`.
  final String folder;

  /// This machine.
  final String host;

  String _inQueue(String fileName) {
    if (fileName != p.basename(fileName) || fileName.startsWith('.')) {
      throw ArgumentError.value(
        fileName,
        'fileName',
        'no file name of the queue folder',
      );
    }
    return p.join(folder, fileName);
  }

  List<String> _names() {
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync())
        if (!p.basename(e.path).startsWith('.')) p.basename(e.path),
    ]..sort();
  }

  // ── Entries ────────────────────────────────────────────────────────────────

  /// The queue entry [fileName], read; a missing or malformed file is a
  /// problem.
  RecordRead<QueueEntry> readEntry(String fileName) =>
      readRecordFile(_inQueue(fileName), _queueEntryCodec);

  /// The entry file names of [workspace]'s windows on [forHost] (default
  /// this machine), oldest first.
  List<String> entryFiles(String workspace, {String? forHost}) {
    final prefix = queueFilePrefix(forHost ?? host, workspace);
    return [
      for (final n in _names())
        if (n.startsWith(prefix) && n.endsWith(queueEntrySuffix)) n,
    ];
  }

  static Map<String, Object?> _stamped(
    Map<String, Object?> json,
    DateTime now,
  ) {
    final meta = Map<String, Object?>.of(
      (json['meta'] as Map?)?.cast<String, Object?>() ?? const {},
    );
    meta['updated'] = now.toUtc().toIso8601String();
    meta['created'] ??= meta['updated'];
    return {...json, 'meta': meta};
  }

  /// Writes the queue entry [fileName] as [entry], `meta.updated` stamped
  /// (`meta.created` when it has none). [expectedRevision] refuses a file
  /// that changed since it was read; [createOnly] creates a new entry only.
  RecordWriteResult writeEntry(
    String fileName,
    Map<String, Object?> entry, {
    String? expectedRevision,
    bool createOnly = false,
    DateTime? now,
    Duration? lockWait,
  }) => lockedRewrite(
    _inQueue(fileName),
    _queueEntryCodec,
    (_) => _stamped(entry, now ?? DateTime.now()),
    format: RunningStateFormat.yaml,
    head: queueEntrySchemaLine,
    lockHost: host,
    expectedRevision: expectedRevision,
    createOnly: createOnly,
    lockWait: lockWait,
  );

  /// Changes the queue entry [fileName] under the lock: [change] gets the
  /// entry as it is now and answers the new one (null: no change); only that
  /// change is applied, `meta.updated` stamped. `missing` when there is no
  /// such entry.
  RecordWriteResult updateEntry(
    String fileName,
    Map<String, Object?>? Function(Map<String, Object?> current) change, {
    String? expectedRevision,
    DateTime? now,
    Duration? lockWait,
  }) => _update(
    _inQueue(fileName),
    _queueEntryCodec,
    change,
    (json) => _stamped(json, now ?? DateTime.now()),
    expectedRevision,
    lockWait,
  );

  /// Deletes the queue entry [fileName] under the lock (with
  /// [expectedRevision]: only when it did not change).
  RecordWriteResult deleteEntry(
    String fileName, {
    String? expectedRevision,
    Duration? lockWait,
  }) => lockedRewrite(
    _inQueue(fileName),
    _queueEntryCodec,
    (_) => null,
    format: RunningStateFormat.yaml,
    lockHost: host,
    expectedRevision: expectedRevision,
    lockWait: lockWait,
  );

  /// An entry changed under the lock (only entries are updated this way:
  /// the file is written with the entry's schema line).
  RecordWriteResult _update<T>(
    String file,
    RecordCodec<T> codec,
    Map<String, Object?>? Function(Map<String, Object?> current) change,
    Map<String, Object?> Function(Map<String, Object?> json) finish,
    String? expectedRevision,
    Duration? lockWait,
  ) {
    var missing = false;
    final result = lockedRewrite(
      file,
      codec,
      (current) {
        if (current == null) {
          missing = true;
          return keepRunningState;
        }
        final next = change(current);
        return next == null ? keepRunningState : finish(next);
      },
      format: RunningStateFormat.yaml,
      head: queueEntrySchemaLine,
      lockHost: host,
      expectedRevision: expectedRevision,
      lockWait: lockWait,
    );
    return missing
        ? RecordWriteResult(
            ok: false,
            path: file,
            code: 'missing',
            error: '$file does not exist',
          )
        : result;
  }

  // ── Settings ───────────────────────────────────────────────────────────────

  /// The queue settings of the machine, read.
  RecordRead<QueueSettings> readSettings() =>
      readRecordFile(_inQueue(queueSettingsFile), _queueSettingsCodec);

  /// Changes the queue settings under the lock: [change] gets them as they
  /// are now (`{}` without a file) and answers the new ones (null: no
  /// change). Keys the caller does not touch — another quest's runs, keys a
  /// newer writer knows — stay as the file holds them.
  RecordWriteResult updateSettings(
    Map<String, Object?>? Function(Map<String, Object?> current) change, {
    String? expectedRevision,
    Duration? lockWait,
  }) => lockedRewrite(
    _inQueue(queueSettingsFile),
    _queueSettingsCodec,
    (current) => change(current ?? {}) ?? keepRunningState,
    format: RunningStateFormat.yaml,
    lockHost: host,
    expectedRevision: expectedRevision,
    lockWait: lockWait,
  );

  /// Sets the settings of run [run] of quest [quest]
  /// (`runs-by-quest.<quest>.<run>`), merged key by key; null removes them.
  RecordWriteResult setRunSettings(
    String quest,
    String run,
    Map<String, Object?>? settings, {
    String? expectedRevision,
  }) => updateSettings((current) {
    final byQuest = Map<String, Object?>.of(
      (current['runs-by-quest'] as Map?)?.cast<String, Object?>() ?? const {},
    );
    final runs = Map<String, Object?>.of(
      (byQuest[quest] as Map?)?.cast<String, Object?>() ?? const {},
    );
    if (settings == null) {
      if (!runs.containsKey(run)) return null;
      runs.remove(run);
    } else {
      runs[run] = {
        ...(runs[run] as Map?)?.cast<String, Object?>() ?? const {},
        ...settings,
      };
    }
    if (runs.isEmpty) {
      byQuest.remove(quest);
    } else {
      byQuest[quest] = runs;
    }
    return {...current, 'runs-by-quest': byQuest};
  }, expectedRevision: expectedRevision);

  // ── The quest inbox ────────────────────────────────────────────────────────

  /// Creates the inbox file [fileName] with [item] atomically: written to a
  /// dot file, then linked into place — never over an existing file
  /// (`exists`) — and the dot file removed. An invalid item writes nothing.
  InboxResult writeInboxItem(String fileName, Map<String, Object?> item) {
    final target = _inQueue(fileName);
    final text = renderRunningState(item, RunningStateFormat.yaml);
    final checked = readRecordText(target, text, _queueInboxCodec);
    if (checked.problems.isNotEmpty) {
      final problem = checked.problems.first;
      return InboxResult(
        ok: false,
        code: 'invalid',
        error:
            '${problem.pointer.isEmpty ? '/' : problem.pointer}: '
            '${problem.message}',
      );
    }
    Directory(folder).createSync(recursive: true);
    final temp = File(
      p.join(
        folder,
        '.$fileName.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      temp.writeAsStringSync(text, flush: true);
      // A hard link fails when the target exists: never over another file
      // (dart:io has no hard link, so the platform's command makes it).
      final linked = Platform.isWindows
          ? Process.runSync('cmd', ['/c', 'mklink', '/H', target, temp.path])
          : Process.runSync('ln', [temp.path, target]);
      if (linked.exitCode != 0) {
        return File(target).existsSync()
            ? InboxResult(
                ok: false,
                code: 'exists',
                error: '$fileName exists already',
                path: target,
              )
            : InboxResult(
                ok: false,
                code: 'io',
                error: '${linked.stderr}'.trim(),
                path: target,
              );
      }
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
    return InboxResult(ok: true, path: target);
  }

  /// The unclaimed inbox files of [workspace]'s windows on [forHost]
  /// (default this machine), oldest first.
  List<String> inboxFiles(String workspace, {String? forHost}) {
    final prefix = queueFilePrefix(forHost ?? host, workspace);
    return [
      for (final n in _names())
        if (n.startsWith(prefix) && n.endsWith(queueInboxSuffix)) n,
    ];
  }

  /// The claims of [workspace] on [forHost] older than [stale]: left by a
  /// window that stopped before finishing.
  List<String> staleInboxClaims(
    String workspace, {
    DateTime? now,
    Duration stale = staleInboxClaim,
    String? forHost,
  }) {
    final prefix = queueFilePrefix(forHost ?? host, workspace);
    final at = now ?? DateTime.now();
    return [
      for (final n in _names())
        if (n.startsWith(prefix) &&
            n.contains('$queueInboxSuffix$_claimMark') &&
            _olderThan(p.join(folder, n), at, stale))
          n,
    ];
  }

  static bool _olderThan(String file, DateTime now, Duration stale) {
    try {
      return now.difference(File(file).lastModifiedSync()) > stale;
    } on FileSystemException {
      return false;
    }
  }

  /// Claims the inbox file [fileName] (unclaimed, or a stale claim) for
  /// [claimant] by an atomic rename to `<file>.claimed-<claimant>`: exactly
  /// one of the windows claiming it gets it, the others `taken`.
  InboxResult claimInboxFile(String fileName, String claimant) {
    final claimed = p.join(
      folder,
      '${unclaimedInboxName(fileName)}$_claimMark${queueFilePart(claimant)}',
    );
    try {
      File(_inQueue(fileName)).renameSync(claimed);
    } on FileSystemException {
      return InboxResult(
        ok: false,
        code: 'taken',
        error: '$fileName is gone: another window claimed it',
      );
    }
    // A re-claimed stale file keeps its old time; touched, so it is not
    // stale at once.
    File(claimed).setLastModifiedSync(DateTime.now());
    return InboxResult(ok: true, path: claimed);
  }

  /// The claimed (or unclaimed) inbox file at [filePath], read.
  RecordRead<QueueInboxItem> readInboxFile(String filePath) =>
      readRecordFile(filePath, _queueInboxCodec);

  /// Sets a claimed file that cannot be read aside as
  /// `<inbox file>.rejected`, so it is not taken again.
  String rejectClaimedInboxFile(String claimedPath) {
    final target = p.join(
      p.dirname(claimedPath),
      '${unclaimedInboxName(p.basename(claimedPath))}$_rejectedSuffix',
    );
    File(claimedPath).renameSync(target);
    return target;
  }

  /// Deletes a claimed file once its item is queued.
  void finishClaimedInboxFile(String claimedPath) {
    final file = File(claimedPath);
    if (file.existsSync()) file.deleteSync();
  }

  /// A watch over the queue folder (and [folders] besides).
  RunningStateWatch watch(
    void Function(List<RunningStateFileChange> changes) onChange, {
    List<String>? folders,
    Duration debounce = const Duration(milliseconds: 50),
    Duration? poll,
  }) => RunningStateWatch(
    folders ?? [folder],
    onChange,
    debounce: debounce,
    poll: poll,
  );
}

// ── Watching the running state ───────────────────────────────────────────────

/// A running-state file that changed: its path and its revision now (null:
/// it is gone).
class RunningStateFileChange {
  const RunningStateFileChange(this.path, this.revision);

  final String path;
  final String? revision;

  @override
  String toString() => '$path → ${revision ?? 'gone'}';
}

/// Watches running-state folders and reports the files whose content
/// changed — by their revision (content hash), so a touch without a change
/// and the host's own writes ([noteOwnWrite]) are not reported. The host
/// reloads what it reports (decision DP-part-ts-api-4: the files are the
/// truth).
class RunningStateWatch {
  /// Watches [folders]; [onChange] gets the changed files once per burst of
  /// events (collected for [debounce]); [poll] scans on a timer as well,
  /// where file events are not reliable (network drives). [accept] says
  /// which file names count (default: every name but dot files and locks).
  RunningStateWatch(
    List<String> folders,
    this.onChange, {
    Duration debounce = const Duration(milliseconds: 50),
    Duration? poll,
    bool Function(String fileName)? accept,
  }) : _folders = List.of(folders),
       _debounce = debounce,
       _accept = accept ?? ((n) => !n.startsWith('.') && !n.endsWith('.lock')) {
    for (final file in _files()) {
      _known[file] = _revisionOf(file);
    }
    for (final dir in _folders) {
      Directory(dir).createSync(recursive: true);
      _subscriptions.add(
        Directory(dir).watch().listen((event) {
          if (_accept(p.basename(event.path))) _schedule();
        }),
      );
    }
    if (poll != null) _poll = Timer.periodic(poll, (_) => _schedule());
  }

  final void Function(List<RunningStateFileChange> changes) onChange;
  final List<String> _folders;
  final Duration _debounce;
  final bool Function(String fileName) _accept;
  final Map<String, String?> _known = {};
  final List<StreamSubscription<FileSystemEvent>> _subscriptions = [];
  Timer? _timer;
  Timer? _poll;

  List<String> _files() => [
    for (final dir in _folders)
      if (Directory(dir).existsSync())
        for (final e in Directory(dir).listSync().whereType<File>())
          if (_accept(p.basename(e.path))) p.normalize(e.path),
  ];

  static String? _revisionOf(String file) {
    try {
      return textRevision(File(file).readAsStringSync());
    } on FileSystemException {
      return null;
    }
  }

  /// Compares every watched file with the revisions known and answers those
  /// that changed (also run after each burst of events).
  List<RunningStateFileChange> scan() {
    final changes = <RunningStateFileChange>[];
    final present = _files().toSet();
    for (final file in {...present, ..._known.keys}) {
      final revision = present.contains(file) ? _revisionOf(file) : null;
      if (_known[file] == revision) continue;
      if (revision == null) {
        _known.remove(file);
      } else {
        _known[file] = revision;
      }
      changes.add(RunningStateFileChange(file, revision));
    }
    return changes;
  }

  /// Records a revision the host wrote itself, so its own write is not
  /// reported as a change.
  void noteOwnWrite(String filePath, String? revision) {
    final file = p.normalize(p.absolute(filePath));
    if (revision == null) {
      _known.remove(file);
    } else {
      _known[file] = revision;
    }
  }

  void _schedule() {
    _timer ??= Timer(_debounce, () {
      _timer = null;
      final changes = scan();
      if (changes.isNotEmpty) onChange(changes);
    });
  }

  /// Stops watching.
  Future<void> close() async {
    _timer?.cancel();
    _poll?.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
  }
}
