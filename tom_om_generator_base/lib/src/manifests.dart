/// The package manifests of the languages a generator writes into: writing
/// one from a [ManifestSpec], and reading, rewriting and raising the version
/// a manifest declares.
library;

import 'dart:convert';

import 'package:pub_semver/pub_semver.dart' show Version;

/// The manifest a package declares its own version in.
enum ManifestFormat {
  /// `pubspec.yaml` — `version: X.Y.Z`.
  pubspec,

  /// `pyproject.toml` — `version = "X.Y.Z"` (PEP 621 `[project]`).
  pyproject,

  /// `package.json` — `"version": "X.Y.Z"`.
  packageJson,

  /// `Cargo.toml` — `version = "X.Y.Z"` in `[package]`.
  cargoToml,

  /// A Go source version constant — `Version = "vX.Y.Z"` (Go versions live in
  /// VCS tags, so the module carries an in-source constant instead).
  goVersionConst,

  /// A `Makefile` variable — `VERSION := X.Y.Z` (C / C++, no registry).
  makefileVar,

  /// A Maven `pom.xml` — the project `<version>X.Y.Z</version>` element.
  pomXml,
}

/// The conventional file name of a manifest of [format]; for
/// [ManifestFormat.goVersionConst] the version source `version.go`.
String manifestFileName(ManifestFormat format) => switch (format) {
  ManifestFormat.pubspec => 'pubspec.yaml',
  ManifestFormat.pyproject => 'pyproject.toml',
  ManifestFormat.packageJson => 'package.json',
  ManifestFormat.cargoToml => 'Cargo.toml',
  ManifestFormat.goVersionConst => 'version.go',
  ManifestFormat.makefileVar => 'Makefile',
  ManifestFormat.pomXml => 'pom.xml',
};

/// What a generated package's manifest says, in every language: the facts
/// each format writes in its own syntax ([writeManifest]).
class ManifestSpec {
  /// A manifest of the package [name] at [version].
  const ManifestSpec({
    required this.name,
    required this.version,
    this.description = '',
    this.license = '',
    this.repository = '',
    this.dependencies = const {},
    this.devDependencies = const {},
    this.languageConstraint = '',
    this.group = '',
    this.banner = '',
  });

  /// The package name (the Go package name for
  /// [ManifestFormat.goVersionConst], the artifact id of a `pom.xml`).
  final String name;

  /// The package version, `X.Y.Z`.
  final String version;

  /// One-line description; empty leaves it out.
  final String description;

  /// The SPDX licence expression; empty leaves it out.
  final String license;

  /// The repository URL; empty leaves it out.
  final String repository;

  /// The dependencies, name to version constraint in the format's syntax,
  /// written in sorted order.
  final Map<String, String> dependencies;

  /// The development dependencies, written like [dependencies].
  final Map<String, String> devDependencies;

  /// The language constraint: the Dart SDK constraint of a pubspec
  /// (`^3.11.0`), Python's `requires-python` (`>=3.9`), the Rust edition
  /// (`2021`), Node's `engines.node`; empty leaves it out.
  final String languageConstraint;

  /// The Maven group id of a `pom.xml`; ignored by the other formats.
  final String group;

  /// A comment written at the top where the format has comments (every
  /// format but `package.json`): typically "generated — do not edit"; empty
  /// writes none.
  final String banner;
}

/// The manifest of [spec] in [format], deterministic: the same spec gives the
/// same text, dependencies in sorted order, ending with one newline.
///
/// [ManifestFormat.goVersionConst] writes the version source of a Go module
/// (a Go module's dependencies live in its `go.mod`, which carries no version);
/// [ManifestFormat.makefileVar] writes the `NAME` and `VERSION` variables a
/// Makefile's rules use.
String writeManifest(ManifestSpec spec, ManifestFormat format) =>
    switch (format) {
      ManifestFormat.pubspec => _pubspec(spec),
      ManifestFormat.pyproject => _pyproject(spec),
      ManifestFormat.packageJson => _packageJson(spec),
      ManifestFormat.cargoToml => _cargoToml(spec),
      ManifestFormat.goVersionConst => _goVersion(spec),
      ManifestFormat.makefileVar => _makefile(spec),
      ManifestFormat.pomXml => _pomXml(spec),
    };

List<MapEntry<String, String>> _sorted(Map<String, String> deps) =>
    deps.entries.toList()..sort((a, b) => a.key.compareTo(b.key));

String _comment(String banner, String marker) => banner.isEmpty
    ? ''
    : '${const LineSplitter().convert(banner).map((l) => '$marker $l').join('\n')}\n';

/// A YAML scalar, quoted when it would not read back as the same string.
String _yamlScalar(String value) =>
    RegExp(r'^[A-Za-z0-9_./^<>=~+ -]*$').hasMatch(value) &&
        !value.startsWith(' ') &&
        value.isNotEmpty
    ? value
    : jsonEncode(value);

String _pubspec(ManifestSpec s) {
  final b = StringBuffer(_comment(s.banner, '#'))..writeln('name: ${s.name}');
  if (s.description.isNotEmpty) {
    b.writeln('description: ${_yamlScalar(s.description)}');
  }
  b.writeln('version: ${s.version}');
  if (s.repository.isNotEmpty) b.writeln('repository: ${s.repository}');
  if (s.languageConstraint.isNotEmpty) {
    b
      ..writeln()
      ..writeln('environment:')
      ..writeln('  sdk: ${_yamlScalar(s.languageConstraint)}');
  }
  void deps(String key, Map<String, String> map) {
    if (map.isEmpty) return;
    b
      ..writeln()
      ..writeln('$key:');
    for (final e in _sorted(map)) {
      b.writeln('  ${e.key}: ${_yamlScalar(e.value)}');
    }
  }

  deps('dependencies', s.dependencies);
  deps('dev_dependencies', s.devDependencies);
  return b.toString();
}

String _pyproject(ManifestSpec s) {
  final b = StringBuffer(_comment(s.banner, '#'))
    ..writeln('[project]')
    ..writeln('name = ${jsonEncode(s.name)}')
    ..writeln('version = ${jsonEncode(s.version)}');
  if (s.description.isNotEmpty) {
    b.writeln('description = ${jsonEncode(s.description)}');
  }
  if (s.languageConstraint.isNotEmpty) {
    b.writeln('requires-python = ${jsonEncode(s.languageConstraint)}');
  }
  if (s.license.isNotEmpty) b.writeln('license = ${jsonEncode(s.license)}');
  b.writeln(
    'dependencies = [${[for (final e in _sorted(s.dependencies)) jsonEncode('${e.key}${e.value}')].join(', ')}]',
  );
  if (s.devDependencies.isNotEmpty) {
    b
      ..writeln()
      ..writeln('[project.optional-dependencies]')
      ..writeln(
        'dev = [${[for (final e in _sorted(s.devDependencies)) jsonEncode('${e.key}${e.value}')].join(', ')}]',
      );
  }
  if (s.repository.isNotEmpty) {
    b
      ..writeln()
      ..writeln('[project.urls]')
      ..writeln('Repository = ${jsonEncode(s.repository)}');
  }
  return b.toString();
}

String _packageJson(ManifestSpec s) {
  final manifest = <String, Object?>{
    'name': s.name,
    'version': s.version,
    if (s.description.isNotEmpty) 'description': s.description,
    if (s.license.isNotEmpty) 'license': s.license,
    if (s.repository.isNotEmpty)
      'repository': {'type': 'git', 'url': s.repository},
    if (s.languageConstraint.isNotEmpty)
      'engines': {'node': s.languageConstraint},
    if (s.dependencies.isNotEmpty)
      'dependencies': Map.fromEntries(_sorted(s.dependencies)),
    if (s.devDependencies.isNotEmpty)
      'devDependencies': Map.fromEntries(_sorted(s.devDependencies)),
  };
  return '${const JsonEncoder.withIndent('  ').convert(manifest)}\n';
}

String _cargoToml(ManifestSpec s) {
  final b = StringBuffer(_comment(s.banner, '#'))
    ..writeln('[package]')
    ..writeln('name = ${jsonEncode(s.name)}')
    ..writeln('version = ${jsonEncode(s.version)}');
  if (s.languageConstraint.isNotEmpty) {
    b.writeln('edition = ${jsonEncode(s.languageConstraint)}');
  }
  if (s.description.isNotEmpty) {
    b.writeln('description = ${jsonEncode(s.description)}');
  }
  if (s.license.isNotEmpty) b.writeln('license = ${jsonEncode(s.license)}');
  if (s.repository.isNotEmpty) {
    b.writeln('repository = ${jsonEncode(s.repository)}');
  }
  void deps(String table, Map<String, String> map) {
    if (map.isEmpty) return;
    b
      ..writeln()
      ..writeln('[$table]');
    for (final e in _sorted(map)) {
      b.writeln('${e.key} = ${jsonEncode(e.value)}');
    }
  }

  deps('dependencies', s.dependencies);
  deps('dev-dependencies', s.devDependencies);
  return b.toString();
}

String _goVersion(ManifestSpec s) =>
    '${_comment(s.banner, '//')}package ${s.name}\n\n'
    '// Version is the module version (Go versions live in VCS tags).\n'
    'const Version = "v${s.version}"\n';

String _makefile(ManifestSpec s) =>
    '${_comment(s.banner, '#')}NAME := ${s.name}\nVERSION := ${s.version}\n';

String _pomXml(ManifestSpec s) {
  String esc(String v) => const HtmlEscape(HtmlEscapeMode.element).convert(v);
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n');
  if (s.banner.isNotEmpty) b.writeln('<!-- ${esc(s.banner)} -->');
  b
    ..writeln('<project xmlns="http://maven.apache.org/POM/4.0.0">')
    ..writeln('  <modelVersion>4.0.0</modelVersion>');
  if (s.group.isNotEmpty) b.writeln('  <groupId>${esc(s.group)}</groupId>');
  b
    ..writeln('  <artifactId>${esc(s.name)}</artifactId>')
    ..writeln('  <version>${esc(s.version)}</version>');
  if (s.description.isNotEmpty) {
    b.writeln('  <description>${esc(s.description)}</description>');
  }
  if (s.repository.isNotEmpty) {
    b.writeln('  <url>${esc(s.repository)}</url>');
  }
  if (s.license.isNotEmpty) {
    b
      ..writeln('  <licenses>')
      ..writeln('    <license><name>${esc(s.license)}</name></license>')
      ..writeln('  </licenses>');
  }
  final all = [
    for (final e in _sorted(s.dependencies)) (e, false),
    for (final e in _sorted(s.devDependencies)) (e, true),
  ];
  if (all.isNotEmpty) {
    b.writeln('  <dependencies>');
    for (final (e, test) in all) {
      final colon = e.key.indexOf(':');
      final groupId = colon < 0 ? s.group : e.key.substring(0, colon);
      final artifactId = colon < 0 ? e.key : e.key.substring(colon + 1);
      b
        ..writeln('    <dependency>')
        ..writeln('      <groupId>${esc(groupId)}</groupId>')
        ..writeln('      <artifactId>${esc(artifactId)}</artifactId>')
        ..writeln('      <version>${esc(e.value)}</version>');
      if (test) b.writeln('      <scope>test</scope>');
      b.writeln('    </dependency>');
    }
    b.writeln('  </dependencies>');
  }
  b.writeln('</project>');
  return b.toString();
}

/// Rewrites the package's own version field in [content] to [version] for the
/// given [format], returning the updated content. Idempotent — rewriting to the
/// same version leaves the text unchanged. Throws [StateError] if no version
/// field is found (a malformed manifest the caller must fix).
String rewriteManifestVersion(
  String content,
  ManifestFormat format,
  String version,
) {
  final (RegExp pattern, String Function(Match) replace) rule =
      switch (format) {
        ManifestFormat.pubspec => (
          RegExp(r'^version:\s*.*$', multiLine: true),
          (_) => 'version: $version',
        ),
        ManifestFormat.pyproject => (
          RegExp(r'^version\s*=\s*".*"', multiLine: true),
          (_) => 'version = "$version"',
        ),
        ManifestFormat.packageJson => (
          RegExp(r'"version"\s*:\s*".*?"'),
          (_) => '"version": "$version"',
        ),
        ManifestFormat.cargoToml => (
          RegExp(r'^version\s*=\s*".*"', multiLine: true),
          (_) => 'version = "$version"',
        ),
        ManifestFormat.goVersionConst => (
          RegExp(r'Version\s*=\s*"[^"]*"'),
          (_) => 'Version = "v$version"',
        ),
        ManifestFormat.makefileVar => (
          RegExp(r'^VERSION\s*[:?]?=.*$', multiLine: true),
          (_) => 'VERSION := $version',
        ),
        ManifestFormat.pomXml => (
          RegExp(r'<version>[^<]*</version>'),
          (_) => '<version>$version</version>',
        ),
      };
  if (!rule.$1.hasMatch(content)) {
    throw StateError('no $format version field found to realign to $version');
  }
  // Replace only the first match (the package's own version), leaving later
  // occurrences (e.g. dependency versions) untouched.
  return content.replaceFirstMapped(rule.$1, rule.$2);
}

/// The package's own version declared in [content], as
/// [rewriteManifestVersion] finds the field (a Go constant's `v` prefix
/// dropped), or `null` when it declares none.
String? readManifestVersion(String content, ManifestFormat format) {
  final pattern = switch (format) {
    ManifestFormat.pubspec => RegExp(r'^version:\s*(\S+)\s*$', multiLine: true),
    ManifestFormat.pyproject || ManifestFormat.cargoToml => RegExp(
      r'^version\s*=\s*"([^"]*)"',
      multiLine: true,
    ),
    ManifestFormat.packageJson => RegExp(r'"version"\s*:\s*"([^"]*)"'),
    ManifestFormat.goVersionConst => RegExp(r'Version\s*=\s*"v?([^"]*)"'),
    ManifestFormat.makefileVar => RegExp(
      r'^VERSION\s*[:?]?=\s*(\S+)\s*$',
      multiLine: true,
    ),
    ManifestFormat.pomXml => RegExp(r'<version>([^<]*)</version>'),
  };
  return pattern.firstMatch(content)?.group(1);
}

/// [content] with the package's version raised to [version]: rewritten
/// ([rewriteManifestVersion]) unless it already declares a later version. A
/// package released on its own past the version a generator writes must never
/// be moved back by a regeneration. A version that does not parse as semantic
/// is rewritten.
String alignManifestVersionContent(
  String content,
  ManifestFormat format,
  String version,
) {
  final current = readManifestVersion(content, format);
  if (current != null) {
    try {
      if (Version.parse(current) > Version.parse(version)) return content;
    } on FormatException {
      // Not semantic: realigned below.
    }
  }
  return rewriteManifestVersion(content, format, version);
}
