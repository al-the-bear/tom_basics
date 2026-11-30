// BK-GEN: `buildkit :d4rtgen` as an incremental step that runs a generator
// built on tom_build_base, the way buildkit runs the real one: wired from
// `buildkit_master.yaml`'s `nested_tools:`, asked for `--dump-definitions`
// and `--version`, then run with `--nested` in each project.
//
// The fake generator is a Dart program on tom_build_base whose executor
// implements only `execute()`, as d4rtgen's does. It writes
// `lib/generated.dart` from the version the project's `pubspec.lock`
// resolves for the package it "bridges" and appends the project to `gen.log`
// beside it. The fixture workspace is a git repository under .dart_tool, run
// without a binaries layer.
@TestOn('vm && !windows')
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final _buildkit = p.join(Directory.current.path, 'bin', 'buildkit.dart');
final _packageConfig = p.join(
  Directory.current.path,
  '.dart_tool',
  'package_config.json',
);

/// The fake generator (see the file comment).
const _generator = r'''
import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';

class _Generate extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final project = context.path;
    final lock = File('$project/pubspec.lock').readAsStringSync();
    final version = RegExp(r'bridged:[^]*?version: "([^"]+)"')
        .firstMatch(lock)![1];
    File('$project/lib/generated.dart')
        .writeAsStringSync('// bridged $version\n');
    File('$project/../gen.log').writeAsStringSync(
      '${project.split('/').last}\n',
      mode: FileMode.append,
    );
    return ItemResult.success(path: project, name: context.name);
  }
}

Future<void> main(List<String> args) async {
  final result = await ToolRunner(
    tool: ToolDefinition(
      name: 'd4rtgen',
      description: 'A fake generator',
      version: '1.0.0',
      mode: ToolMode.singleCommand,
      worksWithNatures: {DartProjectFolder},
      features: NavigationFeatures.projectTool,
    ),
    executors: {'default': _Generate()},
  ).run(args);
  exit(result.success ? 0 : 1);
}
''';

String _lock(String version) =>
    '''
packages:
  bridged:
    dependency: "direct main"
    description:
      name: bridged
      url: "https://pub.dev"
    source: hosted
    version: "$version"
sdks:
  dart: ">=3.0.0 <4.0.0"
''';

void main() {
  late Directory root;
  late Directory bin;
  late String fakegen;

  // The fake generator, compiled once: started under the JIT it would
  // compile tom_build_base on every call (wiring, --version, each run).
  setUpAll(() {
    final dartTool = Directory(p.join(Directory.current.path, '.dart_tool'))
      ..createSync(recursive: true);
    bin = dartTool.createTempSync('generator_step_test_bin_');
    final source = File(p.join(bin.path, 'gen.dart'))
      ..writeAsStringSync(_generator);
    fakegen = p.join(bin.path, 'fakegen');
    final r = Process.runSync('dart', [
      'compile',
      'exe',
      '--packages=$_packageConfig',
      source.path,
      '-o',
      fakegen,
    ]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });
  tearDownAll(() => bin.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.join(root.path, rel)).readAsStringSync();

  List<String> runs() {
    final log = File(p.join(root.path, 'gen.log'));
    return log.existsSync()
        ? log.readAsLinesSync().where((l) => l.isNotEmpty).toList()
        : [];
  }

  setUp(() {
    final dartTool = Directory(p.join(Directory.current.path, '.dart_tool'))
      ..createSync(recursive: true);
    root = dartTool.createTempSync('generator_step_test_');
    write(
      'buildkit_master.yaml',
      'nested_tools:\n  d4rtgen:\n    binary: $fakegen\n'
          '    mode: standalone\n',
    );
    write('.gitignore', 'gen.log\n.dart_tool/\npubspec.lock\n');
    write('alpha/pubspec.yaml', 'name: alpha\nenvironment:\n  sdk: ^3.0.0\n');
    write('alpha/pubspec.lock', _lock('8.0.0'));
    write('alpha/buildkit.yaml', 'd4rtgen:\n  name: alpha\n');
    write('alpha/lib/source.dart', 'const answer = 1;\n');
    for (final args in [
      ['init', '-q', '-b', 'main'],
      ['add', '-A'],
      ['commit', '-q', '-m', 'fixture'],
    ]) {
      final r = Process.runSync(
        'git',
        args,
        workingDirectory: root.path,
        environment: const {
          'GIT_AUTHOR_NAME': 'Test',
          'GIT_AUTHOR_EMAIL': 'test@example.com',
          'GIT_COMMITTER_NAME': 'Test',
          'GIT_COMMITTER_EMAIL': 'test@example.com',
        },
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<String> buildkit(List<String> args) async {
    final env = Map.of(Platform.environment)..remove('TOM_BINARY_PATH');
    final r = await Process.run(
      'dart',
      ['run', _buildkit, '-R', root.path, '-s', root.path, '-r', ...args],
      workingDirectory: root.path,
      environment: env,
      includeParentEnvironment: false,
    );
    final out = '${r.stdout}${r.stderr}';
    expect(r.exitCode, 0, reason: out);
    return out;
  }

  test('BK-GEN-1: :d4rtgen runs the nested generator in the project; a '
      'second run over unchanged inputs skips it [2026-11-30]', () async {
    await buildkit([':d4rtgen']);
    expect(runs(), ['alpha']);
    expect(read('alpha/lib/generated.dart'), '// bridged 8.0.0\n');
    final again = await buildkit([':d4rtgen']);
    expect(runs(), ['alpha'], reason: again);
    expect(again, contains('up to date'));
  });

  test('BK-GEN-2: a dependency upgrade (pubspec.lock) makes the step stale: '
      'the bridges follow without --force [2026-11-30]', () async {
    await buildkit([':d4rtgen']);
    write('alpha/pubspec.lock', _lock('9.0.0'));
    final out = await buildkit([':d4rtgen']);
    expect(runs(), ['alpha', 'alpha'], reason: out);
    expect(read('alpha/lib/generated.dart'), '// bridged 9.0.0\n');
  });

  test('BK-GEN-3: --force runs the generator although the inputs are '
      'unchanged [2026-11-30]', () async {
    await buildkit([':d4rtgen']);
    final out = await buildkit([':d4rtgen', '--force']);
    expect(runs(), ['alpha', 'alpha'], reason: out);
    expect(read('alpha/lib/generated.dart'), '// bridged 8.0.0\n');
  });
}
