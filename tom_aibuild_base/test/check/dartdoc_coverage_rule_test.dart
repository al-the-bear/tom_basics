/// `dartdoc.coverage` — a package's public API is documented at or above the
/// floor its settings state, and it enables `public_member_api_docs`: what
/// the measurement counts (members, `@override`, a getter/setter pair, the
/// percent that never rounds up to 100), and the rule's verdicts (below the
/// floor, the lint missing, a floor raised above the measurement, no floor,
/// a malformed floor).
///
/// Test IDs: AIBBAS-DCV-1..9.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

const _lint = 'linter:\n  rules:\n    public_member_api_docs: true\n';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_dcv_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  DocCoverage measure() => measureDocCoverage(p.join(root, 'pkg'));

  test('AIBBAS-DCV-1: an undocumented public member is found [2026-12-30]', () {
    write('pkg/lib/a.dart', '''
/// Documented.
class Documented {
  /// A documented field.
  int documented = 0;

  int undocumented = 0;
}
''');
    final c = measure();
    expect(c.total, 3);
    expect(c.documented, 2);
    expect(c.undocumented, ['a.dart:Documented.undocumented']);
    expect(c.percent, lessThan(100));
  });

  test('AIBBAS-DCV-2: the percent never rounds up to a false 100 '
      '[2026-12-30]', () {
    final b = StringBuffer('/// Documented.\nclass C {\n');
    for (var i = 0; i < 500; i++) {
      b.writeln('  /// Field $i.\n  int f$i = 0;');
    }
    b.writeln('  int missing = 0;\n}');
    write('pkg/lib/a.dart', '$b');
    final c = measure();
    expect(c.documented, c.total - 1);
    expect(c.percent, 99);
  });

  test('AIBBAS-DCV-3: an @override member is not counted, nor a setter '
      'whose getter exists, nor a private name or main [2026-12-30]', () {
    write('pkg/lib/a.dart', '''
/// Documented.
class C {
  int _v = 0;

  @override
  String toString() => 'C';

  /// The pair's getter carries the comment.
  int get paired => _v;
  set paired(int value) => _v = value;
}

void main() {}
''');
    final c = measure();
    expect(c.total, 2, reason: 'the class and the property');
    expect(c.percent, 100);
  });

  test('AIBBAS-DCV-4: the lint is read from analysis_options.yaml '
      '[2026-12-30]', () {
    write('pkg/lib/a.dart', '/// Documented.\nclass C {}\n');
    expect(measure().lintEnabled, isFalse);
    write('pkg/analysis_options.yaml', _lint);
    expect(measure().lintEnabled, isTrue);
  });

  Future<List<String>> run([Map<String, Object?> settings = const {}]) async {
    const rule = DartdocCoverageRule();
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(
          RuleRunClass.project,
          'pkg',
          natures: ['dart_package'],
        ),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'pkg',
          files: listScopeFiles(root, p.join(root, 'pkg')),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.file}'];
  }

  void documentedPackage() {
    write('pkg/pubspec.yaml', 'name: pkg\n');
    write('pkg/analysis_options.yaml', _lint);
    write(
      'pkg/lib/a.dart',
      '/// Documented.\nclass C {\n  /// A.\n  int a = 0;\n}\n',
    );
  }

  test('AIBBAS-DCV-5: a package at its floor passes; without a floor it is '
      'not measured [2026-12-30]', () async {
    documentedPackage();
    expect(await run({'floor': 100}), isEmpty);
    write('pkg/lib/b.dart', 'class Bare {}\n');
    expect(await run(), isEmpty);
    expect(const DartdocCoverageRule().parameters.single.defaultValue, isNull);
  });

  test('AIBBAS-DCV-6: an undocumented public member dropping the package '
      'below its floor fails, naming what to document [2026-12-30]', () async {
    documentedPackage();
    write('pkg/lib/b.dart', 'class Bare {}\n');
    expect(await run({'floor': 100}), ['dartdoc.coverage.below-floor pkg/lib']);
    expect(await run({'floor': 60}), isEmpty);
  });

  test('AIBBAS-DCV-7: a package without public_member_api_docs fails even at '
      'full coverage [2026-12-30]', () async {
    documentedPackage();
    File(p.join(root, 'pkg/analysis_options.yaml')).deleteSync();
    expect(await run({'floor': 100}), [
      'dartdoc.coverage.no-lint pkg/analysis_options.yaml',
    ]);
  });

  test('AIBBAS-DCV-8: a floor raised above the measurement fails '
      '[2026-12-30]', () async {
    documentedPackage();
    write('pkg/lib/b.dart', 'class Bare {}\n');
    final measured = measure().percent;
    expect(await run({'floor': measured}), isEmpty);
    expect(await run({'floor': measured + 1}), [
      'dartdoc.coverage.below-floor pkg/lib',
    ]);
  });

  test('AIBBAS-DCV-9: a floor that is no whole percent from 0 to 100 is '
      'reported [2026-12-30]', () async {
    documentedPackage();
    expect(await run({'floor': 101}), [
      'dartdoc.coverage.bad-floor pkg/buildkit.yaml',
    ]);
    expect(await run({'floor': 'high'}), [
      'dartdoc.coverage.bad-floor pkg/buildkit.yaml',
    ]);
  });
}
