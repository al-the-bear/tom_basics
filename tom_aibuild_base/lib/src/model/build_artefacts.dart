/// The build-artefact kinds of the rules for pull and reconcile (the root's
/// `repo_skills.md` § 2.4, rule 7): the files a build or a generator writes
/// into tracked paths. On a peer they are put back to the driver's committed
/// files instead of being merged or asked about; only the driver commits
/// them.
///
/// One list, read by buildkit and by the fleet skills: the Tom root's
/// `.tom/build_artefacts.yaml` (schema
/// `.tom/json-schema/fleet/build_artefacts.schema.json`). A tree without the
/// file uses [BuildArtefacts.builtIn], the same list.
///
/// Narrower than [generatedKinds], the kinds the dirty-work scan names: a
/// build_runner output or an npm lock is generated, but written on purpose
/// and committed by the one who ran the generator, so it is no artefact a
/// peer puts back.
///
/// The same file holds two lists of the dirty work's usual rules (the
/// root's `repo_skills.md` § 2.5):
///
/// - [BuildArtefacts.neverTracked] (`neverTracked:`), the folders that are
///   never tracked (`testlog/`, `build/`, ...): an untracked file below one
///   is no uncommitted work, and a repository whose `.gitignore` misses the
///   folder gets the line (rule 1);
/// - [BuildArtefacts.stamps] (`stamps:`), the files a writer stamps with the
///   build that wrote them (`.generated-by`): a change of the stamp alone is
///   no change (rule 3).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Where a kind is a build artefact.
enum BuildArtefactWhere {
  /// On every host, in every repository.
  always,

  /// A `pubspec.lock` of a library package (an application's lock is real
  /// configuration on the driver).
  library,

  /// On a peer only (an application's lock: the driver refreshes it).
  peer,

  /// In a fork only (its upstream tracks the Flutter plugin registrants).
  fork,
}

/// One kind of build artefact.
class BuildArtefactKind {
  const BuildArtefactKind({
    required this.id,
    required this.title,
    required this.patterns,
    this.where = BuildArtefactWhere.always,
  });

  /// A short stable id, e.g. `d4rt-bridge`.
  final String id;

  /// What the files are, for people.
  final String title;

  /// Globs on the file name (`*` any run of characters, `?` one).
  final List<String> patterns;

  /// Where the kind is a build artefact.
  final BuildArtefactWhere where;

  /// Whether the file name of [path] matches one of [patterns].
  bool matches(String path) {
    final name = path.replaceAll(r'\', '/').split('/').last;
    return patterns.any((g) => _glob(g).hasMatch(name));
  }

  static final _globs = <String, RegExp>{};

  static RegExp _glob(String g) => _globs.putIfAbsent(g, () {
    final b = StringBuffer('^');
    for (final c in g.split('')) {
      b.write(switch (c) {
        '*' => '.*',
        '?' => '.',
        _ => RegExp.escape(c),
      });
    }
    b.write(r'$');
    return RegExp('$b');
  });
}

/// A malformed `.tom/build_artefacts.yaml`.
class BuildArtefactsException implements Exception {
  BuildArtefactsException(this.file, this.problem);
  final String file;
  final String problem;

  @override
  String toString() => '$file: $problem';
}

/// A file a writer stamps with the build that wrote it: a JSON object whose
/// [ignoreKeys] (top-level keys) name the build, not the content.
class BuildArtefactStamp {
  const BuildArtefactStamp({required this.pattern, required this.ignoreKeys});

  /// A glob on the file name, e.g. `.generated-by`.
  final String pattern;

  /// The top-level keys that carry the stamp, e.g. `build`.
  final List<String> ignoreKeys;

  /// Whether the file name of [path] matches [pattern].
  bool matches(String path) =>
      BuildArtefactKind(id: '', title: '', patterns: [pattern]).matches(path);

  /// Whether [before] and [after] (the file's text) differ in [ignoreKeys]
  /// alone. False when either is no JSON object.
  bool stampOnly(String before, String after) {
    Object? strip(String text) {
      final Object? doc;
      try {
        doc = jsonDecode(text);
      } on FormatException {
        return null;
      }
      if (doc is! Map) return null;
      return {
        for (final e in doc.entries)
          if (!ignoreKeys.contains(e.key)) e.key: e.value,
      };
    }

    final a = strip(before), b = strip(after);
    if (a == null || b == null) return false;
    return jsonEncode(a) == jsonEncode(b);
  }
}

/// The build-artefact kinds in force (see the library comment).
class BuildArtefacts {
  const BuildArtefacts(
    this.kinds, {
    this.source,
    this.neverTracked = builtInNeverTracked,
    this.stamps = builtInStamps,
  });

  /// The folders never tracked when the file names none (the usual rules,
  /// rule 1): testkit's records, build outputs, tool caches, scratch.
  static const builtInNeverTracked = [
    'testlog',
    'build',
    '.dart_tool',
    'node_modules',
    'coverage',
    'ztmp',
  ];

  /// The stamped files when the file names none (the usual rules, rule 3):
  /// the extension's `.generated-by` beside the schemas it writes.
  static const builtInStamps = [
    BuildArtefactStamp(pattern: '.generated-by', ignoreKeys: ['build']),
  ];

  /// The folder names that are never tracked (no `/`).
  final List<String> neverTracked;

  /// The stamped files.
  final List<BuildArtefactStamp> stamps;

  /// The never-tracked folder [path] (repository-relative, a file or a
  /// folder) lies in: the first of its folder segments that [neverTracked]
  /// names, as `<segments up to it>/` (e.g. `pkg/testlog/`); null when none.
  String? neverTrackedFolderOf(String path) {
    final parts = path.replaceAll(r'\', '/').split('/');
    // A path ending in `/` is a folder (porcelain's untracked folder).
    final folders = path.endsWith('/')
        ? parts.where((x) => x.isNotEmpty).toList()
        : parts.sublist(0, parts.length - 1);
    for (var i = 0; i < folders.length; i++) {
      if (neverTracked.contains(folders[i])) {
        return '${folders.sublist(0, i + 1).join('/')}/';
      }
    }
    return null;
  }

  /// The stamp [path] is, or null.
  BuildArtefactStamp? stampOf(String path) =>
      stamps.where((s) => s.matches(path)).firstOrNull;

  /// The file, relative to the Tom root.
  static const fileName = '.tom/build_artefacts.yaml';

  /// The kinds, in order (the first that matches and applies wins).
  final List<BuildArtefactKind> kinds;

  /// The file they were read from; null for [builtIn].
  final String? source;

  /// The list a tree without the file uses; the root's file lists the same.
  static const builtIn = BuildArtefacts([
    BuildArtefactKind(
      id: 'versioner',
      title: 'Version stamps',
      patterns: ['*.versioner.dart'],
    ),
    BuildArtefactKind(
      id: 'd4rt-bridge',
      title: 'D4rt bridges',
      patterns: ['*.b.dart'],
    ),
    BuildArtefactKind(
      id: 'reflection',
      title: 'Reflection seeds, segments and segment manifests',
      patterns: [
        '*.reflection.dart',
        '*.reflection_segment.dart',
        '*.reflection_segment.manifest.yaml',
      ],
    ),
    BuildArtefactKind(
      id: 'library-lock',
      title: "A library's lock",
      patterns: ['pubspec.lock'],
      where: BuildArtefactWhere.library,
    ),
    BuildArtefactKind(
      id: 'application-lock',
      title: "An application's lock, on a peer",
      patterns: ['pubspec.lock'],
      where: BuildArtefactWhere.peer,
    ),
    BuildArtefactKind(
      id: 'plugin-registrant',
      title: 'Flutter plugin registrants, in a fork',
      patterns: [
        'GeneratedPluginRegistrant.*',
        'generated_plugin_registrant.*',
        'generated_plugins.cmake',
      ],
      where: BuildArtefactWhere.fork,
    ),
  ]);

  /// The kinds of the Tom root [tomRoot]: its file, else [builtIn]. Throws
  /// [BuildArtefactsException] for a malformed file.
  static BuildArtefacts load(String? tomRoot) {
    if (tomRoot == null) return builtIn;
    final file = File(p.join(tomRoot, p.joinAll(fileName.split('/'))));
    if (!file.existsSync()) return builtIn;
    final Object? doc;
    try {
      doc = loadYaml(file.readAsStringSync());
    } on YamlException catch (e) {
      throw BuildArtefactsException(file.path, 'not YAML: ${e.message}');
    }
    final list = doc is YamlMap ? doc['kinds'] : null;
    if (list is! YamlList) {
      throw BuildArtefactsException(file.path, '`kinds:` is no list');
    }
    final kinds = <BuildArtefactKind>[];
    for (final (i, k) in list.indexed) {
      String where0() => 'kinds[$i]';
      if (k is! YamlMap) {
        throw BuildArtefactsException(file.path, '${where0()} is no map');
      }
      final id = k['id'];
      final patterns = k['patterns'];
      if (id is! String || id.isEmpty) {
        throw BuildArtefactsException(file.path, '${where0()}: no `id`');
      }
      if (patterns is! YamlList ||
          patterns.isEmpty ||
          patterns.any((x) => x is! String)) {
        throw BuildArtefactsException(
          file.path,
          '${where0()} ($id): `patterns` must be a list of file-name globs',
        );
      }
      final w = k['where'] ?? 'always';
      final where = BuildArtefactWhere.values
          .where((x) => x.name == w)
          .firstOrNull;
      if (where == null) {
        throw BuildArtefactsException(
          file.path,
          '${where0()} ($id): `where: $w` is none of '
          '${BuildArtefactWhere.values.map((x) => x.name).join(', ')}',
        );
      }
      kinds.add(
        BuildArtefactKind(
          id: id,
          title: k['title'] is String ? k['title'] as String : id,
          patterns: [for (final x in patterns) x as String],
          where: where,
        ),
      );
    }
    return BuildArtefacts(
      kinds,
      source: file.path,
      neverTracked: _neverTracked(file.path, (doc as YamlMap)['neverTracked']),
      stamps: _stamps(file.path, doc['stamps']),
    );
  }

  static List<String> _neverTracked(String file, Object? v) {
    if (v == null) return builtInNeverTracked;
    if (v is! YamlList || v.any((x) => x is! String || x.trim().isEmpty)) {
      throw BuildArtefactsException(
        file,
        '`neverTracked` must be a list of folder names',
      );
    }
    final out = <String>[];
    for (final x in v) {
      final name = (x as String).trim();
      final bare = name.endsWith('/')
          ? name.substring(0, name.length - 1)
          : name;
      if (bare.isEmpty || bare.contains('/')) {
        throw BuildArtefactsException(
          file,
          '`neverTracked: $name` is no folder name (one segment, e.g. testlog/)',
        );
      }
      out.add(bare);
    }
    return out;
  }

  static List<BuildArtefactStamp> _stamps(String file, Object? v) {
    if (v == null) return builtInStamps;
    if (v is! YamlList) {
      throw BuildArtefactsException(file, '`stamps` is no list');
    }
    final out = <BuildArtefactStamp>[];
    for (final (i, x) in v.indexed) {
      final pattern = x is YamlMap ? x['pattern'] : null;
      final keys = x is YamlMap ? x['ignoreKeys'] : null;
      if (pattern is! String ||
          pattern.isEmpty ||
          keys is! YamlList ||
          keys.isEmpty ||
          keys.any((k) => k is! String)) {
        throw BuildArtefactsException(
          file,
          'stamps[$i]: needs `pattern` (a file-name glob) and `ignoreKeys` '
          '(a list of top-level keys)',
        );
      }
      out.add(
        BuildArtefactStamp(
          pattern: pattern,
          ignoreKeys: [for (final k in keys) k as String],
        ),
      );
    }
    return out;
  }

  /// The kind of [path] (repository-relative), or null when it is a real
  /// change: [peer] on a peer, [fork] in a fork, [library] when the file is
  /// a library package's `pubspec.lock`.
  BuildArtefactKind? kindOf(
    String path, {
    bool peer = false,
    bool fork = false,
    bool library = false,
  }) {
    for (final k in kinds) {
      final applies = switch (k.where) {
        BuildArtefactWhere.always => true,
        BuildArtefactWhere.library => library,
        BuildArtefactWhere.peer => peer,
        BuildArtefactWhere.fork => fork,
      };
      if (applies && k.matches(path)) return k;
    }
    return null;
  }
}
