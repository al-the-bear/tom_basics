/// The verdict cache of `buildkit :check` (part Runner, DP-part-runner-1):
/// every verdict, failing ones with their findings, keyed by everything the
/// verdict depends on. There is no invalidation: a changed input is a
/// different key.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'rule.dart';

/// The folder of the cache below the workspace folder (ignored by git).
const verdictCacheFolder = '.dart_tool/buildkit/check-cache';

/// The most entries the cache keeps; the oldest are pruned past it.
const verdictCacheLimit = 5000;

/// A cached verdict: the rule's findings on its scope (before exceptions,
/// which are applied on every run).
class CachedVerdict {
  const CachedVerdict(
    this.findings, {
    this.error,
    this.timedOut = false,
    this.cannotRun = false,
  });

  final List<RuleFinding> findings;

  /// The rule threw: its message (an error verdict is cached too, the same
  /// inputs give the same error).
  final String? error;

  /// The item was stopped at its timeout ([error] says when); never cached.
  final bool timedOut;

  /// The rule could not judge its scope ([RuleCannotRun]; [error] says
  /// why): reported `skip`, `cannot-run`; never cached.
  final bool cannotRun;

  Map<String, Object?> toJson() => {
    'findings': [for (final f in findings) f.toJson()],
    'error': ?error,
  };

  static CachedVerdict fromJson(Map<String, Object?> json) => CachedVerdict([
    for (final f in (json['findings'] as List<Object?>?) ?? const [])
      if (f is Map) RuleFinding.fromJson(f.cast<String, Object?>()),
  ], error: json['error'] as String?);
}

/// The cache key of an item: the SHA-256 of [parts] as canonical JSON.
String verdictKey(Map<String, Object?> parts) =>
    sha256.convert(utf8.encode(_canonical(parts))).toString();

String _canonical(Object? value) => switch (value) {
  final Map<Object?, Object?> m =>
    '{${(m.keys.map((k) => '$k').toList()..sort()).map((k) => '${jsonEncode(k)}:${_canonical(m[k])}').join(',')}}',
  final List<Object?> l => '[${l.map(_canonical).join(',')}]',
  _ => jsonEncode(value),
};

/// The verdicts of one workspace folder.
class VerdictCache {
  VerdictCache(this.folder, {this.limit = verdictCacheLimit});

  /// The cache folder, absolute.
  final String folder;
  final int limit;

  int hits = 0;
  int misses = 0;

  /// The verdict stored under [key], or null.
  CachedVerdict? read(String key) {
    final f = File(p.join(folder, '$key.json'));
    if (!f.existsSync()) {
      misses++;
      return null;
    }
    try {
      final v = CachedVerdict.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
      );
      hits++;
      return v;
    } on Object {
      misses++;
      return null;
    }
  }

  /// Stores [verdict] under [key], atomically.
  void write(String key, CachedVerdict verdict) {
    final dir = Directory(folder)..createSync(recursive: true);
    final f = File(p.join(dir.path, '$key.json'));
    final tmp = File('${f.path}.$pid.tmp')
      ..writeAsStringSync(jsonEncode(verdict.toJson()));
    tmp.renameSync(f.path);
  }

  /// Removes the oldest entries past [limit].
  void prune() {
    final dir = Directory(folder);
    if (!dir.existsSync()) return;
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    if (files.length <= limit) return;
    files.sort(
      (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
    );
    for (final f in files.take(files.length - limit)) {
      try {
        f.deleteSync();
      } on FileSystemException {
        continue;
      }
    }
  }
}
