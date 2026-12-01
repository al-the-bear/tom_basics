// BK-TOMRES: `buildkit :tom-resources` — an application's resource files
// assembled from its packages' files, each package under the scope the
// application mounts it with: the texts from lib/resources/<package>_
// <language>.json (the workspace guideline _agent_guidelines/i18n.md,
// section 8) and the authorization file from lib/resources/<package>_auth.json
// and the application's auth_policy.yaml (ui_authorization.md, section 6).
// 1..13 and 17..22 call the assembly on fixture packages written under
// .dart_tool; 14..16 and 23..24 run the real executable, rooted there (-R),
// so the workspace is never read.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/tomresources/tom_resources.dart';

final _buildkit = p.join(Directory.current.path, 'bin', 'buildkit.dart');

/// The rename dialog's texts (the guideline's worked example).
const _rename = {
  'rename': {
    'renameDialog': {'title': 'Rename file'},
    'nameField': {'label': 'Name', 'hint': 'e.g. notes.txt'},
    'cancelButton': {'label': 'Cancel'},
  },
};

/// The rename dialog's authorization declarations (ui_authorization.md
/// section 9).
const _renameAuth = {
  'rename': {
    'renameDialog': <String, Object?>{},
    'nameField': {
      'tags': ['edit'],
    },
    'cancelButton': <String, Object?>{},
    'renameButton': {
      'tags': ['edit'],
    },
  },
};

/// The application's own texts.
const _app = {
  'main': {
    'mainPage': {'title': 'My app'},
  },
};

void main() {
  late Directory root;
  late String app;

  setUp(() {
    final base = Directory(p.join(Directory.current.path, '.dart_tool'))
      ..createSync(recursive: true);
    root = base.createTempSync('tom_resources_test_');
    app = p.join(root.path, 'my_app');
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// A package [name] beside the application with [files] by language.
  void package(String name, Map<String, Map<String, Object?>> files) {
    final dir = Directory(p.join(root.path, name))..createSync();
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: $name\n');
    for (final entry in files.entries) {
      File(p.join(dir.path, 'lib', 'resources', '${name}_${entry.key}.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({name: entry.value}));
    }
  }

  /// The application with its own texts, its `tom-resources:` section and
  /// a package configuration naming [packages] (and itself).
  void application(String section, {List<String> packages = const []}) {
    package('my_app', {'en': _app});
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

  test('BK-TOMRES-1: the packages under their scopes, the application\'s own '
      'too; written to the default output in the mounts\' order', () async {
    package('rename_demo', {'en': _rename});
    application(
      '''
  mounts:
    - scope: app
      package: my_app
    - scope: files
      package: rename_demo
''',
      packages: ['rename_demo'],
    );
    final run = (await runTomResources(app))!;
    expect(run.written, ['assets/resources/my_app_en.json']);
    final texts = read('assets/resources/my_app_en.json');
    expect(texts.keys, ['app', 'files']);
    expect(texts['app'], _app);
    expect(texts['files'], _rename);
    expect((texts['files']! as Map).keys, [
      'rename',
    ], reason: 'each block in its file\'s order');
  });

  test('BK-TOMRES-2: a package under two scopes appears twice; a nested '
      'scope nests one level deeper', () async {
    package('rename_demo', {'en': _rename});
    application(
      '''
  mounts:
    - scope: files
      package: rename_demo
    - scope: workbench.explorer
      package: rename_demo
''',
      packages: ['rename_demo'],
    );
    await runTomResources(app);
    expect(read('assets/resources/my_app_en.json'), {
      'files': _rename,
      'workbench': {'explorer': _rename},
    });
  });

  test('BK-TOMRES-3: an unchanged input gives an unchanged file; --check '
      'reports a file that differs and writes nothing', () async {
    package('rename_demo', {'en': _rename});
    application(
      '''
  mounts:
    - scope: files
      package: rename_demo
''',
      packages: ['rename_demo'],
    );
    await runTomResources(app);
    final file = File(p.join(app, 'assets/resources/my_app_en.json'));
    final first = file.readAsStringSync();
    final again = (await runTomResources(app))!;
    expect(again.written, isEmpty);
    expect(again.unchanged, ['assets/resources/my_app_en.json']);
    expect(file.readAsStringSync(), first);
    expect((await runTomResources(app, check: true))!.differing, isEmpty);

    file.writeAsStringSync('{}\n');
    final checked = (await runTomResources(app, check: true))!;
    expect(checked.differing, ['assets/resources/my_app_en.json']);
    expect(file.readAsStringSync(), '{}\n', reason: '--check writes nothing');
  });

  test('BK-TOMRES-4: the overrides file is laid over the result; Tom Core\'s '
      'global captions are added', () async {
    package('rename_demo', {'en': _rename});
    application(
      '''
  overrides: lib/resources/overrides_{language}.json
  mounts:
    - scope: files
      package: rename_demo
''',
      packages: ['rename_demo'],
    );
    File(p.join(app, 'lib/resources/overrides_en.json')).writeAsStringSync(
      jsonEncode({
        'files': {
          'rename': {
            'renameDialog': {'title': 'Rename this file'},
          },
        },
        'form': {'cancel': 'Abort'},
      }),
    );
    await runTomResources(app);
    final texts = read('assets/resources/my_app_en.json');
    expect(((texts['files']! as Map)['rename'] as Map)['renameDialog'], {
      'title': 'Rename this file',
    });
    expect(texts['form'], {'cancel': 'Abort'});
  });

  test('BK-TOMRES-5: a language a package lacks is filled from the reference '
      'language, a missing entry too, each with a warning', () async {
    package('rename_demo', {
      'en': _rename,
      'de': {
        'rename': {
          'renameDialog': {'title': 'Datei umbenennen'},
        },
      },
    });
    package('other_demo', {
      'en': {
        'other': {
          'okButton': {'label': 'OK'},
        },
      },
    });
    application(
      '''
  languages: [en, de]
  mounts:
    - scope: files
      package: rename_demo
    - scope: other
      package: other_demo
''',
      packages: ['rename_demo', 'other_demo'],
    );
    final run = (await runTomResources(app))!;
    expect(run.written, [
      'assets/resources/my_app_en.json',
      'assets/resources/my_app_de.json',
    ]);
    final de = read('assets/resources/my_app_de.json');
    final rename = (de['files']! as Map)['rename'] as Map;
    expect(rename['renameDialog'], {'title': 'Datei umbenennen'});
    expect(rename['nameField'], {'label': 'Name', 'hint': 'e.g. notes.txt'});
    expect(rename.keys, ['renameDialog', 'nameField', 'cancelButton']);
    expect(de['other'], {
      'other': {
        'okButton': {'label': 'OK'},
      },
    });
    expect(run.warnings, hasLength(2));
    expect(run.warnings[0], contains('rename_demo_de.json lacks 2 entries'));
    expect(run.warnings[0], contains('rename.nameField'));
    expect(run.warnings[1], contains('other_demo has no other_demo_de.json'));
  });

  test('BK-TOMRES-6: the Dart source holds every language\'s map', () async {
    package('rename_demo', {'en': _rename});
    application(
      r'''
  languages: [en]
  dart: lib/generated/{app}_texts.g.dart
  mounts:
    - scope: files
      package: rename_demo
''',
      packages: ['rename_demo'],
    );
    final run = (await runTomResources(app))!;
    expect(run.written, contains('lib/generated/my_app_texts.g.dart'));
    final source = File(
      p.join(app, 'lib/generated/my_app_texts.g.dart'),
    ).readAsStringSync();
    expect(
      source,
      contains(
        'const Map<String, Map<String, Object?>> '
        'textResources = <String, Object?>{',
      ),
    );
    expect(source, contains("'en': <String, Object?>{"));
    expect(source, contains("'title': 'Rename file',"));
  });

  test(
    'BK-TOMRES-7: the Dart source escapes quotes, dollars and line breaks',
    () {
      final source = dartTextResources({
        'en': {
          'a': {'text': "it's \$5\nnow"},
        },
      }, app: 'x');
      expect(source, contains(r"'text': 'it\'s \$5\nnow',"));
    },
  );

  group('the reports', () {
    test('BK-TOMRES-8: a mounted package without a file for the reference '
        'language', () async {
      package('rename_demo', {'de': _rename});
      application(
        '''
  mounts:
    - scope: files
      package: rename_demo
''',
        packages: ['rename_demo'],
      );
      await expectLater(
        runTomResources(app),
        fails(
          'the package rename_demo (mounted at "files") has no '
          'rename_demo_en.json',
        ),
      );
    });

    test('BK-TOMRES-9: two mounts at the same scope', () async {
      package('rename_demo', {'en': _rename});
      package('other_demo', {'en': _rename});
      application(
        '''
  mounts:
    - scope: files
      package: rename_demo
    - scope: files
      package: other_demo
''',
        packages: ['rename_demo', 'other_demo'],
      );
      await expectLater(
        runTomResources(app),
        fails(
          'the mount of other_demo at "files" would overwrite the mount '
          'of rename_demo at the same scope',
        ),
      );
    });

    test('BK-TOMRES-10: a scope that is an entry of a package mounted above '
        'it, in either order', () async {
      package('rename_demo', {'en': _rename});
      application(
        '''
  mounts:
    - scope: app
      package: my_app
    - scope: app.main
      package: rename_demo
''',
        packages: ['rename_demo'],
      );
      await expectLater(
        runTomResources(app),
        fails(
          'the mount of rename_demo at "app.main" would overwrite the '
          'entry "app.main" of my_app (mounted at "app")',
        ),
      );
      application(
        '''
  mounts:
    - scope: app.main
      package: rename_demo
    - scope: app
      package: my_app
''',
        packages: ['rename_demo'],
      );
      await expectLater(
        runTomResources(app),
        fails('both place the entry "app.main"'),
      );
    });

    test('BK-TOMRES-11: a package mounted inside another\'s block where the '
        'block has no such entry is no conflict', () async {
      package('rename_demo', {'en': _rename});
      application(
        '''
  mounts:
    - scope: app
      package: my_app
    - scope: app.files
      package: rename_demo
''',
        packages: ['rename_demo'],
      );
      await runTomResources(app);
      expect((read('assets/resources/my_app_en.json')['app']! as Map).keys, [
        'main',
        'files',
      ]);
    });

    test(
      'BK-TOMRES-12: an override for an entry that does not exist',
      () async {
        package('rename_demo', {'en': _rename});
        application(
          '''
  overrides: lib/resources/overrides_{language}.json
  mounts:
    - scope: files
      package: rename_demo
''',
          packages: ['rename_demo'],
        );
        File(p.join(app, 'lib/resources/overrides_en.json')).writeAsStringSync(
          jsonEncode({
            'files': {
              'rename': {
                'deleteButton': {'label': 'Delete'},
              },
            },
          }),
        );
        await expectLater(
          runTomResources(app),
          fails(
            'the overrides for en name "files.rename.deleteButton", which '
            'the assembled file does not have',
          ),
        );
      },
    );

    test('BK-TOMRES-13: a scope Tom Core refuses, a package the application '
        'does not depend on, a section without mounts', () async {
      for (final scope in ['a..b', '.a', 'a.', 'a-b']) {
        expect(
          () => TomResourcesConfig.parse({
            'mounts': [
              {'scope': scope, 'package': 'x'},
            ],
          }),
          fails('the scope "$scope" of the mount of x'),
        );
      }
      expect(
        () => TomResourcesConfig.parse({'mounts': []}),
        fails('mounts must be a non-empty list'),
      );
      expect(
        () => TomResourcesConfig.parse({
          'langs': ['en'],
          'mounts': [
            {'scope': 'a', 'package': 'x'},
          ],
        }),
        fails('unknown key "langs"'),
      );
      application('''
  mounts:
    - scope: files
      package: missing_demo
''');
      await expectLater(
        runTomResources(app),
        fails(
          'the package missing_demo is mounted but not among the '
          'application\'s dependencies',
        ),
      );
    });
  });

  group('the authorization file', () {
    void appWithAuth({String policy = ''}) {
      package('rename_demo', {'en': _rename, 'auth': _renameAuth});
      package('plain_demo', {'en': _rename});
      application(
        '''
  mounts:
    - scope: files
      package: rename_demo
    - scope: workbench.explorer
      package: rename_demo
    - scope: plain
      package: plain_demo
''',
        packages: ['rename_demo', 'plain_demo'],
      );
      if (policy.isNotEmpty) {
        File(p.join(app, 'auth_policy.yaml')).writeAsStringSync(policy);
      }
    }

    test(
      'BK-TOMRES-17: each package\'s declarations under its scopes, a '
      'package without a file skipped; the text files hold none of it',
      () async {
        appWithAuth();
        final run = (await runTomResources(app))!;
        expect(run.written, [
          'assets/resources/my_app_en.json',
          'assets/resources/my_app_auth.json',
        ]);
        final auth = read('assets/resources/my_app_auth.json');
        expect(auth.keys, ['catalogue'], reason: 'no policy, no policy key');
        expect(auth['catalogue'], {
          'files': _renameAuth,
          'workbench': {'explorer': _renameAuth},
        });
        final texts = read('assets/resources/my_app_en.json');
        expect(jsonEncode(texts), isNot(contains('tags')));
        expect(texts['files'], _rename);
      },
    );

    test(
      'BK-TOMRES-18: no package with a file and no policy: no file',
      () async {
        package('plain_demo', {'en': _rename});
        application(
          '''
  mounts:
    - scope: plain
      package: plain_demo
''',
          packages: ['plain_demo'],
        );
        expect((await runTomResources(app))!.written, [
          'assets/resources/my_app_en.json',
        ]);
        expect(
          File(p.join(app, 'assets/resources/my_app_auth.json')).existsSync(),
          isFalse,
        );
      },
    );

    test('BK-TOMRES-19: the policy follows the catalogue as written; an '
        'unchanged input gives an unchanged file; auth-output and '
        'auth-policy move them', () async {
      appWithAuth(
        policy: '''
global:
  paths:
    "files.rename.renameButton": read
roles:
  viewer:
    fallback: default
    tags:
      edit: read
  "*":
    fallback: closed
    paths:
      "workbench.explorer.*": read
''',
      );
      await runTomResources(app);
      final file = File(p.join(app, 'assets/resources/my_app_auth.json'));
      final first = file.readAsStringSync();
      final auth = jsonDecode(first) as Map<String, Object?>;
      expect(auth.keys, ['catalogue', 'policy']);
      final policy = auth['policy']! as Map<String, Object?>;
      expect(policy.keys, ['global', 'roles']);
      expect((policy['roles']! as Map).keys, ['viewer', '*']);
      expect(
        (await runTomResources(app))!.unchanged,
        contains('assets/resources/my_app_auth.json'),
      );
      expect(file.readAsStringSync(), first);

      final buildkitYaml = File(p.join(app, 'buildkit.yaml'));
      buildkitYaml.writeAsStringSync(
        buildkitYaml.readAsStringSync().replaceFirst(
          'tom-resources:\n',
          'tom-resources:\n  auth-output: build/{app}_grades.json\n'
              '  auth-policy: config/policy.yaml\n',
        ),
      );
      File(p.join(app, 'config', 'policy.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('roles:\n  editor:\n    fallback: default\n');
      await runTomResources(app);
      expect(read('build/my_app_grades.json')['policy'], {
        'roles': {
          'editor': {'fallback': 'default'},
        },
      });
    });

    test('BK-TOMRES-20: the texts\' collision rules: two mounts at one '
        'scope, a mount inside another\'s entry', () {
      package('rename_demo', {'en': _rename, 'auth': _renameAuth});
      package('other_demo', {
        'en': {
          'x': {
            'yText': {'label': 'Y'},
          },
        },
        'auth': {'renameButton': <String, Object?>{}},
      });
      void mountOtherAt(String scope) => application(
        '''
  mounts:
    - scope: files
      package: rename_demo
    - scope: $scope
      package: other_demo
''',
        packages: ['rename_demo', 'other_demo'],
      );
      AuthResourcesResult? assemble() => assembleAuthorization(
        TomResourcesConfig.load(app)!,
        ResourceSources.ofProject(app),
      );

      mountOtherAt('files');
      expect(
        assemble,
        fails(
          'the mount of other_demo at "files" would overwrite the mount of '
          'rename_demo at the same scope',
        ),
      );
      mountOtherAt('files.rename');
      expect(
        assemble,
        fails(
          'the mount of other_demo at "files.rename" would overwrite the '
          'entry "files.rename" of rename_demo (mounted at "files")',
        ),
      );
    });

    test('BK-TOMRES-21: a package file Tom Core refuses names the file and '
        'the entry', () async {
      package('rename_demo', {
        'en': _rename,
        'auth': {
          'rename': {
            'renameButton': {
              'tags': ['danger'],
            },
          },
        },
      });
      application(
        '''
  mounts:
    - scope: files
      package: rename_demo
''',
        packages: ['rename_demo'],
      );
      await expectLater(
        runTomResources(app),
        fails(
          'rename_demo_auth.json: rename_demo.rename.renameButton.tags[0]: '
          'unknown tag',
        ),
      );
    });

    group('BK-TOMRES-22: the policy is checked against the catalogue', () {
      Future<void> expectRefused(String policy, String text) async {
        appWithAuth(policy: policy);
        await expectLater(runTomResources(app), fails(text));
      }

      test('an unknown tag', () async {
        await expectRefused(
          'roles:\n  viewer:\n    fallback: default\n'
              '    tags:\n      danger: none\n',
          'auth_policy.yaml: roles.viewer.tags.danger: unknown tag',
        );
      });

      test('an unknown grade', () async {
        await expectRefused(
          'roles:\n  viewer:\n    fallback: default\n'
              '    paths:\n      "files.*": hidden\n',
          'auth_policy.yaml: roles.viewer.paths.files.*: unknown grade',
        );
      });

      test('a role without a fallback', () async {
        await expectRefused(
          'roles:\n  viewer:\n    tags:\n      edit: read\n',
          'auth_policy.yaml: roles.viewer: a role must state its fallback',
        );
      });

      test('a pattern that matches no element', () async {
        await expectRefused(
          'roles:\n  viewer:\n    fallback: default\n'
              '    paths:\n      "files.rename.renameButon": none\n',
          'auth_policy.yaml: roles.viewer.paths.files.rename.renameButon: '
              'the pattern "files.rename.renameButon" matches no element',
        );
      });

      test('a pattern under a package without elements', () async {
        await expectRefused(
          'global:\n  paths:\n    "plain.*": none\n',
          'auth_policy.yaml: global.paths.plain.*: the pattern "plain.*" '
              'matches no element',
        );
      });

      test('an exact path naming a section', () async {
        await expectRefused(
          'global:\n  paths:\n    "files.rename": none\n',
          'the pattern "files.rename" matches no element',
        );
      });
    });
  });

  group('the command', () {
    setUp(() {
      File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    });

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

    void appWithRename({bool auth = false}) {
      package('rename_demo', {'en': _rename, if (auth) 'auth': _renameAuth});
      application(
        '''
  mounts:
    - scope: files
      package: rename_demo
''',
        packages: ['rename_demo'],
      );
    }

    test('BK-TOMRES-14: :tom-resources writes the file; --check then passes, '
        'and fails once the file is changed', () async {
      appWithRename();
      var r = await buildkit(['-p', 'my_app', ':tom-resources']);
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains('wrote assets/resources/my_app_en.json'));
      expect(read('assets/resources/my_app_en.json')['files'], _rename);

      r = await buildkit(['-p', 'my_app', ':tom-resources', '--check']);
      expect(r.exitCode, 0, reason: out(r));

      File(
        p.join(app, 'assets/resources/my_app_en.json'),
      ).writeAsStringSync('{}\n');
      r = await buildkit(['-p', 'my_app', ':tom-resources', '--check']);
      expect(r.exitCode, 1, reason: out(r));
      expect(
        out(r),
        contains(
          'differs from a fresh assembly: '
          'assets/resources/my_app_en.json',
        ),
      );
    });

    test('BK-TOMRES-15: a report fails the command with its message', () async {
      appWithRename();
      File(
        p.join(root.path, 'rename_demo/lib/resources/rename_demo_en.json'),
      ).deleteSync();
      final r = await buildkit(['-p', 'my_app', ':tom-resources']);
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('has no rename_demo_en.json'));
    });

    test('BK-TOMRES-23: --check covers the authorization file', () async {
      appWithRename(auth: true);
      var r = await buildkit(['-p', 'my_app', ':tom-resources']);
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains('wrote assets/resources/my_app_auth.json'));
      r = await buildkit(['-p', 'my_app', ':tom-resources', '--check']);
      expect(r.exitCode, 0, reason: out(r));

      File(
        p.join(app, 'auth_policy.yaml'),
      ).writeAsStringSync('roles:\n  viewer:\n    fallback: default\n');
      r = await buildkit(['-p', 'my_app', ':tom-resources', '--check']);
      expect(r.exitCode, 1, reason: out(r));
      expect(
        out(r),
        contains(
          'differs from a fresh assembly: assets/resources/my_app_auth.json',
        ),
      );
    });

    test('BK-TOMRES-24: a refused policy fails the command with its '
        'message', () async {
      appWithRename(auth: true);
      File(
        p.join(app, 'auth_policy.yaml'),
      ).writeAsStringSync('roles:\n  viewer:\n    fallback: open\n');
      final r = await buildkit(['-p', 'my_app', ':tom-resources']);
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('auth_policy.yaml: roles.viewer.fallback'));
    });

    test('BK-TOMRES-16: :build assembles the text resources before its '
        'build step', () async {
      appWithRename();
      File(p.join(app, 'buildkit.yaml')).writeAsStringSync(
        '${File(p.join(app, 'buildkit.yaml')).readAsStringSync()}'
        'build: test -f assets/resources/my_app_en.json\n',
      );
      final r = await buildkit(['-p', 'my_app', ':build']);
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains('wrote assets/resources/my_app_en.json'));
    });
  });
}
