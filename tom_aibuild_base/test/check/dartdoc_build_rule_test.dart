/// `dartdoc.build` — tom_core's check_dartdoc_build.py and its link reader
/// dartdoc_links.py: the log reader (warnings with their element and place,
/// the verdict counted over what the reader recognises), the link reader's
/// self-test page (the `[hash]` mis-link into `vector_math`, beside a
/// signature link and an allowed prose link), what a link may go to (direct
/// dependencies and what they re-export), the refusals (a failed build, no
/// verdict, no prose read), and one real `dart doc` build of a synthetic
/// package with an unresolved reference and two links dartdoc found by
/// walking outward into transitive dependencies.
///
/// Test IDs: AIBBAS-DDB-1..12.
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/dartdoc_build_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

typedef R = DartdocBuildRule;

/// The page dartdoc_links.py's self-test reads: the `[hash]` reference of
/// `advanced_auth_server` as dartdoc rendered it.
const _hashPage =
    '<section class="multi-line-signature"><a href="https://pub.dev/'
    'documentation/pointycastle/3.9.1/api/SecureRandom-class.html">'
    'SecureRandom</a></section>'
    '<section class="desc markdown"><p>The <a class="deprecated" '
    'href="https://pub.dev/documentation/vector_math/2.4.1/hash/">hash'
    '</a> and the <a href="https://pub.dev/documentation/tom_basics/'
    '3.1.1/tom_basics/TomRuntime-class.html">TomRuntime</a>.</p>'
    '</section>';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_ddb_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  ScopeSnapshot snapshotOf(String project) => ScopeSnapshot(
    tomRoot: root,
    scopePath: project,
    files: listScopeFiles(root, p.join(root, project)),
  );

  group('the log', () {
    test('AIBBAS-DDB-1: a warning with its element, file, line and column; '
        'the verdict counted [2026-12-28]', () {
      final log = R.readLog(
        'Generating docs for library a.dart...\n'
        '  warning: unresolved doc reference [Nowhere]\n'
        '    from probe.Thing: (file:///w/probe/lib/a.dart:5:7)\n'
        '  warning: ambiguous doc reference [x]\n'
        '  error: a library could not be documented\n'
        'Found 2 warnings and 1 error.\n',
      );
      expect(log.warnings, 2);
      expect(log.errors, 1);
      expect(
        [
          for (final d in log.diagnostics)
            (d.severity, d.text, d.element, d.file, d.line, d.column),
        ],
        [
          (
            'warning',
            'unresolved doc reference [Nowhere]',
            'probe.Thing',
            '/w/probe/lib/a.dart',
            5,
            7,
          ),
          ('warning', 'ambiguous doc reference [x]', null, null, null, null),
          (
            'error',
            'a library could not be documented',
            null,
            null,
            null,
            null,
          ),
        ],
      );
    });

    test('AIBBAS-DDB-2: no verdict line reads as null; several are summed '
        '[2026-12-28]', () {
      expect(R.readLog('Documenting x...\n').warnings, isNull);
      final two = R.readLog(
        'Found 1 warning and 0 errors.\nFound 3 warnings and 2 errors.\n',
      );
      expect((two.warnings, two.errors), (4, 2));
    });
  });

  group('the links', () {
    test('AIBBAS-DDB-3: dartdoc_links.py\'s self-test: the prose mis-link '
        '[hash] -> vector_math is reported; the signature link into '
        'pointycastle and the prose link into an allowed package are not '
        '[2026-12-28]', () {
      write('out/x/PasswordHash.html', _hashPage);
      final scan = R.scan(p.join(root, 'out'), {
        'tom_basics',
        'advanced_auth_server',
      });
      expect(scan.stray, ['x/PasswordHash.html: [hash] -> vector_math']);
      expect(scan.blocks, 1);
      expect(scan.links, 2);
    });

    test('AIBBAS-DDB-4: one fault per page, text and package: a summary '
        'repeated on a page counts once, on another page again; member '
        'summaries (<dd>) are prose; a page without prose markup is read as '
        'no block [2026-12-28]', () {
      const dd =
          '<dd class="x">Reads <a href="https://pub.dev/documentation/'
          'path/1.9.1/path/Context-class.html"><code>Context</code></a>.</dd>';
      write('out/a/A-class.html', '$dd$dd');
      write('out/b/B-class.html', dd);
      write('out/index.html', '<p>no prose markup</p>');
      final scan = R.scan(p.join(root, 'out'), {'probe'});
      expect(scan.stray, [
        'a/A-class.html: [Context] -> path',
        'b/B-class.html: [Context] -> path',
      ]);
      expect(scan.blocks, 3);
      expect(R.scan(p.join(root, 'none'), {}).blocks, 0);
      expect(R.strayParts(scan.stray.first), (
        'a/A-class.html',
        'Context',
        'path',
      ));
    });

    test('AIBBAS-DDB-5: allowed: the package, its direct dependencies, what '
        'they re-export from lib/ (transitively, file:// and relative roots), '
        'and `allow`; not a dev dependency nor a dependency nobody re-exports '
        '[2026-12-28]', () {
      write('w/probe/pubspec.yaml', '''
name: probe
dependencies:
  a: ^1.0.0
dev_dependencies:
  test: any
''');
      write('w/a/lib/a.dart', "export 'package:b/b.dart';\n");
      write('w/b/lib/src/b.dart', "export 'package:c/c.dart' show C;\n");
      write('w/b/lib/b.dart', "import 'package:d/d.dart';\n");
      write('w/c/lib/c.dart', 'class C {}\n');
      write('w/probe/.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "probe", "rootUri": "../", "packageUri": "lib/"},
  {"name": "a", "rootUri": "../../a", "packageUri": "lib/"},
  {"name": "b", "rootUri": "${Uri.directory(p.join(root, 'w', 'b'))}", "packageUri": "lib/"},
  {"name": "c", "rootUri": "../../c", "packageUri": "lib/"},
  {"name": "d", "rootUri": "../../d", "packageUri": "lib/"},
  {"name": "test", "rootUri": "../../test", "packageUri": "lib/"}
]}
''');
      expect(R.directDependencies(p.join(root, 'w/probe')), {'a'});
      expect(R.packageRoots(p.join(root, 'w/probe'))['a'], p.join(root, 'w/a'));
      expect(
        R.allowedPackages(p.join(root, 'w/probe'), 'probe', allow: ['meta']),
        {'probe', 'a', 'b', 'c', 'meta'},
      );
    });
  });

  group('the verdict', () {
    List<String> judge(
      String log, {
      int exitCode = 0,
      DartdocLinkScan? scanned,
      Map<String, String> files = const {},
    }) {
      write('probe/pubspec.yaml', 'name: probe\n');
      for (final MapEntry(:key, :value) in files.entries) {
        write('probe/$key', value);
      }
      return [
        for (final f in R.judge(
          snapshot: snapshotOf('probe'),
          scopePath: 'probe',
          name: 'probe',
          log: log,
          exitCode: exitCode,
          logRel: 'probe/.dart_tool/buildkit/dartdoc/dartdoc.log',
          scanned: scanned,
        ))
          '${f.code} ${f.file}:${f.line}',
      ];
    }

    const silent = 'Found 0 warnings and 0 errors.\n';
    const prose = (stray: <String>[], blocks: 4, links: 0);

    test('AIBBAS-DDB-6: a failed build that reported nothing is the log, not '
        'a clean package; a log without a verdict likewise [2026-12-28]', () {
      expect(judge('Documenting probe...\nCrashed.\n', exitCode: 1), [
        'dartdoc.build.failed probe/pubspec.yaml:null',
      ]);
      expect(judge('Documenting probe...\n'), [
        'dartdoc.build.failed probe/pubspec.yaml:null',
      ]);
    });

    test('AIBBAS-DDB-7: every warning and error is a finding at its place; a '
        'verdict count the reader did not read is a finding of its own '
        '[2026-12-28]', () {
      expect(
        judge(
          '  warning: unresolved doc reference [TomAuthState]\n'
          '    from probe.A: (file://$root/probe/lib/a.dart:3:7)\n'
          'Found 2 warnings and 1 error.\n',
          exitCode: 1,
          scanned: prose,
        ),
        [
          'dartdoc.build.warning probe/lib/a.dart:3',
          'dartdoc.build.unread probe/pubspec.yaml:null',
        ],
      );
      expect(judge(silent, scanned: prose), isEmpty);
    });

    test('AIBBAS-DDB-8: no prose read is not measured; a stray link is placed '
        'at the first doc line of lib/ writing its reference [2026-12-28]', () {
      expect(judge(silent, scanned: (stray: [], blocks: 0, links: 0)), [
        'dartdoc.build.not-measured probe/pubspec.yaml:null',
      ]);
      expect(
        judge(
          silent,
          scanned: (
            stray: [
              'probe/PasswordHash.html: [hash] -> vector_math',
              'probe/X.html: [gone] -> other',
            ],
            blocks: 2,
            links: 2,
          ),
          files: {
            'lib/a.dart':
                'final hash = 1;\n\n/// Uses the [hash].\nclass A {}\n',
          },
        ),
        [
          'dartdoc.build.stray-link probe/lib/a.dart:3',
          'dartdoc.build.stray-link probe/pubspec.yaml:null',
        ],
      );
      // links: false passes no scan.
      expect(judge(silent), isEmpty);
    });
  });

  group('the rule', () {
    Future<List<RuleFinding>> run(
      String project, [
      Map<String, Object?> settings = const {},
    ]) => const DartdocBuildRule().check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in const DartdocBuildRule().parameters)
            x.name: x.defaultValue,
          ...settings,
        },
        snapshot: snapshotOf(project),
      ),
    );

    /// A package depending on `glob` whose class comment names an unknown
    /// type and two types of glob's own dependencies (`string_scanner`,
    /// `path`), which glob does not re-export.
    Future<void> package() async {
      write('probe/pubspec.yaml', '''
name: probe
publish_to: none
environment:
  sdk: ^3.10.0
dependencies:
  glob: ^2.1.0
''');
      write('probe/lib/probe.dart', '''
/// The probe library.
library;

import 'package:glob/glob.dart';

/// A thing holding a [Glob].
///
/// It is read with a [StringScanner] in a [Context], and names [Nowhere].
class Thing {
  /// The glob.
  final Glob? glob = null;
}
''');
      final got = await Process.run('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: p.join(root, 'probe'));
      expect(got.exitCode, 0, reason: '${got.stdout}${got.stderr}');
    }

    test('AIBBAS-DDB-9: off unless enabled [2026-12-28]', () async {
      write('probe/pubspec.yaml', 'name: probe\n');
      expect(await run('probe'), isEmpty);
    });

    test('AIBBAS-DDB-10: an unresolved package is reported, not built '
        '[2026-12-28]', () async {
      write('probe/pubspec.yaml', 'name: probe\n');
      expect(
        [
          for (final f in await run('probe', {'enabled': true})) f.code,
        ],
        ['dartdoc.build.not-resolved'],
      );
    });

    test('AIBBAS-DDB-11: a real build: the unresolved reference is a warning '
        'at its element, the two links dart doc bound by walking outward into '
        'transitive dependencies are stray links at their doc line, the '
        'direct dependency\'s link is not; the pages are deleted, the log is '
        'kept [2026-12-28]', () async {
      await package();
      final findings = await run('probe', {'enabled': true});
      expect(
        [
          for (final f in findings)
            '${f.code} ${f.file}:${f.line} ${f.evidence}',
        ],
        [
          'dartdoc.build.warning probe/lib/probe.dart:9 '
              'unresolved doc reference [Nowhere]',
          'dartdoc.build.stray-link probe/lib/probe.dart:8 '
              'probe/Thing-class.html: [Context] -> path',
          'dartdoc.build.stray-link probe/lib/probe.dart:8 '
              'probe/Thing-class.html: [StringScanner] -> string_scanner',
        ],
        reason: findings.map((f) => f.message).join('\n'),
      );
      final scratch = R.scratchFor(p.join(root, 'probe'));
      expect(Directory(p.join(scratch, 'out')).existsSync(), isFalse);
      expect(
        File(p.join(scratch, 'dartdoc.log')).readAsStringSync(),
        contains('Found 1 warning and 0 errors.'),
      );
    });

    test('AIBBAS-DDB-12: the same build with the two packages allowed and the '
        'unknown name in backticks is silent [2026-12-28]', () async {
      await package();
      write(
        'probe/lib/probe.dart',
        File(
          p.join(root, 'probe/lib/probe.dart'),
        ).readAsStringSync().replaceFirst('[Nowhere]', '`Nowhere`'),
      );
      expect(
        await run('probe', {
          'enabled': true,
          'allow': ['path', 'string_scanner'],
        }),
        isEmpty,
      );
    });
  });
}
