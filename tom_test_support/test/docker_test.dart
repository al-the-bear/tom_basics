/// The Docker check tells the two failures apart: no `docker` command (the
/// PATH it searched and the usual places it tried are named), or a command
/// whose daemon does not answer (with `docker info`'s own error). Fake
/// `docker` scripts stand in for the CLI, so the check is tested without
/// Docker installed or running.
@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_test_support/docker.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('tomdocker'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// A fake `docker` in [folder] answering `info` with [exitCode] and
  /// [stderr].
  String fake(String folder, {int exitCode = 0, String stderr = ''}) {
    Directory(folder).createSync(recursive: true);
    final file = File('$folder/docker')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        '[ "\$1" = info ] || exit 2\n'
        '${stderr.isEmpty ? '' : 'echo "$stderr" >&2\n'}'
        '${exitCode == 0 ? 'echo 27.3.1\n' : ''}'
        'exit $exitCode\n',
      );
    Process.runSync('chmod', ['755', file.path]);
    return file.path;
  }

  test('without docker on PATH or in the usual places: "docker CLI not '
      'found", naming the PATH and the places tried', () async {
    final env = {'PATH': '${dir.path}/empty:/nowhere', 'HOME': dir.path};
    const places = ['/nonexistent/docker', '~/.docker/bin/docker'];
    for (final status in [
      await tomDockerStatus(environment: env, usualPlaces: places),
      tomDockerStatusSync(environment: env, usualPlaces: places),
    ]) {
      expect(status.available, isFalse);
      expect(status.cliMissing, isTrue);
      expect(
        status.reason,
        'docker CLI not found (PATH=${dir.path}/empty:/nowhere; tried '
        '/nonexistent/docker, ~/.docker/bin/docker)',
      );
    }
    // The default places are named when none is given.
    final defaults = tomDockerStatusSync(
      environment: {'PATH': '/nowhere', 'HOME': '/nonexistent-home'},
    );
    if (defaults.cliMissing) {
      expect(defaults.reason, contains('/usr/local/bin/docker'));
      expect(defaults.reason, contains('/opt/homebrew/bin/docker'));
      expect(defaults.reason, contains('~/.docker/bin/docker'));
    }
  });

  test('a daemon that does not answer: says so, with docker info\'s own '
      'error', () async {
    fake(
      '${dir.path}/bin',
      exitCode: 1,
      stderr:
          'Cannot connect to the Docker daemon at '
          'unix:///var/run/docker.sock. Is the docker daemon running?',
    );
    final env = {'PATH': '${dir.path}/bin:/usr/bin:/bin', 'HOME': dir.path};
    for (final status in [
      await tomDockerStatus(environment: env, usualPlaces: const []),
      tomDockerStatusSync(environment: env, usualPlaces: const []),
    ]) {
      expect(status.available, isFalse);
      expect(status.cliMissing, isFalse);
      expect(status.executable, '${dir.path}/bin/docker');
      expect(
        status.reason,
        'the docker daemon does not answer (docker info: Cannot connect to '
        'the Docker daemon at unix:///var/run/docker.sock. Is the docker '
        'daemon running?)',
      );
    }
  });

  test('docker on PATH whose daemon answers is available', () async {
    fake('${dir.path}/bin');
    final status = await tomDockerStatus(
      environment: {'PATH': '${dir.path}/bin:/usr/bin:/bin'},
      usualPlaces: const [],
    );
    expect(status.available, isTrue);
    expect(status.reason, isNull);
    expect(status.offPath, isFalse);
    expect(status.executable, '${dir.path}/bin/docker');
  });

  test(
    'docker off PATH in a usual place (a Dock-launched editor\'s PATH): '
    'found and used, its folder put first on PATH for what it starts',
    () async {
      final exe = fake('${dir.path}/home/.docker/bin');
      final env = {'PATH': '/usr/bin:/bin', 'HOME': '${dir.path}/home'};
      final status = await tomDockerStatus(
        environment: env,
        usualPlaces: const ['/nonexistent/docker', '~/.docker/bin/docker'],
      );
      expect(status.available, isTrue);
      expect(status.offPath, isTrue);
      expect(status.executable, exe);
      expect(
        status.environmentFor(env)['PATH'],
        '${dir.path}/home/.docker/bin:/usr/bin:/bin',
      );
      expect(status.toString(), contains('not on PATH'));
    },
  );

  test('the shell check says the same', () {
    final script = File('tool/docker_check.sh').absolute.path;
    ProcessResult run(String path, {String home = '/nonexistent-home'}) =>
        Process.runSync(
          '/bin/bash',
          ['-c', '. "$script" && tom_docker_check && echo "DOCKER=\$DOCKER"'],
          environment: {
            'PATH': path,
            'HOME': home,
            'TOM_DOCKER_USUAL_PLACES':
                '/nonexistent/docker $home/.docker/bin/docker',
          },
          includeParentEnvironment: false,
        );

    final missing = run('${dir.path}/empty:/usr/bin:/bin');
    expect(missing.exitCode, isNot(0));
    expect(
      '${missing.stderr}',
      contains(
        'docker CLI not found (PATH=${dir.path}/empty:/usr/bin:/bin; tried '
        '/nonexistent/docker, ~/.docker/bin/docker)',
      ),
    );

    fake(
      '${dir.path}/down',
      exitCode: 1,
      stderr: 'Cannot connect to the Docker daemon',
    );
    final down = run('${dir.path}/down:/usr/bin:/bin');
    expect(down.exitCode, isNot(0));
    expect(
      '${down.stderr}',
      contains(
        'the docker daemon does not answer (docker info: Cannot connect to '
        'the Docker daemon)',
      ),
    );

    final exe = fake('${dir.path}/home/.docker/bin');
    final offPath = run('/usr/bin:/bin', home: '${dir.path}/home');
    expect(offPath.exitCode, 0, reason: '${offPath.stderr}');
    expect('${offPath.stdout}', contains('DOCKER=$exe'));
    expect('${offPath.stderr}', contains('not on PATH'));
  });
}
