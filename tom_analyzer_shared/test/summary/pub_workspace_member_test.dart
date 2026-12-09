// A member of a Dart pub workspace (`resolution: workspace`) has no
// `pubspec.lock` and no `.dart_tool/package_config.json` of its own: pub keeps
// one of each at the workspace root and writes `.dart_tool/pub/
// workspace_ref.json` into the member. The summary-cache stage and the
// dependency resolver read the root's, so a member resolves the workspace's
// dependencies (GitHub al-the-bear/tom_d4rt #26).
@Tags(['integration'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';

void main() {
  late Directory tempDir;

  setUp(() => tempDir = Directory.systemTemp.createTempSync('pub_ws_member_'));
  tearDown(() => tempDir.deleteSync(recursive: true));

  void write(String relative, String content) {
    File(p.join(tempDir.path, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  group('pubResolutionRoot', () {
    test('PWM-1: a member with workspace_ref.json maps to the workspace '
        'root', () {
      write('pubspec.yaml', 'name: ws\nworkspace: [apps/a]\n');
      write('.dart_tool/package_config.json', '{"packages": []}');
      write('pubspec.lock', 'packages: {}\n');
      write('apps/a/pubspec.yaml', 'name: a\nresolution: workspace\n');
      write(
        'apps/a/.dart_tool/pub/workspace_ref.json',
        '{"workspaceRoot": "../../../.."}',
      );
      expect(
        pubResolutionRoot(p.join(tempDir.path, 'apps', 'a')),
        p.normalize(p.absolute(tempDir.path)),
      );
    });

    test('PWM-2: a member without the reference maps to the nearest '
        'package config above it', () {
      write('pubspec.yaml', 'name: ws\nworkspace: [libs/b]\n');
      write('.dart_tool/package_config.json', '{"packages": []}');
      write('libs/b/pubspec.yaml', 'name: b\nresolution: workspace\n');
      expect(
        pubResolutionRoot(p.join(tempDir.path, 'libs', 'b')),
        p.normalize(p.absolute(tempDir.path)),
      );
    });

    test('PWM-3: a project that is no member stays itself, even under a '
        'resolved parent', () {
      write('.dart_tool/package_config.json', '{"packages": []}');
      write('own/pubspec.yaml', 'name: own\n');
      final own = p.join(tempDir.path, 'own');
      expect(pubResolutionRoot(own), p.normalize(p.absolute(own)));
      write('own/.dart_tool/package_config.json', '{"packages": []}');
      expect(pubResolutionRoot(own), p.normalize(p.absolute(own)));
    });
  });

  group('a real pub workspace', () {
    late String root;
    late String member;
    var resolved = false;

    setUp(() async {
      root = tempDir.path;
      write('pubspec.yaml', '''
name: ws_root
publish_to: none
environment:
  sdk: ^3.6.0
workspace:
  - apps/a
  - libs/b
''');
      write('libs/b/pubspec.yaml', '''
name: b
publish_to: none
environment:
  sdk: ^3.6.0
resolution: workspace
dependencies:
  path: any
  c:
    path: ../../third_party/c
''');
      write('libs/b/lib/b.dart', 'int b() => 1;\n');
      write('third_party/c/pubspec.yaml', '''
name: c
publish_to: none
environment:
  sdk: ^3.6.0
''');
      write('third_party/c/lib/c.dart', 'int c() => 3;\n');
      write('apps/a/pubspec.yaml', '''
name: a
publish_to: none
environment:
  sdk: ^3.6.0
resolution: workspace
dependencies:
  b: any
''');
      write(
        'apps/a/lib/a.dart',
        "import 'package:b/b.dart';\nint a() => b();\n",
      );
      member = p.join(root, 'apps', 'a');
      final get = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: root);
      resolved = get.exitCode == 0;
      if (!resolved) {
        // ignore: avoid_print
        print('dart pub get --offline failed: ${get.stderr}');
      }
    });

    test('PWM-4: pub left the member without a lock of its own', () {
      if (!resolved) return markTestSkipped('dart pub get --offline failed');
      expect(File(p.join(member, 'pubspec.lock')).existsSync(), isFalse);
      expect(pubResolutionRoot(member), p.normalize(p.absolute(root)));
    });

    test('PWM-5: the resolver gives a member the workspace root\'s '
        'dependencies, path dependencies relative to the root', () async {
      if (!resolved) return markTestSkipped('dart pub get --offline failed');
      final fromMember = await DependencyResolver()
          .resolveVersionedDependencies(member);
      final fromRoot = await DependencyResolver().resolveVersionedDependencies(
        root,
      );
      expect(fromMember, fromRoot);
      // The workspace's members are no entries of the lock; the hosted and
      // path dependencies are.
      expect(fromMember.map((d) => d.name), containsAll(['c', 'path']));
      final c = fromMember.singleWhere((d) => d.name == 'c');
      expect(c.source, 'path');
      expect(
        p.normalize(c.path!),
        p.normalize(p.join(p.absolute(root), 'third_party', 'c')),
      );
    });

    test('PWM-6: the stage run on a member resolves the workspace and loads '
        'the same summaries as on the root', () async {
      if (!resolved) return markTestSkipped('dart pub get --offline failed');
      SummaryCacheManager cache() => SummaryCacheManager(
        root,
        cacheDirectory: p.join(root, '.tom', 'analyzer-cache'),
      );
      final memberLog = <String>[];
      final fromMember = await runSummaryCacheStage(
        member,
        cacheManager: cache(),
        log: memberLog.add,
      );
      expect(
        memberLog.where((l) => l.contains('Could not resolve')),
        isEmpty,
        reason: memberLog.join('\n'),
      );
      expect(fromMember, isNotNull);
      expect(fromMember!.summaryPaths, isNotNull);
      expect(
        fromMember.summaryPaths!.map(p.basename),
        contains(startsWith('path@')),
      );

      final fromRoot = await runSummaryCacheStage(
        root,
        cacheManager: cache(),
        log: (_) {},
      );
      expect(fromRoot!.summaryPaths, fromMember.summaryPaths);
      expect(fromRoot.sdkSummaryPath, fromMember.sdkSummaryPath);
    });
  });
}
