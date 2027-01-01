/// The link rules (`links.*`) and the reference rule (`dartdoc.references`),
/// with the tests of the scripts they replace ported: tom_core's
/// `check_doc_links.py` (code is not prose, percent-encoded targets, the four
/// kinds), the workspace sweep's `test_check_doc_links_workspace.py` (the
/// written-off areas as exceptions: held exactly, per kind, fixtures
/// excluded), the heading-anchor cases tom_core's `check_doc_tocs.py` shares
/// (`tom_core_kernel/test/fixtures/heading_anchor_cases.json`), `check_dartdoc_refs.py`'s self-test
/// (private names) and `check_doc_references.py`'s rules (`package:` URIs,
/// suppression, generated files).
///
/// Test IDs: AIBBAS-LNK-1..12.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

void main() {
  group('the scanners', () {
    test('AIBBAS-LNK-1: links outside code only; a title and <target> are '
        'read; an unclosed fence makes the rest code [2026-12-23]', () {
      const text = '''
[ok](doc.md) [gone](missing.md) `[code](nowhere.md)`
```
[fenced](nowhere.md)
```
[titled](a.md "Title") [spaced](<a b.md>) ![img](i.png)
operator `[](Object? key)` and ``[x](y.md)``
~~~
[unclosed](z.md)
''';
      expect(markdownLinks(text), [
        (1, 'doc.md'),
        (1, 'missing.md'),
        (5, 'a.md'),
        (5, 'a b.md'),
        (5, 'i.png'),
      ]);
    });

    test('AIBBAS-LNK-2: a bracketed code span with no definition is a '
        'dangling reference; a defined one, a link and a quoted one are not '
        '[2026-12-23]', () {
      const text = '''
See [`Foo`] and [`Bar`] and [`Baz`](baz.md).
Quoted: ``[`Qux`]`` explains the shape.
```dart
/// [`InCode`]
```
[`bar`]: bar.md
| `unclosed` | opens `[` without a closing `]` |
an indicator — `?` `[` `]` `{`
''';
      expect(danglingReferences(text), [(1, '`Foo`')]);
    });

    test('AIBBAS-LNK-3: heading anchors as GitHub writes them (the shared '
        'heading_anchor_cases.json of tom_core) and HTML ids [2026-12-23]', () {
      const cases = [
        (
          ['Methods', 'Constructors', 'Methods', 'Methods'],
          ['methods', 'constructors', 'methods-1', 'methods-2'],
        ),
        (['TomReflector', '@tomReflector'], ['tomreflector', 'tomreflector-1']),
        (['`TomSetting&lt;T&gt;`'], ['tomsettingt']),
        (['A — B'], ['a--b']),
        (['snake_case and kebab-case'], ['snake_case-and-kebab-case']),
        (['See [the guide](guide.md)'], ['see-the-guide']),
        (['**Bold** heading'], ['bold-heading']),
        (['1. Overview'], ['1-overview']),
        (['TomBean<T>'], ['tombeant']),
      ];
      for (final (headings, anchors) in cases) {
        final doc = headings.map((h) => '## $h\n\ntext\n').join('\n');
        expect(documentAnchors(doc), anchors.toSet(), reason: '$headings');
      }
      expect(
        documentAnchors(
          '##### <!--[OBOP-OPER-SET]--> <a id="X/OBOP-OPER-SET"></a> '
          'setTenantKey\n',
        ),
        {'settenantkey', 'x/obop-oper-set', 'obop-oper-set'},
        reason: 'HTML in a heading renders as nothing; DocSpecs ids count',
      );
      expect(
        documentAnchors(
          '| <a id="ov-x"></a>OV-X | a |\n<span name="Y">y</span>\n',
        ),
        {'ov-x', 'y'},
      );
      expect(
        documentAnchors(
          '## Usage\n\n```html\n<a id="quoted"></a>\n```\n\n'
          '~~~\n<!--[FENCED-ID]-->\n~~~\n<a id="real"></a>\n',
        ),
        {'usage', 'real'},
        reason:
            'an id quoted in a fenced block defines no anchor (tom_core '
            'check_doc_tocs.py self-test; tom_core 05b_wst7)',
      );
    });
  });

  group('on the fixture tree', () {
    late ModelFixture f;
    late Directory cache;

    void git(String dir, List<String> args) {
      final r = Process.runSync('git', [
        '-c',
        'user.name=t',
        '-c',
        'user.email=t@t',
        ...args,
      ], workingDirectory: f.abs(dir));
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    setUp(() {
      f = ModelFixture.create();
      cache = Directory.systemTemp.createTempSync('aibb_lnk_');
      f.write('wa/.gitignore', '/pkg/one/\n/scratch/\n/_ai\n');
    });
    tearDown(() {
      f.delete();
      cache.deleteSync(recursive: true);
    });

    /// Stages wa's files (the rules read the tracked Markdown) and runs
    /// [rules].
    Future<CheckRun> check(List<CheckRule> rules) async {
      git('wa', ['add', '-A']);
      git('wa/pkg/one', ['add', '-A']);
      final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
      return CheckRunner(
        model,
        rules: rules,
        options: CheckOptions(
          useCache: false,
          toolVersion: 'test',
          today: DateTime(2026, 12, 23),
          cacheFolder: p.join(cache.path, 'verdicts'),
          hashCacheFile: p.join(cache.path, 'hashes.json'),
        ),
      ).run();
    }

    List<String> findings(CheckRun run, String rule, String scope) => [
      for (final i in run.record.items)
        if (i.id == rule && i.scope.path == scope)
          for (final x in i.findings)
            '${x.location!.file}:${x.location!.line} ${x.evidence}'
                '${x.exception == null ? '' : ' (excepted)'}',
    ];

    test('AIBBAS-LNK-4: the four kinds in a repository: its own and its '
        'projects\' documents, its nested repository by its own item; a '
        'percent-encoded target is decoded; a link into a repository '
        'repos.yaml lists but this host has not cloned is not judged '
        '[2026-12-23]', () async {
      f.write('wa/docs/a folder/x.md', '# X\n');
      f.write(
        'wa/docs/guide.md',
        '# Guide\n\n[ok](../pkg/two/README.md) [gone](missing.md) '
            '[abs](/etc/x.md) [sp](a%20folder/x.md) [sp2](a%20folder/y.md)\n'
            '[web](https://example.com/x.md) [other](../../gone/README.md) '
            '[rule](../_agent_guidelines/rule.md)\nSee [`Foo`].\n',
      );
      f.write('wa/_agent_guidelines/rule.md', '# Rule\n\n[next](other.md)\n');
      f.write('wa/_agent_guidelines/other.md', '# Other\n');
      f.write('wa/pkg/two/README.md', '# Two\n\n[up](../../nowhere.md)\n');
      f.write('wa/pkg/one/README.md', '# One\n\n[lost](lost.md)\n');
      final run = await check(linkRules);
      expect(findings(run, 'links.dead', '.'), [
        'wa/docs/guide.md:3 missing.md',
        'wa/docs/guide.md:3 a%20folder/y.md',
        'wa/pkg/two/README.md:3 ../../nowhere.md',
      ]);
      expect(findings(run, 'links.absolute', '.'), [
        'wa/docs/guide.md:3 /etc/x.md',
      ]);
      expect(findings(run, 'links.guideline', '.'), [
        'wa/docs/guide.md:4 ../_agent_guidelines/rule.md',
      ]);
      expect(findings(run, 'links.reference', '.'), [
        'wa/docs/guide.md:5 [`Foo`]',
      ]);
      expect(findings(run, 'links.dead', 'pkg/one'), [
        'wa/pkg/one/README.md:3 lost.md',
      ]);
      expect(
        run.record.items.firstWhere((i) => i.id == 'links.dead').scope.kind,
        ResultScopeKind.repository,
      );
    });

    test('AIBBAS-LNK-5: links.anchor: a fragment needs a heading or an id in '
        'its target, in the same file and across files [2026-12-23]', () async {
      f.write(
        'wa/docs/a.md',
        '# A\n\n## Failure keys\n\n## Failure keys\n\n<a id="ov-x"></a>\n\n'
            '[s](#failure-keys-1) [bad](#nothing) [x](#ov-x) '
            '[b](b.md#usage) [b2](b.md#gone) [code](../README.md#L1)\n',
      );
      f.write('wa/docs/b.md', '# B\n\n## Usage\n');
      f.write('wa/README.md', '# Readme\n');
      final run = await check(const [AnchorLinkRule()]);
      expect(findings(run, 'links.anchor', '.'), [
        'wa/docs/a.md:9 #nothing',
        'wa/docs/a.md:9 b.md#gone',
        'wa/docs/a.md:9 ../README.md#L1',
      ]);
    });

    test('AIBBAS-LNK-6: written-off links are exceptions with a reason: an '
        'area at its count passes, a new link fails it, a repaired one makes '
        'it stale; a write-off for one kind does not excuse another; test '
        'fixtures are not judged [2026-12-23]', () async {
      f.write('wa/old/a.md', '[x](x.md) [y](y.md)\n');
      f.write('wa/old/b.md', '[rule](../_agent_guidelines/r.md)\n');
      f.write('wa/_agent_guidelines/r.md', '# R\n');
      f.write('wa/pkg/two/test/fixtures/p/README.md', '[fake](fake.md)\n');
      f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: links.dead
      path: old/**
      count: 2
      reason: "an archive of plans whose companion documents were never written"
''');
      final run = await check(const [DeadLinkRule(), GuidelineLinkRule()]);
      final dead = run.record.items.singleWhere(
        (i) => i.id == 'links.dead' && i.scope.path == '.',
      );
      expect(dead.status, ResultStatus.pass);
      expect(dead.findings.every((x) => x.exception != null), isTrue);
      expect(dead.findings, hasLength(2), reason: 'fixtures are not judged');
      expect(findings(run, 'links.guideline', '.'), [
        'wa/old/b.md:1 ../_agent_guidelines/r.md',
      ], reason: 'the dead write-off does not excuse a guidelines crossing');
      // A new link in the area: the count no longer covers it.
      f.write('wa/old/a.md', '[x](x.md) [y](y.md) [z](z.md)\n');
      final more = await check(const [DeadLinkRule()]);
      expect(
        more.record.items.singleWhere((i) => i.scope.path == '.').status,
        ResultStatus.fail,
      );
      // Repaired: the exception matches nothing and is reported stale.
      f.write('wa/old/a.md', 'clean\n');
      final repaired = await check(const [DeadLinkRule()]);
      expect(
        repaired.record.items.expand((i) => i.findings).map((x) => x.code),
        contains('checks.stale-exception'),
      );
    });

    test('AIBBAS-LNK-7: dartdoc.references: a package: URI naming no library '
        'of a package in the resolution; another package\'s URI not judged; '
        'suppressed blocks and generated files skipped [2026-12-23]', () async {
      f.write('wa/pkg/two/lib/src/real.dart', '');
      f.write('wa/pkg/one/lib/one.dart', '');
      f.write('wa/pkg/two/lib/two.dart', '''
/// See `package:two_pkg/src/real.dart` and package:two_pkg/src/gone.dart.
/// Uses package:one_pkg/one.dart and package:one_pkg/missing.dart.
/// Not ours: package:http/http.dart.
library;

// doc-ref: ok — how imports look
/// package:two_pkg/src/illustrative.dart
void a() {}
''');
      f.write(
        'wa/pkg/two/lib/gen.g.dart',
        '/// package:two_pkg/src/copied.dart\nvoid g() {}\n',
      );
      f.write(
        'wa/pkg/two/lib/banner.dart',
        '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
            '/// package:two_pkg/src/copied.dart\nvoid b() {}\n',
      );
      final config = {
        'configVersion': 2,
        'packages': [
          {'name': 'two_pkg', 'rootUri': '../', 'packageUri': 'lib/'},
          {'name': 'one_pkg', 'rootUri': '../../one/', 'packageUri': 'lib/'},
        ],
      };
      f.write('wa/pkg/two/.dart_tool/package_config.json', jsonEncode(config));
      final run = await check(const [DartdocReferencesRule()]);
      expect(findings(run, 'dartdoc.references', 'pkg/two'), [
        'wa/pkg/two/lib/two.dart:1 package:two_pkg/src/gone.dart',
        'wa/pkg/two/lib/two.dart:2 package:one_pkg/missing.dart',
      ]);
    });

    test('AIBBAS-LNK-8: dartdoc.references without a package config judges '
        'the package\'s own URIs (its pubspec name) [2026-12-23]', () async {
      f.write(
        'wa/pkg/two/lib/two.dart',
        '/// package:two_pkg/nope.dart, package:one_pkg/x.dart\nvoid t() {}\n',
      );
      final run = await check(const [DartdocReferencesRule()]);
      expect(findings(run, 'dartdoc.references', 'pkg/two'), [
        'wa/pkg/two/lib/two.dart:1 package:two_pkg/nope.dart',
      ]);
    });

    test('AIBBAS-LNK-11: the vendored trees are not judged: a binaries '
        'repository (tom_binaries) is no target of the link rules, and an '
        'extracted upstream tree (wpewebkit-*) is git-ignored, so none of its '
        'Markdown is tracked [2026-12-29]', () async {
      f.write(
        'wa/repos.yaml',
        waReposFile.replaceFirst(
          'unmanaged:',
          '  - {path: bins, url: "git@example.org:o/bins.git", kind: '
              'binaries, branch: main}\nunmanaged:',
        ),
      );
      f.gitInit('wa/bins');
      f.write('wa/bins/README.md', '# Bins\n\n[gone](gone.md)\n');
      git('wa/bins', ['add', '-A']);
      f.write(
        'wa/.gitignore',
        '/pkg/one/\n/scratch/\n/_ai\n/bins/\n'
            '/xternal/wpe_webkit_build/\n',
      );
      f.write('wa/xternal/wpe_webkit_build/tom_skip.yaml', '');
      f.write(
        'wa/xternal/wpe_webkit_build/wpewebkit-2.50.4/README.md',
        '# WPE\n\n[gone](gone.md)\n',
      );
      f.write('wa/docs/guide.md', '# Guide\n\n[gone](gone.md)\n');
      final run = await check(const [DeadLinkRule()]);
      expect(const DeadLinkRule().target.repositoryKinds, {
        'code',
        'ai',
        'workspace',
      });
      expect(
        [
          for (final i in run.record.items)
            if (i.id == 'links.dead') i.scope.path,
        ],
        unorderedEquals(['.', 'pkg/one']),
        reason: 'no item for the binaries repository',
      );
      expect(findings(run, 'links.dead', '.'), ['wa/docs/guide.md:3 gone.md']);
    });
  });

  group('check_dartdoc_refs.py self-test, ported', () {
    // A library shaped like the fault: a private helper that exists and one
    // that does not, beside what must not be read (inline code, a markdown
    // link, a fenced block).
    const source = '''
/// Anchoring, described by [describe].
///
/// Renamed from [describeAnchoring], which now names nothing at all.
/// The private helper [_fold] is here; [_gone] is not.
/// A markdown [link](https://example.com) is not a reference.
/// Inline `[_notARef]` is code, not a reference.
///
/// ```dart
/// [_alsoNotARef]
/// ```
library;

class OpsAnchoring {
  String describe() => _fold('x');
}

String _fold(String s) => s;
''';

    test('AIBBAS-LNK-12: a `///` line inside a string literal (a doc sample a '
        'test carries as text) is no doc comment: no reference and no '
        'package: URI is read from it [2027-01-02]', () {
      const sampleSource = """
const _selfTest = '''
/// The private helper [_fold] is here; [_gone] is not.
/// See package:missing_pkg/missing.dart.
''';

/// Real doc: [_real].
void f() {}
""";
      expect(privateDocReferences(sampleSource), [(6, '_real')]);
      expect(docPackageUris(sampleSource), isEmpty);
    });

    test('AIBBAS-LNK-9: the private references and the names that exist '
        'nowhere in the library [2026-12-23]', () {
      final refs = privateDocReferences(source);
      expect(refs, [(4, '_fold'), (4, '_gone')]);
      final known = privateCodeIdentifiers(source);
      expect(
        [
          for (final (_, n) in refs)
            if (!known.contains(n)) n,
        ],
        ['_gone'],
      );
      expect(
        suppressedDocLines('// doc-ref: ok\n/// a\n/// b\nx\n'.split('\n')),
        {2, 3},
      );
      expect(
        isGeneratedDart('// GENERATED CODE - DO NOT MODIFY BY HAND\n'),
        isTrue,
      );
      expect(
        docPackageUris('/// package:a/b.dart\nimport "package:c/d.dart";'),
        [(1, 'package:a/b.dart', 'a', 'b.dart')],
      );
    });

    test('AIBBAS-LNK-10: a private name defined in a part of the library '
        'resolves [2026-12-23]', () async {
      final dir = Directory.systemTemp.createTempSync('aibb_lnk_part_');
      try {
        void write(String rel, String text) => File(p.join(dir.path, rel))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(text);
        write('pubspec.yaml', 'name: partpkg\n');
        write(
          'lib/lib.dart',
          "part 'src/p.dart';\n\n/// Uses [_helper].\nvoid a() {}\n",
        );
        write(
          'lib/src/p.dart',
          "part of '../lib.dart';\n\nvoid _helper() {}\n",
        );
        write('lib/other.dart', '/// Uses [_missing].\nvoid b() {}\n');
        final snapshot = ScopeSnapshot(
          tomRoot: dir.path,
          scopePath: '',
          files: const ['lib/lib.dart', 'lib/src/p.dart', 'lib/other.dart'],
        );
        final found = await const DartdocReferencesRule().check(
          RuleContext(
            scope: const RuleScope(RuleRunClass.project, ''),
            parameters: const {},
            snapshot: snapshot,
          ),
        );
        expect(found.map((x) => '${x.file} ${x.evidence}'), [
          'lib/other.dart _missing',
        ]);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });
}
