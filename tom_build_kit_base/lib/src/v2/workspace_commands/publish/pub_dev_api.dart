/// What `:publish` asks pub.dev, live (no day cache: a release reads the
/// state of the minute): a package's versions with their publish times, the
/// packages that depend on one, an archive.
library;

import 'dart:convert';
import 'dart:io';

/// pub.dev cannot be read.
class PubDevApiUnavailable implements Exception {
  PubDevApiUnavailable(this.reason);
  final String reason;
  @override
  String toString() => 'pub.dev cannot be read: $reason';
}

/// One published version.
class PublishedVersion {
  const PublishedVersion({
    required this.version,
    this.published,
    this.retracted = false,
    this.pubspec = const {},
  });

  final String version;

  /// When it was uploaded; null when pub.dev does not say.
  final DateTime? published;
  final bool retracted;

  /// Its pubspec as pub.dev serves it.
  final Map<String, Object?> pubspec;

  /// Whether its pubspec depends on Flutter.
  bool get flutter {
    final deps = pubspec['dependencies'];
    return deps is Map && deps.containsKey('flutter');
  }
}

/// A package on pub.dev: its versions, oldest first.
class PublishedPackage {
  const PublishedPackage(this.name, this.versions, {this.latest});
  final String name;
  final List<PublishedVersion> versions;

  /// The version pub.dev calls latest.
  final PublishedVersion? latest;

  /// Whether [version] is on pub.dev.
  bool has(String version) => versions.any((v) => v.version == version);

  /// Reads the package API's JSON.
  static PublishedPackage fromJson(String name, Map<String, Object?> json) {
    PublishedVersion read(Object? v) {
      final m = v is Map ? v : const <Object?, Object?>{};
      final pubspec = m['pubspec'];
      return PublishedVersion(
        version: '${m['version']}',
        published: DateTime.tryParse('${m['published'] ?? ''}'),
        retracted: m['retracted'] == true,
        pubspec: pubspec is Map ? pubspec.cast<String, Object?>() : const {},
      );
    }

    final versions = [
      for (final v in (json['versions'] as List?) ?? []) read(v),
    ];
    return PublishedPackage(
      name,
      versions,
      latest: json['latest'] == null ? null : read(json['latest']),
    );
  }
}

/// pub.dev as `:publish` reads it; tests hand a fake.
abstract class PubDevApi {
  /// The package [name]; null when pub.dev does not have it. Throws
  /// [PubDevApiUnavailable].
  Future<PublishedPackage?> package(String name);

  /// Every package depending on [name], directly or transitively (pub.dev's
  /// `dependency*:` search), [name] left out, sorted.
  Future<List<String>> dependents(String name);

  /// The archive of [name] [version]; null when pub.dev does not have it.
  Future<List<int>?> archive(String name, String version);
}

/// pub.dev over HTTP, with the `Accept` header pub itself sends: the answer
/// pub reads updates later than the plain one, and a dependency published a
/// moment ago must be listed in the answer pub resolves with.
class HttpPubDevApi implements PubDevApi {
  HttpPubDevApi({
    this.host = 'https://pub.dev',
    this.timeout = const Duration(seconds: 60),
  });

  final String host;
  final Duration timeout;

  Future<(int, List<int>)> _get(String url) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
      req.headers.set('Accept', 'application/vnd.pub.v2+json');
      final res = await req.close().timeout(timeout);
      final bytes = <int>[];
      await for (final chunk in res.timeout(timeout)) {
        bytes.addAll(chunk);
      }
      return (res.statusCode, bytes);
    } on Object catch (e) {
      throw PubDevApiUnavailable('$e');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>?> _json(String url) async {
    final (status, bytes) = await _get(url);
    if (status == 404) return null;
    if (status != 200) throw PubDevApiUnavailable('HTTP $status for $url');
    try {
      return (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
    } on Object catch (e) {
      throw PubDevApiUnavailable('$url: $e');
    }
  }

  @override
  Future<PublishedPackage?> package(String name) async {
    final json = await _json('$host/api/packages/$name');
    return json == null ? null : PublishedPackage.fromJson(name, json);
  }

  @override
  Future<List<String>> dependents(String name) async {
    final found = <String>{};
    String? url =
        '$host/api/search?q=${Uri.encodeQueryComponent('dependency*:$name')}';
    while (url != null) {
      final page = await _json(url);
      if (page == null) break;
      for (final pkg in (page['packages'] as List?) ?? const []) {
        if (pkg is Map && pkg['package'] is String) {
          found.add(pkg['package'] as String);
        }
      }
      url = page['next'] as String?;
    }
    found.remove(name);
    return found.toList()..sort();
  }

  @override
  Future<List<int>?> archive(String name, String version) async {
    final (status, bytes) = await _get(
      '$host/api/archives/$name-$version.tar.gz',
    );
    if (status == 404) return null;
    if (status != 200) throw PubDevApiUnavailable('HTTP $status (archive)');
    return bytes;
  }
}
