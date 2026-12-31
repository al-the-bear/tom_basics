import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/src/dart/analysis/driver.dart';

import 'model_rules.dart';
import 'read_model.dart';

/// Reads the classes and enums of an annotated Dart model package with the
/// analyzer, into [classes] and [enums], applying the model's [rules].
class ModelReader {
  /// A reader on an already-configured [AnalysisDriver] (see
  /// `createAnalysisDriver`) with the model's [rules].
  ///
  /// The driver is passed in rather than built: resolution needs the scanned
  /// package's own package config — a fact only the caller knows — and a
  /// shared driver reuses its resolution cache across readers.
  ModelReader(this._driver, this.rules);

  final AnalysisDriver _driver;

  /// The model-specific rules applied on top of the generic reading.
  final ModelRules rules;

  /// Every class read so far, keyed by class name.
  ///
  /// It accumulates across [analyzePackage] calls and is never cleared:
  /// calling it twice yields the union of both packages.
  final Map<String, ModelClass> classes = {};

  /// Every enum read so far, keyed by type name; accumulates like [classes].
  final Map<String, ModelEnum> enums = {};

  /// Reads every Dart file of the model under [packageLibPath] (the folder
  /// [ModelRules.sourceDirectory] names, the files [ModelRules.includeFile]
  /// admits) into [classes] and [enums].
  ///
  /// Throws a [StateError] when the source folder does not exist, and an
  /// [UnserializableAnnotationArgument] when an annotation argument cannot be
  /// serialized.
  Future<void> analyzePackage(String packageLibPath) async {
    final sourceDir = rules.sourceDirectory(packageLibPath);
    if (!Directory(sourceDir).existsSync()) {
      throw StateError('Source directory not found: $sourceDir');
    }
    final dartFiles =
        Directory(sourceDir)
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => f.path)
            .where((path) => path.endsWith('.dart'))
            .where((path) => rules.includeFile(sourceDir, path))
            .toList()
          ..sort();

    for (final path in dartFiles) {
      _driver.addFile(path);
    }
    for (final path in dartFiles) {
      final result = await _driver.getResolvedUnit(path);
      if (result is ResolvedUnitResult) _readUnit(result.unit);
    }
  }

  void _readUnit(CompilationUnit unit) {
    for (final declaration in unit.declarations) {
      if (declaration is ClassDeclaration) {
        final element = declaration.declaredFragment?.element;
        if (element != null) _readClass(element);
      } else if (declaration is EnumDeclaration) {
        final element = declaration.declaredFragment?.element;
        if (element != null) _readEnum(element);
      }
    }
  }

  void _readClass(ClassElement element) {
    final className = element.name ?? '';
    if (className.isEmpty) return;

    final annotations = _readAnnotations(
      element.metadata,
      className: className,
      member: className,
    );
    final fields = <ModelField>[
      for (final field in element.fields)
        if (!field.isStatic &&
            !field.isEnumConstant &&
            (field.name ?? '').isNotEmpty)
          _readField(element, className, field),
    ];

    classes[className] = ModelClass(
      name: className,
      fields: fields,
      annotations: annotations,
      docComment: cleanDocComment(element.documentationComment),
      superclassNames: _superclassNames(element),
      extras: rules.classExtras(
        ClassContext(
          element: element,
          name: className,
          annotations: annotations,
          serialize: serializeConstant,
        ),
      ),
    );
  }

  ModelField _readField(
    ClassElement owner,
    String className,
    FieldElement field,
  ) {
    final name = field.name!;
    final annotations = _readAnnotations(
      field.metadata,
      className: className,
      member: name,
    );
    final extras = rules.fieldExtras(
      FieldContext(
        element: field,
        className: className,
        name: name,
        type: field.type,
        annotations: annotations,
        serialize: serializeConstant,
      ),
    );
    return _classifyField(
      name,
      field.type,
      annotations,
      _resolveFieldDoc(owner, name, field.documentationComment),
      extras,
    );
  }

  void _readEnum(EnumElement element) {
    final enumName = element.name ?? '';
    if (enumName.isEmpty) return;
    enums[enumName] = ModelEnum(
      name: enumName,
      values: _enumValues(element),
      valueDocs: _enumValueDocs(element),
      docComment: cleanDocComment(element.documentationComment),
    );
  }

  /// Whether [type] (named [typeName]) is a class whose subtree a list
  /// element or map value expands into: not a primitive, not opaque, a class.
  bool _isClassToExpand(DartType type, String typeName) =>
      !isPrimitiveTypeName(typeName) &&
      !rules.isOpaqueType(stripNullable(typeName)) &&
      type is InterfaceType &&
      type.element is ClassElement;

  /// The field [name] of [type] classified: map first, then list, enum,
  /// opaque, primitive, complex.
  ModelField _classifyField(
    String name,
    DartType type,
    List<AnnotationData> annotations,
    String docComment,
    Map<String, Object?> extras,
  ) {
    final isNullable = type.nullabilitySuffix == NullabilitySuffix.question;

    if (type is InterfaceType &&
        type.element.name == 'Map' &&
        type.typeArguments.length == 2) {
      final key = type.typeArguments.first;
      final value = type.typeArguments.last;
      final keyName = _typeDisplayName(key);
      final valueName = _typeDisplayName(value);
      final valueIsEnum = _enumElementOf(value) != null;
      return ModelField(
        name: name,
        typeName: 'Map<$keyName, $valueName>',
        isNullable: isNullable,
        isMap: true,
        mapKeyTypeName: keyName,
        mapValueTypeName: valueName,
        mapValueIsEnum: valueIsEnum,
        mapValueIsComplex: !valueIsEnum && _isClassToExpand(value, valueName),
        annotations: annotations,
        docComment: docComment,
        extras: extras,
      );
    }

    if (_isList(type)) {
      final inner = (type as InterfaceType).typeArguments.first;
      // A list of lists: the element is a list, never a class to expand; the
      // innermost element is classified instead (nested at any depth; the
      // validation refuses more than two levels).
      var depth = 1;
      var innermost = inner;
      while (_isList(innermost)) {
        depth++;
        innermost = (innermost as InterfaceType).typeArguments.first;
      }
      final innerName = _listDisplayName(inner);
      final innerIsEnum = depth == 1 && _enumElementOf(inner) != null;
      final innerIsComplex =
          depth == 1 && !innerIsEnum && _isClassToExpand(inner, innerName);
      final deepName = _typeDisplayName(innermost);
      final deepIsEnum = _enumElementOf(innermost) != null;
      return ModelField(
        name: name,
        typeName: 'List<$innerName>',
        isList: true,
        isNullable: isNullable,
        listElementTypeName: innerName,
        listElementIsComplex: innerIsComplex,
        listElementIsEnum: innerIsEnum,
        listDepth: depth,
        innerElementTypeName: depth > 1 ? deepName : null,
        innerElementIsEnum: depth > 1 && deepIsEnum,
        innerElementIsComplex:
            depth > 1 && !deepIsEnum && _isClassToExpand(innermost, deepName),
        annotations: annotations,
        docComment: docComment,
        extras: extras,
      );
    }

    final displayName = _typeDisplayName(type);
    final enumElement = _enumElementOf(type);
    if (enumElement != null) {
      return ModelField(
        name: name,
        typeName: displayName,
        isNullable: isNullable,
        isEnum: true,
        enumValues: _enumValues(enumElement),
        enumValueDocs: _enumValueDocs(enumElement),
        annotations: annotations,
        docComment: docComment,
        extras: extras,
      );
    }

    final baseName = stripNullable(displayName);
    return ModelField(
      name: name,
      typeName: displayName,
      isNullable: isNullable,
      isOpaque: !isPrimitiveTypeName(baseName) && rules.isOpaqueType(baseName),
      annotations: annotations,
      docComment: docComment,
      extras: extras,
    );
  }

  /// The documentation for [fieldName] on [owner]: its own comment when it
  /// has one, else the nearest documented declaration of the same name in the
  /// superclass chain — what dartdoc does. The walk is over resolved
  /// supertypes, so it reaches base classes in other packages.
  static String _resolveFieldDoc(
    ClassElement owner,
    String fieldName,
    String? ownComment,
  ) {
    final own = cleanDocComment(ownComment);
    if (own.isNotEmpty) return own;
    var supertype = owner.supertype;
    while (supertype != null) {
      final doc = cleanDocComment(
        supertype.element.getField(fieldName)?.documentationComment,
      );
      if (doc.isNotEmpty) return doc;
      supertype = supertype.element.supertype;
    }
    return '';
  }

  /// The superclass chain of [element], nearest first, without `Object`.
  static List<String> _superclassNames(ClassElement element) {
    final names = <String>[];
    var supertype = element.supertype;
    while (supertype != null && !supertype.isDartCoreObject) {
      names.add(supertype.element.name ?? '');
      supertype = supertype.element.supertype;
    }
    return names;
  }

  /// [raw] without its `///` / `/** */` markers: the prose, single line
  /// breaks kept.
  static String cleanDocComment(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final cleaned = <String>[];
    for (var line in raw.split('\n')) {
      line = line.trimLeft();
      if (line.startsWith('///') || line.startsWith('/**')) {
        line = line.substring(3);
      } else if (line.startsWith('*/')) {
        line = line.substring(2);
      } else if (line.startsWith('*')) {
        line = line.substring(1);
      }
      if (line.startsWith(' ')) line = line.substring(1);
      cleaned.add(line.trimRight());
    }
    return cleaned.join('\n').trim();
  }

  static bool _isList(DartType type) =>
      type is InterfaceType &&
      type.element.name == 'List' &&
      type.typeArguments.isNotEmpty;

  /// The display name of [type] with a list's element kept
  /// (`List<String>`, `List<List<int>?>`); any other type as
  /// [_typeDisplayName] names it.
  String _listDisplayName(DartType type) {
    if (!_isList(type)) return _typeDisplayName(type);
    final element = (type as InterfaceType).typeArguments.first;
    final name = 'List<${_listDisplayName(element)}>';
    return type.nullabilitySuffix == NullabilitySuffix.question
        ? '$name?'
        : name;
  }

  String _typeDisplayName(DartType type) {
    if (type is InterfaceType) {
      final name = type.element.name ?? 'Unknown';
      return type.nullabilitySuffix == NullabilitySuffix.question
          ? '$name?'
          : name;
    }
    return type.getDisplayString();
  }

  static EnumElement? _enumElementOf(DartType type) =>
      type is InterfaceType && type.element is EnumElement
      ? type.element as EnumElement
      : null;

  static List<String> _enumValues(EnumElement element) =>
      element.constants.map((c) => c.name).whereType<String>().toList();

  static Map<String, String> _enumValueDocs(EnumElement element) {
    final docs = <String, String>{};
    for (final constant in element.constants) {
      final name = constant.name;
      if (name == null) continue;
      final doc = cleanDocComment(constant.documentationComment);
      if (doc.isNotEmpty) docs[name] = doc;
    }
    return docs;
  }

  /// The annotations of [metadata], each with its arguments serialized;
  /// [className] and [member] name the place for the error an unserializable
  /// argument raises.
  List<AnnotationData> _readAnnotations(
    Metadata metadata, {
    required String className,
    required String member,
  }) {
    final result = <AnnotationData>[];
    for (final annotation in metadata.annotations) {
      final element = annotation.element;
      if (element is! ConstructorElement) continue;
      final name = element.enclosingElement.name;
      if (name == null) continue;

      final arguments = <String, Object?>{};
      final value = annotation.computeConstantValue();
      final typeElement = value?.type?.element;
      if (value != null && typeElement is InterfaceElement) {
        for (final field in typeElement.fields) {
          final fieldName = field.name;
          if (fieldName == null || field.isStatic || field.isEnumConstant) {
            continue;
          }
          final fieldValue = value.getField(fieldName);
          if (fieldValue == null || fieldValue.isNull) continue;
          final serialized = _argument(
            name,
            fieldName,
            fieldValue,
            className: className,
            member: member,
          );
          if (serialized != null) arguments[fieldName] = serialized;
        }
      }
      result.add(AnnotationData(name, arguments));
    }
    return result;
  }

  Object? _argument(
    String annotation,
    String argument,
    DartObject value, {
    required String className,
    required String member,
  }) {
    final overridden = rules.overrideArgument(annotation, argument, value);
    if (!identical(overridden, ModelRules.readAsUsual)) return overridden;
    try {
      return serializeConstant(value, argument);
    } on UnserializableValue catch (x) {
      throw UnserializableAnnotationArgument(
        className: className,
        member: member,
        annotation: annotation,
        argument: x.path,
        reason: x.reason,
      );
    }
  }

  /// [obj], a constant value, as a JSON value: a string, number or boolean as
  /// itself; a `Type` as its class name; an enum constant as
  /// `EnumType.constant`, or its bare name when [qualifiedEnums] is false; a
  /// list as a list (null elements left out); a map as a JSON object with
  /// string keys; a constant object of a class the rules serialize
  /// ([ModelRules.serializesObject]), or of the vocabulary's `Shape`,
  /// `Require` or `KeySet`, as a JSON object of its fields in declaration order, null
  /// fields left out and default values written. Null for a null value.
  ///
  /// Anything else throws [UnserializableValue] with [path], the dotted path
  /// of the argument.
  Object? serializeConstant(
    DartObject obj,
    String path, {
    bool qualifiedEnums = true,
  }) {
    if (obj.isNull) return null;
    if (obj.hasKnownValue != true) {
      throw UnserializableValue(path, 'its value is not known at compile time');
    }
    final scalar =
        obj.toStringValue() ??
        obj.toIntValue() ??
        obj.toBoolValue() ??
        obj.toDoubleValue();
    if (scalar != null) return scalar;

    final typeVal = obj.toTypeValue();
    if (typeVal != null) {
      if (typeVal is InterfaceType) return typeVal.element.name ?? '';
      throw UnserializableValue(path, 'a type that is not a class ($typeVal)');
    }

    final type = obj.type;
    final enumElement = type == null ? null : _enumElementOf(type);
    if (enumElement != null) {
      final index = obj.getField('index')?.toIntValue();
      final values = _enumValues(enumElement);
      if (index != null && index >= 0 && index < values.length) {
        return qualifiedEnums
            ? '${enumElement.name ?? ''}.${values[index]}'
            : values[index];
      }
      throw UnserializableValue(path, 'an enum constant without its index');
    }

    final listVal = obj.toListValue();
    if (listVal != null) {
      return [
        for (final e in listVal)
          ?serializeConstant(e, path, qualifiedEnums: qualifiedEnums),
      ];
    }

    final mapVal = obj.toMapValue();
    if (mapVal != null) return _serializeMap(mapVal, path, qualifiedEnums);

    if (type is InterfaceType &&
        (rules.serializesObject(type) || _isVocabularyValue(type))) {
      return _serializeObject(obj, type, path, qualifiedEnums);
    }

    throw UnserializableValue(
      path,
      type is InterfaceType
          ? 'a ${type.element.name} object, a class the rules do not serialize'
          : 'a value of type $type',
    );
  }

  Map<String, Object?> _serializeMap(
    Map<DartObject?, DartObject?> mapVal,
    String path,
    bool qualifiedEnums,
  ) {
    final out = <String, Object?>{};
    for (final MapEntry(:key, :value) in mapVal.entries) {
      final k = key == null
          ? null
          : serializeConstant(key, path, qualifiedEnums: qualifiedEnums);
      if (k is! String) {
        throw UnserializableValue(path, 'a map key that is not a string ($k)');
      }
      out[k] = value == null
          ? null
          : serializeConstant(
              value,
              '$path.$k',
              qualifiedEnums: qualifiedEnums,
            );
    }
    return out;
  }

  /// Whether [type] is a value class of the object-model vocabulary
  /// (`Shape`, `Require`, `KeySet`), which every reader serializes: an annotation argument of the
  /// vocabulary must read under any rules.
  static bool _isVocabularyValue(InterfaceType type) =>
      const {'Shape', 'Require', 'KeySet'}.contains(type.element.name) &&
      type.element.library.uri.toString() ==
          'package:tom_om_generator_base/src/vocabulary.dart';

  Map<String, Object?> _serializeObject(
    DartObject obj,
    InterfaceType type,
    String path,
    bool qualifiedEnums,
  ) {
    final out = <String, Object?>{};
    for (final field in type.element.fields) {
      final fieldName = field.name;
      if (fieldName == null || field.isStatic || field.isEnumConstant) continue;
      final v = obj.getField(fieldName);
      if (v == null || v.isNull) continue;
      final serialized = serializeConstant(
        v,
        '$path.$fieldName',
        qualifiedEnums: qualifiedEnums,
      );
      if (serialized != null) out[fieldName] = serialized;
    }
    return out;
  }
}

/// A constant value [ModelReader.serializeConstant] cannot write, at [path]
/// (the dotted path of the argument), and why. The reader turns it into an
/// [UnserializableAnnotationArgument] naming the class and member; a
/// [ModelRules] hook calling the serializer catches it the same way.
class UnserializableValue implements Exception {
  /// The value at [path] the serializer cannot write, for [reason].
  UnserializableValue(this.path, this.reason);

  /// The dotted path of the argument.
  final String path;

  /// What the serializer found there.
  final String reason;

  @override
  String toString() => '$path: $reason';
}
