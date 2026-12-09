// Copyright (c) 2024-2026. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:io';

import 'dependency_resolver.dart';
import 'package_dependency.dart';
import 'pub_resolution_root.dart';
import 'summary_cache_manager.dart';
import 'summary_generator.dart';

/// Result of a summary-cache stage execution.
///
/// The two paths are meant to be passed directly to
/// `AnalysisContextCollectionImpl(..., sdkSummaryPath:
/// sdkSummaryPath, librarySummaryPaths: summaryPaths ?? const [])`.
class SummaryCacheResult {
  /// Paths of cached package summaries (one `.sum` per cached package).
  ///
  /// `null` means no package summaries are available. An empty list is
  /// never returned — callers receive either a non-empty list or `null`.
  final List<String>? summaryPaths;

  /// Path of the cached Dart-SDK summary (possibly including
  /// `dart:ui` via the Flutter embedder). `null` when no SDK summary
  /// could be generated or found.
  final String? sdkSummaryPath;

  const SummaryCacheResult({this.summaryPaths, this.sdkSummaryPath});

  /// Whether this result carries any usable summary at all.
  bool get isEmpty => summaryPaths == null && sdkSummaryPath == null;
}

/// Runs the summary-cache stage for a project.
///
/// Resolves dependencies from `pubspec.lock`, generates any missing SDK
/// and package summaries into the shared tool cache's `analyzer-cache/`
/// sub-directory (resolved by [ToolCacheLocator] from [projectRoot]), and
/// returns the paths that should be passed to the analyzer so it can
/// skip re-scanning stable dependencies.
///
/// Behaviour matches the private `_runSummaryCacheStage` previously
/// embedded in the reflection-generator CLI runner:
///
/// * When [rebuildCache] is `true` the cache directory is cleared
///   first.
/// * When [showCacheStatus] is `true` the current cache contents are
///   printed to stdout and `null` is returned (so the caller can exit
///   without triggering any heavy analysis).
/// * When [cacheOnlyPackages] is non-empty, only those packages are
///   considered — useful for targeted rebuilds.
/// * [log] defaults to `print`; pass a sink to redirect output.
/// * [cacheManager] overrides the default shared-cache manager — used by
///   tests to keep the cache hermetic (a fixed temp directory) instead of
///   writing into the workspace-resolved shared tool cache.
/// * When [cachePathDependencies] is `true` the path dependencies are
///   cached too, each keyed by the content of its sources
///   ([DependencyResolver.pathContentHash]): an edit to a path dependency
///   gives it — and every package depending on it — a new bundle name, so a
///   bundle of older sources is never read. Off by default: a consumer that
///   needs the source AST of its path dependencies must not get their
///   summaries instead.
///
/// A member of a Dart pub workspace is run as its workspace root
/// ([pubResolutionRoot]): the root's `pubspec.lock` resolves it, and the
/// shared cache is located from the root, so member and root load the same
/// summaries.
///
/// Returns `null` when no dependencies could be resolved or no
/// summaries are available. Otherwise returns a [SummaryCacheResult]
/// with whichever summaries exist on disk after the stage ran.
Future<SummaryCacheResult?> runSummaryCacheStage(
  String projectRoot, {
  bool verbose = false,
  bool rebuildCache = false,
  bool showCacheStatus = false,
  List<String> cacheOnlyPackages = const [],
  void Function(String message)? log,
  SummaryCacheManager? cacheManager,
  bool cachePathDependencies = false,
}) async {
  final out = log ?? print;
  final resolutionRoot = pubResolutionRoot(projectRoot);
  final cache = cacheManager ?? SummaryCacheManager(resolutionRoot);
  final depResolver = DependencyResolver(
    contentKeyedPaths: cachePathDependencies,
  );

  out('Resolving dependencies for summary caching...');
  List<PackageDependency> dependencies;
  try {
    dependencies = await depResolver.resolveVersionedDependencies(
      resolutionRoot,
    );
  } catch (e) {
    out('Warning: Could not resolve dependencies for summary caching: $e');
    return null;
  }

  var cacheable = dependencies.where((d) => d.isCacheable).toList();
  out(
    'Found ${dependencies.length} dependencies '
    '(${cacheable.length} cacheable).',
  );

  if (cacheOnlyPackages.isNotEmpty) {
    cacheable = cacheable
        .where((d) => cacheOnlyPackages.contains(d.name))
        .toList();
    if (verbose) {
      out(
        'Filtering to ${cacheable.length} packages: '
        '${cacheOnlyPackages.join(', ')}',
      );
    }
  }

  final generator = SummaryGenerator(
    cacheManager: cache,
    dependencyResolver: depResolver,
  );

  if (showCacheStatus) {
    await _printCacheStatus(cache, generator, cacheable, out);
    return null;
  }

  if (cacheable.isEmpty) {
    out('No cacheable dependencies found.');
    return null;
  }

  if (rebuildCache) {
    out('Clearing summary cache...');
    await cache.clearCache();
  }

  // SDK summary first — package summaries resolve `dart:core` and
  // (when Flutter is on the path) `dart:ui` from it.
  await generator.generateSdkSummary();

  final sdkSummaryPath = cache.getSdkSummaryPath();
  final hasSdkSummary = await File(sdkSummaryPath).exists();

  // Dependency-closure fingerprints. A package's bundle is linked against its
  // dependency closure, and the same `name@version` resolves different
  // closures in different projects, so the fingerprint of the closure is part
  // of the bundle's file name (SummaryCacheManager.getCachePath): a run only
  // ever reads bundles of its own closures and never deletes one. Keyed by
  // `name@version` alone, a run deleted the bundles another project's run had
  // linked against another closure — while that run was linking against them
  // (tom_forge later22: PathNotFoundException, then lost types). A bundle no
  // run uses any more is swept by age (`analyzer_cache_gc clean`).
  //
  // The cacheable direct-dependency graph is built once and serves both the
  // fingerprints and the generation order.
  final directDeps = await generator.buildDirectDependencyGraph(cacheable);
  final fingerprints = await generator.computeDependencyFingerprints(
    cacheable,
    directDependencyGraph: directDeps,
  );

  final missing = await cache.findMissingSummaries(
    cacheable,
    fingerprints: fingerprints,
  );

  if (missing.isNotEmpty) {
    out('Generating ${missing.length} missing summaries...');

    // Pass ALL cacheable deps so the topological sort sees the complete
    // dependency graph. Already-cached deps are skipped internally but
    // their paths are made available to subsequent generations.
    final result = await generator.generateMissingSummaries(
      cacheable,
      sdkSummaryPath: hasSdkSummary ? sdkSummaryPath : null,
      directDependencyGraph: directDeps,
      fingerprints: fingerprints,
      onProgress: (pkg, current, total) {
        out('  Generating summary ($current/$total): $pkg');
      },
    );

    if (result.generated > 0) {
      out('Generated ${result.generated} summaries.');
    }
    if (result.failed > 0) {
      // Always named: a package left out of the cache is analysed from
      // source, and one whose bundle would have been incomplete
      // ([IncompleteSummaryException]) is how a consumer loses types without
      // a word otherwise.
      out('Warning: failed to generate ${result.failed} summaries:');
      for (final entry in result.errors.entries) {
        out('  ${entry.key}: ${entry.value}');
      }
    }
  } else {
    out('All ${cacheable.length} summaries are cached.');
  }

  // Load the bundles of this run's closures; a package without one is
  // analysed from source by the caller. Each is marked used, which keeps it
  // from the age sweep.
  final summaryPaths = <String>[];
  for (final dep in cacheable) {
    final fingerprint = fingerprints[dep.name] ?? '';
    if (await cache.hasSummary(
      dep.name,
      dep.cacheVersion,
      fingerprint: fingerprint,
    )) {
      final cachePath = cache.getCachePath(
        dep.name,
        dep.cacheVersion,
        fingerprint: fingerprint,
      );
      await cache.markUsed(cachePath);
      summaryPaths.add(cachePath);
      if (verbose) {
        // Per-summary trace so a run can be audited for actual cache use.
        out('  using ${dep.name}@${dep.cacheVersion} from cache at $cachePath');
      }
    }
  }
  if (hasSdkSummary) await cache.markUsed(sdkSummaryPath);

  if (summaryPaths.isEmpty && !hasSdkSummary) {
    return null;
  }

  if (hasSdkSummary && verbose) {
    out('  using SDK summary from cache at $sdkSummaryPath');
  }

  out('Loading ${summaryPaths.length} cached summaries.');

  return SummaryCacheResult(
    summaryPaths: summaryPaths.isEmpty ? null : summaryPaths,
    sdkSummaryPath: hasSdkSummary ? sdkSummaryPath : null,
  );
}

Future<void> _printCacheStatus(
  SummaryCacheManager cacheManager,
  SummaryGenerator generator,
  List<PackageDependency> cacheable,
  void Function(String) out,
) async {
  final fingerprints = await generator.computeDependencyFingerprints(cacheable);
  final stats = await cacheManager.getStats();
  out('Summary Cache Status:');
  out('  Cache directory: ${cacheManager.cacheDirectory}');
  out(
    '  Total cached: ${stats.summaryCount} files '
    '(${_formatBytes(stats.totalSizeBytes)})',
  );
  out('  Dart SDK version: ${cacheManager.dartSdkVersion}');
  out('');

  var cached = 0;
  var missing = 0;

  for (final dep in cacheable) {
    final hasSummary = await cacheManager.hasSummary(
      dep.name,
      dep.cacheVersion,
      fingerprint: fingerprints[dep.name] ?? '',
    );
    final status = hasSummary ? 'CACHED' : 'MISSING';
    if (hasSummary) {
      cached++;
    } else {
      missing++;
    }
    out('  [$status] ${dep.name}@${dep.cacheVersion} (${dep.source})');
  }

  out('');
  out(
    '  Summary: $cached cached, $missing missing, '
    '${cacheable.length} total cacheable',
  );
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
