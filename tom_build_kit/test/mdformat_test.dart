// BK-MDFMT: `buildkit :mdformat` — the workspace's Markdown in one layout
// that the workspace's markdownlint configuration accepts, with the
// workspace's own document forms kept. BK-MDFMT-1..9 call the formatter,
// 10..12 the file walk, 13 the real executable, 14 markdownlint itself (when
// `npx markdownlint-cli2` is on the PATH), 15..16 tables in list items,
// 17 pipes in a table cell's code span, 18..19 a `+ ` line inside prose
// (reported, kept).
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/src/mdformat/md_format.dart';
import 'package:tom_build_kit_base/src/mdformat/md_format_files.dart';
import 'package:tom_build_kit_base/src/v2/executors/mdformat_executor.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'helpers/dart_script.dart';


/// Every form the formatter must keep, written as a formatted file is.
const _forms = r'''
<!-- docspec: sample_doc/1 -->
# Sample <!--[SMP]-->

<!-- markdownlint-disable-next-line MD036 -->
The design follows `codespecs_mapping.md § 6.2`, todo `cslint1_alop-codespecs-docs-markdownlint` and OE-12, in a line far longer than any wrap width would allow, and stays one line.

## Review <!--[SMP-REV]-->

Text with {++added++}, {--removed--}, {~~old~>new~~} and {==marked==}{>>why<<}.

> **❓ BQ-81 — limit:** Which limit holds?
> - (a) 100 EUR
> - **(b) 150 EUR**
>
> *Recommendation:* (b)
> **Answer:**

> ⬆️ **C-12** (alice, 2026-12-17T10:00+01:00): a comment block.

| Field | Value |
| :--- | ---: |
| limit | 150<br>EUR |
| pipe | `a \| b` |
| empty | |

```yaml
key:   value
nested:
    - item
```

- a list item
  continued
- another

1. first
2. second
''';

String _fmt(String s) => formatMarkdown(s);

void main() {
  group('the layout', () {
    test('BK-MDFMT-1: tables in the compact style, alignment kept, missing '
        'cells filled, a blank line around them [2026-12-17]', () {
      const source =
          'Text\n'
          '|Name|  Kind  |Note|\n'
          '|:----|-----:|:--:|\n'
          '|a| b |\n'
          '|  x  |y|z|\n'
          'After.\n';
      expect(
        _fmt(source),
        'Text\n'
        '\n'
        '| Name | Kind | Note |\n'
        '| :--- | ---: | :---: |\n'
        '| a | b | |\n'
        '| x | y | z |\n'
        '\n'
        'After.\n',
      );
    });

    test('BK-MDFMT-2: escaped pipes and <br> stay in their cell; a table in a '
        'blockquote keeps its prefix [2026-12-17]', () {
      expect(
        _fmt('| a | b |\n|---|---|\n| `x \\| y` | 1<br>2 |\n'),
        '| a | b |\n| --- | --- |\n| `x \\| y` | 1<br>2 |\n',
      );
      expect(
        _fmt('> |a|b|\n> |-|-|\n> |1|2|\n'),
        '> | a | b |\n> | --- | --- |\n> | 1 | 2 |\n',
      );
    });

    test('BK-MDFMT-3: a blank line around headings and fences; a bare fence '
        'gets `text`; runs of blank lines become one [2026-12-17]', () {
      expect(
        _fmt('# T\nText\n## S\n```\ncode\n```\nMore\n\n\n\nEnd\n'),
        '# T\n\nText\n\n## S\n\n```text\ncode\n```\n\nMore\n\nEnd\n',
      );
    });

    test('BK-MDFMT-4: `-` list markers with one space, a blank line before a '
        'list under a paragraph; a thematic break stays [2026-12-17]', () {
      expect(
        _fmt('Intro:\n* one\n+   two\n  * nested\n\n* * *\n'),
        'Intro:\n\n- one\n- two\n  - nested\n\n* * *\n',
      );
    });

    test('BK-MDFMT-5: rendering is kept: `2.` under a paragraph line stays '
        'text, a continuation line does not loosen its list [2026-12-17]', () {
      const paragraph = 'In the year\n2026. it rained.\n';
      expect(_fmt(paragraph), paragraph);
      const tight = '- one\n  more\n- two\nlazy line\n- three\n';
      expect(_fmt(tight), tight);
    });

    test('BK-MDFMT-6: trailing whitespace goes, a two-space hard break stays '
        'where it breaks a line; one newline at the end [2026-12-17]', () {
      expect(
        _fmt('Line one  \nLine two\t \nLast  \n\n\n'),
        'Line one  \nLine two\nLast\n',
      );
      expect(_fmt('Break  \n```\nx\n```\n'), 'Break\n\n```text\nx\n```\n');
    });
  });

  group('tables in list items', () {
    test('BK-MDFMT-15: a table that continues a list item keeps its '
        'indentation and is normalised inside it; a table at the margin is '
        'not indented [2026-12-26]', () {
      const source =
          '- **Carried commits**, in order:\n'
          '\n'
          '  |Commit|Subject|Why|\n'
          '  |---|:--|---|\n'
          '  | `abc` |x|\n'
          '    | `def` | y | z |\n'
          '\n'
          '- Next item.\n'
          '\n'
          'Text at the margin.\n'
          '\n'
          ' |a|b|\n'
          ' |-|-|\n'
          ' |1|2|\n';
      expect(
        _fmt(source),
        '- **Carried commits**, in order:\n'
        '\n'
        '  | Commit | Subject | Why |\n'
        '  | --- | :--- | --- |\n'
        '  | `abc` | x | |\n'
        '  | `def` | y | z |\n'
        '\n'
        '- Next item.\n'
        '\n'
        'Text at the margin.\n'
        '\n'
        '| a | b |\n'
        '| --- | --- |\n'
        '| 1 | 2 |\n',
      );
    });

    test('BK-MDFMT-16: a formatted list-nested table is left as it is, also '
        'in a numbered item and in a blockquote [2026-12-26]', () {
      const nested =
          '1. Step one:\n'
          '\n'
          '   | a | b |\n'
          '   | --- | --- |\n'
          '   | 1 | 2 |\n'
          '\n'
          '2. Step two.\n';
      expect(_fmt(nested), nested);
      const quoted =
          '> - item:\n'
          '>\n'
          '>   | a | b |\n'
          '>   | --- | --- |\n';
      expect(_fmt(quoted), quoted);
    });
  });

  group('the forms kept', () {
    test('BK-MDFMT-7: a formatted file with every workspace form is left as '
        'it is: DocSpecs line and heading ids, comments, review notation, '
        'citations, fence contents [2026-12-17]', () {
      expect(_fmt(_forms), _forms);
    });

    test('BK-MDFMT-8: front matter, multi-line HTML comments and fence '
        'contents are copied byte for byte [2026-12-17]', () {
      const source =
          '---\ntitle:  x  \n---\n'
          '<!--\n|a|b|\n|-|-|\n-->\n'
          '~~~dart\n* not a list   \n|a|b|\n|-|-|\n\n\n~~~\n';
      final out = _fmt(source);
      expect(out, contains('---\ntitle:  x  \n---\n'));
      expect(out, contains('<!--\n|a|b|\n|-|-|\n-->'));
      expect(out, contains('~~~dart\n* not a list   \n|a|b|\n|-|-|\n\n\n~~~'));
    });

    test('BK-MDFMT-9: idempotent, and linear: a 200,000-line file formats '
        'in seconds [2026-12-17]', () {
      final big = StringBuffer();
      for (var i = 0; i < 20000; i++) {
        big.write(
          '## Section $i\nText $i  \n|a|b|\n|-|-|\n|$i|x|\n* item\n'
          '```\ncode\n```\n',
        );
      }
      final watch = Stopwatch()..start();
      final once = _fmt(big.toString());
      watch.stop();
      expect(_fmt(once), once);
      expect(_fmt(_forms), _fmt(_fmt(_forms)));
      expect(
        watch.elapsed,
        lessThan(const Duration(seconds: 10)),
        reason:
            '${'\n'.allMatches(big.toString()).length} lines took '
            '${watch.elapsedMilliseconds} ms',
      );
    });
  });

  group('the files', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('bk_mdformat_'));
    tearDown(() => root.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(root.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    String read(String rel) => File(p.join(root.path, rel)).readAsStringSync();

    test('BK-MDFMT-10: a walk formats the Markdown and leaves out hidden '
        'folders, build output, ztmp, generated docs and renditions '
        '[2026-12-17]', () {
      const raw = '# T\nText\n';
      for (final f in [
        'doc/guide.md',
        '.hidden/a.md',
        'build/a.md',
        'node_modules/a.md',
        'ztmp/a.md',
        'testlog/a.md',
        'generated-doc/a.md',
        'doc/x.tomspecs.md',
        'doc/x.readable.md',
      ]) {
        write(f, raw);
      }
      final report = formatMarkdownFiles(const [], workingDirectory: root.path);
      expect(report.files.map((f) => f.path), [p.join('doc', 'guide.md')]);
      expect(read('doc/guide.md'), '# T\n\nText\n');
      for (final f in [
        'build/a.md',
        'generated-doc/a.md',
        'doc/x.tomspecs.md',
      ]) {
        expect(read(f), raw, reason: f);
      }
    });

    test('BK-MDFMT-11: --check writes nothing; --exclude leaves files out; a '
        'generated file named explicitly is skipped with its reason '
        '[2026-12-17]', () {
      write('a.md', '# T\nText\n');
      write('legacy/b.md', '# T\nText\n');
      write('r.tomspecs.md', '# T\nText\n');
      final report = formatMarkdownFiles(
        const ['.'],
        workingDirectory: root.path,
        check: true,
        exclude: const ['legacy/**'],
      );
      expect(report.changed.map((f) => f.path), ['a.md']);
      expect(read('a.md'), '# T\nText\n');
      final named = formatMarkdownFiles(const [
        'r.tomspecs.md',
      ], workingDirectory: root.path);
      expect(named.skipped.single.skipped, contains('generated'));
      expect(read('r.tomspecs.md'), '# T\nText\n');
      expect(
        () =>
            formatMarkdownFiles(const ['nope.md'], workingDirectory: root.path),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('BK-MDFMT-12: a walk leaves out the forks, upstream clones and AI '
        'state repos.yaml lists, and enters the code repositories '
        '[2026-12-17]', () {
      write('repos.yaml', '''
version: 2
root: {url: git@github.com:x/root.git, branch: main, description: "root"}
repos:
  - {path: code, url: git@github.com:x/code.git, kind: code, branch: main, description: "c"}
  - {path: forks/f, url: git@github.com:x/f.git, kind: fork, branch: main, description: "f"}
''');
      for (final repo in ['code', 'forks/f']) {
        Directory(p.join(root.path, repo, '.git')).createSync(recursive: true);
        write('$repo/README.md', '# R\nText\n');
      }
      final report = formatMarkdownFiles(const [], workingDirectory: root.path);
      expect(report.files.map((f) => f.path), [p.join('code', 'README.md')]);
      expect(read('forks/f/README.md'), '# R\nText\n');
      // Named explicitly, a fork's file is formatted.
      formatMarkdownFiles(const [
        'forks/f/README.md',
      ], workingDirectory: root.path);
      expect(read('forks/f/README.md'), '# R\n\nText\n');
    });

    test('BK-MDFMT-13: the executable: --check lists and exits 1, a run '
        'formats and exits 0, a missing path exits 2 [2026-12-17]', () async {
      write('a.md', '# T\nText\n');
      Future<ProcessResult> run(List<String> args) => Process.run(
        Platform.resolvedExecutable,
        [...dartScriptArgs(buildkitScript), ':mdformat', ...args],
        workingDirectory: root.path,
      );
      final check = await run(['--check']);
      expect(check.exitCode, 1, reason: '${check.stdout}${check.stderr}');
      expect('${check.stdout}', contains('not formatted a.md'));
      expect(read('a.md'), '# T\nText\n');
      final formatted = await run(['a.md']);
      expect(formatted.exitCode, 0, reason: '${formatted.stderr}');
      expect(read('a.md'), '# T\n\nText\n');
      expect((await run(['--check'])).exitCode, 0);
      expect((await run(['missing.md'])).exitCode, 2);
    });

    test('BK-MDFMT-14: markdownlint with the workspace configuration reports '
        'nothing on a formatted file [2026-12-17]', () async {
      final config = _workspaceConfig();
      if (config == null) {
        markTestSkipped('no .markdownlint-cli2.yaml above the package');
        return;
      }
      const unformatted =
          '# Title\nIntro text\n|a|b|\n|:-|-:|\n|1|2|\n'
          '* one\n+ two\n```\ncode\n```\nEnd  \n\n\n';
      write('forms.md', _forms);
      write('raw.md', formatMarkdown(unformatted));
      final ProcessResult lint;
      try {
        lint = await Process.run(
          'npx',
          [
            '--no-install',
            'markdownlint-cli2',
            '--config',
            config,
            'forms.md',
            'raw.md',
          ],
          workingDirectory: root.path,
          runInShell: true,
        );
      } on ProcessException {
        markTestSkipped('npx is not on the PATH');
        return;
      }
      final output = '${lint.stdout}${lint.stderr}';
      if (output.contains('could not determine executable') ||
          output.contains('command not found') ||
          output.contains('npx canceled due to missing packages')) {
        markTestSkipped('markdownlint-cli2 is not installed');
        return;
      }
      expect(lint.exitCode, 0, reason: output);
    });
  });

  group('pipes in code spans and `+ ` lines', () {
    test('BK-MDFMT-17: a code span in a table cell keeps its pipes, written '
        'as `\\|`; an escaped pipe and a lone backtick stay [2026-12-28]', () {
      const source =
          '| ID | Condition | Note |\n'
          '| --- | --- | --- |\n'
          '| G1 | `!named.containsKey(p) || named[p] == null` | '
          '`(maxLines == null) || (maxLines >= minLines)` |\n'
          '| G2 | `a \\| b` | x |\n'
          '| G3 | a ` b | c |\n';
      const expected =
          '| ID | Condition | Note |\n'
          '| --- | --- | --- |\n'
          '| G1 | `!named.containsKey(p) \\|\\| named[p] == null` | '
          '`(maxLines == null) \\|\\| (maxLines >= minLines)` |\n'
          '| G2 | `a \\| b` | x |\n'
          '| G3 | a ` b | c |\n';
      expect(_fmt(source), expected);
      expect(_fmt(expected), expected, reason: 'a second run changes nothing');
      expect(
        _fmt('| a |\n| --- |\n| ``x | `y` | z`` |\n'),
        '| a |\n| --- |\n| ``x \\| `y` \\| z`` |\n',
        reason: 'a double-backtick span holds single backticks',
      );
    });

    test(
      'BK-MDFMT-18: a `+ ` line right under prose is kept and reported; a '
      '`+` item after a blank line or another item is a list [2026-12-28]',
      () {
        const prose =
            'The shutter\n  + 38 px padding of the bar.\n\n'
            '- Row(Icon\n    + SizedBox + Text(title)) in the header.\n';
        final result = formatMarkdownWithFindings(prose);
        expect(result.text, prose, reason: 'the lines are left as they are');
        expect([for (final f in result.findings) f.line], [2, 5]);
        expect(result.findings.first.message, contains('`+ `'));
        final list = formatMarkdownWithFindings('Intro\n\n+ one\n+ two\n');
        expect(list.text, 'Intro\n\n- one\n- two\n');
        expect(list.findings, isEmpty);
        expect(
          formatMarkdownWithFindings('Intro:\n* one\n+   two\n').findings,
          isEmpty,
        );
      },
    );

    test('BK-MDFMT-19: the command lists each finding with file and line and '
        'fails, also when it formats [2026-12-28]', () async {
      final root = Directory.systemTemp.createTempSync('bk_mdformat_plus_');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = File(p.join(root.path, 'a.md'))
        ..writeAsStringSync('# T\nText\nsome\n+ more text\n');
      final report = formatMarkdownFiles(
        [file.path],
        workingDirectory: root.path,
        check: true,
      );
      expect(report.findings.single.$2.line, 4);
      for (final check in [true, false]) {
        final out = StringBuffer();
        final result = await MdformatExecutor(out: out).executeWithoutTraversal(
          CliArgs(
            positionalArgs: [file.path],
            extraOptions: {if (check) 'check': true},
          ),
        );
        expect(result.success, isFalse, reason: '$out');
        expect('$out', contains('a.md:4:'));
      }
      expect(file.readAsStringSync(), '# T\n\nText\nsome\n+ more text\n');
    });
  });
}

/// The workspace's `.markdownlint-cli2.yaml`, the nearest above the package.
String? _workspaceConfig() {
  var dir = Directory.current.absolute.path;
  while (true) {
    final file = File(p.join(dir, '.markdownlint-cli2.yaml'));
    if (file.existsSync()) return file.path;
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}
