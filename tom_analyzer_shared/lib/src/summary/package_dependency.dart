// Copyright (c) 2024. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dependency_resolver.dart' show DependencyResolver;

/// Represents a resolved package dependency with version information.
///
/// This is used to track which packages can have their analyzer summaries
/// cached and reused across builds.
class PackageDependency {
  /// The package name (e.g., 'flutter', 'provider').
  final String name;

  /// The exact resolved version (e.g., '3.32.0', '6.1.2').
  final String version;

  /// The dependency source type.
  ///
  /// Common values:
  /// - 'hosted' - From pub.dev
  /// - 'sdk' - From Dart or Flutter SDK
  /// - 'git' - From a git repository
  /// - 'path' - Local path dependency
  final String source;

  /// For path dependencies, the absolute path to the package.
  final String? path;

  /// For hosted dependencies, the hosted URL (usually pub.dev).
  final String? hostedUrl;

  /// For SDK dependencies, the SDK name ('dart' or 'flutter').
  final String? sdkName;

  /// For a path dependency keyed by its content: the hash of its sources
  /// ([DependencyResolver.pathContentHash]); null otherwise.
  ///
  /// Set only when the resolver was asked to key path dependencies by
  /// content (`DependencyResolver(contentKeyedPaths: true)`); a path
  /// dependency without it is not cacheable.
  final String? contentHash;

  const PackageDependency({
    required this.name,
    required this.version,
    required this.source,
    this.path,
    this.hostedUrl,
    this.sdkName,
    this.contentHash,
  });

  /// Whether this dependency can have its summary cached.
  ///
  /// Hosted (pub.dev) and SDK packages are cacheable because their version
  /// names their content. A path dependency is cacheable only when it is
  /// keyed by its content ([contentHash]): its version can stay the same
  /// while its sources change. Git dependencies are never cached.
  bool get isCacheable =>
      source == 'hosted' ||
      source == 'sdk' ||
      (source == 'path' && contentHash != null);

  /// The version a cached bundle is named and fingerprinted by: [version],
  /// or `path+<content hash>` for a path dependency keyed by content.
  ///
  /// A changed source file gives a new [contentHash], so the bundle of the
  /// old sources is never read for the new ones; and as every dependent's
  /// closure fingerprint lists this version, their bundles follow too.
  String get cacheVersion =>
      contentHash == null ? version : 'path+$contentHash';

  /// The `{name}@{cacheVersion}` label of this dependency. A cached bundle's
  /// file name adds the hash of the closure it is linked against
  /// (SummaryCacheManager.getCachePath).
  String get cacheKey => '$name@$cacheVersion';

  @override
  String toString() => 'PackageDependency($name@$version, source: $source)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PackageDependency &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          version == other.version &&
          source == other.source &&
          contentHash == other.contentHash;

  @override
  int get hashCode => Object.hash(name, version, source, contentHash);
}

/// Groups dependencies by their cacheability status.
class DependencySet {
  /// Dependencies that can be cached (hosted, SDK, content-keyed path).
  final List<PackageDependency> cacheable;

  /// Dependencies that cannot be cached (git, path without a content key).
  final List<PackageDependency> uncacheable;

  const DependencySet({required this.cacheable, required this.uncacheable});

  /// All dependencies combined.
  List<PackageDependency> get all => [...cacheable, ...uncacheable];

  /// Creates a DependencySet from a list of dependencies.
  factory DependencySet.from(List<PackageDependency> dependencies) {
    final cacheable = <PackageDependency>[];
    final uncacheable = <PackageDependency>[];

    for (final dep in dependencies) {
      if (dep.isCacheable) {
        cacheable.add(dep);
      } else {
        uncacheable.add(dep);
      }
    }

    return DependencySet(cacheable: cacheable, uncacheable: uncacheable);
  }
}
