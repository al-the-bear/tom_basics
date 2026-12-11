// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Runs an installable's install routes on the user's confirmed request:
/// package-manager commands with the route's elevation, managed downloads
/// fetched, hash-checked and unpacked, the output streamed into the run.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;

import '../install_route.dart';
import '../install_run.dart';
import '../installable.dart';
import 'install_support.dart';

/// Reads a run's message [id] with its [params]: a host resolves them in its
/// own texts (the ids are the keys under its `install.` section, e.g.
/// `downloadingMessage`); [englishInstallMessage] is the default.
typedef TomInstallMessages =
    String Function(String id, Map<String, Object?> params);

/// The English messages of a run, by id.
String englishInstallMessage(String id, Map<String, Object?> params) {
  String p(String name) => '${params[name]}';
  return switch (id) {
    'byHandMessage' =>
      'This route is installed by hand from the download page.',
    'ownInstallerMessage' =>
      'This route is run by the application\'s own installer for the tool.',
    'stoppedMessage' => 'Stopped.',
    'commandFailedMessage' => '${p('command')} exited with ${p('code')}',
    'logUnreadableMessage' =>
      'The log ${p('path')} could not be read: ${p('error')}',
    'noDownloadMessage' => 'The route names no download.',
    'downloadingMessage' => 'Downloading ${p('url')}',
    'progressMessage' => '${p('percent')} % of ${p('megabytes')} MB',
    'checkingHashMessage' => 'Checking its SHA-256 against ${p('url')}',
    'hashUnreadableMessage' => 'The published SHA-256 could not be read.',
    'hashMismatchMessage' =>
      'The SHA-256 does not match (published ${p('published')}, '
          'downloaded ${p('actual')}); nothing was installed',
    'hashMatchesMessage' => 'SHA-256 matches: ${p('actual')}',
    'unpackFailedMessage' => 'Unpacking the archive failed',
    'noPackagesMessage' => 'The archive holds no ${p('glob')}',
    'packagesMessage' =>
      params['count'] == 1
          ? '1 package to install'
          : '${p('count')} packages to install',
    _ => id,
  };
}

/// Starts an install command (default: `Process.start`): the install
/// runner's one door to processes, so a test gives a fake command.
typedef TomInstallProcessStarter =
    Future<Process> Function(
      String executable,
      List<String> arguments, {
      Map<String, String>? environment,
    });

Future<Process> _startProcess(
  String executable,
  List<String> arguments, {
  Map<String, String>? environment,
}) => Process.start(executable, arguments, environment: environment);

/// What a managed download fetches over HTTP (default:
/// [TomInstallHttpClient]); a test gives a fake.
abstract class TomInstallHttp {
  /// A const constructor for subclasses.
  const TomInstallHttp();

  /// The text at [url] (the published hash).
  Future<String> getText(Uri url);

  /// Writes what [url] answers into [target]; stops with
  /// [TomInstallCancelled] once [cancelled] says so. [progress] hears the
  /// bytes received and the total, when known.
  Future<void> download(
    Uri url,
    File target, {
    required bool Function() cancelled,
    void Function(int received, int? total)? progress,
  });
}

/// The user stopped the run.
class TomInstallCancelled implements Exception {
  /// The exception.
  const TomInstallCancelled();

  @override
  String toString() => 'TomInstallCancelled';
}

/// [TomInstallHttp] over `dart:io`'s [HttpClient] (redirects followed, as
/// TDF's download server sends each file to a mirror).
class TomInstallHttpClient extends TomInstallHttp {
  /// The client.
  const TomInstallHttpClient();

  Future<HttpClientResponse> _get(HttpClient client, Uri url) async {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('HTTP ${response.statusCode}', uri: url);
    }
    return response;
  }

  @override
  Future<String> getText(Uri url) async {
    final client = HttpClient();
    try {
      final response = await _get(client, url);
      return await response.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> download(
    Uri url,
    File target, {
    required bool Function() cancelled,
    void Function(int received, int? total)? progress,
  }) async {
    final client = HttpClient();
    final sink = target.openWrite();
    try {
      final response = await _get(client, url);
      final total = response.contentLength < 0 ? null : response.contentLength;
      var received = 0;
      await for (final chunk in response) {
        if (cancelled()) throw const TomInstallCancelled();
        sink.add(chunk);
        received += chunk.length;
        progress?.call(received, total);
      }
    } finally {
      await sink.close();
      client.close(force: true);
    }
  }
}

/// [path] (a `PATH` value) with the folders a GUI app on [platform] often
/// lacks added at its end: on macOS Homebrew's `/opt/homebrew/bin` (Apple
/// silicon) and `/usr/local/bin` (Intel), since an app started from Finder
/// gets launchd's short `PATH`. Other platforms: [path] as it is.
String installSearchPath(String path, TomToolPlatform platform) {
  if (platform != TomToolPlatform.macos) return path;
  final dirs = path.split(':').where((d) => d.isNotEmpty).toList();
  for (final extra in const ['/opt/homebrew/bin', '/usr/local/bin']) {
    if (!dirs.contains(extra)) dirs.add(extra);
  }
  return dirs.join(':');
}

/// The PowerShell arguments that run [executable] with [arguments] in an
/// elevated PowerShell (Chocolatey's way, [TomInstallElevation.elevatedShell]):
/// `Start-Process powershell -Verb RunAs -Wait -PassThru` asks for the rights
/// (UAC), the elevated shell runs the command with all its output redirected
/// into [logPath] (an elevated window's output cannot be piped back), and its
/// exit code becomes the outer shell's. The inner command goes as
/// `-EncodedCommand`, so no argument needs quoting twice.
List<String> elevatedPowerShellArguments(
  String executable,
  List<String> arguments,
  String logPath,
) {
  String q(String s) => "'${s.replaceAll("'", "''")}'";
  final inner =
      '& ${q(executable)} ${arguments.map(q).join(' ')} '
      '*> ${q(logPath)}; exit \$LASTEXITCODE';
  final encoded = base64Encode([
    for (final unit in inner.codeUnits) ...[unit & 0xff, unit >> 8],
  ]);
  return [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    '\$p = Start-Process -FilePath powershell.exe -ArgumentList '
        "'-NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded' "
        '-Verb RunAs -Wait -PassThru; exit \$p.ExitCode',
  ];
}

/// The text of the log an elevated PowerShell wrote ([bytes]): Windows
/// PowerShell's `*>` writes UTF-16 LE with a byte-order mark, PowerShell 7
/// UTF-8. A byte-order mark decides (UTF-16 LE / BE, UTF-8); without one,
/// UTF-16 LE when the second byte is 0 (ASCII text in UTF-16), else UTF-8;
/// a malformed byte is replaced, never thrown.
String decodeInstallLog(List<int> bytes) {
  String utf16(int start, {required bool little}) {
    final units = <int>[
      for (var i = start; i + 1 < bytes.length; i += 2)
        little
            ? bytes[i] | (bytes[i + 1] << 8)
            : (bytes[i] << 8) | bytes[i + 1],
    ];
    return String.fromCharCodes(units);
  }

  if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
    return utf16(2, little: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xfe && bytes[1] == 0xff) {
    return utf16(2, little: false);
  }
  const utf8Lenient = Utf8Decoder(allowMalformed: true);
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    return utf8Lenient.convert(bytes.sublist(3));
  }
  if (bytes.length >= 2 && bytes[1] == 0 && bytes[0] != 0) {
    return utf16(0, little: true);
  }
  return utf8Lenient.convert(bytes);
}

/// The files under [root] matching [pattern] (`/`-separated segments, `*`
/// within a segment), sorted.
List<String> installGlob(Directory root, String pattern) {
  var current = [root.path];
  for (final segment in pattern.split('/').where((s) => s.isNotEmpty)) {
    final re = RegExp('^${segment.split('*').map(RegExp.escape).join('.*')}\$');
    current = [
      for (final dir in current)
        if (Directory(dir).existsSync())
          for (final entry in Directory(dir).listSync(followLinks: false))
            if (re.hasMatch(entry.path.split(Platform.pathSeparator).last))
              entry.path,
    ];
  }
  return current.where(FileSystemEntity.isFileSync).toList()..sort();
}

/// Runs an installable's install routes for the install help (DPLD-3 for
/// LibreOffice): what the install help's `onInstall` calls once the user
/// confirmed a route.
///
/// - A package-manager route runs its commands in order (the next only after
///   the one before exited 0), elevated the route's way: Homebrew as the
///   user; winget as the user, its installer raising UAC; Chocolatey in an
///   elevated PowerShell ([elevatedPowerShellArguments]); apt, dpkg and
///   rpm through `pkexec`, as their commands carry it.
/// - A managed download (LibreOffice on Linux: TDF's `.deb` / `.rpm`
///   archive) fetches the
///   archive into a scratch folder under the system's temporary folder,
///   fetches its published SHA-256 (`<url>.sha256`) and compares it — a
///   mismatch stops it, nothing is unpacked or run — unpacks it with
///   `tar -xzf`, collects the packages and runs the route's commands with
///   them; the scratch folder is removed at the end.
///
/// Every command runs with `PATH` extended by [installSearchPath] and
/// its executable found on it. Its output streams into the run; *Stop*
/// kills the running process. When the run has ended, `onExit` runs (the
/// module: detection again).
class TomRouteInstaller {
  /// The runner. Each parameter defaults to the desktop's: processes through
  /// `Process.start`, HTTP through [TomInstallHttpClient], this process's
  /// environment, the platform this runs on, files on disk. Tests give
  /// fakes; a test never runs a real install.
  TomRouteInstaller({
    TomInstallProcessStarter? startProcess,
    TomInstallHttp? http,
    Map<String, String>? environment,
    TomToolPlatform? platform,
    bool Function(String path)? executableExists,
    required this.installable,
    TomInstallMessages? messages,
    this.onTrail,
    this.onError,
  }) : messages = messages ?? englishInstallMessage,
       startProcess = startProcess ?? _startProcess,
       http = http ?? const TomInstallHttpClient(),
       platform =
           platform ??
           TomToolPlatform.fromName(Platform.operatingSystem) ??
           TomToolPlatform.macos,
       _environment = environment,
       _executableExists = executableExists;

  /// Starts the commands.
  final TomInstallProcessStarter startProcess;

  /// Reads the run's messages (default: [englishInstallMessage]).
  final TomInstallMessages messages;

  /// Hears each step of a run, for the host's debug trail.
  final void Function(String event)? onTrail;

  /// Hears an unexpected error of a run, with what it was doing.
  final void Function(Object error, StackTrace stack, String doing)? onError;

  /// Fetches a managed download's archive and hash.
  final TomInstallHttp http;

  /// The platform whose routes are offered and run.
  final TomToolPlatform platform;

  /// The installable whose routes are offered.
  final TomInstallable installable;

  final Map<String, String>? _environment;
  final bool Function(String path)? _executableExists;

  bool get _windows => platform == TomToolPlatform.windows;

  /// `PATH` as the commands get it and their executables are looked up on.
  late final String searchPath = installSearchPath(
    (_environment ?? Platform.environment)['PATH'] ??
        (_environment ?? Platform.environment)['Path'] ??
        '',
    platform,
  );

  /// The platform's routes.
  List<TomInstallRoute> get routes => installable.routes(platform);

  /// Which of [routes] can run here, by route id: their package managers on
  /// [searchPath] (`installRouteAvailability`). Read once.
  late final Map<String, bool> routeAvailability = _availability();

  Map<String, bool> _availability() {
    if (_executableExists == null) {
      return installRouteAvailability(
        routes,
        searchPath: searchPath,
        platform: platform,
      );
    }
    return {
      for (final route in routes)
        route.id:
            route.packageManager?.executables.every((e) => resolve(e) != e) ??
            true,
    };
  }

  bool _exists(String path) =>
      (_executableExists ??
      (p) => installExecutableExists(p, windows: _windows))(path);

  /// [name]'s full path on [searchPath] (on Windows also with `.exe`,
  /// `.cmd`, `.bat`, app execution aliases such as `winget.exe` included),
  /// or [name] itself when it is not there.
  String resolve(String name) {
    if (name.contains('/') || name.contains(r'\')) return name;
    final separator = _windows ? ';' : ':';
    final names = _windows
        ? [name, '$name.exe', '$name.cmd', '$name.bat']
        : [name];
    for (var dir in searchPath.split(separator)) {
      // `C:\Windows\System32\WindowsPowerShell\v1.0\` ends with one.
      while (dir.length > 1 && dir.endsWith(_windows ? r'\' : '/')) {
        dir = dir.substring(0, dir.length - 1);
      }
      if (dir.isEmpty) continue;
      for (final n in names) {
        final candidate = _windows ? '$dir\\$n' : '$dir/$n';
        if (_exists(candidate)) return candidate;
      }
    }
    return name;
  }

  /// Runs [route] and answers the run the install help shows; [onExit] runs
  /// once it has ended.
  TomInstallRun run(
    TomInstallRoute route, {
    Future<void> Function()? onExit,
  }) {
    late final _InstallJob job;
    final controller = TomInstallRunController(
      onCancel: () => job.cancel(),
    );
    job = _InstallJob(this, route, controller);
    unawaited(job.start(onExit));
    return controller.run;
  }
}

/// One run of a route.
class _InstallJob {
  _InstallJob(this.installer, this.route, this.controller);

  final TomRouteInstaller installer;
  final TomInstallRoute route;
  final TomInstallRunController controller;

  Process? _process;
  bool _cancelled = false;

  String _message(String id, [Map<String, Object?> params = const {}]) =>
      installer.messages(id, params);

  void _trail(String event) => installer.onTrail?.call(event);

  /// Adds [message] to the run's log as a line of its own.
  void _log(String message, {String indent = ''}) =>
      controller.add('$indent$message\n');

  void cancel() {
    if (_cancelled || controller.isFinished) return;
    _trail('install ${route.id}: stop');
    _cancelled = true;
    _process?.kill();
  }

  Future<void> start(Future<void> Function()? onExit) async {
    _trail('install ${route.id}: start (${route.kind.name})');
    (int, String?) end;
    try {
      end = switch (route.kind) {
        TomInstallRouteKind.managedDownload => await _managed(),
        TomInstallRouteKind.packageManager => await _commands(route.commands),
        TomInstallRouteKind.byHand => (-1, _message('byHandMessage')),
        TomInstallRouteKind.ownInstaller => (
          -1,
          _message('ownInstallerMessage'),
        ),
      };
    } on TomInstallCancelled {
      end = (-1, _message('stoppedMessage'));
    } catch (e, s) {
      installer.onError?.call(
        e,
        s,
        'installing ${installer.installable.name} (${route.id})',
      );
      end = (-1, '$e');
    }
    if (_cancelled) end = (-1, _message('stoppedMessage'));
    _trail('install ${route.id}: exit ${end.$1}');
    controller.finish(end.$1, message: end.$2);
    if (onExit == null) return;
    try {
      await onExit();
    } catch (e, s) {
      installer.onError?.call(
        e,
        s,
        'detecting ${installer.installable.name} after the install',
      );
    }
  }

  /// Runs [commands] in order, each only after the one before exited 0.
  Future<(int, String?)> _commands(List<List<String>> commands) async {
    for (final argv in commands) {
      if (_cancelled) throw const TomInstallCancelled();
      final code = await _run(argv, elevate: true);
      if (_cancelled) throw const TomInstallCancelled();
      if (code != 0) {
        return (
          code,
          _message('commandFailedMessage', {'command': argv.join(' '), 'code': code},
          ),
        );
      }
    }
    return (0, null);
  }

  /// Runs one command; answers its exit code.
  Future<int> _run(List<String> argv, {required bool elevate}) async {
    var executable = installer.resolve(argv.first);
    var arguments = argv.sublist(1);
    File? log;
    Directory? logDir;
    if (elevate) {
      switch (route.elevation) {
        case TomInstallElevation.elevatedShell:
          logDir = await Directory.systemTemp.createTemp('tom_install_log_');
          log = File('${logDir.path}${Platform.pathSeparator}install.log');
          arguments = elevatedPowerShellArguments(
            executable,
            arguments,
            log.path,
          );
          executable = installer.resolve('powershell');
        case TomInstallElevation.pkexec when argv.first != 'pkexec':
          arguments = [argv.first, ...arguments];
          executable = installer.resolve('pkexec');
        case _:
          break;
      }
    }
    controller.add('\$ ${argv.join(' ')}\n');
    _trail('install ${route.id}: run ${argv.first}');
    try {
      final process = await installer.startProcess(
        executable,
        arguments,
        environment: {'PATH': installer.searchPath},
      );
      _process = process;
      if (_cancelled) process.kill();
      // Nothing is typed into an install: a command that asks (an agreement,
      // a debconf question on the teletype frontend) reads end-of-input and
      // takes its default instead of waiting for ever.
      unawaited(process.stdin.close().catchError((Object _) {}));
      const decoder = Utf8Decoder(allowMalformed: true);
      final out = process.stdout
          .transform(decoder)
          .listen(controller.add)
          .asFuture<void>();
      final err = process.stderr
          .transform(decoder)
          .listen(controller.add)
          .asFuture<void>();
      final code = await process.exitCode;
      await Future.wait([out, err]).catchError((_) => const <void>[]);
      _process = null;
      if (log != null && log.existsSync()) {
        try {
          controller.add(decodeInstallLog(log.readAsBytesSync()));
        } on FileSystemException catch (e) {
          _log(
            _message('logUnreadableMessage', {'path': log.path, 'error': '$e'},
            ),
          );
        }
      }
      return code;
    } finally {
      if (logDir != null) {
        try {
          await logDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// A managed download: fetch, check, unpack, install.
  Future<(int, String?)> _managed() async {
    final download = route.download;
    if (download == null) {
      return (-1, _message('noDownloadMessage'));
    }
    final scratch = await Directory.systemTemp.createTemp('tom_install_');
    final sep = Platform.pathSeparator;
    try {
      final archive = File('${scratch.path}$sep${download.fileName()}');
      _log(
        _message('downloadingMessage', {'url': download.url()},
        ),
      );
      var shown = -1;
      await installer.http.download(
        Uri.parse(download.url()),
        archive,
        cancelled: () => _cancelled,
        progress: (received, total) {
          if (total == null || total == 0) return;
          final tenth = received * 10 ~/ total;
          if (tenth == shown) return;
          shown = tenth;
          _log(
            _message('progressMessage', {'percent': tenth * 10, 'megabytes': total ~/ 1048576},
            ),
            indent: '  ',
          );
        },
      );
      if (_cancelled) throw const TomInstallCancelled();
      _log(
        _message('checkingHashMessage', {'url': download.hashUrl()},
        ),
      );
      final published = TomDownloadHashCheck.digestIn(
        await installer.http.getText(Uri.parse(download.hashUrl())),
      );
      if (published == null) {
        return (-1, _message('hashUnreadableMessage'));
      }
      final actual = (await sha256.bind(archive.openRead()).first).toString();
      if (actual != published) {
        _trail('install ${route.id}: SHA-256 mismatch');
        return (
          -1,
          _message('hashMismatchMessage', {'published': published, 'actual': actual},
          ),
        );
      }
      _log(
        _message('hashMatchesMessage', {'actual': actual},
        ),
      );
      final unpacked = Directory('${scratch.path}${sep}unpacked');
      await unpacked.create();
      final tar = await _run([
        'tar',
        '-xzf',
        archive.path,
        '-C',
        unpacked.path,
      ], elevate: false);
      if (_cancelled) throw const TomInstallCancelled();
      if (tar != 0) {
        return (tar, _message('unpackFailedMessage'));
      }
      final packages = installGlob(unpacked, download.packageGlob);
      if (packages.isEmpty) {
        return (
          -1,
          _message('noPackagesMessage', {'glob': download.packageGlob},
          ),
        );
      }
      _log(
        _message('packagesMessage', {'count': packages.length},
        ),
      );
      return await _commands(route.commandsWith(packages));
    } finally {
      try {
        await scratch.delete(recursive: true);
      } catch (_) {}
    }
  }
}
