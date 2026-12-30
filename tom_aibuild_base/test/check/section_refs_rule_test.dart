/// `docs.section-refs` — tom_core's check_section_refs.py and
/// check_section_numbers.py in one rule: both scripts' self-test cases (the
/// thirteen probes of the reference rules, the nine Markdown attribution
/// rules), the historical faults their notes describe (`§1.1b` borrowed
/// from a document that letters its sections, the plausible-and-wrong
/// `§23`, a work-item number with a document in view, the README read from
/// where it is cited, the shipped population the gates once missed, the
/// by-filename exemption replaced by the quoting rule, a Dart citation of a
/// document in another repository), and the rule-heading brackets of
/// instruction and guideline files (found in the workspace guidelines, in
/// the root's, in a nested folder, among the root's documents, by a root
/// path; a section by number and by title; a missing file, a missing
/// section; the workspace folder derived and set).
///
/// Test IDs: AIBBAS-SRF-1..16 (15, 16: the home document a file declares).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/section_refs_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_srf_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// The findings of the rule on repository [repo] as `code file:line`.
  Future<List<String>> run(
    String repo, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = SectionRefsRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.repository, repo),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: repo,
          files: listScopeFiles(root, p.join(root, repo)),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.file}:${f.line}'];
  }

  group('the scanners', () {
    test('AIBBAS-SRF-1: check_section_refs.py --self-test: each of the '
        'thirteen probes reaches its verdict [2026-12-28]', () {
      final syntax = SectionRefsSyntax();
      const probes = [
        // A bare number in Dart is a fault.
        ('/// Before §22 the unanchored regex accepted this.\n', false, 1),
        // A document immediately left resolves.
        ('/// per `codespecs_mapping.md` §5.16\n', false, 0),
        // A document in view, named to the right.
        (
          '/// See "Container IDs" (§24) in `doc/acl_design_specification.md`.\n',
          false,
          0,
        ),
        // A document in view, named on the next line of the comment.
        (
          '/// (§11.2 / §11.4 of\n/// `tom_specs_editor_specification.md`)\n',
          false,
          0,
        ),
        // An RFC is a document.
        ('/// RFC 7636 §1 defines the transform.\n', false, 0),
        // A work-item marker overrides a document in view.
        (
          '/// bug §77 / tests §61(e): see\n/// `doc/widget_base.md` for the '
              'rule.\n',
          false,
          1,
        ),
        // A lettered appendix number is seen.
        ('/// The layout follows §A.4.\n', false, 1),
        // A heading the document has resolves.
        ('## 5. Things\n\nAs §5 says, the order is fixed.\n', true, 0),
        // A heading it has not is a fault.
        ('## 5. Things\n\nAs §23 says, the order is fixed.\n', true, 1),
        // A numbered heading declares rather than references.
        ('## 23. Things §23\n', true, 0),
        // A sign inside an inline code span is an exhibit.
        (
          '/// 1. **Work-item pointers** — `bug §50`, `tests §34a`.\n',
          false,
          0,
        ),
        // A sign outside the span still faults.
        (
          '/// The guard rejects `bug` pointers such as §50 wherever they '
              'appear.\n',
          false,
          1,
        ),
        // A citation's sign falls outside the span and resolves.
        ('/// per `codespecs_mapping.md` §5.16\n', false, 0),
      ];
      for (final (text, prose, expected) in probes) {
        expect(
          bareSectionReferences(text, prose: prose, syntax: syntax),
          hasLength(expected),
          reason: text,
        );
      }
      final marked = bareSectionReferences(
        '/// bug §77: see `doc/widget_base.md`.\n',
        prose: false,
        syntax: syntax,
      ).single;
      expect(marked.workItem, isTrue);
      expect(
        bareSectionReferences(
          '/// Before §22 and §23.\n',
          prose: false,
          syntax: syntax,
        ),
        hasLength(1),
        reason: 'one report per line',
      );
    });

    test('AIBBAS-SRF-2: check_section_numbers.py --self-test: the nine '
        'Markdown attribution rules hold [2026-12-28]', () {
      final syntax = SectionRefsSyntax();
      const cases = [
        ('See `other.md` §5.16, §11 for both.', ['other.md', 'other.md']),
        (
          '`other.md` §5.2/§5.12 and §5.22',
          ['other.md', 'other.md', 'other.md'],
        ),
        (
          '`other.md` §4.1 + §4.4.3 + §4.4.6',
          ['other.md', 'other.md', 'other.md'],
        ),
        ('`other.md` §3 governs it; §2.4 says why.', ['other.md', 'own.md']),
        ('Per §2.0 here.', ['own.md']),
        ('[`other.md`](../x/other.md) §4.1', ['../x/other.md']),
        ('the rule of §9.6 of `other.md`, which', ['other.md']),
        ('[§13.7 in other.md](other.md#137-x)', ['other.md']),
        ('RFC 2045 §5.1 makes it case-insensitive.', <String>[]),
      ];
      for (final (line, expected) in cases) {
        expect(
          [
            for (final c in markdownSectionCitations(
              line,
              fileName: 'own.md',
              hasSections: true,
              syntax: syntax,
            ))
              c.document,
          ],
          expected,
          reason: line,
        );
      }
      // A document without numbered headings owns no bare number.
      expect(
        markdownSectionCitations(
          'Per §2.0 here.',
          fileName: 'own.md',
          hasSections: false,
          syntax: syntax,
        ).single.document,
        isNull,
      );
    });

    test('AIBBAS-SRF-3: a Dart citation inherits the document named earlier '
        'in its comment block and no further; numbered headings, a lettered '
        'one included [2026-12-28]', () {
      const text = '''
/// Per `codespecs_mapping.md` §5.2/§5.12 and
/// §5.22, then the rest.
void f() {}
/// §7 with nothing named.
''';
      expect(
        [
          for (final c in dartSectionCitations(text))
            '${c.line} ${c.document} ${c.number}',
        ],
        [
          '1 codespecs_mapping.md 5.2',
          '1 codespecs_mapping.md 5.12',
          '2 codespecs_mapping.md 5.22',
          '4 null 7',
        ],
      );
      expect(
        definedSectionNumbers(
          '## 7. Result model\n### 5.16 CE-CF\n## 26b. Hide\n## Plain\n',
        ),
        {'7', '5.16', '26b'},
      );
    });

    test('AIBBAS-SRF-4: a rule heading\'s section by number or by title, as '
        'the guideline reader finds it; headings in fences are not read '
        '[2026-12-28]', () {
      const doc = '''
# Guide
## 1. Overview
### 3.1 Details
## When to archive
## Chat Todo List
## Chat Todo Items
```
## 9. Fenced
```
''';
      expect(findGuidelineSection(doc, '1'), '1. Overview');
      expect(findGuidelineSection(doc, '3.1'), '3.1 Details');
      expect(findGuidelineSection(doc, '1.'), '1. Overview');
      expect(findGuidelineSection(doc, 'Overview'), '1. Overview');
      expect(findGuidelineSection(doc, 'when to ARCHIVE'), 'When to archive');
      expect(findGuidelineSection(doc, 'Chat Todo List'), 'Chat Todo List');
      expect(findGuidelineSection(doc, 'Chat Todo'), isNull, reason: 'two');
      expect(findGuidelineSection(doc, 'Chat Todo I'), 'Chat Todo Items');
      expect(findGuidelineSection(doc, '9'), isNull, reason: 'fenced');
      expect(findGuidelineSection(doc, '2'), isNull);
      expect(
        ruleHeadings(
          '## [a.md § 5] A\n### [b.md] B\n```\n## [c.md] C\n```\n# [d.md] D\n',
        ),
        [(1, 'a.md § 5'), (2, 'b.md')],
      );
      expect(splitSectionReference('quest_todos.md § Chat Todo List'), (
        name: 'quest_todos.md',
        section: 'Chat Todo List',
      ));
      expect(splitSectionReference('[x.md]'), (name: 'x.md', section: null));
    });
  });

  group('the rule', () {
    /// A workspace folder `ws` (its `repos.yaml`) with a repository `repo`.
    void workspace() {
      write('ws/repos.yaml', 'repositories: []\n');
      write('ws/repo/pubspec.yaml', 'name: tom_x\n');
    }

    test('AIBBAS-SRF-5: the historical faults: §1.1b borrowed from a '
        'document that letters its sections, a §23 in a document without '
        'one (reported once), a work-item number with a document in view; '
        'their correct twins are clean [2026-12-28]', () async {
      workspace();
      write('ws/repo/doc/codespecs_mapping.md', '''
# Mapping
## 1. Pillars
### 1.1 The pillars
**(a)** one, **(b)** two.
''');
      write('ws/repo/doc/acl_design_specification.md', '''
# ACL
## 26b. Hide on Authorization
## 24. Container IDs
''');
      write('ws/repo/lib/a.dart', '''
/// See `codespecs_mapping.md` §1.1 and `acl_design_specification.md` §26b.
/// See "Container IDs" (§24) in `doc/acl_design_specification.md`.
void a() {}
''');
      write('ws/repo/doc/guide.md', '''
# Guide

## 5. Things

As §5 says, the order is fixed.
''');
      expect(await run('ws/repo'), isEmpty);
      write('ws/repo/lib/a.dart', '''
/// See `codespecs_mapping.md` §1.1b and `acl_design_specification.md` §26b.
/// bug §77 / tests §61(e): see
/// `doc/acl_design_specification.md` for the rule.
void a() {}
''');
      write('ws/repo/doc/guide.md', '''
# Guide

## 5. Things

As §23 says, the order is fixed.
''');
      // The §23 is reported once (bare), not again as the guide's own
      // missing section; the work-item line inherits the comment's document
      // as check_section_numbers.py attributes it, so its numbers are
      // missing there too.
      expect(await run('ws/repo'), [
        'docs.section-refs.bare ws/repo/doc/guide.md:5',
        'docs.section-refs.work-item ws/repo/lib/a.dart:2',
        'docs.section-refs.missing-section ws/repo/lib/a.dart:1',
        'docs.section-refs.missing-section ws/repo/lib/a.dart:2',
        'docs.section-refs.missing-section ws/repo/lib/a.dart:2',
      ]);
    });

    test('AIBBAS-SRF-6: the shipped population: lib/test/example/bin/tool '
        'Dart, doc/ prose, a module README and the README_advanced series; '
        'not a changelog, generated reflection code, development guidelines, '
        'scratch or other Dart [2026-12-28]', () async {
      workspace();
      const bare = '/// Before §22 the regex accepted this.\nvoid x() {}\n';
      for (final f in [
        'lib/a.dart',
        'test/a_test.dart',
        'example/main.dart',
        'bin/run.dart',
        'tool/gen.dart',
        'pkg/lib/src/b.dart',
      ]) {
        write('ws/repo/$f', bare);
      }
      write('ws/repo/lib/src/mod/README.md', 'Before §22 it did.\n');
      write('ws/repo/README_advanced_01.md', 'Before §22 it did.\n');
      write('ws/repo/doc/a.md', 'Before §22 it did.\n');
      write('ws/repo/CHANGELOG.md', 'Before §22 it did.\n');
      write('ws/repo/doc/CHANGELOG.md', 'Before §22 it did.\n');
      write('ws/repo/lib/a.reflection.dart', bare);
      write('ws/repo/_agent_guidelines/plan.md', 'Before §22 it did.\n');
      write('ws/repo/doc/_agent_guidelines/plan.md', 'Before §22 it did.\n');
      write('ws/repo/ztmp/lib/a.dart', bare);
      write('ws/repo/scripts/x.dart', bare);
      write('ws/repo/notes.md', 'Before §22 it did.\n');
      final found = await run('ws/repo');
      expect(found.toSet(), {
        'docs.section-refs.bare ws/repo/README_advanced_01.md:1',
        'docs.section-refs.bare ws/repo/bin/run.dart:1',
        'docs.section-refs.bare ws/repo/doc/a.md:1',
        'docs.section-refs.bare ws/repo/example/main.dart:1',
        'docs.section-refs.bare ws/repo/lib/a.dart:1',
        'docs.section-refs.bare ws/repo/lib/src/mod/README.md:1',
        'docs.section-refs.bare ws/repo/pkg/lib/src/b.dart:1',
        'docs.section-refs.bare ws/repo/test/a_test.dart:1',
        'docs.section-refs.bare ws/repo/tool/gen.dart:1',
      });
      expect(found, hasLength(9));
      // The repository README indexing working documents is configured out.
      write('ws/repo/README.md', 'Plan §3 is next.\n');
      expect(
        await run('ws/repo', {
          'exclude': ['README.md', '**/CHANGELOG.md', '**.reflection.dart'],
        }),
        hasLength(9),
      );
    });

    test('AIBBAS-SRF-7: the quoting rule replaced the by-filename exemption: '
        'a guard quoting `bug §50` is clean, a bare §45 added to it is still '
        'reported [2026-12-28]', () async {
      workspace();
      write('ws/repo/test/comments_read_as_is_test.dart', '''
/// Rejects work-item pointers: `bug §50`, `tests §34a`.
void main() {}
''');
      expect(await run('ws/repo'), isEmpty);
      write('ws/repo/test/comments_read_as_is_test.dart', '''
/// Rejects work-item pointers: `bug §50`, `tests §34a`.
/// Since §45 it also rejects plans.
void main() {}
''');
      expect(await run('ws/repo'), [
        'docs.section-refs.bare ws/repo/test/comments_read_as_is_test.dart:2',
      ]);
    });

    test('AIBBAS-SRF-8: a cited document is read from where it is cited '
        '(README.md §5 is the citing package\'s), then by an unambiguous '
        'name in the document index; a name it cannot place is not judged; '
        'a specification name is configured [2026-12-28]', () async {
      workspace();
      write('ws/repo/pkg_a/README.md', '# A\n\n## 5. Usage\n');
      write('ws/repo/pkg_b/README.md', '# B\n\n## 1. Usage\n');
      write(
        'ws/repo/pkg_a/lib/a.dart',
        '/// See `README.md` §5.\nvoid a() {}\n',
      );
      write(
        'ws/repo/pkg_b/lib/b.dart',
        '/// See `README.md` §5.\nvoid b() {}\n',
      );
      // Unique in the workspace folder, in the same repository's sibling.
      write('ws/repo/specs/far/unique_spec.md', '## 2. Two\n');
      write(
        'ws/repo/pkg_a/lib/c.dart',
        '/// Per `unique_spec.md` §2 and `unique_spec.md` §3.\n'
            '/// Per `nowhere.md` §9.\nvoid c() {}\n',
      );
      // Ambiguous by name: not judged.
      write('ws/repo/x/twice.md', '## 1. One\n');
      write('ws/repo/y/twice.md', '## 1. One\n');
      write(
        'ws/repo/pkg_a/lib/d.dart',
        '/// Per `twice.md` §8.\nvoid d() {}\n',
      );
      expect(await run('ws/repo'), [
        'docs.section-refs.missing-section ws/repo/pkg_a/lib/c.dart:1',
        'docs.section-refs.missing-section ws/repo/pkg_b/lib/b.dart:1',
      ]);
      // A specification name is a document only when configured.
      write(
        'ws/repo/lib/o.dart',
        '/// OIDC Core §3.1.3.7 says so.\nvoid o() {}\n',
      );
      expect(
        await run('ws/repo'),
        contains('docs.section-refs.bare ws/repo/lib/o.dart:1'),
      );
      expect(
        await run('ws/repo', {
          'namedDocuments': ['OIDC Core', r'WebAuthn Level\s*\d+', 'CodeSpecs'],
        }),
        isNot(contains('docs.section-refs.bare ws/repo/lib/o.dart:1')),
      );
    });

    test('AIBBAS-SRF-9: a Dart comment citing a document of another '
        'repository is outside it (allowed with crossRepository); Markdown '
        'may cite across repositories [2026-12-28]', () async {
      workspace();
      write('ws/other/doc/shared_rules.md', '# Rules\n\n## 4. Four\n');
      write(
        'ws/repo/lib/a.dart',
        '/// Per `shared_rules.md` §4 and `shared_rules.md` §5.\nvoid a() {}\n',
      );
      write('ws/repo/doc/b.md', 'Per `shared_rules.md` §4.\n');
      expect(await run('ws/repo'), [
        'docs.section-refs.outside ws/repo/lib/a.dart:1',
        'docs.section-refs.missing-section ws/repo/lib/a.dart:1',
      ]);
      expect(await run('ws/repo', {'crossRepository': true}), [
        'docs.section-refs.missing-section ws/repo/lib/a.dart:1',
      ]);
      // An index restricted to the repository does not place it at all.
      expect(
        await run('ws/repo', {
          'documentIndex': ['ws/repo'],
        }),
        isEmpty,
      );
    });
  });

  group('rule headings', () {
    /// The root (guidelines, documents), a workspace folder `ws` (its
    /// `repos.yaml` and guidelines) and a repository `ws/repo`.
    void tree() {
      write('_agent_guidelines/quest_todos.md', '''
# Todos
## 3. Ids
## 6. Decisions
## Chat Todo List
''');
      write('_agent_guidelines/dart/coding.md', '# Coding\n## 2. Names\n');
      write('_agent_guidelines/shared.md', '# Shared (root)\n## 1. One\n');
      write('_copilot_guidelines/legacy.md', '# Legacy\n## 1. One\n');
      write('repo_skills_userguide.md', '''
# Guide
## 5. Driving the whole fleet
### Reconciles are started by the user
''');
      write('sysadm/machines.md', '# Machines\n## Firewall\n');
      write('ws/repos.yaml', 'repositories: []\n');
      write('ws/_agent_guidelines/parallel_work.md', '''
# Parallel
## 1. Others
## 3. Leases
''');
      write('ws/_agent_guidelines/shared.md', '# Shared (workspace)\n');
    }

    test('AIBBAS-SRF-10: brackets found in the workspace guidelines, the '
        'root\'s (a nested folder, the legacy name), the root\'s documents '
        'and by a root path, with sections by number and by title, are '
        'clean [2026-12-28]', () async {
      tree();
      write('ws/repo/AGENTS.md', '''
# Rules
## [parallel_work.md § 3] Leases (workspace)
## [quest_todos.md § 6] Decisions (root)
### [quest_todos.md § Chat Todo List] By title
## [coding.md § 2] Nested folder
## [legacy.md § 1] The older folder name
## [repo_skills_userguide.md § 5] A root document
## [repo_skills_userguide.md § Reconciles are started] Title prefix
## [sysadm/machines.md] A root path
## [dart/coding.md § Names] A guidelines path
## [shared.md] Either level
## [Unreleased] Not a file reference
```
## [nowhere.md] Fenced
```
''');
      write('ws/repo/_agent_guidelines/local.md', '## [parallel_work.md] ok\n');
      expect(await run('ws/repo'), isEmpty);
    });

    test('AIBBAS-SRF-11: a missing file and a missing section are reported; '
        'the workspace folder\'s file of a name wins over the root\'s; a '
        'path found only by its name names where it is [2026-12-28]', () async {
      tree();
      write('ws/repo/CLAUDE.md', '''
# Rules
## [gone.md] Missing file
## [quest_todos.md § 4] Missing number
## [parallel_work.md § Nothing like it] Missing title
## [shared.md § 1] The workspace's shared.md has no § 1
## [other/quest_todos.md § 3] Wrong path
## [sysadm/gone.md] Missing root path
''');
      expect(await run('ws/repo'), [
        'docs.section-refs.guideline-file ws/repo/CLAUDE.md:2',
        'docs.section-refs.guideline-section ws/repo/CLAUDE.md:3',
        'docs.section-refs.guideline-section ws/repo/CLAUDE.md:4',
        'docs.section-refs.guideline-section ws/repo/CLAUDE.md:5',
        'docs.section-refs.guideline-file ws/repo/CLAUDE.md:6',
        'docs.section-refs.guideline-file ws/repo/CLAUDE.md:7',
      ]);
      const rule = SectionRefsRule();
      final findings = await rule.check(
        RuleContext(
          scope: const RuleScope(RuleRunClass.repository, 'ws/repo'),
          parameters: {for (final x in rule.parameters) x.name: x.defaultValue},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: 'ws/repo',
            files: listScopeFiles(root, p.join(root, 'ws/repo')),
          ),
        ),
      );
      expect(
        findings.singleWhere((f) => f.line == 6).message,
        contains('_agent_guidelines/quest_todos.md'),
      );
      expect(
        findings.singleWhere((f) => f.line == 5).message,
        contains('ws/_agent_guidelines/shared.md'),
      );
    });

    test('AIBBAS-SRF-12: the workspace folder is the nearest folder holding '
        'repos.yaml, or the setting; without one the root alone is read '
        '[2026-12-28]', () async {
      tree();
      write('ws/repo/AGENTS.md', '## [parallel_work.md § 3] Leases\n');
      expect(
        deriveWorkspaceFolder(root, p.join(root, 'ws', 'repo')),
        p.join(root, 'ws'),
      );
      expect(await run('ws/repo'), isEmpty);
      expect(await run('ws/repo', {'workspaceFolder': ''}), [
        'docs.section-refs.guideline-file ws/repo/AGENTS.md:1',
      ]);
      File(p.join(root, 'ws', 'repos.yaml')).deleteSync();
      expect(deriveWorkspaceFolder(root, p.join(root, 'ws', 'repo')), isNull);
      expect(await run('ws/repo'), [
        'docs.section-refs.guideline-file ws/repo/AGENTS.md:1',
      ]);
      expect(await run('ws/repo', {'workspaceFolder': 'ws'}), isEmpty);
      expect(await run('ws/repo', {'headingFiles': <String>[]}), isEmpty);
    });
  });

  test('AIBBAS-SRF-14: in Markdown a configured specification name, like a '
      'standard, is attributed to nothing, and so is the run of citations '
      'after it; a standard\'s run is external too [2026-12-29]', () {
    final syntax = SectionRefsSyntax(namedDocuments: [r'\bSOM\b']);
    const cases = [
      ('The notation is SOM §11.9.', <String>[]),
      ('only to a section it holds (SOM §11.4, §11.11): every', <String>[]),
      ('SOM §11.9 says so; §4 here.', ['own.md']),
      ('RFC 2045 §5.1 and §5.2 make it so.', <String>[]),
      ('Per §2.0, then SOM §7.', ['own.md']),
    ];
    for (final (line, expected) in cases) {
      expect(
        [
          for (final c in markdownSectionCitations(
            line,
            fileName: 'own.md',
            hasSections: true,
            syntax: syntax,
          ))
            c.document,
        ],
        expected,
        reason: line,
      );
    }
  });

  test('AIBBAS-SRF-15: a home declaration: a Dart comment line or a '
      'Markdown comment naming one accepted document is taken; a name the '
      'rule does not accept, an empty one, two names and a second '
      'declaration are problems and leave no home; a declaration in a code '
      'span or a fence is an exhibit [2026-12-30]', () {
    final syntax = SectionRefsSyntax(namedDocuments: [r'\bD\d+\b']);
    SectionHome dart(String t) => sectionHome(t, prose: false, syntax: syntax);
    SectionHome md(String t) => sectionHome(t, prose: true, syntax: syntax);

    var h = dart('/// Doc.\n// Section references: D2\nvoid a() {}\n');
    expect((h.document, h.isFile, h.problems.length), ('D2', false, 0));
    h = dart('/// Section references: `doc/spec.md`\n');
    expect((h.document, h.isFile), ('doc/spec.md', true));
    h = dart('// Section references: RFC 7636\n');
    expect((h.document, h.isFile), ('RFC 7636', false));
    h = md('# T\n\n<!-- section-refs: D4 -->\n');
    expect((h.document, h.problems.length), ('D4', 0));
    expect(dart('void a() {}\n').document, isNull);

    for (final bad in [
      '// Section references: the webwork spec\n',
      '// Section references:\n',
      '// Section references: D2 and D3\n',
    ]) {
      h = dart(bad);
      expect(h.document, isNull, reason: bad);
      expect([for (final x in h.problems) x.line], [1], reason: bad);
    }
    h = dart('// Section references: D2\n\n// Section references: D3\n');
    expect(h.document, isNull);
    expect([for (final x in h.problems) x.line], [3]);
    expect(h.problems.single.problem, contains('line 1'));

    expect(
      md('Write `<!-- section-refs: D2 -->` at the top.\n').document,
      isNull,
    );
    expect(md('```\n<!-- section-refs: D2 -->\n```\n').document, isNull);
  });

  test('AIBBAS-SRF-16: a declared home document: a bare sign is no fault, '
      'a work-item sign still is; bare citations go to a home .md file (and '
      'its missing sections are reported), to nothing for a configured '
      'name; a bad declaration is docs.section-refs.home and the bare sign '
      'stays a fault [2026-12-30]', () async {
    write('ws/repos.yaml', 'repositories: []\n');
    write('ws/repo/pubspec.yaml', 'name: tom_x\n');
    write('ws/repo/doc/spec.md', '# Spec\n## 5. Five\n### 5.4 Four\n');
    write('ws/repo/lib/a.dart', '''
// Section references: D2

/// The order is fixed (§5.4).
/// See bug §7.
void a() {}
''');
    write('ws/repo/lib/b.dart', '''
// Section references: `spec.md`

/// The order is fixed (§5.4); the rest is in §9.
void b() {}
''');
    write('ws/repo/doc/guide.md', '''
<!-- section-refs: spec.md -->
# Guide

As §5.4 says, and as §6 does not.
''');
    write('ws/repo/lib/c.dart', '''
// Section references: the webwork specification

/// The order is fixed (§5.4).
void c() {}
''');
    final settings = {
      'namedDocuments': [r'\bD\d+\b'],
    };
    expect(
      (await run('ws/repo', settings))..sort(),
      [
        'docs.section-refs.work-item ws/repo/lib/a.dart:4',
        'docs.section-refs.missing-section ws/repo/lib/b.dart:3',
        'docs.section-refs.home ws/repo/lib/c.dart:1',
        'docs.section-refs.bare ws/repo/lib/c.dart:3',
        'docs.section-refs.missing-section ws/repo/doc/guide.md:4',
      ]..sort(),
    );
  });

  test('AIBBAS-SRF-13: a generated line megabytes long with thousands of '
      'signs is read in linear time: a name is looked for in a window left '
      'of each sign (tom_ai/ai_build\'s 6.9 MB model line timed the rule out '
      'after 900 s) [2026-12-28]', () {
    final syntax = SectionRefsSyntax();
    final line = List.filled(3000, '${'x' * 700} §2.1 of a.md').join(' ');
    final watch = Stopwatch()..start();
    expect(bareSectionReferences(line, prose: true, syntax: syntax), isEmpty);
    final dart = "const s = '$line §9';";
    expect(dartSectionCitations(dart), hasLength(3001));
    final cited = markdownSectionCitations(
      line,
      fileName: 'b.md',
      hasSections: false,
      syntax: syntax,
    );
    expect(cited, hasLength(3000));
    expect(cited.first.document, 'a.md');
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    // A name immediately left of a sign still counts after a long run.
    expect(
      dartSectionCitations("// ${'y' * 5000} see a.md §3").single.document,
      'a.md',
    );
  });
}
