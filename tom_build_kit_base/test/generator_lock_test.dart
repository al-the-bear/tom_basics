/// The binaries build moves a consumer's `tom_d4rt_generator` lock to the
/// installed generator before `:d4rtgen` regenerates it (build_tom
/// binstamps2, decision (c)), so the consumer's own freshness test certifies
/// the bridges the build wrote. A consumer whose constraint does not admit
/// the installed generator is reported and not regenerated.
///
/// Test IDs: BK-GLOCK-1..8.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/src/v2/incremental/generator_lock.dart';
import 'package:tom_build_kit_base/src/v2/incremental/generator_steps.dart';

late Directory project;
final pubCalls = <List<String>>[];

String lockWith(String? version) =>
    '''
packages:
  path:
    dependency: transitive
    description:
      name: path
      sha256: "abc"
      url: "https://pub.dev"
    source: hosted
    version: "1.9.1"
${version == null ? '' : '''
  tom_d4rt_generator:
    dependency: "direct dev"
    description:
      name: tom_d4rt_generator
      sha256: "def"
      url: "https://pub.dev"
    source: hosted
    version: "$version"
'''}sdks:
  dart: ">=3.9.0 <4.0.0"
''';

void writeProject({String? locked = '1.72.1', String constraint = '>=1.51.0'}) {
  File(p.join(project.path, 'pubspec.yaml')).writeAsStringSync(
    'name: consumer\n'
    'dev_dependencies:\n'
    '  tom_d4rt_generator: "$constraint"\n',
  );
  File(
    p.join(project.path, 'pubspec.lock'),
  ).writeAsStringSync(lockWith(locked));
}

/// A `pub upgrade` that moves the lock to [to] (null: leaves it).
GeneratorPubRunner fakePub(String? to) => (executable, args, dir) async {
  pubCalls.add([executable, ...args]);
  if (to != null) {
    File(p.join(dir, 'pubspec.lock')).writeAsStringSync(lockWith(to));
  }
  return ProcessResult(0, 0, '', '');
};

class FakeGenerator extends CommandExecutor {
  int runs = 0;
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    runs++;
    return ItemResult.success(path: context.path, name: context.name);
  }
}

CommandContext context({bool flutter = false}) {
  final folder = FsFolder(path: project.path);
  return CommandContext(
    fsFolder: folder,
    natures: [
      if (flutter) FlutterProjectFolder(folder, projectName: 'consumer'),
    ],
    executionRoot: project.path,
  );
}

GeneratorStep step(
  FakeGenerator generator, {
  bool moveLocks = true,
  String? pubTo,
}) => GeneratorStep(
  'd4rtgen',
  generator,
  (_) => true,
  environment: {if (moveLocks) generatorLockEnv: '1'},
  runPub: fakePub(pubTo),
  installedGenerator: () =>
      'D4rt Bridge Generator 1.77.0+42.3c8314cfb (2026-12-10) [Dart 3.13.7]',
);

void main() {
  setUp(() {
    project = Directory.systemTemp.createTempSync('bk_glock_');
    pubCalls.clear();
  });
  tearDown(() => project.deleteSync(recursive: true));

  test('BK-GLOCK-1: the installed version is read off d4rtgen --version '
      '[2026-12-10]', () {
    expect(
      installedGeneratorVersion(
        'D4rt Bridge Generator 1.77.0+42.3c8314cfb (2026-12-10T09:39) '
        '[Dart 3.13.7]',
      ),
      '1.77.0',
    );
    expect(installedGeneratorVersion('?'), isNull);
  });

  test('BK-GLOCK-2: a lock already on the installed generator stays, no pub '
      'run [2026-12-10]', () async {
    writeProject(locked: '1.77.0');
    final move = await moveGeneratorLock(
      projectPath: project.path,
      target: '1.77.0',
      runPub: fakePub('9.9.9'),
    );
    expect(move.outcome, GeneratorLockOutcome.alreadyLocked);
    expect(pubCalls, isEmpty);
  });

  test('BK-GLOCK-3: a lock behind is moved by pub upgrade of the generator '
      'alone, flutter for a Flutter package [2026-12-10]', () async {
    writeProject();
    final move = await moveGeneratorLock(
      projectPath: project.path,
      target: '1.77.0',
      runPub: fakePub('1.77.0'),
    );
    expect(move.outcome, GeneratorLockOutcome.moved);
    expect(move.from, '1.72.1');
    expect(pubCalls, [
      ['dart', 'pub', 'upgrade', 'tom_d4rt_generator'],
    ]);
    expect(lockedPackageVersion(project.path, 'tom_d4rt_generator'), '1.77.0');

    writeProject();
    pubCalls.clear();
    await moveGeneratorLock(
      projectPath: project.path,
      target: '1.77.0',
      flutter: true,
      runPub: fakePub('1.77.0'),
    );
    expect(pubCalls.single.first, 'flutter');
  });

  test('BK-GLOCK-4: a constraint that does not admit the installed generator '
      'is not admitted, with the constraint named [2026-12-10]', () async {
    writeProject(constraint: '<1.73.0');
    final move = await moveGeneratorLock(
      projectPath: project.path,
      target: '1.77.0',
      runPub: fakePub(null),
    );
    expect(move.outcome, GeneratorLockOutcome.notAdmitted);
    expect(move.from, '1.72.1');
    expect(move.constraint, '<1.73.0');
  });

  test('BK-GLOCK-5: a package that does not lock the generator is left as '
      'it is [2026-12-10]', () async {
    writeProject(locked: null);
    final move = await moveGeneratorLock(
      projectPath: project.path,
      target: '1.77.0',
      runPub: fakePub('1.77.0'),
    );
    expect(move.outcome, GeneratorLockOutcome.notLocked);
    expect(pubCalls, isEmpty);
  });

  test('BK-GLOCK-6: the :d4rtgen step moves the lock, then regenerates '
      '[2026-12-10]', () async {
    writeProject();
    final generator = FakeGenerator();
    final result = await step(
      generator,
      pubTo: '1.77.0',
    ).execute(context(), const CliArgs());
    expect(result.success, isTrue);
    expect(result.skipped, isFalse);
    expect(generator.runs, 1);
    expect(lockedPackageVersion(project.path, 'tom_d4rt_generator'), '1.77.0');
  });

  test(
    'BK-GLOCK-7: a consumer whose constraint does not admit the installed '
    'generator is skipped, not regenerated, and says why [2026-12-10]',
    () async {
      writeProject(constraint: '<1.73.0');
      final generator = FakeGenerator();
      final result = await step(generator).execute(context(), const CliArgs());
      expect(result.skipped, isTrue);
      expect(generator.runs, 0);
      expect(result.message, contains('1.77.0'));
      expect(result.message, contains('<1.73.0'));
      expect(result.message, contains('1.72.1'));
    },
  );

  test('BK-GLOCK-8: outside the binaries build (no $generatorLockEnv) and in '
      'a dry run the lock is not touched [2026-12-10]', () async {
    writeProject();
    final generator = FakeGenerator();
    await step(
      generator,
      moveLocks: false,
      pubTo: '1.77.0',
    ).execute(context(), const CliArgs());
    await step(
      generator,
      pubTo: '1.77.0',
    ).execute(context(), const CliArgs(dryRun: true));
    expect(pubCalls, isEmpty);
    expect(generator.runs, 2);
    expect(lockedPackageVersion(project.path, 'tom_d4rt_generator'), '1.72.1');
  });
}
