/// The compile cache of the projects' own programs (`tools:` of a
/// `buildkit.yaml`): each is compiled AOT on first use into a folder the
/// build tools own (no PATH entry) and compiled again when its sources, its
/// pubspec or its lock change. `buildkit :tool` and testkit's custom testers
/// share it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../config/project_tools.dart';

/// The cache's folder below a workspace folder.
const toolCacheFolder = '.dart_tool/buildkit/tools';

/// A program that could not be compiled (or its package not resolved): the
/// tool and the compiler's last lines.
class ToolCacheException implements Exception {
  ToolCacheException(this.tool, this.message);

  final String tool;
  final String message;

  @override
  String toString() => '$tool: $message';
}

/// A compiled program.
class CompiledTool {
  const CompiledTool({
    required this.binary,
    required this.key,
    required this.compiled,
    this.duration = Duration.zero,
  });

  /// The executable, absolute.
  final String binary;

  /// The sources' hash it was compiled from.
  final String key;

  /// Whether this call compiled it (false: it came from the cache).
  final bool compiled;

  /// How long compiling took.
  final Duration duration;
}

/// The compile cache under [folder] (a workspace folder's
/// [toolCacheFolder]).
class ToolCache {
  ToolCache(this.folder, {this.dart = 'dart'});

  /// The cache folder, absolute.
  final String folder;

  /// The `dart` executable compiling the programs.
  final String dart;

  /// Where [tool] of the project [projectId] is kept.
  String binaryOf(String projectId, ProjectTool tool) => p.join(
    folder,
    projectId,
    tool.name,
    Platform.isWindows ? '${tool.name}.exe' : tool.name,
  );

  /// [tool] of the project in [projectDir] ([projectId] names its cache
  /// entry), compiled when it is not in the cache or its key changed, or
  /// when [force].
  Future<CompiledTool> ensure({
    required String projectDir,
    required String projectId,
    required ProjectTool tool,
    bool force = false,
    void Function(String message)? log,
  }) async {
    final entry = File(p.join(projectDir, tool.entry));
    if (!entry.existsSync()) {
      throw ToolCacheException(tool.name, '${tool.entry} does not exist');
    }
    await _resolve(projectDir, tool, log);
    final key = keyOf(projectDir, tool);
    final binary = binaryOf(projectId, tool);
    final keyFile = File('$binary.key');
    if (!force &&
        File(binary).existsSync() &&
        keyFile.existsSync() &&
        keyFile.readAsStringSync() == key) {
      return CompiledTool(binary: binary, key: key, compiled: false);
    }
    log?.call('compiling ${tool.name} (${tool.entry}) ...');
    final watch = Stopwatch()..start();
    Directory(p.dirname(binary)).createSync(recursive: true);
    final temporary = '$binary.$pid.tmp';
    final result = await Process.run(dart, [
      'compile',
      'exe',
      tool.entry,
      '-o',
      temporary,
    ], workingDirectory: projectDir);
    if (result.exitCode != 0) {
      final tmp = File(temporary);
      if (tmp.existsSync()) tmp.deleteSync();
      throw ToolCacheException(
        tool.name,
        'dart compile exe ${tool.entry} failed (exit ${result.exitCode}):\n'
        '${_tail('${result.stdout}\n${result.stderr}')}',
      );
    }
    // The binary and then its key: a key never names a binary it is not.
    File(temporary).renameSync(binary);
    keyFile.writeAsStringSync(key);
    return CompiledTool(
      binary: binary,
      key: key,
      compiled: true,
      duration: watch.elapsed,
    );
  }

  /// The hash of everything the compiled program depends on: the Dart SDK,
  /// the entry point, `pubspec.yaml`, `pubspec.lock`, and every `.dart` file
  /// under `lib/`, `bin/`, `tool/` (and the entry's folder) of the project
  /// and of its path dependencies.
  String keyOf(String projectDir, ProjectTool tool) {
    final parts = <String>['sdk ${Platform.version}', 'entry ${tool.entry}'];
    void file(String label, File f) {
      if (!f.existsSync()) return;
      parts.add('$label ${sha256.convert(f.readAsBytesSync())}');
    }

    file('pubspec.yaml', File(p.join(projectDir, 'pubspec.yaml')));
    file('pubspec.lock', File(p.join(projectDir, 'pubspec.lock')));
    final roots = <String>{
      p.normalize(p.absolute(projectDir)),
      ..._pathDependencies(projectDir),
    };
    for (final root in roots.toList()..sort()) {
      final folders = {
        'lib',
        'bin',
        'tool',
        if (root == p.normalize(p.absolute(projectDir))) p.dirname(tool.entry),
      };
      for (final folder in folders.toList()..sort()) {
        final dir = Directory(p.join(root, folder));
        if (!dir.existsSync()) continue;
        final files =
            dir
                .listSync(recursive: true, followLinks: false)
                .whereType<File>()
                .where((f) => f.path.endsWith('.dart'))
                .toList()
              ..sort((a, b) => a.path.compareTo(b.path));
        for (final f in files) {
          file(p.relative(f.path, from: root), f);
        }
      }
    }
    return sha256.convert(utf8.encode(parts.join('\n'))).toString();
  }

  /// The folders of the project's path dependencies (from its resolved
  /// package configuration): their sources are not in the pub cache, so a
  /// change to them must recompile.
  static List<String> _pathDependencies(String projectDir) {
    final config = File(
      p.join(projectDir, '.dart_tool', 'package_config.json'),
    );
    if (!config.existsSync()) return const [];
    final Object? json;
    try {
      json = jsonDecode(config.readAsStringSync());
    } on FormatException {
      return const [];
    }
    final packages = json is Map ? json['packages'] : null;
    if (packages is! List) return const [];
    final out = <String>[];
    for (final pkg in packages) {
      if (pkg is! Map) continue;
      final rootUri = '${pkg['rootUri']}';
      // Hosted and SDK packages are absolute file URIs into the pub cache or
      // the SDK; a path dependency is relative to .dart_tool/.
      if (rootUri.startsWith('file:') || rootUri == '../') continue;
      out.add(
        p.normalize(p.join(projectDir, '.dart_tool', Uri.decodeFull(rootUri))),
      );
    }
    return out;
  }

  /// Runs `dart pub get` when the project has no resolved package
  /// configuration yet.
  Future<void> _resolve(
    String projectDir,
    ProjectTool tool,
    void Function(String)? log,
  ) async {
    final config = File(
      p.join(projectDir, '.dart_tool', 'package_config.json'),
    );
    if (config.existsSync()) return;
    log?.call('resolving ${p.basename(projectDir)} (dart pub get) ...');
    final result = await Process.run(dart, [
      'pub',
      'get',
    ], workingDirectory: projectDir);
    if (result.exitCode != 0) {
      throw ToolCacheException(
        tool.name,
        'dart pub get failed (exit ${result.exitCode}):\n'
        '${_tail('${result.stdout}\n${result.stderr}')}',
      );
    }
  }

  static String _tail(String text) {
    final lines = text.trim().split('\n');
    return lines.skip(lines.length > 20 ? lines.length - 20 : 0).join('\n');
  }
}
