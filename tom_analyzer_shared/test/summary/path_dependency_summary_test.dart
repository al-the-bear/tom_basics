@Tags(['integration'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';

/// The summary-cache stage with path dependencies keyed by content
/// (`runSummaryCacheStage(cachePathDependencies: true)`).
///
/// The project depends by path on `gamma`, which depends on `alpha`, which
/// depends on `empty` (a package without libraries, like `lints`). The stage
/// caches `alpha` and `gamma` under their content keys; a second run reads
/// the same bundles and writes none; an edit to `alpha` gives `alpha` and its
/// dependent `gamma` new bundles, built from the new sources, and leaves the
/// old ones for any run still using them.
///
/// Tagged 'integration': it builds real summaries (and the SDK summary) in a
/// hermetic cache directory.
void main() {
  late Directory tempDir;
  late String project;
  late SummaryCacheManager cache;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('path_summary_test_');
    project = p.join(tempDir.path, 'app');
    _package(tempDir.path, 'empty', dependencies: const []);
    _package(
      tempDir.path,
      'alpha',
      dependencies: const ['empty'],
      libraries: {'alpha.dart': 'class Alpha {}\n'},
    );
    _package(
      tempDir.path,
      'gamma',
      dependencies: const ['alpha'],
      libraries: {
        'gamma.dart':
            "import 'package:alpha/alpha.dart';\n"
            'class Gamma extends Alpha {}\n',
      },
    );
    _write(project, 'pubspec.lock', '''
packages:
${_pathEntry('alpha', 'transitive')}
${_pathEntry('empty', 'transitive')}
${_pathEntry('gamma', 'direct main')}
sdks:
  dart: ">=3.0.0 <4.0.0"
''');
    cache = SummaryCacheManager(
      project,
      cacheDirectory: p.join(tempDir.path, 'cache'),
    );
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<List<String>> stage({List<String>? logs}) async {
    final result = await runSummaryCacheStage(
      project,
      cacheManager: cache,
      cachePathDependencies: true,
      log: logs?.add ?? (_) {},
    );
    return [...?result?.summaryPaths]..sort();
  }

  Set<String> bundlesOnDisk() => {
    for (final f in Directory(cache.cacheDirectory).listSync())
      if (f.path.endsWith('.sum') && !p.basename(f.path).startsWith('sdk@'))
        p.basename(f.path),
  };

  test('caches path dependencies by content, and follows an edit', () async {
    final logs = <String>[];
    final first = await stage(logs: logs);
    expect(
      logs.where((l) => l.startsWith('Warning: failed')),
      isEmpty,
      reason: logs.join('\n'),
    );
    expect(first.map(p.basename), [
      startsWith('alpha@path+'),
      startsWith('gamma@path+'),
    ]);
    final firstBundles = bundlesOnDisk();

    // Unchanged sources: the same bundles, nothing written.
    expect(await stage(), first);
    expect(bundlesOnDisk(), firstBundles);

    // An edit to alpha: alpha and its dependent gamma get new bundles.
    _write(
      p.join(tempDir.path, 'alpha'),
      'lib/src/beta.dart',
      'class Beta {}\n',
    );
    final second = await stage();
    expect(second, hasLength(2));
    expect(second.toSet().intersection(first.toSet()), isEmpty);
    final alphaBundle = second.firstWhere(
      (s) => p.basename(s).startsWith('alpha@'),
    );
    expect(
      summaryLibraryUris(File(alphaBundle).readAsBytesSync()),
      contains('package:alpha/src/beta.dart'),
    );
    // The old bundles stay for a run that may still be using them.
    expect(bundlesOnDisk(), containsAll(firstBundles));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

String _pathEntry(String name, String dependency) =>
    '''
  $name:
    dependency: "$dependency"
    description:
      path: "../$name"
      relative: true
    source: path
    version: "1.0.0"''';

void _package(
  String root,
  String name, {
  required List<String> dependencies,
  Map<String, String> libraries = const {},
}) {
  final dir = p.join(root, name);
  _write(
    dir,
    'pubspec.yaml',
    'name: $name\nversion: 1.0.0\n'
        'environment:\n  sdk: ">=3.0.0 <4.0.0"\n'
        '${dependencies.isEmpty ? '' : 'dependencies:\n'}'
        '${dependencies.map((d) => '  $d:\n    path: ../$d\n').join()}',
  );
  for (final entry in libraries.entries) {
    _write(dir, 'lib/${entry.key}', entry.value);
  }
}

void _write(String root, String relative, String content) {
  final file = File(p.join(root, relative));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
