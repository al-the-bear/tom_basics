# Tom OM Generator Base

What a generator of a Dart-authored object model needs regardless of the model it generates: an analyzer driver for the model package, and a generic reader of its annotated classes with an extension point for the model's own rules.

A model is written in Dart as annotated classes and enums. A generator reads it once with this package and emits whatever it emits from the read model; it never touches the analyzer itself.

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

One library, `package:tom_om_generator_base/tom_om_generator_base.dart`.

### `createAnalysisDriver(packagePath)`

An analyzer `AnalysisDriver` for the Dart package at `packagePath`, resolving `package:` URIs through its `.dart_tool/package_config.json`. The Dart SDK's element model comes from a summary embedded in the package (`lib/src/sdk_summary/`), so no installed Dart SDK is needed at run time.

- A package that declares dependencies but has no package config is refused with `UnresolvedPackageException`: analysing it would resolve none of its imports. Run `dart pub get` there first.
- A package without dependencies needs no package config.
- `declaresDependencies(packageRoot)` answers the question the refusal asks.

### `ModelReader(driver, rules)`

Reads every model file of a package into `classes` (`Map<String, ModelClass>`) and `enums` (`Map<String, ModelEnum>`), keyed by name. `analyzePackage(libPath)` reads the folder the rules name (default `lib/src`) and throws a `StateError` when it does not exist. Several calls accumulate.

- **Classes**: their own instance fields in declaration order (statics and inherited fields left out), their annotations, their doc comment and their superclass chain (`superclassNames`, nearest first, resolved into other packages).
- **Enums**: their constants in declaration order, with each constant's doc comment.
- **Doc comments**: cleaned of their markers; a field without one inherits the nearest documented declaration of the same name in its superclass chain, as dartdoc does.
- **Annotations** (`AnnotationData`): the class name and the constant-folded arguments, keyed by the annotation class's field names. Default values are written, a `Type` becomes its class name, an enum constant `EnumType.constant`, a list a list, a map a JSON object with string keys. A constant object becomes a JSON object of its fields only when the rules serialize its class; otherwise the run stops with `UnserializableAnnotationArgument`, naming the class, the member, the annotation and the argument.
- **`serializeConstant(value, path)`**: the same serialization, for a rule reading annotation values itself; it throws `UnserializableValue`.

### The type classification (`ModelField`)

Applied in this order:

| Declared type | Classified as |
| --- | --- |
| `List<T>` | `isList`; `listElementTypeName`, `listElementIsEnum`, `listElementIsComplex` (a class that is not primitive, enum or opaque) |
| an enum | `isEnum`, with `enumValues` and `enumValueDocs` |
| a class the rules declare opaque | `isOpaque`: a leaf, neither complex nor primitive |
| `String`, `int`, `double`, `bool`, `num`, `DateTime` | `isPrimitive` |
| any other type | `isComplex`: it expands into its class's subtree (an unresolved type too) |

Nullability (`isNullable`, `?` kept in `typeName`) changes no kind. `isPrimitiveTypeName` and `stripNullable` ask the same of a bare type name.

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

## Regenerating the SDK summary

The embedded summary is a build artefact: when the Dart SDK or the analyzer major moves, build an analyzer `sdk_summary.sum` for the new SDK and split it into the chunk set:

```text
dart run tool/split_sdk_summary.dart <path to sdk_summary.sum> lib/src/sdk_summary
```

The chunks are never edited or merged by hand.

## Tests

`testkit :test` from this folder. The reader tests read the annotated fixture model in `test/fixtures/sample_model` (no dependencies, so it needs no package config).
