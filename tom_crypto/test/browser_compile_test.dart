/// The package compiled for the browser: the Poly1305 and AEAD suite
/// (aead_test.dart) run in Chrome with dart2js.
///
/// On the web integers are JavaScript numbers, so a 64-bit literal does not
/// compile there, a 64-bit typed-data accessor throws, and 64-bit limb
/// arithmetic is not exact. tom_crypto 1.14.0 shipped all three in
/// TomPoly1305, and every browser build that reached the package failed;
/// the VM suite could not see it. This runs the vectors where it happened.
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// How long the browser run may take: dart2js and Chrome take about 20 s.
const _bound = Duration(minutes: 5);

/// A Chrome `dart test -p chrome` can start, or null when there is none.
String? _chrome() {
  final given = Platform.environment['CHROME_EXECUTABLE'];
  if (given != null && given.isNotEmpty) return given;
  final candidates = [
    if (Platform.isMacOS)
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    if (Platform.isWindows) ...[
      r'C:\Program Files\Google\Chrome\Application\chrome.exe',
      r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
    ],
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  if (Platform.isLinux) {
    for (final name in ['google-chrome', 'chromium', 'chromium-browser']) {
      final which = Process.runSync('which', [name]);
      if (which.exitCode == 0) return (which.stdout as String).trim();
    }
  }
  return null;
}

void main() {
  test(
    'WEB-01: the Poly1305 and AEAD vectors hold when compiled to JavaScript',
    () async {
      final chrome = _chrome();
      if (chrome == null) {
        markTestSkipped(
          'no Chrome here (set CHROME_EXECUTABLE): the browser run of '
          'aead_test.dart did not run',
        );
        return;
      }
      final process = await Process.start(
        Platform.resolvedExecutable,
        ['test', '-p', 'chrome', 'test/aead_test.dart'],
        environment: {'CHROME_EXECUTABLE': chrome},
      );
      final out = StringBuffer();
      final stdoutDone = process.stdout
          .transform(systemEncoding.decoder)
          .forEach(out.write);
      final stderrDone = process.stderr
          .transform(systemEncoding.decoder)
          .forEach(out.write);
      final exitCode = await process.exitCode.timeout(
        _bound,
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      await Future.wait([stdoutDone, stderrDone]);
      expect(
        exitCode,
        0,
        reason: exitCode == -1
            ? 'the browser run did not end within $_bound:\n$out'
            : 'dart test -p chrome test/aead_test.dart failed:\n$out',
      );
    },
    timeout: Timeout(_bound + const Duration(minutes: 1)),
  );
}
