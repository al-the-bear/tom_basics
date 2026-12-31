/// The read model: what [ModelReader] makes of an annotated Dart model.
library;

/// An annotation as read from the analyzer element model.
class AnnotationData {
  /// The annotation [name] with its constant-folded [arguments]; [arguments]
  /// is optional so that a marker annotation (`@Unused()`) needs no empty map.
  AnnotationData(this.name, [this.arguments = const {}]);

  /// The annotation's class name without the leading `@`. It is taken from the
  /// resolved constructor's enclosing class, so a prefixed or aliased import
  /// still yields the declaring class name. An annotation whose element does
  /// not resolve is dropped entirely rather than recorded under a guessed name.
  final String name;

  /// The constant-folded arguments, keyed by the annotation class's own
  /// *field* names rather than by the call-site parameter names — so a
  /// positional argument arrives under the field it initialises.
  ///
  /// Values are `String`, `int`, `bool` or `double`; a `Type` argument becomes
  /// its class name; an enum constant becomes the qualified
  /// `EnumType.constant`; a list holds any of those, a map is a JSON object
  /// with string keys, and a constant object of a class the rules serialize
  /// ([ModelRules.serializesObject]) is a JSON object of its fields. An
  /// argument that is null is **absent** from the map, so a missing key and a
  /// null value are the same fact here.
  final Map<String, Object?> arguments;

  @override
  String toString() => '@$name${arguments.isEmpty ? '' : '($arguments)'}';
}

/// An annotation argument the reader cannot serialize. The run stops: an
/// argument that vanished from the read model would leave every consumer
/// without it, with nothing to show it was ever there.
class UnserializableAnnotationArgument implements Exception {
  /// The argument [argument] of annotation [annotation] on [member] of class
  /// [className] (a class annotation names the class as its member), and why.
  const UnserializableAnnotationArgument({
    required this.className,
    required this.member,
    required this.annotation,
    required this.argument,
    required this.reason,
  });

  /// The class the annotation stands in.
  final String className;

  /// The member the annotation stands on; the class name for a class
  /// annotation.
  final String member;

  /// The annotation's class name.
  final String annotation;

  /// The argument, a dotted path into nested values (`relations.place`).
  final String argument;

  /// What the reader found there.
  final String reason;

  @override
  String toString() =>
      'cannot serialize @$annotation(${argument.split('.').first}) on '
      '$className.$member: $argument — $reason';
}

/// Dart's primitive type names, as they appear in a model member's declared
/// type — the one place the set is written.
const modelPrimitiveTypeNames = {
  'String',
  'int',
  'double',
  'bool',
  'num',
  'DateTime',
};

/// Whether [typeName] — with or without a trailing `?` — names a primitive.
///
/// Free rather than a [ModelField] member so a consumer can ask it of a bare
/// type name (a list's element type, say).
bool isPrimitiveTypeName(String typeName) =>
    modelPrimitiveTypeNames.contains(stripNullable(typeName));

/// [typeName] without a trailing `?`.
String stripNullable(String typeName) => typeName.endsWith('?')
    ? typeName.substring(0, typeName.length - 1)
    : typeName;

/// A field of a model class, with its type classified.
///
/// The classification, in the order the reader applies it: a `Map<K, V>` is
/// a map (an object whose keys are data); a `List<T>` is a list whatever it
/// holds; an enum type is an enum; a type the rules declare
/// opaque ([ModelRules.isOpaqueType]) is opaque; a primitive is a primitive;
/// any other type is complex — it names a class whose own subtree it expands
/// into. Nullability is recorded and changes no kind.
class ModelField {
  /// [name] and [typeName] are the only required arguments — the two facts
  /// the analyzer never fails to supply for a member it reported at all.
  /// Every classification flag defaults to its *unclassified* value.
  ModelField({
    required this.name,
    required this.typeName,
    this.isList = false,
    this.isNullable = false,
    this.isEnum = false,
    this.isOpaque = false,
    this.enumValues = const [],
    this.enumValueDocs = const {},
    this.annotations = const [],
    this.listElementTypeName,
    this.listElementIsComplex = false,
    this.listElementIsEnum = false,
    this.listDepth = 0,
    this.innerElementTypeName,
    this.innerElementIsComplex = false,
    this.innerElementIsEnum = false,
    this.isMap = false,
    this.mapKeyTypeName,
    this.mapValueTypeName,
    this.mapValueIsComplex = false,
    this.mapValueIsEnum = false,
    this.docComment = '',
    this.extras = const {},
  });

  /// The Dart member name exactly as declared.
  final String name;

  /// Display name of the declared type: `?` preserved for nullable types,
  /// list types written `List<Inner>`, interface types reduced to their bare
  /// class name (no library prefix, no type arguments beyond the list
  /// element).
  final String typeName;

  /// Whether the declared type is `List<T>`; tested before every other rule.
  /// The element type is in [listElementTypeName].
  final bool isList;

  /// Whether the declared type carries `?`. It changes no kind.
  final bool isNullable;

  /// Whether the declared type is an enum.
  final bool isEnum;

  /// Whether the declared type is a class the rules declare a leaf
  /// ([ModelRules.isOpaqueType]): neither complex nor primitive.
  final bool isOpaque;

  /// The enum's constant names in **declaration order**, resolved at read
  /// time so no consumer needs the analyzer. The order is part of the
  /// contract: an enum-valued annotation argument is written by indexing the
  /// declaration-ordered constants. Empty unless [isEnum].
  final List<String> enumValues;

  /// Each constant's doc comment, keyed by constant name; a constant with no
  /// comment is absent. Empty unless [isEnum].
  final Map<String, String> enumValueDocs;

  /// Every annotation on the member, in source order. Look one up with
  /// [getAnnotation].
  final List<AnnotationData> annotations;

  /// For a list field, the element type name.
  final String? listElementTypeName;

  /// Whether a list's element type is a class to expand: not a primitive, not
  /// an enum, not opaque.
  final bool listElementIsComplex;

  /// Whether a list's element type is an enum.
  final bool listElementIsEnum;

  /// How many lists are nested in the declared type: 0 for no list, 1 for
  /// `List<T>`, 2 for a list of lists `List<List<T>>` (whose
  /// [listElementTypeName] is `List<T>`), and so on.
  final int listDepth;

  /// For a list of lists, the type name of the innermost element (`T` of
  /// `List<List<T>>`); null otherwise.
  final String? innerElementTypeName;

  /// Whether the innermost element of a list of lists is a class to expand.
  final bool innerElementIsComplex;

  /// Whether the innermost element of a list of lists is an enum.
  final bool innerElementIsEnum;

  /// Whether the declared type is a list of lists (`List<List<T>>` or
  /// deeper).
  bool get listElementIsList => listDepth > 1;

  /// Whether the declared type is `Map<K, V>`: an object whose keys are data
  /// (tested before a list). The key and value types are in
  /// [mapKeyTypeName] and [mapValueTypeName].
  final bool isMap;

  /// For a map field, the key type name (`String` for a valid model).
  final String? mapKeyTypeName;

  /// For a map field, the value type name.
  final String? mapValueTypeName;

  /// Whether a map's value type is a class to expand: not a primitive, not
  /// an enum, not opaque.
  final bool mapValueIsComplex;

  /// Whether a map's value type is an enum.
  final bool mapValueIsEnum;

  /// The cleaned doc comment of the field; inherited from the nearest
  /// documented declaration of the same name in the superclass chain when the
  /// field has none of its own (as dartdoc does).
  final String docComment;

  /// Model-specific facts of the field ([ModelRules.fieldExtras]).
  final Map<String, Object?> extras;

  /// Whether the declared type is a primitive (`String`, `int`, `double`,
  /// `bool`, `num`, `DateTime`), nullable or not. A list is never primitive.
  bool get isPrimitive => !isList && !isMap && isPrimitiveTypeName(typeName);

  /// Whether the field expands into its type's own subtree: not a list, not
  /// a map, not an enum, not opaque, not a primitive.
  ///
  /// A type the reader could not resolve counts as complex: it is far more
  /// likely a model class not scanned than a primitive not known.
  bool get isComplex =>
      !isList && !isMap && !isEnum && !isOpaque && !isPrimitive;

  /// The first annotation whose class name is [name] (without the `@`), or
  /// null. First wins: a repeated annotation keeps its earliest declaration.
  AnnotationData? getAnnotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }
}

/// A class of the model.
class ModelClass {
  /// Only [name] is required: a class contributes its identity even when it
  /// declares nothing else.
  ModelClass({
    required this.name,
    this.fields = const [],
    this.annotations = const [],
    this.docComment = '',
    this.superclassNames = const [],
    this.extras = const {},
  });

  /// The declared class name, the key it is registered under. Class names must
  /// be unique across the scanned source: a second declaration of the same
  /// name replaces the first.
  final String name;

  /// The class's **own** instance fields, in declaration order. Statics are
  /// skipped and inherited fields are not included.
  final List<ModelField> fields;

  /// Every class-level annotation in source order.
  final List<AnnotationData> annotations;

  /// The cleaned doc comment of the class.
  final String docComment;

  /// The names of the superclass chain, nearest first, `Object` left out —
  /// resolved through packages outside the scanned one, so a rule can ask
  /// whether a class extends a base type of another package.
  final List<String> superclassNames;

  /// Model-specific facts of the class ([ModelRules.classExtras]).
  final Map<String, Object?> extras;

  /// The first class-level annotation named [name] (without the `@`), or
  /// null. Same first-wins rule as [ModelField.getAnnotation].
  AnnotationData? getAnnotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }
}

/// An enum of the model.
class ModelEnum {
  /// The enum [name] with its constant [values] in declaration order, their
  /// [valueDocs] and the enum's own [docComment].
  ModelEnum({
    required this.name,
    required this.values,
    this.valueDocs = const {},
    this.docComment = '',
  });

  /// The declared enum type name, the key it is registered under.
  final String name;

  /// The constant names in **declaration order** (see
  /// [ModelField.enumValues] for why the order is part of the contract).
  final List<String> values;

  /// Each constant's doc comment, keyed by constant name.
  final Map<String, String> valueDocs;

  /// The enum's own doc comment, its `///` markers removed (as a class's);
  /// empty when it has none.
  final String docComment;
}
