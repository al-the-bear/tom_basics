/// Checking a value against a [SchemaDocument]: the JSON Schema (draft-07)
/// keywords [SchemaNode] declares, so the model's JSON and every edit of a
/// build file can be held to the schemas written from the same declarations.
library;

import 'package:collection/collection.dart';
import 'package:yaml/yaml.dart';

import 'schema_node.dart';

/// One place where a value does not fit its schema.
class SchemaViolation {
  const SchemaViolation(this.pointer, this.message);

  /// Where, as a JSON Pointer (`/checks/settings/links.dead`); `` for the
  /// whole value.
  final String pointer;
  final String message;

  Map<String, Object> toJson() => {'pointer': pointer, 'message': message};

  @override
  bool operator ==(Object other) =>
      other is SchemaViolation &&
      other.pointer == pointer &&
      other.message == message;

  @override
  int get hashCode => Object.hash(pointer, message);

  @override
  String toString() => '${pointer.isEmpty ? '/' : pointer}: $message';
}

/// [value] (plain JSON, or what `package:yaml` reads) as plain JSON values:
/// maps with string keys, lists, scalars.
Object? plainJson(Object? value) => switch (value) {
  final YamlScalar s => plainJson(s.value),
  final Map<dynamic, dynamic> m => <String, Object?>{
    for (final e in m.entries) '${plainJson(e.key)}': plainJson(e.value),
  },
  final Iterable<dynamic> l => [for (final x in l) plainJson(x)],
  _ => value,
};

/// The places where [value] does not fit [document], in document order.
List<SchemaViolation> validateSchema(SchemaDocument document, Object? value) {
  final out = <SchemaViolation>[];
  _Validator(document).check(document.root, plainJson(value), '', out);
  return out;
}

/// The JSON Pointer segment of [key] (`~` and `/` escaped, RFC 6901).
String pointerSegment(Object key) =>
    '$key'.replaceAll('~', '~0').replaceAll('/', '~1');

class _Validator {
  _Validator(this.document);

  final SchemaDocument document;

  void check(
    SchemaNode node,
    Object? value,
    String at,
    List<SchemaViolation> out,
  ) {
    if (node.ref != null) {
      check(_resolve(node.ref!), value, at, out);
      return;
    }
    if (node.type != null && !_hasType(node.type!, value)) {
      out.add(SchemaViolation(at, 'expected ${_typeName(node.type!)}'));
      return;
    }
    if (node.enumValues != null &&
        !node.enumValues!.any(
          (e) => const DeepCollectionEquality().equals(e, value),
        )) {
      out.add(
        SchemaViolation(at, 'expected one of ${node.enumValues!.join(', ')}'),
      );
    }
    switch (value) {
      case final String s:
        _string(node, s, at, out);
      case final num n:
        _number(node, n, at, out);
      case final List<Object?> l:
        _list(node, l, at, out);
      case final Map<String, Object?> m:
        _map(node, m, at, out);
    }
    _combinators(node, value, at, out);
  }

  /// The node [ref] points at: `#/definitions/<name>`, followed by
  /// `properties/<key>` and `items` steps into it
  /// (`#/definitions/runnerTemplate/properties/build`).
  SchemaNode _resolve(String ref) {
    const prefix = '#/definitions/';
    SchemaNode? node;
    if (ref.startsWith(prefix)) {
      final steps = ref.substring(prefix.length).split('/');
      node = document.definitions[steps.first];
      for (var i = 1; node != null && i < steps.length; i++) {
        if (steps[i] == 'items') {
          node = node.items;
        } else if (steps[i] == 'properties' && i + 1 < steps.length) {
          node = node.properties?[steps[++i]];
        } else {
          node = null;
        }
      }
    }
    if (node == null) {
      throw StateError('${document.fileName}: unknown \$ref $ref');
    }
    return node;
  }

  void _string(
    SchemaNode node,
    String s,
    String at,
    List<SchemaViolation> out,
  ) {
    if (node.pattern != null && !RegExp(node.pattern!).hasMatch(s)) {
      out.add(SchemaViolation(at, '"$s" does not match ${node.pattern}'));
    }
    if (node.minLength != null && s.length < node.minLength!) {
      out.add(SchemaViolation(at, 'shorter than ${node.minLength}'));
    }
  }

  void _number(SchemaNode node, num n, String at, List<SchemaViolation> out) {
    if (node.minimum != null && n < node.minimum!) {
      out.add(SchemaViolation(at, '$n is below ${node.minimum}'));
    }
    if (node.maximum != null && n > node.maximum!) {
      out.add(SchemaViolation(at, '$n is above ${node.maximum}'));
    }
  }

  void _list(
    SchemaNode node,
    List<Object?> l,
    String at,
    List<SchemaViolation> out,
  ) {
    if (node.minItems != null && l.length < node.minItems!) {
      out.add(SchemaViolation(at, 'fewer than ${node.minItems} item(s)'));
    }
    if (node.uniqueItems == true) {
      final seen = <Object?>[];
      for (final x in l) {
        if (seen.any((y) => const DeepCollectionEquality().equals(x, y))) {
          out.add(SchemaViolation(at, 'item $x is repeated'));
          break;
        }
        seen.add(x);
      }
    }
    if (node.items != null) {
      for (var i = 0; i < l.length; i++) {
        check(node.items!, l[i], '$at/$i', out);
      }
    }
  }

  void _map(
    SchemaNode node,
    Map<String, Object?> m,
    String at,
    List<SchemaViolation> out,
  ) {
    for (final r in node.required ?? const <String>[]) {
      if (!m.containsKey(r)) out.add(SchemaViolation(at, 'missing "$r"'));
    }
    if (node.minProperties != null && m.length < node.minProperties!) {
      out.add(SchemaViolation(at, 'fewer than ${node.minProperties} key(s)'));
    }
    for (final e in m.entries) {
      final keyAt = '$at/${pointerSegment(e.key)}';
      if (node.propertyNames != null) {
        check(node.propertyNames!, e.key, keyAt, out);
      }
      var matched = false;
      final declared = node.properties?[e.key];
      if (declared != null) {
        matched = true;
        check(declared, e.value, keyAt, out);
      }
      for (final p in (node.patternProperties ?? const {}).entries) {
        if (RegExp(p.key).hasMatch(e.key)) {
          matched = true;
          check(p.value, e.value, keyAt, out);
        }
      }
      if (matched) continue;
      switch (node.additionalProperties) {
        case false:
          out.add(SchemaViolation(keyAt, 'key "${e.key}" is not declared'));
        case final SchemaNode extra:
          check(extra, e.value, keyAt, out);
      }
    }
  }

  void _combinators(
    SchemaNode node,
    Object? value,
    String at,
    List<SchemaViolation> out,
  ) {
    bool fits(SchemaNode n) {
      final probe = <SchemaViolation>[];
      check(n, value, at, probe);
      return probe.isEmpty;
    }

    for (final n in node.allOf ?? const <SchemaNode>[]) {
      check(n, value, at, out);
    }
    if (node.anyOf != null && !node.anyOf!.any(fits)) {
      out.add(SchemaViolation(at, 'fits none of the allowed forms (anyOf)'));
    }
    if (node.oneOf != null) {
      final count = node.oneOf!.where(fits).length;
      if (count != 1) {
        out.add(
          SchemaViolation(
            at,
            count == 0
                ? 'fits none of the allowed forms (oneOf)'
                : 'fits $count of the forms, exactly one is allowed (oneOf)',
          ),
        );
      }
    }
    if (node.not != null && fits(node.not!)) {
      out.add(SchemaViolation(at, 'fits a form that is not allowed (not)'));
    }
  }

  static bool _hasType(Object type, Object? value) => switch (type) {
    final List<Object?> types => types.any((t) => _hasType(t!, value)),
    'null' => value == null,
    'string' => value is String,
    'boolean' => value is bool,
    'integer' => value is int || (value is double && value == value.round()),
    'number' => value is num,
    'array' => value is List,
    'object' => value is Map,
    _ => true,
  };

  static String _typeName(Object type) =>
      type is List ? type.join(' or ') : '$type';
}
