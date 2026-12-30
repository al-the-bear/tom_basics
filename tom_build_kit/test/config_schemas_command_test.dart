/// `:config-schemas`: the build files' JSON schemas written from their Dart
/// declarations in tom_aibuild_base, into the Tom root's
/// `.tom/json-schema/buildkit/` (or `--out`).
///
/// Test IDs: BK-CSC-1..3.
@Timeout(Duration(minutes: 2))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit_base/src/v2/executors/config_schemas_executor.dart';

void main() {
  late Directory root;

  setUp(() {
    final tmp = Directory.systemTemp.createTempSync('bk_csc_');
    root = Directory(p.join(tmp.resolveSymbolicLinksSync(), 'root'))
      ..createSync();
    File(p.join(root.path, '.tom', 'tom_root.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('version: 1\ndefaults:\n  config: .tom\n');
    Directory(p.join(root.path, 'ws', 'pkg')).createSync(recursive: true);
  });
  tearDown(() => root.parent.deleteSync(recursive: true));

  Future<(ToolResult, String)> buildkit(List<String> args, String cwd) async {
    final out = StringBuffer();
    final previous = Directory.current;
    Directory.current = cwd;
    try {
      final result = await ToolRunner(
        tool: buildkitTool,
        executors: {
          ...createBuildkitExecutors(),
          configSchemasCommandName: ConfigSchemasExecutor(out: out),
        },
        output: StringBuffer(),
      ).run(args);
      return (result, out.toString());
    } finally {
      Directory.current = previous;
    }
  }

  String schemaFile(String name) =>
      p.join(root.path, '.tom', 'json-schema', 'buildkit', name);

  test('BK-CSC-1: writes every schema (the build files\', the model\'s) '
      'under the Tom root above the current folder, as tom_aibuild_base '
      'renders them [2026-12-21]', () async {
    final (result, text) = await buildkit([
      ':config-schemas',
    ], p.join(root.path, 'ws', 'pkg'));
    expect(result.success, isTrue, reason: text);
    for (final d in buildkitSchemaDocuments) {
      expect(File(schemaFile(d.fileName)).readAsStringSync(), renderSchema(d));
    }
    final n = buildkitSchemaDocuments.length;
    expect(n, 3);
    expect(text, contains('$n schema(s), $n written'));
  });

  test('BK-CSC-2: --check passes on current files, exits 1 on a stale one '
      'and writes nothing', () async {
    await buildkit([':config-schemas'], root.path);
    final (ok, _) = await buildkit([':config-schemas', '--check'], root.path);
    expect(ok.success, isTrue);
    File(schemaFile('buildkit.schema.json')).writeAsStringSync('{}');
    final (stale, text) = await buildkit([
      ':config-schemas',
      '--check',
    ], root.path);
    expect(stale.success, isFalse);
    expect(stale.exitCode, configSchemasExitStale);
    expect(text, contains('not current'));
    expect(File(schemaFile('buildkit.schema.json')).readAsStringSync(), '{}');
  });

  test('BK-CSC-3: --out writes elsewhere; no Tom root and no --out is exit '
      '2', () async {
    final out = p.join(root.parent.path, 'out');
    final (result, _) = await buildkit([
      ':config-schemas',
      '--out',
      out,
    ], root.path);
    expect(result.success, isTrue);
    expect(File(p.join(out, 'buildkit.schema.json')).existsSync(), isTrue);
    final (none, _) = await buildkit([':config-schemas'], root.parent.path);
    expect(none.success, isFalse);
    expect(none.exitCode, 2);
  });
}
