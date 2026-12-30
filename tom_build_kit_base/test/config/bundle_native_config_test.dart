/// `bundle-native:` of `buildkit.yaml`: typed reading, the problems it
/// reports, and the schema's declaration.
///
/// Test IDs: AIBBAS-BNC-1..3.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _section = '''
bundle-native:
  root: ../../../tom_binaries
  files:
    - {from: "tom/{platform}/tom_office_host", to: Contents/MacOS, sign: tom_office_host}
    - {from: "pdfium/{platform}/pdfium.version.json", to: Contents/Resources}
    - {from: "pdfium/{platform}/LICENSE", to: Contents/Resources/licenses/pdfium, optional: true, fresh: true}
    - {from: "pdfium/{platform}/licenses/", to: Contents/Resources/licenses/pdfium, optional: true}
''';

Map<String, Object?> _raw(String text) =>
    (plainJson(loadYaml(text))! as Map).cast<String, Object?>();

ConfigFile _file(String text) => ConfigFile(
  kind: ConfigFileKind.project,
  path: 'p/buildkit.yaml',
  absolutePath: '/r/p/buildkit.yaml',
  raw: _raw(text),
);

void main() {
  test('AIBBAS-BNC-1: bundle-native: is read typed [2026-12-28]', () {
    final problems = <ConfigProblem>[];
    final config = ProjectConfig.read(_file(_section), problems: problems);
    expect(problems, isEmpty);
    final b = config.bundleNative!;
    expect(b.root, '../../../tom_binaries');
    expect(b.debug, isFalse);
    expect(b.files, hasLength(4));
    expect(b.files.first.sign, 'tom_office_host');
    expect(b.files.first.to, 'Contents/MacOS');
    expect(b.files[1].sign, isNull);
    expect(b.files[2].optional && b.files[2].fresh, isTrue);
    expect(b.files[3].from, endsWith('/'));
    expect(
      ProjectConfig.read(_file('x: 1'), problems: []).bundleNative,
      isNull,
    );
  });

  test('AIBBAS-BNC-2: a section that breaks its rules is left out with its '
      'problems [2026-12-28]', () {
    final problems = <ConfigProblem>[];
    final config = ProjectConfig.read(
      _file('''
bundle-native:
  debug: yes please
  files:
    - {from: a, to: ../outside}
    - {from: b, to: Contents/MacOS, sign: "not an id", extra: 1}
'''),
      problems: problems,
    );
    expect(config.bundleNative, isNull);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'bundle-native.debug: no boolean',
      'bundle-native.files[0]: `to` leaves the bundle',
      'bundle-native.files[1]: unknown key `extra`',
      'bundle-native.files[1]: `sign` is no identifier',
    ]);
    final empty = <ConfigProblem>[];
    ProjectConfig.read(_file('bundle-native: {files: []}'), problems: empty);
    expect(empty.single.message, 'no list of files');
  });

  test('AIBBAS-BNC-3: the schema declares bundle-native: [2026-12-28]', () {
    expect(validateSchema(buildkitSchema, _raw(_section)), isEmpty);
    final bad = validateSchema(buildkitSchema, {
      'bundle-native': {
        'files': [
          {'from': 'a'},
          {'from': 'b', 'to': 'c', 'sign': 'a b'},
        ],
      },
    });
    expect(bad.map((v) => v.pointer).toSet(), {
      '/bundle-native/files/0',
      '/bundle-native/files/1/sign',
    });
  });
}
