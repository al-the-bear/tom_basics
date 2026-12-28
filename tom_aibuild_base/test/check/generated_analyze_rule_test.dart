/// `generated.analyze` — tom_core's check_reflection_artifacts.py: its
/// self-test (a sound generated file passes, an unresolvable member is
/// reported), the historical fault (a mirror naming a member that moved,
/// in a file the analysis options exclude), segments beside seeds, only
/// errors by default, the `files` and `severities` settings, and the
/// refusals (nothing to analyze, an unresolved package).
///
/// Test IDs: AIBBAS-GAN-1..7.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_gan_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<RuleFinding>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) => const GeneratedAnalyzeRule().check(
    RuleContext(
      scope: RuleScope(RuleRunClass.project, project),
      parameters: {
        for (final x in const GeneratedAnalyzeRule().parameters)
          x.name: x.defaultValue,
        ...settings,
      },
      snapshot: ScopeSnapshot(
        tomRoot: root,
        scopePath: project,
        files: listScopeFiles(root, p.join(root, project)),
      ),
    ),
  );

  List<String> codes(List<RuleFinding> findings) => [
    for (final f in findings) '${f.code} ${f.file}:${f.line} ${f.evidence}',
  ];

  /// An ops package whose migration adaptor lost `splitSqlStatements`, with
  /// analysis options excluding the reflection seeds, resolved.
  Future<void> package() async {
    write('ops/pubspec.yaml', '''
name: ops
publish_to: none
environment:
  sdk: ^3.10.0
''');
    write('ops/analysis_options.yaml', '''
analyzer:
  exclude:
    - "**/*.reflection.dart"
''');
    write('ops/lib/ops.dart', '''
class MariadbMigrationAdaptor {
  @Deprecated('use migrate')
  void old() {}
  void migrate() {}
}
''');
    final got = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: p.join(root, 'ops'));
    expect(got.exitCode, 0, reason: '${got.stdout}${got.stderr}');
  }

  test('AIBBAS-GAN-1: the script\'s self-test: a sound generated file '
      'passes [2026-12-28]', () async {
    await package();
    write('ops/test/sound.reflection.dart', 'final int answer = 42;\n');
    expect(await run('ops'), isEmpty);
  });

  test('AIBBAS-GAN-2: the script\'s self-test: an unresolvable member is '
      'reported, although the options exclude the file [2026-12-28]', () async {
    await package();
    write('ops/test/rotten.reflection.dart', '''
import 'package:ops/ops.dart' as prefix0;
final Object? gone = prefix0.MariadbMigrationAdaptor.noSuchMemberAnywhere;
''');
    final findings = await run('ops');
    expect(codes(findings), [
      'generated.analyze.error ops/test/rotten.reflection.dart:2 '
          'undefined_getter',
    ]);
    expect(findings.single.message, contains('noSuchMemberAnywhere'));
    expect(findings.single.repeat, contains('test/rotten.reflection.dart'));
  });

  test('AIBBAS-GAN-3: the historical fault — advanced_ops_server\'s mirror '
      'went on naming MariadbMigrationAdaptor.splitSqlStatements after it '
      'moved — is reported in the seed (bin/) and the segment (lib/src/); a '
      'reflected deprecated member is no finding [2026-12-28]', () async {
    await package();
    const mirror = '''
import 'package:ops/ops.dart' as prefix0;
final split = (prefix0.MariadbMigrationAdaptor a) => a.splitSqlStatements;
final old = (prefix0.MariadbMigrationAdaptor a) => a.old;
''';
    write('ops/bin/ops_server_start.reflection.dart', mirror);
    write('ops/lib/src/ops.reflection_segment.dart', mirror);
    expect(codes(await run('ops')), [
      'generated.analyze.error ops/bin/ops_server_start.reflection.dart:2 '
          'undefined_getter',
      'generated.analyze.error ops/lib/src/ops.reflection_segment.dart:2 '
          'undefined_getter',
    ]);
  });

  test(
    'AIBBAS-GAN-4: `severities` widens the judgement to the '
    'generator\'s style (an unused import of a mirror) [2026-12-28]',
    () async {
      await package();
      write(
        'ops/bin/a.reflection.dart',
        "import 'dart:async';\nimport 'package:ops/ops.dart' as prefix0;\n"
            'final m = (prefix0.MariadbMigrationAdaptor a) => a.migrate;\n',
      );
      expect(await run('ops'), isEmpty);
      expect(
        [
          for (final f in await run('ops', {
            'severities': ['error', 'warning', 'info'],
          }))
            '${f.code} ${f.evidence}',
        ],
        ['generated.analyze.warning unused_import'],
      );
    },
  );

  test('AIBBAS-GAN-5: only the files of `files` are analyzed: an ordinary '
      'file with an error is dart.analyze\'s, a `*.g.dart` is judged once '
      'named [2026-12-28]', () async {
    await package();
    write('ops/lib/broken.dart', 'final x = missing;\n');
    write('ops/lib/m.g.dart', 'final y = alsoMissing;\n');
    expect(await run('ops'), isEmpty);
    expect(codes(await run('ops', {'files': '**.g.dart'})), [
      'generated.analyze.error ops/lib/m.g.dart:1 undefined_identifier',
    ]);
  });

  test('AIBBAS-GAN-6: a package without generated files runs nothing, '
      'resolved or not [2026-12-28]', () async {
    write('bare/pubspec.yaml', 'name: bare\n');
    write('bare/lib/bare.dart', 'final x = missing;\n');
    expect(await run('bare'), isEmpty);
  });

  test('AIBBAS-GAN-7: an unresolved package with generated files is '
      'reported, not analyzed [2026-12-28]', () async {
    write('bare/pubspec.yaml', 'name: bare\n');
    write('bare/test/a.reflection.dart', 'final x = 1;\n');
    expect(
      [for (final f in await run('bare')) f.code],
      ['generated.analyze.not-resolved'],
    );
  });
}
