/// The Markdown reader of the snapshot (`markdown(path)`): headings, links
/// and code blocks with their lines, nothing read inside code, anchors as
/// GitHub writes them, parsed once per batch.
///
/// Test IDs: AIBBAS-MD-1..3.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

const _doc = '''
# Title #

Text with [a link](doc/a.md#part "title"), an ![image](img/x.png),
`[not a link](code.md)` and <https://example.com/x>.

[ref]: https://example.com/ref

~~~yaml
# not a heading
key: [not](a-link.md)
~~~

## Usage
## Usage

```dart
void main() {}
```

    ##### four spaces in: indented code, no heading
''';

void main() {
  test('AIBBAS-MD-1: headings, links (inline, image, autolink, reference) '
      'and fenced code blocks with their lines; nothing inside code '
      '[2026-12-22]', () {
    final md = MarkdownOutline.parse(_doc);
    expect(
      md.headings.map((MarkdownHeading h) => '${h.level} ${h.text} ${h.line}'),
      ['1 Title 1', '2 Usage 13', '2 Usage 14'],
    );
    expect(
      md.links.map(
        (MarkdownLink l) => '${l.text}|${l.target}|${l.line}|${l.image}',
      ),
      [
        'a link|doc/a.md#part|3|false',
        'image|img/x.png|3|true',
        '|https://example.com/x|4|false',
        'ref|https://example.com/ref|6|false',
      ],
    );
    expect(
      md.codeBlocks.map((MarkdownCodeBlock b) => '${b.language} ${b.line}'),
      ['yaml 8', 'dart 16'],
    );
    expect(md.codeBlocks.first.text, '# not a heading\nkey: [not](a-link.md)');
    final link = md.links.first;
    expect(link.path, 'doc/a.md');
    expect(link.anchor, 'part');
    expect(link.isExternal, isFalse);
    expect(md.links[2].isExternal, isTrue);
  });

  test('AIBBAS-MD-2: anchors as GitHub writes them, a repeated heading '
      'numbered [2026-12-22]', () {
    final md = MarkdownOutline.parse(_doc);
    expect(md.anchors, {'title', 'usage', 'usage-1'});
    expect(
      markdownAnchor('Build, Clean — Per Nature'),
      'build-clean--per-nature',
    );
    expect(md.heading('Usage')!.line, 13);
    expect(md.heading('None'), isNull);
    final unclosed = MarkdownOutline.parse('```\ncode\n# still code\n');
    expect(unclosed.headings, isEmpty);
    expect(unclosed.codeBlocks.single.text, 'code\n# still code\n');
  });

  test('AIBBAS-MD-3: the snapshot parses a document once per batch; a '
      'missing one is null [2026-12-22]', () {
    final dir = Directory.systemTemp.createTempSync('aibb_md_');
    try {
      File('${dir.path}/a.md').writeAsStringSync('# A\n');
      final snapshot = ScopeSnapshot(
        tomRoot: dir.path,
        scopePath: '',
        files: const ['a.md'],
      );
      final first = snapshot.markdown('a.md');
      expect(first!.headings.single.text, 'A');
      expect(identical(snapshot.markdown('a.md'), first), isTrue);
      expect(snapshot.markdown('none.md'), isNull);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
