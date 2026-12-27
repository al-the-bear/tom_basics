/// `buildkit :doctor`: the pub cache and the package configs that read it,
/// checked for the damage that keeps costing detours (the workspace
/// guideline `dart/pub_cache_troubleshooting.md`).
///
/// The pub cache has lost package content more than once, and every
/// occurrence presents as a defect somewhere else: a package whose folder is
/// gone reads as a broken test harness, a stale resolution as an API break in
/// an unrelated library. Two views answer it in seconds:
///
/// - **the cache:** every hosted package folder of `$PUB_CACHE` (default
///   `~/.pub-cache`) that is empty, or has content but no `pubspec.yaml`
///   (the shape that aborts `dart test` before a test runs: pub treats the
///   folder's existence as "installed"). Leftovers of interrupted
///   extractions in `_temp/` are counted, and are harmless;
/// - **the consumers:** every `.dart_tool/package_config.json` under the
///   walk that names a package root which is gone, or which has no
///   `pubspec.yaml`. A package folder that is gone entirely is invisible in
///   the cache; its damage lives in the configs that still name it.
///
/// It reports and never repairs: the repair is `dart pub get` in the project
/// named (a folder without a pubspec deleted first), or `dart pub cache
/// repair`. It is no timestamp check: `pub get` rewrites neither the config
/// nor the lock when the resolution is unchanged, so "pubspec newer than the
/// config" would report a project forever.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String doctorCommandName = 'doctor';

/// One damaged cache package or package root.
class DoctorFinding {
  const DoctorFinding(this.name, this.path, this.reason);

  /// The package name (a cache folder's name, `<package>-<version>`).
  final String name;
  final String path;
  final String reason;
}

/// What the cache holds.
class PubCacheReport {
  const PubCacheReport({
    required this.hosted,
    required this.total,
    required this.damaged,
    required this.temps,
  });

  /// `<cache>/hosted/pub.dev`.
  final String hosted;
  final int total;
  final List<DoctorFinding> damaged;

  /// Leftovers of interrupted extractions under `<cache>/_temp`.
  final int temps;
}

/// The pub cache of [environment] (`PUB_CACHE`, else `~/.pub-cache`, on
/// Windows `%LOCALAPPDATA%\Pub\Cache`).
String pubCacheFolder(Map<String, String> environment) {
  final named = environment['PUB_CACHE'];
  if (named != null && named.isNotEmpty) return named;
  if (Platform.isWindows) {
    final local = environment['LOCALAPPDATA'] ?? '';
    return p.join(local, 'Pub', 'Cache');
  }
  return p.join(environment['HOME'] ?? '', '.pub-cache');
}

/// The damage in the hosted cache under [cache]; null when it has no hosted
/// cache to check.
PubCacheReport? checkPubCache(String cache) {
  final hosted = p.join(cache, 'hosted', 'pub.dev');
  final dir = Directory(hosted);
  if (!dir.existsSync()) return null;
  final damaged = <DoctorFinding>[];
  var total = 0;
  final folders =
      dir.listSync(followLinks: false).whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final folder in folders) {
    final name = p.basename(folder.path);
    // A hidden folder (pub's own `.cache`) is no package.
    if (name.startsWith('.')) continue;
    total++;
    // Emptiness first: an empty folder has no pubspec either, and "the
    // content went" says more than "one file went".
    if (folder.listSync(followLinks: false).isEmpty) {
      damaged.add(DoctorFinding(name, folder.path, 'directory is empty'));
    } else if (!File(p.join(folder.path, 'pubspec.yaml')).existsSync()) {
      damaged.add(DoctorFinding(name, folder.path, 'no pubspec.yaml'));
    }
  }
  final temp = Directory(p.join(cache, '_temp'));
  final temps = temp.existsSync()
      ? temp.listSync(followLinks: false).length
      : 0;
  return PubCacheReport(
    hosted: hosted,
    total: total,
    damaged: damaged,
    temps: temps,
  );
}

/// Folders a package-config walk does not enter; [_skipAtRoot] only at the
/// walk's root (the AI state and the scratch folder).
const _skipDirs = {'.git', 'node_modules', 'build', '.dart_tool'};
const _skipAtRoot = {'_ai', 'ztmp'};

/// Every `.dart_tool/package_config.json` under [root], symlinks not
/// followed.
List<String> packageConfigs(String root) {
  final found = <String>[];
  void walk(Directory dir, bool atRoot) {
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    final config = File(p.join(dir.path, '.dart_tool', 'package_config.json'));
    if (config.existsSync()) found.add(config.path);
    for (final e in entries) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      if (_skipDirs.contains(name) || (atRoot && _skipAtRoot.contains(name))) {
        continue;
      }
      walk(e, false);
    }
  }

  walk(Directory(root), true);
  found.sort();
  return found;
}

/// A package's root folder as the package_config specification resolves
/// it: a `file:` URI as a path ([windows]: drive letters without the
/// leading slash), a relative URI against the config's own folder.
String packageRootPath(String configDir, String rootUri, {bool? windows}) {
  final win = windows ?? Platform.isWindows;
  if (rootUri.startsWith('file:')) {
    // toFilePath, not the URI's path: `file:///C:/Users/x` has the path
    // `/C:/Users/x`, which is no Windows path (every root read as gone on
    // legiondary01).
    return Uri.parse(rootUri).toFilePath(windows: win);
  }
  final ctx = win ? p.windows : p.posix;
  return ctx.normalize(ctx.join(configDir, Uri.decodeComponent(rootUri)));
}

/// The package roots [config] names that are gone or have no pubspec; one
/// `unreadable config` finding for a config that does not read.
List<DoctorFinding> packageConfigProblems(String config) {
  Object? data;
  try {
    data = jsonDecode(File(config).readAsStringSync());
  } on Object catch (e) {
    return [DoctorFinding('-', config, 'unreadable config: $e')];
  }
  final found = <DoctorFinding>[];
  final dir = p.dirname(config);
  final packages = data is Map ? data['packages'] : null;
  if (packages is! List) return found;
  for (final entry in packages) {
    if (entry is! Map) continue;
    final name = entry['name'];
    final uri = entry['rootUri'];
    if (name is! String || uri is! String) continue;
    final path = packageRootPath(dir, uri);
    if (!Directory(path).existsSync()) {
      found.add(DoctorFinding(name, path, 'gone'));
    } else if (!File(p.join(path, 'pubspec.yaml')).existsSync()) {
      found.add(
        DoctorFinding(name, path, 'no pubspec.yaml — delete it, then pub get'),
      );
    }
  }
  return found;
}

/// Runs `:doctor`: both views, one report. Exit 0 healthy, 1 damage found,
/// 2 when the cache could not be checked and nothing else is damaged.
class DoctorExecutor extends CommandExecutor {
  DoctorExecutor({this.out, this.environment});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// The environment the cache is found in (tests); default the process's.
  final Map<String, String>? environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':doctor walks the tree itself (--path narrows it)',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final o = args.optionsFor(doctorCommandName);
    final quiet = o['quiet'] == true;
    final summary = o['summary'] == true;
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final named = o['path'];
    final walkRoot = named is String && named.isNotEmpty
        ? p.normalize(p.absolute(start, named))
        : (findWorkspaceRootOrNull(start) ?? start);
    void say(String line) {
      if (!quiet) sink.writeln(line);
    }

    // The cache.
    final cache = pubCacheFolder(environment ?? Platform.environment);
    final report = checkPubCache(cache);
    var damaged = false;
    var notMeasured = false;
    if (report == null) {
      sink.writeln(
        'doctor: no hosted cache at ${p.join(cache, 'hosted', 'pub.dev')} '
        '- the cache is not checked',
      );
      notMeasured = true;
    } else {
      say('doctor: pub cache ${report.hosted}: ${report.total} package(s)');
      if (report.temps > 0) {
        say(
          '  _temp leftovers: ${report.temps} (harmless — interrupted '
          'extractions, safe to delete)',
        );
      }
      if (report.damaged.isNotEmpty) {
        damaged = true;
        sink.writeln(
          'doctor: ${report.damaged.length} damaged cache package(s) of '
          '${report.total}',
        );
        for (final f in report.damaged) {
          sink.writeln('  ${f.name} — ${f.reason}');
        }
      }
    }

    // The package configs.
    final configs = packageConfigs(walkRoot);
    final broken = <String, List<DoctorFinding>>{};
    for (final config in configs) {
      final found = packageConfigProblems(config);
      if (found.isNotEmpty) {
        broken[p.relative(p.dirname(p.dirname(config)), from: walkRoot)] =
            found;
      }
    }
    say('doctor: ${configs.length} package config(s) under $walkRoot');
    if (broken.isNotEmpty) {
      damaged = true;
      sink.writeln(
        'doctor: ${broken.length} of ${configs.length} name a package root '
        'that is missing or damaged',
      );
      if (summary) {
        final counts = <String, int>{};
        for (final found in broken.values) {
          for (final f in found) {
            final key = p.basename(f.path.replaceAll(RegExp(r'[/\\]+$'), ''));
            counts[key] = (counts[key] ?? 0) + 1;
          }
        }
        final keys = counts.keys.toList()
          ..sort((a, b) {
            final c = counts[b]!.compareTo(counts[a]!);
            return c != 0 ? c : a.compareTo(b);
          });
        for (final k in keys) {
          sink.writeln('  ${'${counts[k]}'.padLeft(4)}  $k');
        }
      } else {
        for (final project in broken.keys.toList()..sort()) {
          sink.writeln('  $project');
          for (final f in broken[project]!) {
            sink.writeln('      ${f.name}: ${f.path} (${f.reason})');
          }
        }
      }
    }

    if (damaged) {
      sink
        ..writeln()
        ..writeln(
          'Repair: `dart pub get` in the package that failed (a folder '
          'reported as "no pubspec.yaml" must be deleted first: pub treats '
          'it as installed); several damaged cache packages: '
          '`dart pub cache repair`.',
        );
      return const ToolResult.failure(':doctor: damage found', exitCode: 1);
    }
    say('doctor: healthy');
    if (notMeasured) {
      return const ToolResult.failure(
        ':doctor: the pub cache was not checked',
        exitCode: 2,
      );
    }
    return const ToolResult.success();
  }
}
