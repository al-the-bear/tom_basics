/// `buildkit :bundle-native`: the native binaries a project's
/// `bundle-native:` declares, placed inside its macOS application bundle
/// from the binaries layer (the tom_binaries clone). An Xcode Run Script
/// phase calls it with its build settings in the environment
/// (`CONFIGURATION`, `TARGET_BUILD_DIR`, `WRAPPER_NAME`, `PROJECT_DIR`).
///
/// - **When.** Release and Profile builds bundle; Debug only with `debug:
///   true`. `TOM_BUNDLE_NATIVE_BINARIES` overrides: `YES` / `yes` / `1`
///   always, `NO` / `no` / `0` never.
/// - **From where.** `TOM_BINARIES_ROOT`, else the parent of
///   `TOM_BINARY_PATH`, else the section's `root:` (relative to the
///   project), else the workspace's repository of kind `binaries`.
/// - **Missing binaries** fail the run before anything is copied, naming
///   them and the two remedies.
/// - **Signed files** are copied to a new file beside their place, signed
///   ad hoc (`codesign --force --sign - --identifier <id>`) and renamed into
///   place: overwriting a signed executable in place leaves the kernel's
///   cached signature stale, and later starts of it hang.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'package_release_executors.dart'
    show CommandRunner, defaultCommandRunner, hostVsixTarget;
import 'profile_executors.dart' show loadBuildkitModel, pickConfiguredProject;

const String bundleNativeCommandName = 'bundle-native';

/// What `TOM_BUNDLE_NATIVE_BINARIES` says: true (always), false (never) or
/// null (the configuration decides).
bool? bundleOverride(String? value) => switch (value) {
  'YES' || 'yes' || '1' => true,
  'NO' || 'no' || '0' => false,
  _ => null,
};

/// The binaries layer: `TOM_BINARIES_ROOT`, else the parent of
/// `TOM_BINARY_PATH`, else [configured] (relative to [projectDir]), else
/// [fallback]; null when none names one.
String? binariesRoot(
  Map<String, String> env, {
  required String projectDir,
  String? configured,
  String? fallback,
}) {
  final explicit = env['TOM_BINARIES_ROOT'];
  if (explicit != null && explicit.isNotEmpty) return explicit;
  final binaryPath = env['TOM_BINARY_PATH'];
  if (binaryPath != null && binaryPath.isNotEmpty) {
    return p.dirname(p.normalize(binaryPath));
  }
  if (configured != null) return p.normalize(p.join(projectDir, configured));
  return fallback;
}

/// The workspace's repository of kind `binaries` nearest to [projectDir]
/// (the longest common path), or null.
String? workspaceBinaries(WorkspaceModel model, String projectDir) {
  String? best;
  var bestShared = -1;
  for (final r in model.repositories) {
    if (r.entry?.kind != RepoKind.binaries) continue;
    final a = p.split(r.absolutePath), b = p.split(projectDir);
    var shared = 0;
    while (shared < a.length && shared < b.length && a[shared] == b[shared]) {
      shared++;
    }
    if (shared > bestShared) {
      bestShared = shared;
      best = r.absolutePath;
    }
  }
  return best;
}

/// One `:bundle-native` run: [config] placed from [root] into [app].
class BundleNativeRun {
  BundleNativeRun({
    required this.config,
    required this.root,
    required this.app,
    required this.platform,
    required this.out,
    this.runner = defaultCommandRunner,
    this.dryRun = false,
    this.canSign = true,
  });

  final BundleNativeConfig config;
  final String root;
  final String app;

  /// The binaries platform `{platform}` stands for (`darwin-arm64`).
  final String platform;
  final StringSink out;

  /// Runs `codesign`.
  final CommandRunner runner;
  final bool dryRun;

  /// Whether `codesign` is there (macOS).
  final bool canSign;

  String source(BundleNativeFile f) =>
      p.join(root, f.from.replaceAll('{platform}', platform));

  /// The required sources that are not there.
  List<String> missing() => [
    for (final f in config.files)
      if (!f.optional && !_exists(source(f))) source(f),
  ];

  static bool _exists(String path) =>
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

  /// Places every file; null when all are placed, else why not.
  Future<String?> place() async {
    final gone = missing();
    if (gone.isNotEmpty) {
      out
        ..writeln(
          'error: bundle-native: missing in the binaries layer ($root): '
          '${gone.join(' ')}',
        )
        ..writeln(
          'error: bundle-native: set TOM_BINARIES_ROOT to the tom_binaries '
          'clone, or TOM_BUNDLE_NATIVE_BINARIES=NO to build without them',
        );
      return 'missing in the binaries layer: ${gone.join(', ')}';
    }
    if (!canSign && config.files.any((f) => f.sign != null)) {
      return 'signing needs codesign (macOS)';
    }
    final emptied = <String>{};
    var placed = 0;
    for (final f in config.files) {
      final src = source(f);
      final dest = p.join(app, f.to);
      if (f.fresh && emptied.add(dest)) {
        out.writeln('  empty  ${f.to}');
        if (!dryRun && Directory(dest).existsSync()) {
          Directory(dest).deleteSync(recursive: true);
        }
      }
      if (!_exists(src)) {
        out.writeln('  skip   ${f.from} (not there, optional)');
        continue;
      }
      if (!dryRun) Directory(dest).createSync(recursive: true);
      final error = f.sign != null
          ? await _installSigned(src, dest, f.sign!)
          : _copy(src, dest);
      if (error != null) return error;
      placed++;
    }
    out.writeln(
      'bundle-native: ${dryRun ? 'would place' : 'placed'} $placed '
      'file(s) from $root into $app',
    );
    return null;
  }

  /// `src` copied to a new file in [dest], signed ad hoc as [identifier]
  /// and renamed into place.
  Future<String?> _installSigned(
    String src,
    String dest,
    String identifier,
  ) async {
    final name = p.basename(src);
    final target = p.join(dest, name);
    final tmp = p.join(dest, '.$name.bundling.$pid');
    out.writeln('  sign   ${p.relative(target, from: app)} ($identifier)');
    if (dryRun) return null;
    final tmpFile = File(tmp);
    if (tmpFile.existsSync()) tmpFile.deleteSync();
    _copyFile(File(src), tmp);
    if (!Platform.isWindows) Process.runSync('chmod', ['755', tmp]);
    final code = await runner(
      ['codesign', '--force', '--sign', '-', '--identifier', identifier, tmp],
      dest,
      const {},
      out,
    );
    if (code != 0) {
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      return 'codesign of $name exited $code';
    }
    tmpFile.renameSync(target);
    return null;
  }

  /// [src] (a file, or a folder's contents) copied into [dest], times kept.
  String? _copy(String src, String dest) {
    if (src.endsWith('/') || FileSystemEntity.isDirectorySync(src)) {
      out.writeln('  copy   ${p.relative(dest, from: app)}/ (contents)');
      if (!dryRun) _copyTree(Directory(src), dest);
      return null;
    }
    final target = p.join(dest, p.basename(src));
    out.writeln('  copy   ${p.relative(target, from: app)}');
    if (!dryRun) _copyFile(File(src), target);
    return null;
  }

  static void _copyFile(File src, String target) {
    src.copySync(target);
    File(target).setLastModifiedSync(src.lastModifiedSync());
  }

  static void _copyTree(Directory src, String dest) {
    for (final e in src.listSync(followLinks: false)) {
      final target = p.join(dest, p.basename(e.path));
      if (e is Directory) {
        Directory(target).createSync(recursive: true);
        _copyTree(e, target);
      } else if (e is File) {
        _copyFile(e, target);
      }
    }
  }
}

/// `buildkit :bundle-native`.
class BundleNativeExecutor extends CommandExecutor {
  BundleNativeExecutor({
    this.out,
    this.runner = defaultCommandRunner,
    Map<String, String>? environment,
    bool? canSign,
  }) : environment = environment ?? Platform.environment,
       canSign = canSign ?? Platform.isMacOS;

  final StringSink? out;
  final CommandRunner runner;
  final Map<String, String> environment;
  final bool canSign;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':bundle-native bundles one project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(bundleNativeCommandName);
    final override = bundleOverride(environment['TOM_BUNDLE_NATIVE_BINARIES']);
    if (override == false) {
      sink.writeln(
        'bundle-native: skipped (TOM_BUNDLE_NATIVE_BINARIES='
        '${environment['TOM_BUNDLE_NATIVE_BINARIES']})',
      );
      return const ToolResult.success();
    }
    final model = await loadBuildkitModel(args);
    var found = pickConfiguredProject(
      model,
      args,
      (c) => c.bundleNative != null,
      'a bundle-native: section',
    );
    final projectDir = environment['PROJECT_DIR'];
    if (found.error != null &&
        args.projectPatterns.isEmpty &&
        projectDir != null &&
        projectDir.isNotEmpty) {
      // The Xcode project's folder lies inside the project.
      final here = model.projectAt(p.normalize(p.absolute(projectDir)));
      final config = here == null ? null : model.projectConfig(here);
      if (config?.bundleNative != null) {
        found = (project: here, config: config, error: null);
      }
    }
    if (found.error != null) {
      return _fail(sink, found.error!, 2);
    }
    final config = found.config!.bundleNative!;
    final configuration =
        options['configuration']?.toString() ?? environment['CONFIGURATION'];
    if (override == null) {
      if (configuration == null || configuration.isEmpty) {
        return _fail(
          sink,
          'no build configuration: CONFIGURATION (Xcode) or --configuration',
          2,
        );
      }
      if (configuration == 'Debug' && !config.debug) {
        sink.writeln(
          'bundle-native: skipped for Debug (set '
          'TOM_BUNDLE_NATIVE_BINARIES=YES to bundle)',
        );
        return const ToolResult.success();
      }
    }
    final app = options['app']?.toString() ?? _appFromXcode();
    if (app == null) {
      return _fail(
        sink,
        'no application bundle: --app, or TARGET_BUILD_DIR and WRAPPER_NAME '
        '(Xcode)',
        2,
      );
    }
    final projectPath = found.project!.absolutePath;
    final root = binariesRoot(
      environment,
      projectDir: projectPath,
      configured: config.root,
      fallback: workspaceBinaries(model, projectPath),
    );
    if (root == null) {
      return _fail(
        sink,
        'no binaries layer: TOM_BINARIES_ROOT, TOM_BINARY_PATH, `root:` or '
        'a repository of kind binaries',
        2,
      );
    }
    final run = BundleNativeRun(
      config: config,
      root: root,
      app: p.normalize(p.absolute(app)),
      platform: options['platform']?.toString() ?? hostVsixTarget,
      out: sink,
      runner: runner,
      dryRun: args.dryRun,
      canSign: canSign,
    );
    final error = await run.place();
    if (error == null) return const ToolResult.success();
    // The missing binaries are reported already, with their remedies.
    if (!error.startsWith('missing in')) {
      sink.writeln('error: bundle-native: $error');
    }
    return ToolResult.failure(error);
  }

  /// [message] as an `error:` line (Xcode lists it) and the failure.
  static ToolResult _fail(StringSink sink, String message, int code) {
    sink.writeln('error: bundle-native: $message');
    return ToolResult.failure(message, exitCode: code);
  }

  String? _appFromXcode() {
    final dir = environment['TARGET_BUILD_DIR'];
    final name = environment['WRAPPER_NAME'];
    if (dir == null || dir.isEmpty || name == null || name.isEmpty) {
      return null;
    }
    return p.join(dir, name);
  }
}
