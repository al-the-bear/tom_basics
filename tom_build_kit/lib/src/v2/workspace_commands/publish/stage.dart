/// The staged copy a package goes to pub.dev from: its files as committed
/// (HEAD), with
///
/// - path dependencies turned into `^<version>` of the package they point at
///   (the workspace takes its own packages by path);
/// - path and git dev dependencies left out, and `test/` with them unless
///   every dev dependency is hosted (then `test/` ships and resolves from
///   pub.dev as the package's own tests); `test/` also stays behind when a
///   test's directives import a package the pubspec does not list (an import
///   line inside a string, a script a test runs, does not count);
/// - `publish_to` and `dependency_overrides` removed, a tracked
///   `pubspec_overrides.yaml`, `pubspec.lock` and `testlog/` left out;
/// - a `CHANGELOG.md` over pub.dev's 256 KB limit cut to its newest whole
///   sections, with a link to the full file in the repository.
///
/// The copy is a git repository of its own (pub ships what git knows).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';
import 'package:yaml_edit/yaml_edit.dart';

/// A package that cannot be staged.
class StageException implements Exception {
  StageException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The CHANGELOG size the copy keeps (pub.dev refuses one over 262144
/// bytes).
const changelogBudget = 240000;

Future<(int, List<int>, String)> _git(List<String> args, String cwd) async {
  final r = await Process.run(
    'git',
    args,
    workingDirectory: cwd,
    stdoutEncoding: null,
    stderrEncoding: utf8,
  );
  return (r.exitCode, r.stdout as List<int>, '${r.stderr}');
}

Future<List<int>> _gitOut(List<String> args, String cwd) async {
  final (code, out, err) = await _git(args, cwd);
  if (code != 0) {
    throw StageException('git ${args.join(' ')} in $cwd: ${err.trim()}');
  }
  return out;
}

/// Stages the package in [packageDir] into [out] (replaced when it
/// exists); answers [out].
Future<String> stagePackage(String packageDir, String out) async {
  final prefix = utf8
      .decode(await _gitOut(['rev-parse', '--show-prefix'], packageDir))
      .trim();
  final files = utf8
      .decode(
        await _gitOut([
          'ls-tree',
          '-r',
          '-z',
          '--name-only',
          'HEAD',
          '.',
        ], packageDir),
      )
      .split('\u0000')
      .where((f) => f.isNotEmpty)
      .toList();
  final outDir = Directory(out);
  if (outDir.existsSync()) outDir.deleteSync(recursive: true);
  outDir.createSync(recursive: true);

  final headPubspecText = utf8.decode(
    await _gitOut(['show', 'HEAD:${prefix}pubspec.yaml'], packageDir),
  );
  final headPubspec = loadYaml(headPubspecText);
  final head = headPubspec is YamlMap ? headPubspec : YamlMap();
  bool isLocal(Object? v) =>
      v is YamlMap && (v.containsKey('path') || v.containsKey('git'));
  final devDeps = head['dev_dependencies'];
  // test/ ships when it can run from a hosted install: every dev dependency
  // is hosted.
  final shipTests =
      devDeps is! YamlMap || devDeps.values.every((v) => !isLocal(v));

  for (final f in files) {
    if (f.startsWith('testlog/') || f.contains('/.dart_tool/')) continue;
    if (f.startsWith('test/') && !shipTests) continue;
    if (f == 'pubspec.lock' || f == 'pubspec_overrides.yaml') continue;
    final data = await _gitOut(['show', 'HEAD:$prefix$f'], packageDir);
    final dst = File(p.join(out, p.joinAll(f.split('/'))));
    dst.parent.createSync(recursive: true);
    dst.writeAsBytesSync(data);
    final mode = utf8
        .decode((await _git(['ls-tree', 'HEAD', f], packageDir)).$2)
        .split(' ')
        .first;
    if (mode == '100755' && !Platform.isWindows) {
      await Process.run('chmod', ['755', dst.path]);
    }
  }

  // test/ stays behind when a test imports a package the pubspec does not
  // list (a dev dependency taken out to publish): pub's dry run reports
  // those imports as unlisted dependencies.
  final testDir = Directory(p.join(out, 'test'));
  if (shipTests && testDir.existsSync()) {
    final listed = <String>{
      '${head['name']}',
      ...?(head['dependencies'] as YamlMap?)?.keys.map((k) => '$k'),
      ...?(head['dev_dependencies'] as YamlMap?)?.keys.map((k) => '$k'),
    };
    final imported = <String>{};
    for (final f in testDir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final text = utf8.decode(f.readAsBytesSync(), allowMalformed: true);
      imported.addAll(directiveImports(text));
    }
    if (!listed.containsAll(imported)) testDir.deleteSync(recursive: true);
  }

  final pubspecFile = File(p.join(out, 'pubspec.yaml'));
  final edited = stagedPubspec(
    pubspecFile.readAsStringSync(),
    versionOfPath: (relative) {
      final target = File(
        p.join(p.normalize(p.join(packageDir, relative)), 'pubspec.yaml'),
      );
      if (!target.existsSync()) {
        throw StageException(
          'the path dependency $relative of $packageDir has no pubspec.yaml',
        );
      }
      final y = loadYaml(target.readAsStringSync());
      final v = y is YamlMap ? y['version'] : null;
      if (v == null) {
        throw StageException('$relative has no version to depend on');
      }
      return '$v';
    },
  );
  pubspecFile.writeAsStringSync(edited);

  final log = File(p.join(out, 'CHANGELOG.md'));
  if (log.existsSync() && log.lengthSync() > changelogBudget) {
    final y = loadYaml(edited) as YamlMap;
    final repo = '${y['repository'] ?? ''}'.replaceAll(RegExp(r'/+$'), '');
    log.writeAsStringSync(
      cutChangelog(
        log.readAsStringSync(),
        version: '${y['version']}',
        link: repo.isEmpty ? null : '$repo/blob/main/${prefix}CHANGELOG.md',
      ),
    );
  }
  await _gitOut(['init', '-q'], out);
  return out;
}

/// [pubspec] as the copy carries it (see the library comment), keeping its
/// layout and comments: a path dependency becomes `^` the version
/// [versionOfPath] answers for its path.
/// The packages the directives of the Dart source [text] import or export
/// (`package:<name>/...`).
///
/// Only the directive prologue is read — comments, annotations and the
/// `library`, `import`, `export` and `part` directives before the first
/// declaration — so an import line inside a string further down (a script a
/// test hands to an interpreter) is not taken for one of the file's own.
Set<String> directiveImports(String text) {
  final directive = RegExp(
    r'''^(?:import|export)\s+['"]package:([a-z0-9_]+)/''',
  );
  final out = <String>{};
  var inBlockComment = false;
  var inDirective = false;
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (inBlockComment) {
      if (line.contains('*/')) inBlockComment = false;
      continue;
    }
    if (inDirective) {
      // A directive continued over lines (`show` / `hide` / `as` clauses).
      if (line.endsWith(';')) inDirective = false;
      continue;
    }
    if (line.isEmpty || line.startsWith('//')) continue;
    if (line.startsWith('/*')) {
      inBlockComment = !line.contains('*/');
      continue;
    }
    if (line.startsWith('@')) continue;
    final m = directive.firstMatch(line);
    if (m != null) out.add(m.group(1)!);
    if (m != null ||
        RegExp(r'^(?:library|import|export|part)\b').hasMatch(line)) {
      if (!line.endsWith(';')) inDirective = true;
      continue;
    }
    break;
  }
  return out;
}

String stagedPubspec(
  String pubspec, {
  required String Function(String path) versionOfPath,
}) {
  final editor = YamlEditor(pubspec);
  final doc = loadYaml(pubspec);
  final map = doc is YamlMap ? doc : YamlMap();
  final deps = map['dependencies'];
  if (deps is YamlMap) {
    for (final entry in deps.entries) {
      final v = entry.value;
      if (v is YamlMap && v.containsKey('path')) {
        editor.update([
          'dependencies',
          '${entry.key}',
        ], '^${versionOfPath('${v['path']}')}');
      }
    }
  }
  final dev = map['dev_dependencies'];
  if (dev is YamlMap) {
    final local = [
      for (final entry in dev.entries)
        if (entry.value is YamlMap &&
            ((entry.value as YamlMap).containsKey('path') ||
                (entry.value as YamlMap).containsKey('git')))
          '${entry.key}',
    ];
    if (local.length == dev.length) {
      editor.remove(['dev_dependencies']);
    } else {
      for (final k in local) {
        editor.remove(['dev_dependencies', k]);
      }
    }
  }
  for (final key in ['publish_to', 'dependency_overrides']) {
    if (map.containsKey(key)) editor.remove([key]);
  }
  return '# Staged for pub.dev from the workspace (path dependencies as '
      'versions).\n${editor.toString()}';
}

/// [text] cut to its newest `## ` sections that fit [changelogBudget],
/// ending with where the rest is ([link] to the repository's full file);
/// a stub section names [version] when its own section did not fit.
String cutChangelog(String text, {required String version, String? link}) {
  final sections = text.split(RegExp(r'(?=^## )', multiLine: true));
  var kept = sections.first;
  for (final section in sections.skip(1)) {
    if (utf8.encode(kept + section).length > changelogBudget) break;
    kept += section;
  }
  final where = link == null
      ? 'the repository'
      : "the repository's [CHANGELOG.md]($link)";
  kept =
      '${kept.trimRight()}\n\n## Earlier entries\n\n'
      'The full history is in $where; this file holds the newest entries that '
      "fit pub.dev's size limit.\n";
  if (!RegExp(
    '^## .*${RegExp.escape(version)}',
    multiLine: true,
  ).hasMatch(kept)) {
    final stub =
        '## $version\n\nThis release is built from the repository at the state '
        'the entries below describe (an Unreleased section included); its own '
        'section is in the full history linked at the end.\n\n';
    final title = RegExp(r'^# [^\n]*\n+').firstMatch(kept);
    kept = title == null
        ? stub + kept
        : kept.substring(0, title.end) + stub + kept.substring(title.end);
  }
  return kept;
}
