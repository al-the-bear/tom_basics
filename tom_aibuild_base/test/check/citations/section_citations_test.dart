import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// Covers the decision procedure behind `index.md`'s citation convention
/// (`lib/src/section_citations.dart`).
///
/// The convention's load-bearing clause is the self-reference carve-out: a bare
/// `§N` means *this* document. The tests below fix that clause and the five ways
/// a document name may override it, because each of the five was added against a
/// real site in the doc set and each widens what the checker accepts — a widening
/// nobody notices going wrong is a widening that eventually excuses a real
/// defect. Three of them (the run, the table row and the table column) are
/// therefore tested as much for where they **stop** as for where they fire.
///
/// Fixtures are hand-written, not drawn from a live corpus, so they keep
/// testing the same thing after the documents move on. The live documentation
/// sets are held by `docs.section-refs` runs configured for them.
void main() {
  /// A corpus of documents named `<name>` declaring `<ids>` as headings.
  SectionCorpus corpusOf(Map<String, List<String>> documents) => SectionCorpus([
    for (final entry in documents.entries)
      DocumentSections.parse(
        [for (final id in entry.value) '## $id Title'].join('\n\n'),
        path: p.join('/docs', entry.key),
      ),
  ]);

  /// Classifies [markdown] as if it were `own.md`, against [corpus].
  List<SectionCitation> classify(
    String markdown, {
    required SectionCorpus corpus,
    List<String> ownSections = const [],
    String own = 'own.md',
    Map<String, String> shortNames = const {},
  }) => classifySectionCitations(
    markdown,
    path: p.join('/docs', own),
    corpus: corpus,
    shortNames: shortNames,
    own: DocumentSections.parse(
      [for (final id in ownSections) '## $id Title'].join('\n\n'),
      path: p.join('/docs', own),
    ),
  );

  group('SCC1: the self-reference carve-out', () {
    test('a bare citation that resolves in its own document is self', () {
      final citations = classify(
        'The rule is stated in §4.1.',
        corpus: corpusOf({
          'other.md': ['4.1'],
        }),
        ownSections: ['4.1'],
      );

      expect(citations, hasLength(1));
      expect(citations.single.verdict, SectionCitationVerdict.self);
      expect(citations.single.source, SectionQualifierSource.bare);
      expect(citations.single.document, isNull);
      expect(citations.single.isViolation, isFalse);
    });

    test('a bare citation its own document does not declare is dangling', () {
      // The whole point of the carve-out: it is not a blanket amnesty. A bare
      // §N that resolves nowhere in its own file has lost its document name.
      final citations = classify(
        'See §9.2 for the details.',
        corpus: corpusOf({
          'other.md': ['9.2'],
        }),
        ownSections: ['1', '2'],
      );

      expect(citations.single.verdict, SectionCitationVerdict.dangling);
      expect(citations.single.isViolation, isTrue);
    });

    test('the failure message names the document that would fix it', () {
      final citations = classify(
        'See §9.2.',
        corpus: corpusOf({
          'other.md': ['9.2'],
        }),
      );

      expect(citations.single.describe(), contains('own.md:1'));
      expect(citations.single.describe(), contains('§9.2'));
      expect(citations.single.describe(), contains('DANGLING'));
    });
  });

  group('SCC2: the five ways a document name governs a citation', () {
    final corpus = corpusOf({
      'other.md': ['9.2', '4.1', '4.2', '4.3'],
      'som_multiplatform_spec_model.md': ['11.4'],
    });

    test('a leading name qualifies, in backticks or bare', () {
      for (final written in [
        'as `other.md` §9.2 says',
        'as other.md §9.2 says',
        'as **other.md** §9.2 says',
      ]) {
        final citations = classify(written, corpus: corpus);
        expect(
          citations.single.source,
          SectionQualifierSource.leading,
          reason: written,
        );
        expect(citations.single.document, 'other.md', reason: written);
        expect(
          citations.single.verdict,
          SectionCitationVerdict.crossDocument,
          reason: written,
        );
      }
    });

    test('a leading name reaches across a soft line wrap', () {
      // Prose wraps between the name and the section far too often for the
      // lookback to stop at the newline.
      final citations = classify(
        'The layout rule lives in `other.md`\n§9.2 and is normative.',
        corpus: corpus,
      );

      expect(citations.single.source, SectionQualifierSource.leading);
      expect(citations.single.verdict, SectionCitationVerdict.crossDocument);
      expect(citations.single.line, 2);
    });

    test('a leading name may be the tail of a markdown link', () {
      final citations = classify(
        'see [other.md](other.md) §9.2 for that',
        corpus: corpus,
      );

      expect(citations.single.document, 'other.md');
      expect(citations.single.verdict, SectionCitationVerdict.crossDocument);
    });

    test('a configured short name (`SOM`) stands for its document', () {
      const som = 'som_multiplatform_spec_model.md';
      final citations = classify(
        'SOM §11.4 states it.',
        corpus: corpus,
        shortNames: const {'SOM': som},
      );

      expect(citations.single.document, som);
      expect(citations.single.viaShortForm, isTrue);
      expect(citations.single.verdict, SectionCitationVerdict.crossDocument);
    });

    test('a trailing name qualifies — `§N of <file>.md`', () {
      final citations = classify(
        'stated in §9.2 of [`other.md`](other.md)',
        corpus: corpus,
      );

      expect(citations.single.source, SectionQualifierSource.trailing);
      expect(citations.single.document, 'other.md');
      expect(citations.single.verdict, SectionCitationVerdict.crossDocument);
    });

    test('a run inherits the name its first member carries', () {
      final citations = classify(
        'see `other.md` §4.1 / §4.2 and §4.3',
        corpus: corpus,
      );

      expect(citations, hasLength(3));
      expect(citations.first.source, SectionQualifierSource.leading);
      expect(citations[1].source, SectionQualifierSource.run);
      expect(citations[2].source, SectionQualifierSource.run);
      expect(citations.map((c) => c.document), everyElement('other.md'));
    });

    test('prose between two citations ends the run', () {
      // The guard against a name mentioned two clauses earlier vouching for a
      // citation that has nothing to do with it.
      final citations = classify(
        'see `other.md` §4.1, but the shape itself is fixed by §9.9',
        corpus: corpus,
        ownSections: ['4.1'],
      );

      expect(citations[1].source, SectionQualifierSource.bare);
      expect(citations[1].verdict, SectionCitationVerdict.dangling);
    });

    test('a document-map row scopes every citation in it', () {
      final citations = classify(
        '| Document | Authority for |\n'
        '|----------|---------------|\n'
        '| [other.md](other.md) | Field shapes (§4.1) and forms (§4.2). |',
        corpus: corpus,
      );

      expect(citations, hasLength(2));
      expect(
        citations.map((c) => c.source),
        everyElement(SectionQualifierSource.tableRow),
      );
      expect(
        citations.map((c) => c.verdict),
        everyElement(SectionCitationVerdict.crossDocument),
      );
    });

    test(
      'a first cell that mixes prose with a citation does not scope the row',
      () {
        // The near-miss this narrowness was written for: a serialization table
        // whose column one cites another document and whose column two cites the
        // table's own. An unrestricted row scope resolves column two against the
        // wrong file and reports nothing.
        final citations = classify(
          '| Stored `codeSpec` (`other.md` §9.2) | Emitted per §7.7 |',
          corpus: corpus,
          ownSections: ['7.7'],
        );

        expect(citations, hasLength(2));
        expect(citations.first.document, 'other.md');
        expect(citations[1].source, SectionQualifierSource.bare);
        expect(citations[1].verdict, SectionCitationVerdict.self);
      },
    );

    test('a column headed by a document scopes the cells beneath it', () {
      // The transpose of the row rule, written for a table that indexes a
      // companion document section by section. Without it the table repeats a
      // 21-character filename once per row.
      final citations = classify(
        '| Area | `other.md` § |\n'
        '|------|--------------|\n'
        '| Scripting | §4.1 |\n'
        '| Search | §4.2 |',
        corpus: corpus,
      );

      expect(citations, hasLength(2));
      expect(
        citations.map((c) => c.source),
        everyElement(SectionQualifierSource.tableColumn),
      );
      expect(citations.map((c) => c.document), everyElement('other.md'));
      expect(
        citations.map((c) => c.verdict),
        everyElement(SectionCitationVerdict.crossDocument),
      );
    });

    test('only the headed column is scoped', () {
      // The guard that keeps this rule from becoming a whole-table scope: a
      // sibling column citing the table's own document must stay self.
      final citations = classify(
        '| Own | `other.md` § |\n'
        '|-----|--------------|\n'
        '| §7.7 | §4.1 |',
        corpus: corpus,
        ownSections: ['7.7'],
      );

      expect(citations, hasLength(2));
      expect(citations.first.source, SectionQualifierSource.bare);
      expect(citations.first.verdict, SectionCitationVerdict.self);
      expect(citations[1].source, SectionQualifierSource.tableColumn);
    });

    test('a header cell that merely mentions a document does not scope it', () {
      // The trailing `§` is what makes the header *say* the column holds
      // sections. Without it the same "and nothing else" guard applies as to the
      // row rule, so a header naming a document in passing scopes nothing.
      final citations = classify(
        '| Area | Where `other.md` says so |\n'
        '|------|--------------------------|\n'
        '| Scripting | §9.9 |',
        corpus: corpus,
      );

      expect(citations.single.source, SectionQualifierSource.bare);
      expect(citations.single.verdict, SectionCitationVerdict.dangling);
    });

    test('the column scope ends with the table', () {
      // A table row is its own block, so the scope has to be carried across
      // blocks explicitly — and dropped again the moment a non-table block
      // arrives, or it reaches into unrelated prose below.
      final citations = classify(
        '| Area | `other.md` § |\n'
        '|------|--------------|\n'
        '| Scripting | §4.1 |\n'
        '\n'
        'Unrelated prose citing §9.9.',
        corpus: corpus,
      );

      expect(citations, hasLength(2));
      expect(citations.first.source, SectionQualifierSource.tableColumn);
      expect(citations[1].source, SectionQualifierSource.bare);
      expect(citations[1].verdict, SectionCitationVerdict.dangling);
    });

    test('a leading name in the cell still beats the column', () {
      // Precedence: leading > trailing > run > row > column. The column is the
      // weakest because it is the furthest from the citation.
      final citations = classify(
        '| Area | `other.md` § |\n'
        '|------|--------------|\n'
        '| Scripting | `third.md` §5.5 |',
        corpus: corpusOf({
          'other.md': ['4.1'],
          'third.md': ['5.5'],
        }),
      );

      expect(citations.single.source, SectionQualifierSource.leading);
      expect(citations.single.document, 'third.md');
    });
  });

  group('SCC3: resolution is exact', () {
    final corpus = corpusOf({
      'other.md': ['12.3'],
    });

    test('a child id does not resolve through its parent heading', () {
      // Rejected deliberately: relaxing to the ancestor excuses a hundred
      // citations that belong to a different document, and nothing a parser can
      // see tells that case from the genuine "rule 6 inside §12.3" one. <!-- section-cite: exhibit 12.3 -->
      final citations = classify(
        'see §12.3.6',
        corpus: corpus,
        ownSections: ['12.3'],
      );

      expect(citations.single.verdict, SectionCitationVerdict.dangling);
    });

    test('a parent id does not resolve through a child heading', () {
      final citations = classify(
        'see §12',
        corpus: corpus,
        ownSections: ['12.3'],
      );

      expect(citations.single.verdict, SectionCitationVerdict.dangling);
    });

    test('a qualified citation the named document lacks is wrongSection', () {
      final citations = classify('see `other.md` §99.9', corpus: corpus);

      expect(citations.single.verdict, SectionCitationVerdict.wrongSection);
      expect(citations.single.isViolation, isTrue);
    });

    test('a citation of a document outside the corpus is unverifiable', () {
      // Not a defect: the checker cannot see the file, which is not the same as
      // the citation being wrong.
      final citations = classify('see `elsewhere.md` §3', corpus: corpus);

      expect(citations.single.verdict, SectionCitationVerdict.unverifiable);
      expect(citations.single.isViolation, isFalse);
    });
  });

  group('SCC4: what counts as a citation', () {
    final corpus = corpusOf({
      'other.md': ['4.1'],
    });

    test('symbolic heading ids are citations too', () {
      final citations = classify(
        'see §PF-FLW-OVE',
        corpus: corpus,
        ownSections: ['PF-FLW-OVE'],
      );

      expect(citations.single.verdict, SectionCitationVerdict.self);
    });

    test('a §-prefixed word is not a citation', () {
      // §oneof / §item / §content are DocSpecs section-type names, and §N is the
      // convention's own metavariable. Keying on the id's shape rather than on an
      // exception list covers a name nobody has coined yet.
      final citations = classify(
        'A §oneof holds a §item; a bare §N means this document.',
        corpus: corpus,
      );

      expect(citations, isEmpty);
    });

    test('citations inside a fenced block are not scanned', () {
      final citations = classify(
        'Real: §4.1\n\n```\n// SOM §99.9 in a code sample\n```\n',
        corpus: corpus,
        ownSections: ['4.1'],
      );

      expect(citations, hasLength(1));
      expect(citations.single.id, '4.1');
    });

    test('a heading inside a fenced block does not declare a section', () {
      final sections = DocumentSections.parse(
        '## 1 Real\n\n```\n## 99 Sample\n```\n',
        path: '/docs/own.md',
      );

      expect(sections.declares('1'), isTrue);
      expect(sections.declares('99'), isFalse);
    });

    test('a heading id is recognised with or without its trailing dot', () {
      final sections = DocumentSections.parse(
        '## 4. Parts\n\n### 4.1 Catalogue\n\n## PF-DOC Document Information\n',
        path: '/docs/own.md',
      );

      expect(sections.byId.keys, containsAll(['4', '4.1', 'PF-DOC']));
      expect(sections.byId['4.1']!.level, 3);
      expect(sections.byId['PF-DOC']!.title, 'Document Information');
    });
  });

  group('SCC5: the doc-folder scan', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('scc5_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('every document of the folder is scanned against the folder and its '
        'corpus documents; a README outside resolves its own headings '
        '[2026-12-31]', () {
      final doc = Directory(p.join(tmp.path, 'doc'))..createSync();
      File(p.join(doc.path, 'index.md')).writeAsStringSync(
        '# Index\n\n## 1 Convention\n\nSee §1 and `a.md` §2.\n',
      );
      File(p.join(doc.path, 'a.md')).writeAsStringSync(
        '# A\n\n## 2 Two\n\nCites `index.md` §9 and `b.md` §3.\n',
      );
      final b = File(p.join(tmp.path, 'b.md'))
        ..writeAsStringSync('# B\n\n## 3 Three\n');
      final readme = File(p.join(tmp.path, 'README.md'))
        ..writeAsStringSync('# R\n\n## 4 Four\n\nSee §4 and §5.\n');

      final report = checkSectionCitations(
        docDir: doc.path,
        corpusDocuments: [b.path],
        extraFiles: [readme.path],
      );

      expect(report.files.length, 4);
      expect([
        for (final c in report.violations)
          '${p.basename(c.file)} ${c.document ?? ''} §${c.id}',
      ], unorderedEquals(['a.md index.md §9', 'README.md  §5']));
    });
  });

  group('SCC6: Dart doc-comments are held to the same convention', () {
    test('a doc comment is lifted to markdown, and code is not', () {
      const source = '''
/// Cites `x.md` §1.
class A {
  // A plain comment mentioning §2 is not documentation.
  final String s = 'a literal §3';
}

/// Cites `x.md` §4.
class B {}
''';

      final lifted = dartDocComments(source);

      // Line numbers survive, because a violation is reported at one.
      expect(lifted.split('\n').length, source.split('\n').length);
      expect(lifted.split('\n')[0], 'Cites `x.md` §1.');
      expect(lifted.split('\n')[6], 'Cites `x.md` §4.');

      // Every comment is documentation; a string literal is data. The corpus
      // settled the first half against an earlier `///`-only rule: it carries
      // 492 `§`-citing `//` lines and 362 of them already name their document,
      // so calling them undocumentation described a practice nobody followed.
      expect(lifted, contains('§2'));
      // A literal is still not lifted, and that is what taking comments from
      // the PARSE rather than by line buys: the analyzer says which tokens are
      // comments, and `'a literal §3'` is not one of them. <!-- section-cite: exhibit 3 -->
      expect(lifted, isNot(contains('§3')));
    });

    test('a `//` note is lifted at its own line, like a `///` one', () {
      const source = '''
class A {
  // Cites `x.md` §7.
  final int n = 1;
}
''';
      final lifted = dartDocComments(source).split('\n');
      expect(lifted.length, source.split('\n').length);
      expect(lifted[1], 'Cites `x.md` §7.');
    });

    test('the lookback crosses a `///` wrap, as it does a soft wrap', () {
      // The reason lifting beats scanning the raw file: doc comments wrap, and
      // the document name lands on the line above its `§`. Scanning raw text
      // would see a bare citation and call a correct line dangling.
      const source = '''
/// The framework carries annotations only (`codespecs_mapping.md`
/// §1.1 pillar (a)).
class A {}
''';

      final citations = classifySectionCitations(
        dartDocComments(source),
        path: '/pkg/lib/a.dart',
        corpus: corpusOf({
          'codespecs_mapping.md': ['1.1'],
        }),
        own: DocumentSections.parse('', path: '/pkg/lib/a.dart'),
      );

      expect(citations, hasLength(1));
      expect(citations.single.document, 'codespecs_mapping.md');
      expect(citations.single.source, SectionQualifierSource.leading);
      expect(citations.single.verdict, SectionCitationVerdict.crossDocument);
      expect(citations.single.line, 2);
    });

    test('a bare citation in a source file is dangling, always', () {
      // A Dart file declares no sections, so the self-reference carve-out has
      // nothing to resolve against: every citation in source must name its
      // document. This is what makes `§0` catchable at all. <!-- section-cite: exhibit 0 -->
      const source = '''
/// The framework carries annotations only (§0).
class A {}
''';

      final citations = classifySectionCitations(
        dartDocComments(source),
        path: '/pkg/lib/a.dart',
        corpus: corpusOf({
          'codespecs_mapping.md': ['1.1'],
        }),
        own: DocumentSections.parse('', path: '/pkg/lib/a.dart'),
      );

      expect(citations.single.verdict, SectionCitationVerdict.dangling);
    });
  });

  group('SCC7: citations of public standards are not citations of this set', () {
    test('a standard designator qualifies the citation that follows it', () {
      final citations = classify(
        'The suite maps onto ISO/IEC/IEEE 29148 §6 front matter.',
        corpus: corpusOf({
          'own.md': ['6'],
        }),
        ownSections: ['6'],
      );

      expect(citations, hasLength(1));
      expect(citations.single.document, 'ISO/IEC/IEEE 29148');
      expect(citations.single.source, SectionQualifierSource.externalStandard);
      expect(citations.single.verdict, SectionCitationVerdict.unverifiable);
    });

    test(
      'without the rule the citation would pass as a correct self-reference',
      () {
        // Why this rule is not a tolerance widening but a defect fix. The citing
        // document declares a §6 of its own, so reading the ISO citation as bare <!-- section-cite: exhibit 6 -->
        // resolved it — silently, to the wrong document. A false alarm is
        // findable; this was not.
        final citations = classify(
          'ISO/IEC/IEEE 29148 §6 front matter, and §6 of this document.',
          corpus: corpusOf({
            'own.md': ['6'],
          }),
          ownSections: ['6'],
        );

        expect(citations, hasLength(2));
        expect(citations.first.verdict, SectionCitationVerdict.unverifiable);
        // The second is a genuine self-reference and must stay one: the rule
        // qualifies the citation the designator stands before, not the sentence.
        expect(citations.last.verdict, SectionCitationVerdict.self);
      },
    );

    test(
      'a bare body name does not qualify — the standard number is required',
      () {
        // `ISO §4` names no standard. Admitting it would let the mere mention of <!-- section-cite: exhibit 4 -->
        // an organisation vouch for a citation, which is the silent
        // mis-resolution the convention exists to prevent.
        final citations = classify(
          'Nothing in ISO §4 applies here.',
          corpus: corpusOf({
            'own.md': ['9'],
          }),
          ownSections: ['9'],
        );

        expect(citations.single.source, SectionQualifierSource.bare);
        expect(citations.single.verdict, SectionCitationVerdict.dangling);
      },
    );

    test('an unrecognised body does not qualify', () {
      // The body list is closed. Keying on the shape "capitals then a number"
      // instead would let a CodeSpecs part code do the qualifying.
      final citations = classify(
        'The part CE-ER 5 §4 is not a standard.',
        corpus: corpusOf({
          'own.md': ['9'],
        }),
        ownSections: ['9'],
      );

      expect(citations.single.source, SectionQualifierSource.bare);
      expect(citations.single.verdict, SectionCitationVerdict.dangling);
    });

    test('a run inherits the designator, as it inherits a document name', () {
      final citations = classify(
        'See ISO/IEC 25010:2023 §4.2, §4.3.',
        corpus: corpusOf({
          'own.md': ['4.2'],
        }),
        ownSections: ['4.2'],
      );

      expect(citations, hasLength(2));
      expect(citations.last.source, SectionQualifierSource.run);
      expect(citations.last.document, 'ISO/IEC 25010:2023');
      // Notably `§4.2` does exist in the citing document — inheritance is what <!-- section-cite: exhibit 4.2 -->
      // stops the second member of an external run resolving locally too.
      expect(citations.first.verdict, SectionCitationVerdict.unverifiable);
      expect(citations.last.verdict, SectionCitationVerdict.unverifiable);
    });

    test('a TomSpecs document name still wins over an adjacent designator', () {
      // Ordering matters: `.md` adjacency is checked first, so a designator
      // earlier in the line cannot capture a properly qualified citation.
      final citations = classify(
        'Derived from ISO 9241 and stated in `x.md` §2.',
        corpus: corpusOf({
          'x.md': ['2'],
        }),
      );

      expect(citations.single.source, SectionQualifierSource.leading);
      expect(citations.single.document, 'x.md');
      expect(citations.single.verdict, SectionCitationVerdict.crossDocument);
    });
  });

  group('SCC8: the exhibit exemption', () {
    /// Classifies [markdown] and reports what the markers left unconsumed.
    List<StaleSectionExemption> stale(
      String markdown, {
      required SectionCorpus corpus,
      List<String> ownSections = const [],
    }) => staleSectionExemptions(
      markdown,
      path: p.join('/docs', 'own.md'),
      citations: classify(markdown, corpus: corpus, ownSections: ownSections),
    );

    test('a named id on the marked line is excused, not resolved', () {
      // The exemption suppresses the *defect*, it does not invent a referent:
      // the verdict stays `dangling`, which is what keeps `--verbose` honest
      // about what the file actually contains.
      final citations = classify(
        'Documents write `§4.1 / §4.2`. <!-- section-cite: exhibit 4.1 4.2 -->',
        corpus: corpusOf({
          'other.md': ['4.1'],
        }),
      );

      expect(citations, hasLength(2));
      expect(
        citations.every((c) => c.verdict == SectionCitationVerdict.dangling),
        isTrue,
      );
      expect(
        citations.every((c) => c.exemption == SectionCitationExemption.exhibit),
        isTrue,
      );
      expect(citations.every((c) => c.isViolation), isFalse);
    });

    test('an id the marker does not name is still a violation', () {
      // The boundary this mechanism exists for. A file that documents the
      // convention also uses it, so a marker that swallowed its whole line
      // would hide the next real citation written beside the exhibit — which is
      // precisely the silent decay the gate is for.
      final citations = classify(
        'Documents write `§4.1`, and the rule is stated in §9.9. '
        '<!-- section-cite: exhibit 4.1 -->',
        corpus: corpusOf({
          'other.md': ['4.1'],
        }),
      );

      expect(citations, hasLength(2));
      expect(citations.first.isViolation, isFalse);
      expect(citations.last.id, '9.9');
      expect(citations.last.exemption, isNull);
      expect(citations.last.isViolation, isTrue);
    });

    test('the marker does not reach the line above or the line below', () {
      // Line scope, stated against the block machinery rather than assumed:
      // lookback for a document name crosses a soft wrap, and an exemption
      // deliberately does not.
      final citations = classify(
        'Before §4.1.\n'
        'Exhibit `§4.1`. <!-- section-cite: exhibit 4.1 -->\n'
        'After §4.1.',
        corpus: corpusOf({
          'other.md': ['4.1'],
        }),
      );

      expect(citations, hasLength(3));
      expect(citations.map((c) => c.line), [1, 2, 3]);
      expect(citations.map((c) => c.isViolation), [true, false, true]);
    });

    test('a marker inside a fence is inert', () {
      // So a file may show the marker syntax without the specimen taking
      // effect — the same reason fenced content is not scanned for citations.
      final markdown = [
        '```text',
        '<!-- section-cite: exhibit 4.1 -->',
        '```',
        'The rule is stated in §4.1.',
      ].join('\n');

      final citations = classify(markdown, corpus: corpusOf({'other.md': []}));

      expect(citations, hasLength(1));
      expect(citations.single.exemption, isNull);
      expect(citations.single.isViolation, isTrue);
      // And the specimen is not itself reported as an exemption gone stale.
      expect(stale(markdown, corpus: corpusOf({'other.md': []})), isEmpty);
    });

    test('a marker naming an id nothing on the line needs is reported stale', () {
      // The other direction of the same discipline. An exemption that outlives
      // its exhibit is a claim about the line that has stopped being true, and
      // only a checker would ever notice.
      final markdown =
          'The rule is stated in §4.1. <!-- section-cite: exhibit 4.1 4.2 -->';

      final entries = stale(
        markdown,
        corpus: corpusOf({'other.md': []}),
        ownSections: ['4.1'],
      );

      // `4.1` resolves in its own document, so the exemption has nothing to
      // excuse and is not consumed; `4.2` appears nowhere on the line at all.
      expect(entries.map((e) => e.id), ['4.1', '4.2']);
      expect(entries.every((e) => e.line == 1), isTrue);
    });

    test('a payload token that is not a section id exempts nothing', () {
      // Writing the `§` into the marker is the likely slip. It is not silently
      // repaired: the exhibit stays a violation, which reports the problem at
      // the line a reader can act on rather than at the marker.
      final citations = classify(
        'Documents write `§4.1`. <!-- section-cite: exhibit §4.1 -->',
        corpus: corpusOf({'other.md': []}),
      );

      expect(citations.map((c) => c.id), ['4.1', '4.1']);
      expect(citations.every((c) => c.isViolation), isTrue);
    });

    test('a marker in a Dart doc comment survives the lift', () {
      // Source is held to the convention through `dartDocComments`, so the
      // exemption has to travel the same road — and only inside `///`, since a
      // marker in a plain comment is not documentation.
      const source = '''
/// Shows the run rule with `§4.1 / §4.2`.
/// <!-- section-cite: exhibit 4.1 4.2 -->
class A {}
''';

      final citations = classifySectionCitations(
        dartDocComments(source),
        path: '/pkg/lib/a.dart',
        corpus: corpusOf({
          'other.md': ['4.1'],
        }),
        own: DocumentSections.parse('', path: '/pkg/lib/a.dart'),
      );

      // Both citations are on line 1 and the marker on line 2: line scope is
      // per source line, so this arrangement must *not* excuse them.
      expect(citations, hasLength(2));
      expect(citations.every((c) => c.isViolation), isTrue);

      final onOneLine = classifySectionCitations(
        dartDocComments(
          '/// Shows the run rule with `§4.1 / §4.2`. '
          '<!-- section-cite: exhibit 4.1 4.2 -->\n'
          'class A {}\n',
        ),
        path: '/pkg/lib/a.dart',
        corpus: corpusOf({
          'other.md': ['4.1'],
        }),
        own: DocumentSections.parse('', path: '/pkg/lib/a.dart'),
      );

      expect(onOneLine, hasLength(2));
      expect(onOneLine.every((c) => c.isViolation), isFalse);
    });

    test('an unconsumed exemption fails the gate as loudly as a violation', () {
      // `isClean` is the gate's single question, so both defects have to reach
      // it — a report that was "clean" with a stale marker in it would let the
      // exemption set rot while the exit code stayed green.
      final report = SectionCitationReport(
        citations: const [],
        files: const [],
        corpus: corpusOf(const {}),
        staleExemptions: const [
          StaleSectionExemption(file: '/docs/own.md', line: 1, id: '4.1'),
        ],
      );

      expect(report.violations, isEmpty);
      expect(report.isClean, isFalse);
    });
  });

  group('SCC9: the comment lift', () {
    test('a `///` inside a string literal is not a doc comment', () {
      // The case that made `test/` unlistable: a test for a doc-comment scanner
      // writes its fixtures as string literals full of `///` lines, and a line
      // scanner reads them as the containing file's own doc comments. The
      // line-scoped exhibit marker cannot excuse them either — it sits at the
      // fixture's line numbers, not the file's.
      final source = [
        'void main() {',
        "  const fixture = r'''",
        '/// A bare §4.1 that only the fixture is meant to carry.',
        "''';",
        '  print(fixture);',
        '}',
      ].join('\n');
      expect(dartDocComments(source).contains('§4.1'), isFalse);
    });

    test('a real doc comment beside a fixture is still lifted', () {
      // The other half: suppressing the literal must not suppress the file.
      final source = [
        '/// Real documentation citing `codespecs_mapping.md` §4.1.',
        'void main() {',
        "  const fixture = r'''",
        '/// A bare §9.9 inside the literal.',
        "''';",
        '  print(fixture);',
        '}',
      ].join('\n');
      final lifted = dartDocComments(source);
      expect(lifted, contains('§4.1'));
      expect(lifted.contains('§9.9'), isFalse);
    });

    test('line numbers survive the lift', () {
      final source = [
        '// a note, lifted like any other comment',
        '/// On line three, citing `codespecs_mapping.md` §4.1.',
        'class A {}',
      ].join('\n');
      final lines = dartDocComments(source).split('\n');
      expect(lines[0], 'a note, lifted like any other comment');
      expect(lines[1], contains('§4.1'));
      // Code is still blanked, which is what keeps line numbers meaningful.
      expect(lines[2], isEmpty);
    });

    test('a source that will not parse still gets the line scan', () {
      // A silent skip is the failure this gate exists to prevent, so a source
      // too broken to parse falls back rather than dropping out unreported.
      final source = [
        '/// Citing `codespecs_mapping.md` §4.1.',
        'class A { ( ) ] unparseable',
      ].join('\n');
      expect(dartDocComments(source), contains('§4.1'));
    });

    test('hashComments lifts a whole-line `#` comment', () {
      final source = [
        '#!/usr/bin/env bash',
        '# Per `codespecs_mapping.md` §4.1.',
        'echo hello',
      ].join('\n');
      final lines = hashComments(source).split('\n');
      expect(lines[1], contains('§4.1'));
      expect(lines[2], isEmpty);
    });

    test('a trailing comment after code is not lifted', () {
      // A trailing note is not documentation, and a marker inside a quoted
      // string is not a comment at all — which a line scanner cannot tell
      // apart. Requiring the marker to open the line keeps the scanner out of
      // that question entirely.
      expect(hashComments('echo "see §4.1"  # and §4.2\n').trim(), isEmpty);
      expect(slashComments('go(); // and §4.2\n').trim(), isEmpty);
    });

    test('slashComments lifts the C-family line comment', () {
      final source = [
        '// Cross-language generator (`codespecs_mapping.md` §9.2).',
        'int main() { return 0; }',
      ].join('\n');
      expect(slashComments(source), contains('§9.2'));
    });

    test('liftComments picks the lift by extension', () {
      expect(
        liftComments('a.dart', '/// Cites §4.1.\nclass A {}'),
        contains('§4.1'),
      );
      expect(liftComments('a.sh', '# Cites §4.1.\nexit 0'), contains('§4.1'));
      expect(
        liftComments('a.go', '// Cites §4.1.\nfunc main() {}'),
        contains('§4.1'),
      );
      // A `//` in a Dart file is lifted too, so the three line lifts now agree
      // about what a comment is; they differ only in the marker they read.
      expect(
        liftComments('a.dart', '// Cites §4.1.\nclass A {}'),
        contains('§4.1'),
      );
      // The C family reads its block form as well — the syntax whose absence
      // kept `tom_som_c_v0/tool` outside every gate.
      expect(
        liftComments('a.c', '/* Cites §4.1.\n * and more.\n */\nint main(){}'),
        contains('§4.1'),
      );
    });

    test('slashComments lifts a `/* … */` block across its lines', () {
      // The syntax whose absence, not any rule, kept `tom_som_c_v0/tool`
      // outside every gate: every citation in that root sits in one of these.
      const src =
          '/* Cross-language generator (SOM §19).\n'
          ' *\n'
          ' * Reads `codespecs_mapping.md` §9.2 at the same path.\n'
          ' */\n'
          'int main(void) { return 0; }\n';
      final lines = slashComments(src).split('\n');
      expect(
        lines.length,
        src.split('\n').length,
        reason: 'line numbers must survive, as for every other lift',
      );
      expect(lines[0], contains('§19'));
      expect(lines[2], contains('§9.2'));
      expect(lines[4], isEmpty, reason: 'code is not a comment');
    });

    test('a block that opens and closes on one line is lifted', () {
      expect(
        slashComments('/* Cites §4.1. */\nint x;').split('\n')[0],
        contains('§4.1'),
      );
    });

    test('code after a block close is not lifted', () {
      // The block tracker must end at `*/`, or every line after an unclosed
      // comment would be read as prose.
      final lines = slashComments(
        '/* note */\nint n = 1; // §4.1 tail\n',
      ).split('\n');
      expect(
        lines[1],
        isEmpty,
        reason:
            'a trailing comment after code is not lifted, per the '
            'whole-line rule the other lifts follow',
      );
    });

    test('isScannedSource admits the kinds these packages write', () {
      for (final ok in [
        'a.dart',
        'a.sh',
        'a.py',
        'a.yaml',
        'a.c',
        'a.go',
        'a.java',
        'a.js',
        'a.ts',
        'a.rs',
        'a.cpp',
      ]) {
        expect(isScannedSource(ok), isTrue, reason: ok);
      }
      for (final no in ['a.png', 'a.md', 'a.json', 'a.txt']) {
        expect(isScannedSource(no), isFalse, reason: no);
      }
    });
  });

  group('SCC10: generated output is not scanned', () {
    late Directory root;

    setUp(() {
      root = (Directory(
        'testlog',
      )..createSync()).createTempSync('scc10_markdown_');
      for (final relative in [
        'doc/guide.md',
        'doc/reference/terms.md',
        'build/api_doc/media/index.md',
        'build/notes.md',
      ]) {
        File(p.join(root.path, relative))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('# t\n');
      }
    });

    tearDown(() => root.deleteSync(recursive: true));

    test('SCC10-1: markdown under build/ (the generated API reference) is '
        'left out; a hand-written doc/reference/ folder is scanned', () {
      final found = listMarkdownSources(
        root.path,
      ).map((f) => p.split(p.relative(f, from: root.path)).join('/')).toList();
      expect(found, ['doc/guide.md', 'doc/reference/terms.md']);
    });
  });
}
