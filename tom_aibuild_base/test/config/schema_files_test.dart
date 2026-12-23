/// The JSON schemas (the build files', the model's) written from their
/// Dart declarations.
///
/// Test IDs: AIBBAS-SCH-1..5.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('aibb_sch_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('AIBBAS-SCH-1: the build files\' and the model\'s schemas are '
      'written, then current; --check writes nothing [2026-12-21]', () {
    final first = writeSchemaFiles(tmp.path);
    expect(first.map((r) => p.basename(r.path)), [
      'buildkit_master.schema.json',
      'buildkit.schema.json',
      'buildkit_model.schema.json',
    ]);
    expect(first.every((r) => r.written && !r.current), isTrue);
    final again = writeSchemaFiles(tmp.path);
    expect(again.every((r) => r.current && !r.written), isTrue);
    final file = File(first.first.path)..writeAsStringSync('{}');
    final check = writeSchemaFiles(tmp.path, check: true);
    expect(check.first.current, isFalse);
    expect(check.first.written, isFalse);
    expect(file.readAsStringSync(), '{}');
  });

  test('AIBBAS-SCH-2: the written text is draft-07 JSON with its header', () {
    final json =
        jsonDecode(renderSchema(buildkitSchemaDocuments.first))
            as Map<String, Object?>;
    expect(json[r'$schema'], 'http://json-schema.org/draft-07/schema#');
    expect(json['title'], 'buildkit_master.yaml');
    expect(json['additionalProperties'], isFalse);
    expect((json['definitions']! as Map).keys, contains('checks'));
  });

  test('AIBBAS-SCH-3: checks: in both files, scopes: in the workspace file; '
      'off entries and exceptions require a reason', () {
    Map<String, Object?> doc(int i) =>
        jsonDecode(renderSchema(buildkitSchemaDocuments[i]))
            as Map<String, Object?>;
    final master = doc(0);
    final project = doc(1);
    expect((master['properties']! as Map)['checks'], {
      r'$ref': '#/definitions/checks',
    });
    expect((master['properties']! as Map).containsKey('scopes'), isTrue);
    expect((project['properties']! as Map).containsKey('scopes'), isFalse);
    final defs = project['definitions']! as Map;
    final exception = defs['checkException'] as Map;
    expect(exception['required'], ['rule', 'reason']);
    final off = ((defs['checks'] as Map)['properties'] as Map)['off'] as Map;
    expect((off['additionalProperties'] as Map)['minLength'], 1);
  });

  test('AIBBAS-SCH-4: rendering is stable (the same text twice)', () {
    for (final d in buildkitSchemaDocuments) {
      expect(renderSchema(d), renderSchema(d));
    }
  });

  test('AIBBAS-SCH-5: the workspace file declares natures at its top level '
      'and per nested tool, as tom_build_base reads them [2026-12-23]', () {
    final json =
        jsonDecode(renderSchema(buildkitSchemaDocuments.first))
            as Map<String, Object?>;
    final props = json['properties']! as Map<String, Object?>;
    expect(
      (props['natures']! as Map)[r'$ref'],
      '#/definitions/natureDeclarations',
    );
    final tool =
        ((props['nested_tools']! as Map)['additionalProperties']!
                as Map)['properties']!
            as Map;
    expect(
      (tool['natures']! as Map)[r'$ref'],
      '#/definitions/natureDeclarations',
    );
    final decl = ((json['definitions']! as Map)['natureDeclarations']! as Map);
    final entry =
        ((((decl['additionalProperties']! as Map)['properties']!
                    as Map)['when']!
                as Map)['items']!
            as Map);
    expect((entry['properties']! as Map).keys, [
      'buildkit',
      'file',
      'pattern',
      'key',
      'in',
      'dependency',
    ]);
    expect(entry['additionalProperties'], isFalse);
    expect((decl['propertyNames']! as Map)['pattern'], r'^[a-z][a-z0-9-]*$');
  });
}
