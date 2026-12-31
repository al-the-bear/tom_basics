/// The Markdown link library (`lib/src/check/markdown_links.dart`), behind
/// `buildkit :md-links` and `:md-relink`: the links of a file listed with
/// their verdicts — the same `links.dead` and `links.anchor` report, checked
/// on one fixture — and links moved by mapping (tom_specs checksplit9).
///
/// Test IDs: AIBBAS-MDL-1..9.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_mdl_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  group('readMdLinks', () {
    test('AIBBAS-MDL-1: local inline links only — no URL, bare anchor, '
        'rooted path, code span or fenced code [2026-12-31]', () {
      write('b.md', '# B\n');
      final a = write(
        'a.md',
        '[b](b.md) [web](https://x.org) [here](#top) [abs](/etc/x.md)\n'
            '`[code](c.md)`\n```\n[fenced](d.md)\n```\n[gone](gone.md)\n',
      );
      final links = readMdLinks(a);
      expect(
        [for (final l in links) '${l.line} ${l.target} ${l.dead}'],
        ['1 b.md null', '6 gone.md noFile'],
      );
    });

    test('AIBBAS-MDL-2: an anchor is judged as links.anchor judges it: a '
        'heading slug without case, an HTML id, a DocSpecs id, a numbered '
        'duplicate heading [2026-12-31]', () {
      write(
        'b.md',
        '# Intro Text\n\n## Same\n\n## Same\n\n<a id="ov-x"></a>\n\n'
            '## Item <!--[FRE-REQU-3]-->\n',
      );
      final a = write(
        'a.md',
        '[1](b.md#intro-text) [2](b.md#Intro-Text) [3](b.md#same-1) '
            '[4](b.md#ov-x) [5](b.md#fre-requ-3) [6](b.md#nope)\n',
      );
      expect(
        [for (final l in readMdLinks(a)) l.dead],
        [null, null, null, null, null, 'noAnchor'],
      );
    });

    test('AIBBAS-MDL-3: a percent-encoded target resolves decoded; a link '
        'to a folder is no dead link [2026-12-31]', () {
      write('my doc.md', '# D\n');
      Directory(p.join(root, 'folder')).createSync();
      final a = write('a.md', '[d](my%20doc.md) [f](folder/)\n');
      expect(readMdLinks(a).map((l) => l.dead), [null, null]);
    });

    test('AIBBAS-MDL-4: the verdicts are the ones links.dead and links.anchor '
        'report on the same files [2026-12-31]', () async {
      write('b.md', '# Title\n\n<a id="k"></a>\n');
      write(
        'a.md',
        '[ok](b.md) [gone](gone.md) [anchor](b.md#title) [id](b.md#k) '
            '[bad](b.md#missing)\n',
      );
      final snapshot = ScopeSnapshot(
        tomRoot: root,
        scopePath: '',
        files: const ['a.md', 'b.md'],
      );
      Future<Set<String>> faults(CheckRule rule) async => {
        for (final f in await rule.check(
          RuleContext(
            scope: const RuleScope(RuleRunClass.repository, ''),
            parameters: {
              for (final x in rule.parameters) x.name: x.defaultValue,
            },
            snapshot: snapshot,
          ),
        ))
          '${f.line} ${f.evidence}',
      };
      final dead = await faults(const DeadLinkRule());
      final anchor = await faults(const AnchorLinkRule());
      final links = readMdLinks(File(p.join(root, 'a.md')));
      expect({
        for (final l in links)
          if (l.dead == 'noFile') '${l.line} ${l.target}',
      }, dead);
      expect({
        for (final l in links)
          if (l.dead == 'noAnchor') '${l.line} ${l.target}#${l.anchor}',
      }, anchor);
      expect(dead, isNotEmpty);
      expect(anchor, isNotEmpty);
    });
  });

  group('relinkMarkdown', () {
    test('AIBBAS-MDL-5: <name>=<location> moves every link to that name, '
        'written relative to the holding file, the anchor kept '
        '[2026-12-31]', () {
      final a = write('copy/a.md', '[b](b.md#sec) [c](c.md)\n');
      final changes = <MdRelinked>[];
      final (text, n) = relinkMarkdown(a, a.readAsStringSync(), [
        MdRelinkMapping.parse('b.md=${p.join(root, 'docs/b.md')}'),
      ], changes: changes);
      expect(n, 1);
      expect(text, '[b](../docs/b.md#sec) [c](c.md)\n');
      expect(changes.single, (line: 1, from: 'b.md', to: '../docs/b.md'));
    });

    test('AIBBAS-MDL-6: <old-location>/<name>=<location> moves only the '
        'links that resolve to that file [2026-12-31]', () {
      final a = write('x/a.md', '[here](b.md) [there](../y/b.md)\n');
      final (text, n) = relinkMarkdown(a, a.readAsStringSync(), [
        MdRelinkMapping.parse(
          '${p.join(root, 'y/b.md')}=${p.join(root, 'z/b.md')}',
        ),
      ]);
      expect(n, 1);
      expect(text, '[here](b.md) [there](../z/b.md)\n');
    });

    test('AIBBAS-MDL-7: a target keeps its spelling of spaces and its '
        'trailing slash; fenced code is not touched; an unchanged link is no '
        'change [2026-12-31]', () {
      final a = write(
        'a.md',
        '[d](my%20doc.md) [f](old/)\n```\n[d](my%20doc.md)\n```\n'
            '[same](new/b.md)\n',
      );
      final (text, n) = relinkMarkdown(a, a.readAsStringSync(), [
        MdRelinkMapping.parse('my doc.md=${p.join(root, 'new/my doc.md')}'),
        MdRelinkMapping.move(p.join(root, 'old'), p.join(root, 'moved')),
        MdRelinkMapping.parse('b.md=${p.join(root, 'new/b.md')}'),
      ]);
      expect(n, 2);
      expect(
        text,
        '[d](new/my%20doc.md) [f](moved/)\n```\n[d](my%20doc.md)\n```\n'
        '[same](new/b.md)\n',
      );
    });

    test('AIBBAS-MDL-8: with movedTo the links are written for the place the '
        'text moves to [2026-12-31]', () {
      final a = write('a.md', '[b](docs/b.md)\n');
      final (text, n) = relinkMarkdown(a, a.readAsStringSync(), [
        MdRelinkMapping.move(
          p.join(root, 'docs/b.md'),
          p.join(root, 'docs/b.md'),
        ),
      ], movedTo: File(p.join(root, 'step/round/a.md')));
      expect(n, 1);
      expect(text, '[b](../../docs/b.md)\n');
    });

    test('AIBBAS-MDL-9: a mapping that is no <name>=<location> is refused; '
        'markdownFiles takes files and folders, sorted [2026-12-31]', () {
      expect(() => MdRelinkMapping.parse('b.md'), throwsFormatException);
      expect(() => MdRelinkMapping.parse('=x'), throwsFormatException);
      write('f/z.md', '');
      write('f/sub/a.md', '');
      write('f/n.txt', '');
      final single = write('one.md', '');
      expect(
        [
          for (final f in markdownFiles([p.join(root, 'f'), single.path]))
            p.relative(f.path, from: root),
        ],
        ['f/sub/a.md', 'f/z.md', 'one.md'],
      );
    });
  });
}
