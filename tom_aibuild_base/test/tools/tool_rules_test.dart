/// The rules of `checks: tools:` on a fixture root: a program of a
/// project's `tools:` section compiled through the tool cache and run by the
/// check runner, at the project and the repository level; exit 0 passes,
/// another exit is a finding with the program's lines and the repeat
/// command; a tool or project that does not exist is reported.
///
/// Test IDs: AIBBAS-TRU-1..3.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

/// Passes when `ok.txt` is in the folder it runs in; prints its arguments.
const _flag = r'''
import 'dart:io';

void main(List<String> args) {
  print('args: ${args.join(' ')}');
  if (File('ok.txt').existsSync()) return;
  print('missing ok.txt');
  exit(3);
}
''';

void main() {
  late ModelFixture f;
  late Directory cache;

  setUp(() {
    f = ModelFixture.create();
    cache = Directory.systemTemp.createTempSync('aibb_tru_cache_');
    f.write(
      'wa/pkg/one/pubspec.yaml',
      'name: one_pkg\nversion: 1.0.0\nenvironment:\n  sdk: ^3.5.0\n',
    );
    f.write('wa/pkg/one/tool/flag.dart', _flag);
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
tools:
  flag: {entry: tool/flag.dart}
checks:
  tools:
    one.flag:
      tool: flag
      args: [--strict]
      title: The flag file is there
      inputs: ["*.txt"]
    one.ghost:
      tool: ghost
      title: A tool nobody declared
''');
    f.write('wa/buildkit_master.yaml', '''
scopes:
  - scope: pkg/one
    checks:
      tools:
        repo.flag:
          project: ONE
          tool: flag
          title: The flag file is there, as a repository rule
        repo.nobody:
          project: NOBODY
          tool: flag
          title: A project that does not exist
''');
  });
  tearDown(() {
    f.delete();
    cache.deleteSync(recursive: true);
  });

  Future<CheckRun> check() async {
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    return CheckRunner(
      model,
      rules: toolRulesOf(model),
      options: CheckOptions(
        jobs: 1,
        useCache: false,
        cacheFolder: '${cache.path}/verdicts',
        hashCacheFile: '${cache.path}/hashes.json',
      ),
    ).run();
  }

  ResultItem item(CheckRun run, String id) =>
      run.record.items.singleWhere((i) => i.id == id);

  test('AIBBAS-TRU-1: the model lists the tool rules of every level with '
      'their project; the run classes follow the level [2026-12-27]', () async {
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    final rules = {for (final r in toolRulesOf(model)) r.id: r};
    expect(rules.keys, unorderedEquals([
      'one.flag',
      'one.ghost',
      'repo.flag',
      'repo.nobody',
    ]));
    expect(rules['one.flag']!.runClass, RuleRunClass.project);
    expect(rules['repo.flag']!.runClass, RuleRunClass.repository);
    expect((rules['repo.flag']! as ToolRule).project!.id, 'ONE');
    expect((rules['repo.nobody']! as ToolRule).project, isNull);
    expect(
      rules['one.flag']!.inputs.rootFiles,
      ['wa/pkg/one/tool/flag.dart'],
    );
  });

  test('AIBBAS-TRU-2: a failing program is a finding with its lines and the '
      'repeat command; once it exits 0 the rule passes [2026-12-27]', () async {
    var run = await check();
    final failed = item(run, 'one.flag');
    expect(failed.status, ResultStatus.fail);
    final finding = failed.findings.single;
    expect(finding.code, 'one.flag.failed');
    expect(finding.message, 'flag exited with 3: missing ok.txt');
    expect(finding.evidence, contains('args: --strict'));
    expect(finding.evidence, contains('missing ok.txt'));
    expect(
      finding.repeat,
      'buildkit -p ONE :tool flag -- --strict',
    );
    expect(item(run, 'repo.flag').status, ResultStatus.fail);

    f.write('wa/pkg/one/ok.txt', 'yes\n');
    run = await check();
    expect(item(run, 'one.flag').status, ResultStatus.pass);
    expect(item(run, 'repo.flag').status, ResultStatus.pass);
  });

  test('AIBBAS-TRU-3: a tool its project does not declare and a project '
      'that does not exist are findings [2026-12-27]', () async {
    final run = await check();
    expect(item(run, 'one.ghost').findings.single.code, 'one.ghost.no-tool');
    expect(
      item(run, 'repo.nobody').findings.single.code,
      'repo.nobody.no-project',
    );
  });
}
