/// Changing a build file in place: every write goes through `yaml_edit`, so
/// the file's comments, key order and layout stay as they are.
library;

import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

/// A build file's text with the changes made to it so far.
class ConfigEditor {
  ConfigEditor(String text) : _editor = YamlEditor(text);

  /// The file at [path], read.
  factory ConfigEditor.file(String path) =>
      ConfigEditor(File(path).readAsStringSync());

  YamlEditor _editor;

  /// The text with the changes.
  String get text => _editor.toString();

  /// Sets the value at [keyPath] (mapping keys and list indexes), creating
  /// the mappings on the way that are missing. An empty document becomes a
  /// mapping.
  void set(List<Object> keyPath, Object? value) {
    if (_editor.parseAt(const [], orElse: () => wrapAsYamlNode(null)).value ==
        null) {
      _editor.update(const [], <String, Object?>{});
    }
    for (var i = 0; i < keyPath.length - 1; i++) {
      final at = keyPath.sublist(0, i + 1);
      final node = _editor.parseAt(at, orElse: () => wrapAsYamlNode(null));
      if (node.value == null) _editor.update(at, <String, Object?>{});
    }
    _editor.update(keyPath, value);
  }

  /// Removes the value at [keyPath]; nothing happens when there is none.
  void remove(List<Object> keyPath) {
    final missing = wrapAsYamlNode(null);
    if (identical(_editor.parseAt(keyPath, orElse: () => missing), missing)) {
      return;
    }
    _editor.remove(keyPath);
  }

  /// Appends [value] to the list at [keyPath], creating the list when it is
  /// missing.
  ///
  /// Why not `appendToList`: yaml_edit (2.2) puts the new item of a block
  /// list into the next key when one follows the list. A block list's item
  /// is therefore written after its last item, in the list's indentation;
  /// the result is read back, and only when it is not the list with the
  /// item appended is the list written whole (losing comments inside it).
  void append(List<Object> keyPath, Object? value) {
    final node = _editor.parseAt(keyPath, orElse: () => wrapAsYamlNode(null));
    if (node is! YamlList) {
      set(keyPath, [value]);
      return;
    }
    final before = [for (final x in node.nodes) x.value];
    if (node.style == CollectionStyle.BLOCK && node.isNotEmpty) {
      final spliced = _spliceItem(node, value);
      if (spliced != null && _listAt(spliced, keyPath, [...before, value])) {
        _editor = YamlEditor(spliced);
        return;
      }
    }
    _editor.update(keyPath, [...before, value]);
  }

  /// The text with [value] written as the next item of block list [list],
  /// or null when the list's layout is not the plain one.
  String? _spliceItem(YamlList list, Object? value) {
    final text = this.text;
    final column = list.span.start.column;
    final dash = list.span.start.offset;
    if (dash >= text.length || text[dash] != '-') return null;
    final item = YamlEditor('')..update(const [], [value]);
    final lines = const LineSplitter().convert(item.toString());
    final indented = [for (final l in lines) '${' ' * column}$l'].join('\n');
    // A block item's span may run into the next line: take the end of its
    // last character that is not white space.
    var end = list.nodes.last.span.end.offset;
    while (end > 0 && ' \t\r\n'.contains(text[end - 1])) {
      end--;
    }
    final newline = text.indexOf('\n', end);
    final at = newline < 0 ? text.length : newline + 1;
    final prefix = newline < 0 ? '\n' : '';
    return '${text.substring(0, at)}$prefix$indented\n${text.substring(at)}';
  }

  static bool _listAt(String text, List<Object> keyPath, List<Object?> want) {
    try {
      Object? at = loadYaml(text);
      for (final k in keyPath) {
        at = switch (at) {
          final YamlMap m => m[k],
          final YamlList l when k is int => l[k],
          _ => null,
        };
      }
      return at is YamlList &&
          const DeepCollectionEquality().equals(at.toList(), want);
    } on YamlException {
      return false;
    }
  }

  /// Writes the text to [path] when it changed; answers whether it did.
  bool writeTo(String path) {
    final file = File(path);
    final text = this.text;
    if (file.existsSync() && file.readAsStringSync() == text) return false;
    file.writeAsStringSync(text);
    return true;
  }
}
