/// The Flutter SDK is found on every platform, and an SDK summary built
/// without it is not kept once it is found.
///
/// On Windows `getFlutterSdkPath` asked `which flutter`, a command Windows
/// does not have, so with no `FLUTTER_ROOT` it found nothing: the SDK summary
/// was built without Flutter's embedder, cached as the summary of that Dart
/// SDK, and every later run read Flutter against an SDK without `dart:ui`.
/// tom_d4rt_generator then wrote bridges in which `Offset`, `Locale`,
/// `VoidCallback` ... were unknown (`List<dynamic>` for `List<Offset>`,
/// 5683 analyzer errors in the Flutter twins on legiondary01).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/sdk/build_sdk_summary.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';

void main() {
  late Directory work;

  String write(String path, String text) {
    final file = File(p.join(work.path, path))..createSync(recursive: true);
    file.writeAsStringSync(text);
    return file.path;
  }

  setUp(() {
    work = Directory(
      p.join(
        Directory.current.path,
        'ztmp',
        'flutter_sdk_detection_${DateTime.now().microsecondsSinceEpoch}',
      ),
    )..createSync(recursive: true);
  });

  tearDown(() {
    if (work.existsSync()) work.deleteSync(recursive: true);
  });

  group('flutterSdkOnPath', () {
    test('FSD-1: Windows rules find flutter.bat in a ;-separated PATH, as '
        'Flutter ships it there [2026-12-24]', () {
      write('sdk/bin/flutter.bat', '@echo off\n');
      final path = [
        p.join(work.path, 'missing'),
        p.join(work.path, 'sdk', 'bin'),
      ].join(';');
      expect(flutterSdkOnPath(path, windows: true), p.join(work.path, 'sdk'));
    });

    test('FSD-2: POSIX rules take `flutter` from a :-separated PATH, follow '
        'a symbolic link to the SDK and ignore flutter.bat [2026-12-24]', () {
      write('batonly/flutter.bat', '@echo off\n');
      write('sdk/bin/flutter', '#!/bin/sh\n');
      Directory(p.join(work.path, 'links')).createSync();
      Link(
        p.join(work.path, 'links', 'flutter'),
      ).createSync(p.join(work.path, 'sdk', 'bin', 'flutter'));
      final path = [
        p.join(work.path, 'batonly'),
        p.join(work.path, 'links'),
      ].join(':');
      expect(
        p.canonicalize(flutterSdkOnPath(path, windows: false)!),
        p.canonicalize(p.join(work.path, 'sdk')),
      );
    });

    test('FSD-3: no PATH, or no flutter on it, finds nothing [2026-12-24]', () {
      expect(flutterSdkOnPath(null, windows: true), isNull);
      expect(flutterSdkOnPath('', windows: false), isNull);
      expect(
        flutterSdkOnPath(p.join(work.path, 'nothing'), windows: false),
        isNull,
      );
    });
  });

  test('FSD-4/5: a cached SDK summary without dart:ui is rebuilt with the '
      'embedder of the sky_engine the project resolved, and then kept; '
      'bundles that see dart:ui change name with it [2026-12-24]', () async {
    final sdkPath =
        resolveDartSdkPath() ??
        p.dirname(p.dirname(Platform.resolvedExecutable));
    // A miniature sky_engine, as the project's package config records it.
    write('sky_engine/lib/_embedder.yaml', '''
embedded_libs:
  "dart:ui": "ui/ui.dart"
''');
    write('sky_engine/lib/ui/ui.dart', '''
library dart.ui;

class Offset {
  const Offset(this.dx, this.dy);
  final double dx;
  final double dy;
}
''');
    write('app/pubspec.yaml', 'name: app\n');
    write('app/pubspec.lock', 'packages: {}\n');
    write('app/.dart_tool/package_config.json', '''
{
  "configVersion": 2,
  "packages": [
    { "name": "sky_engine", "rootUri": "../../sky_engine", "packageUri": "lib/" }
  ]
}
''');
    final app = p.join(work.path, 'app');

    final cache = SummaryCacheManager(
      app,
      dartSdkVersion: '0.0.0-fsd4',
      cacheDirectory: p.join(work.path, 'cache'),
    );
    final resolver = DependencyResolver();
    await resolver.resolveVersionedDependencies(app);
    final generator = SummaryGenerator(
      cacheManager: cache,
      dependencyResolver: resolver,
    );

    // What a run that could not find Flutter left in the cache.
    await cache.writeSdkSummary(
      await buildSdkSummary(
        resourceProvider: PhysicalResourceProvider.INSTANCE,
        sdkPath: sdkPath,
      ),
    );
    List<String> cachedLibraries() =>
        summaryLibraryUris(File(cache.getSdkSummaryPath()).readAsBytesSync());
    expect(cachedLibraries(), isNot(contains('dart:ui')));

    // FSD-5's subject: bundle names before and after the rebuild.
    PackageDependency hosted(String name) =>
        PackageDependency(name: name, version: '1.0.0', source: 'hosted');
    Future<Map<String, String>> fingerprints() =>
        generator.computeDependencyFingerprints(
          [hosted('flutter'), hosted('sky_engine'), hosted('meta')],
          directDependencyGraph: {
            'flutter': {'sky_engine', 'meta'},
            'sky_engine': <String>{},
            'meta': <String>{},
          },
        );
    final before = await fingerprints();

    expect(await generator.generateSdkSummary(), isTrue);
    expect(cachedLibraries(), contains('dart:ui'));

    expect(await generator.generateSdkSummary(), isFalse);

    // FSD-5: a bundle that sees dart:ui (sky_engine in its closure, or
    // sky_engine itself) is named by whether the SDK summary holds dart:ui,
    // so one linked without it is never read again; others keep their names.
    final after = await fingerprints();
    expect(before['flutter'], endsWith('dart-ui: no'));
    expect(after['flutter'], endsWith('dart-ui: yes'));
    expect(after['sky_engine'], endsWith('dart-ui: yes'));
    expect(after['meta'], before['meta']);
    expect(after['meta'], isNot(contains('dart-ui')));
  });
}
