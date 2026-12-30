/// A generator step that fails leaves nothing behind (build_tom
/// 02_wst15): on legiondary01 d4rtgen's verification rejected the bridges it
/// wrote for tom_d4rt_flutter, and the binaries build committed them all the
/// same. The step now puts back every file of the project it changed, so the
/// build's commit of what changed during the run finds nothing of it.
///
/// Test IDs: BK-GROLL-1..4.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/src/v2/binaries/binaries_build.dart'
    show binChangedPaths;
import 'package:tom_build_kit_base/src/v2/incremental/generator_lock.dart';
import 'package:tom_build_kit_base/src/v2/incremental/generator_steps.dart';
import 'package:tom_build_kit_base/src/v2/incremental/step_rollback.dart';

late Directory repo;
late String project;

void git(List<String> args) {
  final r = Process.runSync('git', args, workingDirectory: repo.path);
  if (r.exitCode != 0) fail('git ${args.join(' ')}: ${r.stderr}');
}

File file(String rel) => File(p.join(project, rel));

/// A generator that writes like d4rtgen does before its verification:
/// changes a committed bridge, adds a new one, writes over a file that was
/// changed before the run and moves the lock; then answers [succeed].
class WritingGenerator extends CommandExecutor {
  WritingGenerator({required this.succeed, this.throws = false});
  final bool succeed;
  final bool throws;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    file('lib/src/bridges/a.b.dart').writeAsStringSync('// rejected a\n');
    file('lib/src/bridges/new.b.dart')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('// rejected new\n');
    file('lib/src/bridges/held.b.dart').writeAsStringSync('// rejected held\n');
    file('pubspec.lock').writeAsStringSync('moved: true\n');
    if (throws) throw StateError('generator crashed');
    return succeed
        ? ItemResult.success(path: context.path, name: context.name)
        : ItemResult.failure(
            path: context.path,
            name: context.name,
            error: 'VERIFY FAILED: 5683 analyzer errors',
          );
  }
}

GeneratorStep step(CommandExecutor generator) =>
    GeneratorStep('d4rtgen', generator, (_) => true, environment: const {});

CommandContext context() {
  final folder = FsFolder(path: project);
  return CommandContext(fsFolder: folder, natures: [], executionRoot: project);
}

final args = CliArgs();

void main() {
  setUp(() {
    repo = Directory(
      Directory.systemTemp
          .createTempSync('bk_groll_')
          .resolveSymbolicLinksSync(),
    );
    project = p.join(repo.path, 'pkg');
    git(['init', '-q']);
    git(['config', 'user.email', 't@example.com']);
    git(['config', 'user.name', 't']);
    file('pubspec.yaml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: pkg\n');
    file('pubspec.lock').writeAsStringSync('moved: false\n');
    file('lib/src/bridges/a.b.dart')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('// good a\n');
    file(
      'lib/src/bridges/held.b.dart',
    ).writeAsStringSync('// committed held\n');
    git(['add', '-A']);
    git(['commit', '-q', '-m', 'base']);
    // A file somebody changed before the run.
    file('lib/src/bridges/held.b.dart').writeAsStringSync('// work in hand\n');
  });
  tearDown(() => repo.deleteSync(recursive: true));

  test(
    'BK-GROLL-1: a failed generator step puts back every file it changed: '
    'the committed bridge and the lock to HEAD, the new bridge deleted, a '
    'file changed before the run to its earlier content [2026-12-24]',
    () async {
      final before = binChangedPaths(repo.path);
      final result = await step(
        WritingGenerator(succeed: false),
      ).execute(context(), args);
      expect(result.success, isFalse);
      expect(result.error, contains('VERIFY FAILED'));
      expect(result.error, contains('restored 4 file(s)'));
      expect(
        file('lib/src/bridges/a.b.dart').readAsStringSync(),
        '// good a\n',
      );
      expect(file('lib/src/bridges/new.b.dart').existsSync(), isFalse);
      expect(
        file('lib/src/bridges/held.b.dart').readAsStringSync(),
        '// work in hand\n',
      );
      expect(file('pubspec.lock').readAsStringSync(), 'moved: false\n');
      // What the binaries build would commit: the paths changed during the
      // run. There are none.
      expect(binChangedPaths(repo.path), before);
    },
  );

  test('BK-GROLL-2: a generator that throws is put back too, and the error '
      'goes on [2026-12-24]', () async {
    await expectLater(
      step(
        WritingGenerator(succeed: false, throws: true),
      ).execute(context(), args),
      throwsStateError,
    );
    expect(file('lib/src/bridges/a.b.dart').readAsStringSync(), '// good a\n');
    expect(file('lib/src/bridges/new.b.dart').existsSync(), isFalse);
    expect(file('pubspec.lock').readAsStringSync(), 'moved: false\n');
  });

  test(
    'BK-GROLL-3: a successful step keeps what it wrote [2026-12-24]',
    () async {
      final result = await step(
        WritingGenerator(succeed: true),
      ).execute(context(), args);
      expect(result.success, isTrue);
      expect(
        file('lib/src/bridges/a.b.dart').readAsStringSync(),
        '// rejected a\n',
      );
      expect(file('lib/src/bridges/new.b.dart').existsSync(), isTrue);
      expect(
        binChangedPaths(repo.path),
        contains('pkg/lib/src/bridges/new.b.dart'),
      );
    },
  );

  test('BK-GROLL-4: the snapshot lists only the project\'s changes; outside '
      'git there is none to take [2026-12-24]', () {
    File(p.join(repo.path, 'other.txt')).writeAsStringSync('x\n');
    expect(changedPaths(repo.path, project), {
      'pkg/lib/src/bridges/held.b.dart',
    });
    final outside = Directory.systemTemp.createTempSync('bk_groll_nogit_');
    addTearDown(() => outside.deleteSync(recursive: true));
    expect(StepSnapshot.take(outside.path), isNull);
    expect(generatorLockEnv, isNotEmpty);
  });
}
