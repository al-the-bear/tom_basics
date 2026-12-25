/// The snapshot `buildkit :check` judges: each scope's files (one walk of
/// the selection), their content hashes on demand, and the parsed forms
/// (text, YAML) made once per batch and shared by every rule of it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show RepoSet, isSkippedFolderName;
import 'package:yaml/yaml.dart';

import 'markdown.dart';

/// Folder names a scope's walk never enters besides the hidden and the
/// always-skipped ones: test results and run records.
const snapshotSkippedFolders = {'testlog', 'build'};

/// The files of a scope folder, relative to the Tom root with `/`, sorted:
/// every file outside hidden, always-skipped and [snapshotSkippedFolders]
/// folders and outside the folders of [exclude] (nested projects, which
/// have scopes of their own), absolute.
List<String> listScopeFiles(
  String tomRoot,
  String scopeDir, {
  Set<String> exclude = const {},
}) {
  final out = <String>[];
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (isSkippedFolderName(name) ||
            RepoSet.skippedFolders.contains(name) ||
            snapshotSkippedFolders.contains(name) ||
            exclude.contains(p.normalize(e.path))) {
          continue;
        }
        walk(e);
      } else if (e is File) {
        out.add(p.split(p.relative(e.path, from: tomRoot)).join('/'));
      }
    }
  }

  walk(Directory(scopeDir));
  return out..sort();
}

/// Content hashes keyed by each file's size and modification time: a file
/// that did not change since the last run is not read again. Kept between
/// runs in the workspace folder's `.dart_tool/buildkit/check-hashes.json`.
class HashCache {
  HashCache(this.tomRoot, {this.file});

  final String tomRoot;

  /// Where the cache is kept; null keeps it in memory only.
  final String? file;
  final Map<String, ({int size, int mtime, String hash})> _entries = {};
  bool _changed = false;

  /// Loads [file] when it exists; a file that does not read starts empty.
  void load() {
    final f = file == null ? null : File(file!);
    if (f == null || !f.existsSync()) return;
    try {
      final json = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      for (final e in json.entries) {
        final v = e.value! as List<Object?>;
        _entries[e.key] = (
          size: v[0]! as int,
          mtime: v[1]! as int,
          hash: '${v[2]}',
        );
      }
    } on Object {
      _entries.clear();
    }
  }

  /// The SHA-256 of root-relative [rel] (`missing` when it does not exist).
  String hashOf(String rel) {
    final f = File(p.joinAll([tomRoot, ...rel.split('/')]));
    final FileStat stat;
    try {
      stat = f.statSync();
    } on FileSystemException {
      return 'missing';
    }
    if (stat.type == FileSystemEntityType.notFound) return 'missing';
    final mtime = stat.modified.microsecondsSinceEpoch;
    final known = _entries[rel];
    if (known != null && known.size == stat.size && known.mtime == mtime) {
      return known.hash;
    }
    final hash = sha256.convert(f.readAsBytesSync()).toString();
    _entries[rel] = (size: stat.size, mtime: mtime, hash: hash);
    _changed = true;
    return hash;
  }

  /// Writes the cache back when it changed.
  void save() {
    if (!_changed || file == null) return;
    final f = File(file!)..parent.createSync(recursive: true);
    final tmp = File('${f.path}.$pid.tmp')
      ..writeAsStringSync(
        jsonEncode({
          for (final e in _entries.entries)
            e.key: [e.value.size, e.value.mtime, e.value.hash],
        }),
      );
    tmp.renameSync(f.path);
    _changed = false;
  }
}

/// One scope's files as a batch reads them: the listing, each file's text
/// and YAML read and parsed once, whatever rules of the batch ask.
class ScopeSnapshot {
  ScopeSnapshot({
    required this.tomRoot,
    required this.scopePath,
    required this.files,
    this.changed = const [],
    this.staged = false,
  });

  /// `--staged`: the run judges the commit being made (the git index
  /// against HEAD) rather than the working tree; a rule that judges a
  /// commit ([CheckRule.staged]) reads the index itself.
  final bool staged;

  /// The files of the scope changed against HEAD (modified, staged or
  /// untracked), relative to the Tom root, sorted; filled for a batch with a
  /// rule that reads changed files only ([RuleInputs.changedOnly]). A
  /// workspace scope's are every changed file of the run's repositories
  /// below it; another scope's those of its own files.
  final List<String> changed;

  /// The [changed] files matching [glob] (relative to the scope).
  List<String> changedMatching(String glob) {
    final matcher = Glob(glob, context: p.posix);
    final prefix = scopePath.isEmpty ? '' : '$scopePath/';
    return [
      for (final f in changed)
        if (f.startsWith(prefix) && matcher.matches(f.substring(prefix.length)))
          f,
    ];
  }

  /// The Tom root, absolute.
  final String tomRoot;

  /// The scope, relative to the Tom root (`''` the workspace selection).
  final String scopePath;

  /// The scope's files, relative to the Tom root, sorted.
  final List<String> files;

  final Map<String, String?> _texts = {};
  final Map<String, Object?> _yaml = {};
  final Map<String, MarkdownOutline?> _markdown = {};

  /// Absolute path of root-relative [rel].
  String absolute(String rel) => p.joinAll([tomRoot, ...rel.split('/')]);

  /// The scope's files matching [glob] (relative to the scope), relative to
  /// the Tom root.
  List<String> glob(String glob) {
    final matcher = Glob(glob, context: p.posix);
    final prefix = scopePath.isEmpty ? '' : '$scopePath/';
    return [
      for (final f in files)
        if (f.startsWith(prefix) && matcher.matches(f.substring(prefix.length)))
          f,
    ];
  }

  /// The text of root-relative [rel], read once; null when it does not
  /// exist or is no text.
  String? text(String rel) => _texts.putIfAbsent(rel, () {
    try {
      return File(absolute(rel)).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  });

  /// The YAML of root-relative [rel], parsed once; null when it does not
  /// exist. A file that does not parse throws [YamlException].
  Object? yaml(String rel) {
    if (_yaml.containsKey(rel)) return _yaml[rel];
    final t = text(rel);
    return _yaml[rel] = t == null ? null : loadYaml(t);
  }

  /// The Markdown of root-relative [rel] (headings, links, code blocks),
  /// parsed once; null when it does not exist.
  MarkdownOutline? markdown(String rel) => _markdown.putIfAbsent(rel, () {
    final t = text(rel);
    return t == null ? null : MarkdownOutline.parse(t);
  });
}
