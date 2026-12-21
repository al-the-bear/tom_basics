/// The configuration's types as Dart declarations: JSON Schema (draft-07)
/// nodes the build files' schemas are written from (`buildkit
/// :config-schemas` writes them under `.tom/json-schema/buildkit/`).
///
/// Dart is the source: a section, a key or a rule's settings are declared
/// here, the JSON schemas are generated and committed, and editors keep
/// their completion from the generated files.
library;

/// One JSON Schema node. The fields are the keywords the build files'
/// schemas use; [toJson] writes them in one fixed order.
class SchemaNode {
  const SchemaNode({
    this.ref,
    this.description,
    this.type,
    this.enumValues,
    this.pattern,
    this.minLength,
    this.minimum,
    this.maximum,
    this.defaultValue,
    this.items,
    this.minItems,
    this.uniqueItems,
    this.properties,
    this.patternProperties,
    this.additionalProperties,
    this.propertyNames,
    this.required,
    this.minProperties,
    this.oneOf,
    this.anyOf,
    this.allOf,
    this.not,
  });

  /// `$ref`, e.g. `#/definitions/pipelines`.
  final String? ref;
  final String? description;

  /// A type name (`'object'`) or a list of them (`['object', 'null']`).
  final Object? type;
  final List<Object?>? enumValues;
  final String? pattern;
  final int? minLength;
  final num? minimum;
  final num? maximum;

  /// `default`; [hasDefault] says whether one is declared (it may be null).
  final Object? defaultValue;
  final SchemaNode? items;
  final int? minItems;
  final bool? uniqueItems;
  final Map<String, SchemaNode>? properties;
  final Map<String, SchemaNode>? patternProperties;

  /// `additionalProperties`: a `bool` or a [SchemaNode].
  final Object? additionalProperties;
  final SchemaNode? propertyNames;
  final List<String>? required;
  final int? minProperties;
  final List<SchemaNode>? oneOf;
  final List<SchemaNode>? anyOf;
  final List<SchemaNode>? allOf;
  final SchemaNode? not;

  /// The node as JSON Schema, keys in a fixed order.
  Map<String, Object?> toJson() => {
    r'$ref': ?ref,
    'description': ?description,
    'type': ?type,
    'enum': ?enumValues,
    'pattern': ?pattern,
    'minLength': ?minLength,
    'minimum': ?minimum,
    'maximum': ?maximum,
    if (defaultValue != null) 'default': defaultValue,
    if (items != null) 'items': items!.toJson(),
    'minItems': ?minItems,
    'uniqueItems': ?uniqueItems,
    if (properties != null)
      'properties': {
        for (final e in properties!.entries) e.key: e.value.toJson(),
      },
    if (patternProperties != null)
      'patternProperties': {
        for (final e in patternProperties!.entries) e.key: e.value.toJson(),
      },
    if (additionalProperties != null)
      'additionalProperties': switch (additionalProperties) {
        final SchemaNode n => n.toJson(),
        final other => other,
      },
    if (propertyNames != null) 'propertyNames': propertyNames!.toJson(),
    'required': ?required,
    'minProperties': ?minProperties,
    if (oneOf != null) 'oneOf': [for (final n in oneOf!) n.toJson()],
    if (anyOf != null) 'anyOf': [for (final n in anyOf!) n.toJson()],
    if (allOf != null) 'allOf': [for (final n in allOf!) n.toJson()],
    if (not != null) 'not': not!.toJson(),
  };
}

/// A schema document: its root node with its header and its definitions.
class SchemaDocument {
  const SchemaDocument({
    required this.fileName,
    required this.id,
    required this.title,
    required this.root,
    this.definitions = const {},
  });

  /// The file it is written to under `json-schema/buildkit/`.
  final String fileName;

  /// `$id`.
  final String id;
  final String title;

  /// The root node (its description, type and properties).
  final SchemaNode root;

  /// `definitions`, referenced as `#/definitions/<name>`.
  final Map<String, SchemaNode> definitions;

  /// The document as JSON Schema draft-07.
  Map<String, Object?> toJson() => {
    r'$schema': 'http://json-schema.org/draft-07/schema#',
    r'$id': id,
    'title': title,
    ...root.toJson(),
    if (definitions.isNotEmpty)
      'definitions': {
        for (final e in definitions.entries) e.key: e.value.toJson(),
      },
  };
}
