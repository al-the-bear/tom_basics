// Copyright (c) 2024. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/sdk/build_sdk_summary.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:analyzer/src/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/src/dart/element/element.dart';
import 'package:analyzer/src/summary2/bundle_writer.dart';
import 'package:analyzer/src/summary2/package_bundle_format.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../sdk/dart_sdk_locator.dart';
import '../sdk/flutter_embedder.dart';
import 'dependency_resolver.dart';
import 'package_dependency.dart';
import 'summary_cache_manager.dart';

/// Result of generating summaries for a batch of packages.
class SummaryGenerationResult {
  /// Number of summaries successfully generated.
  final int generated;

  /// Number of summaries that were already cached.
  final int skipped;

  /// Number of summaries that failed to generate.
  final int failed;

  /// Error messages for failed packages (keyed by package name).
  final Map<String, String> errors;

  const SummaryGenerationResult({
    required this.generated,
    required this.skipped,
    required this.failed,
    required this.errors,
  });

  /// Total packages processed.
  int get total => generated + skipped + failed;

  @override
  String toString() =>
      'SummaryGenerationResult(generated: $generated, skipped: $skipped, '
      'failed: $failed)';
}

/// A package's summary could not be built completely, so it was not cached.
///
/// A bundle that misses a library of its package, or that was linked while a
/// dependency it imports could not be resolved, still loads: the consumer
/// then finds the missing types to be invalid and says nothing (tom_forge
/// later21: dcli_core's `LineAction` went missing that way, and a generator
/// emitted untyped code). Such a bundle is never written; the package is
/// analysed from source by its consumer instead, and this names why.
class IncompleteSummaryException implements Exception {
  /// The package whose summary was refused.
  final String packageName;

  /// Its version.
  final String version;

  /// What is missing, one entry per problem, e.g. `library
  /// package:yaml/yaml.dart is not in the bundle` or `package:yaml/yaml.dart
  /// (imported by package:dcli_core/src/util/x.dart) did not resolve`
  /// (doc-ref: ok — example messages, not pointers).
  final List<String> problems;

  const IncompleteSummaryException(
    this.packageName,
    this.version,
    this.problems,
  );

  @override
  String toString() =>
      'IncompleteSummaryException: the summary of $packageName@$version '
      'is incomplete and was not cached: ${problems.join('; ')}';
}

/// Generates analyzer summaries for packages.
///
/// Creates binary `.sum` files containing pre-analyzed type information
/// for stable dependencies (hosted and SDK packages). These summaries
/// can be loaded by the analyzer to skip re-analysis of unchanged packages.
///
/// ## Usage
///
/// ```dart
/// final cacheManager = SummaryCacheManager('/path/to/workspace');
/// final depResolver = DependencyResolver();
/// final generator = SummaryGenerator(
///   cacheManager: cacheManager,
///   dependencyResolver: depResolver,
/// );
///
/// // Generate summaries for all missing dependencies
/// final deps = await depResolver.resolveCacheableDependencies('/path/to/project');
/// final result = await generator.generateMissingSummaries(deps);
/// print('Generated ${result.generated} summaries');
/// ```
class SummaryGenerator {
  /// The cache manager for reading/writing summary files.
  final SummaryCacheManager cacheManager;

  /// The dependency resolver for locating package sources.
  final DependencyResolver dependencyResolver;

  /// Creates a summary generator.
  SummaryGenerator({
    required this.cacheManager,
    required this.dependencyResolver,
  });

  /// Generates a summary for a single package.
  ///
  /// Creates a temporary [AnalysisContextCollectionImpl], analyzes all public
  /// libraries in the package, and writes the summary bundle to cache.
  ///
  /// Does nothing if the summary is already cached.
  ///
  /// Throws if the package path cannot be resolved, and an
  /// [IncompleteSummaryException] — writing nothing — when the bundle would
  /// not be whole: a library of `lib/` that does not resolve or is missing
  /// from the bundle, or an import of the package's own or a declared
  /// dependency's library that cannot be resolved (its summary is not among
  /// [librarySummaryPaths]).
  ///
  /// [fingerprint] describes the dependency closure the bundle is linked
  /// against ([computeDependencyFingerprints]); it is part of the bundle's
  /// file name (SummaryCacheManager.getCachePath).
  Future<bool> generateSummary(
    PackageDependency dependency, {
    required String fingerprint,
    String? sdkSummaryPath,
    List<String>? librarySummaryPaths,
  }) async {
    if (!dependency.isCacheable) {
      return false;
    }

    // Check if already cached
    if (await cacheManager.hasSummary(
      dependency.name,
      dependency.cacheVersion,
      fingerprint: fingerprint,
    )) {
      return false;
    }

    // Resolve package path
    final packagePath = await _resolvePackagePath(dependency);
    if (packagePath == null) {
      throw StateError(
        'Could not resolve path for package ${dependency.name}@${dependency.cacheVersion}',
      );
    }

    // SCF32: a package that is not where the lookup says is a FAILURE, not
    // an empty package. Reporting it as "no public libraries" hid every
    // hosted package on Windows, and let its dependents be summarised
    // without it.
    if (!Directory(packagePath).existsSync()) {
      throw StateError(
        'Package ${dependency.name}@${dependency.cacheVersion} not found at '
        '$packagePath',
      );
    }

    // Find all library files (public and internal)
    final libraryFiles = _findAllLibraries(packagePath);
    if (libraryFiles.isEmpty) {
      // No libraries — nothing to summarize
      stdout.writeln('    Skipping ${dependency.name}: no public libraries');
      return false;
    }

    stdout.writeln(
      '    Analyzing ${dependency.name}@${dependency.cacheVersion} '
      '(${libraryFiles.length} libraries)...',
    );

    // Analyze and create summary bundle. It throws an
    // [IncompleteSummaryException] rather than return a bundle that misses
    // anything, so what reaches the cache below is complete.
    final summaryBytes = await _analyzeAndCreateBundle(
      packagePath,
      dependency,
      libraryFiles,
      declaredDependencies: _readPackageDependencies(packagePath).toSet(),
      sdkSummaryPath: sdkSummaryPath,
      librarySummaryPaths: librarySummaryPaths,
    );

    // Write to cache
    await cacheManager.writeSummary(
      dependency.name,
      dependency.cacheVersion,
      summaryBytes,
      fingerprint: fingerprint,
    );

    final sizeKB = (summaryBytes.length / 1024).toStringAsFixed(1);
    stdout.writeln(
      '    Cached ${dependency.name}@${dependency.cacheVersion} '
      '($sizeKB KB)',
    );

    return true;
  }

  /// Generates the Dart SDK summary and stores it in the cache.
  ///
  /// Uses the analyzer's `buildSdkSummary` API to create a summary of
  /// all `dart:` libraries. For Flutter projects, this also includes
  /// `dart:ui` via the sky_engine embedder.
  ///
  /// Returns `true` if the summary was generated, `false` if already cached.
  Future<bool> generateSdkSummary() async {
    // The Flutter embedder (sky_engine provides dart:ui): the one of the
    // Flutter the project resolved against, else the installed Flutter's.
    final embedderYamlPath = await _flutterEmbedderYamlPath();

    if (await cacheManager.hasSdkSummary()) {
      // A cached summary built without the embedder (by a run that could not
      // find Flutter) lacks dart:ui, and reading Flutter against it loses
      // every dart:ui type. It describes another SDK than this run's: rebuild.
      if (embedderYamlPath == null ||
          summaryLibraryUris(
            await File(cacheManager.getSdkSummaryPath()).readAsBytes(),
          ).contains('dart:ui')) {
        return false;
      }
      stdout.writeln(
        '  Cached SDK summary lacks dart:ui; rebuilding it with the Flutter '
        'embedder',
      );
    }

    // Locate the SDK robustly. `buildSdkSummary` reads
    // `lib/_internal/allowed_experiments.json` from this directory; deriving it
    // from `Platform.resolvedExecutable` only works under `dart run`, not for an
    // AOT-compiled tool (where the executable is the tool itself). Fall back to
    // the executable-relative path so behaviour under `dart run` is unchanged.
    final sdkPath =
        resolveDartSdkPath() ??
        p.dirname(p.dirname(Platform.resolvedExecutable));
    stdout.writeln(
      '  Generating SDK summary (Dart ${cacheManager.dartSdkVersion})...',
    );

    final summaryBytes = await buildSdkSummary(
      sdkPath: sdkPath,
      resourceProvider: PhysicalResourceProvider.INSTANCE,
      embedderYamlPath: embedderYamlPath,
    );

    await cacheManager.writeSdkSummary(summaryBytes);

    final sizeKB = (summaryBytes.length / 1024).toStringAsFixed(1);
    stdout.writeln('  Cached SDK summary ($sizeKB KB)');

    return true;
  }

  /// The embedder of the `sky_engine` package the last resolved project
  /// recorded ([DependencyResolver.packageRootFromConfig]), else the one of
  /// the installed Flutter SDK ([DependencyResolver.getFlutterSdkPath]); null
  /// when there is no Flutter.
  Future<String?> _flutterEmbedderYamlPath() async {
    final skyEngine = dependencyResolver.packageRootFromConfig('sky_engine');
    if (skyEngine != null) {
      final fromProject = flutterEmbedderYamlInPackageRoots({
        'sky_engine': skyEngine,
      });
      if (fromProject != null) return fromProject;
    }
    final flutterSdkPath = await dependencyResolver.getFlutterSdkPath();
    return flutterSdkPath == null
        ? null
        : flutterEmbedderYamlInSdk(flutterSdkPath);
  }

  /// Generates summaries for all dependencies that are missing from the cache.
  ///
  /// Processes dependencies in topological order (leaves first) so that
  /// each package's summary is generated with its dependencies' summaries
  /// already available. This ensures cross-package type references resolve
  /// correctly instead of becoming `InvalidType`.
  ///
  /// Pass [sdkSummaryPath] to provide the SDK summary (including `dart:ui`
  /// via Flutter embedder) to each package's analysis context.
  ///
  /// Skips dependencies that are already cached or not cacheable.
  /// Continues processing on individual failures, collecting errors.
  ///
  /// Every bundle is looked up and written under its closure's fingerprint
  /// ([computeDependencyFingerprints]); pass [directDependencyGraph] and
  /// [fingerprints] when the caller has them already.
  Future<SummaryGenerationResult> generateMissingSummaries(
    List<PackageDependency> dependencies, {
    String? sdkSummaryPath,
    void Function(String package, int current, int total)? onProgress,
    Map<String, Set<String>>? directDependencyGraph,
    Map<String, String>? fingerprints,
  }) async {
    final cacheable = dependencies.where((d) => d.isCacheable).toList();

    // Build topological generation order so dependencies come first
    final graph =
        directDependencyGraph ?? await buildDirectDependencyGraph(cacheable);
    final closureOf =
        fingerprints ??
        await computeDependencyFingerprints(
          cacheable,
          directDependencyGraph: graph,
        );
    String fingerprintOf(String name) => closureOf[name] ?? '';
    final ordered = await _buildGenerationOrder(
      cacheable,
      directDependencyGraph: graph,
    );

    final nameToDep = {for (final d in cacheable) d.name: d};

    // Packages whose summary could not be built in this pass, and so cannot
    // be linked against. See the check before each generation below.
    final unavailable = <String>{};

    // Packages with no library under `lib/` (`lints`, `cupertino_icons`):
    // they have no bundle and need none — nothing links against them. Without
    // this, every package depending on one was refused as "not in the cache"
    // and analysed from source, and so were its dependents.
    final libraryless = <String>{};

    // The bundle of every package that has one, by name: what a generation
    // links against. A bundle found on disk at any point counts, including
    // one another process (or isolate) sharing the partition wrote after this
    // pass began — leaving those out linked their dependents against nothing
    // (tom_forge later21).
    final availableSummaries = <String, String>{};
    for (final dep in cacheable) {
      if (await cacheManager.hasSummary(
        dep.name,
        dep.cacheVersion,
        fingerprint: fingerprintOf(dep.name),
      )) {
        availableSummaries[dep.name] = cacheManager.getCachePath(
          dep.name,
          dep.cacheVersion,
          fingerprint: fingerprintOf(dep.name),
        );
      }
    }

    var generated = 0;
    var skipped = 0;
    var failed = 0;
    final errors = <String, String>{};

    for (var i = 0; i < ordered.length; i++) {
      final dep = ordered[i];
      onProgress?.call(dep.name, i + 1, ordered.length);

      // Check if already cached — by this pass, an earlier one, or another
      // process sharing the partition.
      if (await cacheManager.hasSummary(
        dep.name,
        dep.cacheVersion,
        fingerprint: fingerprintOf(dep.name),
      )) {
        availableSummaries[dep.name] = cacheManager.getCachePath(
          dep.name,
          dep.cacheVersion,
          fingerprint: fingerprintOf(dep.name),
        );
        skipped++;
        continue;
      }

      final packagePath = await _resolvePackagePath(dep);
      if (packagePath != null &&
          Directory(packagePath).existsSync() &&
          _findAllLibraries(packagePath).isEmpty) {
        libraryless.add(dep.name);
        skipped++;
        continue;
      }

      // SCF32: never link a summary against a dependency that has none. The
      // analyzer would resolve that dependency from nowhere, record every
      // type it contributes as invalid, and the cache would keep the result
      // as a fresh, complete-looking bundle — which is how `Matrix4` became
      // an invalid type in Windows' `flutter` summary. Leaving this package
      // unsummarised costs speed, not correctness: its source is analysed
      // directly.
      final blocking =
          (graph[dep.name] ?? const <String>{})
              .where(unavailable.contains)
              .toList()
            ..sort();
      if (blocking.isNotEmpty) {
        failed++;
        unavailable.add(dep.name);
        errors[dep.name] =
            'not generated: depends on ${blocking.join(', ')}, '
            'whose summary could not be built';
        continue;
      }

      // Link only against final bundles: every package in the dependency
      // closure must have one now. A dependency without one (in a cycle not
      // yet built, or removed by `clearCache` / the age sweep meanwhile)
      // would be resolved from nowhere.
      final missing = <String>[];
      for (final name in dependencyClosure(graph, dep.name)) {
        if (name == dep.name ||
            availableSummaries.containsKey(name) ||
            libraryless.contains(name)) {
          continue;
        }
        final other = nameToDep[name];
        if (other != null &&
            await cacheManager.hasSummary(
              other.name,
              other.cacheVersion,
              fingerprint: fingerprintOf(name),
            )) {
          availableSummaries[name] = cacheManager.getCachePath(
            other.name,
            other.cacheVersion,
            fingerprint: fingerprintOf(name),
          );
          continue;
        }
        missing.add(name);
      }
      missing.sort();
      if (missing.isNotEmpty) {
        failed++;
        unavailable.add(dep.name);
        errors[dep.name] =
            'not generated: the summaries of ${missing.join(', ')} '
            'are not in the cache';
        continue;
      }

      try {
        final success = await generateSummary(
          dep,
          fingerprint: fingerprintOf(dep.name),
          sdkSummaryPath: sdkSummaryPath,
          librarySummaryPaths: availableSummaries.isNotEmpty
              ? availableSummaries.values.toList()
              : null,
        );
        if (success) {
          generated++;
          // Add newly generated summary to available list for subsequent packages
          availableSummaries[dep.name] = cacheManager.getCachePath(
            dep.name,
            dep.cacheVersion,
            fingerprint: fingerprintOf(dep.name),
          );
        } else {
          skipped++;
        }
      } catch (e) {
        failed++;
        unavailable.add(dep.name);
        errors[dep.name] = e.toString();
      }
    }

    return SummaryGenerationResult(
      generated: generated,
      skipped: skipped,
      failed: failed,
      errors: errors,
    );
  }

  /// The first line of every fingerprint, naming the rules the bundle was
  /// built under.
  ///
  /// SCF32. A bundle's fingerprint records WHICH closure it was linked
  /// against, never WHETHER every member of that closure had a summary at the
  /// time. On Windows the hosted packages had none, and `flutter@3.44.6.sum`
  /// was linked anyway: `Matrix4` became an invalid type inside a bundle
  /// whose fingerprint matched perfectly, so no later run could tell it from
  /// a sound one. [generateMissingSummaries] now refuses such a link; this
  /// line makes every bundle built before it — which may carry the damage —
  /// stale once, fleet-wide, so the cache is rebuilt under the new rule.
  ///
  /// Format 3: a package was analysed with its own `analysis_options.yaml`,
  /// whose `analyzer: exclude:` left the excluded files without an analysis
  /// context — tom_d4rt_dcli's `*.b.dart` bridge libraries were missing from
  /// its bundle. Bundles are now built with an empty options file; those built
  /// before may lack libraries, so they are rebuilt once.
  ///
  /// Format 4: a pass linked a package without the bundles another process
  /// sharing the partition had written meanwhile, and two processes building
  /// one package shared its `.dart_tool/package_config.json` in the pub
  /// cache, so a partition populated concurrently could keep bundles missing
  /// types or libraries (tom_forge later21: `yaml` 1.7 KB instead of 67 KB).
  /// A bundle is now checked complete before it is written; those written
  /// before are rebuilt once.
  ///
  /// Change it only when bundles built under the old rules must not be trusted.
  static const fingerprintFormat = 'fingerprint-format: 4';

  /// Computes, for each cacheable package, a fingerprint of the exact
  /// versioned dependency closure its summary is linked against.
  ///
  /// The fingerprint is the sorted `name@version` list of a package's
  /// transitive cacheable dependency closure under the current resolution.
  /// Two runs that resolve the same closure produce the same fingerprint; a
  /// version change anywhere in a package's closure changes its fingerprint,
  /// and with it the bundle's file name (SummaryCacheManager.getCachePath),
  /// though the package's own `name@version` is unchanged. Each closure has
  /// its own bundle, which stays valid for as long as it exists.
  ///
  /// This is what prevents the "stale transitive dependency" cache poison: a
  /// `tom_crypto@1.0.0` bundle linked against `tom_basics@1.0.0` is never
  /// loaded once `tom_basics` resolves to `1.0.1` (loading it fails with
  /// "Missing library" for a moved source file); the new closure gets its
  /// own bundle. A version change is also how dependents follow: their
  /// closures contain the changed package, so their names change too.
  ///
  /// Dependency edges come from each package's `pubspec.yaml` `dependencies`
  /// section (see [_readPackageDependencies]); versions come from the resolved
  /// [dependencies] list. Cycles are tolerated (the closure is a set).
  ///
  /// Pass [directDependencyGraph] to reuse an already-built graph (from
  /// [buildDirectDependencyGraph]) instead of re-reading every pubspec — the
  /// summary-cache stage does this so the graph is read from disk only once
  /// per run.
  Future<Map<String, String>> computeDependencyFingerprints(
    List<PackageDependency> dependencies, {
    Map<String, Set<String>>? directDependencyGraph,
  }) async {
    final cacheable = dependencies.where((d) => d.isCacheable).toList();
    final nameToDep = <String, PackageDependency>{
      for (final d in cacheable) d.name: d,
    };

    // Direct dependency edges restricted to the cacheable set.
    final directDeps =
        directDependencyGraph ?? await buildDirectDependencyGraph(cacheable);

    // A bundle that sees Flutter's `dart:ui` (sky_engine is in its closure)
    // is linked against the SDK summary, and comes out differently whether
    // that summary holds `dart:ui` or not: without it, Flutter's
    // `export 'dart:ui' show ...` lines are dropped. So whether it does is
    // part of such a bundle's name, and the two never share a bundle.
    final dartUiLine =
        'dart-ui: ${await _sdkSummaryHoldsDartUi() ? 'yes' : 'no'}';

    final fingerprints = <String, String>{};
    for (final dep in cacheable) {
      final names = dependencyClosure(directDeps, dep.name);
      final closure =
          names.map((n) => '$n@${nameToDep[n]!.cacheVersion}').toList()..sort();
      final seesDartUi = dep.name == _skyEngine || names.contains(_skyEngine);
      fingerprints[dep.name] = [
        fingerprintFormat,
        ...closure,
        if (seesDartUi) dartUiLine,
      ].join('\n');
    }
    return fingerprints;
  }

  static const _skyEngine = 'sky_engine';

  /// Whether the cached SDK summary ([SummaryCacheManager.getSdkSummaryPath])
  /// holds `dart:ui`; false when there is none.
  Future<bool> _sdkSummaryHoldsDartUi() async {
    final file = File(cacheManager.getSdkSummaryPath());
    if (!await file.exists()) return false;
    return summaryLibraryUris(await file.readAsBytes()).contains('dart:ui');
  }

  /// Builds the direct-dependency graph restricted to the cacheable set.
  ///
  /// Returns a map from each cacheable package name to the set of its direct
  /// dependencies that are themselves cacheable. Edges come from each package's
  /// `pubspec.yaml` `dependencies` section (see [_readPackageDependencies]);
  /// dependencies outside the cacheable set are dropped so the graph is closed
  /// over the packages we actually cache.
  ///
  /// This is the single source of the dependency graph reused by
  /// [computeDependencyFingerprints] and [_buildGenerationOrder].
  Future<Map<String, Set<String>>> buildDirectDependencyGraph(
    List<PackageDependency> dependencies,
  ) async {
    final cacheable = dependencies.where((d) => d.isCacheable).toList();
    final names = {for (final d in cacheable) d.name};
    final directDeps = <String, Set<String>>{};
    for (final dep in cacheable) {
      final path = await _resolvePackagePath(dep);
      final pkgDeps = path != null
          ? _readPackageDependencies(path)
          : <String>[];
      directDeps[dep.name] = pkgDeps.where(names.contains).toSet();
    }
    return directDeps;
  }

  /// Every package [start] transitively depends on in [directDeps] (without
  /// [start] itself, unless a cycle leads back to it). A pure function; cycles
  /// are tolerated (the result is a set).
  static Set<String> dependencyClosure(
    Map<String, Set<String>> directDeps,
    String start,
  ) {
    final result = <String>{};
    final queue = <String>[...?directDeps[start]];
    while (queue.isNotEmpty) {
      final next = queue.removeLast();
      if (result.add(next)) {
        queue.addAll(directDeps[next] ?? const <String>{});
      }
    }
    return result;
  }

  /// Resolves the filesystem path for a dependency.
  Future<String?> _resolvePackagePath(PackageDependency dependency) async {
    switch (dependency.source) {
      case 'hosted':
        return dependencyResolver.getHostedPackagePath(dependency);
      case 'sdk':
        return await dependencyResolver.getSdkPackagePath(dependency);
      case 'path':
        return dependency.path;
      default:
        return null;
    }
  }

  /// Finds all Dart library files in a package's `lib/` directory.
  ///
  /// Returns absolute, normalized paths for each `.dart` file found,
  /// including files in `lib/src/`. All libraries need to be included
  /// because public libraries may export/re-export symbols from internal
  /// src/ libraries, and those need to be in the summary.
  List<String> _findAllLibraries(String packagePath) {
    final libDir = Directory(p.join(packagePath, 'lib'));
    if (!libDir.existsSync()) {
      return [];
    }

    final libraries = <String>[];

    // Find all .dart files recursively in lib/ (including lib/src/)
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        libraries.add(p.normalize(entity.path));
      }
    }

    return libraries;
  }

  /// Creates a summary bundle from already-resolved library elements.
  ///
  /// Uses [BundleWriter] to serialize each library's type information,
  /// then wraps the result with [PackageBundleBuilder] to create the
  /// final `.sum` binary format.
  Uint8List _createSummaryBundle(List<LibraryElement> libraries) {
    final bundleWriter = BundleWriter();
    final bundleBuilder = PackageBundleBuilder();

    for (final library in libraries) {
      bundleWriter.writeLibraryElement(library as LibraryElementImpl);

      // Register the library URI and its fragment (unit) URIs
      final libraryUri = library.uri.toString();
      final unitUris = library.fragments
          .map((fragment) => fragment.source.uri.toString())
          .toList();
      bundleBuilder.addLibrary(libraryUri, unitUris);
    }

    final writerResult = bundleWriter.finish();
    return bundleBuilder.finish(resolutionBytes: writerResult.resolutionBytes);
  }

  /// Analyzes a package and creates its summary bundle.
  ///
  /// Creates a temporary [AnalysisContextCollectionImpl] for the package,
  /// resolves every library under `lib/`, and serializes them using
  /// [_createSummaryBundle].
  ///
  /// The analyzer gets a `package_config.json` and an empty
  /// `analysis_options.yaml` of our own, in a temporary directory: the
  /// package directory (in the pub cache, shared by every process and isolate
  /// building summaries) is only read. The config maps the package to its
  /// `lib/`, so the bundle records `package:` URIs, never `file:` ones.
  ///
  /// If [librarySummaryPaths] is provided, the analyzer loads those summaries
  /// to resolve cross-package type references. When [sdkSummaryPath] is
  /// non-null it is passed to the analysis context, so `dart:` libraries
  /// resolve from the cached SDK summary (a summary-based SDK) and the on-disk
  /// SDK is not read — see the `SummaryDataStore` note on the context
  /// construction below for the condition that makes this reliable. When
  /// [sdkSummaryPath] is null the analyzer falls back to resolving the SDK
  /// from disk.
  ///
  /// Throws an [IncompleteSummaryException] instead of returning a bundle
  /// that is not whole: a `lib/` file that is neither a resolved library nor
  /// a part, a library missing from the written bundle, or a `package:`
  /// import or export of the package itself or of one of its
  /// [declaredDependencies] that did not resolve (its summary was missing
  /// while linking). An unresolved `package:` URI of a package it does not
  /// declare is the package's own defect, not the cache's: it is reported on
  /// stderr and the bundle is kept.
  Future<Uint8List> _analyzeAndCreateBundle(
    String packagePath,
    PackageDependency dependency,
    List<String> libraryFiles, {
    required Set<String> declaredDependencies,
    String? sdkSummaryPath,
    List<String>? librarySummaryPaths,
  }) async {
    final packageName = dependency.name;
    AnalysisContextCollectionImpl? collection;
    // The package's own analysis_options.yaml is about linting it: its
    // `analyzer: exclude:` (televerse its `*.g.dart` parts, tom_d4rt_dcli its
    // `*.b.dart` bridge libraries) would leave those files without an
    // analysis context — a "Failed to analyze" warning each, and an excluded
    // library missing from the summary. An empty options file of our own
    // keeps every file in.
    final configDir = Directory.systemTemp.createTempSync('tom_summary_');
    final optionsFile = File(p.join(configDir.path, 'analysis_options.yaml'))
      ..writeAsStringSync('');
    final packageConfigFile = File(
      p.join(configDir.path, 'package_config.json'),
    );
    final absolutePackagePath = p.normalize(p.absolute(packagePath));

    try {
      final languageVersion = _getLanguageVersion(packagePath);
      packageConfigFile.writeAsStringSync(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {
              'name': packageName,
              'rootUri': p
                  .toUri('$absolutePackagePath${p.separator}')
                  .toString(),
              'packageUri': 'lib/',
              'languageVersion': languageVersion,
            },
          ],
        }),
      );

      // Create analysis context for the package.
      // IMPORTANT: When sdkSummaryPath is provided, librarySummaryPaths MUST
      // also be non-null (even if empty) because the analyzer only creates
      // SummaryDataStore when librarySummaryPaths != null, and the SDK bundle
      // is only registered into that store via `summaryData?.addBundle(...)`.
      // Without a SummaryDataStore, dart:core is not found.
      final useSummaries =
          sdkSummaryPath != null ||
          (librarySummaryPaths != null && librarySummaryPaths.isNotEmpty);
      collection = AnalysisContextCollectionImpl(
        includedPaths: [absolutePackagePath],
        optionsFile: optionsFile.path,
        packageConfigFile: packageConfigFile.path,
        sdkSummaryPath: useSummaries ? sdkSummaryPath : null,
        librarySummaryPaths: useSummaries
            ? (librarySummaryPaths ?? const [])
            : null,
      );

      final resolvedLibraries = <LibraryElement>[];
      final expectedUris = <String>[];
      final problems = <String>[];
      final libDir = p.join(absolutePackagePath, 'lib');

      for (final filePath in libraryFiles) {
        final uri =
            'package:$packageName/'
            '${p.posix.joinAll(p.split(p.relative(filePath, from: libDir)))}';
        try {
          final context = collection.contextFor(filePath);
          final result = await context.currentSession.getResolvedLibrary(
            filePath,
          );
          if (result is NotLibraryButPartResult) continue;
          expectedUris.add(uri);
          if (result is! ResolvedLibraryResult) {
            problems.add('library $uri did not resolve ($result)');
            continue;
          }
          final libraryElement = result.element;
          // BundleWriter requires LibraryElementImpl
          if (libraryElement is! LibraryElementImpl) {
            problems.add('library $uri has no element the writer takes');
            continue;
          }
          resolvedLibraries.add(libraryElement);
          problems.addAll(
            _unresolvedPackageDirectives(
              libraryElement,
              packageName: packageName,
              declared: declaredDependencies,
            ),
          );
        } catch (e) {
          expectedUris.add(uri);
          problems.add('library $uri failed to analyze: $e');
        }
      }

      if (resolvedLibraries.isEmpty && problems.isEmpty) {
        problems.add('no library of lib/ resolved');
      }
      if (problems.isNotEmpty) {
        throw IncompleteSummaryException(
          packageName,
          dependency.cacheVersion,
          problems,
        );
      }

      final bytes = _createSummaryBundle(resolvedLibraries);
      final written = summaryLibraryUris(bytes).toSet();
      final absent = [
        for (final uri in expectedUris)
          if (!written.contains(uri)) 'library $uri is not in the bundle',
      ];
      if (absent.isNotEmpty) {
        throw IncompleteSummaryException(
          packageName,
          dependency.cacheVersion,
          absent,
        );
      }
      return bytes;
    } finally {
      await collection?.dispose();
      try {
        configDir.deleteSync(recursive: true);
      } catch (_) {
        // A leftover temp folder is harmless.
      }
    }
  }

  /// The `package:` imports and exports of [library] (of package
  /// [packageName]) that did not resolve to a library, for the packages a
  /// missing summary can explain: [packageName] itself and its [declared]
  /// dependencies. Any other unresolved `package:` URI is written to stderr,
  /// naming the package, and not returned.
  List<String> _unresolvedPackageDirectives(
    LibraryElement library, {
    required String packageName,
    required Set<String> declared,
  }) {
    final problems = <String>[];
    for (final fragment in library.fragments) {
      final directives = <ElementDirective>[
        ...fragment.libraryImports,
        ...fragment.libraryExports,
      ];
      for (final directive in directives) {
        final uri = directive.uri;
        if (uri is DirectiveUriWithLibrary) continue;
        if (uri is! DirectiveUriWithRelativeUriString) continue;
        final target = uri.relativeUriString;
        if (!target.startsWith('package:')) continue;
        final targetPackage = target.substring(8).split('/').first;
        final message = '$target (imported by ${library.uri}) did not resolve';
        if (targetPackage == packageName || declared.contains(targetPackage)) {
          problems.add(message);
        } else {
          stderr.writeln(
            'Warning: $packageName: $message; $targetPackage is not among its '
            'dependencies',
          );
        }
      }
    }
    return problems;
  }

  /// Builds a topological generation order for package summaries.
  ///
  /// Reads each package's `pubspec.yaml` to discover its dependencies,
  /// then uses Kahn's algorithm to produce an order where a package's
  /// dependencies are always generated before the package itself.
  ///
  /// Packages with circular dependencies (rare but possible) are appended
  /// at the end after all acyclic packages.
  Future<List<PackageDependency>> _buildGenerationOrder(
    List<PackageDependency> deps, {
    Map<String, Set<String>>? directDependencyGraph,
  }) async {
    final nameToDepMap = <String, PackageDependency>{};
    for (final dep in deps) {
      nameToDepMap[dep.name] = dep;
    }

    // Build dependency graph: dependsOn[A] = {B, C} means A depends on B and C
    final dependsOn =
        directDependencyGraph ?? await buildDirectDependencyGraph(deps);
    // Reverse graph: dependedBy[B] = {A} means A depends on B
    final dependedBy = <String, Set<String>>{};
    for (final entry in dependsOn.entries) {
      for (final d in entry.value) {
        dependedBy.putIfAbsent(d, () => <String>{}).add(entry.key);
      }
    }

    // Kahn's algorithm: start with packages that have no deps in our set
    final inDegree = <String, int>{};
    for (final name in nameToDepMap.keys) {
      inDegree[name] = dependsOn[name]?.length ?? 0;
    }

    final queue = <String>[
      for (final entry in inDegree.entries)
        if (entry.value == 0) entry.key,
    ]..sort(); // Sorted for deterministic output

    final sorted = <String>[];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      sorted.add(current);

      for (final dependent in (dependedBy[current] ?? <String>{})) {
        inDegree[dependent] = inDegree[dependent]! - 1;
        if (inDegree[dependent] == 0) {
          // Insert in sorted position for determinism
          final insertIdx = queue.indexWhere((s) => s.compareTo(dependent) > 0);
          if (insertIdx < 0) {
            queue.add(dependent);
          } else {
            queue.insert(insertIdx, dependent);
          }
        }
      }
    }

    // Append any remaining packages (circular deps) at end
    for (final name in nameToDepMap.keys) {
      if (!sorted.contains(name)) {
        sorted.add(name);
      }
    }

    return sorted.map((name) => nameToDepMap[name]!).toList();
  }

  /// Reads dependency names from a package's `pubspec.yaml`.
  ///
  /// Returns dependency names from the `dependencies` section only
  /// (not `dev_dependencies`).
  List<String> _readPackageDependencies(String packagePath) {
    final pubspecFile = File(p.join(packagePath, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) return [];

    try {
      final content = pubspecFile.readAsStringSync();
      final yaml = loadYaml(content) as YamlMap?;
      if (yaml == null) return [];

      final deps = <String>[];
      final dependencies = yaml['dependencies'] as YamlMap?;
      if (dependencies != null) {
        deps.addAll(dependencies.keys.cast<String>());
      }
      return deps;
    } catch (_) {
      return [];
    }
  }

  /// Extracts the language version from pubspec.yaml environment constraint.
  /// Returns a default version if not found.
  String _getLanguageVersion(String packagePath) {
    final pubspecFile = File(p.join(packagePath, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) {
      return '2.12'; // Default to null-safety era
    }

    final content = pubspecFile.readAsStringSync();

    // Look for environment.sdk constraint like "sdk: ^3.0.0" or "sdk: '>=3.0.0 <4.0.0'"
    final sdkMatch = RegExp(
      r'''sdk:\s*['"]?[>=^]*(\d+\.\d+)''',
      multiLine: true,
    ).firstMatch(content);
    if (sdkMatch != null) {
      return sdkMatch.group(1)!;
    }

    return '2.12'; // Default
  }
}
