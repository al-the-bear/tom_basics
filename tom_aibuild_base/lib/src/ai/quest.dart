/// The quests of the AI state: `_ai/quests/<id>/` with its record
/// `quest.yaml`, and the descriptors of repo-based quests in
/// `_ai/quest_repos/<id>.quest.yaml` (schema
/// `.tom/json-schema/ai/quest.schema.json`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_todo_model/tom_todo_model.dart';
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'document.dart';

/// How a quest is kept (the record's `type`).
enum QuestType {
  /// A folder tracked in `_ai`.
  folder,

  /// A clone of its own repository.
  repo,

  /// A worktree of a multi-quest repository (branch `quest/<id>`).
  multi,
}

/// A product of a quest: what has a specification and releases.
class QuestProduct {
  const QuestProduct({
    required this.id,
    required this.name,
    this.description,
    this.folder,
    this.projects = const [],
  });

  final String id;
  final String name;
  final String? description;

  /// Its folder, relative to the Tom root.
  final String? folder;

  /// Its buildkit project ids.
  final List<String> projects;
}

/// One `*.todo.yaml` of a quest, parsed with tom_todo_model; [error] says
/// why a file that is no todo file was not read.
class QuestTodoFile {
  const QuestTodoFile({required this.path, this.file, this.error});

  /// Relative to the root, with `/`.
  final String path;

  final TomTodoFile? file;
  final String? error;

  /// The items the model reads, in file order (none for an unreadable
  /// file).
  Iterable<TomItem> get items => file?.items ?? const [];
}

/// A quest: its id, its record and its descriptor; its todo files and
/// documents are read on first use.
class Quest {
  Quest({
    required this.id,
    required ModelPaths paths,
    this.folder,
    this.recordPath,
    this.descriptorPath,
    Map<String, Object?>? record,
    Map<String, Object?>? descriptor,
  }) : _paths = paths,
       record = record ?? const {},
       descriptor = descriptor ?? const {};

  final String id;
  final ModelPaths _paths;

  /// The quest's folder relative to the root (`_ai/quests/<id>`); null for a
  /// quest known only from its descriptor (a retired quest keeping its key,
  /// or a repo quest not checked out here).
  final String? folder;

  /// `quest.yaml` relative to the root, when the folder has one.
  final String? recordPath;

  /// `_ai/quest_repos/<id>.quest.yaml` relative to the root, when there is
  /// one.
  final String? descriptorPath;

  /// The record as read (empty without one).
  final Map<String, Object?> record;

  /// The descriptor as read (empty without one).
  final Map<String, Object?> descriptor;

  Object? _field(String key) => record[key] ?? descriptor[key];

  /// The record's `type` (the descriptor's when the folder has no record);
  /// `folder` when neither names one.
  QuestType get type => switch (_field('type')) {
    'repo' => QuestType.repo,
    'multi' => QuestType.multi,
    _ => QuestType.folder,
  };

  /// The quest's issue key.
  String? get key => _field('key')?.toString();

  /// The repositories it works on, as the root's `repos.yaml` names them
  /// (`.` the root).
  List<String> get repositories => _strings(_field('repositories'));

  /// A repo quest's repository URL, a multi quest's multi-quest repository's.
  String? get url {
    final repo = _field('repo');
    if (repo is Map) return repo['url']?.toString();
    return _field('url')?.toString();
  }

  /// The branch checked out: a repo quest's `branch` (default `main`), a
  /// multi quest's `quest/<id>`; null for a folder quest.
  String? get branch => switch (type) {
    QuestType.repo => _field('branch')?.toString() ?? 'main',
    QuestType.multi => 'quest/$id',
    QuestType.folder => null,
  };

  /// Its products.
  List<QuestProduct> get products {
    final list = _field('products');
    if (list is! List) return const [];
    return [
      for (final e in list)
        if (e is Map && e['id'] != null)
          QuestProduct(
            id: '${e['id']}',
            name: '${e['name'] ?? e['id']}',
            description: e['description']?.toString(),
            folder: e['folder']?.toString(),
            projects: _strings(e['projects']),
          ),
    ];
  }

  List<QuestTodoFile>? _todoFiles;

  /// Every `*.todo.yaml` in its folder and below (hidden folders left out),
  /// sorted by path. Read on first use.
  List<QuestTodoFile> get todoFiles => _todoFiles ??= _readTodoFiles();

  List<MarkdownDocument>? _documents;

  /// Every Markdown document in its folder and below (hidden folders left
  /// out), sorted by path; each reads its DocSpecs header on first use.
  List<MarkdownDocument> get documents => _documents ??= [
    for (final f in _filesOf('.md'))
      MarkdownDocument(path: _paths.relative(f)!, absolutePath: f),
  ];

  List<QuestTodoFile> _readTodoFiles() => [
    for (final f in _filesOf('.todo.yaml')) _readTodoFile(f),
  ];

  QuestTodoFile _readTodoFile(String file) {
    final rel = _paths.relative(file)!;
    try {
      return QuestTodoFile(
        path: rel,
        file: TomTodoFile.parse(File(file).readAsStringSync()),
      );
    } on TomTodoFileFormatException catch (e) {
      return QuestTodoFile(path: rel, error: e.message);
    } on FileSystemException catch (e) {
      return QuestTodoFile(path: rel, error: e.message);
    }
  }

  List<String> _filesOf(String suffix) {
    final dir = folder;
    if (dir == null) return const [];
    final found = <String>[];
    void walk(Directory d) {
      final List<FileSystemEntity> entries;
      try {
        entries = d.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          walk(e);
        } else if (e is File && name.endsWith(suffix)) {
          found.add(e.path);
        }
      }
    }

    walk(Directory(_paths.join(dir)));
    return found..sort();
  }

  static List<String> _strings(Object? list) =>
      list is List ? [for (final e in list) '$e'] : const [];
}

/// [doc] as a plain map of `package:yaml` values (a YAML mapping's keys as
/// strings); null when it is no mapping.
Map<String, Object?>? yamlMapOf(Object? doc) =>
    doc is YamlMap ? {for (final e in doc.entries) '${e.key}': e.value} : null;
