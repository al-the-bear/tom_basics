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
library;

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

/// The build-artefact kinds in force (see the library comment).
class BuildArtefacts {
  const BuildArtefacts(this.kinds, {this.source});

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
    return BuildArtefacts(kinds, source: file.path);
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

/// Whether the package folder [dir] is an application (the lock policy's
/// derivation): an executable in `bin/`, or a Flutter app with a
/// `lib/main.dart`. Anything else is a library.
bool isApplicationDirectory(String dir) {
  final bin = Directory(p.join(dir, 'bin'));
  if (bin.existsSync() &&
      bin.listSync().any((e) => e is File && e.path.endsWith('.dart'))) {
    return true;
  }
  final pubspec = File(p.join(dir, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return false;
  final flutter = RegExp(
    r'^\s*flutter:\s*\n\s*sdk:\s*flutter\s*$',
    multiLine: true,
  ).hasMatch(pubspec.readAsStringSync());
  return flutter && File(p.join(dir, 'lib', 'main.dart')).existsSync();
}
