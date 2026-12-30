/// `dart.downstream`: the configured downstream consumers of a workspace's
/// packages still build against the tree as it stands. A framework change
/// that looks local breaks an application that depends on it by path, and
/// no check of the framework's own packages looks that far.
///
/// Per consumer package (the parameter `consumers`: a package folder, or a
/// folder whose direct subfolders with a `pubspec.yaml` are the packages):
///
/// 1. `pub get` (`flutter pub get` for a Flutter package): its package
///    config is per-machine state, and analyzing a stale one reports a
///    damaged cache as a framework defect.
/// 2. `dart analyze`: every diagnostic its own analysis options report.
/// 3. Every generated `*.reflection.dart`, analyzed by name for errors: the
///    package's options exclude generated files, so step 2 cannot see a
///    reflection file naming a member the framework no longer has.
///
/// A configured consumer that is not there is a finding, never a skip. The
/// rule reads across repositories and resolves packages: it is never
/// cached.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'dart_analyze_rule.dart' show parseMachineLine;
import 'rule_process.dart';

/// Every diagnostic of a configured downstream consumer, each a finding at
/// its file and line (the file relative to the Tom root, so a path-based
/// exception matches it).
class DownstreamRule extends CheckRule {
  const DownstreamRule();

  @override
  String get id => 'dart.downstream';

  @override
  int get version => 1;

  @override
  String get title =>
      'The downstream consumers of the workspace still analyze clean';

  @override
  String get rationale =>
      'Dart aspect: a framework change is complete when the applications '
      'kept on its current level still build against it; workspace_tooling '
      'part Rules (dart.downstream)';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  /// It resolves packages (`pub get`) and reads trees outside the
  /// selection: never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(tools: ['dart', 'flutter'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'consumers',
      defaultValue: <Object?>[],
      description:
          'The downstream consumers, relative to the workspace folder: a '
          'package folder (it has a `pubspec.yaml`), or a folder whose '
          'direct subfolders with a `pubspec.yaml` are the packages. A '
          'consumer that is not there is a finding.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'pubGet',
      defaultValue: true,
      description: 'Resolve each consumer with `pub get` before analyzing it.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'infos',
      defaultValue: true,
      description:
          'Count the analyzer\'s infos (lints) of the consumers too, as '
          'their own options report them.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'generated',
      defaultValue: ['**/*.reflection.dart'],
      description:
          'The generated files analyzed by name for errors (globs relative '
          'to each consumer; `.dart_tool/` and `build/` are left out).',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final raw = context.parameters['consumers'];
    if (raw is! List || raw.isEmpty) return const [];
    final snapshot = context.snapshot;
    final scope = context.scope.path;
    final prefix = scope.isEmpty ? '' : '$scope/';
    final findings = <RuleFinding>[];
    final packages = <String>[];
    for (final entry in raw) {
      if (entry is! String || entry.isEmpty) {
        findings.add(
          RuleFinding(
            'dart.downstream.bad-setting',
            'the consumer `$entry` is no path',
            file: '${prefix}buildkit_master.yaml',
          ),
        );
        continue;
      }
      final rel = p.posix.normalize('$prefix$entry');
      final abs = snapshot.absolute(rel);
      if (!Directory(abs).existsSync()) {
        findings.add(
          RuleFinding(
            'dart.downstream.missing',
            'the consumer $rel is not checked out: nothing of it can be '
                'measured',
            file: rel,
            evidence: rel,
          ),
        );
        continue;
      }
      if (File(p.join(abs, 'pubspec.yaml')).existsSync()) {
        packages.add(rel);
        continue;
      }
      final found = [
        for (final d in Directory(abs).listSync().whereType<Directory>())
          if (File(p.join(d.path, 'pubspec.yaml')).existsSync())
            '$rel/${p.basename(d.path)}',
      ]..sort();
      if (found.isEmpty) {
        findings.add(
          RuleFinding(
            'dart.downstream.missing',
            'the consumer folder $rel holds no package',
            file: rel,
            evidence: rel,
          ),
        );
      }
      packages.addAll(found);
    }
    final globs = switch (context.parameters['generated']) {
      final List<Object?> l => [for (final g in l) '$g'],
      _ => const <String>[],
    };
    for (final package in packages) {
      findings.addAll(
        await _consumer(
          snapshot.tomRoot,
          package,
          pubGet: context.parameters['pubGet'] != false,
          infos: context.parameters['infos'] != false,
          generated: globs,
        ),
      );
    }
    return findings;
  }

  Future<List<RuleFinding>> _consumer(
    String tomRoot,
    String package, {
    required bool pubGet,
    required bool infos,
    required List<String> generated,
  }) async {
    final dir = p.joinAll([tomRoot, ...package.split('/')]);
    final repeat = 'cd $package && dart analyze';
    if (pubGet) {
      final tool = isFlutterPackage(dir) ? 'flutter' : 'dart';
      final got = await runTool(tool, const [
        'pub',
        'get',
      ], workingDirectory: dir);
      if (got.missing || got.exitCode != 0) {
        return [
          RuleFinding(
            'dart.downstream.pub-get',
            'the consumer $package does not resolve ($tool pub get, exit '
                '${got.exitCode}): ${tail('${got.stdout}\n${got.stderr}', 3)}',
            file: '$package/pubspec.yaml',
            evidence: package,
            repeat: 'cd $package && $tool pub get',
          ),
        ];
      }
    }
    final findings = <RuleFinding>[];
    final run = await runTool('dart', const [
      'analyze',
      '--format=machine',
    ], workingDirectory: dir);
    if (run.missing) {
      return [RuleFinding('dart.downstream.no-tool', 'dart: ${run.stderr}')];
    }
    var parsed = 0;
    for (final line in '${run.stderr}\n${run.stdout}'.split('\n')) {
      final f = parseMachineLine(line);
      if (f == null) continue;
      parsed++;
      if (f.severity == 'INFO' && !infos) continue;
      final code = f.code.toLowerCase();
      findings.add(
        RuleFinding(
          'dart.downstream.${f.severity.toLowerCase()}',
          'the consumer $package: $code: ${f.message}',
          file: rootRelative(tomRoot, dir, f.file),
          line: f.line,
          column: f.column,
          evidence: code,
          repeat: repeat,
        ),
      );
    }
    if (parsed == 0 && run.exitCode != 0) {
      findings.add(
        RuleFinding(
          'dart.downstream.failed',
          'dart analyze of the consumer $package failed (exit '
              '${run.exitCode}): ${tail('${run.stdout}\n${run.stderr}')}',
          file: '$package/pubspec.yaml',
          evidence: package,
          repeat: repeat,
        ),
      );
    }
    for (final file in generatedFiles(dir, generated)) {
      final read = await runTool('dart', [
        'analyze',
        '--format=machine',
        file,
      ], workingDirectory: dir);
      for (final line in '${read.stderr}\n${read.stdout}'.split('\n')) {
        final f = parseMachineLine(line);
        if (f == null || f.severity != 'ERROR') continue;
        final code = f.code.toLowerCase();
        findings.add(
          RuleFinding(
            'dart.downstream.generated',
            'the consumer $package: its generated $file does not compile: '
                '$code: ${f.message}',
            file: rootRelative(tomRoot, dir, f.file),
            line: f.line,
            column: f.column,
            evidence: code,
            repeat: 'cd $package && dart analyze $file',
          ),
        );
      }
    }
    return findings;
  }
}

/// Whether the package in [dir] is a Flutter package (it depends on the
/// `flutter` SDK package): it is resolved with `flutter pub get`.
bool isFlutterPackage(String dir) {
  final pubspec = File(p.join(dir, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return false;
  return RegExp(
    r'^\s*sdk:\s*flutter\s*$',
    multiLine: true,
  ).hasMatch(pubspec.readAsStringSync());
}

/// The files below [dir] matching one of [globs] (relative, `/`), sorted,
/// leaving out `.dart_tool/`, `build/` and hidden folders.
List<String> generatedFiles(String dir, List<String> globs) {
  if (globs.isEmpty) return const [];
  final patterns = [for (final g in globs) Glob(g, context: p.posix)];
  final out = <String>[];
  void walk(Directory d, String rel) {
    final entries = d.listSync(followLinks: false)
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final e in entries) {
      final name = p.basename(e.path);
      final r = rel.isEmpty ? name : '$rel/$name';
      if (e is Directory) {
        if (name.startsWith('.') || name == 'build') continue;
        walk(e, r);
      } else if (e is File && patterns.any((x) => x.matches(r))) {
        out.add(r);
      }
    }
  }

  walk(Directory(dir), '');
  return out..sort();
}
