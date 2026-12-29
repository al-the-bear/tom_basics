// createAnalysisDriver (lib/src/analyzer_bootstrap.dart). On a fresh checkout
// a model package has no package config until `dart pub get` runs there;
// analysing it anyway resolved none of its imports, and a generator emitted
// nothing without a word. A package with dependencies is refused; one without
// needs no package config.
import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('analyzer_boot_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('AB-1 a package with dependencies and no package config is refused', () {
    File(p.join(dir.path, 'pubspec.yaml'))
        .writeAsStringSync('name: m\ndependencies:\n  some_package: ^0.4.0\n');
    expect(
      () => createAnalysisDriver(dir.path),
      throwsA(
        isA<UnresolvedPackageException>().having(
          (e) => e.toString(),
          'message',
          contains('run `dart pub get` there first'),
        ),
      ),
    );
  });

  test('AB-2 a package without dependencies needs no package config', () {
    File(p.join(dir.path, 'pubspec.yaml'))
        .writeAsStringSync('name: m\nenvironment:\n  sdk: ^3.11.0\n');
    expect(createAnalysisDriver(dir.path), isNotNull);
  });

  test('AB-3 the embedded SDK summary resolves dart:core types', () async {
    File(p.join(dir.path, 'pubspec.yaml'))
        .writeAsStringSync('name: m\nenvironment:\n  sdk: ^3.11.0\n');
    final file = p.normalize(p.absolute(p.join(dir.path, 'lib', 'a.dart')));
    File(file)
      ..createSync(recursive: true)
      ..writeAsStringSync('final List<String> names = [];\n');
    final driver = createAnalysisDriver(dir.path);
    driver.addFile(file);
    final result = await driver.getResolvedUnit(file);
    expect(result, isA<ResolvedUnitResult>());
    final errors = (result as ResolvedUnitResult).diagnostics
        .where((d) => d.diagnosticCode.type.name == 'COMPILE_TIME_ERROR')
        .toList();
    expect(errors, isEmpty, reason: '$errors');
  });

  test('AB-4 declaresDependencies reads the pubspec', () {
    expect(declaresDependencies(dir.path), isFalse, reason: 'no pubspec');
    File(p.join(dir.path, 'pubspec.yaml'))
        .writeAsStringSync('name: m\ndependencies:\n  path: ^1.9.0\n');
    expect(declaresDependencies(dir.path), isTrue);
  });
}
