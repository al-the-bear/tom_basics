/// The structural part of `buildkit :tom-resources`: the assembled files
/// resolved with Tom Core's structural resolver (`TomResourceHierarchy`),
/// so the shipped files hold no `@ref:`, `@file:`, `@tree:`, `...` or
/// `@remove`.
///
/// Each mount is a stem whose tree is the package's block placed under the
/// mount's scope; the application's overrides are the last stem. A stem's
/// file is the package's own resource file, so `@file:` and `@tree:` are
/// read beside it, and an error names it. Context stems are not assembled:
/// they come from a runtime source.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_core_kernel/tom_core_kernel.dart'
    show
        TomResourceDocument,
        TomResourceException,
        TomResourceFile,
        TomResourceHierarchy,
        TomResourceSource,
        TomResourceStructureException;

import 'tom_resources.dart';

/// The name of the overrides stem.
const String overridesStem = 'overrides';

/// The name of the policy stem of the authorization file.
const String policyStem = 'policy';

/// The stem of the mount at [index].
String mountStem(int index) => '$_mountPrefix$index';

const String _mountPrefix = 'mount';

/// The resource files of one assembly as a resolver source, for one
/// [language] (null: the authorization file, read without a locale chain).
class _AssemblySource extends TomResourceSource {
  _AssemblySource({
    required this.config,
    required this.sources,
    required this.language,
    this.overrides,
    this.overridesFile,
    this.policy,
    this.policyFile,
  });

  final TomResourcesConfig config;
  final ResourceSources sources;

  /// The language being assembled, or null for the authorization file.
  final String? language;

  final Map<String, Object?>? overrides;
  final String? overridesFile;
  final Map<String, Object?>? policy;
  final String? policyFile;

  @override
  String get name => 'tom-resources';

  @override
  Future<TomResourceDocument?> loadTree(String stem, String? locale) async {
    // The overrides and the policy are one file each: read once, with the
    // first file of the chain.
    if (stem == overridesStem) {
      final tree = overrides;
      if (tree == null || locale != null) return null;
      return TomResourceDocument(
        tree: tree,
        file: overridesFile ?? overridesStem,
        source: 'the application',
      );
    }
    if (stem == policyStem) {
      final tree = policy;
      if (tree == null || locale != null) return null;
      return TomResourceDocument(
        tree: {policyStem: tree},
        file: policyFile ?? defaultAuthPolicy,
        source: 'the application',
      );
    }
    // Why: the resolver also asks for the named hierarchies a reference or a
    // text names (`@ref:x@tom_default`, `@{x@tom_default}`). An assembly has
    // no such stem: a reference into one is a missing target, and the
    // resource check reports a text that imports from one.
    final index = _mountIndex(stem);
    if (index == null) return null;
    final mount = config.mounts[index];
    final reference = config.referenceLanguage;
    // Texts: the chain's first file is the reference language's, then the
    // language's own (none for the reference language itself). The
    // authorization file has one file per package.
    if (language != null && locale == reference) return null;
    final fileSlot = language == null ? authFileSlot : locale ?? reference;
    final block = sources.blockOf(mount.package, fileSlot);
    if (block == null) return null;
    Map<String, Object?> tree = block;
    for (final segment in mount.scope.split('.').reversed) {
      tree = {segment: tree};
    }
    if (language == null) tree = {'catalogue': tree};
    return TomResourceDocument(
      tree: tree,
      file: p.normalize(p.absolute(sources.fileOf(mount.package, fileSlot))),
      source: mount.package,
    );
  }

  int? _mountIndex(String stem) {
    if (!stem.startsWith(_mountPrefix)) return null;
    final index = int.tryParse(stem.substring(_mountPrefix.length));
    if (index == null || index < 0 || index >= config.mounts.length) {
      return null;
    }
    return index;
  }

  @override
  Future<TomResourceFile?> loadFile(String path) async {
    final file = File(path);
    if (!file.existsSync()) return null;
    return TomResourceFile(
      content: file.readAsStringSync(),
      path: path,
      source: 'files',
    );
  }
}

/// [language]'s texts of [config], resolved: the mounts' blocks (the
/// reference language below the language's own file) under their scopes,
/// then [overrides]. Throws a [TomResourcesException] for a directive that
/// cannot be resolved (a missing `@ref:` target or file, a cycle).
Future<Map<String, Object?>> resolveTexts(
  TomResourcesConfig config,
  ResourceSources sources,
  String language, {
  Map<String, Object?>? overrides,
  String? overridesFile,
}) async {
  final source = _AssemblySource(
    config: config,
    sources: sources,
    language: language,
    overrides: overrides,
    overridesFile: overridesFile,
  );
  final stems = [
    for (var i = 0; i < config.mounts.length; i++) mountStem(i),
    if (overrides != null) overridesStem,
  ];
  return _resolve(
    TomResourceHierarchy(stems, source: source),
    language: language,
    what: 'the $language texts',
  );
}

/// The authorization file of [config] resolved: the mounts' authorization
/// blocks under their scopes (`catalogue`) and [policy] (`policy`), without
/// a locale chain.
Future<Map<String, Object?>> resolveAuthorization(
  TomResourcesConfig config,
  ResourceSources sources, {
  Map<String, Object?>? policy,
  String? policyFile,
}) {
  final source = _AssemblySource(
    config: config,
    sources: sources,
    language: null,
    policy: policy,
    policyFile: policyFile,
  );
  return _resolve(
    TomResourceHierarchy(
      [for (var i = 0; i < config.mounts.length; i++) mountStem(i), policyStem],
      source: source,
      localized: false,
    ),
    language: 'en',
    what: 'the authorization file',
  );
}

Future<Map<String, Object?>> _resolve(
  TomResourceHierarchy hierarchy, {
  required String language,
  required String what,
}) async {
  try {
    final tree = await hierarchy.loadFor(language: language);
    return Map<String, Object?>.from(tree.values);
  } on TomResourceStructureException catch (e) {
    throw TomResourcesException('$what: ${e.defaultUserMessage}');
  } on TomResourceException catch (e) {
    throw TomResourcesException('$what: ${e.defaultUserMessage}');
  }
}
