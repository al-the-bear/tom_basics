/// What a generator of a Dart-authored object model needs regardless of the
/// model it generates: an analyzer driver for the model package and a generic
/// reader of its annotated classes, with [ModelRules] for model-specific
/// rules.
library;

export 'src/analyzer_bootstrap.dart'
    show createAnalysisDriver, UnresolvedPackageException;
export 'src/model_reader.dart' show ModelReader, UnserializableValue;
export 'src/model_rules.dart'
    show ModelRules, ClassContext, FieldContext, ConstantSerializer;
export 'src/package_resolution.dart' show declaresDependencies;
export 'src/read_model.dart';
