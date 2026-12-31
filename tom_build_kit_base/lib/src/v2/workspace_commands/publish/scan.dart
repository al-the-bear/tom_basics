/// `:publish --scan`: whether each selected package is on pub.dev as it is
/// here.
///
/// - `NOT-ON-PUB`: the name is not on pub.dev;
/// - `AHEAD`: the local version is not on pub.dev (a release is prepared);
/// - `DRIFT`: the local version is on pub.dev, and `lib/` or `bin/`
///   (generated `*.reflection.dart` and `*.g.dart` left out) or the
///   dependency names differ from its archive: unreleased changes;
/// - `SAME`: the local version is what pub.dev has;
/// - `INTERNAL`: `publish_to: none`.
///
/// It reads the working tree: another session's uncommitted edits count as
/// drift.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'pub_dev_api.dart';
import 'scratch.dart';

/// One package's state against pub.dev.
class ScanResult {
  const ScanResult(this.state, this.name, this.version, {this.detail = ''});

  /// `NOT-ON-PUB`, `AHEAD`, `DRIFT`, `SAME`, `INTERNAL` or `ERROR`.
  final String state;
  final String name;
  final String version;
  final String detail;
}

/// The digests of the files under `lib/` and `bin/` of [base] (relative
/// paths with `/`), generated files left out.
Map<String, String> sourceDigests(String base) {
  final out = <String, String>{};
  for (final sub in ['lib', 'bin']) {
    final dir = Directory(p.join(base, sub));
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      final name = p.basename(f.path);
      if (name.endsWith('.reflection.dart') || name.endsWith('.g.dart')) {
        continue;
      }
      out[p.relative(f.path, from: base).replaceAll(r'\', '/')] = sha1
          .convert(f.readAsBytesSync())
          .toString();
    }
  }
  return out;
}

/// Extracts [archive] (a `.tar.gz` as bytes) into [dir] with the system
/// `tar`; throws [ProcessException] when it fails.
Future<void> extractArchive(List<int> archive, String dir) async {
  final d = Directory(dir);
  if (d.existsSync()) d.deleteSync(recursive: true);
  d.createSync(recursive: true);
  final file = File(p.join(dir, '.archive.tar.gz'))..writeAsBytesSync(archive);
  final r = await Process.run('tar', [
    '-xzf',
    file.path,
    '-C',
    dir,
  ], runInShell: Platform.isWindows);
  file.deleteSync();
  if (r.exitCode != 0) {
    throw ProcessException('tar', ['-xzf'], '${r.stderr}', r.exitCode);
  }
}

Set<String> _depNames(String pubspec) {
  final y = loadYaml(pubspec);
  final deps = y is YamlMap ? y['dependencies'] : null;
  return deps is YamlMap ? {for (final k in deps.keys) '$k'} : {};
}

/// The state of the package in [dir]; its published archive goes to
/// [scratch] (`<scratch>/<name>-<version>`, reused when there; the folders of
/// its other versions are removed).
Future<ScanResult> scanPackage(
  String dir,
  PubDevApi api, {
  required String scratch,
}) async {
  final text = File(p.join(dir, 'pubspec.yaml')).readAsStringSync();
  final y = loadYaml(text) as YamlMap;
  final name = '${y['name']}';
  final version = '${y['version']}';
  if ('${y['publish_to'] ?? ''}'.trim() == 'none') {
    return ScanResult('INTERNAL', name, version);
  }
  final PublishedPackage? info;
  try {
    info = await api.package(name);
  } on PubDevApiUnavailable catch (e) {
    return ScanResult('ERROR', name, version, detail: e.reason);
  }
  if (info == null) return ScanResult('NOT-ON-PUB', name, version);
  if (!info.has(version)) {
    return ScanResult(
      'AHEAD',
      name,
      version,
      detail: 'pub.dev ${info.latest?.version}',
    );
  }
  final archiveDir = p.join(scratch, '$name-$version');
  removeOtherVersions(scratch, name, archiveDir);
  if (!File(p.join(archiveDir, 'pubspec.yaml')).existsSync()) {
    final List<int>? bytes;
    try {
      bytes = await api.archive(name, version);
    } on PubDevApiUnavailable catch (e) {
      return ScanResult('ERROR', name, version, detail: e.reason);
    }
    if (bytes == null) {
      return ScanResult('ERROR', name, version, detail: 'no archive');
    }
    await extractArchive(bytes, archiveDir);
  }
  final published = sourceDigests(archiveDir);
  final local = sourceDigests(dir);
  final changed = <String>{
    ...published.keys,
    ...local.keys,
  }.where((k) => published[k] != local[k]).toList()..sort();
  final publishedDeps = _depNames(
    File(p.join(archiveDir, 'pubspec.yaml')).readAsStringSync(),
  );
  final localDeps = _depNames(text);
  final added = localDeps.difference(publishedDeps).toList()..sort();
  final removed = publishedDeps.difference(localDeps).toList()..sort();
  if (changed.isEmpty && added.isEmpty && removed.isEmpty) {
    return ScanResult('SAME', name, version);
  }
  return ScanResult(
    'DRIFT',
    name,
    version,
    detail:
        '${changed.length} file(s) ${jsonEncode(changed.take(5).toList())}'
        '${added.isEmpty ? '' : ' deps +$added'}'
        '${removed.isEmpty ? '' : ' -$removed'}',
  );
}
