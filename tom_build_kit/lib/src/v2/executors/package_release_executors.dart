/// `buildkit :package` and `buildkit :release`, on `package:` of a project's
/// `buildkit.yaml` and `release:` of a `buildkit_master.yaml` (tom_aibuild_base
/// `package_release_config.dart`):
///
/// - `:package` builds the project's packages: a VSIX per target platform, a
///   Debian package per architecture, an MSIX, a zipped macOS app (signed
///   and notarised with `--sign`) — [PackageExecutor];
/// - `:release --kind <kind>` publishes a repository's release entries of
///   that kind: a snapshot of its committed tree as one commit in a public
///   repository (or a workspace through `:skill-release`), Debian packages
///   into an APT repository, VSIX assets of a GitHub release, a built
///   website — [ReleaseExecutor].
///
/// The external programs (vsce, code, dpkg-deb, docker, makeappx, signtool,
/// codesign, ditto, xcrun, gitleaks, gh, git push) run through a
/// [CommandRunner], so tests can stand in for them.
library;

import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../skill/misc/skill_release.dart' show skillReleaseLeaks;
import '../skill/skill_fleet.dart'
    show FleetSetupMissing, fleetLoad, fleetPrivateRe;
import 'profile_executors.dart';

/// The names of the commands.
const String packageCommandName = 'package';
const String releaseCommandName = 'release';

/// Runs [command] in [dir] with [env], its output to [out]; the exit code
/// (127: the program is not on the PATH).
typedef CommandRunner = Future<int> Function(
  List<String> command,
  String dir,
  Map<String, String> env,
  StringSink out,
);

/// The default [CommandRunner]: the program itself.
Future<int> defaultCommandRunner(
  List<String> command,
  String dir,
  Map<String, String> env,
  StringSink out,
) => runCommandLine(command, dir, env, out);

/// The fleet-private names a snapshot refuses when the root has no fleet
/// setup: any macOS home folder path.
const defaultPrivatePattern = r'/Users/[a-z]+/';

/// The file names a website release never publishes.
final _secretFile = RegExp(
  r'(^|/)(\.env(\..*)?|id_rsa.*|id_ed25519.*|.*\.(pem|key|p12|pfx|keystore|jks))$',
);

/// The VS Code target of the host (`darwin-arm64`, `linux-x64`, `win32-x64`).
String get hostVsixTarget {
  final os = switch (Platform.operatingSystem) {
    'macos' => 'darwin',
    'windows' => 'win32',
    final o => o,
  };
  final arch = Abi.current().toString().split('_').last;
  return '$os-${arch == 'arm64' ? 'arm64' : 'x64'}';
}

/// [template] with `{name}`, `{version}`, `{platform}` and `{arch}` filled.
String fillPlaceholders(String template, Map<String, String> values) =>
    template.replaceAllMapped(
      RegExp(r'\{(name|version|platform|arch)\}'),
      (m) => values[m[1]] ?? m[0]!,
    );

/// [path] with a leading `~/` taken as [home].
String expandHome(String path, String home) =>
    path == '~' || path.startsWith('~/') ? home + path.substring(1) : path;

// ---------------------------------------------------------------- package

/// `buildkit :package [--only <kind>] [--platform <p>] [--install]
/// [--reinstall-for-testing] [--sign]`: the packages `package:` declares,
/// for the project of the current folder (or the one `-p` names, or the
/// only one that declares any).
class PackageExecutor extends CommandExecutor {
  PackageExecutor({
    this.out,
    this.runner = defaultCommandRunner,
    Map<String, String>? environment,
    DateTime Function()? now,
  }) : environment = environment ?? Platform.environment,
       now = now ?? DateTime.now;

  /// Where the output goes (tests); default the terminal.
  final StringSink? out;
  final CommandRunner runner;
  final Map<String, String> environment;
  final DateTime Function() now;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':package packages one project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(packageCommandName);
    final only = listOption(options['only']);
    final unknown = [
      for (final k in only)
        if (!packageKinds.contains(k)) k,
    ];
    if (unknown.isNotEmpty) {
      return ToolResult.failure(
        '--only is one of ${packageKinds.join(', ')} (not ${unknown.join(', ')})',
        exitCode: 2,
      );
    }
    final model = await loadBuildkitModel(args);
    final found = pickConfiguredProject(
      model,
      args,
      (c) => _kinds(c, only).isNotEmpty,
      only.isEmpty ? 'a package: section' : 'a package of ${only.join(', ')}',
    );
    if (found.error != null) {
      return ToolResult.failure(found.error!, exitCode: 2);
    }
    final run = _PackageRun(
      dir: found.project!.absolutePath,
      id: found.project!.id,
      config: found.config!.package!,
      platform: options['platform']?.toString(),
      install: options['install'] == true,
      reinstall: options['reinstall-for-testing'] == true,
      sign: options['sign'] == true,
      team: options['team']?.toString(),
      identity: options['identity']?.toString(),
      output: options['output']?.toString(),
      dryRun: args.dryRun,
      out: sink,
      runner: runner,
      environment: environment,
      now: now,
    );
    final failures = <String>[];
    for (final kind in _kinds(found.config!, only)) {
      final error = await run.build(kind);
      if (error == null) continue;
      sink.writeln('  FAILED: $kind: $error');
      failures.add('$kind: $error');
    }
    if (failures.isEmpty) return const ToolResult.success();
    return ToolResult.failure(failures.join('; '));
  }

  static List<String> _kinds(ProjectConfig c, List<String> only) => [
    for (final k in c.package?.kinds ?? const <String>[])
      if (only.isEmpty || only.contains(k)) k,
  ];
}

/// One `:package` run on one project.
class _PackageRun {
  _PackageRun({
    required this.dir,
    required this.id,
    required this.config,
    required this.platform,
    required this.install,
    required this.reinstall,
    required this.sign,
    this.team,
    this.identity,
    this.output,
    required this.dryRun,
    required this.out,
    required this.runner,
    required this.environment,
    required this.now,
  });

  final String dir;
  final String id;
  final PackageConfig config;
  final String? platform;
  final bool install;
  final bool reinstall;
  final bool sign;

  /// macOS: the team whose Developer ID Application identity signs
  /// (`--team`).
  final String? team;

  /// macOS: the signing identity by its keychain name (`--identity`).
  final String? identity;

  /// macOS: the zip to write (`--output`).
  final String? output;
  final bool dryRun;
  final StringSink out;
  final CommandRunner runner;
  final Map<String, String> environment;
  final DateTime Function() now;

  /// Builds [kind]; the error, or null.
  Future<String?> build(String kind) => switch (kind) {
    'vsix' => _vsix(config.vsix!),
    'deb' => _deb(config.deb!),
    'msix' => _msix(config.msix!),
    _ => _macos(config.macos!),
  };

  /// Prints and (unless a dry run) runs [command] in [cwd]; the error, or
  /// null.
  Future<String?> _run(
    List<String> command, {
    String? cwd,
    Map<String, String> env = const {},
    String? shown,
  }) async {
    out.writeln('  \$ ${shown ?? command.join(' ')}');
    if (dryRun) return null;
    final code = await runner(command, cwd ?? dir, env, out);
    if (code == 0) return null;
    return code == 127
        ? '${command.first} is not on the PATH'
        : '`${command.first}` exited with $code';
  }

  Future<String?> _shell(String step) => _run(
    Platform.isWindows ? ['cmd', '/c', step] : ['sh', '-c', step],
    shown: step,
  );

  // vsix

  Future<String?> _vsix(VsixPackage vsix) async {
    final manifest = _json(p.join(dir, 'package.json'));
    final name = '${manifest['name'] ?? p.basename(dir)}';
    final version = '${manifest['version'] ?? '0.0.0'}';
    final List<String?> targets;
    if (platform != null) {
      if (vsix.platforms.isNotEmpty && !vsix.platforms.contains(platform)) {
        return 'the VSIX is built for ${vsix.platforms.join(', ')}, not $platform';
      }
      targets = [platform];
    } else {
      targets = vsix.platforms.isEmpty ? [null] : vsix.platforms;
    }
    out.writeln('$id: vsix $name $version');
    for (final step in vsix.prepare) {
      final error = await _shell(step);
      if (error != null) return error;
    }
    final built = <String?, String>{};
    for (final target in targets) {
      final values = {
        'name': name,
        'version': version,
        'platform': target ?? 'universal',
      };
      final output = fillPlaceholders(vsix.output, values);
      final copied = <File>[];
      try {
        for (final copy in vsix.binaries) {
          final error = _copyInto(
            fillPlaceholders(copy.from, values),
            p.join(dir, fillPlaceholders(copy.to, values)),
            copied,
          );
          if (error != null) return error;
        }
        if (!dryRun) {
          Directory(p.dirname(p.join(dir, output))).createSync(recursive: true);
        }
        final error = await _run([
          'npx',
          '--yes',
          '@vscode/vsce',
          'package',
          if (target != null) ...['--target', target],
          '-o',
          output,
        ]);
        if (error != null) return error;
      } finally {
        for (final f in copied) {
          if (f.existsSync()) f.deleteSync();
        }
      }
      built[target] = output;
    }
    if (!install && !reinstall) return null;
    final vsixFile =
        built[hostVsixTarget] ??
        (built.length == 1 ? built.values.single : null);
    if (vsixFile == null) {
      return 'no VSIX for this host ($hostVsixTarget) to install';
    }
    if (reinstall) {
      final marker = expandHome(
        vsix.reinstallMarker ?? '~/.vscode-tom-test-reinstall',
        environment['HOME'] ?? environment['USERPROFILE'] ?? '',
      );
      final stamp = '${now().millisecondsSinceEpoch ~/ 1000}';
      out.writeln('  reinstall marker $marker: $stamp');
      if (!dryRun) {
        File(marker)
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('$stamp\n');
      }
    }
    return _run(['code', '--install-extension', vsixFile, '--force']);
  }

  /// Copies [from] (relative to the project) to [to]; a file that was not
  /// there before goes to [copied] (removed after packaging).
  String? _copyInto(String from, String to, List<File> copied) {
    final source = File(p.normalize(p.join(dir, from)));
    out.writeln('  copy $from -> ${p.relative(to, from: dir)}');
    if (!source.existsSync()) return '$from does not exist';
    if (dryRun) return null;
    final target = File(to);
    if (!target.existsSync()) copied.add(target);
    target.parent.createSync(recursive: true);
    source.copySync(target.path);
    _keepMode(source.path, target.path);
    return null;
  }

  // deb

  Future<String?> _deb(DebPackage deb) async {
    final version = deb.version ?? _version();
    final List<String> arches;
    if (platform != null) {
      if (!deb.architectures.contains(platform)) {
        return 'the Debian package is built for ${deb.architectures.join(', ')}, '
            'not $platform';
      }
      arches = [platform!];
    } else {
      arches = deb.architectures;
    }
    final outputDir = p.join(dir, deb.output);
    final onPath = dryRun || await _onPath('dpkg-deb');
    if (!onPath && deb.container == null) {
      return 'dpkg-deb is not on the PATH and no `container` is set';
    }
    for (final arch in arches) {
      final base = '${deb.name}_${version}_$arch';
      final staging = p.join(outputDir, base);
      out.writeln('$id: deb $base.deb');
      if (!dryRun) {
        final d = Directory(staging);
        if (d.existsSync()) d.deleteSync(recursive: true);
        Directory(p.join(staging, 'DEBIAN')).createSync(recursive: true);
        File(p.join(staging, 'DEBIAN', 'control'))
            .writeAsStringSync(debControl(deb, version, arch));
      }
      for (final copy in deb.files) {
        final values = {'arch': arch, 'version': version, 'name': deb.name};
        final from = fillPlaceholders(copy.from, values);
        final to = fillPlaceholders(
          copy.to,
          values,
        ).replaceFirst(RegExp('^/+'), '');
        out.writeln('  copy $from -> /$to');
        final source = p.normalize(p.join(dir, from));
        if (FileSystemEntity.typeSync(source) ==
            FileSystemEntityType.notFound) {
          return '$from does not exist';
        }
        if (!dryRun) _copyTree(source, p.join(staging, to));
      }
      final error = onPath
          ? await _run([
              'dpkg-deb',
              '--build',
              '--root-owner-group',
              staging,
              p.join(outputDir, '$base.deb'),
            ])
          : await _run([
              'docker',
              'run',
              '--rm',
              '-v',
              '$outputDir:/work',
              '-w',
              '/work',
              deb.container!,
              'dpkg-deb',
              '--build',
              '--root-owner-group',
              base,
              '$base.deb',
            ]);
      if (error != null) return error;
    }
    return null;
  }

  // msix

  Future<String?> _msix(MsixPackage msix) async {
    final version = _fourPart(msix.version ?? _version());
    final outputDir = p.join(dir, msix.output);
    final staging = p.join(outputDir, 'staging');
    final file = p.join(
      outputDir,
      '${msix.identity}_${version}_${msix.architecture}.msix',
    );
    out.writeln('$id: msix ${p.basename(file)}');
    if (sign) {
      if (msix.certificate == null) return '--sign needs `certificate`';
      if ((environment['TOM_MSIX_CERT_PASSWORD'] ?? '').isEmpty) {
        return '--sign needs TOM_MSIX_CERT_PASSWORD';
      }
    }
    if (!dryRun) {
      final d = Directory(staging);
      if (d.existsSync()) d.deleteSync(recursive: true);
      d.createSync(recursive: true);
      File(p.join(staging, 'AppxManifest.xml'))
          .writeAsStringSync(msixManifest(msix, version));
    }
    for (final copy in msix.files) {
      out.writeln('  copy ${copy.from} -> ${copy.to}');
      final source = p.normalize(p.join(dir, copy.from));
      if (FileSystemEntity.typeSync(source) == FileSystemEntityType.notFound) {
        return '${copy.from} does not exist';
      }
      if (!dryRun) _copyTree(source, p.join(staging, copy.to));
    }
    final error = await _run([
      'makeappx',
      'pack',
      '/o',
      '/d',
      staging,
      '/p',
      file,
    ]);
    if (error != null || !sign) return error;
    final password = environment['TOM_MSIX_CERT_PASSWORD']!;
    return _run(
      [
        'signtool',
        'sign',
        '/fd',
        'SHA256',
        '/f',
        p.join(dir, msix.certificate!),
        '/p',
        password,
        file,
      ],
      shown:
          'signtool sign /fd SHA256 /f ${msix.certificate} /p '
          '\$TOM_MSIX_CERT_PASSWORD ${p.relative(file, from: dir)}',
    );
  }

  // macos

  Future<String?> _macos(MacosPackage mac) async {
    final app = p.join(dir, mac.app);
    final zip = output != null
        ? p.normalize(p.join(dir, output!))
        : p.join(
            dir,
            mac.output ?? 'build/macos',
            '${p.basenameWithoutExtension(app)}.zip',
          );
    out.writeln('$id: macos ${p.basename(zip)}');
    if (!dryRun && !Directory(app).existsSync()) {
      return '${mac.app} does not exist';
    }
    if (!dryRun) Directory(p.dirname(zip)).createSync(recursive: true);
    Future<String?> zipIt(String to) async {
      if (!dryRun && File(to).existsSync()) File(to).deleteSync();
      return _run(['ditto', '-c', '-k', '--keepParent', app, to]);
    }

    if (!sign) return zipIt(zip);
    final signer = await _macosIdentity(mac);
    final adHoc = signer == null;
    if (adHoc) {
      out.writeln(
        '  warning: no signing identity${team == null ? '' : ' of team $team'}'
        ' in the keychain: signed ad hoc, not notarised',
      );
    }
    out.writeln('  signing with: ${signer ?? '-'}');
    var error = await _signInsideOut(app, mac, signer ?? '-', adHoc);
    error ??= await _run([
      'codesign',
      '--verify',
      '--deep',
      '--strict',
      '--verbose=2',
      app,
    ]);
    if (error != null) return error;
    if (!adHoc && mac.notarizeProfile != null) {
      error = await _notarize(app, zip, mac.notarizeProfile!, zipIt);
      if (error != null) return error;
    }
    error = await zipIt(zip);
    if (error == null) out.writeln('  written: $zip');
    return error;
  }

  /// The identity `--sign` signs with: `--identity`, else `identity:`, else
  /// the team's Developer ID Application identity in the keychain; null
  /// when there is none (ad hoc).
  Future<String?> _macosIdentity(MacosPackage mac) async {
    if (identity != null) return identity;
    if (mac.identity != null) return mac.identity;
    if (team == null) return null;
    final (code, text) = await _capture([
      'security',
      'find-identity',
      '-v',
      '-p',
      'codesigning',
    ]);
    if (code != 0) return null;
    return developerIdOfTeam(text, team!);
  }

  /// Signs [app] inside out without `--deep`: every Mach-O file of its
  /// contents but the main executable, then each nested bundle, deepest
  /// first, then the app with its entitlements.
  Future<String?> _signInsideOut(
    String app,
    MacosPackage mac,
    String signer,
    bool adHoc,
  ) async {
    Future<String?> sign(String path, {bool entitled = false}) => _run([
      'codesign',
      '--force',
      adHoc ? '--timestamp=none' : '--timestamp',
      '--options',
      'runtime',
      if (entitled && mac.entitlements != null) ...[
        '--entitlements',
        p.join(dir, mac.entitlements!),
      ],
      '--sign',
      signer,
      path,
    ]);

    if (Directory(app).existsSync()) {
      final inner = await macosBundleContents(app, _capture);
      for (final f in [...inner.machO, ...inner.bundles]) {
        final error = await sign(f);
        if (error != null) return error;
      }
    } else {
      out.writeln(
        '  (each Mach-O file but the main executable, then each nested '
        'bundle, deepest first)',
      );
    }
    return sign(app, entitled: true);
  }

  /// Notarises a zip of [app] with the keychain [profile]: on a rejection
  /// the notary log is printed and the run fails; else the app is stapled
  /// and assessed.
  Future<String?> _notarize(
    String app,
    String zip,
    String profile,
    Future<String?> Function(String to) zipIt,
  ) async {
    final upload = '$zip.upload.zip';
    var error = await zipIt(upload);
    if (error != null) return error;
    out.writeln('  notarising with profile $profile (this waits for Apple)');
    final submit = [
      'xcrun',
      'notarytool',
      'submit',
      upload,
      '--keychain-profile',
      profile,
      '--wait',
      '--output-format',
      'json',
    ];
    final (code, text) = await _capture(submit, show: true);
    if (!dryRun && File(upload).existsSync()) File(upload).deleteSync();
    if (!dryRun) {
      final result = notaryResult(text);
      if (result.status != 'Accepted') {
        if (result.id != null) {
          await _run([
            'xcrun',
            'notarytool',
            'log',
            result.id!,
            '--keychain-profile',
            profile,
          ]);
        }
        return 'notarisation: ${result.status ?? 'no result (exit $code)'}';
      }
    }
    error = await _run(['xcrun', 'stapler', 'staple', app]);
    return error ??
        await _run([
          'spctl',
          '--assess',
          '--type',
          'execute',
          '--verbose=2',
          app,
        ]);
  }

  /// Runs [command] (not in a dry run) and returns its exit code and
  /// output; [show] prints it as a step and its output too.
  Future<(int, String)> _capture(
    List<String> command, {
    bool show = false,
  }) async {
    if (show) out.writeln('  \$ ${command.join(' ')}');
    if (dryRun) return (0, '');
    final buffer = StringBuffer();
    final code = await runner(command, dir, const {}, buffer);
    if (show) out.write(buffer);
    return (code, '$buffer');
  }

  // helpers

  /// The project's version: `pubspec.yaml` (a Dart or Flutter
  /// application), else `package.json`.
  String _version() {
    final pubspec = File(p.join(dir, 'pubspec.yaml'));
    if (pubspec.existsSync()) {
      final m = RegExp(
        r'^version:\s*([^\s+]+)',
        multiLine: true,
      ).firstMatch(pubspec.readAsStringSync());
      if (m != null) return m[1]!;
    }
    final manifest = _json(p.join(dir, 'package.json'));
    return '${manifest['version'] ?? '0.0.0'}';
  }

  Future<bool> _onPath(String program) async {
    final r = await Process.run(Platform.isWindows ? 'where' : 'which', [
      program,
    ]);
    return r.exitCode == 0;
  }
}

/// The `DEBIAN/control` of [deb] for [arch].
String debControl(DebPackage deb, String version, String arch) => [
  'Package: ${deb.name}',
  'Version: $version',
  'Section: ${deb.section}',
  'Priority: ${deb.priority}',
  'Architecture: $arch',
  'Maintainer: ${deb.maintainer}',
  if (deb.depends.isNotEmpty) 'Depends: ${deb.depends.join(', ')}',
  'Description: ${deb.description}',
  '',
].join('\n');

/// The `AppxManifest.xml` of [msix].
String msixManifest(MsixPackage msix, String version) {
  String x(String s) => const HtmlEscape(HtmlEscapeMode.attribute).convert(s);
  return '''
<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
  xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
  xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
  IgnorableNamespaces="uap rescap">
  <Identity Name="${x(msix.identity)}" Publisher="${x(msix.publisher)}" Version="$version" ProcessorArchitecture="${x(msix.architecture)}" />
  <Properties>
    <DisplayName>${x(msix.displayName)}</DisplayName>
    <PublisherDisplayName>${x(msix.publisher)}</PublisherDisplayName>
    <Logo>Assets\\StoreLogo.png</Logo>
  </Properties>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.17763.0" MaxVersionTested="10.0.22621.0" />
  </Dependencies>
  <Resources>
    <Resource Language="en-us" />
  </Resources>
  <Applications>
    <Application Id="App" Executable="${x(msix.executable)}" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="${x(msix.displayName)}" Description="${x(msix.displayName)}" BackgroundColor="transparent" Square150x150Logo="Assets\\Square150x150Logo.png" Square44x44Logo="Assets\\Square44x44Logo.png" />
    </Application>
  </Applications>
  <Capabilities>
    <rescap:Capability Name="runFullTrust" />
  </Capabilities>
</Package>
''';
}

/// [version] as MSIX wants it: four numbers.
String _fourPart(String version) {
  final parts = [
    for (final s in version.split(RegExp(r'[.+-]')))
      if (int.tryParse(s) != null) s,
  ];
  while (parts.length < 4) {
    parts.add('0');
  }
  return parts.take(4).join('.');
}

Map<String, Object?> _json(String file) {
  final f = File(file);
  if (!f.existsSync()) return const {};
  final v = jsonDecode(f.readAsStringSync());
  return v is Map<String, Object?> ? v : const {};
}

/// Copies the file or folder [from] to [to].
void _copyTree(String from, String to) {
  if (FileSystemEntity.isDirectorySync(from)) {
    for (final e in Directory(from).listSync(recursive: true)) {
      if (e is! File) continue;
      final target = p.join(to, p.relative(e.path, from: from));
      File(target).parent.createSync(recursive: true);
      e.copySync(target);
      _keepMode(e.path, target);
    }
    return;
  }
  File(to).parent.createSync(recursive: true);
  File(from).copySync(to);
  _keepMode(from, to);
}

/// Gives [to] the executable bits of [from] (POSIX).
void _keepMode(String from, String to) {
  if (Platform.isWindows) return;
  final mode = File(from).statSync().mode & 0x1ff;
  if (mode & 0x49 != 0) {
    Process.runSync('chmod', [mode.toRadixString(8), to]);
  }
}

// ---------------------------------------------------------------- release

/// A release entry with the repository folder its paths are relative to.
typedef ReleaseTarget = ({ReleaseEntry entry, String folder, String file});

/// The release entries of [model]: each `buildkit_master.yaml`'s top-level
/// `release:` (its repository is the file's folder) and its `scopes:`
/// entries' (the scope's repository).
List<ReleaseTarget> releaseTargets(WorkspaceModel model) {
  final out = <ReleaseTarget>[];
  for (final c in model.workspaceConfigs) {
    final file = model.paths.join(c.file.path);
    final folder = p.dirname(file);
    for (final e in c.release.values) {
      out.add((entry: e, folder: folder, file: c.file.path));
    }
    for (final s in c.scopes) {
      for (final e in s.release.values) {
        out.add((
          entry: e,
          folder: p.normalize(p.join(folder, s.scope)),
          file: c.file.path,
        ));
      }
    }
  }
  return out;
}

/// `buildkit :release --kind KIND [NAME ...] [--repo PATH] [--allow-dirty]`:
/// publishes the release entries of that kind — those
/// named, else those of the repository `--repo` names, else those of the
/// repository holding the current folder, else every one of the kind.
class ReleaseExecutor extends CommandExecutor {
  ReleaseExecutor({
    this.out,
    this.runner = defaultCommandRunner,
    Map<String, String>? environment,
    DateTime Function()? now,
  }) : environment = environment ?? Platform.environment,
       now = now ?? DateTime.now;

  final StringSink? out;
  final CommandRunner runner;
  final Map<String, String> environment;
  final DateTime Function() now;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':release runs on the release entries of the build files',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(releaseCommandName);
    final kind = options['kind']?.toString();
    if (kind == null || !releaseKinds.contains(kind)) {
      return ToolResult.failure(
        'usage: buildkit :release --kind ${releaseKinds.join('|')} [<name> ...]',
        exitCode: 2,
      );
    }
    final suites = aptSuitesOption(options['suite']);
    if (suites != null && kind != 'apt') {
      return const ToolResult.failure(
        '--suite chooses the suites of an apt release',
        exitCode: 2,
      );
    }
    final names =
        args.commandArgs[releaseCommandName]?.positionalArgs ??
        args.positionalArgs;
    final model = await loadBuildkitModel(args);
    final problems = [
      for (final pr in model.configProblems)
        if (pr.key == 'release' ||
            pr.key.startsWith('release.') ||
            pr.key.contains('].release'))
          pr,
    ];
    for (final pr in problems) {
      sink.writeln('${pr.file}: ${pr.key}: ${pr.message}');
    }
    final all = [
      for (final t in releaseTargets(model))
        if (t.entry.kind == kind) t,
    ];
    final selected = _select(all, names, options['repo']?.toString(), args);
    if (selected.isEmpty) {
      return ToolResult.failure(
        names.isEmpty
            ? 'no $kind release entry'
            : 'no $kind release entry ${names.join(', ')}',
        exitCode: 2,
      );
    }
    final failures = <String>[];
    for (final t in selected) {
      sink.writeln(
        '${t.entry.name} ($kind, ${p.relative(t.folder, from: model.root.path)}):',
      );
      final run = _ReleaseRun(
        target: t,
        root: model.root.path,
        dryRun: args.dryRun,
        allowDirty: options['allow-dirty'] == true,
        includeSuites: suites,
        out: sink,
        runner: runner,
        environment: environment,
        now: now,
      );
      final error = await run.publish();
      if (error != null) {
        sink.writeln('  FAILED: $error');
        failures.add('${t.entry.name}: $error');
      }
    }
    if (failures.isEmpty) return const ToolResult.success();
    return ToolResult.failure(failures.join('; '));
  }

  List<ReleaseTarget> _select(
    List<ReleaseTarget> all,
    List<String> names,
    String? repo,
    CliArgs args,
  ) {
    if (names.isNotEmpty) {
      return [
        for (final t in all)
          if (names.contains(t.entry.name)) t,
      ];
    }
    final start = p.normalize(
      p.absolute(repo ?? args.root ?? Directory.current.path),
    );
    ReleaseTarget? deepestHolder;
    for (final t in all) {
      if (p.equals(t.folder, start) || p.isWithin(t.folder, start)) {
        if (deepestHolder == null ||
            t.folder.length > deepestHolder.folder.length) {
          deepestHolder = t;
        }
      }
    }
    if (deepestHolder != null) {
      return [
        for (final t in all)
          if (p.equals(t.folder, deepestHolder.folder)) t,
      ];
    }
    return repo != null ? const [] : all;
  }
}

/// One release entry published.
class _ReleaseRun {
  _ReleaseRun({
    required this.target,
    required this.root,
    required this.dryRun,
    required this.allowDirty,
    this.includeSuites,
    required this.out,
    required this.runner,
    required this.environment,
    required this.now,
  });

  final ReleaseTarget target;
  final String root;
  final bool dryRun;
  final bool allowDirty;

  /// apt: the suites the packages go into (`--suite`); null: every suite
  /// of the entry.
  final List<String>? includeSuites;
  final StringSink out;
  final CommandRunner runner;
  final Map<String, String> environment;
  final DateTime Function() now;

  ReleaseEntry get e => target.entry;
  String get folder => target.folder;

  /// Publishes the entry; the error, or null.
  Future<String?> publish() async {
    try {
      return await switch (e.kind) {
        'snapshot' => e.workspace != null ? _workspace() : _snapshot(),
        'apt' => _apt(),
        'vsix' => _vsix(),
        _ => _website(),
      };
    } on _Refused catch (r) {
      return r.message;
    }
  }

  // Commands.

  /// Runs [command] through the runner (printed first); throws on failure.
  Future<void> _run(
    List<String> command, {
    String? cwd,
    String? shown,
    bool always = false,
  }) async {
    out.writeln('  \$ ${shown ?? command.join(' ')}');
    if (dryRun && !always) return;
    final code = await runner(command, cwd ?? folder, const {}, out);
    if (code == 0) return;
    throw _Refused(
      code == 127
          ? '${command.first} is not on the PATH'
          : '`${shown ?? command.join(' ')}` exited with $code',
    );
  }

  /// A read-only git command's output; throws when it fails.
  Future<String> _git(String dir, List<String> args) async {
    final r = await Process.run('git', args, workingDirectory: dir);
    if (r.exitCode != 0) {
      throw _Refused('git ${args.join(' ')}: ${'${r.stderr}'.trim()}');
    }
    return '${r.stdout}'.trim();
  }

  Future<bool> _gitOk(String dir, List<String> args) async =>
      (await Process.run('git', args, workingDirectory: dir)).exitCode == 0;

  /// [dir]'s tracked files are committed, unless `--allow-dirty`.
  Future<void> _clean(String dir) async {
    final dirty = await _git(dir, [
      'status',
      '--porcelain',
      '--untracked-files=no',
    ]);
    if (dirty.isEmpty) return;
    if (allowDirty) {
      out.writeln('  uncommitted changes are left out (--allow-dirty)');
      return;
    }
    throw _Refused('uncommitted changes in ${_rel(dir)}:\n$dirty');
  }

  String _rel(String path) => p.relative(path, from: root);

  /// A temporary folder, removed by [_cleanup].
  Directory _temp(String what) {
    final d = Directory.systemTemp.createTempSync('buildkit_${what}_');
    _temps.add(d);
    return d;
  }

  final _temps = <Directory>[];

  void _cleanup() {
    for (final d in _temps) {
      if (d.existsSync()) d.deleteSync(recursive: true);
    }
  }

  // snapshot

  Future<String?> _workspace() async {
    await _run([
      'buildkit',
      ':skill-release',
      e.workspace!,
      if (dryRun) '--dry-run',
      if (e.allow != null) ...['--allow', e.allow!],
    ], always: true);
    return null;
  }

  Future<String?> _snapshot() async {
    final source = p.normalize(p.join(folder, e.source ?? '.'));
    if (!await _gitOk(source, ['rev-parse', '--git-dir'])) {
      return '${_rel(source)} is no git repository';
    }
    await _clean(source);
    final head = await _git(source, ['rev-parse', 'HEAD']);
    final tree = await _git(source, ['rev-parse', 'HEAD^{tree}']);
    out.writeln('  ${_rel(source)} at ${head.substring(0, 10)}');
    try {
      final export = _temp('snapshot');
      final archive = p.join(export.path, '.archive.tar');
      await _git(source, ['archive', '-o', archive, 'HEAD']);
      final untar = await Process.run('tar', [
        '-xf',
        archive,
        '-C',
        export.path,
      ]);
      File(archive).deleteSync();
      if (untar.exitCode != 0) return 'tar: ${untar.stderr}';
      await _scan(export.path);
      final fetched = await Process.run('git', [
        'fetch',
        '--quiet',
        e.url!,
        e.branch,
      ], workingDirectory: source);
      String? parent;
      if (fetched.exitCode == 0) {
        parent = await _git(source, ['rev-parse', 'FETCH_HEAD']);
        final parentTree = await _git(source, ['rev-parse', '$parent^{tree}']);
        if (parentTree == tree) {
          out.writeln(
            '  ${e.url} ${e.branch} has this tree: nothing to publish',
          );
          return null;
        }
      } else {
        out.writeln('  ${e.url} has no ${e.branch} yet: the first snapshot');
      }
      final date = now().toIso8601String().substring(0, 10);
      final message =
          'Publish ${p.basename(source)} at ${head.substring(0, 10)} ($date)\n\n'
          "A snapshot of the private repository's tree; its history is not "
          'published.';
      final commit = await _git(source, [
        'commit-tree',
        tree,
        if (parent != null) ...['-p', parent],
        '-m',
        message,
      ]);
      final count = await _git(source, [
        'rev-list',
        '--count',
        commit,
        if (parent != null) '^$parent',
      ]);
      if (count != '1') {
        return 'the snapshot commit would publish $count commits, not one';
      }
      out.writeln('  snapshot commit ${commit.substring(0, 10)}');
      await _run([
        'git',
        'push',
        e.url!,
        '$commit:refs/heads/${e.branch}',
      ], cwd: source);
      if (dryRun) out.writeln('  dry run: nothing pushed');
      return null;
    } finally {
      _cleanup();
    }
  }

  /// Refuses a tree that names the fleet or that gitleaks flags (findings
  /// matching `allow` are let through).
  Future<void> _scan(String tree) async {
    final private = RegExp(_privatePattern());
    final allow = e.allow == null ? null : RegExp(e.allow!);
    final hits = <String>[];
    for (final f in Directory(tree).listSync(recursive: true)) {
      if (f is! File) continue;
      final String text;
      try {
        text = f.readAsStringSync();
      } on FileSystemException {
        continue;
      }
      final lines = const LineSplitter().convert(text);
      for (var i = 0; i < lines.length; i++) {
        final m = private.firstMatch(lines[i]);
        if (m == null || (allow != null && allow.hasMatch(lines[i]))) continue;
        hits.add('${p.relative(f.path, from: tree)}:${i + 1}: ${m[0]}');
      }
    }
    if (hits.isNotEmpty) {
      throw _Refused(
        'fleet-private names in the tree:\n    ${hits.join('\n    ')}',
      );
    }
    out.writeln('  no fleet-private names');
    final report = p.join(_temp('gitleaks').path, 'report.json');
    await _run(
      [
        'gitleaks',
        'dir',
        tree,
        '--report-path',
        report,
        '--report-format',
        'json',
        '--exit-code',
        '0',
        '--no-banner',
      ],
      shown: 'gitleaks dir <tree>',
      always: true,
    );
    final reportFile = File(report);
    final leaks = skillReleaseLeaks(
      reportFile.existsSync() ? reportFile.readAsStringSync() : null,
      '$tree/',
      e.allow ?? '',
      const [],
    );
    if (leaks.isNotEmpty) {
      throw _Refused('gitleaks:\n    ${leaks.join('\n    ')}');
    }
    out.writeln('  gitleaks: no findings');
  }

  String _privatePattern() {
    try {
      return fleetPrivateRe(fleetLoad(root));
    } on FleetSetupMissing {
      return defaultPrivatePattern;
    }
  }

  // apt

  Future<String?> _apt() async {
    final patterns = e.debs;
    final version = patterns.any((d) => d.contains('{version}'))
        ? _version()
        : null;
    if (patterns.any((d) => d.contains('{version}')) && version == null) {
      return e.versionFile == null
          ? '`debs:` names {version}, but the entry has no `version-file:`'
          : 'no version in ${e.versionFile}';
    }
    if (version != null) out.writeln('  version $version (${e.versionFile})');
    final globs = [
      for (final d in patterns)
        version == null ? d : d.replaceAll('{version}', version),
    ];
    final debs = _globs(globs);
    if (debs.isEmpty) return 'no Debian package matches ${globs.join(', ')}';
    for (final d in debs) {
      out.writeln('  package ${p.relative(d, from: folder)}');
    }
    final home = environment['HOME'] ?? '';
    final gnupg = expandHome(
      e.gnupg ?? environment['TSM_APT_GNUPGHOME'] ?? '~/.tom/apt/gnupg',
      home,
    );
    if (!Directory(gnupg).existsSync()) {
      return 'the signing keyring $gnupg does not exist';
    }
    final included = includeSuites ?? e.suites;
    final unknown = [
      for (final s in included)
        if (!e.suites.contains(s)) s,
    ];
    if (unknown.isNotEmpty) {
      return 'no suite ${unknown.join(', ')} in the entry (its suites: '
          '${e.suites.join(', ')})';
    }
    out.writeln('  into ${included.join(', ')}');
    final origin = e.origin ?? p.basenameWithoutExtension(e.url!);
    final distributions = aptDistributions(e, origin);
    out.writeln('  conf/distributions:');
    for (final l in const LineSplitter().convert(distributions)) {
      out.writeln('    $l');
    }
    try {
      final work = _temp('apt');
      final clone = p.join(work.path, 'repo');
      final debDir = Directory(p.join(work.path, 'debs'))..createSync();
      for (final d in debs) {
        File(d).copySync(p.join(debDir.path, p.basename(d)));
      }
      await _run(
        ['git', 'clone', '--quiet', e.url!, clone],
        cwd: work.path,
        always: true,
      );
      Directory(p.join(clone, 'conf')).createSync(recursive: true);
      File(p.join(clone, 'conf', 'distributions'))
          .writeAsStringSync(distributions);
      await _run(
        [
          'docker',
          'run',
          '--rm',
          '-v',
          '$clone:/repo',
          '-v',
          '${debDir.path}:/debs:ro',
          '-v',
          '$gnupg:/gnupg-src:ro',
          'ubuntu:24.04',
          'bash',
          '-c',
          aptScript(e, origin, suites: included),
        ],
        shown:
            'docker run ubuntu:24.04 reprepro includedeb ${included.join(' ')} ...',
      );
      for (final x in e.extraFiles) {
        out.writeln('  copy ${x.from} -> ${x.to}');
        final source = p.join(folder, x.from);
        if (!File(source).existsSync()) return '${x.from} does not exist';
        if (!dryRun) _copyTree(source, p.join(clone, x.to));
      }
      if (!dryRun) File(p.join(clone, '.nojekyll')).writeAsStringSync('');
      final message =
          'Publish ${included.join(', ')} (${now().toIso8601String().substring(0, 10)})';
      await _run([
        'git',
        'checkout',
        '--quiet',
        '--orphan',
        'publish',
      ], cwd: clone);
      await _run(['git', 'add', '-A'], cwd: clone);
      await _run(['git', 'commit', '--quiet', '-m', message], cwd: clone);
      await _run([
        'git',
        'push',
        '--force',
        'origin',
        'HEAD:${e.branch}',
      ], cwd: clone);
      if (dryRun) out.writeln('  dry run: nothing published');
      return null;
    } finally {
      _cleanup();
    }
  }

  /// The files [globs] (relative to the repository folder) match.
  List<String> _globs(List<String> globs) => [
    for (final g in globs)
      for (final f in Glob(g, context: p.posix).listSync(root: folder))
        if (f is File) p.normalize(f.path),
  ]..sort();

  // vsix

  Future<String?> _vsix() async {
    final files = _globs(e.files);
    if (files.isEmpty) return 'no file matches ${e.files.join(', ')}';
    await _clean(folder);
    final head = await _git(folder, ['rev-parse', 'HEAD']);
    final ahead = await Process.run('git', [
      'rev-list',
      '--count',
      '@{u}..HEAD',
    ], workingDirectory: folder);
    if (ahead.exitCode != 0) {
      return '${_rel(folder)} follows no upstream branch';
    }
    if ('${ahead.stdout}'.trim() != '0') {
      return '${_rel(folder)} has ${'${ahead.stdout}'.trim()} unpushed commit(s)';
    }
    out.writeln('  ok ${head.substring(0, 10)}');
    final version = _version();
    final title = e.title ?? e.tag!;
    final notes = '$title at ${head.substring(0, 10)}';
    await _releaseAssets(e.tag!, title, notes, files);
    if (e.versionTag != null) {
      if (version == null) return '`version-file` gives no version';
      final tag = e.versionTag!.replaceAll('{version}', version);
      await _releaseAssets(tag, '$title $version', notes, files);
    }
    if (dryRun) out.writeln('  dry run: nothing uploaded');
    return null;
  }

  /// Creates the release [tag] of `repository` with [files], or uploads
  /// them to it (`--clobber`) when it exists.
  Future<void> _releaseAssets(
    String tag,
    String title,
    String notes,
    List<String> files,
  ) async {
    final repo = e.repository!;
    final shownFiles = files.map(_rel).join(' ');
    final exists =
        !dryRun &&
        await runner(
              ['gh', 'release', 'view', tag, '-R', repo],
              folder,
              const {},
              _NullSink(),
            ) ==
            0;
    if (dryRun) {
      out.writeln(
        '  \$ gh release create $tag -R $repo (or upload --clobber) $shownFiles',
      );
      return;
    }
    if (exists) {
      await _run([
        'gh',
        'release',
        'upload',
        tag,
        ...files,
        '-R',
        repo,
        '--clobber',
      ], shown: 'gh release upload $tag $shownFiles -R $repo --clobber');
    } else {
      await _run([
        'gh',
        'release',
        'create',
        tag,
        ...files,
        '-R',
        repo,
        '--title',
        title,
        '--notes',
        notes,
      ], shown: 'gh release create $tag $shownFiles -R $repo --title "$title"');
    }
  }

  /// The version `version-file` holds (`package.json` or `pubspec.yaml`).
  String? _version() {
    if (e.versionFile == null) return null;
    final file = p.join(folder, e.versionFile!);
    if (file.endsWith('.json')) {
      final v = _json(file)['version'];
      return v == null ? null : '$v';
    }
    final f = File(file);
    if (!f.existsSync()) return null;
    return RegExp(
      r'^version:\s*([^\s+]+)',
      multiLine: true,
    ).firstMatch(f.readAsStringSync())?[1];
  }

  // website

  Future<String?> _website() async {
    if (await _gitOk(folder, ['rev-parse', '--git-dir'])) await _clean(folder);
    for (final step in e.build) {
      await _run(
        Platform.isWindows ? ['cmd', '/c', step] : ['sh', '-c', step],
        shown: step,
      );
    }
    for (final step in e.test) {
      await _run(
        Platform.isWindows ? ['cmd', '/c', step] : ['sh', '-c', step],
        shown: step,
      );
    }
    final built = p.join(folder, e.dir!);
    if (!Directory(built).existsSync()) {
      if (dryRun) {
        out.writeln('  ${e.dir} is not built yet (the build makes it)');
      } else {
        return '${e.dir} does not exist after the build';
      }
    } else {
      final secrets = [
        for (final f in Directory(built).listSync(recursive: true))
          if (f is File &&
              _secretFile.hasMatch(p.relative(f.path, from: built)))
            p.relative(f.path, from: built),
      ];
      if (secrets.isNotEmpty) {
        return 'the built tree holds secret files: ${secrets.join(', ')}';
      }
    }
    if (!await _gitOk(folder, [
      'ls-remote',
      '--exit-code',
      '--heads',
      e.url!,
    ])) {
      out.writeln('  ${e.url} has no branch yet');
    }
    try {
      final String clone;
      if (e.clone != null) {
        clone = p.join(folder, e.clone!);
        if (!Directory(clone).existsSync()) {
          await _run(['git', 'clone', '--quiet', e.url!, clone], always: true);
        } else {
          await _run(
            ['git', 'fetch', '--quiet', 'origin'],
            cwd: clone,
            always: true,
          );
        }
      } else {
        clone = p.join(_temp('website').path, 'site');
        await _run(['git', 'clone', '--quiet', e.url!, clone], always: true);
      }
      final hasBranch = await _gitOk(clone, [
        'rev-parse',
        '--verify',
        'origin/${e.branch}',
      ]);
      if (hasBranch) {
        await _run(
          ['git', 'checkout', '--quiet', '-B', e.branch, 'origin/${e.branch}'],
          cwd: clone,
          always: true,
        );
      }
      if (!Directory(built).existsSync()) return null;
      out.writeln(
        '  sync ${e.dir} -> ${e.url} (keeping ${['.git', ...e.keep].join(', ')})',
      );
      if (dryRun) {
        out.writeln('  dry run: nothing pushed');
        return null;
      }
      for (final entry in Directory(clone).listSync()) {
        final name = p.basename(entry.path);
        if (name == '.git' || e.keep.contains(name)) continue;
        entry.deleteSync(recursive: true);
      }
      _copyTree(built, clone);
      await _run(['git', 'add', '-A'], cwd: clone);
      if (await _gitOk(clone, ['diff', '--cached', '--quiet'])) {
        out.writeln('  the site is unchanged: nothing to publish');
        return null;
      }
      final head = await _gitOk(folder, ['rev-parse', '--git-dir'])
          ? (await _git(folder, ['rev-parse', 'HEAD'])).substring(0, 10)
          : 'the working tree';
      await _run([
        'git',
        'commit',
        '--quiet',
        '-m',
        'Publish the website at $head',
      ], cwd: clone);
      await _run(['git', 'push', 'origin', 'HEAD:${e.branch}'], cwd: clone);
      return null;
    } finally {
      _cleanup();
    }
  }
}

/// The suites `--suite` names ([raw] comma-separated, repeated or a
/// list); null when it was not given.
List<String>? aptSuitesOption(Object? raw) {
  if (raw == null) return null;
  final parts = raw is List ? raw.map((x) => '$x') : ['$raw'];
  final suites = [
    for (final part in parts)
      for (final s in part.split(','))
        if (s.trim().isNotEmpty) s.trim(),
  ];
  return suites.isEmpty ? null : suites;
}

/// The reprepro `conf/distributions` of an APT release entry: every suite
/// of the entry, whichever the packages go into, so `deleteunreferenced`
/// never drops another suite's files; each suite's Description is the
/// entry's with `{suite}` replaced (the origin without one).
String aptDistributions(ReleaseEntry e, String origin) => [
  for (final suite in e.suites) ...[
    'Origin: $origin',
    'Label: $origin',
    'Suite: $suite',
    'Codename: $suite',
    'Architectures: ${e.architectures.join(' ')}',
    'Components: main',
    'Description: ${e.suiteDescription(suite, fallback: origin)}',
    'SignWith: ${e.key}',
    '',
  ],
].join('\n');

/// The script the APT release runs in its container: reprepro and gnupg
/// installed, the keyring copied in (without an agent's sockets `S.*`, which
/// do not work across a bind mount, and macOS `._` files), each package
/// included into [suites] (default every suite of the entry), the public key
/// exported as `<key-name>.gpg` / `.asc` (default the origin).
String aptScript(ReleaseEntry e, String origin, {List<String>? suites}) => [
  'set -e',
  'export DEBIAN_FRONTEND=noninteractive',
  'apt-get update -qq',
  'apt-get install -y -qq reprepro gnupg >/dev/null',
  'mkdir -p /root/.gnupg',
  "tar -C /gnupg-src --exclude='S.*' --exclude='._*' -cf - . | tar -C /root/.gnupg --no-same-owner -xf -",
  'chmod -R go-rwx /root/.gnupg',
  for (final suite in suites ?? e.suites)
    'reprepro -b /repo includedeb $suite /debs/*.deb',
  'reprepro -b /repo export',
  'reprepro -b /repo deleteunreferenced',
  "gpg --batch --export ${e.key} > '/repo/${e.keyName ?? origin}.gpg'",
  "gpg --batch --armor --export ${e.key} > '/repo/${e.keyName ?? origin}.asc'",
].join('\n');

class _Refused implements Exception {
  const _Refused(this.message);
  final String message;
}

class _NullSink implements StringSink {
  @override
  void write(Object? object) {}
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {}
  @override
  void writeCharCode(int charCode) {}
  @override
  void writeln([Object? object = '']) {}
}

/// The `Developer ID Application: ... (<team>)` identity of [team] in the
/// output of `security find-identity -v -p codesigning`, or null.
String? developerIdOfTeam(String findIdentity, String team) {
  final m = RegExp(
    '"(Developer ID Application: .* \\(${RegExp.escape(team)}\\))"',
  ).firstMatch(findIdentity);
  return m?[1];
}

/// The `status` and `id` of `xcrun notarytool submit --output-format json`.
({String? status, String? id}) notaryResult(String output) {
  final start = output.indexOf('{');
  final end = output.lastIndexOf('}');
  if (start < 0 || end < start) return (status: null, id: null);
  try {
    final json = jsonDecode(output.substring(start, end + 1));
    if (json is! Map) return (status: null, id: null);
    return (status: json['status'] as String?, id: json['id'] as String?);
  } on FormatException {
    return (status: null, id: null);
  }
}

/// Whether [bytes] (a file's first eight) start a Mach-O file: a thin
/// image of either byte order, or a universal (fat) one (`0xcafebabe`
/// followed by a small architecture count, which a Java class file's
/// version is not).
bool isMachO(List<int> bytes) {
  if (bytes.length < 8) return false;
  int word(int at) =>
      (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) |
      bytes[at + 3];
  final magic = word(0);
  const thin = {0xfeedface, 0xfeedfacf, 0xcefaedfe, 0xcffaedfe};
  if (thin.contains(magic)) return true;
  if (magic == 0xcafebabe || magic == 0xcafebabf) return word(4) < 40;
  return false;
}

/// What an app bundle holds to sign before the app itself: [machO], its
/// Mach-O files but the main executable, and [bundles], its nested
/// `.framework`, `.bundle`, `.xpc` and `.app` folders, deepest first.
/// Symbolic links are not followed (a framework's `Versions/Current`).
Future<({List<String> machO, List<String> bundles})> macosBundleContents(
  String app,
  Future<(int, String)> Function(List<String> command) capture,
) async {
  final contents = Directory(p.join(app, 'Contents'));
  final main = await _mainExecutable(app, capture);
  final machO = <String>[];
  final bundles = <String>[];
  const bundleExtensions = {'.framework', '.bundle', '.xpc', '.app'};
  if (!contents.existsSync()) return (machO: machO, bundles: bundles);
  for (final e in contents.listSync(recursive: true, followLinks: false)) {
    if (e is Directory && bundleExtensions.contains(p.extension(e.path))) {
      bundles.add(e.path);
    } else if (e is File && (main == null || !p.equals(e.path, main))) {
      final handle = e.openSync();
      try {
        if (isMachO(handle.readSync(8))) machO.add(e.path);
      } finally {
        handle.closeSync();
      }
    }
  }
  machO.sort();
  bundles.sort((a, b) {
    final depth = p.split(b).length.compareTo(p.split(a).length);
    return depth != 0 ? depth : a.compareTo(b);
  });
  return (machO: machO, bundles: bundles);
}

/// The app's main executable (`CFBundleExecutable` of its `Info.plist`,
/// read as XML or through `plutil`), or null.
Future<String?> _mainExecutable(
  String app,
  Future<(int, String)> Function(List<String> command) capture,
) async {
  final plist = File(p.join(app, 'Contents', 'Info.plist'));
  if (!plist.existsSync()) return null;
  String? name;
  try {
    name = RegExp(
      r'<key>CFBundleExecutable</key>\s*<string>([^<]+)</string>',
    ).firstMatch(plist.readAsStringSync())?[1];
  } on FileSystemException {
    name = null;
  }
  if (name == null) {
    final (code, text) = await capture([
      'plutil',
      '-extract',
      'CFBundleExecutable',
      'raw',
      '-o',
      '-',
      plist.path,
    ]);
    if (code == 0 && text.trim().isNotEmpty) name = text.trim();
  }
  return name == null ? null : p.join(app, 'Contents', 'MacOS', name);
}
