import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:path/path.dart' as p;

import 'read_model.dart';

/// Serializes a constant value the way the reader does (see
/// [ModelReader.serializeConstant]); handed to the [ModelRules] hooks that
/// read annotation values of their own.
///
/// [path] is the dotted path of the argument, named in the error an
/// unserializable value raises; [qualifiedEnums] writes an enum constant as
/// `EnumType.constant` (true) or as its bare name (false).
typedef ConstantSerializer = Object? Function(
  DartObject value,
  String path, {
  bool qualifiedEnums,
});

/// What a [ModelRules] hook is told about the class being read.
class ClassContext {
  /// The class [element], named [name], with its [annotations] as read.
  const ClassContext({
    required this.element,
    required this.name,
    required this.annotations,
    required this.serialize,
  });

  /// The resolved class.
  final ClassElement element;

  /// The class name.
  final String name;

  /// The class annotations, already read.
  final List<AnnotationData> annotations;

  /// The reader's constant serializer, for hooks that read annotation values
  /// themselves.
  final ConstantSerializer serialize;
}

/// What a [ModelRules] hook is told about the field being read.
class FieldContext {
  /// The field [element] of class [className], named [name], with its
  /// declared [type] and its [annotations] as read.
  const FieldContext({
    required this.element,
    required this.className,
    required this.name,
    required this.type,
    required this.annotations,
    required this.serialize,
  });

  /// The resolved field.
  final FieldElement element;

  /// The name of the class the field is declared in.
  final String className;

  /// The field name.
  final String name;

  /// The declared type.
  final DartType type;

  /// The field annotations, already read.
  final List<AnnotationData> annotations;

  /// The reader's constant serializer, for hooks that read annotation values
  /// themselves.
  final ConstantSerializer serialize;
}

/// The model-specific rules a [ModelReader] applies on top of its generic
/// reading of annotated Dart classes.
///
/// The base reads every model the same way: classes and their own instance
/// fields, enums with their constants, annotations with constant-folded
/// arguments, and the type classification of each field (list, nullable,
/// enum, class). What differs between models — which files hold the model,
/// which types are opaque leaves rather than classes to expand, which constant
/// objects are written as JSON objects, and anything a model reads beyond the
/// generic facts — is decided here. Subclass it and override the hooks a model
/// needs; every hook has a neutral default, so `const ModelRules()` reads a
/// plain annotated model.
///
/// A rule that does not fit a hook stays with its generator (a reader
/// subclass) rather than bending the base.
class ModelRules {
  /// The neutral rules: every Dart file under `lib/src` except build-version
  /// artifacts, no opaque types, no constant objects serialized, no extras.
  const ModelRules();

  /// The folder [ModelReader.analyzePackage] reads under the package's
  /// [libPath]. Default: `lib/src`.
  String sourceDirectory(String libPath) => p.join(libPath, 'src');

  /// Whether the Dart file [filePath] under [sourceDir] belongs to the model.
  ///
  /// Default: every file except `*.versioner.dart` build-version artifacts
  /// (a static-only class with a private constructor, never a model class).
  bool includeFile(String sourceDir, String filePath) =>
      !filePath.endsWith('.versioner.dart');

  /// Whether a field of type [typeName] (the bare class name, without `?`)
  /// is a leaf the model does not expand, although it names a class.
  ///
  /// An opaque type is neither complex nor primitive: [ModelField.isOpaque]
  /// is set, and a list of it is not complex. Default: none.
  bool isOpaqueType(String typeName) => false;

  /// Whether a constant object of class [type] is serialized as a JSON object
  /// of its fields (in declaration order, null fields left out, default
  /// values written) wherever it appears in an annotation argument.
  ///
  /// A constant object of a class this answers false for stops the run
  /// ([UnserializableAnnotationArgument]): an argument the reader silently
  /// lost would reach no consumer. Default: none.
  bool serializesObject(InterfaceType type) => false;

  /// The value written for argument [argument] of annotation [annotation]
  /// (both by name), or [ModelRules.readAsUsual] to serialize [value] as
  /// usual. A hook returns `null` to leave the argument out.
  ///
  /// Default: every argument read as usual.
  Object? overrideArgument(
    String annotation,
    String argument,
    DartObject value,
  ) => readAsUsual;

  /// Model-specific facts of a class, kept in [ModelClass.extras].
  /// Default: none.
  Map<String, Object?> classExtras(ClassContext context) => const {};

  /// Model-specific facts of a field, kept in [ModelField.extras].
  /// Default: none.
  Map<String, Object?> fieldExtras(FieldContext context) => const {};

  /// The value [overrideArgument] returns to have an argument read as usual.
  static const Object readAsUsual = _ReadAsUsual();
}

class _ReadAsUsual {
  const _ReadAsUsual();
}
