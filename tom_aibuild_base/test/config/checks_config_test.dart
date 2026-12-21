/// The typed `checks:` section: what it reads, and what it refuses with a
/// problem (an off entry or exception without a reason, a bad rule id, a
/// bad date or todo) while reading the rest.
///
/// Test IDs: AIBBAS-CHK-1..4.
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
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
}
