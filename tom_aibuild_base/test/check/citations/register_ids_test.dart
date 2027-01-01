import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// A minimal register document with the shape of the TomSpecs editor
/// specification's Open-Ends Register.
const _register = '''
# Some Specification

## 21. Something Else

Prose that mentions nothing.

## 22. Open-Ends Register (`OE-` ids)

Lead-in prose citing `OE-1` so the reader knows what a row looks like.

| Id | What it names | State |
| --- | --- | --- |
| `OE-1` | The first thing. | shipped |
| `OE-1a` | A sub-item of the first thing. | open — CS-15 |
| `OE-2` | The second thing. | shipped |
| `OE-3` | Subsumed, see `OE-2`. | closed |

## 23. After The Register

Trailing prose.
''';

/// The family the fixtures cite.
final _oe = IdFamily('OE-');

/// The register section's title.
const _section = 'Open-Ends Register';

void main() {
  group('IdRegister.parse', () {
    test('reads an id from the first inline-code span of each table row', () {
      final register = IdRegister.parse(
        _register,
        path: 'spec.md',
        section: _section,
        family: _oe,
      );

      expect(register.ids, {'OE-1', 'OE-1a', 'OE-2', 'OE-3'});
      expect(register.length, 4);
      expect(register.duplicates, isEmpty);
    });

    test('stops at the next section heading', () {
      final register = IdRegister.parse(
        '''
## 22. Open-Ends Register

| `OE-1` | In. | shipped |

## 23. Next

| `OE-99` | Out — a table in another section. | shipped |
''',
        path: 'spec.md',
        section: _section,
        family: _oe,
      );

      expect(register.ids, {'OE-1'});
    });

    test('does not define an id mentioned in prose only', () {
      final register = IdRegister.parse(
        '''
## 22. Open-Ends Register

The register once contained `OE-7`, in a paragraph rather than a row.

| `OE-1` | The only row. | shipped |
''',
        path: 'spec.md',
        section: _section,
        family: _oe,
      );

      expect(register.ids, {'OE-1'});
    });

    test('does not define an id from a later cell of a row', () {
      final register = IdRegister.parse(
        '''
## 22. Open-Ends Register

| `OE-1` | Superseded with `OE-42`. | superseded |
''',
        path: 'spec.md',
        section: _section,
        family: _oe,
      );

      expect(register.ids, {'OE-1'});
    });

    test('records a duplicated id — an id names one thing only', () {
      final register = IdRegister.parse(
        '''
## 22. Open-Ends Register

| `OE-1` | One meaning. | shipped |
| `OE-1` | A second meaning. | open |
''',
        path: 'spec.md',
        section: _section,
        family: _oe,
      );

      expect(register.duplicates, ['OE-1']);
    });

    test('throws when the register heading is absent', () {
      expect(
        () => IdRegister.parse(
          '# Spec\n\n## 1. Intro\n',
          path: 'spec.md',
          section: _section,
          family: _oe,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Open-Ends Register'),
          ),
        ),
      );
    });

    test('finds the heading at any section number', () {
      final register = IdRegister.parse(
        '## 7. Open-Ends Register\n\n| `OE-4` | x. | open |',
        path: 'spec.md',
        section: _section,
        family: _oe,
      );

      expect(register.ids, {'OE-4'});
    });
  });

  group('findIdCitations', () {
    final register = IdRegister.parse(
      _register,
      path: 'spec.md',
      section: _section,
      family: _oe,
    );

    test('matches a bare id in a source comment', () {
      final citations = findIdCitations(
        '// OE-1a: the drop-in point lands here.\nfinal x = 1;\n',
        path: 'a.dart',
        register: register,
        family: _oe,
      );

      expect(citations, hasLength(1));
      expect(citations.single.id, 'OE-1a');
      expect(citations.single.line, 1);
      expect(citations.single.defined, isTrue);
      expect(citations.single.isViolation, isFalse);
    });

    test('flags an id with no register row', () {
      final citations = findIdCitations(
        'Marked OE-99 in the code.',
        path: 'a.dart',
        register: register,
        family: _oe,
      );

      expect(citations.single.isViolation, isTrue);
      expect(citations.single.defined, isFalse);
    });

    test('distinguishes a sub-id from its parent', () {
      final citations = findIdCitations(
        'OE-1 and OE-1a are different rows.',
        path: 'a.dart',
        register: register,
        family: _oe,
      );

      expect([for (final c in citations) c.id], ['OE-1', 'OE-1a']);
    });

    test('does not match an id embedded in a longer token', () {
      final citations = findIdCitations(
        'ROE-1 and OE-1x9 are not citations.',
        path: 'a.dart',
        register: register,
        family: _oe,
      );

      expect(citations, isEmpty);
    });

    test('in the register document, a row does not cite the id it defines', () {
      final citations = findIdCitations(
        '| `OE-1` | The first thing. | shipped |',
        path: 'spec.md',
        register: register,
        family: _oe,
        inRegisterDocument: true,
      );

      expect(citations, isEmpty);
    });

    test('in the register document, a row still cites other ids', () {
      final citations = findIdCitations(
        '| `OE-3` | Subsumed, see `OE-2`. | closed |',
        path: 'spec.md',
        register: register,
        family: _oe,
        inRegisterDocument: true,
      );

      expect([for (final c in citations) c.id], ['OE-2']);
    });

    test('in the register document, prose outside a row is a citation', () {
      final citations = findIdCitations(
        'Lead-in prose citing `OE-1`.',
        path: 'spec.md',
        register: register,
        family: _oe,
        inRegisterDocument: true,
      );

      expect([for (final c in citations) c.id], ['OE-1']);
    });
  });

  group('checkIdCitations', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('oe_citations'));
    tearDown(() => temp.deleteSync(recursive: true));

    File write(String relative, String content) {
      final file = File(p.join(temp.path, relative));
      file.parent.createSync(recursive: true);
      return file..writeAsStringSync(content);
    }

    test('is clean when every citation resolves', () {
      final spec = write('doc/spec.md', _register);
      write('lib/a.dart', '// OE-2 lands here.\n');

      final report = checkIdCitations(
        roots: [p.join(temp.path, 'lib'), spec.path],
        register: IdRegister.read(spec.path, section: _section, family: _oe),
        family: _oe,
      );

      expect(report.isClean, isTrue);
      expect(report.citedIds, containsAll(<String>['OE-1', 'OE-2']));
    });

    test('fails on a citation with no register row', () {
      final spec = write('doc/spec.md', _register);
      write('lib/a.dart', '// OE-2 is fine.\n// OE-88 is not.\n');

      final report = checkIdCitations(
        roots: [p.join(temp.path, 'lib')],
        register: IdRegister.read(spec.path, section: _section, family: _oe),
        family: _oe,
      );

      expect(report.isClean, isFalse);
      expect(report.violations, hasLength(1));
      expect(report.violations.single.id, 'OE-88');
      expect(report.violations.single.line, 2);
    });

    test('reads only authored file types', () {
      final spec = write('doc/spec.md', _register);
      write('lib/a.png', 'OE-88 inside a binary-ish blob');
      write('lib/a.dart', '// OE-1\n');

      final report = checkIdCitations(
        roots: [p.join(temp.path, 'lib')],
        register: IdRegister.read(spec.path, section: _section, family: _oe),
        family: _oe,
      );

      expect(report.fileCount, 1);
      expect(report.isClean, isTrue);
    });

    test('skips generated and downloaded folders', () {
      final spec = write('doc/spec.md', _register);
      write('lib/build/gen.dart', '// OE-88\n');
      write('lib/.dart_tool/x.json', '{"note": "OE-88"}');
      write('lib/a.dart', '// OE-1\n');

      final report = checkIdCitations(
        roots: [p.join(temp.path, 'lib')],
        register: IdRegister.read(spec.path, section: _section, family: _oe),
        family: _oe,
      );

      expect(report.fileCount, 1);
      expect(report.isClean, isTrue);
    });

    test('a duplicated register id fails even with no bad citation', () {
      final spec = write('doc/spec.md', '''
## 22. Open-Ends Register

| `OE-1` | One meaning. | shipped |
| `OE-1` | Another. | open |
''');

      final report = checkIdCitations(
        roots: [spec.path],
        register: IdRegister.read(spec.path, section: _section, family: _oe),
        family: _oe,
      );

      expect(report.violations, isEmpty);
      expect(report.isClean, isFalse);
    });

    test('throws on a citing root that does not exist', () {
      final spec = write('doc/spec.md', _register);

      expect(
        () => checkIdCitations(
          roots: [p.join(temp.path, 'nowhere')],
          register: IdRegister.read(spec.path, section: _section, family: _oe),
          family: _oe,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
