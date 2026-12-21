/// One edit of a build file (`buildkit_master.yaml`, `buildkit.yaml`) as the
/// Buildkit Editor asks for it (`buildkit :config-set`, `:config-add`,
/// `:config-remove`): a JSON Pointer names the place, the value is YAML,
/// the write goes through [ConfigEditor] (comments and layout kept), and an
/// edit that would break the file's schema is refused.
library;

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../model/config_file.dart';
import 'config_editor.dart';
import 'schema_node.dart';
import 'schema_validator.dart';
import 'schemas/buildkit_master_schema.dart';
import 'schemas/buildkit_schema.dart';

/// What an edit does.
enum ConfigEditOp {
  /// Sets the value at the pointer, creating the mappings on the way.
  set,

  /// Appends the value to the list at the pointer (created when missing).
  add,

  /// Removes the value at the pointer; with a value, removes every item of
  /// the list at the pointer equal to it.
  remove,
}

/// An edit that cannot be made: an unknown file, a bad pointer or value.
/// Nothing was written.
class ConfigEditException implements Exception {
  ConfigEditException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What an edit did.
class ConfigEditResult {
  const ConfigEditResult({
    required this.file,
    required this.kind,
    required this.op,
    required this.keyPath,
    required this.changed,
    required this.written,
    required this.introduced,
    required this.text,
  });

  /// The file, absolute.
  final String file;
  final ConfigFileKind kind;
  final ConfigEditOp op;

  /// The pointer resolved: mapping keys and list indexes.
  final List<Object> keyPath;

  /// Whether the edit changes the file's text.
  final bool changed;

  /// Whether the file was written (changed, not refused, not a dry run).
  final bool written;

  /// The schema violations the edit would bring in; not empty means the
  /// edit was refused unless forced.
  final List<SchemaViolation> introduced;

  /// The file's text after the edit (the text it would have on a dry run
  /// or a refusal).
  final String text;

  /// Refused: it would bring in violations and was not forced.
  bool get refused => introduced.isNotEmpty && changed && !written;

  Map<String, Object?> toJson() => {
    'file': file,
    'kind': kind.name,
    'op': op.name,
    'path': [for (final k in keyPath) k],
    'changed': changed,
    'written': written,
    'refused': refused,
    'violations': [for (final v in introduced) v.toJson()],
  };
}

/// The kind of build file [path] is, by its name; null for another file.
ConfigFileKind? configFileKindOf(String path) => switch (p.basename(path)) {
  kMasterConfigFile => ConfigFileKind.master,
  kProjectConfigFile => ConfigFileKind.project,
  _ => null,
};

/// The schema of [kind].
SchemaDocument configSchemaOf(ConfigFileKind kind) => switch (kind) {
  ConfigFileKind.master => buildkitMasterSchema,
  ConfigFileKind.project => buildkitSchema,
};

/// [pointer] (RFC 6901: `/checks/off/docs.as-is`, `~1` for `/`, `~0` for
/// `~`; the leading `/` may be left out) as a key path into [document]: a
/// segment naming an item of a list there is its index, `-` the place after
/// its last item; every other segment is a mapping key.
List<Object> parsePointer(String pointer, Object? document) {
  if (pointer.isEmpty || pointer == '/') return const [];
  final raw = pointer.startsWith('/') ? pointer.substring(1) : pointer;
  final path = <Object>[];
  Object? at = document;
  for (final escaped in raw.split('/')) {
    final segment = escaped.replaceAll('~1', '/').replaceAll('~0', '~');
    if (at is List) {
      final index = segment == '-' ? at.length : int.tryParse(segment);
      if (index == null || index < 0 || index > at.length) {
        throw ConfigEditException(
          'pointer $pointer: "$segment" is no index of the list at '
          '/${path.map(pointerSegment).join('/')}',
        );
      }
      path.add(index);
      at = index < at.length ? at[index] : null;
    } else {
      path.add(segment);
      at = at is Map ? at[segment] : null;
    }
  }
  return path;
}

/// [text] read as a YAML value (`true`, `3`, `[a, b]`, `{x: 1}`, JSON); with
/// [asString] the text itself.
Object? parseConfigValue(String text, {bool asString = false}) {
  if (asString) return text;
  try {
    return plainJson(loadYaml(text));
  } on YamlException catch (e) {
    throw ConfigEditException('the value is no YAML: ${e.message}');
  }
}

/// Makes [op] at [pointer] in the build file [path] (relative to the
/// current folder or absolute). An edit that brings in schema violations is
/// refused unless [force]; [dryRun] writes nothing. A missing file is
/// created by `set` and `add`.
ConfigEditResult editConfigFile(
  String path,
  ConfigEditOp op,
  String pointer, {
  Object? value,
  bool hasValue = false,
  bool force = false,
  bool dryRun = false,
}) {
  final file = File(p.normalize(p.absolute(path)));
  final kind = configFileKindOf(file.path);
  if (kind == null) {
    throw ConfigEditException(
      '${file.path}: only $kMasterConfigFile and $kProjectConfigFile are '
      'edited',
    );
  }
  final exists = file.existsSync();
  if (!exists && op == ConfigEditOp.remove) {
    throw ConfigEditException('${file.path} does not exist');
  }
  if (!exists && !file.parent.existsSync()) {
    throw ConfigEditException('${file.parent.path} does not exist');
  }
  final before = exists ? file.readAsStringSync() : '';
  final document = _load(before, file.path);
  final keyPath = parsePointer(pointer, document);
  if (keyPath.isEmpty) {
    throw ConfigEditException('the pointer names the whole file');
  }
  final editor = ConfigEditor(before);
  _apply(editor, op, keyPath, document, value, hasValue);
  final after = editor.text;
  final schema = configSchemaOf(kind);
  final old = validateSchema(schema, document).toSet();
  final introduced = [
    for (final v in validateSchema(schema, _load(after, file.path)))
      if (!old.contains(v)) v,
  ];
  final changed = after != before;
  final write = changed && !dryRun && (introduced.isEmpty || force);
  if (write) file.writeAsStringSync(after);
  return ConfigEditResult(
    file: file.path,
    kind: kind,
    op: op,
    keyPath: keyPath,
    changed: changed,
    written: write,
    introduced: introduced,
    text: after,
  );
}

void _apply(
  ConfigEditor editor,
  ConfigEditOp op,
  List<Object> keyPath,
  Object? document,
  Object? value,
  bool hasValue,
) {
  final current = _at(document, keyPath);
  switch (op) {
    case ConfigEditOp.set:
      if (!hasValue) throw ConfigEditException('set needs a value');
      final last = keyPath.last;
      if (last is int &&
          last == (_at(document, _parent(keyPath)).value! as List).length) {
        editor.append(_parent(keyPath), value);
      } else {
        editor.set(keyPath, value);
      }
    case ConfigEditOp.add:
      if (!hasValue) throw ConfigEditException('add needs a value');
      if (current.found && current.value is! List && current.value != null) {
        throw ConfigEditException(
          '/${keyPath.map(pointerSegment).join('/')} is no list',
        );
      }
      editor.append(keyPath, value);
    case ConfigEditOp.remove:
      if (!hasValue) {
        editor.remove(keyPath);
        return;
      }
      if (current.value is! List) {
        throw ConfigEditException(
          '/${keyPath.map(pointerSegment).join('/')} is no list to remove '
          'items from',
        );
      }
      final items = current.value! as List;
      for (var i = items.length - 1; i >= 0; i--) {
        if (const DeepCollectionEquality().equals(items[i], value)) {
          editor.remove([...keyPath, i]);
        }
      }
  }
}

List<Object> _parent(List<Object> keyPath) =>
    keyPath.sublist(0, keyPath.length - 1);

({bool found, Object? value}) _at(Object? document, List<Object> keyPath) {
  Object? at = document;
  for (final k in keyPath) {
    if (at is Map && at.containsKey(k)) {
      at = at[k];
    } else if (at is List && k is int && k < at.length) {
      at = at[k];
    } else {
      return (found: false, value: null);
    }
  }
  return (found: true, value: at);
}

Object? _load(String text, String path) {
  try {
    return plainJson(loadYaml(text));
  } on YamlException catch (e) {
    throw ConfigEditException('$path is no valid YAML: ${e.message}');
  }
}
