/// The path entries of a `pubspec.lock`: a package taken by path (a path
/// dependency or a `pubspec_overrides.yaml`) is recorded with the version
/// its pubspec had when the lock was written. When that package is released
/// the lock keeps the old version, and `pub get --enforce-lockfile` refuses
/// it (build_tom pathlocks1). `pub get` writes the current version.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// A path entry whose recorded version differs from the path package's
/// pubspec.
class StalePathEntry {
  const StalePathEntry({
    required this.name,
    required this.locked,
    required this.current,
    required this.target,
  });

  /// The package taken by path.
  final String name;

  /// The version the lock records.
  final String locked;

  /// The version the package's `pubspec.yaml` declares now.
  final String current;

  /// The package's folder, absolute.
  final String target;

  @override
  String toString() => '$name $locked -> $current (path)';
}

final _entryName = RegExp(r'^  ([A-Za-z0-9_]+):\s*$');
final _field = RegExp(r'^    (source|version):\s*"?([^"]*?)"?\s*$');
final _description = RegExp(r'^      (path|relative):\s*"?([^"]*?)"?\s*$');
final _pubspecVersion = RegExp(
  r'''^version:\s*['"]?([^\s'"#]+)''',
  multiLine: true,
);

/// The path entries of [lockText] (the lock of the package at [dir],
/// absolute) whose version is not the version the path package's
/// `pubspec.yaml` declares. A path package without a readable pubspec or
/// without a version is not judged.
List<StalePathEntry> stalePathEntries(String dir, String lockText) {
  final out = <StalePathEntry>[];
  var inPackages = false;
  String? name, source, version, path;
  var relative = true;
  void flush() {
    if (name != null && source == 'path' && version != null && path != null) {
      final target = p.normalize(relative ? p.join(dir, path) : path!);
      final current = pathPackageVersion(target);
      if (current != null && current != version) {
        out.add(
          StalePathEntry(
            name: name!,
            locked: version!,
            current: current,
            target: target,
          ),
        );
      }
    }
    name = source = version = path = null;
    relative = true;
  }

  for (final line in lockText.split('\n')) {
    final l = line.trimRight();
    if (l.isEmpty) continue;
    if (!l.startsWith(' ')) {
      flush();
      inPackages = l == 'packages:';
      continue;
    }
    if (!inPackages) continue;
    final n = _entryName.firstMatch(l);
    if (n != null) {
      flush();
      name = n.group(1);
      continue;
    }
    final f = _field.firstMatch(l);
    if (f != null) {
      if (f.group(1) == 'source') {
        source = f.group(2);
      } else {
        version = f.group(2);
      }
      continue;
    }
    final d = _description.firstMatch(l);
    if (d != null) {
      if (d.group(1) == 'path') {
        path = d.group(2);
      } else {
        relative = d.group(2) != 'false';
      }
    }
  }
  flush();
  return out;
}

/// The version the `pubspec.yaml` in [folder] declares, or null.
String? pathPackageVersion(String folder) {
  try {
    final text = File(p.join(folder, 'pubspec.yaml')).readAsStringSync();
    return _pubspecVersion.firstMatch(text)?.group(1);
  } on FileSystemException {
    return null;
  }
}
