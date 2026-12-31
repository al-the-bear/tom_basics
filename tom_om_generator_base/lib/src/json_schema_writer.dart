/// Writing JSON Schema (draft 2020-12) from the read model.
library;

import 'dart:convert';

import 'object_model.dart';
import 'read_model.dart';
import 'vocabulary.dart';

/// The draft the writer writes.
const jsonSchemaDialect = 'https://json-schema.org/draft/2020-12/schema';

/// Where a model's schemas differ from the generic writing: subclass and
/// override what the model needs. The defaults read the object-model
/// vocabulary ([ConceptSpec], [FieldSpec]); for a model read with other rules
/// those fall back to their defaults (fields keyed by their Dart names,
/// optional, every concept closed).
class SchemaHooks {
  /// The default hooks.
  const SchemaHooks();

  /// Whether [field] of [owner] is written. Default: every field — a derived
  /// field (`@InverseOf`) too, since the files hold it; override to leave
  /// fields out.
  bool includeField(ModelClass owner, ModelField field) => true;

  /// The property name of [field] in the file. Default: its `@Field(key:)`,
  /// else its Dart name.
  String propertyKey(ModelClass owner, ModelField field) => field.spec.key;

  /// Whether [field] must be present and not null. Default: `@Field(required:)`.
  bool isRequired(ModelClass owner, ModelField field) => field.spec.required;

  /// Whether [owner] keeps unknown fields (`additionalProperties`). Default:
  /// `@Open`.
  bool isOpen(ModelClass owner) => owner.concept.open;

  /// The schema of a value of the opaque type [typeName] (see
  /// `ModelRules.isOpaqueType`). Default: any value.
  Map<String, Object?> opaqueSchema(String typeName) => {};

  /// The schema of a refined `@Field(type:)` [type] the writer does not know
  /// (it knows `date`, `date-time`, `time`, `uri`, `email`, written as a
  /// string with that `format`). Default: a string with [type] as its format.
  Map<String, Object?> refinedType(String type) => {
    'type': 'string',
    'format': type,
  };

  /// [schema], the written property schema of [field], with the model's own
  /// keywords added or changed. Default: as written.
  Map<String, Object?> fieldKeywords(
    ModelClass owner,
    ModelField field,
    Map<String, Object?> schema,
  ) => schema;

  /// [schema], the written object schema of [owner], with the model's own
  /// keywords. Default: as written.
  Map<String, Object?> classKeywords(
    ModelClass owner,
    Map<String, Object?> schema,
  ) => schema;

  /// [schema], the whole schema written for [root], with the model's own
  /// keywords. Default: as written.
  Map<String, Object?> rootKeywords(
    ModelClass root,
    Map<String, Object?> schema,
  ) => schema;
}

/// Writes JSON Schema (draft 2020-12) for the classes of a read model.
///
/// The schema of a root class describes its object at the top; every other
/// class it reaches is a `$defs` entry referenced by `$ref`, enums too.
/// Optional means omitted or null: an optional field admits `null` beside its
/// own type, a required one is in `required` and refuses null (a nullable
/// one, `@Field(nullable: true)`, admits it).
///
/// Deterministic: the same model and hooks give the same text — properties
/// and `required` in field declaration order, `$defs` sorted by name, keys in
/// a fixed order, two-space indentation, one trailing newline ([encode]).
class JsonSchemaWriter {
  /// A writer over [classes] and [enums], with the model's [hooks].
  JsonSchemaWriter(
    this.classes,
    this.enums, {
    this.hooks = const SchemaHooks(),
  });

  /// The model's classes by name.
  final Map<String, ModelClass> classes;

  /// The model's enums by name.
  final Map<String, ModelEnum> enums;

  /// The model's hooks.
  final SchemaHooks hooks;

  /// The schema of the root class [rootClass]: `$schema`, `$id` and title
  /// (its `@SchemaIdentity` unless [id] / [title] are given), its doc comment
  /// as `description`, the object's keywords, and `$defs` for everything it
  /// reaches. Throws an [ArgumentError] for an unknown class.
  Map<String, Object?> schemaFor(
    String rootClass, {
    String? id,
    String? title,
  }) {
    final root = classes[rootClass];
    if (root == null) {
      throw ArgumentError.value(
        rootClass,
        'rootClass',
        'not a class of the model',
      );
    }
    final defs = <String, Map<String, Object?>>{};
    final pending = <String>[];
    final object = _object(root, defs, pending);
    while (pending.isNotEmpty) {
      final name = pending.removeAt(0);
      if (defs.containsKey(name)) continue;
      final cls = classes[name];
      final enumType = enums[name];
      if (cls != null) {
        defs[name] = {}; // reserved before recursing: a cycle stops here
        defs[name] = _object(cls, defs, pending);
      } else if (enumType != null) {
        defs[name] = _enum(enumType);
      }
    }
    final concept = root.concept;
    final schemaId = id ?? concept.schemaId;
    final schema = <String, Object?>{
      r'$schema': jsonSchemaDialect,
      r'$id': ?schemaId,
      'title': title ?? rootClass,
      if (concept.schemaVersion != null)
        r'$comment': 'schema version ${concept.schemaVersion}',
      ...object,
      if (defs.isNotEmpty)
        r'$defs': {
          for (final name in defs.keys.toList()..sort()) name: defs[name],
        },
    };
    return hooks.rootKeywords(root, schema);
  }

  /// [schema] as JSON text: two-space indentation, one trailing newline.
  static String encode(Map<String, Object?> schema) =>
      '${const JsonEncoder.withIndent('  ').convert(schema)}\n';

  Map<String, Object?> _object(
    ModelClass cls,
    Map<String, Map<String, Object?>> defs,
    List<String> pending,
  ) {
    final concept = cls.concept;
    // A map root is its one map field's schema: no fixed properties.
    if (concept.mapRoot && cls.fields.length == 1 && cls.fields.single.isMap) {
      final map = _property(cls.fields.single, true, pending)
        ..remove('description');
      return hooks.classKeywords(cls, {
        if (cls.docComment.isNotEmpty) 'description': cls.docComment,
        ...map,
      });
    }
    final properties = <String, Object?>{};
    final patternProperties = <String, Object?>{};
    final required = <String>[];
    for (final field in cls.fields) {
      if (!hooks.includeField(cls, field)) continue;
      // Pattern keys are the object's own keys: their values' schema under
      // the pattern, the field's name never a key.
      final patternKeys = field.spec.patternKeys;
      if (patternKeys != null) {
        final map = _property(field, true, pending);
        patternProperties[patternKeys] = map['additionalProperties'] ?? {};
        continue;
      }
      final key = hooks.propertyKey(cls, field);
      final isRequired = hooks.isRequired(cls, field);
      if (isRequired) required.add(key);
      properties[key] = hooks.fieldKeywords(
        cls,
        field,
        _property(field, isRequired, pending),
      );
    }
    final rules = concept.rules;
    String keyOf(String name) =>
        [
          for (final f in cls.fields)
            if (f.name == name) hooks.propertyKey(cls, f),
        ].firstOrNull ??
        name;
    // At least one key of each `@AnyPresent` set: the first set as the
    // object's `anyOf`, any further set as an `allOf` entry of its own.
    List<Map<String, Object?>> anyOf(List<String> set) => [
      for (final f in set)
        {
          'required': [keyOf(f)],
        },
    ];
    final sets = concept.anyPresent;
    // Exactly one key of each `@OnePresent` set, written as `@AnyPresent`'s.
    final oneSets = concept.onePresent;
    // Each `@ListBound`: the first as the object's `if` / `then`, any
    // further one as an `allOf` entry.
    final bounds = [for (final b in concept.listBounds) _listBound(b, keyOf)];
    final allOf = [
      for (final r in rules) _rule(r, keyOf, pending),
      for (final set in sets.skip(1)) {'anyOf': anyOf(set)},
      for (final set in oneSets.skip(1)) {'oneOf': anyOf(set)},
      ...bounds.skip(1),
    ];
    final dependent = <String, List<String>>{};
    for (final d in concept.dependentRequired) {
      (dependent[keyOf(d.field)] ??= []).addAll([
        for (final r in d.requires) keyOf(r),
      ]);
    }
    return hooks.classKeywords(cls, {
      if (cls.docComment.isNotEmpty) 'description': cls.docComment,
      'type': 'object',
      'properties': properties,
      if (patternProperties.isNotEmpty) 'patternProperties': patternProperties,
      if (required.isNotEmpty) 'required': required,
      if (dependent.isNotEmpty) 'dependentRequired': dependent,
      'minProperties': ?concept.minProperties,
      'additionalProperties': hooks.isOpen(cls),
      if (sets.isNotEmpty) 'anyOf': anyOf(sets.first),
      if (oneSets.isNotEmpty) 'oneOf': anyOf(oneSets.first),
      if (bounds.isNotEmpty) ...bounds.first,
      if (concept.refuses.isNotEmpty)
        'not': {
          'anyOf': [for (final c in concept.refuses) _refused(c, keyOf)],
        },
      if (allOf.isNotEmpty) 'allOf': allOf,
    });
  }

  /// A `@Refuses` combination as the hand-kept schemas write it: `allOf` of
  /// `not: {required: [k]}` per key of a none-set, `anyOf` of `required` for
  /// an any-set, `required` for an all-set.
  static Map<String, Object?> _refused(
    List<KeySetSpec> combination,
    String Function(String field) keyOf,
  ) => {
    'allOf': [
      for (final s in combination)
        ...switch (s.kind) {
          KeySetKind.none => [
            for (final f in s.fields)
              {
                'not': {
                  'required': [keyOf(f)],
                },
              },
          ],
          KeySetKind.any => [
            {
              'anyOf': [
                for (final f in s.fields)
                  {
                    'required': [keyOf(f)],
                  },
              ],
            },
          ],
          KeySetKind.all => [
            {
              'required': [for (final f in s.fields) keyOf(f)],
            },
          ],
        },
    ],
  };

  /// A `@ListBound` as the hand-kept schemas write it: `if: {not: {required:
  /// [unless]}}, then: {properties: {list: {minItems}}}`.
  static Map<String, Object?> _listBound(
    ListBoundSpec bound,
    String Function(String field) keyOf,
  ) => {
    'if': {
      'not': {
        'required': [keyOf(bound.unlessPresent)],
      },
    },
    'then': {
      'properties': {
        keyOf(bound.field): {'minItems': bound.minItems},
      },
    },
  };

  /// A class rule as `if` / `then` / `else`: the condition on the tested
  /// key, the consequences (`required`, a key refused as `false`, a pattern,
  /// alternatives), `then: false` for a refused object.
  Map<String, Object?> _rule(
    WhenSpec rule,
    String Function(String field) keyOf,
    List<String> pending,
  ) {
    Map<String, Object?>? consequences(List<RequireSpec> list) {
      if (list.isEmpty) return null;
      final required = <String>[];
      final properties = <String, Object?>{};
      for (final r in list) {
        final key = keyOf(r.field);
        switch (r.kind) {
          case RequireKind.present:
            required.add(key);
          case RequireKind.absent:
            properties[key] = false;
          case RequireKind.pattern:
            properties[key] = {'pattern': r.pattern};
          case RequireKind.oneOf || RequireKind.anyOf:
            properties[key] = {
              r.kind.name: [
                for (final a in r.alternatives!.shapes) _shape(a, pending),
              ],
            };
        }
      }
      return {
        if (required.isNotEmpty) 'required': required,
        if (properties.isNotEmpty) 'properties': properties,
      };
    }

    final then = rule.refuse ? false : consequences(rule.then);
    final otherwise = consequences(rule.otherwise);
    return {
      'if': _condition(rule, keyOf(rule.field)),
      'then': ?then,
      'else': ?otherwise,
    };
  }

  /// The `if` of [rule] on [key]: the key required, and for a present test
  /// with a type its `type`, for equals its `const` (`enum` for several
  /// values), for contains an array that `contains` the value.
  static Map<String, Object?> _condition(WhenSpec rule, String key) {
    final values = rule.values;
    Map<String, Object?> match() =>
        values.length == 1 ? {'const': values.single} : {'enum': values};
    return {
      'required': [key],
      if (rule.test == ConditionTest.present && rule.ofType != null)
        'properties': {
          key: {'type': rule.ofType!.name},
        },
      if (rule.test == ConditionTest.equals) 'properties': {key: match()},
      if (rule.test == ConditionTest.contains)
        'properties': {
          key: {'type': 'array', 'contains': match()},
        },
    };
  }

  Map<String, Object?> _property(
    ModelField field,
    bool isRequired,
    List<String> pending,
  ) {
    final spec = field.spec;
    final doc = spec.doc ?? field.docComment;
    final Map<String, Object?> value;
    final alternatives = spec.alternatives;
    final union = spec.unionTypes;
    final when = spec.when;
    // A list holds its elements, a map its values: the rules below describe
    // one of them, and [contained] puts it in its container.
    Map<String, Object?> contained(Map<String, Object?> one) => field.isList
        ? {'type': 'array', 'items': one}
        : field.isMap
        ? {
            'type': 'object',
            'additionalProperties': one,
            if (spec.keyPattern != null)
              'propertyNames': {'pattern': spec.keyPattern},
          }
        : one;
    if (when != null) {
      final thenCls = classes[when.thenIs];
      final elseCls = classes[when.elseIs];
      String key = when.field;
      for (final c in [thenCls, elseCls]) {
        for (final f in c?.fields ?? const <ModelField>[]) {
          if (f.name == when.field) key = hooks.propertyKey(c!, f);
        }
      }
      Map<String, Object?>? ref(String? name) {
        if (name == null) return null;
        pending.add(name);
        return {r'$ref': '#/\$defs/$name'};
      }

      value = contained({
        'if': _condition(when, key),
        'then': ?ref(when.thenIs),
        'else': ?ref(when.elseIs),
      });
    } else if (union != null) {
      value = contained({
        'type': [for (final t in union) t.name],
      });
    } else if (alternatives != null) {
      value = contained({
        alternatives.kind.name: [
          for (final a in alternatives.shapes) _shape(a, pending),
        ],
      });
    } else if (field.listElementIsList) {
      // A list of lists: each element an array of the innermost type, with
      // the inner lists' element count.
      value = contained({
        'type': 'array',
        'minItems': ?spec.itemMinItems,
        'maxItems': ?spec.itemMaxItems,
        'items': _valueOf(
          field.innerElementTypeName ?? '',
          isEnum: field.innerElementIsEnum,
          isComplex: field.innerElementIsComplex,
          pending: pending,
        ),
      });
    } else if (field.isList) {
      value = contained(
        _valueOf(
          field.listElementTypeName ?? '',
          isEnum: field.listElementIsEnum,
          isComplex: field.listElementIsComplex,
          pending: pending,
        ),
      );
    } else if (field.isMap) {
      final valueType = stripNullable(field.mapValueTypeName ?? '');
      value = contained(
        valueType == 'Object' || valueType == 'dynamic'
            ? <String, Object?>{}
            : _valueOf(
                valueType,
                isEnum: field.mapValueIsEnum,
                isComplex: field.mapValueIsComplex,
                pending: pending,
              ),
      );
    } else if (spec.type != null) {
      value = _refined(spec.type!);
    } else {
      value = _valueOf(
        stripNullable(field.typeName),
        isEnum: field.isEnum,
        isComplex: field.isComplex,
        isOpaque: field.isOpaque,
        pending: pending,
      );
    }
    // A list's values, pattern and refused constant are its elements' (a
    // list of lists: its innermost ones'), a map's are its values'.
    final domain = spec.domain;
    if (domain != null || spec.pattern != null || spec.notConst != null) {
      void put(Map<String, Object?> on) {
        if (domain != null) on['enum'] = [...domain];
        if (spec.pattern != null) on['pattern'] = spec.pattern;
        if (spec.notConst != null) on['not'] = {'const': spec.notConst};
      }

      if (field.isMap && value['additionalProperties'] is Map) {
        final values = {
          ...value['additionalProperties'] as Map<String, Object?>,
        };
        put(values);
        value['additionalProperties'] = values;
      } else if (field.isList && value['items'] is Map) {
        final items = {...value['items'] as Map<String, Object?>};
        if (field.listElementIsList && items['items'] is Map) {
          final inner = {...items['items'] as Map<String, Object?>};
          put(inner);
          items['items'] = inner;
        } else {
          put(items);
        }
        value['items'] = items;
      } else {
        put(value);
      }
    }
    _valueKeywords(spec, value);
    if (spec.constValue != null) value['const'] = spec.constName;
    if (spec.mediaType != null) value['contentMediaType'] = spec.mediaType;
    // A map of nullable values (`Map<String, T?>`) admits null per value.
    final mapValue = stripNullable(field.mapValueTypeName ?? '');
    if (field.isMap &&
        (field.mapValueTypeName ?? '').endsWith('?') &&
        mapValue != 'Object' &&
        mapValue != 'dynamic' &&
        value['additionalProperties'] is Map) {
      value['additionalProperties'] = _nullable(
        value['additionalProperties'] as Map<String, Object?>,
      );
    }
    final schema = <String, Object?>{
      if (doc.isNotEmpty) 'description': doc,
      ...(isRequired && !spec.nullable ? value : _nullable(value)),
    };
    if (spec.defaultValue != null) {
      schema['default'] = _defaultOf(spec.defaultValue, field);
    }
    return schema;
  }

  /// The schema of one alternative: a `$ref` for a class or enum (queued in
  /// [pending]), an array of its element with its list keywords
  /// (`minItems`, `maxItems`, `not: {contains}` for a value it never holds,
  /// `if: {contains}` / `then: {maxItems}`, `uniqueItems`), a typed value
  /// with its values (`enum`), bounds and refused constant (`not: {const}`),
  /// or a `const`.
  Map<String, Object?> _shape(ShapeSpec s, List<String> pending) {
    Map<String, Object?> typed(String type) => {
      'type': type,
      if (s.values != null) 'enum': [...s.values!],
      'pattern': ?s.pattern,
      'minLength': ?s.minLength,
      'maxLength': ?s.maxLength,
      'minimum': ?s.minimum,
      'maximum': ?s.maximum,
      if (s.notConst != null) 'not': {'const': s.notConst},
    };
    return switch (s.kind) {
      ShapeKind.type => () {
        pending.add(s.target!);
        return <String, Object?>{r'$ref': '#/\$defs/${s.target}'};
      }(),
      ShapeKind.list => {
        'type': 'array',
        'minItems': ?s.minItems,
        'maxItems': ?s.maxItems,
        if (s.element != null) 'items': _shape(s.element!, pending),
        if (s.notContains != null)
          'not': {
            'contains': {'const': s.notContains},
          },
        if (s.whenContains != null) ...{
          'if': {
            'contains': {'const': s.whenContains},
          },
          'then': {'maxItems': s.maxItemsWhenContains},
        },
        if (s.unique) 'uniqueItems': true,
      },
      ShapeKind.string => typed('string'),
      ShapeKind.integer => typed('integer'),
      ShapeKind.number => typed('number'),
      ShapeKind.boolean => typed('boolean'),
      ShapeKind.constant => {'const': s.value},
    };
  }

  /// The value keywords of [spec] on [value]: `minimum` / `maximum`,
  /// `minLength` / `maxLength`, `minItems` / `maxItems`, `uniqueItems`,
  /// `minProperties`, and the element lengths and bounds on a list's
  /// `items`.
  static void _valueKeywords(FieldSpec spec, Map<String, Object?> value) {
    void put(Map<String, Object?> on, String keyword, Object? v) {
      if (v != null) on[keyword] = v;
    }

    put(value, 'minimum', spec.minimum);
    put(value, 'maximum', spec.maximum);
    put(value, 'minLength', spec.minLength);
    put(value, 'maxLength', spec.maxLength);
    put(value, 'minItems', spec.minItems);
    put(value, 'maxItems', spec.maxItems);
    if (spec.unique) value['uniqueItems'] = true;
    put(value, 'minProperties', spec.minProperties);
    if (spec.itemMinLength != null ||
        spec.itemMaxLength != null ||
        spec.itemMinimum != null ||
        spec.itemMaximum != null) {
      final items = {...value['items'] as Map<String, Object?>? ?? const {}};
      put(items, 'minLength', spec.itemMinLength);
      put(items, 'maxLength', spec.itemMaxLength);
      put(items, 'minimum', spec.itemMinimum);
      put(items, 'maximum', spec.itemMaximum);
      value['items'] = items;
    }
  }

  Map<String, Object?> _valueOf(
    String typeName, {
    required bool isEnum,
    required bool isComplex,
    bool isOpaque = false,
    required List<String> pending,
  }) {
    final base = stripNullable(typeName);
    // `Object` (or `dynamic`) holds any value: no class to reference.
    if (base == 'Object' || base == 'dynamic') return <String, Object?>{};
    if (isEnum || isComplex) {
      pending.add(base);
      return {r'$ref': '#/\$defs/$base'};
    }
    if (isOpaque) return {...hooks.opaqueSchema(base)};
    return switch (base) {
      'String' => {'type': 'string'},
      'int' => {'type': 'integer'},
      'double' || 'num' => {'type': 'number'},
      'bool' => {'type': 'boolean'},
      'DateTime' => {'type': 'string', 'format': 'date-time'},
      _ => {...hooks.opaqueSchema(base)},
    };
  }

  Map<String, Object?> _refined(String type) => switch (type) {
    'date' ||
    'date-time' ||
    'time' ||
    'uri' ||
    'email' => {'type': 'string', 'format': type},
    _ => {...hooks.refinedType(type)},
  };

  /// [value] admitting `null` too: a `type` gains `"null"`, a `$ref` or a
  /// schema without a type becomes `anyOf` with `{"type": "null"}`.
  static Map<String, Object?> _nullable(Map<String, Object?> value) {
    final type = value['type'];
    // A constant refuses null, so null is an alternative beside it.
    if (value.containsKey('const')) {
      return {
        'anyOf': [
          value,
          {'type': 'null'},
        ],
      };
    }
    if (type is List) {
      return {
        ...value,
        'type': [...type, if (!type.contains('null')) 'null'],
      };
    }
    if (type is String && !value.containsKey(r'$ref')) {
      final out = {
        ...value,
        'type': [type, 'null'],
      };
      if (out['enum'] case final List<Object?> e) out['enum'] = [...e, null];
      return out;
    }
    if (value.isEmpty) return value;
    return {
      'anyOf': [
        value,
        {'type': 'null'},
      ],
    };
  }

  static Map<String, Object?> _enum(ModelEnum e) => {
    if (e.docComment.isNotEmpty) 'description': e.docComment,
    'type': 'string',
    'enum': [...e.values],
    if (e.valueDocs.isNotEmpty)
      'x-enum-descriptions': {
        for (final v in e.values)
          if (e.valueDocs[v] != null) v: e.valueDocs[v],
      },
  };

  /// A default as the file holds it: an enum constant by its bare name.
  static Object? _defaultOf(Object? value, ModelField field) =>
      value is String && field.isEnum && value.contains('.')
      ? value.split('.').last
      : value;
}
