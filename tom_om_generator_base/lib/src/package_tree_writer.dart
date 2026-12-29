/// Writing a generated package tree deterministically.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// What happened to one file of a [PackageTreeWriter.write] run.
enum TreeFileStatus {
  /// The file did not exist and was written.
  created,

  /// The file existed with other content and was rewritten.
  changed,

  /// The file existed with the same content and was not touched.
  unchanged,

  /// The file was written by the previous run, is not part of this one, and
  /// was deleted.
  deleted,
}

/// The outcome of one [PackageTreeWriter.write] run: each file's status, by
/// its path relative to the output root, in sorted order.
class TreeWriteResult {
  /// The [files] of a run, path to status.
  const TreeWriteResult(this.files);

  /// Every file the run wrote, skipped or deleted, relative path to status,
  /// in sorted path order.
  final Map<String, TreeFileStatus> files;

  /// The paths with [status], sorted.
  List<String> withStatus(TreeFileStatus status) => [
    for (final e in files.entries)
      if (e.value == status) e.key,
  ];

  /// Whether the run changed nothing on disk.
  bool get isUnchanged =>
      files.values.every((s) => s == TreeFileStatus.unchanged);
}

/// Writes a generated package tree under [outputRoot] deterministically.
///
/// - **Stable order:** files are written in sorted path order, and the ledger
///   lists them sorted, so two runs over the same input do the same thing.
/// - **No write when unchanged:** a file whose content on disk is already the
///   content to write is not touched (its modification time stays), so a
///   regeneration that changes nothing changes nothing on disk.
/// - **Never wiping hand-written files:** the writer records the files it
///   wrote in a ledger beside them ([ledgerFileName]). A later run deletes
///   only files that ledger lists and the new run does not write; every other
///   file under [outputRoot] — hand-written tests, examples, a README kept by
///   hand — is never deleted or rewritten, whatever folder it is in.
class PackageTreeWriter {
  /// A writer of the tree under [outputRoot], recording what it wrote in the
  /// ledger [ledgerFileName] there.
  PackageTreeWriter(
    this.outputRoot, {
    this.ledgerFileName = defaultLedgerFileName,
  });

  /// The ledger file name used unless the caller names its own.
  static const defaultLedgerFileName = '.generated_files';

  /// The root folder of the generated package.
  final String outputRoot;

  /// The name of the ledger file under [outputRoot]: one relative path per
  /// line, sorted, the files the last run wrote.
  final String ledgerFileName;

  /// Writes [files] (relative path with `/` separators to content) under
  /// [outputRoot], deletes the files the previous run wrote that [files] no
  /// longer holds, removes folders that deletion left empty, and rewrites the
  /// ledger. Returns each file's status.
  ///
  /// Throws an [ArgumentError] for a path that is absolute, leaves
  /// [outputRoot] (`..`), or names the ledger itself.
  TreeWriteResult write(Map<String, String> files) {
    final paths = files.keys.map(_checked).toList()..sort();
    final previous = _readLedger();
    final statuses = <String, TreeFileStatus>{};

    for (final rel in paths) {
      statuses[rel] = _writeFile(rel, files[rel]!);
    }
    final stale = previous.difference(paths.toSet()).toList()..sort();
    for (final rel in stale) {
      final file = File(_absolute(rel));
      if (!file.existsSync()) continue;
      file.deleteSync();
      statuses[rel] = TreeFileStatus.deleted;
      _removeEmptyParents(file.parent);
    }
    _writeLedger(paths);

    final sorted = statuses.keys.toList()..sort();
    return TreeWriteResult({for (final k in sorted) k: statuses[k]!});
  }

  TreeFileStatus _writeFile(String rel, String content) {
    final file = File(_absolute(rel));
    if (file.existsSync()) {
      if (file.readAsStringSync() == content) return TreeFileStatus.unchanged;
      file.writeAsStringSync(content);
      return TreeFileStatus.changed;
    }
    file
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
    return TreeFileStatus.created;
  }

  String _checked(String rel) {
    final normalized = p.posix.normalize(rel.replaceAll(r'\', '/'));
    if (p.posix.isAbsolute(normalized) ||
        normalized == '..' ||
        normalized.startsWith('../') ||
        normalized == '.') {
      throw ArgumentError.value(
        rel,
        'files',
        'not a path inside the output root',
      );
    }
    if (normalized == ledgerFileName) {
      throw ArgumentError.value(
        rel,
        'files',
        'the ledger is written by the writer',
      );
    }
    return normalized;
  }

  String _absolute(String rel) =>
      p.joinAll([outputRoot, ...p.posix.split(rel)]);

  Set<String> _readLedger() {
    final ledger = File(p.join(outputRoot, ledgerFileName));
    if (!ledger.existsSync()) return const {};
    return ledger
        .readAsLinesSync()
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toSet();
  }

  void _writeLedger(List<String> paths) {
    final content =
        '# Written by PackageTreeWriter: the files the last generation wrote.\n'
        '# A file not listed here is never deleted by a regeneration.\n'
        '${paths.map((p) => '$p\n').join()}';
    final ledger = File(p.join(outputRoot, ledgerFileName));
    if (ledger.existsSync() && ledger.readAsStringSync() == content) return;
    ledger
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  /// Removes [dir] and its parents up to [outputRoot] while they are empty.
  void _removeEmptyParents(Directory dir) {
    final root = p.normalize(p.absolute(outputRoot));
    var current = dir;
    while (p.isWithin(root, p.normalize(p.absolute(current.path))) &&
        current.existsSync() &&
        current.listSync().isEmpty) {
      current.deleteSync();
      current = current.parent;
    }
  }
}
