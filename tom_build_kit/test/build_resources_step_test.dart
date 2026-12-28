/// `:build` assembles an application's resource files first: in a project
/// with a `tom-resources:` section it runs `resourcekit :tom-resources`
/// (Tom Core's tool, package tom_resource_kit) before the build step. A fake
/// resourcekit on the PATH records how it was called.
///
/// Test IDs: BK-BRS-1..3.
@TestOn('!windows')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final _buildkit = p.join(Directory.current.path, 'bin', 'buildkit.dart');

void main() {
  late Directory root;
  late String app;
  late String bin;

  setUp(() {
    root = Directory.systemTemp.createTempSync('bk_brs_');
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    app = p.join(root.path, 'my_app');
    Directory(app).createSync();
    File(p.join(app, 'pubspec.yaml'))
        .writeAsStringSync('name: my_app\nenvironment:\n  sdk: ^3.0.0\n');
    bin = p.join(root.path, 'fake_bin');
    Directory(bin).createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// A fake resourcekit that writes its arguments to `called` in the folder
  /// it runs in and exits with [code].
  void fakeResourcekit({int code = 0}) {
    final script = File(p.join(bin, 'resourcekit'))
      ..writeAsStringSync('#!/bin/sh\necho "\$@" > called\nexit $code\n');
    Process.runSync('chmod', ['+x', script.path]);
  }

  void buildkitYaml(String text) =>
      File(p.join(app, 'buildkit.yaml')).writeAsStringSync(text);

  Future<ProcessResult> build({bool withFake = true}) => Process.run(
    'dart',
    ['run', _buildkit, '-R', root.path, '-s', root.path, ':build'],
    workingDirectory: root.path,
    environment: {
      'PATH': withFake
          ? '$bin:${Platform.environment['PATH']}'
          : Platform.environment['PATH']!
                .split(':')
                .where((d) => !File(p.join(d, 'resourcekit')).existsSync())
                .join(':'),
      'TOM_NO_RUN_RECORD': '1',
    },
  );

  String out(ProcessResult r) => '${r.stdout}${r.stderr}';

  test(
    'BK-BRS-1: a project with tom-resources: runs resourcekit '
    ':tom-resources in its folder before its build step [2026-12-27]',
    () async {
      fakeResourcekit();
      buildkitYaml(
        'tom-resources:\n  languages: [en]\n'
        'build: test -f called\n',
      );
      final r = await build();
      expect(r.exitCode, 0, reason: out(r));
      expect(
        File(p.join(app, 'called')).readAsStringSync().trim(),
        '--nested :tom-resources',
      );
      expect(out(r), contains(r'$ resourcekit :tom-resources'));
    },
  );

  test('BK-BRS-2: a failing resourcekit fails :build before its step; a '
      'project without tom-resources: does not run it [2026-12-27]', () async {
    fakeResourcekit(code: 3);
    buildkitYaml('tom-resources:\n  languages: [en]\nbuild: touch built\n');
    final failed = await build();
    expect(failed.exitCode, isNot(0));
    expect(out(failed), contains('resourcekit :tom-resources exited with 3'));
    expect(File(p.join(app, 'built')).existsSync(), isFalse);

    File(p.join(app, 'called')).deleteSync();
    buildkitYaml('build: touch built\n');
    final plain = await build();
    expect(plain.exitCode, 0, reason: out(plain));
    expect(File(p.join(app, 'called')).existsSync(), isFalse);
    expect(File(p.join(app, 'built')).existsSync(), isTrue);
  });

  test('BK-BRS-3: without resourcekit :build fails saying how to get it '
      '[2026-12-27]', () async {
    buildkitYaml('tom-resources:\n  languages: [en]\nbuild: touch built\n');
    final r = await build(withFake: false);
    expect(r.exitCode, isNot(0));
    expect(out(r), contains('resourcekit could not be started'));
    expect(out(r), contains('tom_resource_kit'));
  });
}
