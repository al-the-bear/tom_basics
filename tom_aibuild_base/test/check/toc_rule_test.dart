/// `docs.toc` — the table-of-contents half of tom_core's check_doc_tocs.py
/// (MISSING, STALE, ORDER): bullet and numbered contents judged on their
/// targets, a repeated heading reached only as `-1`, the shared
/// repeated-heading page of tom_core's
/// `tom_core_kernel/test/fixtures/heading_anchor_cases.json` and its damaged
/// twin, fences, and the contents heading. The script's anchor half
/// (DANGLING, CROSS) is `links.anchor`: its self-test cases are run against
/// that rule here, so the record of what it covers is a test.
///
/// Test IDs: AIBBAS-TOC-1..8.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/toc_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// The repeated-heading page of tom_core's
/// `tom_core_kernel/test/fixtures/heading_anchor_cases.json`.
const _sharedPage = '''
# A page that repeats a section name

## Table of Contents

- [Methods](#methods)
  - [Details](#details)
- [Methods](#methods-1)
  - [Details](#details-1)

## Methods

First.

### Details

First details.

## Methods

Second, reachable only as [this](#methods-1).

### Details

Second details.
''';

List<String> _faults(String text, {List<String>? titles}) => [
  for (final f
      in titles == null ? tocFaults(text) : tocFaults(text, titles: titles))
    '${f.kind} ${f.line} ${f.target}',
];

void main() {
  test('AIBBAS-TOC-1: a bullet and a numbered contents that list every '
      'section in order are clean; entries may list deeper headings, and '
      'are judged on their target, not their label [2026-12-28]', () {
    expect(
      _faults('''
# Guide

## Table of Contents

- [Overview](#overview)
  - [Details](#details)
- [Usage](#usage)
  - [Deep](#deep)

## Overview

### Details

## Usage

#### Deep
'''),
      isEmpty,
    );
    expect(
      _faults('''
# Guide

## Table of contents

1. [Overview](#1-overview)
2) [Usage and setup](#2-usage-and-setup)

## 1. Overview

## 2. Usage and setup
'''),
      isEmpty,
    );
  });

  test('AIBBAS-TOC-2: MISSING (a section the contents do not list), STALE '
      '(an entry whose heading was reworded) and ORDER (entries that resolve, '
      'out of document order) [2026-12-28]', () {
    expect(
      _faults('''
# Guide

## Table of Contents

- [Usage](#usage)
- [Overview](#overview)
- [Old name](#old-name)

## Overview

## Usage

## New name

## Appendix
'''),
      [
        'missing 13 New name',
        'missing 15 Appendix',
        'stale 7 #old-name',
        'order 3 usage overview',
      ],
    );
  });

  test('AIBBAS-TOC-3: the shared repeated-heading page passes, and stops '
      'passing when its second entry names the first section again '
      '[2026-12-28]', () {
    expect(_faults(_sharedPage), isEmpty);
    expect(_faults(_sharedPage.replaceFirst('](#methods-1)', '](#methods)')), [
      'missing 18 Methods',
      'order 3 methods details methods details-1',
    ]);
  });

  test('AIBBAS-TOC-4: anchors are the rendered heading\'s: entities decoded, '
      'a link\'s label only, runs of spaces kept, a repeat numbered over '
      'every level; an explicit <a id> does not satisfy a contents entry '
      '[2026-12-28]', () {
    expect(
      _faults('''
# Guide

## Table of Contents

- [Setting](#tomsettingt)
- [A — B](#a--b)
- [Guide](#see-the-guide)
- [Failure keys](#failure-keys-1)
- [Anchored](#anchored)

## `TomSetting&lt;T&gt;`

## A — B

## See [the guide](guide.md)

### Failure keys

## Failure keys

<a id="anchored"></a>
'''),
      ['stale 9 #anchored'],
    );
  });

  test('AIBBAS-TOC-5: fences hold no section and no entry; a document with '
      'no contents heading, or a contents listing nothing, is not judged '
      '[2026-12-28]', () {
    expect(
      _faults('''
# Guide

## Table of Contents

- [Usage](#usage)

```markdown
- [Nowhere](#nowhere)
## Not a section
```

## Usage
'''),
      isEmpty,
    );
    expect(
      _faults('''
# Guide

```markdown
## Table of Contents

- [Nowhere](#nowhere)
```

## Usage
'''),
      isEmpty,
    );
    expect(
      _faults('# Guide\n\n## Table of Contents\n\nNone.\n\n## A\n'),
      isEmpty,
    );
    expect(_faults('# Guide\n\n## A\n\n- [x](#nowhere)\n'), isEmpty);
  });

  test('AIBBAS-TOC-6: the contents block ends at the next heading of its '
      'level; a contents heading at another level holds that level\'s '
      'headings to it; the titles are configurable, any case [2026-12-28]', () {
    expect(
      _faults('''
# Guide

## Table of Contents

- [A](#a)

## A

- [Nowhere](#nowhere)

## B
'''),
      ['missing 11 B'],
    );
    expect(
      _faults(
        '''
# Guide

### Contents

- [Usage](#usage)

## Overview

### Usage

### Details
''',
        titles: ['contents'],
      ),
      ['missing 11 Details'],
    );
  });

  group('on a repository', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_toc_');
      root = tmp.resolveSymbolicLinksSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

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
      return [
        for (final f in findings) '${f.code} ${f.file}:${f.line} ${f.evidence}',
      ];
    }

    test('AIBBAS-TOC-7: the rule reads the repository\'s Markdown, test '
        'fixtures excluded, and reports each kind under its code '
        '[2026-12-28]', () async {
      const doc =
          '# G\n\n## Table of Contents\n\n- [B](#b)\n- [Old](#old)\n'
          '- [A](#a)\n\n## A\n\n## B\n\n## C\n';
      write('repo/doc/guide.md', doc);
      write('repo/test/fixtures/guide.md', doc);
      expect(await run(const TocRule()), [
        'docs.toc.missing repo/doc/guide.md:13 C',
        'docs.toc.stale repo/doc/guide.md:6 #old',
        'docs.toc.order repo/doc/guide.md:3 b a',
      ]);
      expect(
        await run(const TocRule(), {
          'headings': ['Contents'],
        }),
        isEmpty,
      );
    });

    test('AIBBAS-TOC-8: the anchor half is links.anchor: check_doc_tocs.py\'s '
        'CROSS self-test cases and a DANGLING body link; it also judges '
        'contents entries, and an <a id> written inside a fenced block defines '
        'no anchor, as in the script [2026-12-28]', () async {
      write('repo/doc/guide.md', '''
# Guide
## Layering and dependency arrows
<a id="a-green-run"></a>
Text.
## Repeated
## Repeated
```
## Not a heading
<a id="not-an-anchor"></a>
```
''');
      write('repo/doc/source.md', '''
# Source

## Table of Contents

- [Gone](#gone)

## Here

[a](guide.md#layering-and-dependency-arrows)
[b](guide.md#layering-and-dependancy-arrows)
[c](guide.md#a-green-run)
[d](guide.md#repeated-1)
[e](guide.md#not-a-heading)
[f](guide.md#not-an-anchor)
`[g](guide.md#nowhere)`
[h](absent.md#nowhere)
[i](https://example.com/a.md#nowhere)
[j](#here) [k](#nowhere)
''');
      expect(await run(const AnchorLinkRule()), [
        'links.anchor repo/doc/source.md:5 #gone',
        'links.anchor repo/doc/source.md:10 guide.md#layering-and-dependancy-arrows',
        'links.anchor repo/doc/source.md:13 guide.md#not-a-heading',
        'links.anchor repo/doc/source.md:14 guide.md#not-an-anchor',
        'links.anchor repo/doc/source.md:18 #nowhere',
      ]);
      expect(await run(const TocRule()), [
        'docs.toc.missing repo/doc/source.md:7 Here',
        'docs.toc.stale repo/doc/source.md:5 #gone',
      ]);
    });
  });
}
