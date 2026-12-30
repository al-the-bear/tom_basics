/// Reading the object-model vocabulary (`vocabulary.dart`) into typed specs:
/// [ObjectModelRules] puts a [ConceptSpec] on every class and a [FieldSpec] on
/// every field, and [validateObjectModel] checks them against the read model.
library;

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';

import 'model_rules.dart';
import 'read_model.dart';
import 'vocabulary.dart';

/// Where a concept's file lives (the read `@StoredIn`).
class StorageSpec {
  /// The file at [path] relative to [base], in [format], [tracked] or not.
  const StorageSpec({
    required this.path,
    required this.base,
    required this.format,
    required this.tracked,
  });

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
    this.storage,
    this.writeMode,
    this.targets = const {...LanguageTarget.values},
    this.schemaId,
    this.schemaVersion,
    this.open = false,
  });

  /// The model name, on the model's root class (`@ObjectModel`).
  final String? model;

  /// The format's major version, on the model's root class.
  final int? formatMajor;

  /// Where the concept's file lives (`@StoredIn`); null for a record that is
  /// only part of another.
  final StorageSpec? storage;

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
    final args = _vocabulary(context.element.metadata, context.serialize);
    final stored = args['StoredIn'];
    final model = args['ObjectModel'];
    final identity = args['SchemaIdentity'];
    final targets = args['Targets']?['targets'] as List?;
    return {
      conceptKey: ConceptSpec(
        model: model?['name'] as String?,
        formatMajor: model?['formatMajor'] as int?,
        storage: stored == null
            ? null
            : StorageSpec(
                path: stored['path'] as String,
                base: _enum(PathBase.values, stored['base'])!,
                format: _enum(FileFormat.values, stored['format'])!,
                tracked: stored['tracked'] as bool,
              ),
        writeMode: _enum(WriteMode.values, args['WriteDiscipline']?['mode']),
        targets: targets == null
            ? const {...LanguageTarget.values}
            : {for (final t in targets) _enum(LanguageTarget.values, t)!},
        schemaId: identity?['id'] as String?,
        schemaVersion: identity?['version'] as String?,
        open: args.containsKey('Open'),
      ),
    };
  }

  @override
  Map<String, Object?> fieldExtras(FieldContext context) {
    final args = _vocabulary(context.element.metadata, context.serialize);
    final field = args['Field'] ?? const {};
    final refersTo = args['RefersTo'];
    final inverseOf = args['InverseOf'];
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
  /// arguments serialized (enums qualified).
  static Map<String, Map<String, Object?>> _vocabulary(
    Metadata metadata,
    ConstantSerializer serialize,
  ) {
    final out = <String, Map<String, Object?>>{};
    for (final annotation in metadata.annotations) {
      final element = annotation.element;
      if (element is! ConstructorElement) continue;
      final owner = element.enclosingElement;
      if (!_isVocabulary(owner)) continue;
      final value = annotation.computeConstantValue();
      if (value == null) continue;
      out[owner.name!] = {
        for (final field in owner.fields)
          if (!field.isStatic && field.name != null)
            field.name!: _read(
              value.getField(field.name!),
              field.name!,
              serialize,
            ),
      };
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
  /// `keywordNotApplicable`, `minimumAboveMaximum`.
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
/// to, and a minimum above its maximum. Empty when the definition is
/// consistent.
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
    if (concept.storage != null && concept.writeMode == null) {
      find(
        'storageWithoutWrite',
        cls.name,
        'a stored concept names no write discipline',
      );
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
}
