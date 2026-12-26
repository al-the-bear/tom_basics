import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('aibbas_art_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(tmp.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  group('BuildArtefacts', () {
    test('AIBBAS-ART-1: the built-in kinds classify every rule-7 kind, each '
        'where it applies [2026-12-26]', () {
      const a = BuildArtefacts.builtIn;
      expect(a.kindOf('lib/src/version.versioner.dart')?.id, 'versioner');
      expect(a.kindOf('lib/src/bridges/x.b.dart')?.id, 'd4rt-bridge');
      expect(a.kindOf('lib/a.reflection.dart')?.id, 'reflection');
      expect(a.kindOf('lib/a.reflection_segment.dart')?.id, 'reflection');
      expect(
        a.kindOf('lib/a.reflection_segment.manifest.yaml')?.id,
        'reflection',
      );
      // A lock: a library's everywhere, an application's only on a peer.
      expect(a.kindOf('app/pubspec.lock'), isNull);
      expect(
        a.kindOf('lib_pkg/pubspec.lock', library: true)?.id,
        'library-lock',
      );
      expect(a.kindOf('app/pubspec.lock', peer: true)?.id, 'application-lock');
      // The plugin registrants: build artefacts in a fork only.
      const reg = 'macos/Flutter/GeneratedPluginRegistrant.swift';
      expect(a.kindOf(reg), isNull);
      expect(a.kindOf(reg, fork: true)?.id, 'plugin-registrant');
      expect(
        a.kindOf('linux/flutter/generated_plugins.cmake', fork: true)?.id,
        'plugin-registrant',
      );
      // Real changes.
      expect(a.kindOf('lib/src/thing.dart'), isNull);
      expect(a.kindOf('README.md', peer: true, fork: true), isNull);
      expect(a.kindOf(r'lib\src\v.versioner.dart')?.id, 'versioner');
      expect(a.source, isNull);
    });

    test('AIBBAS-ART-2: .tom/build_artefacts.yaml is read when the root has '
        'one; without it the built-in list [2026-12-26]', () {
      expect(BuildArtefacts.load(tmp.path).source, isNull);
      write(BuildArtefacts.fileName, '''
kinds:
  - id: stamps
    title: Stamps
    patterns: ['*.stamp.dart']
  - id: peer-json
    title: JSON on a peer
    patterns: [data.json]
    where: peer
''');
      final a = BuildArtefacts.load(tmp.path);
      expect(a.source, p.join(tmp.path, BuildArtefacts.fileName));
      expect(a.kinds.map((k) => k.id), ['stamps', 'peer-json']);
      expect(a.kindOf('lib/x.stamp.dart')?.title, 'Stamps');
      expect(a.kindOf('lib/v.versioner.dart'), isNull);
      expect(a.kindOf('cfg/data.json'), isNull);
      expect(a.kindOf('cfg/data.json', peer: true)?.id, 'peer-json');
    });

    test('AIBBAS-ART-3: a malformed file is refused, naming the file and '
        'what is wrong [2026-12-26]', () {
      write(
        BuildArtefacts.fileName,
        'kinds:\n  - id: x\n    where: moon\n'
        '    patterns: [a]\n',
      );
      expect(
        () => BuildArtefacts.load(tmp.path),
        throwsA(
          isA<BuildArtefactsException>().having(
            (e) => '$e',
            'message',
            allOf(contains('build_artefacts.yaml'), contains('moon')),
          ),
        ),
      );
      write(BuildArtefacts.fileName, 'kinds: nope\n');
      expect(
        () => BuildArtefacts.load(tmp.path),
        throwsA(isA<BuildArtefactsException>()),
      );
    });

    test('AIBBAS-ART-4: the root\'s .tom/build_artefacts.yaml lists exactly '
        'the built-in kinds [2026-12-26]', () {
      // The Tom root above this package, when the test runs in the tree.
      var dir = Directory.current.absolute.path;
      String? root;
      while (true) {
        if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) {
          root = dir;
          break;
        }
        final up = p.dirname(dir);
        if (up == dir) break;
        dir = up;
      }
      if (root == null ||
          !File(p.join(root, BuildArtefacts.fileName)).existsSync()) {
        markTestSkipped('no Tom root with ${BuildArtefacts.fileName} above');
        return;
      }
      final file = BuildArtefacts.load(root);
      String key(BuildArtefactKind k) =>
          '${k.id}|${k.where.name}|${k.patterns.join(',')}';
      expect(
        file.kinds.map(key).toList(),
        BuildArtefacts.builtIn.kinds.map(key).toList(),
      );
    });

    test('AIBBAS-ART-5: isApplicationDirectory: an executable in bin/ or a '
        'Flutter app with lib/main.dart [2026-12-26]', () {
      write('cli/pubspec.yaml', 'name: cli\n');
      write('cli/bin/cli.dart', 'void main() {}\n');
      write(
        'app/pubspec.yaml',
        'name: app\ndependencies:\n  flutter:\n'
            '    sdk: flutter\n',
      );
      write('app/lib/main.dart', 'void main() {}\n');
      write('lib_pkg/pubspec.yaml', 'name: lib_pkg\n');
      write('lib_pkg/lib/lib_pkg.dart', '');
      expect(isApplicationDirectory(p.join(tmp.path, 'cli')), isTrue);
      expect(isApplicationDirectory(p.join(tmp.path, 'app')), isTrue);
      expect(isApplicationDirectory(p.join(tmp.path, 'lib_pkg')), isFalse);
    });
  });
}
