/// A build file of the workspace as the model holds it: a
/// `buildkit_master.yaml` or a `buildkit.yaml`, raw (slice 1; the typed
/// sections are slice 2).
library;

import 'dart:io';

import 'package:yaml/yaml.dart';

/// What a [ConfigFile] configures.
enum ConfigFileKind {
  /// `buildkit_master.yaml`: a workspace (the one workspace marker).
  master,

  /// `buildkit.yaml`: a project.
  project,
}

/// The file names of the [ConfigFileKind]s.
const kMasterConfigFile = 'buildkit_master.yaml';
const kProjectConfigFile = 'buildkit.yaml';

/// A `buildkit_master.yaml` or `buildkit.yaml`: where it is, its YAML as
/// read (every key, the ones no tool knows included), and the schema its
/// first lines name.
class ConfigFile {
  ConfigFile({
    required this.kind,
    required this.path,
    required this.absolutePath,
    required this.raw,
  });

  final ConfigFileKind kind;

  /// Relative to the root, with `/`.
  final String path;

  final String absolutePath;

  /// The top-level mapping as read; empty for an empty file. Values are
  /// what `package:yaml` gives (maps, lists, scalars).
  final Map<String, Object?> raw;

  String? _schemaRef;
  bool _schemaRead = false;

  /// The schema the `# yaml-language-server: $schema=` comment names (the
  /// file's first comment lines), or null. Read on first use.
  String? get schemaRef {
    if (_schemaRead) return _schemaRef;
    _schemaRead = true;
    return _schemaRef = schemaRefOf(File(absolutePath));
  }
}

final _schemaComment = RegExp(r'^#\s*yaml-language-server:\s*\$schema=(\S+)');

/// The schema [file]'s leading comment lines name, or null (also for a file
/// that cannot be read).
String? schemaRefOf(File file) {
  try {
    for (final line in file.readAsLinesSync()) {
      if (!line.startsWith('#')) break;
      final m = _schemaComment.firstMatch(line);
      if (m != null) return m.group(1);
    }
  } on FileSystemException {
    return null;
  }
  return null;
}

/// [doc] as a plain map of `package:yaml` values (a YAML mapping's keys as
/// strings); null when it is no mapping.
Map<String, Object?>? yamlMapOf(Object? doc) =>
    doc is YamlMap ? {for (final e in doc.entries) '${e.key}': e.value} : null;
