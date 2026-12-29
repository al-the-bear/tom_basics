/// What a generator of a Dart-authored object model needs regardless of the
/// model it generates: an analyzer driver for the model package and a generic
/// reader of its annotated classes, with [ModelRules] for model-specific
/// rules; and the writing side — a deterministic [PackageTreeWriter],
/// [formatDart] with the pinned `dart_style`, manifest writers and version
/// readers for every language, and `.gitignore` handling; and the object
/// models' annotation vocabulary with [ObjectModelRules], which reads it into
/// [ConceptSpec] and [FieldSpec], and [validateObjectModel]; and the JSON
/// Schema writer ([JsonSchemaWriter], draft 2020-12, with [SchemaHooks]).
library;

export 'src/analyzer_bootstrap.dart'
    show createAnalysisDriver, UnresolvedPackageException;
export 'src/dart_format.dart'
    show
        formatDart,
        DartFormat,
        DartFormatFailure,
        kDartStyleVersion,
        pubspecLanguageVersion;
export 'src/gitignore.dart';
export 'src/json_schema_writer.dart';
export 'src/manifests.dart';
export 'src/model_reader.dart' show ModelReader, UnserializableValue;
export 'src/object_model.dart';
export 'src/model_rules.dart'
    show ModelRules, ClassContext, FieldContext, ConstantSerializer;
export 'src/package_resolution.dart' show declaresDependencies;
export 'src/package_tree_writer.dart';
export 'src/read_model.dart';
export 'src/vocabulary.dart';
