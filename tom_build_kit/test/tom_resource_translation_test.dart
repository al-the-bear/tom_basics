// `buildkit :tom-resource-export` / `:tom-resource-import`: a package's texts
// as XLIFF 2.0 for translation tools, and back.
//
// The command tests run `bin/buildkit.dart` several times each.
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/tomresources/tom_resource_translation.dart';
import 'package:tom_build_kit/src/tomresources/tom_resource_xliff.dart';
import 'package:tom_build_kit/src/tomresources/tom_resources.dart';
import 'package:tom_core_kernel/tom_core_kernel.dart' show TomTextTemplate;

/// buildkit's entry point, run from source.
final String _buildkit = p.join(Directory.current.path, 'bin', 'buildkit.dart');

/// The reference texts of the package `rename_demo`.
const Map<String, Object?> _reference = {
  'renameDialog': {
    'title': r'Rename ${from} to ${to}?',
    'semanticLabel': 'Rename',
  },
  'greetingText': {
    'label':
        r"Dear %{if ${gender} == 'female'}Mrs%{elseif ${gender} == 'male'}Mr"
        r'%{else}Mx%{endif} ${lastName|upper}',
  },
  'filesText': {
    'label':
        r'Files: %{for file in ${files}}${file}%{if !${fileLast}}, %{endif}'
        r'%{endfor}',
  },
  'resultsMessage': {'one': '1 result', 'other': r'${count} results'},
  'pathText': {'label': r'@raw:Use ${HOME} as is'},
  'literalText': {'label': r'Write $${name} for a parameter'},
  'shared@common.labels@.': '...',
  'aliasText': {'label': '@ref:.renameDialog.semanticLabel'},
};

void main() {
  late Directory root;
  late String package;

  setUp(() {
    final base = Directory(p.join(Directory.current.path, '.dart_tool'))
      ..createSync(recursive: true);
    root = base.createTempSync('tom_resource_translation_test_');
    package = p.join(root.path, 'rename_demo');
    Directory(p.join(package, 'lib', 'resources')).createSync(recursive: true);
    File(
      p.join(package, 'pubspec.yaml'),
    ).writeAsStringSync('name: rename_demo\n');
    _writeJson(
      p.join(package, 'lib/resources/rename_demo_en.json'),
      _reference,
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  group('XL inline codes', () {
    test(
      'BK-TOMXL-1: a parameter is a <ph/> naming it, the text around it text',
      () {
        final content = XliffContent.ofText(r'Rename ${from|upper} to ${to}?');
        expect(content.codes.keys, ['1', '2']);
        expect(content.codes['1']!.start, r'${from|upper}');
        expect(content.codes['1']!.equiv, 'from');
        expect(content.codes['1']!.paired, isFalse);
        expect(
          XliffInline.toText(content.content, content.codes),
          r'Rename ${from|upper} to ${to}?',
        );
      },
    );

    test(
      'BK-TOMXL-2: a condition is a <pc>, its elseif and else <ph/> inside it',
      () {
        final content = XliffContent.ofText(
          r"%{if ${a}}A%{elseif ${b}}B%{else}C%{endif} and %{for x in ${xs}}"
          r'${x}%{endfor}',
        );
        final ifCode = content.codes['1']!;
        expect(ifCode.paired, isTrue);
        expect(ifCode.start, r'%{if ${a}}');
        expect(ifCode.end, '%{endif}');
        expect(content.codes['2']!.parent, '1'); // %{elseif}
        expect(content.codes['3']!.parent, '1'); // %{else}
        expect(content.codes['4']!.end, '%{endfor}');
        expect(content.codes['5']!.parent, '4'); // ${x}
        expect(
          XliffInline.toText(content.content, content.codes),
          r"%{if ${a}}A%{elseif ${b}}B%{else}C%{endif} and %{for x in ${xs}}"
          r'${x}%{endfor}',
        );
      },
    );

    test(
      'BK-TOMXL-3: a doubled prefix is plain text there, doubled again back',
      () {
        final content = XliffContent.ofText(r'Write $${name} here');
        expect(content.codes, isEmpty);
        expect(
          (content.content.single as XliffText).text,
          r'Write ${name} here',
        );
        expect(
          XliffInline.toText(content.content, content.codes),
          r'Write $${name} here',
        );
      },
    );

    test(
      'BK-TOMXL-4: XLIFF written and read keeps the codes and their markers',
      () {
        final content = XliffContent.ofText(
          r"Hi <b>%{if ${vip}}dear%{endif}</b> ${name} & co",
        );
        final document = XliffDocument(
          sourceLanguage: 'en',
          targetLanguage: 'pt-BR',
          fileId: 'demo',
          units: [
            XliffUnit(
              id: 'a.b',
              source: content.content,
              codes: content.codes,
              target: content.content,
            ),
          ],
        );
        final xml = writeXliff(document);
        expect(xml, contains('xmlns="urn:oasis:names:tc:xliff:document:2.0"'));
        expect(xml, contains('<originalData>'));
        final read = readXliff(xml);
        expect(read.targetLanguage, 'pt-BR');
        final unit = read.units.single;
        expect(
          XliffInline.toText(unit.target!, unit.codes),
          r"Hi <b>%{if ${vip}}dear%{endif}</b> ${name} & co",
        );
      },
    );
  });

  group('XL export', () {
    test(
      'BK-TOMXL-10: one file per language, a unit per text, structure left out',
      () {
        final run = exportTranslations(package, languages: ['de', 'pl'])!;
        expect(run.written, [
          'build/translations/rename_demo_de.xlf',
          'build/translations/rename_demo_pl.xlf',
        ]);
        final de = readXliff(
          File(
            p.join(package, 'build/translations/rename_demo_de.xlf'),
          ).readAsStringSync(),
        );
        expect(de.sourceLanguage, 'en');
        expect(de.fileId, 'rename_demo');
        expect(de.units.map((u) => u.id), [
          'renameDialog.title',
          'renameDialog.semanticLabel',
          'greetingText.label',
          'filesText.label',
          'resultsMessage.one',
          'resultsMessage.other',
          'pathText.label',
          'literalText.label',
        ]);
      },
    );

    test(
      'BK-TOMXL-11: notes give the element type suffix and the parameters',
      () {
        final document = exportDocument(
          package: 'rename_demo',
          referenceLanguage: 'en',
          language: 'de',
          reference: _reference,
        );
        final title = document.units.first;
        String? note(String category) =>
            title.notes.where((n) => n.category == category).firstOrNull?.text;
        expect(note('tom:suffix'), 'Dialog');
        expect(note('tom:element'), 'the title of the Dialog "renameDialog"');
        expect(note('tom:parameters'), 'from, to');
        final xml = writeXliff(document);
        expect(
          xml,
          contains(
            r'<ph id="1" canCopy="no" canDelete="no" dataRef="d1" '
            r'equiv="from" disp="${from}" type="other" subType="tom:parameter"/>',
          ),
        );
        expect(xml, contains('dispStart="%{if \${gender} == \'female\'}"'));
      },
    );

    test('BK-TOMXL-12: every plural form the language needs is a unit', () {
      final document = exportDocument(
        package: 'rename_demo',
        referenceLanguage: 'en',
        language: 'pl',
        reference: _reference,
      );
      final forms = [
        for (final unit in document.units)
          if (unit.id.startsWith('resultsMessage.')) unit.id.split('.').last,
      ];
      expect(forms, ['one', 'few', 'many', 'other']);
      final few = document.units.firstWhere(
        (u) => u.id == 'resultsMessage.few',
      );
      expect(
        few.notes.map((n) => n.category),
        containsAll(['tom:form', 'tom:source-form']),
      );
      expect(XliffInline.toText(few.source, few.codes), r'${count} results');
    });

    test('BK-TOMXL-13: an existing translation is the target when its markers '
        'match, a note when they do not', () {
      final document = exportDocument(
        package: 'rename_demo',
        referenceLanguage: 'en',
        language: 'de',
        reference: _reference,
        existing: {
          'renameDialog': {
            'title': r'${to} statt ${from}?',
            'semanticLabel': r'Umbenennen ${extra}',
          },
        },
      );
      final title = document.units[0];
      expect(title.state, 'translated');
      expect(
        XliffInline.toText(title.target!, title.codes),
        r'${to} statt ${from}?',
      );
      final label = document.units[1];
      expect(label.target, isNull);
      expect(
        label.notes.firstWhere((n) => n.category == 'tom:previous').text,
        r'Umbenennen ${extra}',
      );
    });
  });

  group('XL round trip', () {
    test(
      'BK-TOMXL-20: reordered placeholders and intact conditions come back and '
      'render',
      () {
        exportTranslations(package, languages: ['de']);
        final file = File(
          p.join(package, 'build/translations/rename_demo_de.xlf'),
        );
        final translated = _translate(readXliff(file.readAsStringSync()), {
          // The translator moves "to" before "from".
          'renameDialog.title': (codes) => [
            XliffPh(_id(codes, r'${to}')),
            const XliffText(' wird der neue Name von '),
            XliffPh(_id(codes, r'${from}')),
            const XliffText('?'),
          ],
          'renameDialog.semanticLabel': (_) => [const XliffText('Umbenennen')],
          // The last name moves before the salutation; the condition stays.
          'greetingText.label': (codes) => [
            XliffPh(_id(codes, r'${lastName|upper}')),
            const XliffText(', '),
            XliffPc(_id(codes, "%{if \${gender} == 'female'}"), [
              const XliffText('Frau'),
              XliffPh(_id(codes, "%{elseif \${gender} == 'male'}")),
              const XliffText('Herr'),
              XliffPh(_id(codes, '%{else}')),
              const XliffText('Hallo'),
            ]),
          ],
          'resultsMessage.one': (_) => [const XliffText('1 Ergebnis')],
          'resultsMessage.other': (codes) => [
            XliffPh(_id(codes, r'${count}')),
            const XliffText(' Ergebnisse'),
          ],
          'pathText.label': (_) => [
            const XliffText(r'Nimm ${HOME} wie es ist'),
          ],
          'literalText.label': (_) => [
            const XliffText(r'Schreib ${name} für einen Parameter'),
          ],
        });
        file.writeAsStringSync(writeXliff(translated));

        final run = importTranslation(package, file);
        expect(run.refused, isEmpty);
        expect(run.findings.where((f) => f.isError), isEmpty);
        expect(run.written, isTrue);
        expect(run.untranslated, ['filesText.label']);

        final de = _readJson(
          p.join(package, 'lib/resources/rename_demo_de.json'),
        );
        String render(String key, Map<String, Object?> params) {
          Object? node = de;
          for (final s in key.split('.')) {
            node = (node as Map)[s];
          }
          return TomTextTemplate.renderText(node! as String, params: params);
        }

        expect(
          render('renameDialog.title', {'from': 'a.txt', 'to': 'b.txt'}),
          'b.txt wird der neue Name von a.txt?',
        );
        expect(
          render('greetingText.label', {
            'gender': 'female',
            'lastName': 'Kyaw',
          }),
          'KYAW, Frau',
        );
        expect(
          render('greetingText.label', {'gender': 'x', 'lastName': 'Kyaw'}),
          'KYAW, Hallo',
        );
        expect(render('resultsMessage.other', {'count': 3}), '3 Ergebnisse');
        expect(
          (de['pathText'] as Map)['label'],
          r'@raw:Nimm ${HOME} wie es ist',
        );
        expect(
          (de['literalText'] as Map)['label'],
          r'Schreib $${name} für einen Parameter',
        );
        // An untranslated text is left out: the assembly fills it from en.
        expect(de.containsKey('filesText'), isFalse);
        // Structure is neither exported nor written.
        expect(de.containsKey('aliasText'), isFalse);
        expect(de.keys.where((k) => k.contains('@')), isEmpty);
      },
    );

    test('BK-TOMXL-21: a file as a tool writes it — <sc/> and <ec/>, several '
        'segments — is read the same', () {
      final xml = '''<?xml version="1.0" encoding="UTF-8"?>
<xliff xmlns="urn:oasis:names:tc:xliff:document:2.0" version="2.0" srcLang="en" trgLang="de">
  <file id="rename_demo">
    <unit id="greetingText.label">
      <originalData>
        <data id="a">%{if \${gender} == 'female'}</data>
        <data id="b">%{elseif \${gender} == 'male'}</data>
        <data id="c">%{else}</data>
        <data id="d">%{endif}</data>
        <data id="e">\${lastName|upper}</data>
      </originalData>
      <segment state="translated">
        <source>Dear <sc id="1" dataRef="a"/>Mrs<ph id="2" dataRef="b"/>Mr<ph id="3" dataRef="c"/>Mx<ec startRef="1" dataRef="d"/> <ph id="4" dataRef="e"/></source>
        <target><ph id="4" dataRef="e"/>, </target>
      </segment>
      <segment>
        <source></source>
        <target><sc id="1" dataRef="a"/>Frau<ph id="2" dataRef="b"/>Herr<ph id="3" dataRef="c"/>Hallo<ec startRef="1" dataRef="d"/></target>
      </segment>
    </unit>
  </file>
</xliff>''';
      final file = File(p.join(root.path, 'rename_demo_de.xlf'))
        ..writeAsStringSync(xml);
      final run = importTranslation(package, file);
      expect(run.refused, isEmpty);
      final de = _readJson(
        p.join(package, 'lib/resources/rename_demo_de.json'),
      );
      expect(
        (de['greetingText'] as Map)['label'],
        r"${lastName|upper}, %{if ${gender} == 'female'}Frau"
        r"%{elseif ${gender} == 'male'}Herr%{else}Hallo%{endif}",
      );
    });

    test('BK-TOMXL-22: an existing translation file keeps what the import does not '
        'touch', () {
      _writeJson(p.join(package, 'lib/resources/rename_demo_de.json'), {
        'filesText': {
          'label':
              r'Dateien: %{for file in ${files}}${file}%{if !${fileLast}} / %{endif}%{endfor}',
        },
        'aliasText': {'label': '@ref:.renameDialog.title'},
      });
      exportTranslations(package, languages: ['de']);
      final file = File(
        p.join(package, 'build/translations/rename_demo_de.xlf'),
      );
      final document = readXliff(file.readAsStringSync());
      // The existing translation is the unit's target already.
      final files = document.units.firstWhere((u) => u.id == 'filesText.label');
      expect(files.hasTarget, isTrue);
      file.writeAsStringSync(
        writeXliff(
          _translate(document, {
            'renameDialog.semanticLabel': (_) => [
              const XliffText('Umbenennen'),
            ],
          }),
        ),
      );
      expect(importTranslation(package, file).refused, isEmpty);
      final de = _readJson(
        p.join(package, 'lib/resources/rename_demo_de.json'),
      );
      expect(de['renameDialog'], {'semanticLabel': 'Umbenennen'});
      expect(
        (de['filesText'] as Map)['label'],
        r'Dateien: %{for file in ${files}}${file}%{if !${fileLast}} / %{endif}%{endfor}',
      );
      expect((de['aliasText'] as Map)['label'], '@ref:.renameDialog.title');
    });
  });

  group('XL nothing to take in', () {
    test('BK-TOMXL-23: a file with no target writes no language file', () {
      exportTranslations(package, languages: ['de']);
      final run = importTranslation(
        package,
        File(p.join(package, 'build/translations/rename_demo_de.xlf')),
      );
      expect(run.failed, isFalse);
      expect(run.imported, isEmpty);
      expect(run.written, isFalse);
      expect(
        File(p.join(package, 'lib/resources/rename_demo_de.json')).existsSync(),
        isFalse,
      );
    });
  });

  group('XL refusals', () {
    late File file;
    late XliffDocument exported;

    setUp(() {
      exportTranslations(package, languages: ['de', 'pl']);
      file = File(p.join(package, 'build/translations/rename_demo_de.xlf'));
      exported = readXliff(file.readAsStringSync());
    });

    TranslationImport importWith(
      Map<String, List<XliffInline> Function(Map<String, XliffCode>)> targets, {
      XliffDocument? document,
      File? into,
    }) {
      final target = into ?? file;
      target.writeAsStringSync(
        writeXliff(_translate(document ?? exported, targets)),
      );
      return importTranslation(package, target);
    }

    void expectNothingWritten(String language) => expect(
      File(
        p.join(package, 'lib/resources/rename_demo_$language.json'),
      ).existsSync(),
      isFalse,
    );

    test('BK-TOMXL-30: a missing placeholder refuses the unit, naming it', () {
      final run = importWith({
        'renameDialog.title': (codes) => [
          const XliffText('Umbenennen nach '),
          XliffPh(_id(codes, r'${to}')),
        ],
      });
      expect(run.failed, isTrue);
      expect(run.refused.single, contains('"renameDialog.title"'));
      expect(run.refused.single, contains(r'${from}) is missing'));
      expectNothingWritten('de');
    });

    test('BK-TOMXL-31: an added placeholder refuses the unit', () {
      final run = importWith({
        'renameDialog.title': (codes) => [
          XliffPh(_id(codes, r'${to}')),
          XliffPh(_id(codes, r'${from}')),
          const XliffPh('9'),
        ],
      });
      expect(run.refused.single, contains('the code 9 is not in the source'));
      expectNothingWritten('de');
    });

    test('BK-TOMXL-32: a placeholder twice refuses the unit', () {
      final run = importWith({
        'renameDialog.title': (codes) => [
          XliffPh(_id(codes, r'${to}')),
          XliffPh(_id(codes, r'${from}')),
          XliffPh(_id(codes, r'${from}')),
        ],
      });
      expect(run.refused.single, contains('is there twice'));
    });

    test(
      'BK-TOMXL-33: an else moved out of its condition breaks the pairing',
      () {
        final run = importWith({
          'greetingText.label': (codes) => [
            XliffPc(_id(codes, "%{if \${gender} == 'female'}"), [
              const XliffText('Frau'),
              XliffPh(_id(codes, "%{elseif \${gender} == 'male'}")),
              const XliffText('Herr'),
            ]),
            XliffPh(_id(codes, '%{else}')),
            XliffPh(_id(codes, r'${lastName|upper}')),
          ],
        });
        expect(run.refused.single, contains('the pairing is broken'));
        expectNothingWritten('de');
      },
    );

    test('BK-TOMXL-34: a block turned into a standalone code is refused', () {
      final ifId = _id(
        exported.units.firstWhere((u) => u.id == 'greetingText.label').codes,
        "%{if \${gender} == 'female'}",
      );
      final run = importWith({
        'greetingText.label': (codes) => [
          XliffPh(ifId),
          XliffPh(_id(codes, "%{elseif \${gender} == 'male'}")),
          XliffPh(_id(codes, '%{else}')),
          XliffPh(_id(codes, r'${lastName|upper}')),
        ],
      });
      expect(run.refused.single, contains('must be a paired code'));
    });

    test('BK-TOMXL-35: an <sc/> without its <ec/> is a broken pairing', () {
      final xml = file.readAsStringSync().replaceFirst(
        RegExp('<target[^>]*>.*?</target>|</source>'),
        '</source><target><sc id="1" dataRef="d1"/>x</target>',
      );
      file.writeAsStringSync(xml);
      expect(
        () => importTranslation(package, file),
        throwsA(
          isA<TomResourcesException>().having(
            (e) => e.message,
            'message',
            allOf(contains('"renameDialog.title"'), contains('pairing')),
          ),
        ),
      );
    });

    test(
      'BK-TOMXL-36: a count without a form the language needs is refused',
      () {
        final pl = File(
          p.join(package, 'build/translations/rename_demo_pl.xlf'),
        );
        final run = importWith(
          {
            'resultsMessage.one': (_) => [const XliffText('1 wynik')],
            'resultsMessage.other': (codes) => [
              XliffPh(_id(codes, r'${count}')),
              const XliffText(' wyniku'),
            ],
          },
          document: readXliff(pl.readAsStringSync()),
          into: pl,
        );
        expect(
          run.refused.single,
          allOf(contains('"resultsMessage"'), contains('few, many')),
        );
        expectNothingWritten('pl');
      },
    );

    test('BK-TOMXL-37: a file of another package is refused', () {
      final other = File(p.join(root.path, 'other_de.xlf'))
        ..writeAsStringSync(
          file.readAsStringSync().replaceFirst(
            'id="rename_demo"',
            'id="other_package"',
          ),
        );
      expect(
        () => importTranslation(package, other),
        throwsA(isA<TomResourcesException>()),
      );
    });
  });

  group('XL the commands', () {
    Future<ProcessResult> buildkit(List<String> args) => Process.run('dart', [
      'run',
      _buildkit,
      '-R',
      root.path,
      '-s',
      root.path,
      ...args,
    ], workingDirectory: root.path);

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';

    setUp(() {
      File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    });

    test('BK-TOMXL-50: :tom-resource-export writes into the folder it is '
        'given; :tom-resource-import takes the named file back', () async {
      var r = await buildkit([
        '-p',
        'rename_demo',
        ':tom-resource-export',
        'exchange',
        '--languages',
        'de,pl',
      ]);
      expect(r.exitCode, 0, reason: out(r));
      final de = File(p.join(root.path, 'exchange/rename_demo_de.xlf'));
      expect(de.existsSync(), isTrue, reason: out(r));
      expect(
        File(p.join(root.path, 'exchange/rename_demo_pl.xlf')).existsSync(),
        isTrue,
      );
      de.writeAsStringSync(
        writeXliff(
          _translate(readXliff(de.readAsStringSync()), {
            'renameDialog.title': (codes) => [
              XliffPh(_id(codes, r'${to}')),
              const XliffText(' statt '),
              XliffPh(_id(codes, r'${from}')),
            ],
          }),
        ),
      );
      r = await buildkit([
        '-p',
        'rename_demo',
        ':tom-resource-import',
        'exchange/rename_demo_de.xlf',
      ]);
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains('de: wrote lib/resources/rename_demo_de.json'));
      // Only the named file: the Polish one is not taken in.
      expect(out(r), isNot(contains('pl:')));
      expect(_readJson(p.join(package, 'lib/resources/rename_demo_de.json')), {
        'renameDialog': {'title': r'${to} statt ${from}'},
      });
    });

    test('BK-TOMXL-51: a refused unit fails the command, naming it', () async {
      var r = await buildkit(['-p', 'rename_demo', ':tom-resource-export']);
      expect(r.exitCode, 0, reason: out(r));
      final fr = File(p.join(package, 'build/translations/rename_demo_fr.xlf'));
      expect(fr.existsSync(), isFalse, reason: 'no language configured');
      r = await buildkit([
        '-p',
        'rename_demo',
        ':tom-resource-export',
        '--languages',
        'fr',
      ]);
      expect(fr.existsSync(), isTrue, reason: out(r));
      fr.writeAsStringSync(
        writeXliff(
          _translate(readXliff(fr.readAsStringSync()), {
            'renameDialog.title': (_) => [const XliffText('Renommer')],
          }),
        ),
      );
      r = await buildkit(['-p', 'rename_demo', ':tom-resource-import']);
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('refused: "renameDialog.title"'));
      expect(out(r), contains('nothing written'));
    });
  });

  group('XL configuration', () {
    test(
      'BK-TOMXL-40: the languages come from tom-resource-translation, else the '
      'language files',
      () {
        _writeJson(p.join(package, 'lib/resources/rename_demo_fr.json'), {});
        expect(TranslationConfig.of(package, 'rename_demo').languages, ['fr']);
        File(p.join(package, 'buildkit.yaml')).writeAsStringSync(
          'tom-resource-translation:\n'
          '  languages: [de, pl]\n'
          '  dir: translations\n',
        );
        final config = TranslationConfig.of(package, 'rename_demo');
        expect(config.languages, ['de', 'pl']);
        expect(config.dir, 'translations');
        expect(
          TranslationConfig.of(
            package,
            'rename_demo',
            languages: ['it'],
          ).languages,
          ['it'],
        );
        File(
          p.join(package, 'buildkit.yaml'),
        ).writeAsStringSync('tom-resource-translation:\n  langs: [de]\n');
        expect(
          () => TranslationConfig.of(package, 'rename_demo'),
          throwsA(isA<TomResourcesException>()),
        );
      },
    );

    test(
      'BK-TOMXL-41: a key that is no XML name token gets an encoded id and its '
      'key as name',
      () {
        expect(
          unitIdOf('zoneName.Europe/Berlin'),
          'zoneName.Europe_x002f_Berlin',
        );
        final document = exportDocument(
          package: 'p',
          referenceLanguage: 'en',
          language: 'de',
          reference: {
            'zoneName': {'Europe/Berlin': 'Central European Time'},
          },
        );
        expect(document.units.single.name, 'zoneName.Europe/Berlin');
      },
    );
  });
}

/// The code of [codes] whose (opening) marker is [marker].
String _id(Map<String, XliffCode> codes, String marker) =>
    codes.values.firstWhere((c) => c.start == marker).id;

/// [document] with the targets [targets] builds from each unit's codes.
XliffDocument _translate(
  XliffDocument document,
  Map<String, List<XliffInline> Function(Map<String, XliffCode>)> targets,
) => XliffDocument(
  sourceLanguage: document.sourceLanguage,
  targetLanguage: document.targetLanguage,
  fileId: document.fileId,
  original: document.original,
  units: [
    for (final unit in document.units)
      XliffUnit(
        id: unit.id,
        name: unit.name,
        notes: unit.notes,
        source: unit.source,
        codes: unit.codes,
        target: targets[unit.id]?.call(unit.codes) ?? unit.target,
        state: targets.containsKey(unit.id) ? 'translated' : unit.state,
      ),
  ],
);

void _writeJson(String path, Map<String, Object?> json) =>
    File(path).writeAsStringSync(jsonEncode(json));

Map<String, Object?> _readJson(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;
