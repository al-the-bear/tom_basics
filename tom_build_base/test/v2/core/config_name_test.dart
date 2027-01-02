import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

/// A tool that reads another tool's configuration ([ToolDefinition.configName]):
/// agentkit, a superset of buildkit, reads `buildkit_master.yaml`, its
/// `buildkit:` section and `buildkit.yaml`, not files named after itself.
///
/// Test IDs: BLDBAS-CFGN-1..4.

const _command = CommandDefinition(
  name: 'simple',
  description: 'x',
  requiresTraversal: false,
);

const _superset = ToolDefinition(
  name: 'supertool',
  configName: 'basetool',
  pipelineName: 'basetool',
  description: 'A tool reading basetool\'s configuration',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.minimal,
  commands: [_command],
);

void main() {
  late Directory workspace;
  late String previousCwd;
  late File master;

  setUp(() {
    previousCwd = Directory.current.path;
    workspace = Directory(
      Directory.systemTemp
          .createTempSync('bb_cfgn_')
          .resolveSymbolicLinksSync(),
    );
    File(p.join(workspace.path, 'buildkit_master.yaml')).writeAsStringSync('');
    master = File(p.join(workspace.path, 'basetool_master.yaml'))
      ..writeAsStringSync('''
basetool:
  defines:
    B: two
pipelines:
  stamp:
    executable: true
    core:
      - commands:
          - basetool :simple
''');
    Directory.current = workspace.path;
  });
  tearDown(() {
    Directory.current = previousCwd;
    workspace.deleteSync(recursive: true);
  });

  test('BLDBAS-CFGN-1: configName defaults to the tool\'s name', () {
    const plain = ToolDefinition(name: 'plaintool', description: 'x');
    expect(plain.configName, 'plaintool');
    expect(plain.copyWith(name: 'renamed').configName, 'renamed');
    expect(_superset.configName, 'basetool');
    expect(_superset.copyWith(name: 'other').configName, 'basetool');
    expect(_superset.copyWith(configName: 'third').configName, 'third');
  });

  test('BLDBAS-CFGN-2: the pipelines come from <configName>_master.yaml; '
      'step lines named after the pipeline prefix parse', () {
    final config = ToolPipelineConfigLoader.load(
      tool: _superset,
      fromDirectory: workspace.path,
    );
    expect(config, isNotNull);
    expect(config!.sourcePath, master.path);
    expect(config.pipelines.keys, ['stamp']);
  });

  test('BLDBAS-CFGN-3: :define writes into <configName>_master.yaml, under '
      'the <configName>: section', () async {
    final out = StringBuffer();
    final result = await ToolRunner(
      tool: _superset,
      output: out,
    ).run([':define', 'A=one']);
    expect(result.success, isTrue, reason: out.toString());
    final doc = loadYaml(master.readAsStringSync()) as YamlMap;
    expect(doc['basetool']['defines'], {'A': 'one', 'B': 'two'});
    expect(
      File(p.join(workspace.path, 'supertool_master.yaml')).existsSync(),
      isFalse,
    );
  });

  test('BLDBAS-CFGN-4: the serializer keeps configName', () {
    final text = ToolDefinitionSerializer.toYaml(_superset);
    expect(text, contains('config_name: basetool'));
    final map = loadYaml(text) as YamlMap;
    expect(ToolDefinitionSerializer.fromYamlMap(map).configName, 'basetool');
  });
}
