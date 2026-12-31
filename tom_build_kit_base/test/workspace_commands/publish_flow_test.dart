/// `:publish` end to end on a temporary git package, with a fake pub.dev and
/// a stub for every pub command: the stage (ported from what
/// `stage_for_pub.py` did), the reflection segment check, `--scan`,
/// `--verify`, and the publishing order of the executor (what
/// `publish_staged.sh` did).
///
/// Test IDs: BK-STG-1..6, BK-PUB-23..40.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/dependents.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/pub_dev_api.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/publish_executor.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/reflection_segment.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/scan.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/stage.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/verify.dart';

/// pub.dev as a map of packages; archives as bytes.
class FakePubDev implements PubDevApi {
  final packages = <String, PublishedPackage>{};
  final archives = <String, List<int>>{};
  final dependentsOf = <String, List<String>>{};
  var asked = 0;

  @override
  Future<PublishedPackage?> package(String name) async {
    asked++;
    return packages[name];
  }

  @override
  Future<List<String>> dependents(String name) async =>
      dependentsOf[name] ?? const [];

  @override
  Future<List<int>?> archive(String name, String version) async =>
      archives['$name-$version'];
}

const dryRunClean = 'Package has 0 warnings.\n';

void main() {
  late Directory tmp;
  late String ws;

  Future<void> git(List<String> args, String cwd) async {
    final r = await Process.run('git', [
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      '-c',
      'commit.gpgsign=false',
      ...args,
    ], workingDirectory: cwd);
    if (r.exitCode != 0) fail('git $args: ${r.stderr}');
  }

  void write(String rel, String text) => File(p.join(ws, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('bk_pub_flow_');
    ws = p.join(tmp.resolveSymbolicLinksSync(), 'ws');
    write('buildkit_master.yaml', '');
    write('lib_a/pubspec.yaml', 'name: lib_a\nversion: 2.3.4\n');
    write('pkg/pubspec.yaml', '''
# The package under test.
name: pkg
version: 1.2.0
publish_to: none
repository: https://example.com/pkg
dependencies:
  # Taken by path in the workspace.
  lib_a:
    path: ../lib_a
  yaml: ^3.1.0
dev_dependencies:
  test: ^1.25.0
dependency_overrides:
  yaml: ^3.1.2
''');
    write('pkg/lib/pkg.dart', 'library;\n');
    write('pkg/test/pkg_test.dart', "import 'package:test/test.dart';\n");
    write('pkg/pubspec.lock', 'packages: {}\n');
    write('pkg/pubspec_overrides.yaml', 'dependency_overrides: {}\n');
    write('pkg/testlog/last.json', '{}\n');
    write('pkg/bin/run.sh', '#!/bin/sh\n');
    await git(['init', '-q'], ws);
    await Process.run('chmod', ['755', p.join(ws, 'pkg', 'bin', 'run.sh')]);
    await git(['add', '.'], ws);
    await git(['commit', '-qm', 'init'], ws);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String stage() => p.join(tmp.path, 'stage');

  group('the stage', () {
    test('BK-STG-1: the committed files, path dependencies as versions, the '
        'layout and comments kept [2026-12-27]', () async {
      await stagePackage(p.join(ws, 'pkg'), stage());
      final spec = File(p.join(stage(), 'pubspec.yaml')).readAsStringSync();
      expect(spec, startsWith('# Staged for pub.dev from the workspace'));
      expect(spec, contains('# Taken by path in the workspace.'));
      expect(spec, contains('lib_a: ^2.3.4'));
      expect(spec, isNot(contains('publish_to')));
      expect(spec, isNot(contains('dependency_overrides')));
      expect(spec, contains('test: ^1.25.0'));
      expect(File(p.join(stage(), 'lib', 'pkg.dart')).existsSync(), isTrue);
      expect(Directory(p.join(stage(), '.git')).existsSync(), isTrue);
    });

    test('BK-STG-2: the lock, the overrides file and testlog/ stay behind; '
        'an executable stays executable [2026-12-27]', () async {
      await stagePackage(p.join(ws, 'pkg'), stage());
      for (final f in [
        'pubspec.lock',
        'pubspec_overrides.yaml',
        'testlog/last.json',
      ]) {
        expect(File(p.join(stage(), f)).existsSync(), isFalse, reason: f);
      }
      final mode = (await Process.run('stat', [
        '-f',
        '%Lp',
        p.join(stage(), 'bin', 'run.sh'),
      ])).stdout;
      if (Platform.isMacOS) expect('$mode'.trim(), '755');
    }, testOn: '!windows');

    test(
      'BK-STG-3: what is not committed is not staged [2026-12-27]',
      () async {
        write('pkg/lib/pkg.dart', 'library; // changed\n');
        write('pkg/lib/new.dart', 'library;\n');
        await stagePackage(p.join(ws, 'pkg'), stage());
        expect(
          File(p.join(stage(), 'lib', 'pkg.dart')).readAsStringSync(),
          'library;\n',
        );
        expect(File(p.join(stage(), 'lib', 'new.dart')).existsSync(), isFalse);
      },
    );

    test('BK-STG-4: a path dev dependency leaves out with test/; a test '
        'importing an unlisted package keeps test/ out too [2026-12-27]', () async {
      expect(
        stagedPubspec(
          'name: x\nversion: 1.0.0\ndev_dependencies:\n  t:\n    path: ../t\n',
          versionOfPath: (_) => '1.0.0',
        ),
        isNot(contains('dev_dependencies')),
      );
      write(
        'pkg/pubspec.yaml',
        File(p.join(ws, 'pkg', 'pubspec.yaml'))
            .readAsStringSync()
            .replaceFirst('test: ^1.25.0', 'test:\n    path: ../t'),
      );
      await git(['commit', '-qam', 'path dev dep'], ws);
      await stagePackage(p.join(ws, 'pkg'), stage());
      expect(Directory(p.join(stage(), 'test')).existsSync(), isFalse);

      write('pkg/pubspec.yaml', 'name: pkg\nversion: 1.2.0\n');
      write('pkg/test/pkg_test.dart', "import 'package:other/x.dart';\n");
      await git(['commit', '-qam', 'unlisted import'], ws);
      await stagePackage(p.join(ws, 'pkg'), stage());
      expect(Directory(p.join(stage(), 'test')).existsSync(), isFalse);
    });

    test(
      'BK-STG-7: only a test\'s directives count; an import line inside a '
      'string further down (a script the test runs) keeps test/ in',
      () async {
        write('pkg/test/pkg_test.dart', '''
// A test running a script in an interpreter.
library;

import 'package:test/test.dart';

const script = \'\'\'
import 'package:virtual/checks_api.dart';
void main() {}
\'\'\';

void main() => test('runs', () => expect(script, isNotEmpty));
''');
        await git(['commit', '-qam', 'a script string'], ws);
        await stagePackage(p.join(ws, 'pkg'), stage());
        expect(
          File(p.join(stage(), 'test', 'pkg_test.dart')).existsSync(),
          isTrue,
        );
      },
    );

    test('BK-STG-5: a CHANGELOG over the limit keeps its newest sections and '
        'says where the rest is [2026-12-27]', () {
      final big = StringBuffer('# Changelog\n\n');
      for (var i = 300; i > 0; i--) {
        big.write('## 1.0.$i\n\n${'- an entry\n' * 100}\n');
      }
      final cut = cutChangelog(
        '$big',
        version: '1.0.300',
        link: 'https://example.com/CHANGELOG.md',
      );
      expect(cut.length, lessThanOrEqualTo(changelogBudget + 400));
      expect(cut, startsWith('# Changelog\n\n## 1.0.300'));
      expect(cut, contains('## Earlier entries'));
      expect(cut, contains('(https://example.com/CHANGELOG.md)'));
      expect(cut, isNot(contains('## 1.0.1\n')));
      final stub = cutChangelog('$big', version: '9.9.9');
      expect(stub, startsWith('# Changelog\n\n## 9.9.9\n\nThis release'));
    });

    test('BK-STG-6: a path dependency without a pubspec is refused '
        '[2026-12-27]', () {
      expect(
        () => stagedPubspec(
          'name: x\ndependencies:\n  y:\n    path: ../y\n',
          versionOfPath: (path) => throw StageException('no $path'),
        ),
        throwsA(isA<StageException>()),
      );
    });
  });

  group('the reflection segment', () {
    Future<(int, String)> Function(List<String>, String) runner(
      int code,
      String out, {
      bool committed = true,
    }) => (cmd, cwd) async {
      if (cmd.first == 'git') {
        if (cmd[1] == 'ls-files') return (committed ? 0 : 1, '');
        return (0, '');
      }
      return (code, out);
    };

    const env = {'TOM_REFLECTION_GENERATOR': '/bin/gen'};

    test('BK-PUB-23: a package without a segment passes untouched '
        '[2026-12-27]', () async {
      expect(
        await checkReflectionSegment(
          p.join(ws, 'pkg'),
          environment: env,
          runner: (c, w) => fail('no command runs: $c'),
        ),
        isNull,
      );
    });

    test('BK-PUB-24: an opted-in package: stale or missing, an undeclared '
        'import, not committed are refused; current and committed passes '
        '[2026-12-27]', () async {
      write(
        'pkg/buildkit.yaml',
        'tom_reflection_generator:\n  reflection_segment: true\n',
      );
      final dir = p.join(ws, 'pkg');
      expect(
        await checkReflectionSegment(
          dir,
          environment: env,
          runner: runner(1, 'stale'),
        ),
        allOf(contains('stale or missing'), contains('--segment-only')),
      );
      expect(
        await checkReflectionSegment(
          dir,
          environment: env,
          runner: runner(
            0,
            'WARNING: the reflection segment of pkg imports tom_reflection, '
            'which is not among the dependencies of pkg',
          ),
        ),
        contains('does not declare'),
      );
      expect(
        await checkReflectionSegment(
          dir,
          environment: env,
          runner: runner(0, '', committed: false),
        ),
        contains('not committed'),
      );
      expect(
        await checkReflectionSegment(
          dir,
          environment: env,
          runner: runner(0, ''),
        ),
        isNull,
      );
      expect(segmentGenerator(const {'PATH': ''}), isNull);
      // A Dart file runs as `dart <file>`, never `dart run <file>` (an `@`
      // in its path would be read as `package@version`).
      expect(segmentGenerator(const {'TOM_REFLECTION_GENERATOR': 'g.dart'}), [
        'dart',
        'g.dart',
      ]);
    });
  });

  Future<List<int>> archiveOf(Map<String, String> files) async {
    final dir = Directory(p.join(tmp.path, 'arch_${files.length}'))
      ..createSync();
    files.forEach(
      (f, t) => File(p.join(dir.path, f))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(t),
    );
    final out = p.join(tmp.path, 'a_${files.length}.tar.gz');
    await Process.run('tar', ['-czf', out, '-C', dir.path, '.']);
    return File(out).readAsBytesSync();
  }

  group('--scan', () {
    test('BK-PUB-25: NOT-ON-PUB, AHEAD, SAME, DRIFT and INTERNAL '
        '[2026-12-27]', () async {
      final api = FakePubDev();
      final dir = p.join(ws, 'lib_a');
      write('lib_a/lib/a.dart', 'library;\n');
      final scratch = p.join(tmp.path, 'scan');
      expect(
        (await scanPackage(dir, api, scratch: scratch)).state,
        'NOT-ON-PUB',
      );
      api.packages['lib_a'] = const PublishedPackage('lib_a', [
        PublishedVersion(version: '2.3.3'),
      ], latest: PublishedVersion(version: '2.3.3'));
      final ahead = await scanPackage(dir, api, scratch: scratch);
      expect([ahead.state, ahead.detail], ['AHEAD', 'pub.dev 2.3.3']);
      api.packages['lib_a'] = const PublishedPackage('lib_a', [
        PublishedVersion(version: '2.3.4'),
      ]);
      api.archives['lib_a-2.3.4'] = await archiveOf({
        'pubspec.yaml': 'name: lib_a\nversion: 2.3.4\n',
        'lib/a.dart': 'library;\n',
        'lib/a.g.dart': 'generated\n',
      });
      expect((await scanPackage(dir, api, scratch: scratch)).state, 'SAME');
      write('lib_a/lib/a.dart', 'library; // changed\n');
      final drift = await scanPackage(dir, api, scratch: scratch);
      expect(drift.state, 'DRIFT');
      expect(drift.detail, contains('lib/a.dart'));
      expect(
        (await scanPackage(p.join(ws, 'pkg'), api, scratch: scratch)).state,
        'INTERNAL',
      );
    });
  });

  group('--verify', () {
    late FakePubDev api;
    final ran = <String>[];
    Future<(int, String)> runner(List<String> cmd, String cwd) async {
      ran.add('${cmd.join(' ')} @ ${p.basename(cwd)}');
      return (cmd.contains('test') && cwd.contains('fail') ? 1 : 0, 'out');
    }

    setUp(() async {
      ran.clear();
      api = FakePubDev();
      write('lib_a/lib/a.dart', 'library;\n');
      write('lib_a/test/a_test.dart', '');
      api.packages['lib_a'] = const PublishedPackage('lib_a', [
        PublishedVersion(version: '2.3.4'),
      ]);
    });

    test('BK-PUB-26: a package that is not what is published is refused; '
        '--allow-drift runs it [2026-12-27]', () async {
      api.archives['lib_a-2.3.4'] = await archiveOf({
        'pubspec.yaml': 'name: lib_a\nversion: 2.3.4\n',
        'lib/a.dart': 'library; // older\n',
        'test/a_test.dart': '',
      });
      final v = PublishedTestsVerifier(
        api: api,
        work: p.join(tmp.path, 'v'),
        runner: runner,
      );
      final refused = await v.verify(p.join(ws, 'lib_a'));
      expect(refused.status, 'REFUSED');
      expect(refused.text, contains('DRIFT'));
      final allowed = await PublishedTestsVerifier(
        api: api,
        work: p.join(tmp.path, 'v'),
        runner: runner,
        allowDrift: true,
      ).verify(p.join(ws, 'lib_a'));
      expect(allowed.status, 'PASS');
      expect(ran, ['dart pub get @ lib_a', 'dart test @ lib_a']);
    });

    test(
      'BK-PUB-27: an archive without test/ fails when the package ships '
      'tests, is NONE by design; not on pub.dev is a skip [2026-12-27]',
      () async {
        api.archives['lib_a-2.3.4'] = await archiveOf({
          'pubspec.yaml': 'name: lib_a\nversion: 2.3.4\n',
          'lib/a.dart': 'library;\n',
        });
        final v = PublishedTestsVerifier(
          api: api,
          work: p.join(tmp.path, 'v'),
          runner: runner,
          allowDrift: true,
        );
        expect((await v.verify(p.join(ws, 'lib_a'))).status, 'FAIL');
        write('lib_a/.pubignore', 'test/\n');
        expect((await v.verify(p.join(ws, 'lib_a'))).status, 'NONE');
        api.archives.clear();
        expect((await v.verify(p.join(ws, 'lib_a'))).status, 'SKIP');
        expect(noTestsByDesign(p.join(ws, 'pkg')), isNull);
        expect(noTestsByDesign(p.join(ws, 'lib_a')), contains('.pubignore'));
      },
    );

    test('BK-PUB-28: --preflight runs the local tests; a failing suite '
        'fails [2026-12-27]', () async {
      final v = PublishedTestsVerifier(
        api: api,
        work: p.join(tmp.path, 'v'),
        runner: runner,
      );
      expect((await v.preflight(p.join(ws, 'lib_a'))).status, 'PASS');
      write('fail_pkg/pubspec.yaml', 'name: fail_pkg\n');
      write('fail_pkg/test/x_test.dart', '');
      final failed = await v.preflight(p.join(ws, 'fail_pkg'));
      expect(failed.status, 'FAIL');
      expect(failed.text, contains('do not publish'));
    });
  });

  group('the publishing order', () {
    late FakePubDev api;
    late List<String> ran;
    late List<Duration> slept;
    late StringBuffer out;
    late PublishExecutor executor;

    /// The consumers moves step 7 asked for, as `<package dir> <name>
    /// <version>`, and what the move answers.
    late List<String> moves;
    var moveCode = 0;
    Future<int> move(
      String dir,
      String name,
      String version,
      StringSink sink, {
      bool raise = true,
    }) async {
      moves.add('${p.basename(dir)} $name $version');
      sink
        ..writeln('$name: target $version (--target-version)')
        ..writeln('    upgraded app: 1.0.0 -> $version')
        ..writeln('LOCK .\tapp/pubspec.lock')
        ..write('summary: 1 upgraded');
      return moveCode;
    }

    var publishAnswer = 'Successfully uploaded';
    var dryRunAnswer = dryRunClean;

    Future<(int, String)> runner(List<String> cmd, String cwd) async {
      ran.add('${cmd.join(' ')} @ ${p.basename(cwd)}');
      if (cmd.contains('--dry-run')) return (0, dryRunAnswer);
      if (cmd.contains('--force')) {
        final answer = publishAnswer;
        // A rate limit answers once, then the upload goes through.
        if (answer.contains('rate limit')) {
          publishAnswer = 'Successfully uploaded';
        }
        if (answer.contains('Successfully')) {
          final pkg = api.packages['lib_a'];
          api.packages['lib_a'] = PublishedPackage('lib_a', [
            ...?pkg?.versions,
            const PublishedVersion(version: '2.3.4'),
          ]);
        }
        return (answer.contains('Successfully') ? 0 : 1, answer);
      }
      return (0, '');
    }

    setUp(() async {
      ran = [];
      slept = [];
      moves = [];
      moveCode = 0;
      out = StringBuffer();
      publishAnswer = 'Successfully uploaded';
      dryRunAnswer = dryRunClean;
      api = FakePubDev();
      write('lib_a/lib/a.dart', 'library;\n');
      await git(['add', '.'], ws);
      await git(['commit', '-qm', 'lib'], ws);
      executor = PublishExecutor(
        out: out,
        api: api,
        runner: runner,
        sleep: (d) async => slept.add(d),
        clock: () => DateTime.utc(2026, 12, 27, 12),
        segmentCheck: (_) async => null,
        dependentsCheck: (stage, name) async =>
            const DependentsReport(0, ['OK: 3']),
        consumersMove: move,
      );
    });

    Future<ItemResult> publish(String rel, {bool dryRun = false}) =>
        executor.execute(
          CommandContext(
            fsFolder: FsFolder(path: p.join(ws, rel)),
            natures: const [],
            executionRoot: ws,
          ),
          CliArgs(dryRun: dryRun),
        );

    test('BK-PUB-29: a dry run stages, checks the dry run and the dependents, '
        'and uploads nothing [2026-12-27]', () async {
      final r = await publish('lib_a', dryRun: true);
      expect(r.success, isTrue);
      expect(ran, ['dart pub publish --dry-run @ lib_a']);
      expect('$out', contains('DRY RUN CLEAN, NO DEPENDENT BREAKS'));
      expect(
        File(p.join(ws, 'ztmp', 'publish_stage', 'lib_a', 'pubspec.yaml'))
            .existsSync(),
        isTrue,
      );
    });

    test('BK-PUB-30: a publish uploads and waits until pub.dev lists the '
        'version [2026-12-27]', () async {
      final r = await publish('lib_a');
      expect(r.success, isTrue, reason: '$out');
      expect(ran, [
        'dart pub publish --dry-run @ lib_a',
        'dart pub publish --force @ lib_a',
      ]);
      expect('$out', contains('lib_a 2.3.4 PUBLISHED (12:00)'));
    });

    test('BK-PUB-31: a version already on pub.dev is passed before anything '
        'is staged [2026-12-27]', () async {
      api.packages['lib_a'] = const PublishedPackage('lib_a', [
        PublishedVersion(version: '2.3.4'),
      ]);
      final r = await publish('lib_a');
      expect(r.success, isTrue);
      expect(ran, isEmpty);
      expect('$out', contains('ALREADY ON PUB.DEV'));
    });

    test('BK-PUB-32: twelve versions in the last day: the wait is computed '
        'and waited out before staging [2026-12-27]', () async {
      final now = DateTime.utc(2026, 12, 27, 12);
      api.packages['lib_a'] = PublishedPackage('lib_a', [
        for (var i = 0; i < 12; i++)
          PublishedVersion(
            version: '2.3.${i - 20}'.replaceAll('-', ''),
            published: now.subtract(Duration(hours: 22 - i)),
          ),
      ]);
      await publish('lib_a');
      expect(slept.first, const Duration(hours: 2, minutes: 1));
      expect('$out', contains('takes no new version before 14:01'));
    });

    test('BK-PUB-33: a dry run that is not clean refuses the package, and '
        'nothing after it is published [2026-12-27]', () async {
      dryRunAnswer = '''Package validation found the following potential issue:
* Your CHANGELOG.md doesn't mention version 2.3.4.

Package has 1 warning.
''';
      final first = await publish('lib_a');
      expect(first.success, isFalse);
      expect('$out', contains('DRY-RUN NOT CLEAN'));
      final second = await publish('lib_a');
      expect(second.success, isFalse);
      expect(second.error, contains('lib_a failed before it'));
    });

    test('BK-PUB-34: a breaking dependents check refuses the release '
        '[2026-12-27]', () async {
      executor = PublishExecutor(
        out: out,
        api: api,
        runner: runner,
        sleep: (d) async {},
        segmentCheck: (_) async => null,
        dependentsCheck: (stage, name) async =>
            const DependentsReport(1, ['BREAKS consumer 1.0.0']),
      );
      final r = await publish('lib_a');
      expect(r.success, isFalse);
      expect('$out', contains('breaks published dependents'));
      expect(ran.where((c) => c.contains('--force')), isEmpty);
    });

    test('BK-PUB-35: an upload refused for the rate limit is tried again '
        'after the wait [2026-12-27]', () async {
      publishAnswer = 'Error: rate limit exceeded';
      final r = await publish('lib_a');
      expect(r.success, isTrue, reason: '$out');
      expect(slept, contains(rateLimitFallbackForTest));
      expect(ran.where((c) => c.contains('--force')).length, 2);
    });

    test('BK-PUB-37: after the upload and the API listing it, step 7 moves '
        'the consumers of the package at its version; its lines indented, '
        'the LOCK lines with them [2026-12-29]', () async {
      final r = await publish('lib_a');
      expect(r.success, isTrue, reason: '$out');
      expect(moves, ['lib_a lib_a 2.3.4']);
      final text = '$out';
      expect(
        text,
        contains(
          "   moving the consumers' locks: :locks --consumers-of lib_a "
          '--target-version 2.3.4',
        ),
      );
      expect(text, contains('\n   LOCK .\tapp/pubspec.lock\n'));
      expect(text, contains('\n       upgraded app: 1.0.0 -> 2.3.4\n'));
      expect(text, contains('\n   summary: 1 upgraded\n'));
      expect(
        text.indexOf('PUBLISHED'),
        lessThan(text.indexOf('moving the consumers')),
      );
    });

    test('BK-PUB-38: no consumers move on --dry-run, for a version already on '
        'pub.dev, or for a package refused before its upload; an upload '
        'answered "already exists" moves them [2026-12-29]', () async {
      await publish('lib_a', dryRun: true);
      expect(moves, isEmpty);
      dryRunAnswer = 'Package has 1 warning.\n* a warning\n';
      await publish('lib_a');
      expect(moves, isEmpty);
      executor = PublishExecutor(
        out: out,
        api: api,
        runner: runner,
        sleep: (d) async {},
        segmentCheck: (_) async => null,
        dependentsCheck: (stage, name) async =>
            const DependentsReport(0, ['OK: 3']),
        consumersMove: move,
      );
      dryRunAnswer = dryRunClean;
      publishAnswer = 'Version 2.3.4 of package lib_a already exists.';
      api.packages['lib_a'] = const PublishedPackage('lib_a', [
        PublishedVersion(version: '2.3.4'),
      ]);
      // The API already lists it: passed at step 1, nothing moves.
      expect((await publish('lib_a')).message, 'already published');
      expect(moves, isEmpty);
      api.packages.clear();
      var asked = 0;
      executor = PublishExecutor(
        out: out,
        api: _ListsAfter(api, () => ++asked > 1),
        runner: runner,
        sleep: (d) async {},
        segmentCheck: (_) async => null,
        dependentsCheck: (stage, name) async =>
            const DependentsReport(0, ['OK: 3']),
        consumersMove: move,
      );
      final r = await publish('lib_a');
      expect(r.success, isTrue, reason: '$out');
      expect('$out', contains('ALREADY ON PUB.DEV (the upload answered so)'));
      expect(moves, ['lib_a lib_a 2.3.4']);
    });

    test('BK-PUB-39: a held or failed consumer fails the package (the run '
        'exits 1) after the release is out, and the next package is still '
        'published [2026-12-29]', () async {
      write('lib_b/pubspec.yaml', 'name: lib_b\nversion: 1.0.0\n');
      write('lib_b/lib/b.dart', 'library;\n');
      await git(['add', '.'], ws);
      await git(['commit', '-qm', 'lib_b'], ws);
      moveCode = 1;
      final first = await publish('lib_a');
      expect(first.success, isFalse);
      expect(first.error, contains('published; consumers held or failed'));
      expect(
        '$out',
        contains(
          '== lib_a 2.3.4: consumers held or failed (above) - file them in '
          'their quests',
        ),
      );
      expect('$out', contains('lib_a 2.3.4 PUBLISHED'));
      moveCode = 0;
      final second = await publish('lib_b');
      expect(second.success, isTrue, reason: '$out');
      expect(ran, contains('dart pub publish --force @ lib_b'));
      expect(moves, ['lib_a lib_a 2.3.4', 'lib_b lib_b 1.0.0']);
    });

    test('BK-PUB-40: the default move needs a Tom root above the package: '
        'without one nothing moves, exit 2, and the package says so '
        '[2026-12-29]', () async {
      final sink = StringBuffer();
      expect(
        await moveConsumersOfRelease(
          p.join(ws, 'lib_a'),
          'lib_a',
          '2.3.4',
          sink,
        ),
        2,
      );
      expect('$sink', contains('no Tom root (.tom/tom_root.yaml) above'));
      moveCode = 2;
      final r = await publish('lib_a');
      expect(r.success, isFalse);
      expect(
        '$out',
        contains("lib_a 2.3.4: the consumers' locks were not moved"),
      );
    });

    test('BK-PUB-36: an internal package is left out; an uncommitted version '
        'bump is refused [2026-12-27]', () async {
      expect((await publish('pkg')).message, 'internal');
      write('lib_a/pubspec.yaml', 'name: lib_a\nversion: 2.4.0\n');
      final r = await publish('lib_a');
      expect(r.success, isFalse);
      expect('$out', contains('the working tree says 2.4.0, HEAD 2.3.4'));
    });
  });
}

/// [inner], answering no package until [listed] says so (an API that
/// lists a version only after the upload).
class _ListsAfter implements PubDevApi {
  _ListsAfter(this.inner, this.listed);

  final FakePubDev inner;
  final bool Function() listed;

  @override
  Future<PublishedPackage?> package(String name) async => listed()
      ? const PublishedPackage('lib_a', [PublishedVersion(version: '2.3.4')])
      : null;

  @override
  Future<List<String>> dependents(String name) => inner.dependents(name);

  @override
  Future<List<int>?> archive(String name, String version) =>
      inner.archive(name, version);
}

/// The retry after a refused upload when the version limit is not reached.
const rateLimitFallbackForTest = Duration(minutes: 5);
