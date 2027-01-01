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
      expect(file.neverTracked, BuildArtefacts.builtInNeverTracked);
      expect(
        [for (final x in file.stamps) '${x.pattern}|${x.ignoreKeys}'],
        [
          for (final x in BuildArtefacts.builtInStamps)
            '${x.pattern}|${x.ignoreKeys}',
        ],
      );
    });

    test('AIBBAS-ART-5: the never-tracked folders (the usual rules, rule 1): '
        'the built-in list, the file\'s `neverTracked:`, the folder a path '
        'lies in [2027-01-01]', () {
      final b = BuildArtefacts.builtIn;
      expect(b.neverTracked, contains('testlog'));
      expect(
        b.neverTrackedFolderOf('pkg/testlog/results/last.json'),
        'pkg/testlog/',
      );
      expect(b.neverTrackedFolderOf('testlog/'), 'testlog/');
      expect(b.neverTrackedFolderOf('a/build/x/y.txt'), 'a/build/');
      expect(b.neverTrackedFolderOf('lib/build.dart'), isNull);
      expect(b.neverTrackedFolderOf('lib/src/builder/x.dart'), isNull);
      expect(b.neverTrackedFolderOf('testlog'), isNull, reason: 'a file');
      write(BuildArtefacts.fileName, '''
kinds:
  - id: v
    patterns: ['*.versioner.dart']
neverTracked: [testlog/, out]
''');
      final a = BuildArtefacts.load(tmp.path);
      expect(a.neverTracked, ['testlog', 'out']);
      expect(a.neverTrackedFolderOf('web/out/main.js'), 'web/out/');
      expect(a.neverTrackedFolderOf('x/build/y'), isNull);
      write(BuildArtefacts.fileName, '''
kinds:
  - id: v
    patterns: ['*.versioner.dart']
neverTracked: [a/b]
''');
      expect(
        () => BuildArtefacts.load(tmp.path),
        throwsA(
          isA<BuildArtefactsException>().having(
            (e) => '$e',
            'message',
            contains('no folder name'),
          ),
        ),
      );
    });

    test('AIBBAS-ART-6: a stamped file (the usual rules, rule 3): a change of '
        'the ignored keys alone is stamp-only, any other change is not; the '
        'file\'s `stamps:` [2027-01-01]', () {
      final b = BuildArtefacts.builtIn;
      final stamp = b.stampOf('.tom/json-schema/roles/.generated-by');
      expect(stamp, isNotNull);
      expect(b.stampOf('.tom/json-schema/roles/role.schema.json'), isNull);
      const before = '''
{"generatedBy": "x", "version": "0.2.1",
 "build": {"commit": "d2795ab0", "builtAt": "2026-12-25T09:19:08Z"},
 "files": ["a.json"]}''';
      const stampOnly = '''
{"generatedBy": "x", "version": "0.2.1",
 "build": {"commit": "5215b974", "dirty": true, "builtAt": "2026-12-31T14:32Z"},
 "files": ["a.json"]}''';
      const real = '''
{"generatedBy": "x", "version": "0.2.1",
 "build": {"commit": "5215b974"},
 "files": ["a.json", "b.json"]}''';
      expect(stamp!.stampOnly(before, stampOnly), isTrue);
      expect(stamp.stampOnly(before, real), isFalse);
      expect(stamp.stampOnly(before, 'not json'), isFalse);
      write(BuildArtefacts.fileName, '''
kinds:
  - id: v
    patterns: ['*.versioner.dart']
stamps:
  - {pattern: '*.stamp.json', ignoreKeys: [at, by]}
''');
      final a = BuildArtefacts.load(tmp.path);
      expect(a.stampOf('.generated-by'), isNull);
      expect(
        a
            .stampOf('x/y.stamp.json')!
            .stampOnly('{"at": 1, "v": 2}', '{"at": 3, "by": "m", "v": 2}'),
        isTrue,
      );
      write(BuildArtefacts.fileName, '''
kinds:
  - id: v
    patterns: ['*.versioner.dart']
stamps:
  - {pattern: x}
''');
      expect(
        () => BuildArtefacts.load(tmp.path),
        throwsA(isA<BuildArtefactsException>()),
      );
    });
  });
}
