/// The typed `checks:` section: what it reads, and what it refuses with a
/// problem (an off entry or exception without a reason, a bad rule id, a
/// bad date or todo) while reading the rest.
///
/// Test IDs: AIBBAS-CHK-1..7.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

void main() {
  ChecksConfig read(String yaml, List<ConfigProblem> problems) =>
      ChecksConfig.read(
        (loadYaml(yaml) as YamlMap)['checks'],
        file: 'ws/buildkit_master.yaml',
        problems: problems,
      );

  test('AIBBAS-CHK-1: settings, severity, off and exceptions are read', () {
    final problems = <ConfigProblem>[];
    final c = read('''
checks:
  settings:
    links.dead: {reference: true}
  severity:
    docs.as-is: warning
  off:
    docs.readme-status: "generated README"
  exceptions:
    - rule: links.dead
      path: _restructuring/**
      count: 7
      reason: "plans never written"
    - rule: docs.names-api
      match: WebworkDatasetIndex
      reason: "a future instance"
      until: 2027-06-30
    - rule: links.dead
      path: a/**
      reason: "until the todo"
      todo: webwork/w1_aaaa-x
''', problems);
    expect(problems, isEmpty);
    expect(c.settings['links.dead'], {'reference': true});
    expect(c.severity['docs.as-is'], CheckSeverity.warning);
    expect(c.off['docs.readme-status'], 'generated README');
    expect(c.exceptions, hasLength(3));
    expect(c.exceptions[0].count, 7);
    expect(c.exceptions[0].path, '_restructuring/**');
    expect(c.exceptions[1].until, DateTime(2027, 6, 30));
    expect(c.exceptions[1].match, 'WebworkDatasetIndex');
    expect(c.exceptions[2].todo, 'webwork/w1_aaaa-x');
  });

  test('AIBBAS-CHK-2: an off entry or an exception without a reason is '
      'refused; the other entries are read', () {
    final problems = <ConfigProblem>[];
    final c = read('''
checks:
  off:
    docs.a: ""
    docs.b: "kept"
  exceptions:
    - rule: links.dead
      path: x/**
    - rule: links.dead
      path: y/**
      reason: "fine"
''', problems);
    expect(c.off.keys, ['docs.b']);
    expect(c.exceptions.single.path, 'y/**');
    expect(problems.map((p) => p.key), [
      'checks.off.docs.a',
      'checks.exceptions[0]',
    ]);
    expect(problems.first.message, contains('without a reason'));
    expect(problems.first.file, 'ws/buildkit_master.yaml');
  });

  test('AIBBAS-CHK-3: bad rule ids, severities, dates, todos, counts and '
      'unknown keys are problems', () {
    final problems = <ConfigProblem>[];
    final c = read('''
checks:
  severity:
    NotARule: error
    docs.x: fatal
  exceptions:
    - rule: links.dead
      reason: r
      until: next year
    - rule: links.dead
      reason: r
      todo: no-slash
    - rule: links.dead
      reason: r
      count: -1
    - rule: links.dead
      reason: r
      color: red
  extra: 1
''', problems);
    expect(c.severity, isEmpty);
    expect(c.exceptions, isEmpty);
    expect(problems.map((p) => p.message), [
      'unknown key',
      'not a rule id (<group>.<name>)',
      'not one of error, warning, note',
      '`until` is no date (YYYY-MM-DD)',
      '`todo` is no <quest>/<id>',
      '`count` is no whole number from 0',
      'unknown key `color`',
    ]);
  });

  test('AIBBAS-CHK-4: no section is the empty one', () {
    final problems = <ConfigProblem>[];
    expect(read('other: 1\n', problems).isEmpty, isTrue);
    expect(problems, isEmpty);
  });

  test('AIBBAS-CHK-5: `when` conditions and `scripts` rule declarations are '
      'read [2026-12-22]', () {
    final problems = <ConfigProblem>[];
    final c = read('''
checks:
  when:
    links.dead: "tool('lychee')"
  scripts:
    core.table:
      script: tool/checks/table.dart
      title: The table is current
      inputs: [README.md, "tool/*.py"]
      deterministic: false
      severity: warning
      applies: "exists('README.md')"
      version: 2
      parameters: {limit: 3}
''', problems);
    expect(problems, isEmpty);
    expect(c.when, {'links.dead': "tool('lychee')"});
    final d = c.scripts['core.table']!;
    expect(d.rule, 'core.table');
    expect(d.script, 'tool/checks/table.dart');
    expect(d.inputs, ['README.md', 'tool/*.py']);
    expect(d.deterministic, isFalse);
    expect(d.severity, CheckSeverity.warning);
    expect(d.applies, "exists('README.md')");
    expect(d.version, 2);
    expect(d.parameters, {'limit': 3});
  });

  test('AIBBAS-CHK-6: a script rule without a script or title, with a bad '
      'severity or an unknown key, and an empty condition are problems '
      '[2026-12-22]', () {
    final problems = <ConfigProblem>[];
    final c = read('''
checks:
  when:
    links.dead: ""
  scripts:
    a.one: {title: x}
    a.two: {script: x.py, title: x}
    a.three: {script: x.dart, title: x, severity: loud, colour: red}
''', problems);
    expect(c.scripts, isEmpty);
    expect(c.when, isEmpty);
    expect(problems.map((x) => x.key), [
      'checks.when.links.dead',
      'checks.scripts.a.one',
      'checks.scripts.a.two',
      'checks.scripts.a.three',
      'checks.scripts.a.three',
    ]);
  });

  test('AIBBAS-CHK-7: `tools` rules name a program of a tools: section with '
      'its arguments; a bad tool name, a missing title, a bad severity and an '
      'unknown key are problems [2026-12-27]', () {
    final problems = <ConfigProblem>[];
    final c = read('''
checks:
  tools:
    d4rt.mirrored-sources:
      tool: check-mirrored-sources
      project: tom_d4rt_ast
      args: [--verbose]
      title: The mirrored source pairs agree as code
      rationale: mirror_maintenance.md
      inputs: ["tom_d4rt/lib/**", "tom_d4rt_ast/lib/**"]
      deterministic: false
      severity: warning
      applies: "exists('tom_d4rt_ast')"
      version: 2
    a.one: {tool: Bad Name, title: x}
    a.two: {tool: x}
    a.three: {tool: x, title: x, severity: loud, colour: red}
''', problems);
    expect(c.tools.keys, ['d4rt.mirrored-sources']);
    final d = c.tools['d4rt.mirrored-sources']!;
    expect(d.rule, 'd4rt.mirrored-sources');
    expect(d.tool, 'check-mirrored-sources');
    expect(d.project, 'tom_d4rt_ast');
    expect(d.args, ['--verbose']);
    expect(d.title, 'The mirrored source pairs agree as code');
    expect(d.rationale, 'mirror_maintenance.md');
    expect(d.inputs, ['tom_d4rt/lib/**', 'tom_d4rt_ast/lib/**']);
    expect(d.deterministic, isFalse);
    expect(d.severity, CheckSeverity.warning);
    expect(d.applies, "exists('tom_d4rt_ast')");
    expect(d.version, 2);
    expect(problems.map((x) => '${x.key}: ${x.message}'), [
      'checks.tools.a.one: `tool` is no tool name (lower case, digits, - and _)',
      'checks.tools.a.two: a tool rule has a title',
      'checks.tools.a.three: unknown key `colour`',
      'checks.tools.a.three: `severity` is not one of error, warning, note',
    ]);
    expect(c.isEmpty, isFalse);
  });
}
