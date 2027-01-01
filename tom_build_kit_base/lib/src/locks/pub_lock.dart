/// Reading a `pubspec.lock` and the constraints of a `pubspec.yaml`, and
/// comparing pub versions: the shared vocabulary of the lock policy
/// (`locks.*` rules, `buildkit :locks`).
library;

import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

/// One package of a `pubspec.lock`.
class LockEntry {
  const LockEntry(this.name, this.source, this.version, {this.dependency});

  final String name;

  /// `hosted`, `path`, `git` or `sdk`.
  final String source;
  final String version;

  /// `direct main`, `direct dev`, `direct overridden` or `transitive`.
  final String? dependency;

  bool get isHosted => source == 'hosted';

  @override
  String toString() => '$name $source $version';
}

final _entryName = RegExp(r'^  ([A-Za-z0-9_]+):\s*$');
final _entryField = RegExp(
  r'^    (source|version|dependency):\s*"?([^"]*?)"?\s*$',
);

/// The packages of a `pubspec.lock`, by name, in file order. Read by
/// indentation: a lock is machine-written, names at two spaces, their
/// fields at four. Only the `packages:` section is read.
Map<String, LockEntry> parseLock(String text) {
  final out = <String, LockEntry>{};
  var inPackages = false;
  String? name;
  String? source;
  String? version;
  String? dependency;
  void flush() {
    if (name != null && source != null && version != null) {
      out[name!] = LockEntry(name!, source!, version!, dependency: dependency);
    }
    name = source = version = dependency = null;
  }

  for (final line in text.split('\n')) {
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
    final f = _entryField.firstMatch(l);
    if (f == null || name == null) continue;
    switch (f.group(1)) {
      case 'source':
        source = f.group(2);
      case 'version':
        version = f.group(2);
      case 'dependency':
        dependency = f.group(2);
    }
  }
  flush();
  return out;
}

/// The constraints a `pubspec.yaml` puts on its direct dependencies: the
/// version constraint of each entry of `dependencies`, `dev_dependencies`
/// and `dependency_overrides` (an override wins). A path, git or sdk entry
/// has no version constraint and is left out; a hosted entry without one is
/// `any`. A pubspec that does not parse answers no constraints.
Map<String, String> directConstraints(String pubspecText) {
  final Object? doc;
  try {
    doc = loadYaml(pubspecText);
  } on YamlException {
    return const {};
  }
  if (doc is! Map) return const {};
  final out = <String, String>{};
  for (final section in [
    'dependencies',
    'dev_dependencies',
    'dependency_overrides',
  ]) {
    final deps = doc[section];
    if (deps is! Map) continue;
    for (final e in deps.entries) {
      final c = constraintOf(e.value);
      if (c != null) out['${e.key}'] = c;
    }
  }
  return out;
}

/// The dependencies a `pubspec.yaml` declares with a `path:` key, in
/// `dependencies`, `dev_dependencies` or `dependency_overrides`. A pubspec
/// that does not parse declares none.
Set<String> declaredPathDependencies(String pubspecText) {
  final Object? doc;
  try {
    doc = loadYaml(pubspecText);
  } on YamlException {
    return const {};
  }
  if (doc is! Map) return const {};
  return {
    for (final section in [
      'dependencies',
      'dev_dependencies',
      'dependency_overrides',
    ])
      if (doc[section] case final Map<Object?, Object?> deps)
        for (final e in deps.entries)
          if (e.value case final Map<Object?, Object?> v
              when v.containsKey('path'))
            '${e.key}',
  };
}

/// The lowest version [constraint] allows (`^1.2.0`, `>=1.2.0 <2.0.0`, a
/// bare version), or null when it has none (`any`, `<2.0.0`) or does not
/// parse.
String? constraintFloor(String constraint) {
  final VersionConstraint parsed;
  try {
    parsed = VersionConstraint.parse(_unquotedConstraint(constraint));
  } on FormatException {
    return null;
  }
  return switch (parsed) {
    final Version v => '$v',
    final VersionRange r when r.min != null => '${r.min}',
    _ => null,
  };
}

String _unquotedConstraint(String c) =>
    c.trim().replaceAll(RegExp('^["\']|["\']\$'), '');

/// The version constraint of a dependency's value in a pubspec: a string, a
/// `hosted` map's `version`, `any` for an empty value; null for a path, git
/// or sdk dependency.
String? constraintOf(Object? value) {
  if (value == null) return 'any';
  if (value is String) return value;
  if (value is Map) {
    if (value.containsKey('path') ||
        value.containsKey('git') ||
        value.containsKey('sdk')) {
      return null;
    }
    return '${value['version'] ?? 'any'}';
  }
  return null;
}

/// `-1`, `0` or `1` comparing pub versions [a] and [b]: semantic version
/// order, a pre-release below its release. A version that does not parse
/// compares by its numeric parts.
int comparePubVersions(String a, String b) {
  try {
    return Version.parse(a).compareTo(Version.parse(b));
  } on FormatException {
    List<int> parts(String v) => [
      for (final p in v.split(RegExp(r'[-+]')).first.split('.'))
        int.tryParse(p) ?? 0,
    ];
    final pa = parts(a), pb = parts(b);
    for (var i = 0; i < 3; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }
}

/// Whether the pub version [constraint] admits [version]. A constraint (or
/// version) that does not parse admits everything: an unread constraint
/// must never hide a stale lock behind a "held" one.
bool allows(String constraint, String version) {
  final c = constraint.trim().replaceAll(RegExp('''^['"]|['"]\$'''), '');
  if (c.isEmpty || c == 'any') return true;
  try {
    return VersionConstraint.parse(c).allows(Version.parse(version));
  } on FormatException {
    return true;
  }
}

/// Whether [version] is a pre-release (`1.2.0-dev.1`).
bool isPreRelease(String version) {
  try {
    return Version.parse(version).isPreRelease;
  } on FormatException {
    return version.contains('-');
  }
}
