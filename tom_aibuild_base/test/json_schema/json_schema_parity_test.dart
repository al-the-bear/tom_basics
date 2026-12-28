/// The validator against Python's `jsonschema` on the standards'
/// meta-schemas (OpenAPI 3.1 with its `$dynamicRef` dialect, JSON Schema
/// 2020-12, AsyncAPI 3.0.0 in Draft 7), as tom_specs_clitool's
/// `tool/standards/validate_standard.py` validates `tomspecs :ir-emit`
/// output: valid documents give no error, invalid ones the same errors at
/// the same paths in the same words.
///
/// Each fixture document has its expected output beside it
/// (`<name>.expected.txt`, one `<path> | <keyword> | <message>` line per
/// error, sorted by path as the script sorts them), recorded from jsonschema
/// 4.26 with referencing. Where Python with both modules is installed, the
/// test also runs it on every fixture and compares live; elsewhere that
/// half is skipped, naming why.
///
/// Test IDs: AIBBAS-JSP-1..2.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart';

final _fixtures = p.join('test', 'json_schema', 'fixtures');
final _standards = p.join(_fixtures, 'standards');
final _documents = p.join(_fixtures, 'documents');

const _schemas = {
  'openapi': (
    'openapi-3.1/schema-base-2022-10-07.json',
    JsonSchemaDialect.draft2020_12,
  ),
  'jsonschema': (
    'jsonschema-2020-12/schema.json',
    JsonSchemaDialect.draft2020_12,
  ),
  'asyncapi': ('asyncapi-3.0.0/asyncapi-3.0.0.json', JsonSchemaDialect.draft7),
};

/// The standard a fixture is validated against: its name's first part.
String _standardOf(String file) => p.basename(file).split('_').first;

List<String> _documentFiles() =>
    Directory(_documents)
        .listSync()
        .whereType<File>()
        .map((f) => f.path)
        .where((f) => f.endsWith('.json'))
        .toList()
      ..sort();

final _registry = JsonSchemaRegistry.withMetaSchemas()
  ..addDirectory(_standards);
final _validators = <String, JsonSchemaValidator>{};

List<String> _dart(String file) {
  final standard = _standardOf(file);
  final validator = _validators.putIfAbsent(standard, () {
    final (schema, dialect) = _schemas[standard]!;
    return JsonSchemaValidator(
      jsonDecode(File(p.join(_standards, schema)).readAsStringSync()),
      registry: _registry,
      dialect: dialect,
    );
  });
  final document = jsonDecode(File(file).readAsStringSync());
  return [
    for (final e in sortedByPath(validator.errors(document)))
      '${e.location} | ${e.keyword} | ${e.message}',
  ];
}

/// validate_standard.py's validation, printing each error's keyword too.
const _python = r'''
import glob, json, os, sys
from jsonschema import Draft7Validator, Draft202012Validator
from referencing import Registry, Resource
std = sys.argv[1]
classes = {"openapi": ("openapi-3.1/schema-base-2022-10-07.json", Draft202012Validator),
           "jsonschema": ("jsonschema-2020-12/schema.json", Draft202012Validator),
           "asyncapi": ("asyncapi-3.0.0/asyncapi-3.0.0.json", Draft7Validator)}
reg = Registry()
for path in glob.glob(os.path.join(std, "**", "*.json"), recursive=True):
    c = json.load(open(path, encoding="utf-8"))
    if "$id" in c:
        reg = reg.with_resource(c["$id"].rstrip("#"), Resource.from_contents(c))
out = {}
for kind, doc in zip(sys.argv[2::2], sys.argv[3::2]):
    f, V = classes[kind]
    schema = json.load(open(os.path.join(std, f), encoding="utf-8"))
    d = json.load(open(doc, encoding="utf-8"))
    errs = sorted(V(schema, registry=reg).iter_errors(d), key=lambda e: list(e.absolute_path))
    out[doc] = ["%s | %s | %s" % ("/".join(str(p) for p in e.absolute_path),
                e.validator if e.validator is not None else "false", e.message) for e in errs]
print(json.dumps(out))
''';

final String _py = Platform.isWindows ? 'py' : 'python3';

/// Why Python's jsonschema cannot run here, or null when it can.
final String? _noPython = () {
  try {
    final r = Process.runSync(_py, [
      if (Platform.isWindows) '-3',
      '-c',
      'import jsonschema, referencing',
    ]);
    return r.exitCode == 0
        ? null
        : 'needs Python with jsonschema and referencing';
  } on ProcessException {
    return 'needs Python ($_py is not on the PATH)';
  }
}();

void main() {
  test('AIBBAS-JSP-1: every fixture gives the errors jsonschema recorded '
      'for it [2026-12-28]', () {
    final files = _documentFiles();
    expect(files, hasLength(greaterThanOrEqualTo(7)));
    for (final f in files) {
      final expected = const LineSplitter().convert(
        File(p.setExtension(f, '.expected.txt')).readAsStringSync(),
      );
      expect(_dart(f), expected, reason: p.basename(f));
    }
    // The invalid fixtures reach the dialect through $dynamicRef, the
    // unevaluated keywords and the applicators' context.
    expect(
      _dart(p.join(_documents, 'openapi_invalid.json')),
      contains(
        'components/schemas/Order/type | anyOf | 12 is not valid under any '
        'of the given schemas',
      ),
    );
  });

  test('AIBBAS-JSP-2: jsonschema, run live, agrees on every fixture '
      '[2026-12-28]', () {
    final files = _documentFiles();
    final r = Process.runSync(_py, [
      if (Platform.isWindows) '-3',
      '-c',
      _python,
      _standards,
      for (final f in files) ...[_standardOf(f), f],
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final python = jsonDecode('${r.stdout}') as Map<String, Object?>;
    for (final f in files) {
      expect(_dart(f), python[f], reason: p.basename(f));
    }
  }, skip: _noPython);
}
