# Tom OM Generator Base

What a generator of a Dart-authored object model needs regardless of the model it generates: an analyzer driver for the model package, a generic reader of its annotated classes with an extension point for the model's own rules, the writing side — a deterministic package-tree writer, Dart formatting without an SDK, manifests for every language and `.gitignore` handling — the annotation vocabulary of the object models, which describes files and records, and a JSON Schema writer.

A model is written in Dart as annotated classes and enums. A generator reads it once with this package, emits its files from the read model, and writes them with the package's writer; it never touches the analyzer itself.

## Usage

```dart
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

Future<void> main() async {
  final driver = createAnalysisDriver('/path/to/my_model');
  final reader = ModelReader(driver, const ModelRules());
  await reader.analyzePackage('/path/to/my_model/lib');

  for (final cls in reader.classes.values) {
    for (final field in cls.fields) {
      print('${cls.name}.${field.name}: ${field.typeName}'
          '${field.isComplex ? ' (expands)' : ''}');
    }
  }
}
```

## API

The generator side imports one library, `package:tom_om_generator_base/tom_om_generator_base.dart`. A definition package imports only the vocabulary, `package:tom_om_generator_base/annotations.dart`, which has no dependency (the main library exports it too).

### `createAnalysisDriver(packagePath)`

An analyzer `AnalysisDriver` for the Dart package at `packagePath`, resolving `package:` URIs through its `.dart_tool/package_config.json`. The Dart SDK's element model comes from a summary embedded in the package (`lib/src/sdk_summary/`), so no installed Dart SDK is needed at run time.

- A package that declares dependencies but has no package config is refused with `UnresolvedPackageException`: analysing it would resolve none of its imports. Run `dart pub get` there first.
- A package without dependencies needs no package config.
- `declaresDependencies(packageRoot)` answers the question the refusal asks.

### `ModelReader(driver, rules)`

Reads every model file of a package into `classes` (`Map<String, ModelClass>`) and `enums` (`Map<String, ModelEnum>`), keyed by name. `analyzePackage(libPath)` reads the folder the rules name (default `lib/src`) and throws a `StateError` when it does not exist. Several calls accumulate.

- **Classes**: their own instance fields in declaration order (statics and inherited fields left out), their annotations, their doc comment and their superclass chain (`superclassNames`, nearest first, resolved into other packages).
- **Enums**: their constants in declaration order, with each constant's doc comment, and the enum's own (`docComment`).
- **Doc comments**: cleaned of their markers; a field without one inherits the nearest documented declaration of the same name in its superclass chain, as dartdoc does.
- **Annotations** (`AnnotationData`): every occurrence in source order (a repeated annotation once each; `getAnnotation` returns the first), the class name and the constant-folded arguments, keyed by the annotation class's field names. Default values are written, a `Type` becomes its class name, an enum constant `EnumType.constant`, a list a list, a map a JSON object with string keys. A constant object becomes a JSON object of its fields only when the rules serialize its class, or it is the vocabulary's `Shape`, `Require` or `KeySet`; otherwise the run stops with `UnserializableAnnotationArgument`, naming the class, the member, the annotation and the argument.
- **`serializeConstant(value, path)`**: the same serialization, for a rule reading annotation values itself; it throws `UnserializableValue`.

### The type classification (`ModelField`)

Applied in this order:

| Declared type | Classified as |
| --- | --- |
| `Map<K, V>` | `isMap` (an object whose keys are data); `mapKeyTypeName`, `mapValueTypeName`, `mapValueIsEnum`, `mapValueIsComplex` |
| `List<T>` | `isList`; `listElementTypeName`, `listElementIsEnum`, `listElementIsComplex` (a class that is not primitive, enum or opaque); `listDepth` 1 |
| `List<List<T>>` | a list of lists: `isList`, `listDepth` 2 (`listElementIsList`), `listElementTypeName` `List<T>` (never a class), the innermost element in `innerElementTypeName`, `innerElementIsEnum`, `innerElementIsComplex`; deeper nesting is read the same way and refused by `validateObjectModel` (`listTooDeep`) |
| an enum | `isEnum`, with `enumValues` and `enumValueDocs` |
| a class the rules declare opaque | `isOpaque`: a leaf, neither complex nor primitive |
| `String`, `int`, `double`, `bool`, `num`, `DateTime` | `isPrimitive` |
| any other type | `isComplex`: it expands into its class's subtree (an unresolved type too) |

Nullability (`isNullable`; `?` kept in `typeName`, except for a list or a map, written `List<T>` / `Map<K, V>`) changes no kind. `isPrimitiveTypeName` and `stripNullable` ask the same of a bare type name.

### `ModelRules`

The extension point for what differs between models. Subclass it and override what the model needs; `const ModelRules()` reads a plain annotated model.

| Hook | Decides | Default |
| --- | --- | --- |
| `sourceDirectory(libPath)` | the folder read | `lib/src` |
| `includeFile(sourceDir, filePath)` | which Dart files belong to the model | all but `*.versioner.dart` |
| `isOpaqueType(typeName)` | which classes are leaves | none |
| `serializesObject(type)` | which constant objects are written as JSON objects | none |
| `overrideArgument(annotation, argument, value)` | an argument's value (`null` drops it) | `ModelRules.readAsUsual` |
| `classExtras(context)` | model-specific facts in `ModelClass.extras` | none |
| `fieldExtras(context)` | model-specific facts in `ModelField.extras` | none |

`ClassContext` and `FieldContext` give a hook the resolved element, the annotations already read and the reader's serializer.

A rule that does not fit a hook stays with its generator, as a reader subclass, rather than bending the base.

### `PackageTreeWriter(outputRoot)`

Writes a generated package tree: `write(files)` takes relative paths (`/` separators) to content and returns a `TreeWriteResult` with each file's `TreeFileStatus` (`created`, `changed`, `unchanged`, `deleted`).

- **Stable order:** files are written, reported and recorded in sorted path order.
- **No write when unchanged:** a file already holding the content is not touched, so a regeneration that changes nothing changes nothing on disk (`isUnchanged`).
- **Never wiping hand-written files:** the writer keeps a ledger of the files it wrote (`.generated_files`, or `ledgerFileName`). A later run deletes only files that ledger lists and the new run no longer writes, and the folders that leaves empty; every other file under the output root is never deleted or rewritten.
- A path outside the output root, or the ledger's own, is refused with an `ArgumentError` before anything is written.

### `formatDart(source, path: …)`

Formats Dart with the `dart_style` linked into the package (`kDartStyleVersion`, pinned to the workspace SDK's formatter), so a generator compiled into a binary formats without a Dart SDK. The language version is the one `dart format` would use for a file at `path`: the package config above it, else the nearest pubspec's SDK lower bound, else the latest. A source that does not parse throws `DartFormatFailure`. A generator formatting many files keeps one `DartFormat`, which caches the lookups (`format`, `formatFile`, `isFormatted`, `languageVersionOf`).

### Manifests

- `writeManifest(spec, format)` writes a package manifest from a `ManifestSpec` (name, version, description, license, repository, dependencies, dev dependencies, language constraint, Maven group, a banner comment) in each `ManifestFormat`: `pubspec.yaml`, `pyproject.toml`, `package.json`, `Cargo.toml`, `pom.xml`, the Go version source and a Makefile's `NAME` / `VERSION`. The same spec always gives the same text, dependencies sorted. `manifestFileName(format)` names the file.
- `readManifestVersion(content, format)` reads the version a manifest declares; `rewriteManifestVersion` rewrites it (the package's own version only, never a dependency's); `alignManifestVersionContent` raises it but never moves a later version back.

### `.gitignore`

`ensureGitignoreContent(existing, globs, header: …)` appends the globs the file does not ignore yet under a managed header (written once), leaving everything else as it is; idempotent.

## The object-model vocabulary

The annotations a definition of an object model writes on its classes and fields (`annotations.dart`), and `ObjectModelRules`, the `ModelRules` that read them. Only annotations declared in this package are read as vocabulary, so a model's own annotation of the same name is never mistaken for one.

| Annotation | On | Says |
| --- | --- | --- |
| `@ObjectModel(name, formatMajor:)` | the model's root class | the model and the format's major version: within a major the format stays backwards compatible; a new major is migrated by the migrator application |
| `@StoredIn(path, base:, format:, tracked:, name:)` | a concept (repeatable) | a file it lives in: a path pattern with `{placeholders}` relative to the Tom root, `_ai`, a quest folder or home (`PathBase`); YAML, JSON, Markdown entries or a git ref (`FileFormat`); tracked or machine-local. A concept kept in several kinds of file (a todo in its quest's own file, the archive, the session file, ...) repeats it, each location named (`own`, `archived`); the record's fields are the same in every location, the first is the main one |
| `@WriteDiscipline(mode)` | a concept | how a writer changes the file (`WriteMode`): document edit, atomic write and re-read, lock file, locked revision (`lockedRevision`, for running state written by read-modify-write: the lock file `<file>.lock` held around the read, the change and the write, stale after 5 s; under it the file's content hash — sha-256 of its bytes, as the spec tools' `revision` — compared with the hash the writer read, a difference refusing the write so the writer reads again; then an atomic write; nothing written into the file for it), append-only per host, atomic create and rename, git compare-and-swap, plain rewrite |
| `@Targets([...])` | a concept | the outputs it gets (`LanguageTarget`: `dart`, `typescript`, `schema`) when not all |
| `@SchemaIdentity(id, version:)` | a concept | the `$id` and version its generated schema keeps |
| `@Open()` | a concept | unknown fields are kept (`additionalProperties`); every writer preserves them |
| `@AnyPresent([field, ...])` | a concept (repeatable) | at least one of the fields is present (a todo reference names a `path`, a `url` or a `description`); exactly one of two is `@When.present(a, then: [Require.absent(b)], otherwise: [Require.present(b)])` |
| `@OnePresent([field, ...])` | a concept (repeatable) | exactly one of the fields is present (a documents entry names a `path`, `paths` or `fromVariable`) |
| `@DependentRequired(field, [field, ...])` | a concept (repeatable) | when the field is present, the others are too (a phase's `postGate` needs its `gate`) |
| `@ListBound(field, minItems:, unlessPresent:)` | a concept (repeatable) | the list field holds at least `minItems` elements unless the other field is present (a phase without a gate needs a step) |
| `@Refuses([KeySet.none([...]), KeySet.any([...]), KeySet.all([...])])` | a concept (repeatable, one combination each) | the object is refused when every key set holds: none of the keys present, at least one, or all (buildkit's testkit section: no `runner` / `command` / `each` while a `report` or `build` is present; `each` with a `runner`) |
| `@MinProperties(count)` | a concept | the object holds at least that many keys (a runner's `applies` names a condition) |
| `@MapRoot()` | a concept with one field, a `Map<String, T>` | the file is a map at its top level (`package_types.yaml`: type name → type) |
| `@PatternKeys(pattern)` | a map field | the map's entries are keys of the enclosing object itself, beside its fixed fields, matching the pattern (buildkit's `<name>-defines`); the field's own name is never a key |
| `@Field(key:, required:, nullable:, type:, pattern:, defaultValue:, values:, doc:, minimum:, maximum:, minLength:, maxLength:, minItems:, maxItems:, unique:, itemMinLength:, itemMaxLength:, itemMinItems:, itemMaxItems:, itemMinimum:, itemMaximum:, keyPattern:, minProperties:, constValue:, notConst:, mediaType:)` | a field | the key in the file, required (else optional: omitted or null; with `nullable:` present but possibly null, the Dart type nullable), a refined schema type, the pattern, the default, a domain (strings for a string field, whole numbers for an `int` one: `values: [0, 1, 3]`; a list's elements and a map's values take it), documentation overriding the doc comment; unique list elements (`unique:`), the bounds of each number of a list (`itemMinimum:`, `itemMaximum:`), the fewest entries of a map (`minProperties:`), a value a string (each string of a list) never holds (`notConst: 'remove'`); the value bounds of a number, the length of a string, the element count of a list, the length of each string of a list and the element count of each inner list of a list of lists (`itemMinItems:`: each phase a non-empty list); the pattern of a map's keys (`keyPattern:`), the one value the field may hold (`constValue:`), the media type of a string's content (`mediaType:`, e.g. `text/markdown`) |
| `@RefersTo(Concept, crossQuest:)` | a field | it holds references to records of another concept, `<quest>/<id>` across quests when allowed |
| `@InverseOf(field, concept:)` | a field | it is derived, the inverse of another field, and kept in step by every writer (`blocking` of `blocked_by`) |
| `@OneOf([...])`, `@AnyOf([...])` | a field | the value — each element of a list, each value of a map — is exactly one (`OneOf`) or at least one (`AnyOf`) of the alternatives: classes or enums of the model (their types) and `Shape`s (`Shape.integer`, `Shape.number`, `Shape.string`, `Shape.boolean`, `Shape.constant`, `Shape.listOf`, `Shape.of`), e.g. `@OneOf([Shape.integer(minimum: 1, maximum: 31), Shape.constant('last')])`. A string alternative takes `values:` (one of the strings) and `notConst:` (a string it never is): `Shape.string(values: ['main', 'free'])`. A list alternative takes list keywords: `Shape.listOf(element, minItems:, maxItems:, unique:, notContains:, whenContains:, maxItemsWhenContains:)` — the element count, unique elements, a value it never holds (`+remove`), and the most elements when it holds a value (`remove` stands alone) |
| `@UnionOf([JsonType...])` | a field typed `Object` (or a map of `Object` values) | the value (each map value) has any of the JSON types (`body`: an object or a string) |
| `@When.present(field, ofType:, ...)`, `@When.equals(field, value, ...)`, `@When.contains(field, value, ...)` | a concept (repeatable) | a conditional rule: when the condition on the field holds (for `present` with `ofType:` a `JsonType`, only when the value is of that type: `ref` refused only as a string, `ref: null` stays a plain todo), its `then:` consequences apply (`Require.present`, `Require.absent`, `Require.pattern`, `Require.oneOf`, `Require.anyOf` on a field), or with `refuse: true` the object is refused; else its `otherwise:` ones. `contains` takes one value or a list (any of them); an enum constant stands for its name |
| `@When.present(field, thenIs: A, elseIs: B)` (also `equals`, `contains`) | a field | the value — each element, for a list field — is an `A` record when the condition holds on it, else a `B` record (a list entry with `ref` is a pointer entry) |

Read with `ObjectModelRules`, every class carries a `ConceptSpec` (`cls.concept`: model, format major, its `locations` (`StorageSpec`s with their names, in declaration order; `storage` the first), write mode, targets, schema identity, openness, its `anyPresent` and `onePresent` key sets, `dependentRequired` (`DependentSpec`s), `listBounds` (`ListBoundSpec`s), `minProperties`, `mapRoot`, `refuses` (`KeySetSpec`s)) and every field a `FieldSpec` (`field.spec`: key, rules, `values` or `integerValues` (`domain`: either), `patternKeys`, `ReferenceSpec`, `InverseSpec`, `AlternativesSpec` with its `ShapeSpec`s, the union's `JsonType`s, a field rule's `WhenSpec`); a concept's rules are `cls.concept.rules` (`WhenSpec` with its `RequireSpec`s). `whenHolds(rule, json, keyOf)` (with a type test: `isOfJsonType`) and `whenViolations(cls, json)` (the rules, the `@AnyPresent` and `@OnePresent` sets, the dependent keys, the list bounds, the refused combinations and `@MinProperties`) evaluate them on a value as read — the reference a generated Dart or TypeScript validator follows. `discriminate(alternatives, classes, enums)` says how a reader tells the alternatives apart, one `AlternativeDiscriminator` each: the JSON type, the required keys only that class has, a constant's value (two strings by value lists sharing no value), and whether it is distinct — what a generator's typed reader decides by. A class read with other rules gets the defaults: not stored, closed, every target; fields keyed by their Dart name, optional.

`validateObjectModel(classes, enums)` returns the definition's problems as `ObjectModelFinding`s: a reference or inverse naming nothing, a pattern that does not compile, a default outside its domain, a values list on an enum field, a concept with no target, a key used twice in a concept, two format majors, a stored concept without a write discipline, a value keyword on a field it does not apply to (`keywordNotApplicable`: `minimum` / `maximum` on a number, `minLength` / `maxLength` on a string, `minItems` / `maxItems` on a list, `itemMinLength` / `itemMaxLength` on a list of strings, `itemMinItems` / `itemMaxItems` on a list of lists), a minimum above its maximum (`minimumAboveMaximum`), alternatives that list nothing (`alternativesEmpty`), name no class or enum (`alternativeUnknown`), are given as both `@OneOf` and `@AnyOf` (`alternativesTwice`) or, for `@OneOf`, cannot be told apart (`alternativesIndistinct`), and a union type that is empty (`unionEmpty`), on a field not typed `Object` (`unionNotObject`) or beside alternatives (`unionWithAlternatives`), and conditional rules naming a field the class lacks (`whenUnknownField`), without a consequence (`whenEmpty`), testing `contains` on a field that is no list (`whenContainsNotList`) or choosing a class the model lacks (`whenTypeUnknown`), a map whose key is no `String` (`mapKeyNotString`), a key pattern on a field that is no map (`keyPatternNotMap`), a constant outside its field's type (`constOutsideType`), and a media type on a field that is no string (`mediaTypeNotString`) or not of the form `type/subtype` (`mediaTypeInvalid`), and a concept with two locations of one name (`locationNameTwice`; unnamed counts as one name) or of different formats (`locationFormatsDiffer`), an `@AnyPresent` set of fewer than two fields (`anyPresentTooFew`), naming a field the class lacks (`anyPresentUnknownField`) or a required one (`anyPresentRequired`), a list alternative whose `whenContains` and `maxItemsWhenContains` do not come together (`listConditionIncomplete`; crossed element bounds are `minimumAboveMaximum`, a constant that is no string, number or boolean `constOutsideType`), a type test the tested field can never meet (`whenOfTypeImpossible`), a list nested deeper than a list of lists (`listTooDeep`), values that mix strings and numbers (`valuesMixed`), list nothing (`valuesEmpty`, a string alternative's too) or do not fit the field (`valuesOutsideType`: strings on a string field, whole numbers on an `int` one, either on `Object`), `unique` on no list, `notConst` on no string or list of strings, `itemMinimum` / `itemMaximum` on no list of numbers and `minProperties` on no map (`keywordNotApplicable`), a `notConst` that is no string, number or boolean (`constOutsideType`), `nullable` on an optional field (`nullableNotRequired`) or a non-nullable Dart type (`nullableTypeNotNullable`), an `@OnePresent` set as an `@AnyPresent` one (`onePresentTooFew`, `onePresentUnknownField`, `onePresentRequired`), a dependent key requiring nothing (`dependentEmpty`), naming a field the class lacks (`dependentUnknownField`) or itself (`dependentSelf`), a list bound naming a field the class lacks (`listBoundUnknownField`), on no list (`listBoundNotList`) or lifted by a required field (`listBoundNeverApplies`), a negative `minProperties` or `minItems` (`minPropertiesNegative`) or one a closed class cannot meet (`minPropertiesUnreachable`), `@PatternKeys` on no map (`patternKeysNotMap`), on a required field (`patternKeysRequired`), beside a key pattern (`patternKeysWithKeyPattern`), matching a fixed key (`patternKeysOverlap`) or given twice (`patternKeysTwice`), a refused combination that is empty or holds an empty key set (`refusesEmpty`) or names a field the class lacks (`refusesUnknownField`), and a `@MapRoot` class that is not one map field (`mapRootShape`).

## The JSON Schema writer

`JsonSchemaWriter(classes, enums, hooks: …).schemaFor(rootClass)` writes the JSON Schema (draft 2020-12) of a root class from the read model; `JsonSchemaWriter.encode(schema)` gives its text (two-space indentation, one trailing newline).

- **The root:** `$schema`, `$id` (from `@SchemaIdentity`, or `id:`), `title` (the class name, or `title:`), the version as `$comment`, the class's doc comment as `description`.
- **Objects:** `properties` in field declaration order, named by `@Field(key:)` or the Dart name; `required` from `@Field(required:)`; `additionalProperties` from openness (`@Open`, else closed); `@PatternKeys` fields as `patternProperties: {pattern: value schema}` beside `properties`; `@MinProperties` as `minProperties`; a `@MapRoot` class as its map's schema (`type: object`, `propertyNames`, `additionalProperties`, no `properties`), at the root of its file too.
- **Fields:** the doc comment (or `@Field(doc:)`) as `description`; the Dart type as `string`, `integer`, `number`, `boolean`, `date-time`, or an array of its element; a class or enum as a `$ref` into `$defs`; `@Field(type:)` refines it (`date`, `date-time`, `time`, `uri`, `email` as string formats); `pattern`, `enum` (`@Field(values:)`, strings or whole numbers, or the enum's constants), `not: {const}` (`@Field(notConst:)`) — on a list each on its `items`, on a map on its `additionalProperties` — and `default` (an enum constant by its bare name); `uniqueItems` (`unique:`), `minProperties` on a map, the element bounds (`itemMinimum`, `itemMaximum`) as `minimum` / `maximum` on the list's `items`; a map of nullable values (`Map<String, T?>`) admits null per value; `minimum`, `maximum`, `minLength`, `maxLength`, `minItems`, `maxItems` as written, the element lengths (`itemMinLength`, `itemMaxLength`) as `minLength` / `maxLength` on the list's `items`; a list of lists as an array of arrays, the inner count (`itemMinItems`, `itemMaxItems`) as `minItems` / `maxItems` on the `items` (`items: {type: array, minItems: 1, items: {type: string}}`); a field typed `Object` as any value.
- **Alternatives and union types:** `@OneOf` / `@AnyOf` as `oneOf` / `anyOf` of the alternatives (a class or enum as a `$ref`, a list as an array of its element with its list keywords — `minItems`, `maxItems`, `uniqueItems`, `not: {contains: {const}}`, `if: {contains: {const}}` / `then: {maxItems}` —, a shape as its typed value with its bounds, values (`enum`) and refused constant (`not: {const}`), a constant as `const`), on the list's `items` for a list field; `@UnionOf` as a type list (`["object", "string"]`).
- **Maps, constants and media types:** a map as an object with `additionalProperties` (the value's schema; any value for `Object`) and `propertyNames` (`@Field(keyPattern:)`); `@Field(constValue:)` as `const` (an enum constant by its bare name; an optional field admits null beside it through `anyOf`); `@Field(mediaType:)` as `contentMediaType`.
- **Key sets:** a concept's first `@AnyPresent` as its `anyOf: [{required: [a]}, {required: [b]}, ...]`, each further set as an `allOf` entry `{anyOf: [...]}`; `@OnePresent` the same as `oneOf`; the dependent keys as `dependentRequired: {a: [b]}`; the first `@ListBound` as the object's `if: {not: {required: [b]}}` / `then: {properties: {list: {minItems}}}`, each further one as an `allOf` entry; the `@Refuses` combinations as the object's `not: {anyOf: [{allOf: [...]}, ...]}`, one `allOf` per combination: `not: {required: [k]}` for each key of a none-set, `anyOf` of `required` for an any-set, `required` for an all-set.
- **Conditional rules:** a concept's `@When`s as `allOf` of `if` (the tested key required, with its `type` for a present test with `ofType:`, its `const` / `enum` for equals, an array that `contains` it for contains) / `then` / `else` (`required`, a refused key as `false`, a key's `pattern` or alternatives; `then: false` for a refused object); a field's `@When` as `if` / `then` / `else` of the two `$ref`s, on the list's `items` for a list field.
- **Optional means omitted or null:** an optional field admits `null` beside its type (`["string", "null"]`, or `anyOf` with a `$ref`); a required one refuses it, unless `@Field(nullable: true)`: then it is in `required` and admits `null`.
- **Deterministic:** the same model and hooks give the same text; `$defs` sorted by name.

`SchemaHooks` is where a model's schemas differ: `includeField`, `propertyKey`, `isRequired`, `isOpen`, `opaqueSchema` (default: any value), `refinedType`, and `fieldKeywords`, `classKeywords`, `rootKeywords` to add or change keywords. The defaults read the vocabulary, so a model read with other rules gets every field optional and every object closed.

The tests validate the written schemas against the draft 2020-12 meta-schema and good and bad sample files (`test/fixtures/samples/`) against the schemas with the workspace's validator, `package:tom_aibuild_base/json_schema.dart`.

## Regenerating the SDK summary

The embedded summary is a build artefact: when the Dart SDK or the analyzer major moves, build an analyzer `sdk_summary.sum` for the new SDK and split it into the chunk set:

```text
dart run tool/split_sdk_summary.dart <path to sdk_summary.sum> lib/src/sdk_summary
```

The chunks are never edited or merged by hand.

## Tests

`testkit :test` from this folder. The reader and vocabulary tests read the annotated fixture model in `test/fixtures/sample_model`; it depends on this package for the vocabulary, and the tests write its package config (`test/support/fixture_package.dart`) instead of running `dart pub get` there. `test/dart_style_pin_test.dart` fails when the SDK's formatter moves past the pin: move `dart_style` in `pubspec.yaml` and `kDartStyleVersion` together.
