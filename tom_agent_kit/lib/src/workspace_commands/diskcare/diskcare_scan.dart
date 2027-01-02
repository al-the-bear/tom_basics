/// One walk of the tree for `:diskcare`: the places its rules and its
/// measurement look at. Nothing outside what this walk finds is ever a
/// candidate for deletion.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Folders the walk never enters: build output, caches, VCS data and the
/// trees other tools own.
const _pruned = {
  '.git',
  'node_modules',
  '.dart_tool',
  'build',
  'target',
  'ztmp',
  '.gradle',
  'Pods',
  '.symlinks',
  '.worktrees',
};

/// What the walk found below the root.
class DiskcareScan {
  DiskcareScan({
    required this.root,
    required this.ztmps,
    required this.dartProjects,
    required this.rustTargets,
    required this.binariesGits,
  });

  /// Walks [root].
  factory DiskcareScan.of(String root) {
    final ztmps = <String>[];
    final projects = <String>[];
    final rust = <String>{};
    final binaries = <String>[];
    void walk(Directory dir) {
      List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      final names = {for (final e in entries) p.basename(e.path)};
      if (names.contains('pubspec.yaml')) projects.add(dir.path);
      if (names.contains('Cargo.toml')) {
        rust.add(p.join(dir.path, 'target'));
        final configured = cargoTargetDir(dir.path);
        if (configured != null) rust.add(configured);
      }
      for (final e in entries) {
        if (e is! Directory) continue;
        final name = p.basename(e.path);
        if (name == 'ztmp') {
          ztmps.add(e.path);
          continue;
        }
        if (name == 'tom_binaries' &&
            Directory(p.join(e.path, '.git')).existsSync()) {
          binaries.add(p.join(e.path, '.git'));
        }
        if (_pruned.contains(name)) continue;
        walk(e);
      }
    }

    walk(Directory(root));
    return DiskcareScan(
      root: root,
      ztmps: ztmps..sort(),
      dartProjects: projects..sort(),
      rustTargets: [
        for (final t in rust)
          if (Directory(t).existsSync()) t,
      ]..sort(),
      binariesGits: binaries..sort(),
    );
  }

  final String root;

  /// Every folder named `ztmp`.
  final List<String> ztmps;

  /// Every folder holding a `pubspec.yaml`.
  final List<String> dartProjects;

  /// Every Rust target folder: `target/` beside a `Cargo.toml`, and the
  /// `target-dir` a `.cargo/config.toml` names.
  final List<String> rustTargets;

  /// The `.git` of every `tom_binaries` clone.
  final List<String> binariesGits;

  /// The `build/` folders of the Dart projects.
  List<String> get buildFolders => [
    for (final d in dartProjects)
      if (Directory(p.join(d, 'build')).existsSync()) p.join(d, 'build'),
  ];

  /// The `.dart_tool/` folders of the Dart projects.
  List<String> get dartToolFolders => [
    for (final d in dartProjects)
      if (Directory(p.join(d, '.dart_tool')).existsSync())
        p.join(d, '.dart_tool'),
  ];
}

/// The `target-dir` [crate]'s `.cargo/config.toml` names, resolved against
/// the crate; null when it names none.
String? cargoTargetDir(String crate) {
  final config = File(p.join(crate, '.cargo', 'config.toml'));
  if (!config.existsSync()) return null;
  final m = RegExp(
    r'''^\s*target-dir\s*=\s*["']([^"']+)["']''',
    multiLine: true,
  ).firstMatch(config.readAsStringSync());
  if (m == null) return null;
  return p.normalize(p.join(crate, m[1]!));
}

/// The repository holding [path]: the nearest folder above it with a `.git`
/// (folder or file); null when there is none below [root].
String? repositoryOf(String path, String root) {
  var dir = p.normalize(path);
  final top = p.normalize(root);
  while (true) {
    if (FileSystemEntity.typeSync(p.join(dir, '.git')) !=
        FileSystemEntityType.notFound) {
      return dir;
    }
    if (dir == top || p.dirname(dir) == dir) return null;
    dir = p.dirname(dir);
  }
}

/// The open todos and the names the ztmp rule recognises, read from the
/// quests under `<root>/_ai/quests`.
class DiskcareTodos {
  DiskcareTodos({
    required this.quests,
    required this.openIds,
    required this.allIds,
    required this.openText,
  });

  factory DiskcareTodos.of(String root) {
    final questsDir = Directory(p.join(root, '_ai', 'quests'));
    final quests = <String>{};
    final open = <String>{};
    final all = <String>{};
    final text = StringBuffer();
    if (questsDir.existsSync()) {
      for (final q in questsDir.listSync()) {
        if (q is! Directory) continue;
        quests.add(p.basename(q.path));
        for (final f in q.listSync()) {
          final name = p.basename(f.path);
          if (f is! File || !name.endsWith('.todo.yaml')) continue;
          final live =
              !name.contains('-archived') &&
              !name.contains('-deleted') &&
              !name.contains('suggested');
          Object? doc;
          try {
            doc = loadYaml(f.readAsStringSync());
          } on Object {
            continue;
          }
          final todos = doc is Map ? doc['todos'] : doc;
          if (todos is! List) continue;
          for (final t in todos) {
            if (t is! Map || t['id'] is! String) continue;
            final id = t['id'] as String;
            all.add(id);
            final status = '${t['status'] ?? ''}';
            if (live && status != 'completed' && status != 'cancelled') {
              open.add(id);
              text
                ..writeln(t['description'] ?? '')
                ..writeln(t['notes'] ?? '');
            }
          }
        }
      }
    }
    return DiskcareTodos(
      quests: quests,
      openIds: open,
      allIds: all,
      openText: '$text',
    );
  }

  final Set<String> quests;
  final Set<String> openIds;
  final Set<String> allIds;

  /// The descriptions and notes of the open todos.
  final String openText;

  /// Whether [entry] names one of [ids]: the full id, or its base id (the
  /// part before the first `_`, at least 4 characters with a letter and a
  /// digit) as a `_ . -` separated token, optionally followed by up to 3
  /// letters.
  static bool names(String entry, Iterable<String> ids) {
    for (final id in ids) {
      if (entry.contains(id)) return true;
      final base = id.split('_').first;
      if (base.length < 4 ||
          !RegExp('[a-z]').hasMatch(base) ||
          !RegExp(r'\d').hasMatch(base)) {
        continue;
      }
      final token = RegExp(
        '(^|[_.-])${RegExp.escape(base)}[a-z]{0,3}(\$|[_.-])',
      );
      if (token.hasMatch(entry)) return true;
    }
    return false;
  }
}
