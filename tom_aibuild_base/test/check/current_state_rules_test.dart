/// The current-state rules `docs.as-is` and `docs.no-ai-citations`: the
/// prose a file carries, the id shapes and the vocabulary, the plan ids,
/// pointers and narration, the ids a document defines itself, the figure
/// reader's cases of tom_core's `check_comments_read_as_is.py` (its
/// `--self-test`), and the citation forms of `check_doc_ai_citations.py`.
///
/// Test IDs: AIBBAS-CUR-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_cur_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// The rule on the package `repo/pkg`.
  Future<List<String>> run(
    CheckRule rule, [
    Map<String, Object?> settings = const {},
  ]) async {
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.project, 'repo/pkg'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'repo/pkg',
          files: listScopeFiles(root, p.join(root, 'repo', 'pkg')),
        ),
      ),
    );
    return [
      for (final f in findings)
        '${f.code} ${p.basename(f.file!)}:${f.line} ${f.evidence}',
    ];
  }

  (String, String)? fault(String line) =>
      asIsFault([line], defaultKnownStems.toSet(), defaultKnownCaps.toSet());

  group('docs.as-is', () {
    test('AIBBAS-CUR-1: work-item ids in both cases are reported, words of '
        'the vocabulary are not [2026-12-23]', () {
      expect(fault('the fallback (tcincb154_ahzj) holds'), (
        'work-item-id',
        'tcincb154_ahzj',
      ));
      expect(fault('pinned by qrc1 and tfca4'), ('work-item-id', 'qrc1'));
      expect(fault('as RCK13 measured'), ('work-item-id', 'RCK13'));
      expect(fault('a SHA256 digest of UTF8 text'), isNull);
      expect(fault('encode to utf8, hash with sha256'), isNull);
      // camelCase identifiers never match the ALL-CAPS shape.
      expect(fault('reads addressLine1 and promptSha256'), isNull);
    });

    test('AIBBAS-CUR-2: plan ids, pointers and narration [2026-12-23]', () {
      expect(fault('the relaxer case RC-24 applies'), ('plan-id', 'RC-24'));
      expect(fault('decided in D-RC5'), ('plan-id', 'D-RC5'));
      expect(fault('see Todo 9 for it'), ('pointer', 'Todo 9'));
      expect(fault('added by plan step #4'), ('pointer', 'plan step #4'));
      expect(fault('it used to return null'), ('narration', 'used to return'));
      expect(fault('before the fix it threw'), ('narration', 'before the fix'));
      expect(fault('Previously the cache was cold'), (
        'narration',
        'Previously',
      ));
      expect(fault('works as before'), ('narration', 'as before'));
      // Not narration: a reduced relative clause, an adjective, a guideline
      // id, a testkit id, a concept code, the example's own steps.
      expect(fault('the segment used to resolve display keys'), isNull);
      expect(fault('previously persisted records stay'), isNull);
      expect(fault('Previously-applied versions stay'), isNull);
      expect(fault('see G-API-3, TC-14 and C-5'), isNull);
      expect(fault('then step 4 adds the row'), isNull);
    });

    test('AIBBAS-CUR-3: code spans, file extensions, hex colours, versions '
        'and data runs are no prose [2026-12-23]', () {
      expect(fault('quoted as `tcincb154_ahzj` in an example'), isNull);
      expect(fault('the shape `Todo 9` is rejected'), isNull);
      expect(fault('run run_example.ps1 or markdownlint-cli2'), isNull);
      expect(fault('the colour #ff0000 marks it'), isNull);
      expect(fault('GStreamer gstreamer1.0 over TLS1.2'), isNull);
      expect(fault('blob ${'wf79A' * 20} ends'), isNull);
      // An ALL-CAPS id after a hyphen is still one.
      expect(fault('pins F-SCD51-5'), ('work-item-id', 'SCD51'));
    });

    test('AIBBAS-CUR-4: the figure reader finds ids in prose and none in '
        'markup (check_comments_read_as_is.py --self-test) [2026-12-23]', () {
      const cases = [
        ('  <!-- traced from a row to a widget (RCC2). -->', true),
        ('    traced from a row to a widget (RCC2).', true),
        ('  <text x="40" y="20" class="lbl">ceiling (RCB5)</text>', true),
        ('  <marker id="arrow2" viewBox="0 0 10 10">', false),
        ('    .db{fill:#eef;stroke:#557}', false),
        ('       marker-end="url(#arrow2)"/>', false),
        ('  <text x="40" y="20">the field renders at its grade</text>', false),
      ];
      for (final (line, hasId) in cases) {
        final prose = proseLines('.svg', line)[1] ?? const <String>[];
        expect(
          asIsFault(
                prose,
                defaultKnownStems.toSet(),
                defaultKnownCaps.toSet(),
              ) !=
              null,
          hasId,
          reason: line,
        );
      }
    });

    test('AIBBAS-CUR-5: the prose of code is its comments, not its fenced or '
        'indented doc-comment code; Markdown fences and link targets are no '
        'prose [2026-12-23]', () {
      final dart = proseLines('.dart', '''
final session1 = open(); // the store (qrc1)
/// Opens a ledger:
///
/// ```dart
/// final op1 = await ledger.join(); // ledger3
/// ```
///     final param1 = args.first;
final url = 'https://host/bar2'; // plain
''');
      expect(dart.keys, [1, 2, 8]);
      expect(dart[1], [' the store (qrc1)']);
      final md = proseLines('.md', '''
See [the plan](../plans/plan2.md) and <https://x.org/a3>.
<!-- figure: files lib/*.dart -->

```text
tcinc154
```
''');
      expect(md.keys, [1]);
      expect(
        asIsFault(md[1]!, defaultKnownStems.toSet(), defaultKnownCaps.toSet()),
        isNull,
      );
    });

    test('AIBBAS-CUR-6: the rule reads lib/, doc/ and README.md, skips '
        'changelogs, generated code and the exclude globs; a document\'s '
        'own ids are read as is [2026-12-23]', () async {
      write('repo/pkg/pubspec.yaml', 'name: tom_x\n');
      write('repo/pkg/lib/a.dart', '/// Cached since csexd4.\nvoid a() {}\n');
      write('repo/pkg/lib/a.g.dart', '// generated from csexd6\n');
      write('repo/pkg/doc/CHANGELOG.md', '- fixed in tcinc12\n');
      write('repo/pkg/doc/features.md', '''
| GFEAT01 | Single barrel analysis |
| GFEAT02 | Multiple barrels |

GFEAT01 runs first; the narration used to be here.
''');
      write('repo/pkg/README.md', 'Built by the wave woneprpc78.\n');
      write('repo/pkg/test/a_test.dart', '// pinned by tcinc99\n');
      write('repo/pkg/doc/fixtures/x.md', 'tcinc7\n');
      expect(await run(const DocsAsIsRule(), {'exclude': 'doc/fixtures/**'}), [
        'docs.as-is.work-item-id README.md:1 woneprpc78',
        'docs.as-is.narration features.md:4 used to be',
        'docs.as-is.work-item-id a.dart:1 csexd4',
      ]);
      expect(await run(const DocsAsIsRule(), {'extraStems': 'csexd'}), [
        'docs.as-is.work-item-id README.md:1 woneprpc78',
        'docs.as-is.narration features.md:4 used to be',
        'docs.as-is.work-item-id x.md:1 tcinc7',
      ]);
    });
  });

  group('docs.no-ai-citations', () {
    setUp(() {
      write('_ai/quests/tom_core/deferred.tom_core.md', 'x\n');
      write('_ai/quests/tom_core/quest.yaml', 'key: TC\n');
      write('_ai/quests/tom_core/history/h/live-trail.md', 'x\n');
      write('_ai/quests/tom_core/history/h/chat_log.md', 'x\n');
      write('_ai/quests/tom_core/README.md', 'x\n');
      write('repo/.git/HEAD', 'ref: refs/heads/main\n');
      write('repo/pkg/pubspec.yaml', 'name: tom_x\n');
      write('repo/other/README.md', 'x\n');
    });

    test('AIBBAS-CUR-7: a path into _ai, with or without its folder, is a '
        'citation; the trail and layout descriptions are not '
        '[2026-12-23]', () async {
      write('repo/pkg/lib/a.dart', '''
// The contract is _ai/quests/flutter_ui/acl_json_layout.md.
// Written without the mount: quests/tom_core/plan.md.
// The trail goes to _ai/trail/ in every workspace.
// Each quest has _ai/quests/<quest>/quest.yaml; roles are in _ai/roles/.
void a() {}
''');
      expect(await run(const DocsNoAiCitationsRule()), [
        'docs.no-ai-citations.path a.dart:1 _ai/quests/flutter_ui/acl_json_layout.md',
        'docs.no-ai-citations.path a.dart:2 quests/tom_core/plan.md',
      ]);
    });

    test('AIBBAS-CUR-8: a bare quest document name is a citation unless the '
        'repository has the name, it is a layout file, or it is a '
        'transcript [2026-12-23]', () async {
      write('repo/pkg/doc/guide.md', '''
The providers left behind are in `deferred.tom_core.md`.
Every quest has its quest.yaml, and a README.md.
The chat_log.md of a session is not shipped.
''');
      expect(await run(const DocsNoAiCitationsRule()), [
        'docs.no-ai-citations.name guide.md:1 deferred.tom_core.md',
      ]);
    });

    test('AIBBAS-CUR-9: without the quest tree the rule cannot run '
        '[2026-12-23]', () async {
      Directory(p.join(root, '_ai')).deleteSync(recursive: true);
      write('repo/pkg/lib/a.dart', 'void a() {}\n');
      // A fresh Tom root: the quest names are read once per root.
      expect(
        () => const DocsNoAiCitationsRule().check(
          RuleContext(
            scope: const RuleScope(RuleRunClass.project, 'repo/pkg'),
            parameters: const {},
            snapshot: ScopeSnapshot(
              tomRoot: '$root/.',
              scopePath: 'repo/pkg',
              files: const [],
            ),
          ),
        ),
        throwsA(isA<RuleCannotRun>()),
      );
    });
  });

  test('AIBBAS-CUR-10: both rules are project rules on the workspace\'s own '
      'repositories [2026-12-23]', () {
    for (final rule in const [DocsAsIsRule(), DocsNoAiCitationsRule()]) {
      expect(rule.runClass, RuleRunClass.project);
      expect(rule.target.repositoryKinds, {'code', 'workspace'});
    }
    expect(const DocsNoAiCitationsRule().inputs.deterministic, isFalse);
  });
}
