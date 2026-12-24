// Copyright (c) 2024. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package_dependency.dart';
import 'pub_resolution_root.dart';

/// Resolves project dependencies with their versions from pubspec.lock.
///
/// This class parses the pubspec.lock file to extract all dependencies
/// with their exact resolved versions, which is needed for summary caching.
///
/// ## Usage
///
/// ```dart
/// final resolver = DependencyResolver();
///
/// // Resolve all dependencies
/// final deps = await resolver.resolveVersionedDependencies('/path/to/project');
///
/// // Filter to only cacheable dependencies
/// final cacheable = deps.where((d) => d.isCacheable).toList();
/// ```
class DependencyResolver {
  /// Creates a resolver.
  ///
  /// With [contentKeyedPaths], every path dependency is keyed by the content
  /// of its sources ([pathContentHash], [PackageDependency.contentHash]),
  /// which makes it cacheable: its summary is named by that key, so a bundle
  /// built from other sources is never read. Without it (the default) path
  /// dependencies are analysed from source, as before.
  DependencyResolver({this.contentKeyedPaths = false});

  /// Whether path dependencies are keyed by content and so cacheable.
  final bool contentKeyedPaths;

  /// Package roots as the project's `.dart_tool/package_config.json` records
  /// them, by package name. Filled by [resolveVersionedDependencies].
  ///
  /// SCF32. This is the authoritative answer to "where is package X": pub
  /// writes it for exactly that purpose, on every platform, whatever
  /// `PUB_CACHE` or hosted URL is in play. The guess in
  /// [getHostedPackagePath], `$HOME/.pub-cache`, is wrong on Windows, where
  /// the pub cache lives under `%LOCALAPPDATA%\Pub\Cache`: there every hosted
  /// package would resolve to nothing, so no hosted summary would be built,
  /// while the Flutter SDK packages still were — linked against a
  /// `vector_math` the analyzer could not see, with `Matrix4` recorded in the
  /// cached `flutter` summary as an invalid type.
  final Map<String, String> _packageRoots = {};

  /// The root recorded for [packageName] in the last project resolved, or null.
  String? packageRootFromConfig(String packageName) =>
      _packageRoots[packageName];

  /// Reads [projectRoot]'s `.dart_tool/package_config.json` into
  /// [_packageRoots]. A missing or unreadable file leaves the map empty and
  /// the lookups fall back to their guesses.
  void _loadPackageRoots(String projectRoot) {
    _packageRoots.clear();
    final config = File(
      p.join(projectRoot, '.dart_tool', 'package_config.json'),
    );
    if (!config.existsSync()) return;
    try {
      final json = jsonDecode(config.readAsStringSync());
      final packages = (json as Map<String, dynamic>)['packages'] as List?;
      if (packages == null) return;
      final base = Uri.file(p.normalize(p.absolute(config.path)));
      for (final entry in packages) {
        if (entry is! Map) continue;
        final name = entry['name'];
        final rootUri = entry['rootUri'];
        if (name is! String || rootUri is! String) continue;
        final root = base.resolve(rootUri);
        if (root.scheme != 'file') continue;
        _packageRoots[name] = p.normalize(root.toFilePath());
      }
    } on FormatException {
      _packageRoots.clear();
    } on FileSystemException {
      _packageRoots.clear();
    }
  }

  /// Gets the Dart SDK version.
  ///
  /// Extracts the version from `Platform.version` which has format:
  /// "3.8.0 (stable) (Wed Apr 3 13:28:12 2026 +0200) on "linux_x64""
  String getDartVersion() {
    final version = Platform.version;
    final match = RegExp(r'^(\d+\.\d+\.\d+)').firstMatch(version);
    return match?.group(1) ?? 'unknown';
  }

  /// Gets the Flutter SDK version.
  ///
  /// Runs `flutter --version --machine` and parses the JSON output.
  /// Returns null if Flutter is not available or the command fails.
  Future<String?> getFlutterVersion() async {
    try {
      final result = await Process.run(
        'flutter',
        ['--version', '--machine'],
        runInShell: true,
      );

      if (result.exitCode != 0) {
        return null;
      }

      // Parse JSON output
      final output = result.stdout as String;
      final versionMatch = RegExp(r'"frameworkVersion"\s*:\s*"([^"]+)"')
          .firstMatch(output);
      return versionMatch?.group(1);
    } catch (e) {
      return null;
    }
  }

  /// Parses pubspec.lock to get exact dependency versions.
  ///
  /// Returns a list of all dependencies including transitive ones.
  /// Each dependency includes:
  /// - name: Package name
  /// - version: Exact resolved version
  /// - source: 'hosted', 'sdk', 'path', or 'git'
  /// - path: For path dependencies, the resolved path
  ///
  /// A member of a Dart pub workspace is resolved through the workspace
  /// root's `pubspec.lock` and package config ([pubResolutionRoot]); its path
  /// dependencies are relative to that root.
  ///
  /// Throws [FileSystemException] if pubspec.lock doesn't exist.
  Future<List<PackageDependency>> resolveVersionedDependencies(
    String projectDir,
  ) async {
    final projectRoot = pubResolutionRoot(projectDir);
    final lockFile = File(p.join(projectRoot, 'pubspec.lock'));
    _loadPackageRoots(projectRoot);

    if (!await lockFile.exists()) {
      throw FileSystemException(
        'pubspec.lock not found. Run "dart pub get" first.',
        lockFile.path,
      );
    }

    final content = await lockFile.readAsString();
    final yaml = loadYaml(content) as YamlMap?;

    if (yaml == null) {
      return [];
    }

    final packages = yaml['packages'] as YamlMap?;
    if (packages == null) {
      return [];
    }

    final dependencies = <PackageDependency>[];
    final flutterVersion = await getFlutterVersion();

    for (final entry in packages.entries) {
      final name = entry.key as String;
      final data = entry.value as YamlMap;

      final dep = _parseDependency(
        name,
        data,
        projectRoot,
        flutterVersion: flutterVersion,
      );

      if (dep != null) {
        dependencies.add(dep);
      }
    }

    // Sort by name for consistent ordering
    dependencies.sort((a, b) => a.name.compareTo(b.name));

    return dependencies;
  }

  /// Parses a single dependency entry from pubspec.lock.
  PackageDependency? _parseDependency(
    String name,
    YamlMap data,
    String projectRoot, {
    String? flutterVersion,
  }) {
    final source = data['source'] as String?;
    final version = data['version'] as String?;
    final description = data['description'];

    if (source == null) {
      return null;
    }

    switch (source) {
      case 'hosted':
        return _parseHostedDependency(name, version, description);

      case 'sdk':
        return _parseSdkDependency(name, description, flutterVersion);

      case 'path':
        return _parsePathDependency(name, version, description, projectRoot);

      case 'git':
        return _parseGitDependency(name, version, description);

      default:
        // Unknown source type - skip
        return null;
    }
  }

  /// Parses a hosted (pub.dev) dependency.
  PackageDependency? _parseHostedDependency(
    String name,
    String? version,
    dynamic description,
  ) {
    if (version == null) return null;

    String? hostedUrl;
    if (description is YamlMap) {
      hostedUrl = description['url'] as String?;
    }

    return PackageDependency(
      name: name,
      version: version,
      source: 'hosted',
      hostedUrl: hostedUrl ?? 'https://pub.dev',
    );
  }

  /// Parses an SDK dependency (Flutter or Dart).
  PackageDependency? _parseSdkDependency(
    String name,
    dynamic description,
    String? flutterVersion,
  ) {
    String sdkName = 'flutter'; // Default to flutter SDK

    if (description is YamlMap) {
      sdkName = description['sdk'] as String? ?? 'flutter';
    } else if (description is String) {
      sdkName = description;
    }

    // SDK packages have version "0.0.0" in lock file - use actual SDK version
    final version = sdkName == 'flutter'
        ? (flutterVersion ?? '0.0.0')
        : Platform.version.split(' ').first;

    return PackageDependency(
      name: name,
      version: version,
      source: 'sdk',
      sdkName: sdkName,
    );
  }

  /// Parses a path dependency.
  PackageDependency? _parsePathDependency(
    String name,
    String? version,
    dynamic description,
    String projectRoot,
  ) {
    if (version == null) return null;

    String? path;
    if (description is YamlMap) {
      final relativePath = description['path'] as String?;
      final isRelative = description['relative'] as bool? ?? true;

      if (relativePath != null) {
        path = isRelative
            ? p.normalize(p.join(projectRoot, relativePath))
            : relativePath;
      }
    }

    // The root pub resolved the package to wins over the lock's description
    // (a pubspec_overrides.yaml can point elsewhere).
    path = packageRootFromConfig(name) ?? path;

    return PackageDependency(
      name: name,
      version: version,
      source: 'path',
      path: path,
      contentHash: contentKeyedPaths && path != null
          ? pathContentHash(path)
          : null,
    );
  }

  /// The content key of the package at [packageRoot]: the first 16 hex digits
  /// of a SHA-256 over its `pubspec.yaml` and every `.dart` file under its
  /// `lib/` — each file's path relative to the package root and its bytes, in
  /// sorted path order. Null when the directory has no `pubspec.yaml`.
  ///
  /// These are what a summary of the package is built from (its libraries
  /// and the language version and dependencies its pubspec declares); a
  /// change to any of them gives another key. Nothing else (tests, tools,
  /// timestamps) enters it, so an untouched package keeps its key.
  static String? pathContentHash(String packageRoot) {
    final pubspec = File(p.join(packageRoot, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return null;
    final files = <String>['pubspec.yaml'];
    final libDir = Directory(p.join(packageRoot, 'lib'));
    if (libDir.existsSync()) {
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          files.add(
            p.posix.joinAll(
              p.split(p.relative(entity.path, from: packageRoot)),
            ),
          );
        }
      }
    }
    files.sort();
    final output = _DigestSink();
    final input = sha256.startChunkedConversion(output);
    for (final relative in files) {
      final bytes = File(p.join(packageRoot, relative)).readAsBytesSync();
      // Path and length frame each file, so no two file sets hash alike by
      // moving bytes from one file into the next.
      input.add(utf8.encode('$relative\u0000${bytes.length}\u0000'));
      input.add(bytes);
    }
    input.close();
    return output.value.toString().substring(0, 16);
  }

  /// Parses a git dependency.
  PackageDependency? _parseGitDependency(
    String name,
    String? version,
    dynamic description,
  ) {
    // Git dependencies are versioned by commit hash, not semantic version
    // Use the version field if available, otherwise "git"
    return PackageDependency(
      name: name,
      version: version ?? 'git',
      source: 'git',
    );
  }

  /// Resolves and returns only cacheable dependencies.
  ///
  /// This is a convenience method that filters out path and git dependencies.
  Future<List<PackageDependency>> resolveCacheableDependencies(
    String projectRoot,
  ) async {
    final all = await resolveVersionedDependencies(projectRoot);
    return all.where((d) => d.isCacheable).toList();
  }

  /// Returns a DependencySet with dependencies grouped by cacheability.
  Future<DependencySet> resolveDependencySet(String projectRoot) async {
    final all = await resolveVersionedDependencies(projectRoot);
    return DependencySet.from(all);
  }

  /// Gets the package location for a hosted dependency.
  ///
  /// Returns the path in the pub cache where the package is installed.
  String? getHostedPackagePath(PackageDependency dependency) {
    if (dependency.source != 'hosted') return null;

    final fromConfig = _packageRoots[dependency.name];
    if (fromConfig != null) return fromConfig;

    // Standard pub cache location
    final pubCache = Platform.environment['PUB_CACHE'] ?? _defaultPubCache();

    // Hosted packages are in pub-cache/hosted/pub.dev/
    final hostDir = dependency.hostedUrl?.replaceAll('https://', '') ?? 'pub.dev';
    return p.join(
      pubCache,
      'hosted',
      hostDir,
      '${dependency.name}-${dependency.version}',
    );
  }

  /// Where pub keeps its cache when `PUB_CACHE` is unset — per platform, as
  /// pub itself decides it.
  static String _defaultPubCache() {
    final env = Platform.environment;
    if (Platform.isWindows) {
      return p.join(env['LOCALAPPDATA'] ?? '', 'Pub', 'Cache');
    }
    return p.join(env['HOME'] ?? '', '.pub-cache');
  }

  /// Gets the package location for an SDK dependency.
  ///
  /// Returns the path in the Flutter/Dart SDK where the package is located.
  Future<String?> getSdkPackagePath(PackageDependency dependency) async {
    if (dependency.source != 'sdk') return null;

    final fromConfig = _packageRoots[dependency.name];
    if (fromConfig != null) return fromConfig;

    if (dependency.sdkName == 'flutter') {
      final sdkPath = await getFlutterSdkPath();
      if (sdkPath == null) return null;

      // sky_engine and flutter_gpu are in bin/cache/pkg/, not packages/
      if (dependency.name == 'sky_engine' ||
          dependency.name == 'flutter_gpu') {
        final cachePath =
            p.join(sdkPath, 'bin', 'cache', 'pkg', dependency.name);
        if (await Directory(cachePath).exists()) {
          return cachePath;
        }
      }

      // Regular Flutter packages are in packages/
      final packagesPath = p.join(sdkPath, 'packages', dependency.name);
      if (await Directory(packagesPath).exists()) {
        return packagesPath;
      }
    }

    // Dart SDK packages - not typically cached
    return null;
  }

  /// Gets the Flutter SDK root path.
  ///
  /// Tries, in order:
  /// 1. the `FLUTTER_ROOT` environment variable;
  /// 2. the `flutter` command on `PATH` ([flutterSdkOnPath]).
  ///
  /// `PATH` is searched directly rather than through `which`, which Windows
  /// does not have: there the Flutter SDK went unfound, the SDK summary was
  /// built without the embedder, and every `dart:ui` type (`Offset`,
  /// `Locale`, `VoidCallback` ...) was missing to the code generators.
  Future<String?> getFlutterSdkPath() async {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot != null && flutterRoot.isNotEmpty) {
      if (await Directory(flutterRoot).exists()) return flutterRoot;
    }
    return flutterSdkOnPath(
      Platform.environment['PATH'],
      windows: Platform.isWindows,
    );
  }
}

/// The Flutter SDK whose `flutter` command is the first one on the search
/// path [pathVariable], or null when there is none.
///
/// [windows] selects the platform's rules: entries separated by `;` and the
/// command found as `flutter.bat` (what Flutter ships there), `flutter.exe`
/// or `flutter`; elsewhere entries separated by `:` and the command
/// `flutter`. A command that is a symbolic link is followed; the SDK is the
/// directory above its `bin/`.
String? flutterSdkOnPath(String? pathVariable, {required bool windows}) {
  if (pathVariable == null || pathVariable.isEmpty) return null;
  final names = windows
      ? const ['flutter.bat', 'flutter.exe', 'flutter']
      : const ['flutter'];
  for (final entry in pathVariable.split(windows ? ';' : ':')) {
    final dir = entry.trim().replaceAll('"', '');
    if (dir.isEmpty) continue;
    for (final name in names) {
      final command = File(p.join(dir, name));
      if (!command.existsSync()) continue;
      final resolved = command.resolveSymbolicLinksSync();
      final sdkPath = p.dirname(p.dirname(resolved));
      if (Directory(sdkPath).existsSync()) return sdkPath;
    }
  }
  return null;
}

/// Extension methods for working with dependency lists.
extension DependencyListExtensions on List<PackageDependency> {
  /// Finds a dependency by name.
  PackageDependency? findByName(String name) {
    for (final dep in this) {
      if (dep.name == name) return dep;
    }
    return null;
  }

  /// Returns only hosted dependencies.
  List<PackageDependency> get hosted =>
      where((d) => d.source == 'hosted').toList();

  /// Returns only SDK dependencies.
  List<PackageDependency> get sdk =>
      where((d) => d.source == 'sdk').toList();

  /// Returns only path dependencies.
  List<PackageDependency> get paths =>
      where((d) => d.source == 'path').toList();

  /// Returns only cacheable dependencies.
  List<PackageDependency> get cacheable =>
      where((d) => d.isCacheable).toList();
}

/// Receives the digest of a chunked hash ([DependencyResolver.pathContentHash]).
class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
