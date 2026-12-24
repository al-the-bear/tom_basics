/// `generated.fresh`: the committed generated files of a package are what
/// their generator writes from the current inputs, compared by content: the
/// D4rt bridges of a `d4rt` package (`d4rtgen --dry-run` generates in memory
/// and names each output that would change or be created) and the
/// reflection files of a `reflection` package (`reflectiongenerator
/// --check`). Nothing is written. The verdict cache keeps a fresh verdict
/// until the package's Dart files, pubspec, lock or generator settings — or
/// a generator's version — change.
library;

import '../../config/typed_config.dart' show ConfigOrigin;
import '../rule.dart';
import 'rule_process.dart';

/// The generated files of a `d4rt` or `reflection` package that differ from
/// what their generator writes now, or are missing.
class GeneratedFreshRule extends CheckRule {
  const GeneratedFreshRule();

  @override
  String get id => 'generated.fresh';

  @override
  int get version => 1;

  @override
  String get title => 'The generated files are what their generator writes';

  @override
  String get rationale =>
      'd4rt and reflection aspects: generated code is regenerated and '
      'committed with its change; workspace_tooling part Rules '
      '(generated.fresh)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: {'d4rt', 'reflection'});

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      '**.dart',
      'pubspec.yaml',
      'pubspec.lock',
      'buildkit.yaml',
      'build.yaml',
    ],
    tools: ['d4rtgen', 'reflectiongenerator'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'd4rtgen',
      defaultValue: 'd4rtgen',
      description:
          'The D4rt bridge generator run (a name on the PATH, or a path).',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'reflectiongenerator',
      defaultValue: 'reflectiongenerator',
      description:
          'The reflection generator run (a name on the PATH, or a path).',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final scope = context.scope;
    final dir = context.snapshot.absolute(scope.path);
    if (!dartPackageResolved(dir)) {
      return [
        RuleFinding(
          'generated.fresh.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): its generators cannot run',
          file: '${scope.path}/pubspec.yaml',
          repeat: 'cd ${scope.path} && dart pub get',
        ),
      ];
    }
    return [
      if (scope.natures.contains('d4rt')) ...await _d4rt(context, dir),
      if (scope.natures.contains('reflection'))
        ...await _reflection(context, dir),
    ];
  }

  Future<List<RuleFinding>> _d4rt(RuleContext context, String dir) async {
    final repeat = 'buildkit :d4rtgen -p ${_project(context.scope)}';
    final run = await runTool(
      '${context.parameters['d4rtgen'] ?? 'd4rtgen'}',
      const ['--dry-run'],
      workingDirectory: dir,
    );
    if (run.missing) {
      return [RuleFinding('generated.fresh.no-tool', 'd4rtgen: ${run.stderr}')];
    }
    final out = '${run.stdout}\n${run.stderr}';
    final findings = <RuleFinding>[];
    for (final line in out.split('\n')) {
      final m = RegExp(r'^\s+would (change|create)\s+(\S.*)$').firstMatch(line);
      if (m == null) continue;
      final rel = rootRelative(
        context.snapshot.tomRoot,
        dir,
        m.group(2)!.trim(),
      );
      findings.add(
        m.group(1) == 'change'
            ? RuleFinding(
                'generated.fresh.stale',
                'the D4rt bridge is not what d4rtgen writes now',
                file: rel,
                evidence: rel,
                repeat: repeat,
              )
            : RuleFinding(
                'generated.fresh.missing',
                'd4rtgen would create this D4rt bridge',
                file: rel,
                evidence: rel,
                repeat: repeat,
              ),
      );
    }
    if (!out.contains('[DRY RUN]') || run.exitCode != 0) {
      findings.add(
        RuleFinding(
          'generated.fresh.failed',
          'd4rtgen --dry-run failed (exit ${run.exitCode}): ${tail(out)}',
          repeat: repeat,
        ),
      );
    }
    return findings;
  }

  Future<List<RuleFinding>> _reflection(RuleContext context, String dir) async {
    final repeat =
        'buildkit :reflectiongenerator -p ${_project(context.scope)}';
    final run = await runTool(
      '${context.parameters['reflectiongenerator'] ?? 'reflectiongenerator'}',
      const ['--check'],
      workingDirectory: dir,
    );
    if (run.missing) {
      return [
        RuleFinding(
          'generated.fresh.no-tool',
          'reflectiongenerator: ${run.stderr}',
        ),
      ];
    }
    final out = '${run.stdout}\n${run.stderr}';
    final findings = <RuleFinding>[];
    final seen = <String>{};
    for (final line in out.split('\n')) {
      final m = RegExp(
        r'^\s+(?:STALE \((missing|differs)\)|(FAILED)): (\S.*)$',
      ).firstMatch(line);
      if (m == null) continue;
      final rel = rootRelative(
        context.snapshot.tomRoot,
        dir,
        m.group(3)!.trim(),
      );
      if (!seen.add(rel)) continue;
      final kind = m.group(2) != null ? 'failed-target' : m.group(1)!;
      findings.add(
        RuleFinding(
          switch (kind) {
            'missing' => 'generated.fresh.missing',
            'differs' => 'generated.fresh.stale',
            _ => 'generated.fresh.failed',
          },
          switch (kind) {
            'missing' => 'the reflection file is missing',
            'differs' =>
              'the reflection file is not what the generator writes now',
            _ => 'the reflection generator failed on this target',
          },
          file: rel,
          evidence: rel,
          repeat: repeat,
        ),
      );
    }
    if (findings.isEmpty && run.exitCode != 0) {
      findings.add(
        RuleFinding(
          'generated.fresh.failed',
          'reflectiongenerator --check failed (exit ${run.exitCode}): '
              '${tail(out)}',
          repeat: repeat,
        ),
      );
    }
    return findings;
  }

  static String _project(RuleScope scope) =>
      scope.projectId ?? scope.path.split('/').last;
}
