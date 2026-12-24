/// `dart.analyze`: a Dart package analyses clean — no error and no warning
/// from `dart analyze` (the Dart aspect's quality check). One analysis per
/// package per run: the item runs `dart analyze` once on the package, and
/// the verdict cache keeps it until a Dart file, the pubspec, the lock or
/// the analysis options change.
library;

import '../rule.dart';
import 'rule_process.dart';

/// Every error and warning of `dart analyze` in a Dart package (infos with
/// the parameter `infos`), each a finding at its file and line.
class DartAnalyzeRule extends CheckRule {
  const DartAnalyzeRule();

  @override
  String get id => 'dart.analyze';

  @override
  int get version => 1;

  @override
  String get title => 'The Dart package analyses clean';

  @override
  String get rationale =>
      'Dart aspect (aspects/dart/packages.md): run `dart analyze` and fix '
      'every error and warning before a Dart task is complete';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['**.dart', 'pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml'],
    tools: ['dart'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'infos',
      defaultValue: false,
      description: 'Report the analyzer\'s infos (lints) too.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final snapshot = context.snapshot;
    final dir = snapshot.absolute(context.scope.path);
    final repeat = 'cd ${context.scope.path} && dart analyze';
    if (!dartPackageResolved(dir)) {
      return [
        RuleFinding(
          'dart.analyze.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): it cannot be analysed',
          file: '${context.scope.path}/pubspec.yaml',
          repeat: 'cd ${context.scope.path} && dart pub get',
        ),
      ];
    }
    final run = await runTool('dart', const [
      'analyze',
      '--format=machine',
    ], workingDirectory: dir);
    if (run.missing) {
      return [RuleFinding('dart.analyze.no-tool', 'dart: ${run.stderr}')];
    }
    final infos = context.parameters['infos'] == true;
    final own = snapshot.files.toSet();
    final findings = <RuleFinding>[];
    var parsed = 0;
    for (final line in '${run.stderr}\n${run.stdout}'.split('\n')) {
      final f = parseMachineLine(line);
      if (f == null) continue;
      parsed++;
      if (f.severity == 'INFO' && !infos) continue;
      final rel = rootRelative(snapshot.tomRoot, dir, f.file);
      // A nested package's files are its own item's.
      if (own.isNotEmpty && !own.contains(rel)) continue;
      findings.add(
        RuleFinding(
          'dart.analyze.${f.severity.toLowerCase()}',
          '${f.code.toLowerCase()}: ${f.message}',
          file: rel,
          line: f.line,
          column: f.column,
          evidence: f.code.toLowerCase(),
          repeat: repeat,
        ),
      );
    }
    if (parsed == 0 && run.exitCode != 0) {
      findings.add(
        RuleFinding(
          'dart.analyze.failed',
          'dart analyze failed (exit ${run.exitCode}): '
              '${tail('${run.stdout}\n${run.stderr}')}',
          repeat: repeat,
        ),
      );
    }
    return findings;
  }
}

/// One line of `dart analyze --format=machine`:
/// `SEVERITY|TYPE|CODE|FILE|LINE|COLUMN|LENGTH|MESSAGE`.
({
  String severity,
  String code,
  String file,
  int line,
  int column,
  String message,
})?
parseMachineLine(String line) {
  final parts = line.trim().split('|');
  if (parts.length < 8) return null;
  if (!const {'ERROR', 'WARNING', 'INFO'}.contains(parts[0])) return null;
  final l = int.tryParse(parts[4]);
  final c = int.tryParse(parts[5]);
  if (l == null || c == null) return null;
  return (
    severity: parts[0],
    code: parts[2],
    file: parts[3],
    line: l,
    column: c,
    message: parts.sublist(7).join('|'),
  );
}
