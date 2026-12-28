/// The JSON Schema validator of the Tom build tools: Draft 7 and Draft
/// 2020-12 (`$dynamicRef` included) with python-jsonschema's semantics,
/// resolving every reference offline through a [JsonSchemaRegistry] of
/// vendored schemas. A package's tests import this library alone:
///
/// ```dart
/// final registry = JsonSchemaRegistry.withMetaSchemas()
///   ..addDirectory('tool/standards');
/// final validator = JsonSchemaValidator(schema, registry: registry);
/// expect(validator.errors(document), isEmpty);
/// ```
library;

export 'src/json_schema/json_schema_validator.dart'
    show
        JsonSchemaError,
        JsonSchemaValidator,
        comparePaths,
        isJsonType,
        sortedByPath;
export 'src/json_schema/json_schema_registry.dart'
    show
        JsonSchemaDialect,
        JsonSchemaReferenceError,
        JsonSchemaRegistry,
        JsonSchemaScope,
        resolveUri;
export 'src/json_schema/python_semantics.dart' show pyRepr, pythonRegExp;
