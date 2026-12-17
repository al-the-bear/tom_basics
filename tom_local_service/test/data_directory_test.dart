// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The data directory: where it is for each OS, and the user's alone —
/// created 0700 (Windows: the inheritance cut, the user and SYSTEM only), an
/// existing looser one and the files in it tightened (0700 / 0600 on POSIX),
/// and one that is no folder refused. Demo data only.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_local_service/tom_local_service.dart';

/// The permission bits of [path].
int _mode(String path) => FileStat.statSync(path).mode & 0x1FF;

void main() {
  test('where it is, per OS, an override first', () {
    expect(
      tomLocalDataDirectory(
        name: 'DemoApp',
        operatingSystem: 'macos',
        environment: const {'HOME': '/Users/demo'},
      ),
      '/Users/demo/Library/Application Support/DemoApp',
    );
    expect(
      tomLocalDataDirectory(
        name: 'DemoApp',
        operatingSystem: 'windows',
        environment: const {'LOCALAPPDATA': r'C:\Users\demo\AppData\Local'},
      ),
      r'C:\Users\demo\AppData\Local\DemoApp',
    );
    expect(
      tomLocalDataDirectory(
        name: 'DemoApp',
        xdgName: 'demo-app',
        operatingSystem: 'linux',
        environment: const {'HOME': '/home/demo'},
      ),
      '/home/demo/.local/share/demo-app',
    );
    expect(
      tomLocalDataDirectory(
        name: 'demo',
        operatingSystem: 'linux',
        environment: const {'XDG_DATA_HOME': '/data', 'HOME': '/home/demo'},
      ),
      '/data/demo',
    );
    expect(
      tomLocalDataDirectory(
        name: 'demo',
        overrideVariable: 'DEMO_DATA_DIR',
        operatingSystem: 'linux',
        environment: const {'DEMO_DATA_DIR': '/srv/demo'},
      ),
      '/srv/demo',
    );
    expect(
      () => tomLocalDataDirectory(
        name: 'demo',
        operatingSystem: 'macos',
        environment: const {},
      ),
      throwsStateError,
    );
  });

  group('the user\'s alone', () {
    late Directory scratch;
    setUp(() => scratch = Directory.systemTemp.createTempSync('tlsd'));
    tearDown(() {
      if (scratch.existsSync()) scratch.deleteSync(recursive: true);
    });

    test('POSIX: a fresh data directory is 0700', () async {
      final path = '${scratch.path}/fresh/demo';
      final result = await tomLocalPrepareDataDirectory(path);
      expect(result.created, isTrue);
      expect(_mode(path), 0x1C0, reason: 'mode 0700');
    }, testOn: 'mac-os || linux');

    test('POSIX: an existing looser one is tightened: the folder 0700, its '
        'files 0600, its folders 0700, an executable keeping its owner '
        'bits', () async {
      final path = '${scratch.path}/loose';
      Directory('$path/cache').createSync(recursive: true);
      File('$path/demo.log').writeAsStringSync('demo log');
      File('$path/cache/item').writeAsStringSync('demo');
      File('$path/tool').writeAsStringSync('#!/bin/sh');
      for (final (p, mode) in [
        (path, '755'),
        ('$path/cache', '755'),
        ('$path/demo.log', '644'),
        ('$path/cache/item', '644'),
        ('$path/tool', '755'),
      ]) {
        await Process.run('chmod', [mode, p]);
      }
      final result = await tomLocalPrepareDataDirectory(path);
      expect(result.created, isFalse);
      expect(result.tightened, 5);
      expect(_mode(path), 0x1C0);
      expect(_mode('$path/cache'), 0x1C0);
      expect(_mode('$path/demo.log'), 0x180, reason: 'mode 0600');
      expect(_mode('$path/cache/item'), 0x180);
      expect(_mode('$path/tool'), 0x1C0, reason: 'mode 0700');
      final again = await tomLocalPrepareDataDirectory(path);
      expect(again.tightened, 0, reason: 'nothing left to tighten');
    }, testOn: 'mac-os || linux');

    test('a data directory that is no folder is refused', () async {
      final path = '${scratch.path}${Platform.pathSeparator}a-file';
      File(path).writeAsStringSync('');
      await expectLater(
        tomLocalPrepareDataDirectory(path),
        throwsA(isA<TomLocalDataDirectoryException>()),
      );
    });

    test('Windows: a fresh data directory grants only the user and SYSTEM, '
        'and a looser one is tightened, read by SID too', () async {
      final path = '${scratch.absolute.path}\\fresh';
      await tomLocalPrepareDataDirectory(path);
      final user = Platform.environment['USERNAME']!.toLowerCase();
      expect(await tomLocalWindowsGrantees(path), {user, 'system'});
      final loose = '${scratch.absolute.path}\\loose';
      Directory(loose).createSync();
      File('$loose\\demo.log').writeAsStringSync('demo log');
      final result = await tomLocalPrepareDataDirectory(loose);
      expect(result.tightened, greaterThan(0), reason: 'inherited grants cut');
      expect(await tomLocalWindowsGrantees(loose), {user, 'system'});
      expect(await tomLocalWindowsGrantees('$loose\\demo.log'), {
        user,
        'system',
      });
      final acl = tomLocalWindowsAclOf(loose)!;
      final own = tomLocalOwnUser()! as String;
      expect(
        tomLocalWindowsOnlyGranted(acl, {own, tomLocalWindowsSystemSid}),
        isTrue,
      );
    }, testOn: 'windows');
  });
}
