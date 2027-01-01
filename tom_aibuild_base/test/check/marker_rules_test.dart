/// The marker rules `docs.figures` (R-FIG) and `docs.index` (R-IDX) and the
/// instruction rule `docs.prerequisites` (R-PRE): the marker forms, the query
/// language, tom_core's demo counts and webwork's amendment ledger as marker
/// instances (check_demo_counts.py's and check_amendment_ledger.py's cases),
/// the extension's catalogue rows, and check_credential_instructions.py's
/// tests ported.
///
/// Test IDs: AIBBAS-MRK-1..12.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_mrk_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  QueryBase base([String doc = 'repo/doc']) => QueryBase(
    tomRoot: root,
    documentDir: p.join(root, doc),
    repositoryDir: p.join(root, 'repo'),
  );

  /// The rule on the repository folder `repo` (no git: its walked Markdown).
  Future<List<String>> run(
    CheckRule rule, [
    Map<String, Object?> settings = const {},
  ]) async {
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
          files: listScopeFiles(root, p.join(root, 'repo')),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.line} ${f.evidence}'];
  }

  group('the marker forms', () {
    test(
      'AIBBAS-MRK-1: figure and index markers with their options; markers '
      'in fences and code spans are text; the stated number [2026-12-23]',
      () {
        final markers = docMarkers('''
# Doc
A <!-- figure name=acl: files lib/*.dart -->**26** total.
`<!-- figure: files x -->1` is quoted.

```markdown
<!-- figure: files y -->2
```

<!-- index column=3 multiset: captures /a/ in *.md -->
| a | b | c |
| --- | --- | --- |
<!-- /index -->
<!-- index: files z -->
''');
        expect(
          [for (final m in markers) (m.kind, m.line)],
          [('figure', 2), ('index', 9), ('index', 13)],
        );
        expect(markers[0].options, {'name': 'acl'});
        expect(markers[0].query, 'files lib/*.dart');
        expect(statedFigure(markers[0].after), 26);
        expect(markers[1].options, {'column': '3', 'multiset': 'true'});
        expect(markers[1].closeLine, 12);
        expect(markers[2].closeLine, isNull);
        expect(statedFigure(' 1,234 rows'), 1234);
        expect(statedFigure(' rows'), isNull);
      },
    );
  });

  group('the queries', () {
    test('AIBBAS-MRK-2: files, dirs, matches, captures, distinct, among; '
        'paths from the document, @repo and @root; a capture wrapping in a '
        'quote reads as one line [2026-12-23]', () {
      write('repo/doc/lib/a_demo.dart', 'class ADemo {}\nclass BDemo {}\n');
      write('repo/doc/lib/sub/c_demo.dart', 'class CDemo {}\nclass ADemo {}\n');
      write('repo/doc/lib/.hidden/x.dart', 'class XDemo {}\n');
      write(
        'repo/doc/main.dart',
        'screen: ADemo(), screen: CDemo(), screen: ZDemo()\n',
      );
      write(
        'repo/other.md',
        '> **Amendment (a1,\n> 2026).** x\n**Amendment (b2).** y\n',
      );
      write('top.txt', 'x');
      expect(runQuery('files lib/**.dart', base()), [
        'a_demo.dart',
        'c_demo.dart',
      ]);
      expect(runQuery('files lib/**.dart as stem', base()), [
        'a_demo',
        'c_demo',
      ]);
      expect(runQuery('files lib/**.dart as path', base()), [
        'a_demo.dart',
        'sub/c_demo.dart',
      ]);
      expect(runQuery('dirs lib/*', base()), ['sub']);
      expect(
        runQuery(r'matches /class \w+Demo/ in lib/**.dart', base()),
        hasLength(4),
      );
      expect(runQuery(r'distinct /class (\w+Demo)/ in lib/**.dart', base()), [
        'ADemo',
        'BDemo',
        'CDemo',
      ]);
      expect(
        runQuery(
          r'captures /screen: (\w+)\(/ in main.dart among distinct /class (\w+Demo)/ in lib/**.dart',
          base(),
        ),
        ['ADemo', 'CDemo'],
      );
      expect(
        runQuery(r'captures /\*\*Amendment \(([^)]*)\)/ in @repo/*.md', base()),
        ['a1, 2026', 'b2'],
      );
      expect(runQuery('files @root/top.txt', base()), ['top.txt']);
      expect(() => runQuery('count x', base()), throwsA(isA<QueryException>()));
      expect(
        () => runQuery('captures /(/ in x', base()),
        throwsA(isA<QueryException>()),
      );
    });

    test('AIBBAS-MRK-3: todos by prefix, status and tag (live files only); '
        'rows of another document\'s table, by marker and filtered '
        '[2026-12-23]', () {
      write('_ai/quests/q/todos.q.todo.yaml', '''
todos:
  - {id: ab1_x, status: completed, tags: [t]}
  - {id: ab2_y, status: not-started}
  - {id: cd1_z, status: completed}
''');
      write(
        '_ai/quests/q/todos-archived.q.todo.yaml',
        'todos:\n  - {id: ab9_old, status: completed}\n',
      );
      expect(runQuery('todos q', base()), ['ab1_x', 'ab2_y', 'cd1_z']);
      expect(runQuery('todos q prefix=ab status=completed', base()), ['ab1_x']);
      expect(runQuery('todos q tag=t', base()), ['ab1_x']);
      write('repo/doc/list.md', '''
| Id | Flag |
| --- | --- |
| `x` | **CORE** |
| `y` | EXTENSION |

<!-- d2 -->
| Id | Flag |
| --- | --- |
| `z` | **CORE** |
<!-- /d2 -->
''');
      expect(runQuery('rows list.md', base()), ['x', 'y']);
      expect(runQuery('rows list.md where 2~/CORE/', base()), ['x']);
      expect(runQuery('rows list.md#d2 column=2', base()), ['CORE']);
    });
  });

  group('docs.figures', () {
    test('AIBBAS-MRK-4: tom_core\'s demo counts as markers: screens per '
        'folder, tiles per folder, the totals; a wrong figure, a missing '
        'number and a query that cannot run (check_demo_counts.py) '
        '[2026-12-23]', () async {
      write(
        'repo/app/lib/acl_demos/a.dart',
        'class OneDemo {}\nclass TwoDemo {}\n',
      );
      write(
        'repo/app/lib/forms_demos/f.dart',
        'class FormDemo {}\nclass FieldDemo {}\nclass Helper {}\n',
      );
      write(
        'repo/app/lib/main.dart',
        'screen: OneDemo(), screen: TwoDemo(), screen: OneDemo(), screen: FormDemo()\n',
      );
      const screens = r'distinct /^class ([A-Za-z0-9_]*Demo)\b/ in';
      const tiles =
          r'captures /screen:\s*([A-Za-z0-9_]+)\s*\(/ in lib/main.dart among';
      write('repo/app/README.md', '''
| Group | Screens | Tiles |
| --- | --- | --- |
| ACL | <!-- figure name=acl: $screens lib/acl_demos/**.dart -->2 | <!-- figure name=aclT: $tiles $screens lib/acl_demos/**.dart -->3 |
| Forms | <!-- figure name=forms: $screens lib/forms_demos/**.dart -->2 | <!-- figure name=formsT: $tiles $screens lib/forms_demos/**.dart -->1 |

That is **<!-- figure: sum acl forms -->4 screens and <!-- figure: sum aclT formsT -->4 tiles**.
''');
      expect(await run(const DocsFiguresRule()), isEmpty);
      write('repo/app/lib/forms_demos/g.dart', 'class ThirdDemo {}\n');
      write(
        'repo/app/NOTES.md',
        '<!-- figure: files nowhere/*.x --> none\n<!-- figure: frobnicate -->3\n',
      );
      expect(await run(const DocsFiguresRule()), [
        'docs.figures.query 2 frobnicate',
        'docs.figures.unreadable 1 files nowhere/*.x',
        'docs.figures.mismatch 4 $screens lib/forms_demos/**.dart',
        'docs.figures.mismatch 6 sum acl forms',
      ]);
    });
  });

  group('webwork\'s wave counts', () {
    // The master feature list holds one row table per specification, each
    // in its region; a build sheet's per-spec counts, totals, partial
    // entries and reservations are figures over those rows
    // (check_wave_counts.py).
    void master() => write('repo/q/webwork_feature_list.md', '''
### D1 — File format

<!-- d1 -->
| # | Feature | Flag |
|---|---|---|
| 1 | A | **CORE** |
| 2 | B | **CORE** |
| 3 | C | EXTENSION |
<!-- /d1 -->

### D28 — Sync service

<!-- d28 -->
| # | Feature | Flag |
|---|---|---|
| 1 | Relay | EXTENSION (wave 3 — the relay) |
| 2 | Pull | **CORE** |
<!-- /d28 -->

### D15 — Integrations (wave 3)

<!-- d15 -->
| # | Feature | Flag |
|---|---|---|
| 1 | Accounts | **CORE** |
| 2 | OAuth | EXTENSION |
<!-- /d15 -->
''');

    const list = '../webwork_feature_list.md';

    test('AIBBAS-MRK-11: per-spec rows and CORE rows, the total as a sum, a '
        'row reserved to another wave, a CORE row of a later wave claimed '
        'by wave 1; a drifted count and a missing region '
        '[2026-12-24]', () async {
      master();
      String sheet({int d1Core = 2}) =>
          '''
| Spec | Rows | CORE |
| --- | ---: | ---: |
| D1 | <!-- figure name=d1: rows $list#d1 -->3 | <!-- figure name=d1c: rows $list#d1 where 3~/CORE/ -->$d1Core |
| D28 | <!-- figure name=d28: rows $list#d28 -->2 | <!-- figure name=d28c: rows $list#d28 where 3~/CORE/ -->1 |
| | **<!-- figure: sum d1 d28 -->5** | **<!-- figure: sum d1c d28c -->3** |

D28's relay is wave 3's: <!-- figure: rows $list#d28 where 3~/\\(wave 3/ -->1 row.
Wave 1 claims <!-- figure: rows $list#d15 where 3~/CORE/ -->**1 reservation** of D15.
''';
      write('repo/q/sheets/wave1.feature_list.md', sheet());
      expect(await run(const DocsFiguresRule()), isEmpty);
      write('repo/q/sheets/wave1.feature_list.md', sheet(d1Core: 3));
      // The sum adds the queries' counts, not the stated cells: a drifted
      // cell is one finding, the total stays right.
      expect(await run(const DocsFiguresRule()), [
        'docs.figures.mismatch 3 rows $list#d1 where 3~/CORE/',
      ]);
      write(
        'repo/q/sheets/wave2.feature_list.md',
        '<!-- figure: rows $list#d99 -->0\n',
      );
      expect(
        (await run(const DocsFiguresRule())).last,
        'docs.figures.query 1 rows $list#d99',
      );
    });
  });

  group('docs.index', () {
    const ledger =
        r'captures /^[ \t]*(?:>[ \t]*)*\*\*Amendment \(([^)]*)\)/ in specs/wave*.md';

    void specs() {
      write('repo/specs/wave1.spec_a.md', '''
# A
> **Amendment (t1).** first
**Amendment (t2, corrected t3) — a title.**
```text
**Amendment (in_fence).** fenced code is still read by a capture
```
''');
      write('repo/specs/wave1.spec_b.md', '**Amendment (t1).** again\n');
    }

    test('AIBBAS-MRK-5: webwork\'s amendment ledger as a multiset index on '
        'its todo column: clean, a block the table lacks, a row whose block '
        'is gone, a hand-edited row (both), an escaped pipe in a title, an '
        'unclosed region (check_amendment_ledger.py) [2026-12-23]', () async {
      specs();
      String table(List<String> todos) => [
        '<!-- index column=3 multiset: $ledger -->',
        '',
        '| Spec | Section | Amending todo | Title |',
        '| --- | --- | --- | --- |',
        for (final t in todos) '| D1 | §1 | $t | a \\| piped title |',
        '',
        '<!-- /index -->',
      ].join('\n');
      write(
        'repo/ledger.md',
        table(['t1', 't2, corrected t3', 'in_fence', 't1']),
      );
      expect(await run(const DocsIndexRule()), isEmpty);
      write('repo/ledger.md', table(['t1', 't2, corrected t3', 'in_fence']));
      expect(await run(const DocsIndexRule()), ['docs.index.missing 1 t1']);
      write(
        'repo/ledger.md',
        table(['t1', 't2, corrected t3', 'in_fence', 't1', 'gone']),
      );
      expect(await run(const DocsIndexRule()), ['docs.index.stale 1 gone']);
      write(
        'repo/ledger.md',
        table(['t1', 't2 corrected t3', 'in_fence', 't1']),
      );
      expect(await run(const DocsIndexRule()), [
        'docs.index.missing 1 t2, corrected t3',
        'docs.index.stale 1 t2 corrected t3',
      ]);
      write(
        'repo/ledger.md',
        '<!-- index: $ledger -->\n| a |\n| --- |\n| `t1` |\n',
      );
      expect(await run(const DocsIndexRule()), [
        'docs.index.unclosed 1 $ledger',
      ]);
    });

    test('AIBBAS-MRK-6: an index as a list or as code spans; a catalogue row '
        'naming its modules in prose (`words contains`, `sub/name` names '
        '`name`) [2026-12-23]', () async {
      write('repo/src/utils/alpha.ts', '');
      write('repo/src/utils/beta.ts', '');
      write('repo/src/utils/v2/gamma.ts', '');
      write('repo/src/utils/__tests__/alpha.test.ts', '');
      write('repo/docs/list.md', '''
<!-- index: files ../src/utils/**.ts as stem -->
- `alpha`: the first
- `beta`: the second
- `delta`: gone
<!-- /index -->
''');
      write('repo/docs/arch.md', '''
| Module | What |
| --- | --- |
| `utils/` | <!-- index words contains: files ../src/utils/**.ts as stem --> helpers — `alpha` (the start, `tomAi.x`), `v2/gamma` <!-- /index --> |
''');
      expect(await run(const DocsIndexRule()), [
        'docs.index.missing 3 beta',
        'docs.index.missing 1 gamma',
        'docs.index.stale 1 delta',
      ]);
    });
  });

  group('docs.prerequisites (check_credential_instructions.py, ported)', () {
    const rule = {
      'instructions': [
        {
          'name': 'GITHUB_TEST_TOKEN',
          'mention': ['classic', 'fine-grained', 'github_live.dart'],
          'requires': {
            'classic': ['TOM_ALLOW_WIDE_TOKEN'],
          },
        },
      ],
    };
    const prereqs = '''
formatVersion: 1
sections:
  - id: live
    title: Live suites
    secrets:
      - id: token
        title: GitHub test token
        type: access_token
        options:
          - via: env
            name: GITHUB_TEST_TOKEN
''';

    test('AIBBAS-MRK-7: the kind said (fine-grained, classic with its opt-in, '
        'the contract) passes; classic without the opt-in and nothing said '
        'are findings; a mention without an export is none [2026-12-23]', () async {
      write('repo/prerequisites.yaml', prereqs);
      write(
        'repo/a.md',
        'The token is a **fine-grained** PAT.\n\n```bash\nexport GITHUB_TEST_TOKEN=...\n```\n',
      );
      write(
        'repo/b.md',
        'A **classic** PAT carrying `repo` works with its opt-in.\n\n```bash\n'
            'export GITHUB_TEST_TOKEN=...\nexport TOM_ALLOW_WIDE_TOKEN=1\n```\n',
      );
      write(
        'repo/c.md',
        '```bash\nexport GITHUB_TEST_TOKEN=...   # see tom_test_support/lib/github_live.dart\n```\n',
      );
      write(
        'repo/d.md',
        'Set GITHUB_TEST_TOKEN in your shell before the live suites.\n',
      );
      expect(await run(const DocsPrerequisitesRule(), rule), isEmpty);
      write(
        'repo/e.md',
        'The token is a **classic** PAT carrying `repo`.\n\n```bash\n'
            'export GITHUB_TEST_TOKEN=...\ndart run tool/run_live_tests.dart\n```\n',
      );
      write(
        'repo/f.md',
        '${'\n' * 10}```bash\nexport GITHUB_TEST_TOKEN=...\n```\n${'\n' * 10}',
      );
      expect(await run(const DocsPrerequisitesRule(), rule), [
        'docs.prerequisites.kind 4 GITHUB_TEST_TOKEN',
        'docs.prerequisites.kind 12 GITHUB_TEST_TOKEN',
      ]);
    });

    test('AIBBAS-MRK-12: a repository without Markdown is a read-nothing '
        'finding [2027-01-02]', () async {
      write('repo/prerequisites.yaml', prereqs);
      expect(await run(const DocsPrerequisitesRule(), rule), [
        'docs.prerequisites.read-nothing null null',
      ]);
      write('repo/a.md', 'plain\n');
      expect(await run(const DocsPrerequisitesRule(), rule), isEmpty);
    });

    test('AIBBAS-MRK-8: transcripts and history are left out; a secret '
        'nobody declares is a finding, a declared one and a switch are not '
        '[2026-12-23]', () async {
      write('repo/prerequisites.yaml', prereqs);
      const silent = '```bash\nexport GITHUB_TEST_TOKEN=...\n```\n';
      write('repo/q/live-trail.md', silent);
      write('repo/q/history/old.md', silent);
      write('repo/setup.md', '''
```bash
export GITHUB_TEST_TOKEN=x  # fine-grained
export TOM_ALLOW_WIDE_TOKEN=1
export OPENCLAW_GATEWAY_TOKEN=y
setx TELEGRAM_BOT_TOKEN z
\$env:SOME_API_KEY = "k"
export PLAIN_SETTING=1
```
''');
      expect(await run(const DocsPrerequisitesRule(), rule), [
        'docs.prerequisites.undeclared 4 OPENCLAW_GATEWAY_TOKEN',
        'docs.prerequisites.undeclared 5 TELEGRAM_BOT_TOKEN',
        'docs.prerequisites.undeclared 6 SOME_API_KEY',
      ]);
      expect(isSecretShaped('TOM_ALLOW_WIDE_TOKEN'), isFalse);
      expect(declaredSecretVariables(prereqs), {'GITHUB_TEST_TOKEN'});
      expect(
        secretInstructions(
          'export A=1\n  set B=2\nsetx C 3\n\$env:D = 4\nE=5 cmd\n',
        ),
        [(1, 'A'), (2, 'B'), (3, 'C'), (4, 'D')],
      );
    });
  });

  group('through the runner', () {
    late ModelFixture f;
    late Directory cache;
    setUp(() {
      f = ModelFixture.create();
      cache = Directory.systemTemp.createTempSync('aibb_mrk_run_');
    });
    tearDown(() {
      f.delete();
      cache.deleteSync(recursive: true);
    });

    test('AIBBAS-MRK-9: the builtin rules declare their run classes and '
        'are never cached [2026-12-23]', () {
      final byId = {for (final r in builtinRules) r.id: r};
      for (final id in ['docs.figures', 'docs.index', 'docs.prerequisites']) {
        expect(byId[id]!.runClass, RuleRunClass.repository, reason: id);
        expect(byId[id]!.inputs.deterministic, isFalse, reason: id);
        expect(byId[id]!.target.repositoryKinds, {'code', 'ai', 'workspace'});
      }
    });

    test('AIBBAS-MRK-10: a marker in a repository\'s tracked Markdown fails '
        'its repository item; an untracked document is not read '
        '[2026-12-23]', () async {
      f.write('wa/pkg/one/lib/a.dart', 'class OneDemo {}\n');
      f.write(
        'wa/pkg/one/README.md',
        '<!-- figure: distinct /class (\\w+Demo)/ in lib/**.dart -->2 demos\n',
      );
      f.write('wa/pkg/one/DRAFT.md', '<!-- figure: files lib/*.dart -->9\n');
      final r = Process.runSync('git', [
        '-C',
        f.abs('wa/pkg/one'),
        'add',
        'README.md',
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
      final run = await CheckRunner(
        model,
        rules: const [DocsFiguresRule()],
        options: CheckOptions(
          useCache: true,
          toolVersion: 'test',
          cacheFolder: p.join(cache.path, 'verdicts'),
          hashCacheFile: p.join(cache.path, 'hashes.json'),
        ),
      ).run();
      final item = run.record.items.singleWhere(
        (i) => i.id == 'docs.figures' && i.scope.path == 'pkg/one',
      );
      expect(item.status, ResultStatus.fail);
      expect(
        [for (final x in item.findings) x.code],
        ['docs.figures.mismatch'],
      );
      expect(item.findings.single.message, contains('says 2'));
    });
  });
}
