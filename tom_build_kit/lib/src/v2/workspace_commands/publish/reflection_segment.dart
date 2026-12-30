/// Refuses a package whose reflection segment is stale, missing or not
/// committed. A published package's segment is used from the pub cache,
/// where nothing regenerates it: a stale one is left out by every program
/// that links against it, so it must be current when it goes to pub.dev.
///
/// A package has a segment when it opts in (`reflection_segment: true` in
/// the `tom_reflection_generator:` section of `buildkit.yaml`, or among the
/// builder's options in a `build.yaml`) or carries a segment file. Then
/// `reflectiongenerator --check --segment-only` runs in it, and both segment
/// files must be committed unchanged (the stage is HEAD). It also refuses a
/// segment that imports a package the pubspec does not declare under
/// `dependencies:`, which `dart pub publish` refuses under `lib/`.
///
/// The generator is the shared `reflectiongenerator` binary from PATH, or
/// what `TOM_REFLECTION_GENERATOR` names (a binary, or a `.dart` entry point
/// run with `dart run`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../dart_script_command.dart';

/// Runs [command] in [cwd]: exit code and output (stdout, then stderr).
typedef SegmentRunner = Future<(int, String)> Function(
  List<String> command,
  String cwd,
);

Future<(int, String)> _run(List<String> command, String cwd) async {
  try {
    final r = await Process.run(
      command.first,
      command.sublist(1),
      workingDirectory: cwd,
      runInShell: Platform.isWindows,
    );
    return (r.exitCode, '${r.stdout}${r.stderr}');
  } on ProcessException catch (e) {
    return (127, e.message);
  }
}

Object? _load(String path) {
  final f = File(path);
  if (!f.existsSync()) return null;
  return loadYaml(f.readAsStringSync());
}

/// Whether `build.yaml` or `buildkit.yaml` of [pkg] asks for a segment.
bool segmentOptedIn(String pkg) {
  final build = _load(p.join(pkg, 'build.yaml'));
  final targets = build is YamlMap ? build['targets'] : null;
  if (targets is YamlMap) {
    for (final target in targets.values) {
      final builders = target is YamlMap ? target['builders'] : null;
      if (builders is! YamlMap) continue;
      for (final entry in builders.entries) {
        if (!'${entry.key}'.startsWith('tom_reflection_generator')) continue;
        final options = entry.value is YamlMap
            ? (entry.value as YamlMap)['options']
            : null;
        if (options is YamlMap && options['reflection_segment'] == true) {
          return true;
        }
      }
    }
  }
  final kit = _load(p.join(pkg, 'buildkit.yaml'));
  final section = kit is YamlMap ? kit['tom_reflection_generator'] : null;
  return section is YamlMap && section['reflection_segment'] == true;
}

/// The segment files of package [name], relative to its folder.
List<String> segmentFiles(String name) {
  final base = 'lib/src/$name.reflection_segment';
  return ['$base.dart', '$base.manifest.yaml'];
}

/// The generator command; null when there is none.
List<String>? segmentGenerator(Map<String, String> environment) {
  final named = environment['TOM_REFLECTION_GENERATOR'];
  if (named == null || named.isEmpty) {
    final found = _which('reflectiongenerator', environment);
    return found == null ? null : [found];
  }
  return named.endsWith('.dart') ? dartScriptCommand(named) : [named];
}

String? _which(String name, Map<String, String> environment) {
  final sep = Platform.isWindows ? ';' : ':';
  final exts = Platform.isWindows ? ['.exe', '.bat', '.cmd', ''] : [''];
  for (final dir in (environment['PATH'] ?? '').split(sep)) {
    if (dir.isEmpty) continue;
    for (final ext in exts) {
      final f = File(p.join(dir, '$name$ext'));
      if (f.existsSync()) return f.path;
    }
  }
  return null;
}

/// The generator's warnings about segment imports of undeclared packages.
List<String> undeclaredSegmentImports(String output) => [
  for (final line in output.split('\n'))
    if (line.contains('WARNING: the reflection segment of') &&
        line.contains('is not among the dependencies of'))
      line.trim(),
];

/// The reason to refuse [pkg]; null when it passes.
Future<String?> checkReflectionSegment(
  String pkg, {
  Map<String, String>? environment,
  SegmentRunner? runner,
}) async {
  final run = runner ?? _run;
  final spec = _load(p.join(pkg, 'pubspec.yaml'));
  final name = spec is YamlMap ? '${spec['name']}' : p.basename(pkg);
  final files = segmentFiles(name);
  if (!segmentOptedIn(pkg) &&
      !files.any((f) => File(p.join(pkg, f)).existsSync())) {
    return null;
  }
  final regenerate =
      'regenerate it with `buildkit :reflectiongenerator --segment-only` in '
      '$pkg and commit ${files[0]} and ${files[1]}';
  final command = segmentGenerator(environment ?? Platform.environment);
  if (command == null) {
    return 'the shared reflectiongenerator is not on PATH (the binaries '
        'layer, \$TOM_BINARY_PATH/<platform>), so its segment cannot be '
        'checked';
  }
  final (code, out) = await run([...command, '--check', '--segment-only'], pkg);
  if (code != 0) {
    final lines = out.trim().split('\n');
    final tail = lines.skip(lines.length > 12 ? lines.length - 12 : 0);
    return 'its reflection segment is stale or missing:\n${tail.join('\n')}\n'
        '$regenerate';
  }
  final undeclared = undeclaredSegmentImports(out);
  if (undeclared.isNotEmpty) {
    return 'its reflection segment imports a package the pubspec does not '
        'declare, which `dart pub publish` refuses:\n${undeclared.join('\n')}';
  }
  for (final f in files) {
    final (tracked, _) = await run([
      'git',
      'ls-files',
      '--error-unmatch',
      '--',
      f,
    ], pkg);
    final (_, changed) = await run([
      'git',
      'status',
      '--porcelain',
      '--',
      f,
    ], pkg);
    if (tracked != 0 || changed.trim().isNotEmpty) {
      // The stage is HEAD: a segment regenerated but not committed would
      // publish the old one.
      return '$f is not committed as it is now; $regenerate';
    }
  }
  return null;
}
