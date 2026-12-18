// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The runtime directory: where it is for each OS (its files joined with
/// that OS's separator wherever the test runs), made 0700, its locks seen
/// by another process and refused to a second holder, the info file, port
/// files and endpoint files. Demo data only.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_local_service/tom_local_service.dart';

void main() {
  group('where it is', () {
    test('Windows paths computed anywhere use backslashes', () {
      final runtime = TomLocalRuntime.forApp(
        'demo',
        windowsName: 'DemoApp',
        operatingSystem: 'windows',
        environment: const {'LOCALAPPDATA': r'C:\Users\demo\AppData\Local\'},
      );
      expect(runtime.transport, TomLocalTransport.tcp);
      expect(runtime.directory, r'C:\Users\demo\AppData\Local\DemoApp\run');
      expect(
        runtime.path('client.port'),
        r'C:\Users\demo\AppData\Local\DemoApp\run\client.port',
      );
      expect(runtime.separator, r'\');
      expect(runtime.windowsAlso, isEmpty);
      expect(
        TomLocalRuntime.forApp(
          'demo',
          operatingSystem: 'windows',
          environment: const {'LOCALAPPDATA': r'C:\Users\demo\AppData\Local'},
          windowsAlso: const {'demo-s-1-5-21-1'},
        ).windowsAlso,
        {'demo-s-1-5-21-1'},
      );
      expect(
        tomLocalRuntimeDirectory(
          name: 'demo',
          operatingSystem: 'windows',
          environment: const {'USERPROFILE': r'C:\Users\demo'},
        ),
        r'C:\Users\demo\AppData\Local\demo\run',
      );
      expect(
        tomLocalRuntimeDirectory(
          name: 'demo',
          operatingSystem: 'windows',
          environment: const {},
        ),
        isNull,
      );
      expect(
        () => TomLocalRuntime.forApp(
          'demo',
          operatingSystem: 'windows',
          environment: const {},
        ),
        throwsA(isA<TomLocalRuntimeException>()),
      );
    });

    test('Linux and macOS paths computed anywhere use slashes', () {
      final linux = TomLocalRuntime.forApp(
        'demo',
        operatingSystem: 'linux',
        environment: const {'XDG_RUNTIME_DIR': '/run/user/1000/'},
      );
      expect(linux.transport, TomLocalTransport.unix);
      expect(linux.path('client.sock'), '/run/user/1000/demo/client.sock');
      expect(linux.separator, '/');
      expect(
        tomLocalRuntimeDirectory(
          name: 'demo',
          operatingSystem: 'macos',
          environment: const {'TMPDIR': '/var/folders/xy/T/'},
        ),
        '/var/folders/xy/T/demo',
      );
      // No runtime directory of the user's own: /tmp with the uid.
      expect(
        tomLocalRuntimeDirectory(
          name: 'demo',
          operatingSystem: 'linux',
          environment: const {'XDG_RUNTIME_DIR': 'relative'},
          uid: () => 1000,
        ),
        '/tmp/demo-1000',
      );
    });

    test('an override variable wins', () {
      expect(
        tomLocalRuntimeDirectory(
          name: 'demo',
          overrideVariable: 'DEMO_RUNTIME_DIR',
          operatingSystem: 'linux',
          environment: const {
            'DEMO_RUNTIME_DIR': '/srv/demo/run/',
            'XDG_RUNTIME_DIR': '/run/user/1000',
          },
        ),
        '/srv/demo/run',
      );
    });

    test('a port file: decimal 1-65535, at most one line end', () {
      expect(tomLocalReadPortFile('8080\n'), 8080);
      expect(tomLocalReadPortFile('8080\r\n'), 8080);
      expect(tomLocalReadPortFile('65535'), 65535);
      for (final bad in ['0', '08080', '65536', '-1', '80\n\n', ' 80', '']) {
        expect(tomLocalReadPortFile(bad), isNull, reason: bad);
      }
    });
  });

  group('this OS', () {
    late Directory scratch;
    late String dir;
    setUp(() {
      scratch = Directory.systemTemp.createTempSync('tlsr');
      dir = '${scratch.path}${Platform.pathSeparator}run';
    });
    tearDown(() {
      if (scratch.existsSync()) scratch.deleteSync(recursive: true);
    });

    TomLocalRuntime runtime() => TomLocalRuntime(
      dir,
      transport: Platform.isWindows
          ? TomLocalTransport.tcp
          : TomLocalTransport.unix,
    );

    test('prepare makes the directory the user\'s alone', () async {
      await runtime().prepare();
      if (!Platform.isWindows) {
        expect(FileStat.statSync(dir).mode & 0x1FF, 0x1C0);
      } else {
        expect(
          tomLocalWindowsUserOnly(await tomLocalWindowsGrantees(dir)),
          isTrue,
        );
      }
      // A second start checks and keeps it.
      await runtime().prepare();
    });

    test('a lock held by another process: seen, and refused to a second '
        'holder; free once it ends', () async {
      await runtime().prepare();
      final holder = await Process.start(Platform.resolvedExecutable, [
        'test/support/hold_lock.dart',
        dir,
        'service.lock',
      ]);
      final lines = holder.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      expect(await lines.first, 'held');
      final r = runtime();
      await r.writeInfo({'start': 1, 'demo': true});
      expect(await r.isLocked('service.lock'), isTrue);
      await expectLater(
        r.acquire(),
        throwsA(
          isA<TomLocalAlreadyRunning>().having(
            (e) => e.info?['demo'],
            'info',
            isTrue,
          ),
        ),
      );
      await holder.stdin.close();
      expect(await holder.exitCode, 0);
      expect(await r.isLocked('service.lock'), isFalse);
      await r.acquire();
      await r.release();
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a lock held in this process: refused to a second holder here, '
        'until released; named locks are apart', () async {
      await runtime().prepare();
      final a = runtime();
      await a.acquire('in-app.lock');
      expect(await runtime().isLocked('in-app.lock'), isTrue);
      expect(await runtime().isLocked('service.lock'), isFalse);
      await expectLater(
        runtime().acquire('in-app.lock'),
        throwsA(isA<TomLocalAlreadyRunning>()),
      );
      final b = runtime();
      await b.acquire();
      await b.release();
      await a.release('in-app.lock');
      expect(await runtime().isLocked('in-app.lock'), isFalse);
    });

    test('the info file, port files and endpoint files', () async {
      final r = runtime();
      await r.prepare();
      await r.writeInfo({'start': 42});
      expect(await r.readInfo(), {'pid': pid, 'start': 42});
      await r.writePort('client.port', 47910);
      expect(await r.readPort('client.port'), 47910);
      expect(await r.readPort('missing.port'), isNull);
      await r.writeFile(r.path('client.token'), 'demo-token\n');
      expect(File(r.path('client.token')).readAsStringSync(), 'demo-token\n');
      expect(File('${r.path('client.token')}.tmp').existsSync(), isFalse);
      await r.removeFiles(['client.port', 'client.token', 'never-there']);
      expect(File(r.path('client.port')).existsSync(), isFalse);
      expect(File(r.path('client.token')).existsSync(), isFalse);
    });
  });
}
