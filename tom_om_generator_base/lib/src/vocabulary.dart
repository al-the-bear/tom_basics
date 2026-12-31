/// The annotation vocabulary of the object models: what a definition says
/// about the *files and records* it describes — where a concept is stored,
/// its fields' rules, openness, relations, write discipline, the outputs it
/// gets, its schema identity and the format's major version.
///
/// Plain const classes with no dependency, so a definition package imports
/// them (`package:tom_om_generator_base/annotations.dart`) without pulling in
/// the analyzer; the generator reads them with [ObjectModelRules].
library;

/// The model a definition describes, on its root class: its name and the
/// format's major version (decision DP-part-definition-4). Within a major the
/// format stays backwards compatible — attributes are only added, or no
/// longer used while still readable — so a reader of the same major reads
/// every minor; a new major is migrated by the migrator application.
class ObjectModel {
  /// The model [name] (`pom`, `wsom`) at format major [formatMajor].
  const ObjectModel(this.name, {required this.formatMajor});

  /// The model's name.
  final String name;

  /// The format's major version.
  final int formatMajor;
}

/// The folder a stored concept's path pattern is relative to.
enum PathBase {
  /// The Tom root (the folder holding `.tom/tom_root.yaml`).
  tomRoot,

  /// The AI state folder `_ai`.
  ai,

  /// A quest's folder, `_ai/quests/<quest>/`.
  quest,

  /// The user's home folder.
  home,
}

/// The storage format of a concept's file.
enum FileFormat {
  /// A YAML document.
  yaml,

  /// A JSON document.
  json,

  /// A Markdown file of entries (a journal): each entry a header line with
  /// fields; no JSON schema is generated for it.
  markdownEntries,

  /// The content of a git ref (a lease table), not a file; no schema file is
  /// generated for it.
  gitRef,
}

/// A file a concept lives in. Repeatable: a concept kept in several kinds of
/// file (a todo in its quest's own file, a topic file, the archive, ...)
/// names each location ([name]); the record's fields are the same in every
/// location, and the first one is the concept's main location.
class StoredIn {
  /// The concept is stored at [path] (a pattern with `{placeholders}`, e.g.
  /// `todos.{quest}.todo.yaml`) relative to [base], in [format]; [tracked]
  /// says whether the file is under version control (false: machine-local);
  /// [name] names the location among several (`own`, `archived`).
  const StoredIn(
    this.path, {
    this.base = PathBase.ai,
    this.format = FileFormat.yaml,
    this.tracked = true,
    this.name,
  });

  /// The location's name among the concept's locations; null for a concept
  /// with one location.
  final String? name;

  /// The path pattern, `/` separated, `{name}` for a placeholder.
  final String path;

  /// The folder [path] is relative to.
  final PathBase base;

  /// The storage format.
  final FileFormat format;

  /// Whether the file is under version control; false for machine-local
  /// state, which differs by host.
  final bool tracked;
}

/// How a writer must change a concept's file.
enum WriteMode {
  /// Edit the document in place, keeping comments and key order.
  documentEdit,

  /// Write atomically (temporary file and rename), then read back.
  atomicReread,

  /// Hold the lock file `<file>.lock` while writing (stale after 5 s).
  lockFile,

  /// Running state written by read-modify-write: hold the lock file
  /// `<file>.lock` around the read, the change and the write (stale after
  /// 5 s, as [lockFile]); under the lock compare the file's content hash
  /// (sha-256 of its bytes, as the spec tools' `revision`) with the hash the
  /// writer read, and refuse the write when they differ (the writer reads
  /// again); write atomically (temporary file and rename). Nothing is
  /// written into the file for it.
  lockedRevision,

  /// Append only, one writer per host (a file per host).
  appendOnlyPerHost,

  /// Create atomically and claim by renaming (inbox claims).
  atomicCreateRename,

  /// Compare-and-swap on a git ref (lease tables).
  gitCompareAndSwap,

  /// Rewrite the whole file (machine-local state with one writer).
  plainRewrite,
}

/// The write discipline of a concept.
class WriteDiscipline {
  /// A concept written by [mode].
  const WriteDiscipline(this.mode);

  /// How a writer changes the file.
  final WriteMode mode;
}

/// An output a generator writes for a concept.
enum LanguageTarget {
  /// Dart classes.
  dart,

  /// TypeScript classes.
  typescript,

  /// The JSON schema of the file.
  schema,
}

/// The outputs a concept gets, when not all of them: the todo record gets
/// `typescript` and `schema` only, never `dart` (the Dart side keeps
/// `tom_todo_model`).
class Targets {
  /// A concept generated for [targets] only.
  const Targets(this.targets);

  /// The outputs, at least one.
  final List<LanguageTarget> targets;
}

/// The identity a concept's generated schema keeps, so editors and the
/// `yaml-language-server` comments in the files keep working.
class SchemaIdentity {
  /// The schema's [id] (its `$id` URI) at [version].
  const SchemaIdentity(this.id, {required this.version});

  /// The `$id` URI.
  final String id;

  /// The schema's version (`1.3`).
  final String version;
}

/// The record keeps fields it does not know: unknown fields are allowed
/// (`additionalProperties`) and every writer preserves them. A concept
/// without it is closed.
class Open {
  /// Marks the record open.
  const Open();
}

/// At least one of [fields] is present on the object (repeatable, one set
/// per annotation): a todo reference names a `path`, a `url` or a
/// `description`. Written `anyOf: [{required: [a]}, {required: [b]}, ...]`.
/// Exactly one of two keys is `@When.present(a, then: [Require.absent(b)],
/// otherwise: [Require.present(b)])`.
class AnyPresent {
  /// At least one of [fields] (Dart names, two or more) present.
  const AnyPresent(this.fields);

  /// The fields (Dart names), at least one of which is present.
  final List<String> fields;
}

/// Exactly one of [fields] is present on the object (repeatable, one set per
/// annotation): a process position's documents entry names a `path`, `paths`
/// or `fromVariable`. Written `oneOf: [{required: [a]}, {required: [b]},
/// ...]`.
class OnePresent {
  /// Exactly one of [fields] (Dart names, two or more) present.
  const OnePresent(this.fields);

  /// The fields (Dart names), exactly one of which is present.
  final List<String> fields;
}

/// What a [KeySet] asks of its keys.
enum KeySetKind {
  /// None of the keys is present.
  none,

  /// At least one of the keys is present.
  any,

  /// Every key is present.
  all,
}

/// A set of keys in a [Refuses] combination: none of them present
/// ([KeySet.none]), at least one ([KeySet.any]), or all ([KeySet.all]).
class KeySet {
  /// None of [fields] (Dart names) is present.
  const KeySet.none(this.fields) : kind = KeySetKind.none;

  /// At least one of [fields] (Dart names) is present.
  const KeySet.any(this.fields) : kind = KeySetKind.any;

  /// Every one of [fields] (Dart names) is present.
  const KeySet.all(this.fields) : kind = KeySetKind.all;

  /// What it asks.
  final KeySetKind kind;

  /// The fields (Dart names).
  final List<String> fields;
}

/// The object is refused when every one of [sets] holds (repeatable, one
/// refused combination per annotation): buildkit's testkit section refuses
/// `each` together with any of `runner`, `command`, ...
/// (`@Refuses([KeySet.all(['each']), KeySet.any(['runner', 'command'])])`),
/// and none of `runner` / `command` / `each` while any of `report`, ... is
/// present. Written, all of a class's combinations together, `not: {anyOf:
/// [{allOf: [...]}, ...]}`: a none-set as `not: {required: [k]}` per key, an
/// any-set as `anyOf` of `required`, an all-set as `required`.
class Refuses {
  /// Refused when all of [sets] hold.
  const Refuses(this.sets);

  /// The key sets that together are refused.
  final List<KeySet> sets;
}

/// When [field] is present, [requires] are present too (repeatable): a
/// phase's `postGate` needs its `gate`. Written `dependentRequired: {field:
/// [requires]}`.
class DependentRequired {
  /// [field] (a Dart name) present requires [requires] (Dart names).
  const DependentRequired(this.field, this.requires);

  /// The field whose presence requires the others.
  final String field;

  /// The fields it requires.
  final List<String> requires;
}

/// The list [field] holds at least [minItems] elements when [unlessPresent]
/// is absent (repeatable): a phase without a gate needs a step. Written
/// `if: {not: {required: [unlessPresent]}}, then: {properties: {field:
/// {minItems}}}`.
class ListBound {
  /// [field] (a list field's Dart name) holds [minItems] elements or more
  /// unless [unlessPresent] (a Dart name) is present.
  const ListBound(
    this.field, {
    required this.minItems,
    required this.unlessPresent,
  });

  /// The list field bounded.
  final String field;

  /// The fewest elements it holds when the bound applies.
  final int minItems;

  /// The field whose presence lifts the bound.
  final String unlessPresent;
}

/// The object holds at least [count] keys (`minProperties`): a buildkit
/// runner's `applies` names at least one condition.
class MinProperties {
  /// At least [count] keys present.
  const MinProperties(this.count);

  /// The fewest keys.
  final int count;
}

/// The class's file is a map at its top level (`package_types.yaml`: type
/// name → type): the class has exactly one field, a `Map<String, T>`, and
/// its schema is that map's — `propertyNames` (the field's `keyPattern`)
/// and `additionalProperties` at the root, no fixed properties.
class MapRoot {
  /// Marks the class a map-valued root.
  const MapRoot();
}

/// The entries of a map field (`Map<String, T>`) are keys of the enclosing
/// object itself, beside its fixed fields, matching [pattern] (buildkit's
/// `<name>-defines` keys): written `patternProperties: {pattern: T}` next to
/// `properties`, the field's own name never a key.
class PatternKeys {
  /// The map's entries are the object's keys matching [pattern].
  const PatternKeys(this.pattern);

  /// The pattern the keys match.
  final String pattern;
}

/// The rules of one field beyond its Dart type. Every argument is optional:
/// a field without `@Field` is optional — omitted or null — and named by its
/// Dart name.
class Field {
  /// A field rule.
  const Field({
    this.key,
    this.required = false,
    this.type,
    this.pattern,
    this.defaultValue,
    this.values,
    this.doc,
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
    this.keyPattern,
    this.constValue,
    this.mediaType,
    this.unique = false,
    this.notConst,
    this.itemMinimum,
    this.itemMaximum,
    this.nullable = false,
    this.minProperties,
  });

  /// The key in the file when it differs from the Dart name (`blocked_by`).
  final String? key;

  /// Whether the field must be present and not null (with [nullable]:
  /// present, possibly null). Optional fields may be omitted or null.
  final bool required;

  /// A refined type for the schema where the Dart type says too little
  /// (`date`, `date-time`, `uri`); null takes the Dart type.
  final String? type;

  /// The regular expression a string value matches (todo ids, dates).
  final String? pattern;

  /// The value an absent field reads as; null for none.
  final Object? defaultValue;

  /// The allowed values of a field whose domain is not a Dart enum: strings
  /// for a string field, whole numbers for an `int` field (`[0, 1, 3]`); a
  /// list field's elements and a map field's values take them. A Dart enum
  /// type gives its own constants.
  final List<Object>? values;

  /// The documentation when it differs from the doc comment (the doc comment
  /// becomes the schema's `description` and the generated doc comments).
  final String? doc;

  /// The smallest value of a number field (`int`, `double`, `num`).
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

  /// The fewest elements of each inner list of a list of lists
  /// (`List<List<T>>`: each phase a non-empty list).
  final int? itemMinItems;

  /// The most elements of each inner list of a list of lists.
  final int? itemMaxItems;

  /// The pattern every key of a map field (`Map<String, T>`) matches.
  final String? keyPattern;

  /// The one value the field may hold (a string, number or boolean; an
  /// enum constant for an enum field).
  final Object? constValue;

  /// The media type of a string field's content (`text/markdown`).
  final String? mediaType;

  /// Whether a list field's elements are unique (`uniqueItems`).
  final bool unique;

  /// A value a string field (each element, for a list of strings) never
  /// holds (`not: {const: remove}`).
  final Object? notConst;

  /// The smallest value of each element of a list of numbers.
  final num? itemMinimum;

  /// The largest value of each element of a list of numbers.
  final num? itemMaximum;

  /// With [required]: the key is always present, its value possibly null
  /// (written in `required` with `type: [T, "null"]`); the Dart type is
  /// nullable.
  final bool nullable;

  /// The fewest entries of a map field (`minProperties`).
  final int? minProperties;
}

/// The field holds references to records of [target]: ids, or
/// `<quest>/<id>` across quests when [crossQuest] is true.
class RefersTo {
  /// A reference to records of [target].
  const RefersTo(this.target, {this.crossQuest = false});

  /// The concept referred to.
  final Type target;

  /// Whether a reference may name a record of another quest as
  /// `<quest>/<id>`.
  final bool crossQuest;
}

/// The field is derived: written from the other side of a relation, the
/// inverse of [field] of [concept] (the concept itself when null). A writer
/// changing [field] keeps this one in step — `blocking` is the inverse of
/// `blocked_by`.
class InverseOf {
  /// The inverse of [field] (its Dart name) of [concept].
  const InverseOf(this.field, {this.concept});

  /// The Dart name of the field this one is the inverse of.
  final String field;

  /// The concept that holds [field]; null for the same concept.
  final Type? concept;
}

/// The JSON types of a value: the members of a union type ([UnionOf]) and
/// what a reader tells alternatives apart by.
enum JsonType {
  /// A JSON object.
  object,

  /// A JSON array.
  array,

  /// A string.
  string,

  /// A whole number.
  integer,

  /// Any number.
  number,

  /// `true` or `false`.
  boolean,
}

/// What a [Shape] is.
enum ShapeKind {
  /// A class or enum of the model ([Shape.of]).
  type,

  /// A list of a type or a shape ([Shape.listOf]).
  list,

  /// A string, with an optional pattern and length bounds.
  string,

  /// A whole number, with optional bounds.
  integer,

  /// Any number, with optional bounds.
  number,

  /// `true` or `false`.
  boolean,

  /// One constant value: a string, number or boolean.
  constant,
}

/// One alternative of [OneOf] or [AnyOf] that is a value of its own shape
/// rather than a class: a number in a range, the constant `last`, a string
/// of a pattern, a list. A class or enum alternative is written as its type
/// (`[PathRef, UrlRef]`), or as [Shape.of].
class Shape {
  /// A class or enum [of] the model.
  const Shape.of(Type this.of)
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
      maxItemsWhenContains = null,
      values = null,
      notConst = null;

  /// A list whose elements are [element]: a class or enum (a `Type`) or a
  /// [Shape]; [minItems] to [maxItems] elements, [unique] ones only, never
  /// holding [notContains], and at most [maxItemsWhenContains] elements when
  /// it holds [whenContains] (`remove` stands alone). The constants are a
  /// string, number or boolean each.
  const Shape.listOf(
    Object this.element, {
    this.minItems,
    this.maxItems,
    this.unique = false,
    this.notContains,
    this.whenContains,
    this.maxItemsWhenContains,
  }) : kind = ShapeKind.list,
       of = null,
       minimum = null,
       maximum = null,
       pattern = null,
       minLength = null,
       maxLength = null,
       value = null,
       values = null,
       notConst = null;

  /// A string matching [pattern], [minLength] to [maxLength] characters,
  /// one of [values] when given (`enum`), never [notConst].
  const Shape.string({
    this.pattern,
    this.minLength,
    this.maxLength,
    this.values,
    this.notConst,
  }) : kind = ShapeKind.string,
       of = null,
       element = null,
       minimum = null,
       maximum = null,
       value = null,
       minItems = null,
       maxItems = null,
       unique = false,
       notContains = null,
       whenContains = null,
       maxItemsWhenContains = null;

  /// A whole number from [minimum] to [maximum].
  const Shape.integer({this.minimum, this.maximum})
    : kind = ShapeKind.integer,
      of = null,
      element = null,
      pattern = null,
      minLength = null,
      maxLength = null,
      value = null,
      minItems = null,
      maxItems = null,
      unique = false,
      notContains = null,
      whenContains = null,
      maxItemsWhenContains = null,
      values = null,
      notConst = null;

  /// A number from [minimum] to [maximum].
  const Shape.number({this.minimum, this.maximum})
    : kind = ShapeKind.number,
      of = null,
      element = null,
      pattern = null,
      minLength = null,
      maxLength = null,
      value = null,
      minItems = null,
      maxItems = null,
      unique = false,
      notContains = null,
      whenContains = null,
      maxItemsWhenContains = null,
      values = null,
      notConst = null;

  /// `true` or `false`.
  const Shape.boolean()
    : kind = ShapeKind.boolean,
      of = null,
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
      maxItemsWhenContains = null,
      values = null,
      notConst = null;

  /// Exactly [value]: a string, number or boolean (`'last'`).
  const Shape.constant(Object this.value)
    : kind = ShapeKind.constant,
      of = null,
      element = null,
      minimum = null,
      maximum = null,
      pattern = null,
      minLength = null,
      maxLength = null,
      minItems = null,
      maxItems = null,
      unique = false,
      notContains = null,
      whenContains = null,
      maxItemsWhenContains = null,
      values = null,
      notConst = null;

  /// What the shape is.
  final ShapeKind kind;

  /// The class or enum of a [ShapeKind.type] shape.
  final Type? of;

  /// The elements of a [ShapeKind.list] shape: a `Type` or a [Shape].
  final Object? element;

  /// The smallest number.
  final num? minimum;

  /// The largest number.
  final num? maximum;

  /// The pattern a string matches.
  final String? pattern;

  /// The fewest characters of a string.
  final int? minLength;

  /// The most characters of a string.
  final int? maxLength;

  /// The constant of a [ShapeKind.constant] shape.
  final Object? value;

  /// The fewest elements of a list shape.
  final int? minItems;

  /// The most elements of a list shape.
  final int? maxItems;

  /// Whether a list shape's elements are unique (`uniqueItems`).
  final bool unique;

  /// A value a list shape never holds (`not: {contains: {const: ...}}`).
  final Object? notContains;

  /// A value that, when a list shape holds it, limits the list to
  /// [maxItemsWhenContains] elements.
  final Object? whenContains;

  /// The most elements of a list shape holding [whenContains].
  final int? maxItemsWhenContains;

  /// The values a string shape takes (`enum`).
  final List<String>? values;

  /// A value a string shape never takes (`not: {const: ...}`).
  final Object? notConst;
}

/// The value of the field — each element, for a list field — is exactly one
/// of [alternatives]: classes or enums of the model (their types) and
/// [Shape]s. A reader tells them apart by their JSON type, a class by a
/// required key the others lack, a constant by its value; `validateObjectModel`
/// reports alternatives it cannot tell apart.
class OneOf {
  /// Exactly one of [alternatives].
  const OneOf(this.alternatives);

  /// The alternatives: a `Type` or a [Shape] each.
  final List<Object> alternatives;
}

/// The value of the field — each element, for a list field — is at least
/// one of [alternatives] (they may overlap), as [OneOf] writes them.
class AnyOf {
  /// At least one of [alternatives].
  const AnyOf(this.alternatives);

  /// The alternatives: a `Type` or a [Shape] each.
  final List<Object> alternatives;
}

/// The field holds a value of any of [types] (a union type, e.g. an object
/// or a string); its Dart type is `Object` (`Object?` when optional, which
/// adds null).
class UnionOf {
  /// A value of one of [types].
  const UnionOf(this.types);

  /// The JSON types the value may have.
  final List<JsonType> types;
}

/// What a [When] condition tests.
enum ConditionTest {
  /// The field is present (not null).
  present,

  /// The field equals the value.
  equals,

  /// The list field contains the value (or any of a list of values).
  contains,
}

/// What a [Require] asks of a field.
enum RequireKind {
  /// The field must be present.
  present,

  /// The field must be absent.
  absent,

  /// The field's string matches a pattern.
  pattern,

  /// The field's value is exactly one of the alternatives.
  oneOf,

  /// The field's value is at least one of the alternatives.
  anyOf,
}

/// One consequence of a [When]: what it asks of [field] (a field of the
/// class, by its Dart name).
class Require {
  /// [field] must be present.
  const Require.present(this.field)
    : kind = RequireKind.present,
      pattern = null,
      alternatives = null;

  /// [field] must be absent.
  const Require.absent(this.field)
    : kind = RequireKind.absent,
      pattern = null,
      alternatives = null;

  /// [field], when present, matches [pattern].
  const Require.pattern(this.field, String this.pattern)
    : kind = RequireKind.pattern,
      alternatives = null;

  /// [field], when present, is exactly one of [alternatives] (types and
  /// [Shape]s, as [OneOf] takes them).
  const Require.oneOf(this.field, List<Object> this.alternatives)
    : kind = RequireKind.oneOf,
      pattern = null;

  /// [field], when present, is at least one of [alternatives].
  const Require.anyOf(this.field, List<Object> this.alternatives)
    : kind = RequireKind.anyOf,
      pattern = null;

  /// What it asks.
  final RequireKind kind;

  /// The field it asks it of (Dart name).
  final String field;

  /// The pattern of a [RequireKind.pattern] consequence.
  final String? pattern;

  /// The alternatives of a [RequireKind.oneOf] / [RequireKind.anyOf]
  /// consequence.
  final List<Object>? alternatives;
}

/// A conditional rule. On a class (repeatable): when the condition on
/// [field] holds, the [then] consequences apply (or, with [refuse], the
/// object is refused), else the [otherwise] ones — an issue item's id form,
/// the fields a mail item requires, a field no record of this kind may hold.
/// On a field: the value (each element, for a list field) is a [thenIs]
/// record when the condition holds on it, else an [elseIs] record — a list
/// entry with `ref` is a pointer entry, any other a full record; [field]
/// then names a field of those classes.
class When {
  /// When [field] is present — and, with [ofType], holds a value of that
  /// JSON type (`ref` refused only when it is a string: `ref: null`, or a
  /// value of another type, leaves the condition false).
  const When.present(
    this.field, {
    this.ofType,
    this.then = const [],
    this.otherwise = const [],
    this.refuse = false,
    this.thenIs,
    this.elseIs,
  }) : test = ConditionTest.present,
       value = null;

  /// When [field] equals [value] (a string, number or boolean).
  const When.equals(
    this.field,
    Object this.value, {
    this.then = const [],
    this.otherwise = const [],
    this.refuse = false,
    this.thenIs,
    this.elseIs,
  }) : test = ConditionTest.equals,
       ofType = null;

  /// When the list [field] contains [value], or any of the values of a
  /// list [value].
  const When.contains(
    this.field,
    Object this.value, {
    this.then = const [],
    this.otherwise = const [],
    this.refuse = false,
    this.thenIs,
    this.elseIs,
  }) : test = ConditionTest.contains,
       ofType = null;

  /// What the condition tests.
  final ConditionTest test;

  /// The field the condition tests (Dart name).
  final String field;

  /// The value an equals or contains condition tests for.
  final Object? value;

  /// The JSON type a present condition also tests the value for; null for
  /// any value.
  final JsonType? ofType;

  /// What applies when the condition holds.
  final List<Require> then;

  /// What applies when it does not.
  final List<Require> otherwise;

  /// Whether an object the condition holds for is refused.
  final bool refuse;

  /// On a field: the class of a value the condition holds for.
  final Type? thenIs;

  /// On a field: the class of any other value.
  final Type? elseIs;
}
