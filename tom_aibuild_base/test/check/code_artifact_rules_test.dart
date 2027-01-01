/// The rules ported from the agent container's `_bin` documentation and
/// code checks: `docs.runner-output` (check_doc_runner_output.py),
/// `files.machine-paths` (check_tracked_artifact_paths.py), `docs.docspecs`
/// (check_docspecs_documents.py), `docs.table-paths` (check_tool_paths.py),
/// `code.forbidden-patterns` with the workspace's undo-stack pattern
/// (check_undo_stacks.py), `code.analyzer-excludes`
/// (check_analyzer_excludes.py) and `code.generator-skew`
/// (check_generator_skew.py), their tests ported.
///
/// Test IDs: AIBBAS-CAR-1..27 (21..23: `files.tracked-generated`, the
/// pull and reconcile rules 1 and 2; 24..25: tom_core's clock pattern,
/// the port of tom_core's check_clock_reads.py; 26: the configured
/// undo-stack pattern against tom_undo's own declarations).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// The undo-stack pattern of the agent container's `buildkit_master.yaml`.
const _kind = '(?:List|ListQueue|Queue|DoubleLinkedQueue)';
const _name = r'(_?(?:undo|redo)(?:[A-Z_]\w*)?)';
const _empty =
    r'(?:const\s+)?(?:<[^>]*>\s*)?\[\s*\]'
    '|$_kind'
    r'(?:\s*<[^>]*>)?\s*\.\s*(?:empty|of\s*\(\s*\[\s*\]\s*\))'
    '|$_kind'
    r'(?:\s*<[^>]*>)?\s*\(\s*\)';
const undoStack = <String, Object?>{
  'name': 'undo-stack',
  'owners': ['tom_undo'],
  'regex': [
    '\\b$_kind'
        r'\s*<[^;=(){}]*?>\??\s+'
        '$_name'
        r'\s*(?:[;,)]|=\s*(?:'
        '$_empty))',
    r'\b(?:final|var|late\s+final|late\s+var)\s+'
        '$_name'
        r'\s*=\s*(?:'
        '$_empty)',
  ],
  'exclude': ['**.b.dart', '**.g.dart'],
  'exempt': r'undo-stack:\s*ok\b',
  'message': 'use TomUndoStack',
};

final _undo = ForbiddenPattern.fromConfig(undoStack)!;
List<String> names(String source) => [
  for (final (_, n) in _undo.uses('a.dart', source)) n,
];

/// The clock pattern tom_core's scopes add in the agent container's
/// `buildkit_master.yaml`: the framework reads the time through TomClock.
const clock = <String, Object?>{
  'name': 'clock',
  'regex': r'\b(?:DateTime|TZDateTime)\.now\b',
  'exclude': ['**.reflection.dart'],
  'exempt': r'clock:\s*ok\b',
  'message': 'read the time through TomClock',
};

final _clock = ForbiddenPattern.fromConfig(clock)!;
List<int> clockLines(String source) => [
  for (final (line, _) in _clock.uses('a.dart', source)) line,
];

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_car_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void git(String dir, List<String> args) {
    final r = Process.runSync('git', ['-C', p.join(root, dir), ...args]);
    if (r.exitCode != 0) fail('git ${args.join(' ')}: ${r.stderr}');
  }

  Future<List<String>> run(
    CheckRule rule,
    String scope, {
    RuleRunClass runClass = RuleRunClass.project,
    Map<String, Object?> settings = const {},
  }) async {
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(runClass, scope),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: scope,
          files: listScopeFiles(root, p.join(root, scope)),
        ),
      ),
    );
    return [
      for (final f in findings)
        '${f.code} ${f.file}${f.line == null ? '' : ':${f.line}'}',
    ];
  }

  group('docs.runner-output', () {
    test('AIBBAS-CAR-1: generated HTML is output, its reason names '
        'build/api_doc [2026-12-24]', () {
      for (final path in [
        'doc/api/reference/index.html',
        'doc/api/index.html',
        'doc/reference.html',
      ]) {
        expect(
          runnerOutputReason(path),
          contains('build/api_doc'),
          reason: path,
        );
      }
    });

    test('AIBBAS-CAR-2: hand-written documents are not output; the runner '
        'shapes are [2026-12-24]', () {
      for (final path in [
        'doc/api/api_summary_index.md',
        'doc/guide.md',
        'doc/images/diagram.svg',
      ]) {
        expect(runnerOutputReason(path), isNull, reason: path);
      }
      for (final path in [
        'doc/testlog_20260428/out.log.txt',
        'doc/metrics.txt',
        'doc/baseline_0101_1200.csv',
        'doc/last_testrun.json',
        'doc/x.result.json',
        'doc/run.console.log',
      ]) {
        expect(runnerOutputReason(path), isNotNull, reason: path);
      }
    });

    test('AIBBAS-CAR-3: only tracked files of the package\'s doc/ are '
        'findings, in a package of any language [2026-12-24]', () async {
      for (final pkg in ['dart_pkg', 'ts_pkg']) {
        write('$pkg/doc/guide.md', '# Guide\n');
        write('$pkg/doc/metrics.txt', '1\n');
        write('$pkg/doc/untracked.log.txt', 'x\n');
      }
      write('dart_pkg/pubspec.yaml', 'name: dart_pkg\n');
      write('ts_pkg/package.json', '{}\n');
      Process.runSync('git', ['init', '-q', root]);
      git('', ['add', 'dart_pkg/doc/guide.md', 'dart_pkg/doc/metrics.txt']);
      git('', ['add', 'ts_pkg/doc/metrics.txt']);
      expect(await run(const DocsRunnerOutputRule(), 'dart_pkg'), [
        'docs.runner-output.tracked dart_pkg/doc/metrics.txt',
      ]);
      expect(await run(const DocsRunnerOutputRule(), 'ts_pkg'), [
        'docs.runner-output.tracked ts_pkg/doc/metrics.txt',
      ]);
    });
  });

  group('files.machine-paths', () {
    // Invented home roots: the workspace's own fleet roots would make this
    // file a finding of the rule it tests.
    const fleet = r'(?:file://)?(?:/Users/ci_one|/home/ci_two|/srv/ci_repos)/';

    test('AIBBAS-CAR-4: a fleet root is a hit, an invented path is not '
        '[2026-12-24]', () {
      final patterns = [RegExp(fleet)];
      expect(
        machinePaths(
          'a\n{"uri": "file:///srv/ci_repos/x/lib/a.dart"}\n/home/user/project\n',
          patterns,
        ),
        [(2, 'file:///srv/ci_repos/')],
      );
    });

    test('AIBBAS-CAR-5: tracked text files only, binaries and excluded '
        'files skipped; unconfigured reads nothing [2026-12-24]', () async {
      write(
        'repo/doc/golden.json',
        '"/Users/ci_one/ws/a"\n"/srv/ci_repos/b"\n',
      );
      write('repo/ignored.json', '"/srv/ci_repos/b"\n');
      write('repo/logo.png', '/srv/ci_repos/b');
      write('repo/vendored/x.md', '/srv/ci_repos/b');
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      git('repo', ['add', 'doc/golden.json', 'logo.png', 'vendored/x.md']);
      expect(
        await run(
          const MachinePathsRule(),
          'repo',
          runClass: RuleRunClass.repository,
          settings: {
            'patterns': [fleet],
            'exclude': ['vendored/**'],
          },
        ),
        ['files.machine-paths.found repo/doc/golden.json:1'],
      );
      expect(
        await run(
          const MachinePathsRule(),
          'repo',
          runClass: RuleRunClass.repository,
        ),
        isEmpty,
      );
    });
  });

  group('files.tracked-generated', () {
    void repo(List<String> files) {
      for (final f in files) {
        write('repo/$f', 'x\n');
      }
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      git('repo', ['add', '-f', ...files]);
    }

    test('AIBBAS-CAR-21: a tracked test log and every Flutter platform file '
        'are reported; the same names as ordinary files are not '
        '[2026-12-26]', () async {
      repo([
        'pkg/testlog/baseline_0101_0000.csv',
        'pkg/testlogs/last_testrun.json',
        'app/macos/Flutter/GeneratedPluginRegistrant.swift',
        'app/linux/flutter/generated_plugin_registrant.cc',
        'app/windows/flutter/generated_plugin_registrant.h',
        'app/linux/flutter/generated_plugins.cmake',
        'app/ios/Flutter/Generated.xcconfig',
        'app/ios/Flutter/flutter_export_environment.sh',
        'app/macos/Flutter/ephemeral/Flutter-Generated.xcconfig',
        'app/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
        'pkg/lib/testlog_reader.dart',
        'pkg/doc/testlogs.md',
        'pkg/lib/ephemeral_cache.dart',
        'README.md',
      ]);
      final found = await run(
        const TrackedGeneratedRule(),
        'repo',
        runClass: RuleRunClass.repository,
      );
      expect(found..sort(), [
        'files.tracked-generated.platform repo/app/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
        'files.tracked-generated.platform repo/app/ios/Flutter/Generated.xcconfig',
        'files.tracked-generated.platform repo/app/ios/Flutter/flutter_export_environment.sh',
        'files.tracked-generated.platform repo/app/linux/flutter/generated_plugin_registrant.cc',
        'files.tracked-generated.platform repo/app/linux/flutter/generated_plugins.cmake',
        'files.tracked-generated.platform repo/app/macos/Flutter/GeneratedPluginRegistrant.swift',
        'files.tracked-generated.platform repo/app/macos/Flutter/ephemeral/Flutter-Generated.xcconfig',
        'files.tracked-generated.platform repo/app/windows/flutter/generated_plugin_registrant.h',
        'files.tracked-generated.testlog repo/pkg/testlog/baseline_0101_0000.csv',
        'files.tracked-generated.testlog repo/pkg/testlogs/last_testrun.json',
      ]);
    });

    test('AIBBAS-CAR-22: the plugin registrants come from the shared '
        'build-artefact list (its fork-only kinds); a gitignored file is '
        'not read; excluded files are not reported [2026-12-26]', () async {
      write('.tom/build_artefacts.yaml', '''
kinds:
  - id: stamps
    patterns: ['*.versioner.dart']
  - id: fork-only
    patterns: [PluginList.txt]
    where: fork
''');
      repo([
        'app/macos/Flutter/GeneratedPluginRegistrant.swift',
        'app/PluginList.txt',
        'lib/version.versioner.dart',
        'vendored/testlog/run.csv',
      ]);
      write('repo/app/ios/Flutter/Generated.xcconfig', 'not tracked\n');
      expect(
        await run(
          const TrackedGeneratedRule(),
          'repo',
          runClass: RuleRunClass.repository,
          settings: {
            'exclude': ['vendored/**'],
          },
        ),
        ['files.tracked-generated.platform repo/app/PluginList.txt'],
        reason: 'the registrant pattern is the list\'s, not built in',
      );
    });

    test('AIBBAS-CAR-23: the rule walks our own repositories only, never a '
        'fork or an upstream clone [2026-12-26]', () {
      expect(const TrackedGeneratedRule().target.repositoryKinds, {
        'code',
        'workspace',
        'root',
      });
      expect(builtinRules.whereType<TrackedGeneratedRule>(), hasLength(1));
    });
  });

  group('docs.docspecs', () {
    // The webwork specification schema's shape: any section, at any
    // level, each heading with its id.
    const schema = '''
# Schema: note/1.0
section-types:
  content:
    prefix: ""
    subsection-types:
      content:
        max-count: infinite
document:
  sections:
    content:
      section-type: content
      optional: true
''';

    test('AIBBAS-CAR-6: the declaration on the first line, below the title, '
        'or none [2026-12-24]', () {
      expect(docspecDeclaration('<!-- docspec: note/1.0 -->\n# A'), (
        'note',
        '1.0',
        true,
      ));
      expect(docspecDeclaration('# A\n\n<!-- docspec: note/1.0 -->'), (
        'note',
        '1.0',
        false,
      ));
      expect(docspecDeclaration('# A\ntext'), isNull);
    });

    test('AIBBAS-CAR-7: schemas from .tom/docspecs-schema up the tree, then '
        'the configured folders; the SOM file names the major alone '
        '[2026-12-24]', () {
      write('.tom/docspecs-schema/note/note.1.0.docspecs-schema.yaml', schema);
      write(
        'som/solution-blueprint/solution-blueprint.2.0.docspecs-schema.yaml',
        '# Schema: solution-blueprint/2.3\nx: 1\n',
      );
      final folders = [
        p.join(root, '.tom', 'docspecs-schema'),
        p.join(root, 'som'),
      ];
      expect(docspecSchemaFile('note', '1.0', folders), isNotNull);
      expect(
        docspecSchemaFile('solution-blueprint', '2.3', folders),
        isNotNull,
      );
      expect(docspecSchemaFile('solution-blueprint', '2.4', folders), isNull);
      expect(docspecSchemaFile('note', '9.0', folders), isNull);
    });

    test('AIBBAS-CAR-8: tracked documents are validated; an unknown schema, '
        'a late declaration and fixtures [2026-12-24]', () async {
      write('.tom/docspecs-schema/note/note.1.0.docspecs-schema.yaml', schema);
      write(
        'repo/good.md',
        '<!-- docspec: note/1.0 -->\n\n# <!--[NOTE]--> Note\n\n'
            '## <!--[SUM]--> Summary\n\nText.\n',
      );
      write(
        'repo/bad.md',
        '<!-- docspec: note/1.0 -->\n\n# Note\n\n## Summary\n\nText.\n',
      );
      write('repo/late.md', '# Note\n<!-- docspec: note/1.0 -->\n');
      write('repo/unknown.md', '<!-- docspec: other/1.0 -->\n# X\n');
      write('repo/test/fixture.md', '<!-- docspec: other/1.0 -->\n# X\n');
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      git('repo', ['add', '.']);
      final found = await run(
        const DocSpecsRule(),
        'repo',
        runClass: RuleRunClass.repository,
      );
      expect(found.where((f) => f.contains('good.md')), isEmpty);
      expect(found, contains('docs.docspecs.malformedHeading repo/bad.md:3'));
      expect(found, contains('docs.docspecs.header-not-first repo/late.md'));
      expect(found, contains('docs.docspecs.unknown-schema repo/unknown.md'));
      expect(found.where((f) => f.contains('fixture.md')), isEmpty);
    });
  });

  group('docs.table-paths', () {
    test('AIBBAS-CAR-9: every path of the column exists under its base; '
        'an em dash is no path [2026-12-24]', () async {
      write('ws/tom_ai/basics/tom_build_kit/pubspec.yaml', 'name: x\n');
      write('ws/_agent_guidelines/tool_dependencies.md', '''
# Tools

## 1. Quick Reference

| Tool | Source Project | Path | Notes |
| --- | --- | --- | --- |
| `buildkit` | tom_build_kit | basics/tom_build_kit | - |
| `d4rt` | — | — | installed only |
| `bridge` | _build | _build | gone |

| Other | Path |
| --- | --- |
| x | nowhere |
''');
      final settings = {
        'tables': [
          {
            'document': '_agent_guidelines/tool_dependencies.md',
            'heading': 'Quick Reference',
            'column': 3,
            'base': 'tom_ai',
          },
        ],
      };
      expect(
        await run(
          const TablePathsRule(),
          'ws',
          runClass: RuleRunClass.workspace,
          settings: settings,
        ),
        ['docs.table-paths.missing ws/_agent_guidelines/tool_dependencies.md:9'],
      );
    });

    test('AIBBAS-CAR-10: a configured document or table that is not there '
        'is a finding, never a pass [2026-12-24]', () async {
      write('ws/a.md', '# A\n\nNo table.\n');
      expect(
        await run(
          const TablePathsRule(),
          'ws',
          runClass: RuleRunClass.workspace,
          settings: {
            'tables': [
              {'document': 'a.md', 'heading': 'Quick', 'column': 1},
              {'document': 'b.md', 'column': 1},
            ],
          },
        ),
        ['docs.table-paths.no-table ws/a.md', 'docs.table-paths.no-table null'],
      );
    });
  });

  group('code.forbidden-patterns (undo stacks)', () {
    test('AIBBAS-CAR-11: the shapes the consolidation removed are found '
        '[2026-12-24]', () {
      expect(names('final List<E> _undo = [];'), ['_undo']);
      expect(names('final _redoStack = <TextUndoEntry>[];'), ['_redoStack']);
      expect(names('final undoEntries = ListQueue<Op>();'), ['undoEntries']);
      expect(names('late List<Snapshot> _undo;'), ['_undo']);
      expect(names('var redo = const [];'), ['redo']);
      expect(names('final _undo = List<Edit>.empty(growable: true);'), [
        '_undo',
      ]);
      expect(
        _undo.uses(
          'a.dart',
          'class H {\n  final List<int> _undo;\n  final List<int> _redo;\n}\n',
        ),
        [(2, '_undo'), (3, '_redo')],
      );
    });

    test('AIBBAS-CAR-12: a computed list, a look-alike name, comments, '
        'strings and a marked exception are no finding [2026-12-24]', () {
      expect(names('final undo = [for (final m in ms) m.down];'), isEmpty);
      expect(names('final List<int> undo = pending.toList();'), isEmpty);
      expect(names('final List<String> undocumented = [];'), isEmpty);
      expect(names('final List<int> redoable = [];'), isEmpty);
      expect(names('// final List<E> _undo = [];'), isEmpty);
      expect(names('/* final _redo = []; */'), isEmpty);
      expect(names("const s = 'final List<E> _undo = [];';"), isEmpty);
      expect(names("const s = r'''\nfinal _undo = [];\n''';"), isEmpty);
      expect(
        names('// undo-stack: ok -- a test double\nfinal _undo = <int>[];'),
        isEmpty,
      );
    });

    test('AIBBAS-CAR-13: the package\'s lib/ is read, its owner and the '
        'generated files are not [2026-12-24]', () async {
      write(
        'pkg/lib/src/editor.dart',
        'class E {\n  final List<int> _undoStack = [];\n}\n',
      );
      write('pkg/lib/src/x.b.dart', 'final _undo = <int>[];\n');
      write('pkg/test/a_test.dart', 'final _undo = <int>[];\n');
      write('tom_undo/lib/src/undo_stack.dart', 'final _undo = <int>[];\n');
      final settings = {
        'patterns': [undoStack],
      };
      expect(
        await run(const ForbiddenPatternsRule(), 'pkg', settings: settings),
        ['code.forbidden-patterns.undo-stack pkg/lib/src/editor.dart:2'],
      );
      expect(
        await run(
          const ForbiddenPatternsRule(),
          'tom_undo',
          settings: settings,
        ),
        isEmpty,
      );
    });

    test('AIBBAS-CAR-27: a pattern whose files read nothing in a package '
        'with Dart in lib/ is a read-nothing finding; a package without '
        'lib/ Dart is not [2027-01-02]', () async {
      write('pkg/lib/src/editor.dart', 'class E {}\n');
      write('docs_only/README.md', 'x\n');
      final settings = {
        'patterns': [
          {
            ...undoStack,
            'files': ['src/**.dart'],
          },
        ],
      };
      expect(
        await run(const ForbiddenPatternsRule(), 'pkg', settings: settings),
        ['code.forbidden-patterns.read-nothing pkg'],
      );
      expect(
        await run(
          const ForbiddenPatternsRule(),
          'docs_only',
          settings: settings,
        ),
        isEmpty,
      );
    });

    test('AIBBAS-CAR-14: comments and strings blanked keep the line count '
        '[2026-12-24]', () {
      const source = "a // x\n/* b\nc */ d 'e\\'f' \"g\"\n";
      final blanked = blankCommentsAndStrings(source);
      expect(blanked.split('\n').length, source.split('\n').length);
      expect(blanked.contains('x'), isFalse);
      expect(blanked.contains('e'), isFalse);
      expect(blanked.contains('d'), isTrue);
    });
  });

  group('code.forbidden-patterns (undo stacks, the positive control)', () {
    /// The `regex` of `&undo-stack-pattern` as the agent container's
    /// `buildkit_master.yaml` writes it (single-quoted YAML: verbatim).
    const configured = [
      r'\b(?:List|ListQueue|Queue|DoubleLinkedQueue)\s*<[^;=(){}]*?>\??\s+(_?(?:undo|redo)(?:[A-Z_]\w*)?)\s*(?:[;,)]|=\s*(?:(?:const\s+)?(?:<[^>]*>\s*)?\[\s*\]|(?:List|ListQueue|Queue|DoubleLinkedQueue)(?:\s*<[^>]*>)?\s*\.\s*(?:empty|of\s*\(\s*\[\s*\]\s*\))|(?:List|ListQueue|Queue|DoubleLinkedQueue)(?:\s*<[^>]*>)?\s*\(\s*\)))',
      r'\b(?:final|var|late\s+final|late\s+var)\s+(_?(?:undo|redo)(?:[A-Z_]\w*)?)\s*=\s*(?:(?:const\s+)?(?:<[^>]*>\s*)?\[\s*\]|(?:List|ListQueue|Queue|DoubleLinkedQueue)(?:\s*<[^>]*>)?\s*\.\s*(?:empty|of\s*\(\s*\[\s*\]\s*\))|(?:List|ListQueue|Queue|DoubleLinkedQueue)(?:\s*<[^>]*>)?\s*\(\s*\))',
    ];

    test('AIBBAS-CAR-26: the configured pattern finds the real stack '
        '(tom_undo\'s declarations, copied); a multi-line computed list is '
        'none; forks (the xternal tree) are no target [2026-12-29]', () async {
      expect(undoStack['regex'], configured);
      // tom_ai/basics/tom_undo/lib/src/undo_stack.dart, TomUndoStack's fields.
      write(
        'pkg/lib/src/undo_stack.dart',
        'class TomUndoStack<E> {\n'
            '  final List<E> _undo = [];\n'
            '  final List<E> _redo = [];\n'
            '}\n',
      );
      final settings = {
        'patterns': [
          {...undoStack, 'regex': configured},
        ],
      };
      expect(
        await run(const ForbiddenPatternsRule(), 'pkg', settings: settings),
        [
          'code.forbidden-patterns.undo-stack pkg/lib/src/undo_stack.dart:2',
          'code.forbidden-patterns.undo-stack pkg/lib/src/undo_stack.dart:3',
        ],
      );
      expect(
        names('final undo = [\n  for (final v in versions) if (v > to) v,\n];'),
        isEmpty,
      );
      // The vendored trees are fork repositories: the rule never runs there.
      expect(const ForbiddenPatternsRule().target.repositoryKinds, {
        'code',
        'workspace',
      });
    });
  });

  group('code.forbidden-patterns (clock reads)', () {
    test('AIBBAS-CAR-24: a call, a tear-off and TZDateTime are reads; a '
        'comment, tomNow, a string and an exempt line are not '
        '[2026-12-27]', () {
      expect(
        clockLines(
          'final a = DateTime.now();\n'
          'final DateTime Function() b = DateTime.now;\n'
          'final c = tz.TZDateTime.now(tz.UTC);\n'
          '// DateTime.now() in a comment\n'
          'final d = tomNow();\n'
          "const e = 'DateTime.now()';\n"
          'final f = DateTime.nowhere;\n',
        ),
        [1, 2, 3],
      );
      expect(
        clockLines(
          '// clock: ok -- the clock itself\nfinal a = DateTime.now();',
        ),
        isEmpty,
      );
    });

    test('AIBBAS-CAR-25: only lib/ is read, a reflection file is excluded '
        '[2026-12-27]', () async {
      write(
        'pkg/lib/src/expiry.dart',
        'final a = 1;\nfinal b = DateTime.now();\n',
      );
      write('pkg/lib/x.reflection.dart', 'final a = DateTime.now();\n');
      write('pkg/test/a_test.dart', 'final a = DateTime.now();\n');
      write('pkg/tool/t.dart', 'final a = DateTime.now();\n');
      expect(
        await run(
          const ForbiddenPatternsRule(),
          'pkg',
          settings: {
            'patterns': [clock],
          },
        ),
        ['code.forbidden-patterns.clock pkg/lib/src/expiry.dart:2'],
      );
    });
  });

  group('code.analyzer-excludes', () {
    test('AIBBAS-CAR-15: the analyzer\'s glob forms [2026-12-24]', () {
      expect(
        analyzerGlob('lib/src/ast/**').hasMatch('lib/src/ast/a/b.dart'),
        isTrue,
      );
      expect(analyzerGlob('**/*.g.dart').hasMatch('a.g.dart'), isTrue);
      expect(analyzerGlob('**/*.g.dart').hasMatch('lib/x/a.g.dart'), isTrue);
      expect(analyzerGlob('lib/*.dart').hasMatch('lib/x/a.dart'), isFalse);
      expect(analyzerGlob('test/**').hasMatch('lib/a.dart'), isFalse);
    });

    test('AIBBAS-CAR-16: entries are read with their annotation: the '
        'comment block above or a trailing comment [2026-12-24]', () {
      const options = '''
analyzer:
  exclude:
    # hides: 0 errors, measured 2026-12-24 (generated)
    - "lib/src/d4rt_bridges/**"
    - lib/src/ast/**

    - test/** # hides: fixtures
linter:
  rules: []
''';
      expect(analyzerExcludes(options), [
        (4, 'lib/src/d4rt_bridges/**', true),
        (5, 'lib/src/ast/**', false),
        (7, 'test/**', true),
      ]);
    });

    test('AIBBAS-CAR-17: only an unannotated entry hiding the package\'s own '
        'lib/ is a finding [2026-12-24]', () async {
      write('pkg/pubspec.yaml', 'name: pkg\n');
      write('pkg/lib/src/ast/a.dart', '');
      write('pkg/lib/src/gen/b.dart', '');
      write('pkg/analysis_options.yaml', '''
analyzer:
  exclude:
    - lib/src/ast/**
    # hides: generated, 0 errors
    - lib/src/gen/**
    - test/**
    - example/**
''');
      expect(await run(const AnalyzerExcludesRule(), 'pkg'), [
        'code.analyzer-excludes.unannotated pkg/analysis_options.yaml:3',
      ]);
    });
  });

  group('code.generator-skew', () {
    test('AIBBAS-CAR-18: versions ordered numerically, a pre-release below '
        'its release [2026-12-24]', () {
      final v = ['1.10.0', '1.9.2', '1.10.0-dev.1', '1.2.0']
        ..sort(compareGeneratorVersions);
      expect(v, ['1.2.0', '1.9.2', '1.10.0-dev.1', '1.10.0']);
    });

    test('AIBBAS-CAR-19: behind the newest, mixed writers; a package that '
        'does not depend on the generator is no finding [2026-12-24]', () {
      final found = generatorSkew(
        {'/a': '1.40.0', '/b': '1.38.0', '/c': null},
        {
          '/a': {'1.40.0': 3},
          '/b': {'1.38.0': 2, '1.37.0': 1, null: 4},
          '/c': {'1.20.0': 1, '1.21.0': 1},
        },
      );
      expect(
        [for (final (code, pkg, _, _) in found) '$code $pkg'],
        ['behind /b', 'mixed-writers /b', 'mixed-writers /c'],
      );
    });

    test('AIBBAS-CAR-20: the consumers, their stamps and the generator '
        'their package config resolves [2026-12-24]', () async {
      write('gen/pubspec.yaml', 'name: tom_d4rt_generator\nversion: 1.40.0\n');
      write('pkg/pubspec.yaml', 'name: pkg\n');
      write(
        'pkg/.dart_tool/package_config.json',
        '{"packages": [{"name": "tom_d4rt_generator", '
            '"rootUri": "../../gen"}]}',
      );
      write(
        'pkg/lib/src/bridges/a.b.dart',
        '// Generated: 2026-12-01 by tom_d4rt_generator 1.40.0\n',
      );
      write('pkg/lib/src/bridges/b.b.dart', '// Generated: 2026-01-01\n');
      write('other/pubspec.yaml', 'name: other\n');
      write('other/lib/c.b.dart', '// Generated: 2026-01-01\n');
      final consumers = bridgeConsumers(root);
      expect(consumers.keys.map((k) => p.basename(k)).toList()..sort(), [
        'other',
        'pkg',
      ]);
      final pkg = p.join(root, 'pkg');
      expect(resolvedGenerator(pkg), '1.40.0');
      expect(resolvedGenerator(p.join(root, 'other')), isNull);
      expect(bridgeWriters(consumers[pkg]!), {'1.40.0': 1, null: 1});
      expect(
        await run(
          const GeneratorSkewRule(),
          '',
          runClass: RuleRunClass.workspace,
        ),
        isEmpty,
      );
      // An unchanged file keeps the stamp of the run that last changed it:
      // mixed writers are reported only when asked for.
      write(
        'pkg/lib/src/bridges/c.b.dart',
        '// Generated: 2026-06-01 by tom_d4rt_generator 1.39.0\n',
      );
      expect(
        await run(
          const GeneratorSkewRule(),
          '',
          runClass: RuleRunClass.workspace,
        ),
        isEmpty,
      );
      expect(
        await run(
          const GeneratorSkewRule(),
          '',
          runClass: RuleRunClass.workspace,
          settings: {'mixedWriters': true},
        ),
        ['code.generator-skew.mixed-writers pkg/pubspec.yaml'],
      );
    });
  });
}
