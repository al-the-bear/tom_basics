/// `docs.readme-status` — tom_core's check_readme_status.py: a README's
/// `## Status` block states its pubspec's version and no test count; the
/// script's self-test (a wrong version, a restored count, the restored
/// README clean), the historical faults its note records, both version
/// spellings, the section's bounds and the parameters.
///
/// Test IDs: AIBBAS-RST-1..7.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_rst_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = ReadmeStatusRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          'enabled': true,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.evidence} ${f.line}'];
  }

  /// tom_core_server's Status block as it stands, at [version].
  String serverReadme(String version, {String tests = 'run with'}) =>
      '''
# tom_core_server

Intro.

## Status

- **Version:** $version
- **Tests:** $tests `testkit :test` or `dart test`. Part of the suite is
  tagged `db` and skips unless a live database is reachable; `tool/run_db_tests.sh`
  brings up a throwaway MariaDB (port 3309).

  No count is given, and that is deliberate. A count here is a claim nothing
  checks — `test/api_reference_coverage_test.dart` is a hundred-odd
  assertions built on exactly that premise.
- **License:** BSD-3-Clause — see [LICENSE](LICENSE).

## Contributing

Written by 12 tests of patience.
''';

  test('AIBBAS-RST-1: the script\'s self-test: a wrong version and a '
      'restored count are each reported, the restored README is clean '
      '[2026-12-28]', () async {
    write('tom_core_server/pubspec.yaml', 'name: s\nversion: 1.47.3\n');
    write('tom_core_server/README.md', serverReadme('1.47.3'));
    expect(await run('tom_core_server'), isEmpty);

    write('tom_core_server/README.md', serverReadme('9.9.9'));
    expect(await run('tom_core_server'), [
      'docs.readme-status.version 9.9.9 7',
    ]);

    write(
      'tom_core_server/README.md',
      serverReadme('1.47.3', tests: '3633 tests, run with'),
    );
    expect(await run('tom_core_server'), [
      'docs.readme-status.test-count 3633 tests 8',
    ]);

    write('tom_core_server/README.md', serverReadme('1.47.3'));
    expect(await run('tom_core_server'), isEmpty);
  });

  test('AIBBAS-RST-2: the historical version drifts: 1.1.1 against 1.1.16 '
      '(a prefix is no match) and 1.0.0 against 1.1.0 [2026-12-28]', () async {
    write('tom_core_kernel/pubspec.yaml', 'name: k\nversion: 1.1.16\n');
    write('tom_core_kernel/README.md', '''
# tom_core_kernel

## Status

- **Version:** 1.1.1
- **Tests:** run with `testkit :test` or `dart test`.
''');
    write('tom_flutter_ui/pubspec.yaml', 'name: u\nversion: 1.1.0\n');
    write('tom_flutter_ui/README.md', '''
# tom_flutter_ui

## Status

- **Version:** 1.0.0 (`publish_to: none`)
''');
    expect(await run('tom_core_kernel'), [
      'docs.readme-status.version 1.1.1 5',
    ]);
    expect(await run('tom_flutter_ui'), ['docs.readme-status.version 1.0.0 5']);
  });

  test('AIBBAS-RST-3: the historical test counts, as the blocks stated them '
      'before the rule landed: every count of two digits or more qualified '
      'as tests, test cases or suites [2026-12-28]', () async {
    write('tom_core_server/pubspec.yaml', 'name: s\nversion: 1.3.0\n');
    write('tom_core_server/README.md', '''
# tom_core_server

## Status

- **Version:** 1.3.0
- **Tests:** 3633 test cases across 95 module suites (run with `testkit :test`
  or `dart test`). 408 of them live in the 20 suites tagged `db` and skip
  unless a live MySQL is reachable.
''');
    expect(await run('tom_core_server'), [
      'docs.readme-status.test-count 3633 test cases 6',
      'docs.readme-status.test-count 20 suites 7',
    ]);
    write('tom_core_kernel/pubspec.yaml', 'name: k\nversion: 1.1.16\n');
    write('tom_core_kernel/README.md', '''
# tom_core_kernel

## Status

- **Version:** 1.1.16
- **Tests:** 2,128 test cases across 27 suites (run with `testkit :test`
  or `dart test`).
''');
    expect(await run('tom_core_kernel'), [
      'docs.readme-status.test-count 2,128 test cases 6',
      'docs.readme-status.test-count 27 suites 6',
    ]);
  });

  test('AIBBAS-RST-4: the prose spelling `Version **x.y.z**` is held to the '
      'pubspec too; a count in it is reported [2026-12-28]', () async {
    write('tom_core_message_bus/pubspec.yaml', 'name: m\nversion: 0.11.2\n');
    write('tom_core_message_bus/README.md', '''
# Message bus

## Status

Version **0.11.2**, published on pub.dev. Test suite: **95 tests, all passing**
(`dart test`).
''');
    expect(await run('tom_core_message_bus'), [
      'docs.readme-status.test-count 95 tests 5',
    ]);
    write('tom_core_message_bus/pubspec.yaml', 'name: m\nversion: 0.12.0\n');
    expect(await run('tom_core_message_bus'), [
      'docs.readme-status.version 0.11.2 5',
      'docs.readme-status.test-count 95 tests 5',
    ]);
  });

  test('AIBBAS-RST-5: only the Status section is read: a count or version '
      'outside it, a one-digit count, a heading on the first line and a '
      'README without the section are not judged [2026-12-28]', () async {
    write('pkg/pubspec.yaml', 'name: p\nversion: 2.0.0\n');
    write('pkg/README.md', '''
# pkg

- **Version:** 1.0.0 — 500 tests

## Status

- **Version:** 2.0.0
- **Tests:** one of the 3 guards, 9 tests.

## Next

- **Version:** 0.1.0 and 40 suites.
''');
    expect(await run('pkg'), isEmpty);
    write('pkg/README.md', '## Status\n\n- **Version:** 1.0.0\n');
    expect(await run('pkg'), isEmpty);
    write('pkg/README.md', '# pkg\n\nNo status here.\n');
    expect(await run('pkg'), isEmpty);
  });

  test('AIBBAS-RST-6: a pubspec without a version holds no version; a quoted '
      'version is read without its quotes [2026-12-28]', () async {
    write('pkg/README.md', '# pkg\n\n## Status\n\n- **Version:** 1.0.0\n');
    write('pkg/pubspec.yaml', 'name: p\n');
    expect(await run('pkg'), isEmpty);
    write('pkg/pubspec.yaml', "name: p\nversion: '1.0.0'\n");
    expect(await run('pkg'), isEmpty);
    write('pkg/pubspec.yaml', 'name: p\nversion: "1.0.1"\n');
    expect(await run('pkg'), ['docs.readme-status.version 1.0.0 5']);
  });

  test('AIBBAS-RST-7: the parameters: `required` reports a missing README or '
      'section, `testCount: false` allows a count, `heading` and `readme` '
      'name another section and file [2026-12-28]', () async {
    write('pkg/pubspec.yaml', 'name: p\nversion: 1.0.0\n');
    expect(await run('pkg', {'required': true}), [
      'docs.readme-status.missing Status null',
    ]);
    write(
      'pkg/README.md',
      '# pkg\n\n## State\n\n- **Version:** 0.9.0, 12 tests\n',
    );
    expect(await run('pkg', {'required': true}), [
      'docs.readme-status.missing Status null',
    ]);
    expect(await run('pkg', {'heading': 'State'}), [
      'docs.readme-status.version 0.9.0 5',
      'docs.readme-status.test-count 12 tests 5',
    ]);
    expect(await run('pkg', {'heading': 'State', 'testCount': false}), [
      'docs.readme-status.version 0.9.0 5',
    ]);
    write('pkg/doc/STATUS.md', '# s\n\n## Status\n\n- **Version:** 1.0.0\n');
    expect(
      await run('pkg', {'readme': 'doc/STATUS.md', 'required': true}),
      isEmpty,
    );
  });

  test('AIBBAS-RST-8: the rule is opt-in: `enabled` (default false) switches '
      'it on [2026-12-28]', () async {
    write('pkg/pubspec.yaml', 'name: pkg\nversion: 1.0.0\n');
    write('pkg/README.md', '# Pkg\n\n## Status\n\n- **Version:** 9.9.9\n');
    expect(await run('pkg', {'enabled': false}), isEmpty);
    expect(await run('pkg'), hasLength(1));
  });
}
