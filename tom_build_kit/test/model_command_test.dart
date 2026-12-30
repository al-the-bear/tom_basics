/// `:model` and the edit commands (`:config-set`, `:config-add`,
/// `:config-remove`) through buildkit's runner, as the Buildkit Editor calls
/// them.
///
/// Test IDs: BK-MDL-1..7.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/executors/model_executor.dart';
import 'package:tom_build_kit_base/commands.dart';

const _projectFile = '''
# yaml-language-server: \$schema=../../.tom/json-schema/buildkit/buildkit.schema.json
# Project a.

project_id: AAA   # its id
natures:
  - tom-framework   # the framework
''';

void main() {
  late Directory root;
  late String ws;
  late String previous;

  setUp(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_mdl_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    void write(String rel, String text) => File(p.join(root.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write('.tom/tom_root.yaml', 'version: 1\n');
    write(
      'ws/buildkit_master.yaml',
      '# The workspace.\nnavigation:\n'
          '  recursive: true\n',
    );
    write('ws/a/pubspec.yaml', 'name: a\ndescription: A.\n');
    write('ws/a/buildkit.yaml', _projectFile);
    ws = p.join(root.path, 'ws');
    Directory.current = ws;
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  Future<(int, String)> buildkit(List<String> args) async {
    final out = StringBuffer();
    exitCode = 0;
    await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        modelCommandName: ModelExecutor(out: out),
        configSetCommandName: ConfigEditExecutor(ConfigEditOp.set, out: out),
        configAddCommandName: ConfigEditExecutor(ConfigEditOp.add, out: out),
        configRemoveCommandName: ConfigEditExecutor(
          ConfigEditOp.remove,
          out: out,
        ),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, out.toString());
  }

  String projectFile() =>
      File(p.join(ws, 'a', 'buildkit.yaml')).readAsStringSync();

  test('BK-MDL-1: :model --json prints only the model, which fits '
      'buildkit_model.schema.json', () async {
    final (code, text) = await buildkit([':model', '--json']);
    expect(code, 0);
    final json = jsonDecode(text) as Map<String, Object?>;
    expect(validateSchema(buildkitModelSchema, json), isEmpty);
    final project = (json['projects']! as List).single as Map;
    expect(project['id'], 'AAA');
    expect(project['config'], 'ws/a/buildkit.yaml');
    expect(project['governedBy'], 'ws/buildkit_master.yaml');
    expect(
      (json['rules']! as List).map((r) => (r as Map)['id']),
      contains('config.schemas-fresh'),
    );
  });

  test('BK-MDL-2: :model without --json prints a summary', () async {
    final (code, text) = await buildkit([':model']);
    expect(code, 0);
    expect(text, contains('projects:          1'));
    expect(text, contains('build files:       2'));
  });

  test('BK-MDL-3: :config-set writes a value keeping comments and layout; '
      'the model shows it', () async {
    final (code, text) = await buildkit([
      ':config-set',
      'a/buildkit.yaml',
      '/checks/severity/config.schemas-fresh',
      'warning',
    ]);
    expect(code, 0, reason: text);
    expect(text, startsWith('written: '));
    expect(projectFile(), startsWith(_projectFile.trimRight()));
    expect(projectFile(), contains('config.schemas-fresh: warning'));
    final (_, model) = await buildkit([':model', '--json']);
    final project =
        ((jsonDecode(model) as Map)['projects'] as List).single as Map;
    final checks = (project['checks'] as List).cast<Map>().firstWhere(
      (c) => c['rule'] == 'config.schemas-fresh',
    );
    expect(checks['severity'], {
      'value': 'warning',
      'origin': 'project',
      'file': 'ws/a/buildkit.yaml',
    });
  });

  test('BK-MDL-4: :config-add and :config-remove change list entries in '
      'place', () async {
    final (add, _) = await buildkit([
      ':config-add',
      'a/buildkit.yaml',
      '/natures',
      'tom-server',
    ]);
    expect(add, 0);
    expect(
      projectFile(),
      contains('  - tom-framework   # the framework\n  - tom-server\n'),
    );
    final (byValue, _) = await buildkit([
      ':config-remove',
      'a/buildkit.yaml',
      '/natures',
      'tom-server',
    ]);
    expect(byValue, 0);
    expect(projectFile(), isNot(contains('tom-server')));
    final (byIndex, _) = await buildkit([
      ':config-remove',
      'buildkit_master.yaml',
      '/navigation/recursive',
    ]);
    expect(byIndex, 0);
    expect(
      File(p.join(ws, 'buildkit_master.yaml')).readAsStringSync(),
      startsWith('# The workspace.\n'),
    );
  });

  test('BK-MDL-5: an edit that breaks the schema is refused (exit 2, '
      'nothing written); --force writes it', () async {
    final (code, text) = await buildkit([
      ':config-set',
      'a/buildkit.yaml',
      '/project_id',
      'lower',
      '--json',
    ]);
    expect(code, 2);
    final json = jsonDecode(text) as Map<String, Object?>;
    expect(json['ok'], isFalse);
    expect(json['refused'], isTrue);
    expect((json['violations']! as List).single, {
      'pointer': '/project_id',
      'message': '"lower" does not match ^[A-Z][A-Z0-9]{1,7}\$',
    });
    expect(projectFile(), _projectFile);
    final (forced, _) = await buildkit([
      ':config-set',
      'a/buildkit.yaml',
      '/project_id',
      'lower',
      '--force',
    ]);
    expect(forced, 0);
    expect(projectFile(), contains('project_id: lower   # its id'));
  });

  test('BK-MDL-6: --string, --value, --dry-run, and refusals of a bad '
      'file or pointer', () async {
    await buildkit([
      ':config-set',
      'a/buildkit.yaml',
      '/description',
      '1.0',
      '--string',
    ]);
    expect(projectFile(), contains('description: "1.0"'));
    await buildkit([
      ':config-add',
      'buildkit_master.yaml',
      '/navigation/exclude',
      '--value=-x',
    ]);
    expect(
      File(p.join(ws, 'buildkit_master.yaml')).readAsStringSync(),
      contains('- -x'),
    );
    final before = projectFile();
    final (dry, text) = await buildkit([
      ':config-set',
      'a/buildkit.yaml',
      '/license',
      'MIT',
      '--dry-run',
    ]);
    expect(dry, 0);
    expect(text, contains('would change'));
    expect(text, contains('license: MIT'));
    expect(projectFile(), before);
    final (other, otherText) = await buildkit([
      ':config-set',
      'a/pubspec.yaml',
      '/name',
      'b',
      '--json',
    ]);
    expect(other, 2);
    expect((jsonDecode(otherText) as Map)['ok'], isFalse);
    final (badPointer, _) = await buildkit([
      ':config-remove',
      'a/buildkit.yaml',
      '/natures/9',
    ]);
    expect(badPointer, 2);
    final (missing, _) = await buildkit([':config-set', 'a/buildkit.yaml']);
    expect(missing, 2);
  });

  test('BK-MDL-7: :model counts the repos.yaml notes and lists them with -v; '
      'a fork entry\'s registry keys are none [2026-12-24]', () async {
    File(p.join(root.path, 'repos.yaml')).writeAsStringSync(
      'version: 2\n'
      'root: {url: https://example.com/r.git, branch: main}\n'
      'repos:\n'
      '  - {path: ws, url: https://example.com/ws.git, kind: code, '
      'branch: main, team: core}\n'
      '  - {path: fk, url: https://example.com/fk.git, kind: fork, '
      'branch: main, upstream: https://example.com/up, license: MIT, '
      'package: fk, consumers: ["ws/a/pubspec.yaml"]}\n',
    );
    final (code, text) = await buildkit([':model', '-v']);
    expect(code, 0);
    expect(text, contains('notes:             1 repos.yaml'));
    expect(text, contains('note: repos/0: unknown key `team` (ignored)'));
    expect(text, isNot(contains('upstream')));
  });
}
