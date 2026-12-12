import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_test_support/tom_test_support.dart';

void main() {
  group('TomBrowserSuite', () {
    late Directory package;

    setUp(() {
      package = Directory.systemTemp.createTempSync('browser_suite_');
    });
    tearDown(() => package.deleteSync(recursive: true));

    /// A fake SDK whose `bin/flutter` exists.
    String fakeFlutterRoot() {
      final root = Directory('${package.path}/sdk/bin')
        ..createSync(recursive: true);
      File(
        '${root.path}/${Platform.isWindows ? 'flutter.bat' : 'flutter'}',
      ).writeAsStringSync('');
      return '${package.path}/sdk';
    }

    test('BS-1: the skip variable wins and names itself', () {
      final suite = TomBrowserSuite(
        workingDirectory: package.path,
        environment: {'TOM_SKIP_BROWSER_TESTS': '1'},
      );
      expect(suite.skipReason, contains('TOM_SKIP_BROWSER_TESTS=1'));
    });

    test('BS-2: no FLUTTER_ROOT is a skip that says so', () {
      final suite = TomBrowserSuite(
        workingDirectory: package.path,
        environment: const {},
      );
      expect(suite.skipReason, contains('FLUTTER_ROOT'));
      expect(suite.skipReason, contains('unset'));
      expect(suite.run, throwsStateError);
    });

    test('BS-3: a package without the directory is a skip naming it', () {
      final suite = TomBrowserSuite(
        workingDirectory: package.path,
        environment: {'FLUTTER_ROOT': fakeFlutterRoot()},
      );
      expect(suite.skipReason, contains('test/browser'));
    });

    test('BS-4: an SDK and the directory run', () {
      Directory('${package.path}/test/browser').createSync(recursive: true);
      final suite = TomBrowserSuite(
        workingDirectory: package.path,
        environment: {'FLUTTER_ROOT': fakeFlutterRoot()},
      );
      expect(suite.skipReason, isNull);
      expect(suite.flutterExecutable, startsWith('${package.path}/sdk/bin/'));
    });

    test('BS-5: a failing exit is a failure carrying the output', () {
      final failure = TomBrowserSuite.failureOf(
        ProcessResult(1, 1, 'some test failed', 'boom'),
      );
      expect(failure, contains('exit 1'));
      expect(failure, contains('some test failed'));
      expect(failure, contains('boom'));
    });

    test(
      'BS-6: exit 0 without a passing summary is a failure (vacuous run)',
      () {
        expect(
          TomBrowserSuite.failureOf(ProcessResult(1, 0, 'No tests ran.', '')),
          contains('fully-skipped'),
        );
      },
    );

    test('BS-7: exit 0 with a passing summary is no failure', () {
      expect(
        TomBrowserSuite.failureOf(
          ProcessResult(1, 0, '00:03 +4: All tests passed!', ''),
        ),
        isNull,
      );
    });

    test(
      'BS-8: defines reach the page as --dart-define, before the directory',
      () async {
        Directory(
          '${package.path}/test/browser_live',
        ).createSync(recursive: true);
        final root = fakeFlutterRoot();
        final flutter = File('$root/bin/flutter')
          ..writeAsStringSync('#!/bin/sh\necho "\$@"\n');
        await Process.run('chmod', ['+x', flutter.path]);
        final suite = TomBrowserSuite(
          directory: 'test/browser_live',
          workingDirectory: package.path,
          environment: {'FLUTTER_ROOT': root},
        );
        final result = await suite.run(
          defines: {'SERVER_URL': 'http://127.0.0.1:3000', 'TOKEN': 't'},
        );
        expect(
          '${result.stdout}'.trim(),
          'test --platform chrome --dart-define=SERVER_URL=http://127.0.0.1:3000 '
          '--dart-define=TOKEN=t test/browser_live',
        );
      },
      testOn: '!windows',
    );

    /// A fake `flutter` running [script] (POSIX sh), in a package with the
    /// browser directory.
    TomBrowserSuite scripted(
      String script, {
      Duration timeout = const Duration(minutes: 1),
      void Function(String line)? onOutput,
    }) {
      Directory('${package.path}/test/browser').createSync(recursive: true);
      final root = fakeFlutterRoot();
      final flutter = File('$root/bin/flutter')
        ..writeAsStringSync('#!/bin/sh\n$script\n');
      Process.runSync('chmod', ['+x', flutter.path]);
      return TomBrowserSuite(
        workingDirectory: package.path,
        environment: {'FLUTTER_ROOT': root},
        timeout: timeout,
        outputGrace: const Duration(seconds: 1),
        onOutput: onOutput,
      );
    }

    test(
      'BS-9: a run past its timeout has its process tree killed and fails '
      'quoting the last output [2026-12-12]',
      () async {
        final lines = <String>[];
        final suite = scripted(
          'sleep 600 &\necho "child \$!"\necho "compiling the suite"\nwait',
          timeout: const Duration(seconds: 2),
          onOutput: lines.add,
        );
        final result = await suite.run();
        expect(result.exitCode, TomBrowserSuite.timedOutExitCode);
        expect(lines, contains('compiling the suite'));
        final failure = TomBrowserSuite.failureOf(result);
        expect(failure, contains('did not finish'));
        expect(failure, contains('compiling the suite'));
        final child = int.parse(
          lines.firstWhere((l) => l.startsWith('child ')).substring(6),
        );
        expect(aliveAmong([child]), isEmpty);
      },
      testOn: '!windows',
    );

    test(
      'BS-10: a process that inherited the output and outlives the child '
      'does not hold the run [2026-12-12]',
      () async {
        final suite = scripted(
          'sleep 600 &\necho "child \$!"\necho "00:01 +1: All tests passed!"',
        );
        final watch = Stopwatch()..start();
        final result = await suite.run();
        expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
        expect(TomBrowserSuite.failureOf(result), isNull);
        final child = int.parse(
          '${result.stdout}'.split('\n').first.substring(6),
        );
        Process.killPid(child, ProcessSignal.sigkill);
      },
      testOn: '!windows',
    );
  });
}
