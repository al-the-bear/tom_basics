/// The whole-file write of a running-state file
/// (`@WriteDiscipline(lockedRevision)`, decision DP-part-ts-api-4), shared by
/// the queue, the sessions and the machine-local state — the Dart side of
/// the TypeScript API's `lockedWrite.ts`:
///
/// 1. the file's lock is taken (`file_lock.dart`);
/// 2. the file is read again under it;
/// 3. the revision the caller read is checked: a stale writer is refused
///    (`changed`) and reads again;
/// 4. only the caller's change is applied to what the file holds now;
/// 5. the result is checked with the generated class, written atomically
///    and read back.
///
/// The whole file is rendered on every write, as the TypeScript API and the
/// extension write it ([RunningStateFormat]: npm `yaml` at the writer's line
/// width, or two-space JSON), so a running-state file is byte for byte what
/// they would write; [head] (a `$schema` comment) is its first line.
library;

import 'dart:convert';
import 'dart:io';

import 'file_lock.dart';
import 'record_files.dart';
import 'yaml_document_edit.dart';

/// How a running-state file is written, with the line width of the writer
/// the extension and the TypeScript API use for it.
enum RunningStateFormat {
  /// YAML at width 120 (the queue entries, settings and inbox, the panel
  /// state, the timed requests), rendered as npm `yaml` writes it with
  /// `lineWidth: 120`: long strings folded at 120.
  yaml(120),

  /// YAML at npm `yaml`'s default width 80 (the chat variables).
  chatVariablesYaml(80),

  /// Two-space JSON with a final newline (`JSON.stringify(v, null, 2)`).
  json(0);

  const RunningStateFormat(this.lineWidth);

  /// The width long strings are folded at; 0 for JSON.
  final int lineWidth;

  /// Whether the file is YAML.
  bool get isYaml => this != json;
}

/// The text of [value] in [format]; [head] (a `$schema` comment) first on a
/// YAML file.
String renderRunningState(
  Map<String, Object?> value,
  RunningStateFormat format, {
  String? head,
}) => switch (format) {
  RunningStateFormat.json =>
    '${const JsonEncoder.withIndent('  ').convert(value)}\n',
  _ =>
    '${head == null ? '' : '$head\n'}'
        '${renderYamlDocument(value, lineWidth: format.lineWidth)}',
};

/// A change of a running-state file: gets the file's JSON form as it is
/// under the lock (null when there is none) and answers the new one; null
/// deletes the file, [keepRunningState] leaves it as it is.
typedef RunningStateChange = Object? Function(Map<String, Object?>? current);

/// What a [RunningStateChange] answers to leave the file unchanged.
const Object keepRunningState = _Keep();

class _Keep {
  const _Keep();
}

/// Rewrites [path] under its lock with [change], checked with [codec].
///
/// With [expectedRevision] a file that differs from it is refused
/// (`changed`); with [createOnly] a file that exists is refused (`changed`).
/// The lock is taken for [lockHost]; a fresh lock of another writer held
/// longer than [lockWait] refuses the write (`locked`).
RecordWriteResult lockedRewrite<T>(
  String path,
  RecordCodec<T> codec,
  RunningStateChange change, {
  required RunningStateFormat format,
  required String lockHost,
  String? head,
  String? expectedRevision,
  bool createOnly = false,
  Duration? lockWait,
}) {
  final real = realTargetOf(path);
  final void Function() release;
  try {
    release = acquireFileLock(real, host: lockHost, maxWait: lockWait);
  } on FileLockHeldException catch (e) {
    return _refused(path, 'locked', '$e', null);
  }
  try {
    return _rewrite(
      path,
      real,
      codec,
      change,
      format,
      head,
      expectedRevision,
      createOnly,
    );
  } finally {
    release();
  }
}

RecordWriteResult _rewrite<T>(
  String path,
  String real,
  RecordCodec<T> codec,
  RunningStateChange change,
  RunningStateFormat format,
  String? head,
  String? expectedRevision,
  bool createOnly,
) {
  final file = File(real);
  final text = file.existsSync() ? file.readAsStringSync() : null;
  final revision = text == null ? null : textRevision(text);
  if ((createOnly && text != null) ||
      (expectedRevision != null && expectedRevision != revision)) {
    return _refused(
      path,
      'changed',
      '$path changed since it was read; read it again',
      revision,
    );
  }
  Map<String, Object?>? current;
  if (text != null) {
    final read = readRecordText(real, text, codec);
    if (read.json is! Map<String, Object?>) {
      final problem = read.problems.isEmpty ? null : read.problems.first;
      return _refused(
        path,
        problem?.code ?? 'parse',
        '$path: ${problem?.message ?? 'does not read'}',
        revision,
      );
    }
    current = read.json as Map<String, Object?>;
  }
  final next = change(
    current == null ? null : jsonOfValue(current) as Map<String, Object?>,
  );
  if (identical(next, keepRunningState)) {
    return RecordWriteResult(
      ok: true,
      path: path,
      before: current,
      after: current,
      revision: revision,
    );
  }
  if (next == null) return _delete(path, real, text, current);
  final after = renderRunningState(
    next as Map<String, Object?>,
    format,
    head: head,
  );
  final checked = readRecordText(real, after, codec);
  if (checked.problems.isNotEmpty) {
    final p = checked.problems.first;
    return RecordWriteResult(
      ok: false,
      path: path,
      code: 'invalid',
      error: '$path: ${p.pointer.isEmpty ? '/' : p.pointer}: ${p.message}',
      pointer: p.pointer,
      before: current,
      revision: revision,
    );
  }
  if (after == text) {
    return RecordWriteResult(
      ok: true,
      path: path,
      before: current,
      after: current,
      revision: revision,
    );
  }
  writeFileAtomic(real, after);
  if (file.readAsStringSync() != after) {
    if (text != null) writeFileAtomic(real, text);
    return _refused(
      path,
      'check',
      '$path did not read back with the change; the old text is restored',
      revision,
    );
  }
  return RecordWriteResult(
    ok: true,
    path: path,
    before: current,
    after: checked.json,
    textBefore: text,
    textAfter: after,
    revision: textRevision(after),
  );
}

RecordWriteResult _delete(
  String path,
  String real,
  String? text,
  Map<String, Object?>? current,
) {
  if (text == null) return RecordWriteResult(ok: true, path: path);
  File(real).deleteSync();
  return RecordWriteResult(
    ok: true,
    path: path,
    before: current,
    textBefore: text,
    textAfter: '',
  );
}

RecordWriteResult _refused(
  String path,
  String code,
  String error,
  String? revision,
) => RecordWriteResult(
  ok: false,
  path: path,
  code: code,
  error: error,
  revision: revision,
);
