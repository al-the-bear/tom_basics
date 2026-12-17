/// Whether a suite that needs Docker can run, and if not, why: the `docker`
/// command is not found, or it is found and its daemon does not answer.
///
/// The two read alike from a test's point of view — nothing runs — but are
/// fixed differently: a program started from a desktop launcher (a
/// Dock-launched VS Code on macOS) inherits a PATH without `/usr/local/bin`,
/// so `docker` is not found while Docker Desktop runs. [tomDockerStatus]
/// therefore looks for the command on PATH and then in the places Docker
/// Desktop and Homebrew install it, and a suite uses
/// [TomDockerStatus.executable] rather than the bare name. The skip reason
/// ([TomDockerStatus.reason]) names which it is.
///
/// The scripts' counterpart is `tool/docker_check.sh` beside this package.
library;

import 'dart:io';

/// Where `docker` is looked for when PATH lacks it: Docker Desktop's link,
/// Homebrew on Apple silicon, and Docker Desktop's own folder (`~` is the
/// home directory).
const List<String> tomDockerUsualPlaces = [
  '/usr/local/bin/docker',
  '/opt/homebrew/bin/docker',
  '~/.docker/bin/docker',
];

/// What [tomDockerStatus] found.
final class TomDockerStatus {
  /// The CLI at [executable] whose daemon answered.
  const TomDockerStatus.available(
    String this.executable, {
    this.offPath = false,
  }) : reason = null;

  /// No `docker` command: [reason] names the PATH searched and the places
  /// tried.
  const TomDockerStatus.cliNotFound(String this.reason)
    : executable = null,
      offPath = false;

  /// The CLI at [executable], whose daemon does not answer: [reason] carries
  /// `docker info`'s own error.
  const TomDockerStatus.daemonDown(
    String this.executable,
    String this.reason, {
    this.offPath = false,
  });

  /// The docker command to run, or null when none was found.
  final String? executable;

  /// Whether [executable] was found in a usual place, not on PATH.
  final bool offPath;

  /// Why Docker cannot be used, or null when it can: the skip reason.
  final String? reason;

  /// Whether the CLI was found and its daemon answered.
  bool get available => reason == null;

  /// Whether no `docker` command was found.
  bool get cliMissing => executable == null;

  /// [base] (default: this process's environment) with [executable]'s folder
  /// first on PATH when it was found off PATH, so that what `docker` itself
  /// starts (credential helpers, `docker compose`) is found too.
  Map<String, String> environmentFor([Map<String, String>? base]) {
    final env = Map<String, String>.of(base ?? Platform.environment);
    final exe = executable;
    if (exe == null || !offPath) return env;
    final dir = File(exe).parent.path;
    final sep = Platform.isWindows ? ';' : ':';
    final path = env['PATH'] ?? '';
    env['PATH'] = path.isEmpty ? dir : '$dir$sep$path';
    return env;
  }

  @override
  String toString() =>
      reason ?? 'docker answers ($executable${offPath ? ', not on PATH' : ''})';
}

/// The `docker` command: on the PATH of [environment] (default: this
/// process's), else at the first of [usualPlaces] that exists; null when
/// none does.
({String? executable, bool offPath, String path}) tomFindDocker({
  Map<String, String>? environment,
  List<String> usualPlaces = tomDockerUsualPlaces,
}) {
  final env = environment ?? Platform.environment;
  final windows = Platform.isWindows;
  final path = env['PATH'] ?? env['Path'] ?? '';
  final names = windows ? ['docker.exe', 'docker'] : ['docker'];
  for (final dir in path.split(windows ? ';' : ':')) {
    if (dir.isEmpty) continue;
    for (final name in names) {
      final candidate = '$dir${Platform.pathSeparator}$name';
      if (File(candidate).existsSync()) {
        return (executable: candidate, offPath: false, path: path);
      }
    }
  }
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
  for (final place in usualPlaces) {
    final candidate = place.startsWith('~/')
        ? '$home${place.substring(1)}'
        : place;
    if (File(candidate).existsSync()) {
      return (executable: candidate, offPath: true, path: path);
    }
  }
  return (executable: null, offPath: false, path: path);
}

/// Whether Docker can be used, and why not: the CLI is found
/// ([tomFindDocker]) and `docker info` answers. [environment] and
/// [usualPlaces] are for tests.
Future<TomDockerStatus> tomDockerStatus({
  Map<String, String>? environment,
  List<String> usualPlaces = tomDockerUsualPlaces,
}) async {
  final found = tomFindDocker(
    environment: environment,
    usualPlaces: usualPlaces,
  );
  final executable = found.executable;
  if (executable == null) return _notFound(found.path, usualPlaces);
  ProcessResult result;
  try {
    result = await Process.run(executable, [
      'info',
      '--format',
      '{{.ServerVersion}}',
    ], environment: environment);
  } on ProcessException catch (e) {
    return TomDockerStatus.daemonDown(
      executable,
      'the docker CLI at $executable does not run (${e.message})',
      offPath: found.offPath,
    );
  }
  return _judge(executable, found.offPath, result);
}

/// [tomDockerStatus], synchronously (for a suite deciding its skips while
/// it declares its tests).
TomDockerStatus tomDockerStatusSync({
  Map<String, String>? environment,
  List<String> usualPlaces = tomDockerUsualPlaces,
}) {
  final found = tomFindDocker(
    environment: environment,
    usualPlaces: usualPlaces,
  );
  final executable = found.executable;
  if (executable == null) return _notFound(found.path, usualPlaces);
  ProcessResult result;
  try {
    result = Process.runSync(executable, [
      'info',
      '--format',
      '{{.ServerVersion}}',
    ], environment: environment);
  } on ProcessException catch (e) {
    return TomDockerStatus.daemonDown(
      executable,
      'the docker CLI at $executable does not run (${e.message})',
      offPath: found.offPath,
    );
  }
  return _judge(executable, found.offPath, result);
}

TomDockerStatus _notFound(String path, List<String> usualPlaces) =>
    TomDockerStatus.cliNotFound(
      'docker CLI not found (PATH=$path; tried ${usualPlaces.join(', ')})',
    );

TomDockerStatus _judge(String executable, bool offPath, ProcessResult r) {
  if (r.exitCode == 0) {
    return TomDockerStatus.available(executable, offPath: offPath);
  }
  final error = '${r.stderr}'.trim().isNotEmpty
      ? '${r.stderr}'.trim()
      : '${r.stdout}'.trim();
  final firstLines = error.split('\n').where((l) => l.trim().isNotEmpty);
  return TomDockerStatus.daemonDown(
    executable,
    'the docker daemon does not answer (docker info: '
    '${firstLines.take(2).join(' ')})',
    offPath: offPath,
  );
}
