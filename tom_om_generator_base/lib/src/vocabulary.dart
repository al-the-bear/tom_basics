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

/// The file a concept lives in.
class StoredIn {
  /// The concept is stored at [path] (a pattern with `{placeholders}`, e.g.
  /// `todos.{quest}.todo.yaml`) relative to [base], in [format]; [tracked]
  /// says whether the file is under version control (false: machine-local).
  const StoredIn(
    this.path, {
    this.base = PathBase.ai,
    this.format = FileFormat.yaml,
    this.tracked = true,
  });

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
  });

  /// The key in the file when it differs from the Dart name (`blocked_by`).
  final String? key;

  /// Whether the field must be present and not null. Optional fields may be
  /// omitted or null.
  final bool required;

  /// A refined type for the schema where the Dart type says too little
  /// (`date`, `date-time`, `uri`); null takes the Dart type.
  final String? type;

  /// The regular expression a string value matches (todo ids, dates).
  final String? pattern;

  /// The value an absent field reads as; null for none.
  final Object? defaultValue;

  /// The allowed values of a string field whose domain is not a Dart enum;
  /// a Dart enum type gives its own constants.
  final List<String>? values;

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
