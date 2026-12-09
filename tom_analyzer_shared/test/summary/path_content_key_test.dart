/// A path dependency keyed by the content of its sources.
///
/// A path dependency's version is the one in its pubspec, which stays the same
/// while its sources change; a summary named by it could be read for sources
/// it was not built from. Keyed by a hash of what a summary is built from —
/// its `pubspec.yaml` and the `.dart` files under its `lib/` — every edit
/// gives a new name, and an untouched package keeps its own.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';

void main() {
  late Directory tempDir;
  late String package;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('path_content_key_test_');
    package = p.join(tempDir.path, 'alpha');
    _write(package, 'pubspec.yaml', 'name: alpha\nversion: 1.0.0\n');
    _write(package, 'lib/alpha.dart', 'class Alpha {}\n');
    _write(package, 'lib/src/inner.dart', 'class Inner {}\n');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  String hash() => DependencyResolver.pathContentHash(package)!;

  group('DependencyResolver.pathContentHash', () {
    test('is stable for unchanged sources', () {
      expect(hash(), matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(hash(), hash());
    });

    test('changes when a library under lib/ changes', () {
      final before = hash();
      _write(package, 'lib/src/inner.dart', 'class Inner { int x = 0; }\n');
      expect(hash(), isNot(before));
    });

    test('changes when a library is added or renamed', () {
      final before = hash();
      _write(package, 'lib/src/more.dart', 'class More {}\n');
      final added = hash();
      expect(added, isNot(before));
      File(
        p.join(package, 'lib/src/more.dart'),
      ).renameSync(p.join(package, 'lib/src/other.dart'));
      expect(hash(), isNot(added));
    });

    test('changes when the pubspec changes', () {
      final before = hash();
      _write(package, 'pubspec.yaml', 'name: alpha\nversion: 1.0.1\n');
      expect(hash(), isNot(before));
    });

    test('ignores what a summary is not built from', () {
      final before = hash();
      _write(package, 'test/alpha_test.dart', 'void main() {}\n');
      _write(package, 'lib/notes.txt', 'not a library');
      _write(package, 'README.md', '# alpha');
      expect(hash(), before);
    });

    test('moving bytes between files changes it', () {
      _write(package, 'lib/a.dart', 'ab');
      _write(package, 'lib/b.dart', 'c');
      final before = hash();
      _write(package, 'lib/a.dart', 'a');
      _write(package, 'lib/b.dart', 'bc');
      expect(hash(), isNot(before));
    });

    test('is null without a pubspec', () {
      File(p.join(package, 'pubspec.yaml')).deleteSync();
      expect(DependencyResolver.pathContentHash(package), isNull);
    });
  });

  group('content-keyed path dependencies', () {
    late String project;

    setUp(() {
      project = p.join(tempDir.path, 'app');
      _write(project, 'pubspec.lock', '''
packages:
  alpha:
    dependency: "direct main"
    description:
      path: "../alpha"
      relative: true
    source: path
    version: "1.0.0"
sdks:
  dart: ">=3.0.0 <4.0.0"
''');
    });

    test('are not cacheable by default', () async {
      final deps = await DependencyResolver().resolveVersionedDependencies(
        project,
      );
      final alpha = deps.single;
      expect(alpha.contentHash, isNull);
      expect(alpha.isCacheable, isFalse);
      expect(alpha.cacheVersion, '1.0.0');
    });

    test('are cacheable under the content key when asked', () async {
      final deps = await DependencyResolver(
        contentKeyedPaths: true,
      ).resolveVersionedDependencies(project);
      final alpha = deps.single;
      expect(alpha.isCacheable, isTrue);
      expect(alpha.version, '1.0.0');
      expect(alpha.contentHash, hash());
      expect(alpha.cacheVersion, 'path+${hash()}');
      expect(alpha.cacheKey, 'alpha@path+${hash()}');
    });

    test('an edit gives a new cache path; the old one is not read', () async {
      final resolver = DependencyResolver(contentKeyedPaths: true);
      final cache = SummaryCacheManager(
        project,
        cacheDirectory: p.join(tempDir.path, 'cache'),
      );
      String pathOf(PackageDependency d) => cache.getCachePath(
        d.name,
        d.cacheVersion,
        fingerprint: SummaryGenerator.fingerprintFormat,
      );

      final before = (await resolver.resolveVersionedDependencies(
        project,
      )).single;
      _write(package, 'lib/alpha.dart', 'class Alpha {}\nclass Beta {}\n');
      final after = (await resolver.resolveVersionedDependencies(
        project,
      )).single;

      expect(pathOf(after), isNot(pathOf(before)));
      expect(p.basename(pathOf(after)), startsWith('alpha@path+'));
    });
  });
}

void _write(String root, String relative, String content) {
  final file = File(p.join(root, relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
