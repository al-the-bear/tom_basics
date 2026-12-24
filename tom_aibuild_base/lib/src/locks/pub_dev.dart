/// What pub.dev publishes of a package: its versions and each version's
/// dependency constraints (DP-part-rules-4: a lock is stale against pub.dev,
/// read once per run and cached for the day, the same on every host).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'pub_lock.dart';

/// One published version of a package.
class PubVersion {
  const PubVersion(
    this.version, {
    this.dependencies = const {},
    this.retracted = false,
  });

  final String version;

  /// The version constraints of its `dependencies` (hosted ones only).
  final Map<String, String> dependencies;

  /// Withdrawn by its publisher: pub never selects it.
  final bool retracted;

  Map<String, Object?> toJson() => {
    'version': version,
    if (dependencies.isNotEmpty) 'dependencies': dependencies,
    if (retracted) 'retracted': true,
  };

  static PubVersion fromJson(Map<Object?, Object?> json) => PubVersion(
    '${json['version']}',
    dependencies: {
      for (final e in ((json['dependencies'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    },
    retracted: json['retracted'] == true,
  );
}

/// A package as pub.dev publishes it: its versions, oldest first.
class PubPackage {
  PubPackage(this.name, List<PubVersion> versions)
    : versions = [...versions]
        ..sort((a, b) => comparePubVersions(a.version, b.version));

  final String name;
  final List<PubVersion> versions;

  /// The version [version], or null when it is not published.
  PubVersion? version(String version) {
    for (final v in versions) {
      if (v.version == version) return v;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'versions': [for (final v in versions) v.toJson()],
  };

  static PubPackage fromJson(Map<Object?, Object?> json) =>
      PubPackage('${json['name']}', [
        for (final v in (json['versions'] as List?) ?? const [])
          if (v is Map) PubVersion.fromJson(v),
      ]);

  /// From pub.dev's API answer (`/api/packages/<name>`).
  static PubPackage fromApi(String name, Map<Object?, Object?> json) =>
      PubPackage(name, [
        for (final v in (json['versions'] as List?) ?? const [])
          if (v is Map)
            PubVersion(
              '${v['version']}',
              dependencies: {
                for (final e
                    in (((v['pubspec'] as Map?)?['dependencies'] as Map?) ??
                            const {})
                        .entries)
                  '${e.key}': ?constraintOf(e.value),
              },
              retracted: v['retracted'] == true,
            ),
      ]);
}

/// pub.dev cannot be read (offline, an error answer): a rule that needs it
/// cannot run.
class PubDevUnavailable implements Exception {
  const PubDevUnavailable(this.reason);
  final String reason;
  @override
  String toString() => 'pub.dev cannot be read: $reason';
}

/// Where the published versions come from.
abstract class PubDevIndex {
  /// The package [name] as published; null when pub.dev has no such
  /// package (never published). Throws [PubDevUnavailable].
  Future<PubPackage?> package(String name);
}

/// A fixed set of packages (tests, a recorded index); a name it does not
/// hold is unpublished.
class MapPubDevIndex implements PubDevIndex {
  MapPubDevIndex(Iterable<PubPackage> packages)
    : _packages = {for (final pkg in packages) pkg.name: pkg};

  /// A JSON file `{"packages": [<PubPackage>...]}`; throws
  /// [PubDevUnavailable] when it is missing (an offline run, for tests).
  factory MapPubDevIndex.fromFile(String path) {
    final f = File(path);
    if (!f.existsSync()) {
      throw PubDevUnavailable('no index file at $path');
    }
    final json = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
    return MapPubDevIndex([
      for (final pkg in (json['packages'] as List?) ?? const [])
        if (pkg is Map) PubPackage.fromJson(pkg),
    ]);
  }

  final Map<String, PubPackage> _packages;

  @override
  Future<PubPackage?> package(String name) async => _packages[name];
}

/// pub.dev's API, each package read once per process and kept for the day
/// in [cacheFolder] (`<name>.json` with the date it was read): a second run
/// on the same day reads nothing. Offline, a package not read today throws
/// [PubDevUnavailable].
class HttpPubDevIndex implements PubDevIndex {
  HttpPubDevIndex({
    String? cacheFolder,
    this.host = 'https://pub.dev',
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : cacheFolder = cacheFolder ?? defaultPubDevCacheFolder(),
       _clock = clock ?? DateTime.now;

  /// The day cache; null keeps nothing between runs.
  final String? cacheFolder;
  final String host;
  final Duration timeout;
  final DateTime Function() _clock;

  /// One answer per package per process (the run's "read once").
  static final Map<String, Future<PubPackage?>> _read = {};

  /// The first failure per host in this process: once offline, the rest of
  /// the run does not wait for every package's timeout.
  static final Map<String, PubDevUnavailable> _offline = {};

  @override
  Future<PubPackage?> package(String name) =>
      _read.putIfAbsent('$host|$name', () => _load(name));

  String get _today {
    final d = _clock();
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  File? _cacheFile(String name) =>
      cacheFolder == null ? null : File(p.join(cacheFolder!, '$name.json'));

  Future<PubPackage?> _load(String name) async {
    final file = _cacheFile(name);
    if (file != null && file.existsSync()) {
      try {
        final json =
            jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        if (json['day'] == _today) {
          final pkg = json['package'];
          return pkg is Map ? PubPackage.fromJson(pkg) : null;
        }
      } on Object {
        // An unreadable entry is read again from pub.dev.
      }
    }
    final pkg = await _fetch(name);
    if (file != null) {
      try {
        file.parent.createSync(recursive: true);
        final tmp = File('${file.path}.$pid.tmp')
          ..writeAsStringSync(
            jsonEncode({'day': _today, 'package': pkg?.toJson()}),
          );
        tmp.renameSync(file.path);
      } on FileSystemException {
        // The day cache is an optimisation: a read-only home still runs.
      }
    }
    return pkg;
  }

  Future<PubPackage?> _fetch(String name) async {
    if (_offline[host] case final known?) throw known;
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client
          .getUrl(Uri.parse('$host/api/packages/$name'))
          .timeout(timeout);
      request.headers.set('accept', 'application/vnd.pub.v2+json');
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode == 404) return null;
      if (response.statusCode != 200) {
        throw PubDevUnavailable('HTTP ${response.statusCode} for $name');
      }
      return PubPackage.fromApi(name, jsonDecode(body) as Map<String, Object?>);
    } on PubDevUnavailable {
      rethrow;
    } on Object catch (e) {
      throw _offline[host] = PubDevUnavailable('$e');
    } finally {
      client.close(force: true);
    }
  }
}

/// The day cache of pub.dev's answers: `~/.tom/cache/pub_dev/` (host-wide:
/// pub.dev answers the same in every workspace).
String? defaultPubDevCacheFolder() {
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  return home == null ? null : p.join(home, '.tom', 'cache', 'pub_dev');
}
