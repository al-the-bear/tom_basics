/// The citation rules on planted faults, run as `buildkit :check` runs them
/// (a repository scope, its settings; paths relative to the workspace folder):
/// `docs.todo-citations` (a closed todo cited, an ambiguous stem),
/// `docs.section-refs` with the `index-md` convention (a `§` naming the wrong
/// section, a dangling one, an uncovered citing file, a short name) and
/// `docs.register-ids` (an undefined id, a duplicated row, a missing
/// register) (tom_specs checksplit8).
///
/// Test IDs: AIBBAS-CIT-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_cit_');
    root = tmp.resolveSymbolicLinksSync();
    // The workspace folder: the rules' paths are relative to it.
    File(p.join(root, 'buildkit_master.yaml')).writeAsStringSync('name: w\n');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<(String, String?)>> run(
    CheckRule rule,
    Map<String, Object?> settings,
  ) async {
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.repository, 'repo'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'repo',
          files: const [],
        ),
      ),
    );
    return [for (final f in findings) (f.code, f.evidence)];
  }

  group('docs.todo-citations', () {
    setUp(() {
      write('_ai/quests/q1/todos.q1.todo.yaml', '''
todos:
  - id: abc1_aaaa-done
    status: completed
  - id: abc2_aaaa-first
    status: not-started
  - id: abc2_bbbb-second
    status: not-started
  - id: abc3_aaaa-open
    status: not-started
''');
      write('_ai/quests/q2/todos.q2.todo.yaml', '''
todos:
  - id: abc1_cccc-other
    status: not-started
''');
      Directory(p.join(root, 'repo')).createSync();
    });

    test('AIBBAS-CIT-1: an open todo cited passes; unconfigured the rule '
        'does nothing [2026-12-31]', () async {
      write('doc/a.md', 'Open work: `abc3`.\n');
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['doc'],
          'quests': ['q1'],
        }),
        isEmpty,
      );
      expect(await run(const TodoCitationsRule(), const {}), isEmpty);
    });

    test('AIBBAS-CIT-2: a closed todo cited and an ambiguous stem are '
        'reported [2026-12-31]', () async {
      write('doc/a.md', 'Done: `abc1`. Bare stem: `abc2`.\n');
      write('README.md', 'Also `abc1`.\n');
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['doc'],
          'documents': ['README.md', 'absent.md'],
          'quests': ['q1'],
        }),
        unorderedEquals([
          ('docs.todo-citations.closed', 'abc1'),
          ('docs.todo-citations.ambiguous', 'abc2'),
          ('docs.todo-citations.closed', 'abc1'),
        ]),
      );
    });

    test('AIBBAS-CIT-3: the quests a set cites decide: another quest\'s '
        'open todo of the same stem does not vouch for it; every quest is '
        'the default [2026-12-31]', () async {
      write('doc/a.md', 'Done: `abc1`.\n');
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['doc'],
          'quests': ['q1'],
        }),
        [('docs.todo-citations.closed', 'abc1')],
      );
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['doc'],
        }),
        [('docs.todo-citations.ambiguous', 'abc1')],
      );
    });

    test('AIBBAS-CIT-4: a vocabulary token is no citation; a missing doc '
        'folder or an empty corpus is a bad setting [2026-12-31]', () async {
      write('doc/a.md', 'Built for `arm64`.\n');
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['doc'],
          'quests': ['q1'],
          'vocabulary': ['arm64'],
        }),
        isEmpty,
      );
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['absent'],
          'quests': ['q1'],
        }),
        [('docs.todo-citations.bad-setting', null)],
      );
      expect(
        await run(const TodoCitationsRule(), {
          'docFolders': ['doc'],
          'quests': ['nope'],
        }),
        [('docs.todo-citations.bad-setting', null)],
      );
    });
  });

  group('docs.section-refs, index-md convention', () {
    setUp(() {
      write('doc/index.md', '# Index\n\n## 1 Convention\n\nA bare §1.\n');
      write('doc/som.md', '# SOM\n\n## 11 Format\n\n### 11.2 Depth\n');
      Directory(p.join(root, 'repo')).createSync();
    });

    Map<String, Object?> indexMd(Map<String, Object?> more) => {
      'convention': 'index-md',
      'indexMd': {'index': 'doc', ...more},
    };

    test('AIBBAS-CIT-5: a § naming the wrong section is reported; a dangling '
        'one is not judged [2026-12-31]', () async {
      write(
        'doc/a.md',
        '# A\n\n## 2 Two\n\nSee `index.md` §9. And `elsewhere.md` §4.\n',
      );
      expect(await run(const SectionRefsRule(), indexMd(const {})), [
        ('docs.section-refs.no-such-section', 'index.md §9'),
      ]);
    });

    test('AIBBAS-CIT-6: a configured short name stands for its document '
        '[2026-12-31]', () async {
      write('doc/a.md', '# A\n\n## 2 Two\n\nPer SOM §11.2 and SOM §12.\n');
      expect(
        await run(
          const SectionRefsRule(),
          indexMd(const {
            'shortNames': {'SOM': 'som.md'},
          }),
        ),
        [('docs.section-refs.no-such-section', 'som.md §12')],
      );
    });

    test('AIBBAS-CIT-7: a file of the closure citing the set that no list '
        'reaches is reported; listed it is checked [2026-12-31]', () async {
      write('pkg/README.md', '# pkg\n\nSee `index.md` §1.\n');
      expect(
        await run(
          const SectionRefsRule(),
          indexMd(const {
            'closure': ['pkg'],
          }),
        ),
        [('docs.section-refs.uncovered', 'README')],
      );
      expect(
        await run(
          const SectionRefsRule(),
          indexMd(const {
            'closure': ['pkg'],
            'readmes': ['pkg/README.md'],
          }),
        ),
        isEmpty,
      );
    });

    test('AIBBAS-CIT-8: an unknown convention or a missing index is a bad '
        'setting [2026-12-31]', () async {
      expect(await run(const SectionRefsRule(), {'convention': 'nope'}), [
        ('docs.section-refs.bad-setting', null),
      ]);
      expect(
        await run(const SectionRefsRule(), {
          'convention': 'index-md',
          'indexMd': {'index': 'absent'},
        }),
        [('docs.section-refs.bad-setting', null)],
      );
    });
  });

  group('docs.register-ids', () {
    setUp(() {
      write('doc/spec.md', '''
# Spec

## 5. Open-Ends Register (`OE-` ids)

| Id | What |
| --- | --- |
| `OE-1` | The first. |
| `OE-2` | The second. |

## 6. After
''');
      Directory(p.join(root, 'repo')).createSync();
    });

    const settings = {
      'prefix': 'OE-',
      'register': {'file': 'doc/spec.md', 'section': 'Open-Ends Register'},
      'roots': ['src', 'doc'],
    };

    test('AIBBAS-CIT-9: an undefined id is reported, a defined one and the '
        'register\'s own rows are not [2026-12-31]', () async {
      write('src/a.dart', '// OE-1 lands here.\n// OE-7 has no row.\n');
      expect(await run(const RegisterIdsRule(), settings), [
        ('docs.register-ids.undefined', 'OE-7'),
      ]);
      expect(await run(const RegisterIdsRule(), const {}), isEmpty);
    });

    test('AIBBAS-CIT-10: a duplicated row, a register heading gone and a '
        'missing root are reported [2026-12-31]', () async {
      write('src/a.dart', '// OE-1.\n');
      write(
        'doc/spec.md',
        File(
          p.join(root, 'doc/spec.md'),
        ).readAsStringSync().replaceFirst('| `OE-2` |', '| `OE-1` |'),
      );
      expect(await run(const RegisterIdsRule(), settings), [
        ('docs.register-ids.duplicate', 'OE-1'),
      ]);
      expect(
        await run(const RegisterIdsRule(), {
          ...settings,
          'register': {'file': 'doc/spec.md', 'section': 'Gone'},
        }),
        [('docs.register-ids.no-register', null)],
      );
      expect(
        await run(const RegisterIdsRule(), {
          ...settings,
          'roots': ['absent'],
        }),
        [('docs.register-ids.bad-setting', null)],
      );
    });
  });
}
