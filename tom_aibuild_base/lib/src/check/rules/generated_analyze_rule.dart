/// `generated.analyze`: the generated files of a Dart package that its
/// analysis options exclude (the reflection seeds `*.reflection.dart`) or
/// that nobody reads the findings of (the reflection segments
/// `*.reflection_segment.dart`) still compile: each is analyzed by name, and
/// a diagnostic of a judged severity (by default an error: a name that no
/// longer resolves) is a finding. Ported from tom_core's
/// `tool/check_reflection_artifacts.py`.
///
/// **The hole it closes.** `analysis_options.yaml` excludes the reflection
/// seeds for a good reason (a mirror reflects deprecated and
/// `@visibleForTesting` members, and a generated file tripping lints
/// teaches everyone to ignore the analyzer), so `dart analyze` of the
/// package never reads them, and a reference in one rots silently:
/// `advanced_ops_server`'s mirror went on naming
/// `MariadbMigrationAdaptor.splitSqlStatements` after the member moved, the
/// package analyzed clean, and every test file failed to load with `Member
/// not found`. A file named on the command line is analyzed whatever the
/// options exclude, which is what this rule does.
///
/// **Weaker than regeneration, and cheaper.** `generated.fresh` asks whether
/// a file is what its generator writes today (it needs the generator); this
/// asks whether every name it writes still resolves (it needs only the
/// analyzer). A mirror merely missing a new class passes here; a file that
/// does not compile cannot.
///
/// **Only errors count by default** (parameter `severities`): a warning or
/// an info in generated code is the generator's style
/// (`deprecated_member_use` on a reflected deprecated member is the mirror
/// doing its job). A finding is repaired by regenerating the file, never by
/// editing it.
///
/// **Never cached:** an unchanged file is broken by a member removed in
/// another package (a path dependency), which no glob of the package covers.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'dart_analyze_rule.dart' show parseMachineLine;
import 'package_docs.dart' show stringList;
import 'rule_process.dart';

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The generated files of a Dart package that do not compile.
class GeneratedAnalyzeRule extends CheckRule {
  const GeneratedAnalyzeRule();

  @override
  String get id => 'generated.analyze';

  @override
  int get version => 1;

  @override
  String get title =>
      'The generated files the analysis options exclude still compile';

  @override
  String get rationale =>
      'reflection aspect: a generated file is excluded from analysis, so a '
      'name it writes that no longer resolves breaks every test loading it '
      'while the package analyzes clean (tom_core\'s '
      'check_reflection_artifacts.py); repaired by regenerating';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The files resolve against the package's path dependencies' code, which
  /// no glob of the package covers: the verdict is never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      '**.dart',
      'pubspec.yaml',
      'pubspec.lock',
      'analysis_options.yaml',
      '.dart_tool/package_config.json',
    ],
    tools: ['dart'],
    deterministic: false,
  );

  /// The generated files analyzed unless `files` says otherwise.
  static const defaultFiles = [
    '**.reflection.dart',
    '**.reflection_segment.dart',
  ];

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'files',
      defaultValue: defaultFiles,
      levels: _levels,
      description:
          'Globs, relative to the package, of the generated files analyzed '
          '(each by name, whatever the analysis options exclude).',
    ),
    RuleParameter(
      'severities',
      defaultValue: ['error'],
      levels: _levels,
      description:
          'The analyzer severities that are findings (`error`, `warning`, '
          '`info`); a warning or info in generated code is the generator\'s '
          'style.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final snapshot = context.snapshot;
    final scopePath = context.scope.path;
    final pkg = snapshot.absolute(scopePath);
    if (!File(p.join(pkg, 'pubspec.yaml')).existsSync()) return const [];
    final files = <String>{
      for (final glob in stringList(context.parameters['files'], defaultFiles))
        ...snapshot.glob(glob),
    }.toList()..sort();
    if (files.isEmpty) return const [];
    final relative = [
      for (final f in files) p.relative(snapshot.absolute(f), from: pkg),
    ];
    final repeat = 'cd $scopePath && dart analyze ${relative.join(' ')}';
    if (!dartPackageResolved(pkg)) {
      return [
        RuleFinding(
          'generated.analyze.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): its generated files cannot '
              'be analyzed',
          file: '$scopePath/pubspec.yaml',
          repeat: 'cd $scopePath && dart pub get',
        ),
      ];
    }
    final run = await runTool('dart', [
      'analyze',
      '--format=machine',
      ...relative,
    ], workingDirectory: pkg);
    if (run.missing) {
      return [RuleFinding('generated.analyze.no-tool', 'dart: ${run.stderr}')];
    }
    final severities = {
      for (final s in stringList(context.parameters['severities'], ['error']))
        s.toUpperCase(),
    };
    final findings = <RuleFinding>[];
    var parsed = 0;
    for (final line in '${run.stderr}\n${run.stdout}'.split('\n')) {
      final f = parseMachineLine(line);
      if (f == null) continue;
      parsed++;
      if (!severities.contains(f.severity)) continue;
      final rel = rootRelative(snapshot.tomRoot, pkg, f.file);
      final code = f.code.toLowerCase();
      findings.add(
        RuleFinding(
          'generated.analyze.${f.severity.toLowerCase()}',
          '$code: ${f.message} — the file is generated: regenerate it with '
              'its generator (`buildkit :reflectiongenerator` for reflection '
              'files) and commit the result; do not edit it',
          file: rel,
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
          'generated.analyze.failed',
          'dart analyze failed (exit ${run.exitCode}): '
              '${tail('${run.stdout}\n${run.stderr}')}',
          file: '$scopePath/pubspec.yaml',
          repeat: repeat,
        ),
      );
    }
    return findings;
  }
}
