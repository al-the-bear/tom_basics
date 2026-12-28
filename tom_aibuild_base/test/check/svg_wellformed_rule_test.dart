/// `files.svg-wellformed` — tom_core's check_figure_wellformed.py: every
/// SVG is well-formed XML as ElementTree (expat, namespace-aware) reads it.
/// The historical fault (`--` inside the description comment of
/// `advanced_09_grade_data_path.svg`) beside its em-dash twin, then each
/// well-formedness rule with a fault and a control; every verdict of the
/// table was checked against ElementTree when the rule was written.
///
/// Test IDs: AIBBAS-SVG-1..6.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/svg_wellformed_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

const _open = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">';

XmlWellFormednessError? _check(String text) =>
    xmlWellFormednessError(utf8.encode(text));

void main() {
  test('AIBBAS-SVG-1: the historical fault: `--` inside the opening '
      'description comment is reported at its line with the hint; the same '
      'comment with an em dash is clean [2026-12-28]', () {
    const figure =
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '$_open\n'
        '<!-- The grade data path -- from the field to the report. -->\n'
        '<rect width="1" height="1"/>\n'
        '</svg>\n';
    final error = _check(figure);
    expect(error, isNotNull);
    expect(error!.line, 3);
    expect(error.doubleHyphenInComment, isTrue);
    expect(_check(figure.replaceFirst(' -- ', ' — ')), isNull);
  });

  test('AIBBAS-SVG-2: structure: one root, tags that nest and match, only '
      'comments, processing instructions and white space around the root '
      '[2026-12-28]', () {
    final cases = {
      '$_open<rect width="1" height="1"/></svg>': false,
      '$_open</svg>\n<!-- c -->\n<?pi x?>\n': false,
      '$_open<g></g  ></svg>': false,
      '$_open<g><rect/></svg>': true,
      '$_open<g></rect></svg>': true,
      '$_open<g>': true,
      '$_open</svg><svg/>': true,
      '$_open</svg>junk': true,
      'x$_open</svg>': true,
      '': true,
      '$_open<1rect/></svg>': true,
      '$_open<text>a < b</text></svg>': true,
      '$_open</svg><!DOCTYPE svg>': true,
      '<svg xmlns="u"><g data-été="1"/></svg>': false,
    };
    for (final MapEntry(key: text, value: faulty) in cases.entries) {
      expect(_check(text) != null, faulty, reason: text);
    }
  });

  test('AIBBAS-SVG-3: attributes quoted, separated, not repeated (also after '
      'namespace expansion), no `<` in a value; every prefix bound, `xml` '
      'bound, no prefix unbound [2026-12-28]', () {
    final cases = {
      '<svg xmlns="u" width="1" width="2"/>': true,
      '<svg xmlns="u" width=1/>': true,
      '<svg xmlns="u" title="a<b"/>': true,
      '<svg xmlns="u" width="1"height="2"/>': true,
      '$_open<use xlink:href="#a"/></svg>': true,
      '<svg xmlns="u" xmlns:xlink="x"><use xlink:href="#a"/></svg>': false,
      '<svg:svg/>': true,
      '$_open<text xml:space="preserve">x</text></svg>': false,
      '<svg xmlns:a="u" xmlns:b="u" a:x="1" b:x="2"/>': true,
      '<svg xmlns:a=""/>': true,
      '<svg xmlns="u"><g xmlns=""/></svg>': false,
    };
    for (final MapEntry(key: text, value: faulty) in cases.entries) {
      expect(_check(text) != null, faulty, reason: text);
    }
  });

  test('AIBBAS-SVG-4: references, character data, comments, CDATA, '
      'processing instructions and the XML declaration [2026-12-28]', () {
    final cases = {
      '<?xml version="1.0" encoding="UTF-8"?>\n$_open</svg>': false,
      '\n<?xml version="1.0"?>$_open</svg>': true,
      '<?xml encoding="UTF-8"?><svg/>': true,
      '<!-- A figure — described -->\n$_open<!-- x --></svg>': false,
      '$_open<!-- x ---></svg>': true,
      '$_open<text>A & B</text></svg>': true,
      '$_open<text>&lt;&gt;&amp;&apos;&quot;&#169;&#xA9;</text></svg>': false,
      '$_open<text>&nbsp;</text></svg>': true,
      '<!DOCTYPE svg [<!ENTITY ns "http://x">]>\n'
              '$_open<text>&ns;</text></svg>':
          false,
      '<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" '
              '"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">\n'
              '$_open<text>&nbsp;</text></svg>':
          true,
      '$_open<text>&#0;</text></svg>': true,
      '$_open<text>a ]]> b</text></svg>': true,
      '$_open<style><![CDATA[ a > b && c ]]></style></svg>': false,
      '$_open<style><![CDATA[ a </style></svg>': true,
      '$_open<text>\u0001</text></svg>': true,
      '$_open<?foo bar?></svg>': false,
      '$_open<?xml-stylesheet href="a"?><?XML x?></svg>': true,
    };
    for (final MapEntry(key: text, value: faulty) in cases.entries) {
      expect(_check(text) != null, faulty, reason: text);
    }
  });

  test('AIBBAS-SVG-5: encodings: a UTF-8 byte-order mark, UTF-16 with its '
      'mark and a declared ISO-8859-1 decode; invalid UTF-8 does not '
      '[2026-12-28]', () {
    final body = utf8.encode('$_open</svg>');
    expect(xmlWellFormednessError([0xEF, 0xBB, 0xBF, ...body]), isNull);
    final utf16 = <int>[0xFF, 0xFE];
    for (final unit in '$_open</svg>'.codeUnits) {
      utf16.addAll([unit & 0xFF, unit >> 8]);
    }
    expect(xmlWellFormednessError(utf16), isNull);
    expect(
      xmlWellFormednessError([
        ...latin1.encode('<?xml version="1.0" encoding="ISO-8859-1"?>'),
        ...body.sublist(0, body.length - 6),
        ...latin1.encode('<text>é</text></svg>'),
      ]),
      isNull,
    );
    expect(
      xmlWellFormednessError([
        ...utf8.encode('$_open\n<text>'),
        0xFF,
        ...utf8.encode('</text></svg>'),
      ])?.line,
      2,
    );
  });

  group('on a repository', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_svg_');
      root = tmp.resolveSymbolicLinksSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    void git(List<String> args) {
      final r = Process.runSync('git', [
        '-c',
        'user.name=t',
        '-c',
        'user.email=t@t',
        ...args,
      ], workingDirectory: p.join(root, 'repo'));
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    Future<List<String>> run([Map<String, Object?> settings = const {}]) async {
      const rule = SvgWellformedRule();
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
      return [for (final f in findings) '${f.code} ${f.file}:${f.line}'];
    }

    test('AIBBAS-SVG-6: the rule judges the tracked SVGs of the repository '
        '(an untracked one is not read), test fixtures excluded, other '
        'files only when `files` names them [2026-12-28]', () async {
      write('repo/assets/ok.svg', '$_open</svg>\n');
      write('repo/assets/broken.svg', '$_open\n<!-- a -- b -->\n</svg>\n');
      write('repo/test/fixtures/broken.svg', '<svg>');
      write('repo/assets/data.xml', '<a>');
      write('repo/README.md', '<svg>\n');
      expect(await run(), [
        'files.svg-wellformed.malformed repo/assets/broken.svg:2',
      ]);
      expect(
        await run({
          'files': ['**.svg', '**.xml'],
        }),
        [
          'files.svg-wellformed.malformed repo/assets/broken.svg:2',
          'files.svg-wellformed.malformed repo/assets/data.xml:1',
        ],
      );
      git(['init', '-q']);
      git(['add', 'assets/ok.svg', 'test/fixtures/broken.svg']);
      expect(await run(), isEmpty);
      expect(await run({'exclude': <String>[]}), [
        'files.svg-wellformed.malformed repo/test/fixtures/broken.svg:1',
      ]);
    });
  });
}
