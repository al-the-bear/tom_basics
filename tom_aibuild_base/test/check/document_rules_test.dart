/// The rule classes R-CFG (`docs.config-reference`) and R-API (`docs.api-names`):
/// the secrets manager's configuration reference check
/// (`config_lib.mjs` / `config.test.mjs`) ported and made general, the
/// reverse direction, which packages the rules are on for, names a
/// document gives against the code, vocabulary tables against an enum or a
/// JSON list, and the path parameters that put files outside the package
/// into the cache key.
///
/// Test IDs: AIBBAS-DOC-1..13.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

void main() {
  group(
    'docs.config-reference: what counts as read (config.test.mjs, ported)',
    () {
      test('AIBBAS-DOC-1: every language\'s lookup is found; prefixes add the '
          'quoted and expanded names [2026-12-23]', () {
        final names = environmentNamesIn(
          [
            "final d = Platform.environment['TSM_DATA_DIR'];",
            "final h = env['HOME'];",
            "const f = String.fromEnvironment('TOM_FLAVOR');",
            'const s = process.env.TSM_SERVICE;',
            'x = os.environ.get("TSM_ONE")',
            'y := os.Getenv("TSM_TWO")',
            'let z = std::env::var("TSM_THREE");',
            'String w = System.getenv("TSM_FOUR");',
            'const char *v = getenv("TSM_FIVE");',
            "final variable = os == 'macos' ? 'TMPDIR' : 'XDG_RUNTIME_DIR';",
            'variable = "TMPDIR" if system == "macos" else "XDG_RUNTIME_DIR"',
            'DEVELOPMENT_TEAM = "\$(TSM_TEAM_ID)";',
            'echo "\${TSM_SIX}" \$TSM_SEVEN %TSM_EIGHT% \$env:TSM_NINE',
          ].join('\n'),
          prefixes: const ['TSM_'],
        );
        for (final n in [
          'TSM_DATA_DIR',
          'HOME',
          'TOM_FLAVOR',
          'TSM_SERVICE',
          'TSM_ONE',
          'TSM_TWO',
          'TSM_THREE',
          'TSM_FOUR',
          'TSM_FIVE',
          'TMPDIR',
          'XDG_RUNTIME_DIR',
          'TSM_TEAM_ID',
          'TSM_SIX',
          'TSM_SEVEN',
          'TSM_EIGHT',
          'TSM_NINE',
        ]) {
          expect(names, contains(n), reason: n);
        }
        // A C macro or a Python string that is no variable is not taken.
        expect(
          environmentNamesIn(
            "return TSM_OK;\nstatus = 'OK' if passed else 'FAILED'\n"
            'if (kind == TSM_ERR_LOCKED) {}',
          ),
          isEmpty,
        );
      });

      test('AIBBAS-DOC-2: a name stands in a code span alone or bounded; the '
          'variables a reference lists are its table and list spans; '
          'lowerCamel fields as their variables [2026-12-23]', () {
        const spans = [
          'tsm.key-file.<id>',
          'refreshMinutes',
          'TSM_DATA_DIR=/srv',
        ];
        expect(inSpans('tsm.key-file.', spans), isTrue);
        expect(inSpans('refreshMinutes', spans), isTrue);
        expect(inSpans('TSM_DATA_DIR', spans), isTrue);
        expect(inSpans('refresh', spans), isFalse);
        expect(inSpans('TSM_DATA', spans), isFalse);
        expect(
          documentedVariables('''
Prose naming `TOM_PROSE` is no listing.

| Variable | Meaning |
| --- | --- |
| `TOM_A` | a |
| `\$TOM_B`, `%TOM_C%` | b, c |

- `\${TOM_D}`: d
- `not_a_variable`

```text
| `TOM_IN_FENCE` |
```
'''),
          [(5, 'TOM_A'), (6, 'TOM_B'), (6, 'TOM_C'), (8, 'TOM_D')],
        );
        expect(screamingSnake('jwtAlgorithm'), 'JWT_ALGORITHM');
        expect(screamingSnake('otlpEndpoint2Url'), 'OTLP_ENDPOINT2_URL');
      });
    },
  );

  group('docs.config-reference on a package', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_doc_');
      root = tmp.resolveSymbolicLinksSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    Future<List<String>> run(
      CheckRule rule,
      String project, [
      Map<String, Object?> settings = const {},
    ]) async {
      final findings = await rule.check(
        RuleContext(
          scope: RuleScope(RuleRunClass.project, project),
          parameters: {
            for (final x in rule.parameters) x.name: x.defaultValue,
            ...settings,
          },
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: project,
            files: listScopeFiles(root, p.join(root, project)),
          ),
        ),
      );
      return [for (final f in findings) '${f.code} ${f.evidence}'];
    }

    test('AIBBAS-DOC-3: a Tom library reading a variable without a '
        'reference; the standard variables, comments, tests and tool '
        'scripts are no configuration [2026-12-23]', () async {
      write('lib_a/pubspec.yaml', 'name: tom_lib_a\n');
      write('lib_a/lib/src/a.dart', '''
// Platform.environment['TOM_IN_COMMENT'] is not read.
final mode = Platform.environment['TOM_MODE'];
final home = Platform.environment['HOME'];
final runtime = Platform.environment['XDG_RUNTIME_DIR'];
''');
      write(
        'lib_a/test/a_test.dart',
        "final t = Platform.environment['TOM_TEST'];\n",
      );
      write(
        'lib_a/tool/x.dart',
        "final t = Platform.environment['TOM_TOOL'];\n",
      );
      final rule = const ConfigReferenceRule();
      expect(await run(rule, 'lib_a'), [
        'docs.config-reference.undocumented TOM_MODE',
      ]);
      // A package of another family is not judged.
      write('other/pubspec.yaml', 'name: other_pkg\n');
      write(
        'other/lib/o.dart',
        "final m = Platform.environment['TOM_MODE'];\n",
      );
      expect(await run(rule, 'other'), isEmpty);
    });

    test('AIBBAS-DOC-4: both ways against a reference: a read name it lacks, '
        'a listed variable no code mentions; one only a test or a build file '
        'mentions is read [2026-12-23]', () async {
      write('lib_b/pubspec.yaml', 'name: tom_lib_b\n');
      write('lib_b/lib/b.dart', '''
final a = Platform.environment['TOM_A'];
final b = Platform.environment['TOM_B'];
''');
      write(
        'lib_b/test/b_test.dart',
        "final t = Platform.environment['TOM_TEST_ONLY'];\n",
      );
      write('lib_b/CMakeLists.txt', 'option(TOM_BUILD_OPTION "x" ON)\n');
      write('lib_b/doc/configuration.md', '''
# Configuration

| Variable | Meaning |
| --- | --- |
| `TOM_A` | read |
| `TOM_GONE` | read nowhere |
| `TOM_TEST_ONLY` | the tests' |
| `TOM_BUILD_OPTION` | CMake, set by the CI |
''');
      expect(await run(const ConfigReferenceRule(), 'lib_b'), [
        'docs.config-reference.undocumented TOM_B',
        'docs.config-reference.unread TOM_GONE',
      ]);
    });

    test('AIBBAS-DOC-5: an application is judged only when its settings '
        'name its reference; roots beyond the package, setting readers, '
        'prefixes over the standard variables (config.test.mjs\'s tree '
        'case) [2026-12-23]', () async {
      write('app/pubspec.yaml', 'name: tom_app\n');
      write('app/bin/app.dart', "final x = Platform.environment['TSM_A'];\n");
      final rule = const ConfigReferenceRule();
      expect(await run(rule, 'app'), isEmpty);
      write('pkg/lib/src/a.dart', '''
final x = Platform.environment['TSM_A'];
const k = 'tsm.alpha';
final xdg = Platform.environment['XDG_DATA_HOME'];
''');
      write(
        'pkg/test/a_test.dart',
        "final y = Platform.environment['TSM_TEST_ONLY'];\n",
      );
      write(
        'pkg/test/fixtures/f.dart',
        "final z = Platform.environment['TSM_FIXTURE'];\n",
      );
      write(
        'tom_secrets_ui/lib/src/prefs.dart',
        "static const view = 'view.layout';\n",
      );
      write(
        'tom_secrets_core/lib/src/device_settings.dart',
        "Map<String, Object?> toJson() => {\n    'refreshMinutes': refreshMinutes,\n  };\n",
      );
      write(
        'doc/configuration.md',
        '`TSM_A`, `tsm.alpha` and `view.layout` but not the setting.\n',
      );
      final settings = {
        'reference': '../doc/configuration.md',
        'roots': ['..'],
        'envPrefixes': ['TSM_', 'XDG_'],
        'keySources': [
          {
            'files': '**/tom_secrets_core/lib/src/device_settings.dart',
            'patterns': [r"^\s*'([A-Za-z]+)':\s"],
          },
          {
            'files': '**/lib/**.dart',
            'patterns': [
              r'''['"](tsm\.[A-Za-z0-9_.-]*[A-Za-z0-9_.-])(?:['"]|\$)''',
            ],
          },
          {
            'files': '**/tom_secrets_ui/lib/**.dart',
            'patterns': [
              r"static const \w+\s*=\s*'([a-z][A-Za-z]*\.[a-z][A-Za-z]*)';",
            ],
          },
        ],
      };
      expect(await run(rule, 'app', settings), [
        'docs.config-reference.undocumented XDG_DATA_HOME',
        'docs.config-reference.undocumented refreshMinutes',
      ]);
      // A configuration class: its fields are set from their variables.
      write(
        'app/lib/config.dart',
        'class Config {\n  String? jwtAlgorithm;\n}\n',
      );
      write(
        'doc/configuration.md',
        '| `JWT_ALGORITHM` | x |\n| `JWT_ISSUER` | y |\n',
      );
      expect(
        await run(rule, 'app', {
          'reference': '../doc/configuration.md',
          'keySources': [
            {
              'files': 'lib/config.dart',
              'patterns': [r'^\s+String\?\s+([a-z]\w*);'],
              'case': 'screaming-snake',
            },
          ],
          'roots': ['.'],
        }),
        [
          'docs.config-reference.undocumented TSM_A',
          'docs.config-reference.unread JWT_ISSUER',
        ],
      );
    });
  });

  group('docs.api-names', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_api_');
      root = tmp.resolveSymbolicLinksSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    Future<List<String>> run(
      String project, [
      Map<String, Object?> settings = const {},
    ]) async {
      const rule = ApiNamesRule();
      final findings = await rule.check(
        RuleContext(
          scope: RuleScope(RuleRunClass.project, project),
          parameters: {
            for (final x in rule.parameters) x.name: x.defaultValue,
            ...settings,
          },
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: project,
            files: listScopeFiles(root, p.join(root, project)),
          ),
        ),
      );
      return [for (final f in findings) '${f.code} ${f.evidence}'];
    }

    test('AIBBAS-DOC-6: the API names of a span: own names, members of own '
        'types, calls only where asked [2026-12-23]', () {
      const own = ['Tom'];
      expect(apiNamesOf('TomStore', own, calls: false), [('TomStore', null)]);
      expect(apiNamesOf('TomStore.open()', own, calls: false), [
        ('TomStore', null),
        ('TomStore', 'open'),
      ]);
      expect(apiNamesOf('Tom', own, calls: false), isEmpty);
      expect(apiNamesOf('dart pub get', own, calls: false), isEmpty);
      expect(apiNamesOf('markEdited()', own, calls: false), isEmpty);
      expect(apiNamesOf('markEdited()', own, calls: true), [
        ('markEdited', null),
      ]);
      expect(apiNamesOf('Other.run()', own, calls: true), [('run', null)]);
    });

    test('AIBBAS-DOC-7: a name no code of the workspace has is absent; one '
        'the package has only as `_name` is private; another package\'s '
        'API, a doc comment\'s name and a fenced block [2026-12-23]', () async {
      write('pkg/pubspec.yaml', 'name: tom_pkg\n');
      write('pkg/lib/pkg.dart', '''
/// Mentions TomPhantom only in a doc comment.
class TomStore {
  void open() {}
  void _close() {}
}
''');
      write('sibling/pubspec.yaml', 'name: tom_sibling\n');
      write('sibling/lib/s.dart', 'class TomSibling {}\n');
      write('pkg/README.md', '''
# Pkg

`TomStore` opens with `TomStore.open()` and closes with `TomStore.close()`.
It works with `TomSibling` but not `TomPhantom`, nor `TomStore.vanish`.

```dart
final x = `TomInFence`;
```
''');
      expect(await run('pkg'), [
        'docs.api-names.private TomStore.close',
        'docs.api-names.absent TomPhantom',
        'docs.api-names.absent TomStore.vanish',
      ]);
    });

    test('AIBBAS-DOC-8: an application without settings is not judged; with '
        'documents and code beyond it, own prefixes and calls (webwork\'s '
        'specification check) it is [2026-12-23]', () async {
      write('app/pubspec.yaml', 'name: tom_app\n');
      write('app/bin/main.dart', 'void main() {}\n');
      write('app/README.md', '`TomNowhere`\n');
      expect(await run('app'), isEmpty);
      write(
        'code/lib/w.dart',
        'class WebworkDocument {\n  void apply() {}\n}\n',
      );
      write('specs/d1.md', '''
`WebworkDocument.apply()`, `WebworkFuture` (a later wave), `markEdited()`.
''');
      expect(
        await run('app', {
          'documents': ['../specs'],
          'code': ['../code/lib'],
          'ownPrefixes': ['Webwork'],
          'calls': true,
        }),
        [
          'docs.api-names.absent WebworkFuture',
          'docs.api-names.absent markEdited',
        ],
      );
    });

    test('AIBBAS-DOC-13: webwork\'s overview, its package bullets read as '
        'a document of the core package through `../`: a renamed method is '
        'absent, a member kept private is private, a name of another '
        'package of the workspace exists (check_overview_packages.py: its '
        'ABSENT and PRIVATE verdicts; ELSEWHERE is not judged) '
        '[2026-12-24]', () async {
      write('mods/tom_webwork_core/pubspec.yaml', 'name: tom_webwork_core\n');
      write('mods/tom_webwork_core/lib/core.dart', '''
class WebworkDocument {
  void apply() {}
  void _markEdited() {}
}
''');
      write('mods/tom_webwork_ui/pubspec.yaml', 'name: tom_webwork_ui\n');
      write('mods/tom_webwork_ui/lib/ui.dart', 'class WebworkOutlinePane {}\n');
      write('ai/quests/webwork/overview.webwork.md', '''
# Webwork

- **`tom_webwork_core`** — `WebworkDocument.apply()`, `WebworkDocument.markEdited()`,
  `WebworkDocument.revealAll()`; shown by `WebworkOutlinePane`.
''');
      expect(
        await run('mods/tom_webwork_core', {
          'documents': ['../../ai/quests/webwork/overview.webwork.md'],
          'ownPrefixes': ['Webwork'],
          'calls': true,
        }),
        [
          'docs.api-names.private WebworkDocument.markEdited',
          'docs.api-names.absent WebworkDocument.revealAll',
        ],
      );
    });

    test('AIBBAS-DOC-9: a vocabulary table against the code\'s enum, both '
        'ways, by marker and by heading; an enhanced enum\'s members are no '
        'values [2026-12-23]', () async {
      write('pkg/pubspec.yaml', 'name: tom_pkg\n');
      write('pkg/lib/kinds.dart', '''
enum TomKind {
  added,
  /// Doc.
  removed,
  @Deprecated('x') moved;

  const TomKind();
  bool get isSection => true;
}
''');
      write('pkg/README.md', '''
<!-- kinds -->

| Kind | Scope |
| --- | --- |
| `added` | section |
| `removed` | section |
| `renamed` | section |

<!-- /kinds -->
''');
      write('spec.md', '''
## 8.2 Change notification

| Kind | Scope |
| --- | --- |
| `added` | section |
| `removed` | section |
| `moved` | section |

## 8.3 Next
''');
      expect(
        enumValues(
          File(p.join(root, 'pkg/lib/kinds.dart')).readAsStringSync(),
          'TomKind',
        ),
        ['added', 'removed', 'moved'],
      );
      expect(
        await run('pkg', {
          'vocabularies': [
            {'document': 'README.md', 'marker': 'kinds', 'enum': 'TomKind'},
            {
              'document': '../spec.md',
              'heading': '8.2 Change notification',
              'enum': 'TomKind',
            },
          ],
        }),
        [
          'docs.api-names.vocabulary moved',
          'docs.api-names.vocabulary renamed',
        ],
      );
    });

    test('AIBBAS-DOC-10: a JSON list a document must name in its code spans '
        '(the secrets protocol\'s error kinds); a missing table or enum is a '
        'finding [2026-12-23]', () async {
      write('pkg/pubspec.yaml', 'name: tom_pkg\n');
      write('pkg/lib/p.dart', '');
      write(
        'protocol/schema/common.json',
        r'{"$defs": {"errorKind": {"enum": ["locked", "denied", "gone"]}}}',
      );
      write('protocol/protocol.md', '`locked` and `denied` are errors.\n');
      expect(jsonValues(r'{"a": [{"b": ["x"]}]}', '/a/0/b'), ['x']);
      expect(
        await run('pkg', {
          'vocabularies': [
            {
              'document': '../protocol/protocol.md',
              'json': '../protocol/schema/common.json',
              'pointer': r'/$defs/errorKind/enum',
              'spans': true,
            },
            {
              'document': '../protocol/protocol.md',
              'marker': 'none',
              'enum': 'TomKind',
            },
          ],
        }),
        [
          'docs.api-names.vocabulary gone',
          'docs.api-names.vocabulary enum TomKind',
        ],
      );
    });
  });

  group('through the runner', () {
    late ModelFixture f;
    late Directory cache;
    setUp(() {
      f = ModelFixture.create();
      cache = Directory.systemTemp.createTempSync('aibb_doc_run_');
    });
    tearDown(() {
      f.delete();
      cache.deleteSync(recursive: true);
    });

    Future<CheckRun> check({bool useCache = true}) async {
      final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
      return CheckRunner(
        model,
        rules: const [ConfigReferenceRule()],
        options: CheckOptions(
          useCache: useCache,
          toolVersion: 'test',
          cacheFolder: p.join(cache.path, 'verdicts'),
          hashCacheFile: p.join(cache.path, 'hashes.json'),
        ),
      ).run();
    }

    test('AIBBAS-DOC-11: the builtin rules declare their run classes; a '
        'reference outside the package (a path parameter) is in the cache '
        'key [2026-12-23]', () async {
      final byId = {for (final r in builtinRules) r.id: r};
      expect(byId['docs.config-reference']!.runClass, RuleRunClass.project);
      expect(byId['docs.api-names']!.runClass, RuleRunClass.project);
      expect(byId['docs.config-reference']!.inputs.deterministic, isTrue);
      expect(byId['docs.api-names']!.inputs.deterministic, isFalse);
      expect(byId['docs.config-reference']!.inputs.pathParameters, [
        'reference',
        'roots',
      ]);
      f.write('wa/pkg/one/pubspec.yaml', 'name: tom_one\nversion: 1.0.0\n');
      f.write(
        'wa/pkg/one/lib/one.dart',
        "final m = Platform.environment['TOM_ONE'];\n",
      );
      f.write(
        'wa/pkg/one/buildkit.yaml',
        'project_id: ONE\nchecks:\n  settings:\n    docs.config-reference:\n'
            '      reference: ../../docs/one_configuration.md\n',
      );
      f.write('wa/docs/one_configuration.md', '# One\n');
      var run = await check();
      ResultItem item(CheckRun r) => r.record.items.singleWhere(
        (i) => i.id == 'docs.config-reference' && i.scope.path == 'pkg/one',
      );
      expect(item(run).status, ResultStatus.fail);
      // Documented outside the package: the changed reference is a new key.
      f.write('wa/docs/one_configuration.md', '| `TOM_ONE` | one |\n');
      run = await check();
      expect(item(run).fromCache, isFalse);
      expect(item(run).status, ResultStatus.pass);
      run = await check();
      expect(item(run).fromCache, isTrue);
    });

    test('AIBBAS-DOC-12: a parameter string that names no file is no input; '
        'a folder brings every file below it [2026-12-23]', () async {
      f.write('wa/pkg/one/pubspec.yaml', 'name: tom_one\nversion: 1.0.0\n');
      f.write('wa/pkg/one/lib/one.dart', '');
      f.write(
        'wa/shared/cfg/a.dart',
        "final a = Platform.environment['TOM_SHARED'];\n",
      );
      f.write(
        'wa/pkg/one/buildkit.yaml',
        'project_id: ONE\nchecks:\n  settings:\n    docs.config-reference:\n'
            '      roots: [lib, ../../shared/cfg, no/such/folder]\n',
      );
      var run = await check();
      ResultItem item(CheckRun r) => r.record.items.singleWhere(
        (i) => i.id == 'docs.config-reference' && i.scope.path == 'pkg/one',
      );
      expect([for (final x in item(run).findings) x.evidence], ['TOM_SHARED']);
      f.write('wa/shared/cfg/a.dart', '');
      run = await check();
      expect(item(run).fromCache, isFalse);
      expect(item(run).findings, isEmpty);
    });
  });
}
