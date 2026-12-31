/// The todo corpus as the `_ai` check rules judge it, read through the POM:
/// every file of the POM's corpus walk ([Pom.corpusFiles]) loaded with the
/// POM's tolerant read ([PomTodoFile]), each file's text, its data (the
/// YAML document as plain values with YAML 1.1's boolean words, as the
/// guard reads it) and, for a file that is no YAML document, why — the same
/// view the guard's own reader gave, so the findings stay as they were.
///
/// Symlinks: `_ai` is one clone symlinked into every workspace mount; the
/// walk follows no link and dedupes by real path, so a file is read once.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'pom.dart';
import 'todo_file_read.dart';
import 'todo_text_read.dart';

/// The corpus as one pass sees it: every todo file's text and parsed data,
/// keyed by its path relative to [root] (with `/`).
class AiCorpus {
  /// A corpus of [files] under [root] with their [texts], [data] and
  /// [parseErrors].
  AiCorpus({
    required this.root,
    required this.files,
    required this.texts,
    required this.data,
    required this.parseErrors,
  });

  /// [texts] (root-relative path → text) read with the POM's load: a file
  /// that does not parse is in [parseErrors], not in [data].
  factory AiCorpus.fromTexts(String root, Map<String, String> texts) {
    final data = <String, Object?>{};
    final errors = <String, TodoParseError>{};
    for (final e in texts.entries) {
      final file = PomTodoFile.parse(e.value, path: e.key);
      final error = file.parseError;
      if (error != null) {
        errors[e.key] = error;
      } else {
        data[e.key] = file.plain;
      }
    }
    return AiCorpus(
      root: root,
      files: texts.keys.toList()..sort(),
      texts: Map.of(texts),
      data: data,
      parseErrors: errors,
    );
  }

  /// The corpus on disk under [root]: every file the POM's corpus walk
  /// finds, loaded with the POM's read; a file torn mid-write (no YAML, or
  /// no UTF-8, but readable) is read once more before it is believed.
  factory AiCorpus.onDisk(String root) {
    final texts = <String, String>{};
    final errors = <String, TodoParseError>{};
    final data = <String, Object?>{};
    final files = Pom(aiFolder: p.join(root, '_ai'), root: root).corpusFiles();
    for (final rel in files) {
      final abs = p.joinAll([root, ...rel.split('/')]);
      var file = PomTodoFile.read(abs);
      if (_torn(file)) {
        sleep(const Duration(milliseconds: 250));
        file = PomTodoFile.read(abs);
      }
      if (file.textRead) texts[rel] = file.text;
      final error = file.parseError;
      if (error != null) {
        errors[rel] = error;
      } else {
        data[rel] = file.plain;
      }
    }
    return AiCorpus(
      root: root,
      files: files,
      texts: texts,
      data: data,
      parseErrors: errors,
    );
  }

  /// Whether [file] may be torn mid-write: it was found but is no YAML
  /// document for a reason a second read can change (not a missing file,
  /// not a duplicate key, which is content).
  static bool _torn(PomTodoFile file) {
    final error = file.parseError;
    if (error == null || error.duplicateKey) return false;
    return !file.problems.any((x) => x.code == 'read');
  }

  /// The Tom root the paths are relative to, absolute.
  final String root;

  /// Every todo file, sorted.
  final List<String> files;

  /// The text of every file that could be read.
  final Map<String, String> texts;

  /// The parsed data of every file that parses.
  final Map<String, Object?> data;

  /// Why a file does not parse.
  final Map<String, TodoParseError> parseErrors;

  /// Absolute path of root-relative [rel].
  String absolute(String rel) => p.joinAll([root, ...rel.split('/')]);
}

final _onDisk = <String, AiCorpus>{};

/// The corpus on disk under [root], read once per isolate and run: the
/// `_ai` scope's rules run in one batch and share it.
AiCorpus corpusOnDisk(String root) =>
    _onDisk.putIfAbsent(root, () => AiCorpus.onDisk(root));

/// Forgets what [corpusOnDisk] read (a long-lived process between runs;
/// the tests).
void forgetCorpusOnDisk() => _onDisk.clear();
