// BK-TOMRES-25..: `buildkit :tom-resources` with Tom Core's structural
// resolver (`@ref:`, `@file:`, `@tree:`, `...`, `@remove` resolved at build
// time, so the shipped files hold none) and the resource check (unknown
// functions, `!{}` without an evaluator, parameters the code never passes,
// the text-key catalogues of tom_flutter_ui). Fixture packages are written
// under .dart_tool; 36 runs the real executable, rooted there (-R).
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/tomresources/tom_resources.dart';
import 'package:tom_build_kit/src/tomresources/tom_resources_check.dart';

final _buildkit = p.join(Directory.current.path, 'bin', 'buildkit.dart');

void main() {
  late Directory root;
  late String app;

  setUp(() {
    final base = Directory(p.join(Directory.current.path, '.dart_tool'))
      ..createSync(recursive: true);
    root = base.createTempSync('tom_resources_resolve_test_');
    app = p.join(root.path, 'my_app');
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// A package [name] with [files] by slot (a language or `auth`), and
  /// [extra] files by path relative to its root.
  void package(
    String name,
    Map<String, Map<String, Object?>> files, {
    Map<String, String> extra = const {},
  }) {
    final dir = Directory(p.join(root.path, name))..createSync();
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: $name\n');
    for (final entry in files.entries) {
      File(p.join(dir.path, 'lib', 'resources', '${name}_${entry.key}.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({name: entry.value}));
    }
    for (final entry in extra.entries) {
      File(p.join(dir.path, entry.key))
        ..createSync(recursive: true)
        ..writeAsStringSync(entry.value);
    }
  }

  /// The application (its own texts [texts]), its `tom-resources:`
  /// [section] and a package configuration naming [packages].
  void application(
    String section, {
    List<String> packages = const [],
    Map<String, Object?> texts = const {
      'main': {'title': 'My app'},
    },
    Map<String, String> extra = const {},
  }) {
    package('my_app', {'en': texts}, extra: extra);
    File(
      p.join(app, 'buildkit.yaml'),
    ).writeAsStringSync('tom-resources:\n$section');
    File(p.join(app, '.dart_tool', 'package_config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {'name': 'my_app', 'rootUri': '../', 'packageUri': 'lib/'},
            for (final name in packages)
              {'name': name, 'rootUri': '../../$name', 'packageUri': 'lib/'},
          ],
        }),
      );
  }

  Map<String, Object?> read(String relative) =>
      jsonDecode(File(p.join(app, relative)).readAsStringSync())
          as Map<String, Object?>;

  Matcher fails(String text) => throwsA(
    isA<TomResourcesException>().having(
      (e) => e.message,
      'message',
      contains(text),
    ),
  );

  const mounts = '''
  mounts:
    - scope: app
      package: my_app
    - scope: files
      package: rename_demo
''';

  group('resolved at build time', () {
    test('BK-TOMRES-25: @ref (relative, absolute, across mounts), the ... '
        'spread and @remove are resolved; the files hold none', () async {
      package('rename_demo', {
        'en': {
          'buttons': {'ok': 'OK', 'cancel': 'Cancel'},
          'dialog': {
            '...': '@ref:..buttons',
            'title': 'Rename',
            'heading': '@ref:.title',
          },
          'brand': '@ref:app.main.title',
          'legacy': 'old',
        },
        'de': {
          'buttons': {'cancel': 'Abbrechen'},
        },
      });
      application(
        '$mounts  languages: [en, de]\n'
        '  overrides: lib/resources/overrides_{language}.json\n',
        packages: ['rename_demo'],
        extra: {
          'lib/resources/overrides_de.json': jsonEncode({
            'files': {'legacy': '@remove'},
          }),
        },
      );
      final run = (await runTomResources(app))!;
      expect(run.findings.where((f) => f.isError), isEmpty);
      final en = read('assets/resources/my_app_en.json');
      expect(en['files'], {
        'buttons': {'ok': 'OK', 'cancel': 'Cancel'},
        'dialog': {
          'title': 'Rename',
          'heading': 'Rename',
          'ok': 'OK',
          'cancel': 'Cancel',
        },
        'brand': 'My app',
        'legacy': 'old',
      });
      final de = read('assets/resources/my_app_de.json');
      // The language's own file over the reference one, then the spread of
      // the merged buttons, then the overrides' @remove.
      expect((de['files'] as Map)['dialog'], {
        'title': 'Rename',
        'heading': 'Rename',
        'ok': 'OK',
        'cancel': 'Abbrechen',
      });
      expect((de['files'] as Map).containsKey('legacy'), isFalse);
      for (final file in ['my_app_en.json', 'my_app_de.json']) {
        expect(
          File(p.join(app, 'assets/resources', file)).readAsStringSync(),
          isNot(contains('@ref:')),
        );
      }
    });

    test('BK-TOMRES-26: @file and @tree are read beside the package\'s '
        'resource file', () async {
      package(
        'rename_demo',
        {
          'en': {
            'mail': '@file:mails/welcome.tpl',
            'address': '@tree:shared/address.yaml',
          },
        },
        extra: {
          'lib/resources/mails/welcome.tpl': r'Welcome, ${name}!',
          'lib/resources/shared/address.yaml': 'city: Hamburg\n',
        },
      );
      application(mounts, packages: ['rename_demo']);
      await runTomResources(app);
      expect(read('assets/resources/my_app_en.json')['files'], {
        'mail': r'Welcome, ${name}!',
        'address': {'city': 'Hamburg'},
      });
    });

    test('BK-TOMRES-27: a missing @ref target fails naming the key and the '
        'package file', () async {
      package('rename_demo', {
        'en': {'title': '@ref:nowhere'},
      });
      application(mounts, packages: ['rename_demo']);
      await expectLater(runTomResources(app), fails('"files.title"'));
      await expectLater(runTomResources(app), fails('rename_demo_en.json'));
      expect(
        File(p.join(app, 'assets/resources/my_app_en.json')).existsSync(),
        isFalse,
      );
    });

    test('BK-TOMRES-28: a cycle fails', () async {
      package('rename_demo', {
        'en': {'a': '@ref:.b', 'b': '@ref:.a'},
      });
      application(mounts, packages: ['rename_demo']);
      await expectLater(runTomResources(app), fails('leads back to itself'));
    });

    test('BK-TOMRES-29: the authorization file is resolved too: @ref in a '
        'package file', () async {
      package('rename_demo', {
        'en': {
          'renameButton': {'label': 'Rename'},
        },
        'auth': {
          'renameButton': {
            'tags': ['edit'],
          },
          'deleteButton': '@ref:.renameButton',
          'oldButton': <String, Object?>{},
        },
      });
      package('my_app', {
        'en': {
          'main': {'title': 'My app'},
        },
        'auth': {'main': <String, Object?>{}},
      });
      application(mounts, packages: ['rename_demo']);
      await runTomResources(app);
      final auth = read('assets/resources/my_app_auth.json');
      expect((auth['catalogue'] as Map)['files'], {
        'renameButton': {
          'tags': ['edit'],
        },
        'deleteButton': {
          'tags': ['edit'],
        },
        'oldButton': <String, Object?>{},
      });
      expect(jsonEncode(auth), isNot(contains('@ref:')));
    });

    test('BK-TOMRES-39: a package mounted below another package\'s scope '
        '(a component and the core it carries) is placed there in the texts '
        'and in the authorization file', () async {
      package('editor_pkg', {
        'en': {
          'views': {
            'mainView': {'title': 'Main'},
          },
        },
        'auth': {
          'views': {'mainView': <String, Object?>{}},
        },
      });
      package('core_pkg', {
        'en': {
          'checks': {
            'failedMessage': {'text': 'Failed'},
          },
        },
        'auth': <String, Object?>{},
      });
      application(
        '''
  mounts:
    - scope: app
      package: my_app
    - scope: editor
      package: editor_pkg
    - scope: editor.core
      package: core_pkg
''',
        packages: ['editor_pkg', 'core_pkg'],
      );
      final run = (await runTomResources(app))!;
      expect(run.findings.where((f) => f.isError), isEmpty);
      final en = read('assets/resources/my_app_en.json');
      expect(en['editor'], {
        'views': {
          'mainView': {'title': 'Main'},
        },
        'core': {
          'checks': {
            'failedMessage': {'text': 'Failed'},
          },
        },
      });
      final auth = read('assets/resources/my_app_auth.json');
      expect((auth['catalogue'] as Map)['editor'], {
        'views': {'mainView': <String, Object?>{}},
        'core': <String, Object?>{},
      });
    });
  });

  group('the resource check', () {
    test('BK-TOMRES-30: an unknown function is an error and nothing is '
        'written; a function the application declares is known', () async {
      package('rename_demo', {
        'en': {'title': r'${name|shout}', 'up': r'${name|upper}'},
      });
      application(mounts, packages: ['rename_demo']);
      var run = (await runTomResources(app))!;
      expect(run.hasErrors, isTrue);
      expect(run.written, isEmpty);
      expect(
        run.findings.single.toString(),
        allOf(contains('unknown_function'), contains('"shout"')),
      );
      application('$mounts  functions: [shout]\n', packages: ['rename_demo']);
      run = (await runTomResources(app))!;
      expect(run.findings, isEmpty);
      expect(run.written, isNotEmpty);
    });

    test('BK-TOMRES-31: a !{ } script needs a declared evaluator; a text '
        'that does not parse is an error', () async {
      package('rename_demo', {
        'en': {'calc': 'Sum: !{ 1 + 1 }', 'broken': r'Hi ${name'},
      });
      application(mounts, packages: ['rename_demo']);
      var run = (await runTomResources(app))!;
      expect(run.findings.map((f) => f.kind).toSet(), {
        'script_without_evaluator',
        'malformed_text',
      });
      package('rename_demo', {
        'en': {'calc': 'Sum: !{ 1 + 1 }'},
      });
      application(
        '$mounts  script-evaluator: true\n',
        packages: ['rename_demo'],
      );
      run = (await runTomResources(app))!;
      expect(run.findings, isEmpty);
    });

    test(
      'BK-TOMRES-32: a translation or override that uses a parameter the '
      'code never passes is an error; one that leaves one out a warning',
      () async {
        package('rename_demo', {
          'en': {'greeting': r'Hello ${name}', 'count': r'${n} files'},
          'de': {'greeting': r'Hallo ${name} ${title}', 'count': 'Dateien'},
        });
        application(
          '$mounts  languages: [en, de]\n'
          '  overrides: lib/resources/overrides_{language}.json\n',
          packages: ['rename_demo'],
          extra: {
            'lib/resources/overrides_en.json': jsonEncode({
              'files': {'greeting': r'Hi ${nickname}'},
            }),
          },
        );
        final run = (await runTomResources(app))!;
        final byKind = <String, List<String>>{};
        for (final f in run.findings) {
          (byKind[f.kind] ??= []).add(f.message);
        }
        expect(byKind['parameter_not_passed'], hasLength(2));
        expect(
          byKind['parameter_not_passed']!.join('\n'),
          allOf(
            contains(r'de "files.greeting" uses ${title}'),
            contains(r'en "files.greeting" uses ${nickname}'),
          ),
        );
        expect(
          byKind['parameter_unused']!.join('\n'),
          contains(r'de "files.count" leaves out ${n}'),
        );
        expect(run.written, isEmpty);
      },
    );

    test(
      'BK-TOMRES-33: a Tom widget built with a literal tomId: its '
      'required keys must be there, a text it does not read is reported',
      () async {
        package(
          'tom_flutter_ui',
          const {},
          extra: {
            textKeysFile: jsonEncode({
              'wrappers': {
                'TomElevatedButton': [
                  {'suffix': 'label', 'kind': 'text', 'presence': 'required'},
                  {'suffix': 'tooltip', 'kind': 'text', 'presence': 'optional'},
                ],
              },
              'formFields': {
                'TomTextField': [
                  {'suffix': 'label', 'kind': 'text', 'presence': 'required'},
                  {'suffix': 'hint', 'kind': 'text', 'presence': 'optional'},
                ],
              },
            }),
          },
        );
        package(
          'rename_demo',
          {
            'en': {
              'rename': {
                'nameField': {'hint': 'e.g. notes.txt', 'colour': 'blue'},
                'okButton': {'label': 'OK'},
              },
            },
          },
          extra: {
            'lib/rename.dart': '''
// TomTextField(tomId: 'commented') is a comment.
final ui = TomDialog(
  tomId: 'renameDialog',
  child: TomTextField(
    tomId: 'nameField',
    onChanged: (v) => TomElevatedButton(tomId: 'okButton'),
  ),
  title: 'TomTextField(tomId: "inString")',
);
''',
          },
        );
        application(mounts, packages: ['rename_demo', 'tom_flutter_ui']);
        final run = (await runTomResources(app))!;
        expect(
          run.findings.map((f) => f.toString()),
          unorderedEquals([
            allOf(
              contains('required_key_missing'),
              contains('"files.rename.nameField" lacks "label"'),
              contains('TomTextField'),
            ),
            allOf(
              contains('key_not_read'),
              contains('"files.rename.nameField.colour"'),
            ),
          ]),
        );
      },
    );

    test('BK-TOMRES-37: widgets sharing a tomId read their keys together: a '
        'menu item whose text child reads the label reports nothing', () async {
      package(
        'tom_flutter_ui',
        const {},
        extra: {
          textKeysFile: jsonEncode({
            'wrappers': {
              'TomPopupMenuItem': <Object?>[],
              'TomText': [
                {'suffix': 'label', 'kind': 'text', 'presence': 'required'},
              ],
            },
            'formFields': <String, Object?>{},
          }),
        },
      );
      package(
        'rename_demo',
        {
          'en': {
            'menu': {
              'closeItem': {'label': 'Close', 'icon': 'x'},
            },
          },
        },
        extra: {
          'lib/menu.dart': '''
final item = TomPopupMenuItem<String>(
  tomId: 'closeItem',
  child: TomText(tomId: 'closeItem'),
);
''',
        },
      );
      application(mounts, packages: ['rename_demo', 'tom_flutter_ui']);
      final run = (await runTomResources(app))!;
      expect(run.findings.map((f) => f.toString()), [
        allOf(
          contains('key_not_read'),
          contains('"files.menu.closeItem.icon"'),
          contains('TomPopupMenuItem, TomText'),
        ),
      ]);
    });

    test('BK-TOMRES-41: key directives are resolved at build time and gone '
        'from the shipped file; deferred references stay as written', () async {
      package('rename_demo', {
        'en': {
          'common': {
            'buttons': {'ok': 'OK', 'cancel': 'Cancel'},
          },
          'dialog': {'buttons@..common.buttons@.': '...'},
          'salutation': {
            'female': r'Dear Mrs ${name}',
            'other': r'Dear ${name}',
          },
          'greeting': r'@ref:.salutation.${gender}, .salutation.other',
        },
      });
      application(mounts, packages: ['rename_demo']);
      final run = (await runTomResources(app))!;
      expect(run.findings, isEmpty);
      final files = read('assets/resources/my_app_en.json')['files'] as Map;
      expect(files['dialog'], {'ok': 'OK', 'cancel': 'Cancel'});
      expect(
        files['greeting'],
        r'@ref:.salutation.${gender}, .salutation.other',
      );
    });

    test('BK-TOMRES-42: a deferred reference without a literal last '
        'alternative is a warning; its marker the code never passes a '
        'warning too', () async {
      package('rename_demo', {
        'en': {
          'salutation': {'female': 'Dear Mrs', 'male': 'Dear Mr'},
          'greeting': r'Dear ${name}',
          'pick': r'@ref:.salutation.${gender}',
        },
        'de': {
          'salutation': {'female': 'Liebe Frau', 'male': 'Lieber Herr'},
          'greeting': r'@ref:.salutation.${gender}, .salutation.female',
          'pick': r'@ref:.salutation.${gender}',
        },
      });
      application('$mounts  languages: [en, de]\n', packages: ['rename_demo']);
      final run = (await runTomResources(app))!;
      expect(run.hasErrors, isFalse);
      final byKind = <String, List<String>>{};
      for (final f in run.findings) {
        (byKind[f.kind] ??= []).add(f.message);
      }
      expect(byKind['deferred_without_fallback'], hasLength(2));
      expect(
        byKind['parameter_not_passed']!.single,
        contains(r'de "files.greeting" uses ${gender}'),
      );
      expect(byKind.containsKey('parameter_unused'), isFalse);
    });

    test(
      'BK-TOMRES-43: a deferred reference whose literal alternative does '
      'not exist, and a directive with an unknown mode, fail the assembly',
      () async {
        package('rename_demo', {
          'en': {'greeting': r'@ref:.salutation.${gender}, .nothing'},
        });
        application(mounts, packages: ['rename_demo']);
        await expectLater(runTomResources(app), fails('"files.nothing"'));
        package('rename_demo', {
          'en': {
            'common': {'ok': 'OK'},
            'dialog': {'ok@.common@.': 'merge'},
          },
        });
        await expectLater(runTomResources(app), fails('unknown mode "merge"'));
      },
    );

    test('BK-TOMRES-40: a widget whose element suffix has its own key list '
        '(a search box) is checked against that list', () async {
      const label = {'suffix': 'label', 'kind': 'text', 'presence': 'required'};
      const hint = {'suffix': 'hint', 'kind': 'text', 'presence': 'required'};
      package(
        'tom_flutter_ui',
        const {},
        extra: {
          textKeysFile: jsonEncode({
            'wrappers': {
              'TomTextField': [label, hint],
            },
            'wrappersBySuffix': {
              'TomTextField': {
                'SearchField': [hint],
              },
            },
            'formFields': <String, Object?>{},
          }),
        },
      );
      package(
        'rename_demo',
        {
          'en': {
            'find': {
              'querySearchField': {'hint': 'Find'},
              'labelledSearchField': {'hint': 'Find', 'label': 'Unused'},
              'emptySearchField': {'label': 'Unused'},
              'nameField': {'hint': 'e.g. Ada'},
            },
          },
        },
        extra: {
          'lib/find.dart': '''
final a = TomTextField(tomId: 'querySearchField');
final b = TomTextField(tomId: 'labelledSearchField');
final c = TomTextField(tomId: 'emptySearchField');
final d = TomTextField(tomId: 'nameField');
''',
        },
      );
      application(mounts, packages: ['rename_demo', 'tom_flutter_ui']);
      final run = (await runTomResources(app))!;
      expect(
        run.findings.map((f) => f.toString()),
        unorderedEquals([
          allOf(
            contains('key_not_read'),
            contains('"files.find.labelledSearchField.label"'),
          ),
          allOf(
            contains('required_key_missing'),
            contains('"files.find.emptySearchField" lacks "hint"'),
          ),
          allOf(
            contains('key_not_read'),
            contains('"files.find.emptySearchField.label"'),
          ),
          allOf(
            contains('required_key_missing'),
            contains('"files.find.nameField" lacks "label"'),
          ),
        ]),
      );
    });

    test(
      'BK-TOMRES-38: a named hierarchy is no stem of an assembly: @ref into '
      'one fails as a missing target, a text importing from one is a warning',
      () async {
        package('rename_demo', {
          'en': {
            'mail': {'hello': 'Hello @{mail.hello@tom_default}'},
          },
        });
        application(mounts, packages: ['rename_demo']);
        final run = (await runTomResources(app))!;
        expect(run.findings.map((f) => f.toString()), [
          allOf(
            contains('warning'),
            contains('named_hierarchy'),
            contains('"files.mail.hello"'),
            contains('tom_default'),
          ),
        ]);
        expect(run.written, isNotEmpty);

        package('rename_demo', {
          'en': {'ok': '@ref:buttons.ok@tom_default'},
        });
        await expectLater(
          runTomResources(app),
          throwsA(
            isA<TomResourcesException>().having(
              (e) => e.message,
              'message',
              allOf(contains('the en texts'), contains('buttons.ok')),
            ),
          ),
        );
      },
    );

    test(
      'BK-TOMRES-44: a raw text is shipped as written and never checked; '
      'a translation that differs from its reference in being raw is a warning',
      () async {
        package('rename_demo', {
          'en': {
            'help': r'@raw:Write ${name} and @{x}; ${ stays.',
            'greeting': r'Hello ${name}',
          },
          'de': {
            'help': r'@raw:Schreibe ${name} und @{x}; ${ bleibt.',
            'greeting': r'@raw:Hallo ${name}',
          },
        });
        application(
          '$mounts  languages: [en, de]\n',
          packages: ['rename_demo'],
        );
        final run = (await runTomResources(app))!;
        expect(run.findings.map((f) => f.toString()), [
          allOf(
            contains('warning'),
            contains('raw_mismatch'),
            contains('de "files.greeting" is a raw text'),
          ),
        ]);
        final de = read('assets/resources/my_app_de.json');
        expect(
          (de['files'] as Map)['help'],
          r'@raw:Schreibe ${name} und @{x}; ${ bleibt.',
        );
      },
    );

    test('BK-TOMRES-34: the code is read lexically: comments, strings, '
        'interpolation and nested widgets do not mislead it', () {
      const source = r'''
// TomTextField(tomId: 'a')
/* TomTextField(tomId: 'b') */
final x = 'TomTextField(tomId: "c")';
final y = TomTextField(tomId: 'id$z');
final w = TomCard(
  tomId: 'card',
  child: TomTextField(
    key: const Key('k'),
    tomId: 'field',
    decoration: Deco(tomId: 'notMine'),
  ),
);
final v = TomTextField<int>.number(tomId: r'raw');
''';
      final uses = widgetUsesIn(source, {'TomTextField', 'TomCard'});
      expect(uses.map((u) => '${u.widget}:${u.tomId}:${u.line}'), [
        'TomCard:card:5',
        'TomTextField:field:7',
        'TomTextField:raw:13',
      ]);
    });

    test('BK-TOMRES-35: functions and script-evaluator are validated', () {
      expect(
        () => TomResourcesConfig.parse({
          'mounts': [
            {'scope': 'a', 'package': 'b'},
          ],
          'functions': ['ok', 'not ok'],
        }),
        throwsA(isA<TomResourcesException>()),
      );
      expect(
        () => TomResourcesConfig.parse({
          'mounts': [
            {'scope': 'a', 'package': 'b'},
          ],
          'script-evaluator': 'yes',
        }),
        throwsA(isA<TomResourcesException>()),
      );
      final config = TomResourcesConfig.parse({
        'mounts': [
          {'scope': 'a', 'package': 'b'},
        ],
        'functions': ['dealerLine'],
        'script-evaluator': true,
      });
      expect(config.functions, ['dealerLine']);
      expect(config.scriptEvaluator, isTrue);
    });
  });

  test('BK-TOMRES-36: a check error fails :tom-resources and --check with '
      'its finding', () async {
    package('rename_demo', {
      'en': {'title': r'${name|shout}'},
    });
    application(mounts, packages: ['rename_demo']);
    for (final args in [
      [':tom-resources'],
      [':tom-resources', '--check'],
    ]) {
      final r = await Process.run('dart', [
        'run',
        _buildkit,
        '-R',
        root.path,
        '-s',
        root.path,
        '-p',
        'my_app',
        ...args,
      ], workingDirectory: root.path);
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, 1, reason: out);
      expect(out, contains('error: unknown_function'));
      expect(out, contains('nothing was written'));
    }
  });
}
