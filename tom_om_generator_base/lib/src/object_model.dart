/// Reading the object-model vocabulary (`vocabulary.dart`) into typed specs:
/// [ObjectModelRules] puts a [ConceptSpec] on every class and a [FieldSpec] on
/// every field, and [validateObjectModel] checks them against the read model.
library;

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';

import 'model_rules.dart';
import 'read_model.dart';
import 'vocabulary.dart';

/// Where a concept's file lives (one read `@StoredIn`).
class StorageSpec {
  /// The file at [path] relative to [base], in [format], [tracked] or not;
  /// [name] names the location among several.
  const StorageSpec({
    required this.path,
    required this.base,
    required this.format,
    required this.tracked,
    this.name,
  });

  /// The location's name among the concept's locations (`own`, `archived`);
  /// null when unnamed.
  final String? name;

  /// The path pattern.
  final String path;

  /// The folder the path is relative to.
  final PathBase base;

  /// The storage format.
  final FileFormat format;

  /// Whether the file is under version control.
  final bool tracked;

  /// The `{placeholder}` names of [path], in order.
  List<String> get placeholders => [
    for (final m in RegExp(r'\{([A-Za-z_][A-Za-z0-9_]*)\}').allMatches(path))
      m.group(1)!,
  ];

  /// Whether the format gets a JSON schema: not Markdown entries, not a git
  /// ref.
  bool get hasSchemaFile =>
      format == FileFormat.yaml || format == FileFormat.json;
}

/// What the vocabulary says about a class (a concept).
class ConceptSpec {
  /// A concept's spec; the defaults are what a class without vocabulary
  /// annotations means: not stored, closed, every target.
  const ConceptSpec({
    this.model,
    this.formatMajor,
    this.locations = const [],
    this.writeMode,
    this.targets = const {...LanguageTarget.values},
    this.schemaId,
    this.schemaVersion,
    this.open = false,
    this.rules = const [],
    this.anyPresent = const [],
  });

  /// The model name, on the model's root class (`@ObjectModel`).
  final String? model;

  /// The format's major version, on the model's root class.
  final int? formatMajor;

  /// Every location of the concept (`@StoredIn`, repeatable), in declaration
  /// order; empty for a concept not stored on its own.
  final List<StorageSpec> locations;

  /// The concept's main location: the first of [locations]; null when not
  /// stored.
  StorageSpec? get storage => locations.firstOrNull;

  /// How a writer changes the file (`@WriteDiscipline`).
  final WriteMode? writeMode;

  /// The outputs it gets (`@Targets`); every target by default.
  final Set<LanguageTarget> targets;

  /// The generated schema's `$id` (`@SchemaIdentity`).
  final String? schemaId;

  /// The generated schema's version.
  final String? schemaVersion;

  /// Whether unknown fields are kept (`@Open`).
  final bool open;

  /// The conditional rules on the class's fields (`@When`), in declaration
  /// order.
  final List<WhenSpec> rules;

  /// The key sets of which at least one key is present (`@AnyPresent`,
  /// repeatable): each set the fields' Dart names, in declaration order.
  final List<List<String>> anyPresent;

  /// Whether the concept gets [target].
  bool generates(LanguageTarget target) => targets.contains(target);
}

/// A reference a field holds (the read `@RefersTo`).
class ReferenceSpec {
  /// References to records of [target], `<quest>/<id>` allowed when
  /// [crossQuest].
  const ReferenceSpec(this.target, {required this.crossQuest});

  /// The class name of the concept referred to.
  final String target;

  /// Whether a reference may name another quest's record.
  final bool crossQuest;
}

/// A derived field (the read `@InverseOf`).
class InverseSpec {
  /// The inverse of [field] of [concept].
  const InverseSpec(this.field, {required this.concept});

  /// The Dart name of the field it is the inverse of.
  final String field;

  /// The class name holding [field].
  final String concept;
}

/// What the vocabulary says about a field.
class FieldSpec {
  /// A field's spec; the defaults are what a field without vocabulary
  /// annotations means: keyed by its Dart name, optional.
  const FieldSpec({
    required this.key,
    this.required = false,
    this.type,
    this.pattern,
    this.defaultValue,
    this.values,
    this.doc,
    this.reference,
    this.inverse,
    this.minimum,
    this.maximum,
    this.minLength,
    this.maxLength,
    this.minItems,
    this.maxItems,
    this.itemMinLength,
    this.itemMaxLength,
    this.itemMinItems,
    this.itemMaxItems,
    this.alternatives,
    this.unionTypes,
    this.when,
    this.keyPattern,
    this.constValue,
    this.mediaType,
  });

  /// The key in the file.
  final String key;

  /// Whether the field must be present and not null.
  final bool required;

  /// The refined schema type, or null for the Dart type's.
  final String? type;

  /// The pattern a string value matches.
  final String? pattern;

  /// The value an absent field reads as.
  final Object? defaultValue;

  /// The allowed string values, when not a Dart enum.
  final List<String>? values;

  /// The documentation overriding the doc comment.
  final String? doc;

  /// The reference the field holds.
  final ReferenceSpec? reference;

  /// What the field is derived from.
  final InverseSpec? inverse;

  /// The smallest value of a number field.
  final num? minimum;

  /// The largest value of a number field.
  final num? maximum;

  /// The fewest characters of a string field.
  final int? minLength;

  /// The most characters of a string field.
  final int? maxLength;

  /// The fewest elements of a list field.
  final int? minItems;

  /// The most elements of a list field.
  final int? maxItems;

  /// The fewest characters of each element of a list of strings.
  final int? itemMinLength;

  /// The most characters of each element of a list of strings.
  final int? itemMaxLength;

  /// The fewest elements of each inner list of a list of lists.
  final int? itemMinItems;

  /// The most elements of each inner list of a list of lists.
  final int? itemMaxItems;

  /// The alternatives of the value (each element, for a list field):
  /// `@OneOf` or `@AnyOf`.
  final AlternativesSpec? alternatives;

  /// The JSON types of a union-typed value (`@UnionOf`).
  final List<JsonType>? unionTypes;

  /// The conditional choice of the value's class (each element's, for a
  /// list field): `@When` on the field, with `thenIs` / `elseIs`.
  final WhenSpec? when;

  /// The pattern every key of a map field matches.
  final String? keyPattern;

  /// The one value the field may hold; an enum constant as read
  /// (`Enum.value`, see [constName]).
  final Object? constValue;

  /// The media type of a string field's content.
  final String? mediaType;

  /// [constValue] as the file holds it: an enum constant by its bare name.
  Object? get constName {
    final v = constValue;
    return v is String && RegExp(r'^[A-Z]\w*\.\w+$').hasMatch(v)
        ? v.split('.').last
        : v;
  }

  /// Whether a writer keeps the field in step from the other side.
  bool get isDerived => inverse != null;
}

/// The [ModelRules] of a model written in the object-model vocabulary: every
/// class gets its [ConceptSpec] (`extras['concept']`), every field its
/// [FieldSpec] (`extras['field']`); read them with [ConceptOf.concept] and
/// [FieldSpecOf.spec].
///
/// Only annotations declared in this package are read as vocabulary, so a
/// model's own annotation of the same name is never mistaken for one. A model
/// needing more rules extends this class.
class ObjectModelRules extends ModelRules {
  /// The rules of the object-model vocabulary.
  const ObjectModelRules();

  /// The key of the [ConceptSpec] in [ModelClass.extras].
  static const conceptKey = 'concept';

  /// The key of the [FieldSpec] in [ModelField.extras].
  static const fieldKey = 'field';

  @override
  Map<String, Object?> classExtras(ClassContext context) {
    final all = _vocabularyAll(context.element.metadata, context.serialize);
    final args = {
      for (final MapEntry(:key, :value) in all.entries) key: value.last,
    };
    final model = args['ObjectModel'];
    final identity = args['SchemaIdentity'];
    final targets = args['Targets']?['targets'] as List?;
    return {
      conceptKey: ConceptSpec(
        model: model?['name'] as String?,
        formatMajor: model?['formatMajor'] as int?,
        locations: [
          for (final stored in all['StoredIn'] ?? const [])
            StorageSpec(
              path: stored['path'] as String,
              base: _enum(PathBase.values, stored['base'])!,
              format: _enum(FileFormat.values, stored['format'])!,
              tracked: stored['tracked'] as bool,
              name: stored['name'] as String?,
            ),
        ],
        writeMode: _enum(WriteMode.values, args['WriteDiscipline']?['mode']),
        targets: targets == null
            ? const {...LanguageTarget.values}
            : {for (final t in targets) _enum(LanguageTarget.values, t)!},
        schemaId: identity?['id'] as String?,
        schemaVersion: identity?['version'] as String?,
        open: args.containsKey('Open'),
        rules: [for (final w in all['When'] ?? const []) WhenSpec.read(w)],
        anyPresent: [
          for (final a in all['AnyPresent'] ?? const [])
            [for (final f in a['fields'] as List? ?? const []) '$f'],
        ],
      ),
    };
  }

  @override
  Map<String, Object?> fieldExtras(FieldContext context) {
    final args = _vocabulary(context.element.metadata, context.serialize);
    final field = args['Field'] ?? const {};
    final refersTo = args['RefersTo'];
    final inverseOf = args['InverseOf'];
    final oneOf = args['OneOf'];
    final anyOf = args['AnyOf'];
    final unionOf = args['UnionOf'];
    final when = args['When'];
    return {
      fieldKey: FieldSpec(
        key: field['key'] as String? ?? context.name,
        required: field['required'] as bool? ?? false,
        type: field['type'] as String?,
        pattern: field['pattern'] as String?,
        defaultValue: field['defaultValue'],
        values: (field['values'] as List?)?.cast<String>(),
        doc: field['doc'] as String?,
        minimum: field['minimum'] as num?,
        maximum: field['maximum'] as num?,
        minLength: field['minLength'] as int?,
        maxLength: field['maxLength'] as int?,
        minItems: field['minItems'] as int?,
        maxItems: field['maxItems'] as int?,
        itemMinLength: field['itemMinLength'] as int?,
        itemMaxLength: field['itemMaxLength'] as int?,
        itemMinItems: field['itemMinItems'] as int?,
        itemMaxItems: field['itemMaxItems'] as int?,
        alternatives: oneOf != null
            ? AlternativesSpec.read(
                AlternativeKind.oneOf,
                oneOf['alternatives'],
                twice: anyOf != null,
              )
            : anyOf != null
            ? AlternativesSpec.read(
                AlternativeKind.anyOf,
                anyOf['alternatives'],
              )
            : null,
        when: when == null ? null : WhenSpec.read(when),
        keyPattern: field['keyPattern'] as String?,
        constValue: field['constValue'],
        mediaType: field['mediaType'] as String?,
        unionTypes: unionOf == null
            ? null
            : [
                for (final t in unionOf['types'] as List? ?? const [])
                  ?_enum(JsonType.values, t),
              ],
        reference: refersTo == null
            ? null
            : ReferenceSpec(
                refersTo['target'] as String,
                crossQuest: refersTo['crossQuest'] as bool,
              ),
        inverse: inverseOf == null
            ? null
            : InverseSpec(
                inverseOf['field'] as String,
                concept: inverseOf['concept'] as String? ?? context.className,
              ),
      ),
    };
  }

  /// The vocabulary annotations of [metadata], by class name, each with its
  /// arguments serialized (enums qualified); the last of a repeated one (see
  /// [_vocabularyAll]).
  static Map<String, Map<String, Object?>> _vocabulary(
    Metadata metadata,
    ConstantSerializer serialize,
  ) => {
    for (final MapEntry(:key, :value) in _vocabularyAll(
      metadata,
      serialize,
    ).entries)
      key: value.last,
  };

  /// Every vocabulary annotation of [metadata], by class name, in
  /// declaration order: a repeatable one (`@When`) once per occurrence.
  static Map<String, List<Map<String, Object?>>> _vocabularyAll(
    Metadata metadata,
    ConstantSerializer serialize,
  ) {
    final out = <String, List<Map<String, Object?>>>{};
    for (final annotation in metadata.annotations) {
      final element = annotation.element;
      if (element is! ConstructorElement) continue;
      final owner = element.enclosingElement;
      if (!_isVocabulary(owner)) continue;
      final value = annotation.computeConstantValue();
      if (value == null) continue;
      (out[owner.name!] ??= []).add({
        for (final field in owner.fields)
          if (!field.isStatic && field.name != null)
            field.name!: _read(
              value.getField(field.name!),
              field.name!,
              serialize,
            ),
      });
    }
    return out;
  }

  static Object? _read(
    DartObject? v,
    String path,
    ConstantSerializer serialize,
  ) => v == null || v.isNull ? null : serialize(v, path);

  static bool _isVocabulary(InterfaceElement owner) =>
      owner.library.uri.toString() ==
      'package:tom_om_generator_base/src/vocabulary.dart';

  static T? _enum<T extends Enum>(List<T> values, Object? qualified) {
    if (qualified is! String) return null;
    return values.byName(qualified.split('.').last);
  }
}

/// The [ConceptSpec] [ObjectModelRules] put on a class.
extension ConceptOf on ModelClass {
  /// The concept's spec; the defaults for a class read with other rules.
  ConceptSpec get concept =>
      extras[ObjectModelRules.conceptKey] as ConceptSpec? ??
      const ConceptSpec();
}

/// The [FieldSpec] [ObjectModelRules] put on a field.
extension FieldSpecOf on ModelField {
  /// The field's spec; keyed by its Dart name for a field read with other
  /// rules.
  FieldSpec get spec =>
      extras[ObjectModelRules.fieldKey] as FieldSpec? ?? FieldSpec(key: name);
}

/// A problem [validateObjectModel] found in a definition.
class ObjectModelFinding {
  /// The finding [code] at [location] (`Class` or `Class.field`), with
  /// [message].
  const ObjectModelFinding(this.code, this.location, this.message);

  /// What kind of problem: `referenceUnknown`, `inverseUnknown`,
  /// `patternInvalid`, `defaultOutsideDomain`, `valuesOnEnum`,
  /// `targetsEmpty`, `keyTwice`, `formatMajorTwice`, `storageWithoutWrite`,
  /// `keywordNotApplicable`, `minimumAboveMaximum`, `alternativesEmpty`,
  /// `alternativesTwice`, `alternativeUnknown`, `alternativesIndistinct`,
  /// `unionEmpty`, `unionNotObject`, `unionWithAlternatives`,
  /// `whenUnknownField`, `whenEmpty`, `whenContainsNotList`,
  /// `whenTypeUnknown`, `whenOfTypeImpossible`, `mapKeyNotString`,
  /// `keyPatternNotMap`, `constOutsideType`, `mediaTypeNotString`,
  /// `mediaTypeInvalid`, `locationNameTwice`, `locationFormatsDiffer`,
  /// `anyPresentTooFew`, `anyPresentUnknownField`, `anyPresentRequired`,
  /// `listConditionIncomplete`, `listTooDeep`.
  final String code;

  /// The class, or class and field.
  final String location;

  /// What is wrong.
  final String message;

  @override
  String toString() => '$code at $location: $message';
}

/// The problems of a definition read with [ObjectModelRules]: references and
/// inverses that name nothing, patterns that do not compile, defaults outside
/// their domain, a values list on an enum field, a concept with no target, a
/// key used twice in one concept, two format majors, a stored concept
/// without a write discipline, a value keyword (`minimum`, `minLength`,
/// `minItems`, `itemMinLength` and their maxima) on a field it does not apply
/// to, a minimum above its maximum, alternatives that are empty, given
/// twice (`@OneOf` and `@AnyOf`), name no class or enum of the model, or (for
/// `@OneOf`) cannot be told apart ([discriminate]), and a union type that is
/// empty, on a field not typed `Object`, or beside alternatives, and
/// conditional rules (`@When`) naming a field the class lacks, without a
/// consequence, testing `contains` on a field that is no list, or choosing a
/// class the model lacks, a map whose key is no `String`, a key pattern on a
/// field that is no map, a constant outside its field's type, and a media
/// type on a field that is no string or not of the form `type/subtype`, and
/// a concept with two locations of one name (unnamed counts as one name) or
/// locations of different formats, an `@AnyPresent` set of fewer than two
/// fields, naming a field the class lacks or a required one, a list
/// alternative whose `whenContains` and `maxItemsWhenContains` do not come
/// together (or whose element bounds are crossed, or constants no scalar),
/// a type test (`@When.present(ofType:)`) the tested field can never meet,
/// an inner-list count (`itemMinItems`) on a field that is no list of
/// lists, and a list nested deeper than a list of lists. Empty when the
/// definition is consistent.
List<ObjectModelFinding> validateObjectModel(
  Map<String, ModelClass> classes,
  Map<String, ModelEnum> enums,
) {
  final findings = <ObjectModelFinding>[];
  void find(String code, String location, String message) =>
      findings.add(ObjectModelFinding(code, location, message));

  final majors = <int>{};
  for (final cls in classes.values) {
    final concept = cls.concept;
    if (concept.formatMajor != null) majors.add(concept.formatMajor!);
    if (concept.targets.isEmpty) {
      find('targetsEmpty', cls.name, 'a concept generated for no target');
    }
    _checkLocations(cls, find);
    if (concept.storage != null && concept.writeMode == null) {
      find(
        'storageWithoutWrite',
        cls.name,
        'a stored concept names no write discipline',
      );
    }
    for (final rule in concept.rules) {
      _checkClassWhen(rule, cls, classes, enums, find);
    }
    for (final set in concept.anyPresent) {
      _checkAnyPresent(set, cls, find);
    }
    final keys = <String>{};
    for (final field in cls.fields) {
      final at = '${cls.name}.${field.name}';
      final spec = field.spec;
      if (!keys.add(spec.key)) {
        find('keyTwice', at, 'the key "${spec.key}" is used twice');
      }
      final reference = spec.reference;
      if (reference != null && !classes.containsKey(reference.target)) {
        find(
          'referenceUnknown',
          at,
          'refers to ${reference.target}, not a class of the model',
        );
      }
      final inverse = spec.inverse;
      if (inverse != null &&
          !(classes[inverse.concept]?.fields.any(
                (f) => f.name == inverse.field,
              ) ??
              false)) {
        find(
          'inverseUnknown',
          at,
          'the inverse of ${inverse.concept}.${inverse.field}, which does not exist',
        );
      }
      if (spec.pattern != null) {
        try {
          RegExp(spec.pattern!);
        } on FormatException catch (e) {
          find(
            'patternInvalid',
            at,
            'the pattern does not compile: ${e.message}',
          );
        }
      }
      if (spec.values != null && (field.isEnum || field.listElementIsEnum)) {
        find('valuesOnEnum', at, 'a values list on a field typed by an enum');
      }
      _checkValueKeywords(field, spec, at, find);
      _checkListDepth(field, at, find);
      _checkMapConstMedia(field, spec, at, find);
      _checkAlternatives(field, spec, at, classes, enums, find);
      if (spec.when != null) _checkFieldWhen(spec.when!, at, classes, find);
      for (final s in spec.alternatives?.shapes ?? const <ShapeSpec>[]) {
        _checkShape(s, at, find);
      }
      final domain = spec.values ?? (field.isEnum ? field.enumValues : null);
      final dflt = spec.defaultValue;
      if (dflt != null && domain != null) {
        final name = dflt is String ? dflt.split('.').last : '$dflt';
        if (!domain.contains(name)) {
          find(
            'defaultOutsideDomain',
            at,
            'the default $dflt is not one of $domain',
          );
        }
      }
    }
  }
  if (majors.length > 1) {
    find(
      'formatMajorTwice',
      '(model)',
      'the definition states format majors ${majors.toList()..sort()}',
    );
  }
  return findings;
}

const _numberTypes = {'int', 'double', 'num'};

/// The value keywords of [spec] against the type of [field]: each only where
/// it applies (numbers, strings, lists, the strings of a list), and no
/// minimum above its maximum.
void _checkValueKeywords(
  ModelField field,
  FieldSpec spec,
  String at,
  void Function(String code, String location, String message) find,
) {
  final base = stripNullable(field.typeName);
  final element = stripNullable(field.listElementTypeName ?? '');
  final isNumber = !field.isList && _numberTypes.contains(base);
  final isString = !field.isList && base == 'String';
  final isStringList = field.isList && element == 'String';
  void applies(String keyword, Object? value, bool ok, String what) {
    if (value != null && !ok) {
      find(
        'keywordNotApplicable',
        at,
        '`$keyword` applies to $what, not to ${field.typeName}',
      );
    }
  }

  applies('minimum', spec.minimum, isNumber, 'a number field');
  applies('maximum', spec.maximum, isNumber, 'a number field');
  applies('minLength', spec.minLength, isString, 'a string field');
  applies('maxLength', spec.maxLength, isString, 'a string field');
  applies('minItems', spec.minItems, field.isList, 'a list field');
  applies('maxItems', spec.maxItems, field.isList, 'a list field');
  applies(
    'itemMinLength',
    spec.itemMinLength,
    isStringList,
    'a list of strings',
  );
  applies(
    'itemMaxLength',
    spec.itemMaxLength,
    isStringList,
    'a list of strings',
  );
  applies(
    'itemMinItems',
    spec.itemMinItems,
    field.listElementIsList,
    'a list of lists',
  );
  applies(
    'itemMaxItems',
    spec.itemMaxItems,
    field.listElementIsList,
    'a list of lists',
  );

  void ordered(String name, num? min, num? max) {
    if (min != null && max != null && min > max) {
      find(
        'minimumAboveMaximum',
        at,
        'the minimum $min of $name is above its maximum $max',
      );
    }
  }

  ordered('the value', spec.minimum, spec.maximum);
  ordered('the length', spec.minLength, spec.maxLength);
  ordered('the elements', spec.minItems, spec.maxItems);
  ordered('the element length', spec.itemMinLength, spec.itemMaxLength);
  ordered('the inner lists', spec.itemMinItems, spec.itemMaxItems);
}

/// A list nested more than two levels deep (`List<List<List<T>>>`): the
/// schema writer and the emitters type a list of lists, no deeper.
void _checkListDepth(
  ModelField field,
  String at,
  void Function(String code, String location, String message) find,
) {
  if (field.listDepth > 2) {
    find(
      'listTooDeep',
      at,
      '${field.typeName} nests ${field.listDepth} lists; a list of lists is '
          'the deepest',
    );
  }
}

/// A list alternative's keywords (and its element's, recursively): no
/// minimum above its maximum, `whenContains` and `maxItemsWhenContains`
/// together, and its constants a string, number or boolean.
void _checkShape(
  ShapeSpec s,
  String at,
  void Function(String code, String location, String message) find,
) {
  if (s.minItems != null && s.maxItems != null && s.minItems! > s.maxItems!) {
    find(
      'minimumAboveMaximum',
      at,
      'the minimum ${s.minItems} of the elements of ${s.label} is above its '
          'maximum ${s.maxItems}',
    );
  }
  if ((s.whenContains == null) != (s.maxItemsWhenContains == null)) {
    find(
      'listConditionIncomplete',
      at,
      '${s.label}: `whenContains` and `maxItemsWhenContains` go together',
    );
  }
  for (final (name, c) in [
    ('notContains', s.notContains),
    ('whenContains', s.whenContains),
  ]) {
    if (c != null && c is! String && c is! num && c is! bool) {
      find(
        'constOutsideType',
        at,
        '${s.label}: `$name` is $c, not a string, number or boolean',
      );
    }
  }
  if (s.element != null) _checkShape(s.element!, at, find);
}

/// An `@AnyPresent` set of [cls]: two fields or more, each a field of the
/// class and none required (a required one would make the rule always
/// hold).
void _checkAnyPresent(
  List<String> set,
  ModelClass cls,
  void Function(String code, String location, String message) find,
) {
  final at = '${cls.name}.@AnyPresent(${set.join(', ')})';
  if (set.length < 2) {
    find(
      'anyPresentTooFew',
      at,
      'a key set of ${set.length}: name two or more',
    );
  }
  for (final name in set) {
    final field = cls.fields.where((f) => f.name == name).firstOrNull;
    if (field == null) {
      find(
        'anyPresentUnknownField',
        at,
        'names $name, which ${cls.name} lacks',
      );
    } else if (field.spec.required) {
      find(
        'anyPresentRequired',
        at,
        '$name is required, so the set is always met',
      );
    }
  }
}

/// Whether a field's alternatives are exclusive (`@OneOf`) or may overlap
/// (`@AnyOf`).
enum AlternativeKind {
  /// Exactly one alternative holds.
  oneOf,

  /// At least one alternative holds.
  anyOf,
}

/// One alternative as read: a class or enum of the model ([target]), or a
/// shape of its own (the read [Shape]).
class ShapeSpec {
  /// An alternative of [kind].
  const ShapeSpec(
    this.kind, {
    this.target,
    this.element,
    this.minimum,
    this.maximum,
    this.pattern,
    this.minLength,
    this.maxLength,
    this.value,
    this.minItems,
    this.maxItems,
    this.unique = false,
    this.notContains,
    this.whenContains,
    this.maxItemsWhenContains,
  });

  /// A class or enum alternative, by its name.
  const ShapeSpec.type(String this.target)
    : kind = ShapeKind.type,
      element = null,
      minimum = null,
      maximum = null,
      pattern = null,
      minLength = null,
      maxLength = null,
      value = null,
      minItems = null,
      maxItems = null,
      unique = false,
      notContains = null,
      whenContains = null,
      maxItemsWhenContains = null;

  /// [raw] as the reader serialized it: a class or enum name (a `Type`
  /// argument) or the JSON object of a [Shape].
  factory ShapeSpec.read(Object? raw) {
    if (raw is! Map) return ShapeSpec.type('$raw');
    final kind =
        ObjectModelRules._enum(ShapeKind.values, raw['kind']) ?? ShapeKind.type;
    return ShapeSpec(
      kind,
      target: raw['of'] as String?,
      element: raw['element'] == null ? null : ShapeSpec.read(raw['element']),
      minimum: raw['minimum'] as num?,
      maximum: raw['maximum'] as num?,
      pattern: raw['pattern'] as String?,
      minLength: raw['minLength'] as int?,
      maxLength: raw['maxLength'] as int?,
      value: raw['value'],
      minItems: raw['minItems'] as int?,
      maxItems: raw['maxItems'] as int?,
      unique: raw['unique'] as bool? ?? false,
      notContains: raw['notContains'],
      whenContains: raw['whenContains'],
      maxItemsWhenContains: raw['maxItemsWhenContains'] as int?,
    );
  }

  /// What the alternative is.
  final ShapeKind kind;

  /// The class or enum of a [ShapeKind.type] alternative.
  final String? target;

  /// The elements of a [ShapeKind.list] alternative.
  final ShapeSpec? element;

  /// The smallest number.
  final num? minimum;

  /// The largest number.
  final num? maximum;

  /// The pattern of a string.
  final String? pattern;

  /// The fewest characters of a string.
  final int? minLength;

  /// The most characters of a string.
  final int? maxLength;

  /// The constant of a [ShapeKind.constant] alternative.
  final Object? value;

  /// The fewest elements of a list alternative.
  final int? minItems;

  /// The most elements of a list alternative.
  final int? maxItems;

  /// Whether a list alternative's elements are unique.
  final bool unique;

  /// A value a list alternative never holds.
  final Object? notContains;

  /// A value that limits a list alternative holding it to
  /// [maxItemsWhenContains] elements.
  final Object? whenContains;

  /// The most elements of a list alternative holding [whenContains].
  final int? maxItemsWhenContains;

  /// A short name for messages: the class, `list of …`, `integer`, `"last"`.
  String get label => switch (kind) {
    ShapeKind.type => '$target',
    ShapeKind.list => 'list of ${element?.label}',
    ShapeKind.constant => value is String ? '"$value"' : '$value',
    _ => kind.name,
  };
}

/// A field's alternatives: [kind] and the [shapes] in declaration order.
class AlternativesSpec {
  /// The alternatives of [kind].
  const AlternativesSpec(this.kind, this.shapes, {this.twice = false});

  /// The serialized `alternatives` argument [raw] of `@OneOf` / `@AnyOf`;
  /// [twice] records that the field carries both.
  factory AlternativesSpec.read(
    AlternativeKind kind,
    Object? raw, {
    bool twice = false,
  }) => AlternativesSpec(kind, [
    for (final a in raw as List? ?? const []) ShapeSpec.read(a),
  ], twice: twice);

  /// Exclusive or overlapping.
  final AlternativeKind kind;

  /// The alternatives.
  final List<ShapeSpec> shapes;

  /// Whether the field carries both `@OneOf` and `@AnyOf` (only the `@OneOf`
  /// is kept).
  final bool twice;
}

/// How a reader recognises one alternative of a value: by its [jsonType], and
/// among alternatives of the same JSON type by the [requiredKeys] only this
/// class requires, or by its constant [value]. [distinct] is false when the
/// alternative cannot be told from another of the same JSON type.
class AlternativeDiscriminator {
  /// The discriminator of [shape].
  const AlternativeDiscriminator(
    this.shape,
    this.jsonType, {
    this.requiredKeys = const [],
    this.distinct = true,
  });

  /// The alternative.
  final ShapeSpec shape;

  /// The JSON type its values have.
  final JsonType jsonType;

  /// The required keys of a class alternative that no other class
  /// alternative of the field requires, in declaration order.
  final List<String> requiredKeys;

  /// Whether a reader can tell it from every other alternative.
  final bool distinct;

  /// The constant of a constant alternative.
  Object? get value => shape.kind == ShapeKind.constant ? shape.value : null;
}

/// How a reader tells the alternatives of [spec] apart, one discriminator per
/// alternative in order: the JSON type first; alternatives sharing one are
/// told apart by a constant's value (a constant beside a non-constant of its
/// type is tried first) or, for classes, by a required key the others lack.
/// A number and an integer, two non-constant strings (patterns cannot be
/// compared), two enums, or classes without a key of their own are not
/// distinct. A generator emits its typed reader from these.
List<AlternativeDiscriminator> discriminate(
  AlternativesSpec spec,
  Map<String, ModelClass> classes,
  Map<String, ModelEnum> enums,
) {
  JsonType typeOf(ShapeSpec s) => switch (s.kind) {
    ShapeKind.type =>
      enums.containsKey(s.target) ? JsonType.string : JsonType.object,
    ShapeKind.list => JsonType.array,
    ShapeKind.string => JsonType.string,
    ShapeKind.integer => JsonType.integer,
    ShapeKind.number => JsonType.number,
    ShapeKind.boolean => JsonType.boolean,
    ShapeKind.constant => switch (s.value) {
      String() => JsonType.string,
      int() => JsonType.integer,
      num() => JsonType.number,
      _ => JsonType.boolean,
    },
  };
  bool overlap(JsonType a, JsonType b) =>
      a == b || {a, b}.containsAll(const {JsonType.integer, JsonType.number});
  List<String> required(ShapeSpec s) => [
    for (final f in classes[s.target]?.fields ?? const <ModelField>[])
      if (f.spec.required) f.spec.key,
  ];

  final shapes = spec.shapes;
  final types = [for (final s in shapes) typeOf(s)];
  return [
    for (var i = 0; i < shapes.length; i++)
      () {
        final s = shapes[i];
        final isClass = s.kind == ShapeKind.type && types[i] == JsonType.object;
        final own = isClass ? required(s) : const <String>[];
        final unique = [
          for (final k in own)
            if (![
              for (var j = 0; j < shapes.length; j++)
                if (j != i &&
                    shapes[j].kind == ShapeKind.type &&
                    types[j] == JsonType.object)
                  ...required(shapes[j]),
            ].contains(k))
              k,
        ];
        var distinct = true;
        for (var j = 0; j < shapes.length; j++) {
          if (j == i || !overlap(types[i], types[j])) continue;
          final o = shapes[j];
          final constants =
              s.kind == ShapeKind.constant || o.kind == ShapeKind.constant;
          if (constants) {
            if (s.kind == ShapeKind.constant &&
                o.kind == ShapeKind.constant &&
                s.value == o.value) {
              distinct = false;
            }
            continue;
          }
          if (isClass && o.kind == ShapeKind.type && unique.isNotEmpty) {
            continue;
          }
          distinct = false;
        }
        return AlternativeDiscriminator(
          s,
          types[i],
          requiredKeys: unique,
          distinct: distinct,
        );
      }(),
  ];
}

/// The alternatives and the union type of [spec]: not empty, not both, naming
/// classes and enums of the model, a `@OneOf` told apart, a union on an
/// `Object` field.
void _checkAlternatives(
  ModelField field,
  FieldSpec spec,
  String at,
  Map<String, ModelClass> classes,
  Map<String, ModelEnum> enums,
  void Function(String code, String location, String message) find,
) {
  final alternatives = spec.alternatives;
  if (alternatives != null) {
    if (alternatives.twice) {
      find('alternativesTwice', at, 'both @OneOf and @AnyOf on one field');
    }
    if (alternatives.shapes.isEmpty) {
      find('alternativesEmpty', at, 'alternatives that list nothing');
    }
    var allKnown = true;
    void known(ShapeSpec s) {
      if (s.kind == ShapeKind.type &&
          !classes.containsKey(s.target) &&
          !enums.containsKey(s.target)) {
        allKnown = false;
        find(
          'alternativeUnknown',
          at,
          'the alternative ${s.target} is no class or enum of the model',
        );
      }
      if (s.element != null) known(s.element!);
    }

    alternatives.shapes.forEach(known);
    // An unknown alternative is reported once, not also as indistinct.
    if (alternatives.kind == AlternativeKind.oneOf && allKnown) {
      final blurred = [
        for (final d in discriminate(alternatives, classes, enums))
          if (!d.distinct) d.shape.label,
      ];
      if (blurred.isNotEmpty) {
        find(
          'alternativesIndistinct',
          at,
          'a reader cannot tell ${blurred.join(', ')} apart',
        );
      }
    }
  }
  final union = spec.unionTypes;
  if (union != null) {
    if (union.isEmpty) find('unionEmpty', at, 'a union of no types');
    final holder = field.isMap
        ? stripNullable(field.mapValueTypeName ?? '')
        : field.isList
        ? ''
        : stripNullable(field.typeName);
    if (holder != 'Object') {
      find(
        'unionNotObject',
        at,
        'a union type on a field typed ${field.typeName}, not Object '
            '(or a map of Object values)',
      );
    }
    if (alternatives != null) {
      find('unionWithAlternatives', at, 'a union type beside alternatives');
    }
  }
}

/// One consequence of a conditional rule, as read (`Require`).
class RequireSpec {
  /// [kind] of [field] (its Dart name).
  const RequireSpec(this.kind, this.field, {this.pattern, this.alternatives});

  /// A serialized `Require` [raw].
  factory RequireSpec.read(Map<Object?, Object?> raw) {
    final kind =
        ObjectModelRules._enum(RequireKind.values, raw['kind']) ??
        RequireKind.present;
    return RequireSpec(
      kind,
      '${raw['field']}',
      pattern: raw['pattern'] as String?,
      alternatives: raw['alternatives'] == null
          ? null
          : AlternativesSpec.read(
              kind == RequireKind.anyOf
                  ? AlternativeKind.anyOf
                  : AlternativeKind.oneOf,
              raw['alternatives'],
            ),
    );
  }

  /// What it asks.
  final RequireKind kind;

  /// The field (Dart name).
  final String field;

  /// The pattern of a pattern consequence.
  final String? pattern;

  /// The alternatives of a oneOf / anyOf consequence.
  final AlternativesSpec? alternatives;
}

/// A conditional rule, as read (`@When`): the condition ([test] on [field]
/// with [value]) and its consequences, or the classes it chooses between.
class WhenSpec {
  /// A rule testing [field].
  const WhenSpec(
    this.test,
    this.field, {
    this.value,
    this.then = const [],
    this.otherwise = const [],
    this.refuse = false,
    this.thenIs,
    this.elseIs,
    this.ofType,
  });

  /// A serialized `@When` [raw].
  factory WhenSpec.read(Map<Object?, Object?> raw) {
    List<RequireSpec> list(Object? l) => [
      for (final r in l as List? ?? const [])
        if (r is Map) RequireSpec.read(r),
    ];
    return WhenSpec(
      ObjectModelRules._enum(ConditionTest.values, raw['test']) ??
          ConditionTest.present,
      '${raw['field']}',
      value: raw['value'],
      then: list(raw['then']),
      otherwise: list(raw['otherwise']),
      refuse: raw['refuse'] as bool? ?? false,
      thenIs: raw['thenIs'] as String?,
      elseIs: raw['elseIs'] as String?,
      ofType: ObjectModelRules._enum(JsonType.values, raw['ofType']),
    );
  }

  /// What the condition tests.
  final ConditionTest test;

  /// The field it tests (Dart name).
  final String field;

  /// The value of an equals or contains condition: one value, or for
  /// contains a list of values any of which is enough. An enum constant
  /// written as `Enum.value` stands for `value`.
  final Object? value;

  /// The consequences when it holds.
  final List<RequireSpec> then;

  /// The consequences when it does not.
  final List<RequireSpec> otherwise;

  /// Whether a value it holds for is refused.
  final bool refuse;

  /// On a field: the class of a value it holds for.
  final String? thenIs;

  /// On a field: the class of any other value.
  final String? elseIs;

  /// The JSON type a present condition also tests the value for; null for
  /// any value.
  final JsonType? ofType;

  /// The values tested for, bare (an enum constant by its name): one for
  /// equals, one or more for contains, none for present.
  List<Object?> get values {
    Object? bare(Object? v) =>
        v is String && RegExp(r'^[A-Z]\w*\.\w+$').hasMatch(v)
        ? v.split('.').last
        : v;
    return switch (value) {
      null => const [],
      final List<Object?> l => [for (final v in l) bare(v)],
      final v => [bare(v)],
    };
  }
}

/// Whether the condition of [rule] holds for [json], a value as read from a
/// file (keys as in the file; [keyOf] maps a Dart field name to its key).
bool whenHolds(
  WhenSpec rule,
  Map<String, Object?> json,
  String Function(String field) keyOf,
) {
  final v = json[keyOf(rule.field)];
  return switch (rule.test) {
    ConditionTest.present =>
      v != null && (rule.ofType == null || isOfJsonType(v, rule.ofType!)),
    ConditionTest.equals => v != null && rule.values.contains(v),
    ConditionTest.contains => v is List && v.any(rule.values.contains),
  };
}

/// Whether the value [v] as read from a file (a map, list, string, number or
/// boolean) is of the JSON type [type]; a whole number is a number too.
bool isOfJsonType(Object? v, JsonType type) => switch (type) {
  JsonType.object => v is Map,
  JsonType.array => v is List,
  JsonType.string => v is String,
  JsonType.integer => v is int || (v is double && v == v.truncateToDouble()),
  JsonType.number => v is num,
  JsonType.boolean => v is bool,
};

/// What [json] breaks of the class rules [rules] of [cls] (the reference a
/// generated validator follows): for each rule whose consequences do not
/// hold, one message naming the field — a required field missing, a field
/// that must be absent, a pattern not matched, the object refused — and for
/// each `@AnyPresent` set none of whose keys is present, one message naming
/// them.
/// Alternatives consequences are left to the alternatives' readers.
List<String> whenViolations(ModelClass cls, Map<String, Object?> json) {
  String keyOf(String field) =>
      [
        for (final f in cls.fields)
          if (f.name == field) f.spec.key,
      ].firstOrNull ??
      field;
  final out = <String>[];
  for (final rule in cls.concept.rules) {
    final holds = whenHolds(rule, json, keyOf);
    if (holds && rule.refuse) {
      out.add('refused: ${keyOf(rule.field)} ${rule.test.name}');
      continue;
    }
    for (final r in holds ? rule.then : rule.otherwise) {
      final key = keyOf(r.field);
      final v = json[key];
      switch (r.kind) {
        case RequireKind.present when v == null:
          out.add('$key is required');
        case RequireKind.absent when v != null:
          out.add('$key is not allowed');
        case RequireKind.pattern
            when v is String && !RegExp(r.pattern!).hasMatch(v):
          out.add('$key does not match ${r.pattern}');
        default:
          break;
      }
    }
  }
  for (final set in cls.concept.anyPresent) {
    final keys = [for (final f in set) keyOf(f)];
    if (!keys.any((k) => json[k] != null)) {
      out.add('one of ${keys.join(', ')} is required');
    }
  }
  return out;
}

void _checkClassWhen(
  WhenSpec rule,
  ModelClass cls,
  Map<String, ModelClass> classes,
  Map<String, ModelEnum> enums,
  void Function(String code, String location, String message) find,
) {
  final at = '${cls.name}.@When(${rule.field})';
  ModelField? fieldOf(String name) =>
      cls.fields.where((f) => f.name == name).firstOrNull;
  final tested = fieldOf(rule.field);
  if (tested == null) {
    find(
      'whenUnknownField',
      at,
      'the condition tests ${rule.field}, which ${cls.name} lacks',
    );
  } else if (rule.test == ConditionTest.contains && !tested.isList) {
    find(
      'whenContainsNotList',
      at,
      'contains on ${rule.field}, which is no list',
    );
  } else if (rule.ofType != null && !_admits(tested, rule.ofType!)) {
    find(
      'whenOfTypeImpossible',
      at,
      'tests ${rule.field} for a ${rule.ofType!.name}, which a '
          '${tested.typeName} never holds',
    );
  }
  if (rule.then.isEmpty && rule.otherwise.isEmpty && !rule.refuse) {
    find('whenEmpty', at, 'a rule without a consequence');
  }
  for (final r in [...rule.then, ...rule.otherwise]) {
    if (fieldOf(r.field) == null) {
      find(
        'whenUnknownField',
        at,
        'a consequence names ${r.field}, which ${cls.name} lacks',
      );
    }
    if (r.pattern != null) {
      try {
        RegExp(r.pattern!);
      } on FormatException catch (e) {
        find(
          'patternInvalid',
          at,
          'the pattern does not compile: ${e.message}',
        );
      }
    }
    for (final s in r.alternatives?.shapes ?? const <ShapeSpec>[]) {
      _checkShape(s, at, find);
      if (s.kind == ShapeKind.type &&
          !classes.containsKey(s.target) &&
          !enums.containsKey(s.target)) {
        find(
          'alternativeUnknown',
          at,
          'the alternative ${s.target} is no class or enum of the model',
        );
      }
    }
  }
}

/// Whether [field] can hold a value of the JSON type [type]: an `Object`
/// field any, a list an array, a map or a class an object, an enum or a
/// string a string, a number field a number (an `int` an integer).
bool _admits(ModelField field, JsonType type) {
  if (field.isList) return type == JsonType.array;
  if (field.isMap) return type == JsonType.object;
  if (field.isEnum) return type == JsonType.string;
  return switch (stripNullable(field.typeName)) {
    'Object' || 'dynamic' => true,
    'String' || 'DateTime' => type == JsonType.string,
    'int' => type == JsonType.integer || type == JsonType.number,
    'double' || 'num' => type == JsonType.number || type == JsonType.integer,
    'bool' => type == JsonType.boolean,
    _ => field.isComplex && type == JsonType.object,
  };
}

void _checkFieldWhen(
  WhenSpec rule,
  String at,
  Map<String, ModelClass> classes,
  void Function(String code, String location, String message) find,
) {
  final chosen = [rule.thenIs, rule.elseIs].whereType<String>().toList();
  if (chosen.isEmpty) {
    find('whenEmpty', at, 'a field rule that chooses no class');
  }
  for (final c in chosen) {
    if (!classes.containsKey(c)) {
      find('whenTypeUnknown', at, 'it chooses $c, no class of the model');
    }
  }
  final known = chosen.where(classes.containsKey);
  if (known.isNotEmpty &&
      !known.any((c) => classes[c]!.fields.any((f) => f.name == rule.field))) {
    find(
      'whenUnknownField',
      at,
      'the condition tests ${rule.field}, which ${chosen.join(' and ')} lack',
    );
  }
}

/// Maps, constants and media types: a map's key a `String`, a key pattern
/// only on a map (and compiling), a constant of the field's type (an enum
/// constant of its enum), a media type only on a string field and of the form
/// `type/subtype`.
void _checkMapConstMedia(
  ModelField field,
  FieldSpec spec,
  String at,
  void Function(String code, String location, String message) find,
) {
  if (field.isMap && stripNullable(field.mapKeyTypeName ?? '') != 'String') {
    find(
      'mapKeyNotString',
      at,
      'a map keyed by ${field.mapKeyTypeName}: the keys of an object are '
          'strings',
    );
  }
  final keyPattern = spec.keyPattern;
  if (keyPattern != null) {
    if (!field.isMap) {
      find('keyPatternNotMap', at, 'a key pattern on ${field.typeName}');
    }
    try {
      RegExp(keyPattern);
    } on FormatException catch (e) {
      find(
        'patternInvalid',
        at,
        'the key pattern does not compile: ${e.message}',
      );
    }
  }
  final c = spec.constName;
  if (c != null) {
    final base = stripNullable(field.typeName);
    final fits = field.isList || field.isMap
        ? false
        : field.isEnum
        ? field.enumValues.contains(c)
        : switch (base) {
            'String' => c is String,
            'int' => c is int,
            'double' || 'num' => c is num,
            'bool' => c is bool,
            'Object' => c is String || c is num || c is bool,
            _ => false,
          };
    if (!fits) {
      find(
        'constOutsideType',
        at,
        'the constant $c is no value of ${field.typeName}',
      );
    }
  }
  final mediaType = spec.mediaType;
  if (mediaType != null) {
    if (field.isList ||
        field.isMap ||
        stripNullable(field.typeName) != 'String') {
      find(
        'mediaTypeNotString',
        at,
        'a media type on ${field.typeName}, not a string field',
      );
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9!#$&^_.+-]*/[a-z0-9][a-z0-9!#$&^_.+-]*$')
        .hasMatch(mediaType)) {
      find(
        'mediaTypeInvalid',
        at,
        'the media type "$mediaType" is no type/subtype',
      );
    }
  }
}

/// The locations of [cls]: each name once (an unnamed location among several
/// counts as the name `(unnamed)`), and one format for all (a reader and a
/// writer handle every location alike).
void _checkLocations(
  ModelClass cls,
  void Function(String code, String location, String message) find,
) {
  final locations = cls.concept.locations;
  if (locations.length < 2) return;
  final seen = <String>{};
  for (final l in locations) {
    final name = l.name ?? '(unnamed)';
    if (!seen.add(name)) {
      find(
        'locationNameTwice',
        cls.name,
        'two locations named $name (${l.path} among them)',
      );
    }
  }
  final formats = {for (final l in locations) l.format};
  if (formats.length > 1) {
    find(
      'locationFormatsDiffer',
      cls.name,
      'locations of different formats: '
          '${[for (final f in formats) f.name].join(', ')}',
    );
  }
}
