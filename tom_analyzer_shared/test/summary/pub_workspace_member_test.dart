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

/// A temporary folder of the running test, deleted when it ends.
///
/// Each test holds its own folder in a local: a test that times out keeps
/// running in the background, and through a variable the group shares it
/// would go on with the next test's folder.
Directory _scratch() {
  final dir = Directory.systemTemp.createTempSync('pub_ws_member_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

void _write(Directory dir, String relative, String content) {
  File(p.join(dir.path, relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
}

/// A real pub workspace in its own [_scratch] folder: root `ws_root` with the
/// members `apps/a` (depending on `b`) and `libs/b` (depending on the hosted
/// `path` and the path package `third_party/c`), resolved with
/// `dart pub get --offline`. [resolved] is false when pub could not resolve it
/// offline.
Future<({String root, String member, bool resolved})> _realWorkspace() async {
  final dir = _scratch();
  _write(dir, 'pubspec.yaml', '''
name: ws_root
publish_to: none
environment:
  sdk: ^3.6.0
workspace:
  - apps/a
  - libs/b
''');
  _write(dir, 'libs/b/pubspec.yaml', '''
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
  _write(dir, 'libs/b/lib/b.dart', 'int b() => 1;\n');
  _write(dir, 'third_party/c/pubspec.yaml', '''
name: c
publish_to: none
environment:
  sdk: ^3.6.0
''');
  _write(dir, 'third_party/c/lib/c.dart', 'int c() => 3;\n');
  _write(dir, 'apps/a/pubspec.yaml', '''
name: a
publish_to: none
environment:
  sdk: ^3.6.0
resolution: workspace
dependencies:
  b: any
''');
  _write(
    dir,
    'apps/a/lib/a.dart',
    "import 'package:b/b.dart';\nint a() => b();\n",
  );
  final get = await Process.run(Platform.resolvedExecutable, [
    'pub',
    'get',
    '--offline',
  ], workingDirectory: dir.path);
  if (get.exitCode != 0) {
    // ignore: avoid_print
    print('dart pub get --offline failed: ${get.stderr}');
  }
  return (
    root: dir.path,
    member: p.join(dir.path, 'apps', 'a'),
    resolved: get.exitCode == 0,
  );
}

void main() {
  group('pubResolutionRoot', () {
    test('PWM-1: a member with workspace_ref.json maps to the workspace '
        'root', () {
      final dir = _scratch();
      _write(dir, 'pubspec.yaml', 'name: ws\nworkspace: [apps/a]\n');
      _write(dir, '.dart_tool/package_config.json', '{"packages": []}');
      _write(dir, 'pubspec.lock', 'packages: {}\n');
      _write(dir, 'apps/a/pubspec.yaml', 'name: a\nresolution: workspace\n');
      _write(
        dir,
        'apps/a/.dart_tool/pub/workspace_ref.json',
        '{"workspaceRoot": "../../../.."}',
      );
      expect(
        pubResolutionRoot(p.join(dir.path, 'apps', 'a')),
        p.normalize(p.absolute(dir.path)),
      );
    });

    test('PWM-2: a member without the reference maps to the nearest '
        'package config above it', () {
      final dir = _scratch();
      _write(dir, 'pubspec.yaml', 'name: ws\nworkspace: [libs/b]\n');
      _write(dir, '.dart_tool/package_config.json', '{"packages": []}');
      _write(dir, 'libs/b/pubspec.yaml', 'name: b\nresolution: workspace\n');
      expect(
        pubResolutionRoot(p.join(dir.path, 'libs', 'b')),
        p.normalize(p.absolute(dir.path)),
      );
    });

    test('PWM-3: a project that is no member stays itself, even under a '
        'resolved parent', () {
      final dir = _scratch();
      _write(dir, '.dart_tool/package_config.json', '{"packages": []}');
      _write(dir, 'own/pubspec.yaml', 'name: own\n');
      final own = p.join(dir.path, 'own');
      expect(pubResolutionRoot(own), p.normalize(p.absolute(own)));
      _write(dir, 'own/.dart_tool/package_config.json', '{"packages": []}');
      expect(pubResolutionRoot(own), p.normalize(p.absolute(own)));
    });
  });

  group('a real pub workspace', () {
    test('PWM-4: pub left the member without a lock of its own', () async {
      final (:root, :member, :resolved) = await _realWorkspace();
      if (!resolved) return markTestSkipped('dart pub get --offline failed');
      expect(File(p.join(member, 'pubspec.lock')).existsSync(), isFalse);
      expect(pubResolutionRoot(member), p.normalize(p.absolute(root)));
    });

    test('PWM-5: the resolver gives a member the workspace root\'s '
        'dependencies, path dependencies relative to the root', () async {
      final (:root, :member, :resolved) = await _realWorkspace();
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
      final (:root, :member, :resolved) = await _realWorkspace();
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
    // Each test runs `dart pub get` and, for PWM-6, two summary-cache stages:
    // the 30 s default does not hold on a busy machine.
  }, timeout: const Timeout(Duration(minutes: 2)));
}
