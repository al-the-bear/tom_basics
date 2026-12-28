/// The document inventory rules: `docs.overview-types`,
/// `docs.class-inventory`, `docs.test-inventory`, `docs.kinds`,
/// `docs.module-dependencies` and `docs.dependencies` — tom_core's
/// check_doc_overview_types.py, check_doc_class_inventories.py,
/// check_test_inventories.py, check_doc_kinds.py, check_module_dependencies.py
/// and check_doc_dependencies.py, their self-tests ported.
///
/// Test IDs: AIBBAS-DIN-1..12.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_din_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.join(root, rel)).readAsStringSync();

  void edit(String rel, String from, String to) {
    final text = read(rel);
    expect(text.contains(from), isTrue, reason: 'no `$from` in $rel');
    write(rel, text.replaceFirst(from, to));
  }

  Future<List<String>> run(
    CheckRule rule,
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.evidence}'];
  }

  group('docs.overview-types', () {
    void package() {
      write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
      write(
        'tom_fix/lib/tom_fix.dart',
        "export 'src/base/prefs/prefs.dart';\n",
      );
      write('tom_fix/lib/src/base/prefs/prefs.dart', '''
export 'store.dart';

/// A preference.
class TomPreference {}
''');
      write('tom_fix/lib/src/base/prefs/store.dart', '''
// class TomInComment is not a declaration.
/// The store.
abstract interface class TomPreferenceStore {}
class _Hidden {}
''');
      write(
        'tom_fix/lib/src/base/prefs/unexported.dart',
        'class TomLoose {}\n',
      );
      write('tom_fix/doc/prefs.md', '''
# Preferences

## Overview

| Type | Kind | Purpose |
| --- | --- | --- |
| `TomPreference` | class | A preference |
| `TomPreferenceStore<T>` | abstract interface class | Where they live |

## Usage
''');
    }

    test('AIBBAS-DIN-1: an Overview table naming every exported type of its '
        'module is clean; an unexported file, a comment and a private class '
        'are not demanded [2026-12-28]', () async {
      package();
      expect(await run(const OverviewTypesRule(), 'tom_fix'), isEmpty);
    });

    test(
      'AIBBAS-DIN-2: a dropped row is missing, an invented Tom name is a '
      'phantom, a name the workspace declares is none [2026-12-28]',
      () async {
        package();
        edit(
          'tom_fix/doc/prefs.md',
          '| `TomPreference` | class | A preference |\n',
          '| `TomPreferenceNoSuchThing` | class | . |\n'
              '| `TomLoose` | class | elsewhere |\n',
        );
        expect(
          await run(const OverviewTypesRule(), 'tom_fix'),
          unorderedEquals([
            'docs.overview-types.missing TomPreference',
            'docs.overview-types.phantom TomPreferenceNoSuchThing',
          ]),
        );
      },
    );
  });

  group('docs.class-inventory', () {
    void package() {
      write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
      write('tom_fix/lib/src/fields/base.dart', '''
abstract class TomField {}
class TomFormStringInput extends TomField {}
class TomCupertinoFormEnum<T extends Object>
    extends TomField {}
class _State extends TomField {}
class TomUnrelated extends Object {}
''');
      write('tom_fix/doc/forms.md', '''
# Forms

```markdown
<!-- class-inventory: tom_fix/lib/src/other extends TomNothing -->
```

<!-- class-inventory: tom_fix/lib/src/fields extends TomField -->

| Class | Note |
| --- | --- |
| `TomFormStringInput` | text |
| `TomCupertinoFormEnum<T>` | enum |
| `TomListForm` | for contrast, in another module |
| `String` | an SDK type |

<!-- /class-inventory -->
''');
      write('tom_fix/lib/src/list/list.dart', 'class TomListForm {}\n');
    }

    test(
      'AIBBAS-DIN-3: a region listing its family is clean: a wrapped '
      'header with a bounded type parameter is read, a private class is '
      'not demanded, a fenced marker is shown, not made [2026-12-28]',
      () async {
        package();
        expect(await run(const ClassInventoryRule(), 'tom_fix'), isEmpty);
      },
    );

    test('AIBBAS-DIN-4: a dropped class is missing, an invented name of the '
        'family\'s vocabulary a phantom, an open region unclosed, a marker '
        'naming an empty family a phantom [2026-12-28]', () async {
      package();
      edit(
        'tom_fix/doc/forms.md',
        '`TomFormStringInput`',
        '`TomFormStringInputX`',
      );
      edit('tom_fix/doc/forms.md', '<!-- /class-inventory -->', '');
      write('tom_fix/doc/empty.md', '''
<!-- class-inventory: tom_fix/lib/src/list extends TomField -->
<!-- /class-inventory -->
''');
      expect(
        await run(const ClassInventoryRule(), 'tom_fix'),
        unorderedEquals([
          'docs.class-inventory.unclosed tom_fix/lib/src/fields',
          'docs.class-inventory.missing TomFormStringInput',
          'docs.class-inventory.phantom TomFormStringInputX',
          'docs.class-inventory.phantom tom_fix/lib/src/list/*TomField',
        ]),
      );
    });
  });

  group('docs.test-inventory', () {
    const settings = {
      'inventories': [
        {'document': 'doc/suite.md', 'tests': 'test', 'filesColumn': 2},
        {'document': 'README.md', 'tests': 'test', 'filesColumn': 1},
      ],
      'counts': [
        {
          'document': 'doc/summary.md',
          'kindColumn': 1,
          'countColumn': 2,
          'against': 'doc/suite.md',
        },
      ],
    };

    void package() {
      write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
      for (final f in [
        'unit/a_test.dart',
        'unit/b_test.dart',
        'widget/c_test.dart',
      ]) {
        write('tom_fix/test/$f', 'void main() {}\n');
      }
      write('tom_fix/test/helpers.dart', '// not a suite\n');
      write('tom_fix/doc/suite.md', '''
<!-- test-inventory:begin -->

**3** gating suites.

| Kind | Files | What |
| --- | --- | --- |
| Unit tests (2) | `a_test.dart`, `b_test.dart` | logic, see `c_test.dart` too |
| Widget tests (1) | `c_test.dart` | a tree |

<!-- test-inventory:end -->
''');
      write('tom_fix/README.md', '''
<!-- test-inventory:begin -->

| Suite | What |
| --- | --- |
| `a_test.dart` | a |
| `b_test.dart` | b |
| `c_test.dart` | c |

<!-- test-inventory:end -->
''');
      write('tom_fix/doc/summary.md', '''
<!-- test-inventory:counts-begin -->

**3** gating suites:

| Kind | Count |
| --- | --- |
| Unit tests | 2 |
| Widget tests | 1 |

<!-- test-inventory:counts-end -->
''');
    }

    test('AIBBAS-DIN-5: exhaustive lists and a counting summary that agree '
        'with the folder are clean; a file named in another column is no '
        'entry [2026-12-28]', () async {
      package();
      expect(
        await run(const TestInventoryRule(), 'tom_fix', settings),
        isEmpty,
      );
      expect(await run(const TestInventoryRule(), 'tom_fix'), isEmpty);
    });

    test('AIBBAS-DIN-6: each figure and name perturbed once is reported '
        '(check_test_inventories.py\'s self-test and its literal rule) '
        '[2026-12-28]', () async {
      final cases = <(String, String, String, String)>[
        ('doc/summary.md', '| Unit tests | 2 |', '| Unit tests | 1 |', 'wrong'),
        ('doc/summary.md', '**3** gating', '**4** gating', 'total'),
        (
          'doc/summary.md',
          '| Widget tests | 1 |',
          '| Widget tesst | 1 |',
          'unknown',
        ),
        ('doc/suite.md', '**3** gating', '**2** gating', 'total'),
        (
          'doc/suite.md',
          '| Unit tests (2) |',
          '| Unit tests (3) |',
          'miscounted',
        ),
        ('README.md', '| `b_test.dart` | b |\n', '', 'unlisted'),
        (
          'README.md',
          '| `c_test.dart` | c |',
          '| `c_test.dart` | c |\n'
              '| `d_test.dart` | gone |',
          'phantom',
        ),
        (
          'doc/suite.md',
          '`c_test.dart` | a tree',
          '`c_test.dart`, `a_test.dart` | a tree',
          'duplicate',
        ),
      ];
      for (final (doc, from, to, code) in cases) {
        package();
        edit('tom_fix/$doc', from, to);
        final got = await run(const TestInventoryRule(), 'tom_fix', settings);
        expect(
          got.any((g) => g.startsWith('docs.test-inventory.$code')),
          isTrue,
          reason: '$doc: $from -> $to: $got',
        );
      }
    });
  });

  group('docs.kinds', () {
    const kinds = {
      'TomPlain': 'class',
      'TomPlain2': 'class',
      'TomMode': 'enum',
      'TomBase': 'abstract class',
      'tomName': 'const String',
    };
    const header = '| Type | Kind | Purpose |\n| --- | --- | --- |\n';

    test('AIBBAS-DIN-7: the kind vocabulary: one claim or one per symbol, '
        'plurals covering a run, a role word and a dropped modifier wrong, '
        'a prose cell reported, a member span and an unknown symbol skipped '
        '(check_doc_kinds.py\'s self-test) [2026-12-28]', () {
      final cases = {
        '| `TomPlain` | class | x |': 0,
        '| `TomPlain` | model | x |': 1,
        '| `TomPlain` / `TomPlain2` | class | x |': 0,
        '| `TomPlain` / `TomPlain2` | classes | x |': 0,
        '| `TomBase` / `TomPlain` | abstract class / class | x |': 0,
        '| `TomPlain` / `TomPlain2` / `TomMode` | classes / enum | x |': 0,
        '| `TomPlain` / `TomPlain2` / `TomMode` | classes | x |': 1,
        '| `TomBase` / `TomPlain` | class | x |': 1,
        '| 20 family branch bases | abstract class | x |': 1,
        '| `TomPlain.member` | factory | x |': 0,
        '| `tomName` | const String | x |': 0,
        '| `tomName` | constant | x |': 1,
        '| `StatelessWidget` | widget | x |': 0,
      };
      for (final MapEntry(key: row, value: expected) in cases.entries) {
        expect(
          KindsRule.audit('d.md', '$header$row\n', kinds).length,
          expected,
          reason: row,
        );
      }
      expect(
        KindsRule.audit(
          'd.md',
          '| Dependency | Kind | Imported by |\n| --- | --- | --- |\n'
              '| `dart:io` | SDK | x |\n',
          kinds,
        ),
        isEmpty,
        reason: 'a dependency table is no kind table',
      );
    });

    test('AIBBAS-DIN-8: declarations are read with their modifiers, a '
        'constant with its written or literal type, getters and functions '
        'at column zero only [2026-12-28]', () {
      expect(declarationOf('abstract interface class TomX {'), (
        'TomX',
        'abstract interface class',
      ));
      expect(declarationOf('const tomA = \'a\';'), ('tomA', 'const String'));
      expect(declarationOf('final int tomB = compute();'), (
        'tomB',
        'final int',
      ));
      expect(declarationOf('const tomC = SomeThing();'), isNull);
      expect(declarationOf('String get tomId => "x";'), ('tomId', 'getter'));
      expect(declarationOf('Future<void> tomRun(String a, {'), (
        'tomRun',
        'function',
      ));
      expect(declarationOf('  throw TomError(token);'), isNull);
    });

    test('AIBBAS-DIN-9: the rule reads the package\'s documents against its '
        'repository\'s declarations; `exclude` leaves a folder out '
        '[2026-12-28]', () async {
      write('repo/.git/HEAD', 'ref: refs/heads/main\n');
      write('repo/tom_fix/pubspec.yaml', 'name: tom_fix\n');
      write('repo/tom_fix/lib/a.dart', 'final class TomSealed {}\n');
      write('repo/tom_fix/doc/a.md', '$header| `TomSealed` | class | x |\n');
      write(
        'repo/tom_fix/doc/api/s.md',
        '$header| `TomSealed` | class | x |\n',
      );
      write(
        'repo/tom_fix/doc/guide/g.md',
        '$header| `TomSealed` | exception | x |\n',
      );
      expect(await run(const KindsRule(), 'repo/tom_fix'), [
        'docs.kinds.wrong TomSealed',
      ]);
      expect(
        await run(const KindsRule(), 'repo/tom_fix', {
          'documents': ['doc'],
          'exclude': ['doc/api'],
        }),
        ['docs.kinds.wrong TomSealed', 'docs.kinds.wrong TomSealed'],
      );
    });
  });

  group('docs.module-dependencies', () {
    const settings = {
      'modules': {'root': 'lib/src', 'document': 'doc/{m}.md'},
    };

    void package() {
      write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
      write('tom_fix/lib/src/cache/a.dart', '''
import 'dart:async';
import 'dart:isolate';
import 'package:meta/meta.dart';
import '../util/u.dart';
import 'b.dart';
''');
      write('tom_fix/lib/src/cache/b.dart', "import 'dart:async';\n");
      write('tom_fix/lib/src/cache/a.reflection.dart', "import 'dart:io';\n");
      write('tom_fix/lib/src/util/u.dart', '// nothing imported\n');
      write('tom_fix/doc/util.md', '# Util\n\n## Dependencies\n\nNone.\n');
      write('tom_fix/doc/cache.md', '''
# Cache

## Dependencies

| Dependency | Kind | Imported by | For |
| --- | --- | --- | --- |
| `dart:async` | dart | every file | `Future` |
| `dart:isolate` | dart | `a.dart` | `Isolate` |
| `meta` | package | `a.dart` | annotations |
| [util](util.md) | module | `a.dart` | helpers |

### Notes

Prose below the table is its own passage.
''');
    }

    test('AIBBAS-DIN-10: a table that is the module\'s imports is clean; a '
        'generated file and an import of its own module are left out '
        '[2026-12-28]', () async {
      package();
      expect(
        await run(const ModuleDependenciesRule(), 'tom_fix', settings),
        isEmpty,
      );
      expect(await run(const ModuleDependenciesRule(), 'tom_fix'), isEmpty);
    });

    test('AIBBAS-DIN-11: each perturbation is reported '
        '(check_module_dependencies.py\'s self-test) [2026-12-28]', () async {
      final cases = <(String, String, String)>[
        ('| `dart:isolate` | dart | `a.dart` | `Isolate` |\n', '', 'missing'),
        (
          '| `meta` | package | `a.dart` | annotations |\n',
          '| `meta` | package | `a.dart` | annotations |\n'
              '| `nonesuch` | package | `x.dart` | invented |\n',
          'extra',
        ),
        ('| `meta` | package |', '| `meta` | module |', 'kind'),
        (
          '| `dart:isolate` | dart | `a.dart` |',
          '| `dart:isolate` | dart | `b.dart` |',
          'importers',
        ),
        ('| annotations |', '|  |', 'for'),
        (
          '| `meta` | package | `a.dart` | annotations |',
          '| `meta` | package | `a.dart` annotations |',
          'cells',
        ),
        (
          '| `dart:async` | dart | every file | `Future` |\n'
              '| `dart:isolate` | dart | `a.dart` | `Isolate` |\n',
          '| `dart:isolate` | dart | `a.dart` | `Isolate` |\n'
              '| `dart:async` | dart | every file | `Future` |\n',
          'order',
        ),
        (
          '| `dart:async` | dart | every file |',
          '| `dart:async` | dart | 2 of 2 files |',
          'count',
        ),
        (
          '| Dependency | Kind | Imported by | For |',
          '| Dependency | Used for |',
          'shape',
        ),
      ];
      for (final (from, to, code) in cases) {
        package();
        edit('tom_fix/doc/cache.md', from, to);
        final got = await run(
          const ModuleDependenciesRule(),
          'tom_fix',
          settings,
        );
        expect(
          got.any((g) => g.startsWith('docs.module-dependencies.$code')),
          isTrue,
          reason: '$from -> $to: $got',
        );
      }
      package();
      write('tom_fix/doc/util.md', '''
# Util

## Dependencies

| Dependency | Kind | Imported by | For |
| --- | --- | --- | --- |
| `nonesuch` | package | `x.dart` | invented |
''');
      expect(await run(const ModuleDependenciesRule(), 'tom_fix', settings), [
        'docs.module-dependencies.shape null',
      ]);
    });
  });

  test('AIBBAS-DIN-12: docs.dependencies: a package document names every '
      'declared dependency as a code span; a mention inside a longer span '
      'does not count; a document without the section is reported '
      '[2026-12-28]', () async {
    write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
    write('tom_fix/tom_sub/pubspec.yaml', '''
name: tom_sub
dependencies:
  tom_core_kernel:
    path: ../x
  meta: ^1.0.0
dev_dependencies:
  build_runner: ^2.0.0
  test: ^1.0.0
''');
    write('corpus/sub.md', '''
`tom_fix/tom_sub/` — 3 files.

## Dependencies

| Package | Why |
| --- | --- |
| `tom_core_kernel` | the kernel |
| `meta` | annotations |
| `build_runner` (dev) | `build.yaml` is not `build` |
''');
    write('corpus/module.md', 'A module document, no package path.\n');
    const settings = {
      'documents': ['../corpus'],
    };
    expect(await run(const DependenciesRule(), 'tom_fix', settings), [
      'docs.dependencies.missing test',
    ]);
    write(
      'corpus/sub.md',
      read('corpus/sub.md').replaceFirst('## Dependencies', '## Depends'),
    );
    expect(await run(const DependenciesRule(), 'tom_fix', settings), [
      'docs.dependencies.no-section tom_fix/tom_sub',
    ]);
    expect(await run(const DependenciesRule(), 'tom_fix'), isEmpty);
  });
}
