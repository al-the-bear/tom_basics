/// The D4rt rules, conditions and steps of the workspace tooling, on the
/// engine of [ScriptEngine]: a rule declared under `checks: scripts:` runs
/// its script's `check(CheckContext c)`, a condition (`applies:`,
/// `checks: when:`) is an eval callback, a pipeline step `d4rt <script>`
/// runs the script's `step(StepContext c)` in the buildkit process.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show PipelineStepHandler, PipelineStepRequest, tomSplitCommandWords;

import '../check/check_runner.dart' show ConditionEvaluator;
import '../check/rule.dart';
import '../config/checks_config.dart';
import '../config/typed_config.dart' show ConfigOrigin;
import '../model/workspace_model.dart';
import 'facade.dart';
import 'script_engine.dart';

/// A rule written as a D4rt script: its declaration from a build file, run
/// on the warm interpreter of the worker its batch runs on.
class ScriptRule extends CheckRule {
  const ScriptRule({
    required this.declaration,
    required this.scopePath,
    required this.scriptPath,
    required this.runClass,
    this.project,
    this.host,
  });

  /// The tool the run is part of: its worker isolate's engine takes it, so
  /// the script's requirements are checked there too.
  final ScriptHost? host;

  final ScriptRuleDeclaration declaration;

  /// The scope it checks, relative to the Tom root.
  final String scopePath;

  /// The script, relative to the Tom root.
  final String scriptPath;

  /// The project of a project rule.
  final ScriptProject? project;

  @override
  final RuleRunClass runClass;

  @override
  String get id => declaration.rule;

  @override
  int get version => declaration.version;

  @override
  String get title => declaration.title;

  @override
  String get rationale => declaration.rationale;

  @override
  RuleTarget get target => RuleTarget(scopes: {scopePath});

  @override
  RuleInputs get inputs => RuleInputs(
    globs: declaration.inputs,
    rootFiles: [scriptPath],
    deterministic: declaration.deterministic,
  );

  @override
  List<RuleParameter> get parameters => [
    for (final e in declaration.parameters.entries)
      RuleParameter(e.key, defaultValue: e.value),
  ];

  @override
  CheckSeverity get severity => declaration.severity ?? CheckSeverity.error;

  @override
  bool get usesInterpreter => true;

  @override
  String? get condition => declaration.applies;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final file = File(context.snapshot.absolute(scriptPath));
    if (!file.existsSync()) {
      throw ScriptException(scriptPath, 'the script does not exist');
    }
    ScriptEngine.host ??= host;
    final c = CheckContext(
      context.scope,
      context.snapshot,
      context.parameters,
      project: project,
    );
    await ScriptEngine.instance.call(
      file.readAsStringSync(),
      scriptPath,
      'check',
      c,
      readOnly: true,
    );
    return c.takeFindings();
  }
}

/// The rules [model]'s build files declare as D4rt scripts.
List<CheckRule> scriptRulesOf(WorkspaceModel model, {ScriptHost? host}) => [
  for (final s in model.scriptRules)
    ScriptRule(
      declaration: s.declaration,
      scopePath: s.scopePath,
      scriptPath: s.scriptPath,
      runClass: switch (s.level) {
        ConfigOrigin.project => RuleRunClass.project,
        ConfigOrigin.repository => RuleRunClass.repository,
        _ => RuleRunClass.workspace,
      },
      project: s.project == null ? null : ScriptProject.of(s.project!),
      host: host ?? ScriptEngine.host,
    ),
];

/// Evaluates conditions for the check runner on this process's engine: the
/// scope's project (when it is one) and folder are the context.
ConditionEvaluator scriptConditions(WorkspaceModel model) =>
    (expression, scope) {
      final project = scope.projectId == null
          ? null
          : model.projectById(scope.projectId!);
      return ScriptEngine.instance.condition(
        expression,
        EvalContext(
          folder: model.paths.join(scope.path),
          project: project == null ? null : ScriptProject.of(project),
        ),
      );
    };

/// The pipeline step handler of `d4rt <script> [args...]`: runs the
/// script's `step(StepContext c)` on this process's engine; the script's
/// path is relative to the workspace folder the pipeline runs in. The
/// arguments are the body's words as a shell splits them, so a pipeline's
/// `%{args}` reach the script as `c.args`, one each.
PipelineStepHandler d4rtStepHandler(
  Future<WorkspaceModel> Function(String workspaceDir) modelOf,
) => (PipelineStepRequest request) async {
  // Quoted words (a pipeline's %{args} arrive quoted) stay one argument.
  final words = tomSplitCommandWords(request.body);
  if (words.isEmpty || words.first.isEmpty) {
    request.output.writeln('d4rt: no script named');
    return false;
  }
  final script = p.isAbsolute(words.first)
      ? words.first
      : p.join(request.workspaceDir, words.first);
  final file = File(script);
  if (!file.existsSync()) {
    request.output.writeln('d4rt: $script does not exist');
    return false;
  }
  try {
    final model = await modelOf(request.workspaceDir);
    await ScriptEngine.instance.call(
      file.readAsStringSync(),
      words.first,
      'step',
      StepContext(
        workspace: ScriptWorkspace.of(model),
        folder: request.workspaceDir,
        args: words.skip(1).toList(),
        output: request.output,
      ),
    );
    return true;
  } on ScriptException catch (e) {
    request.output.writeln('d4rt: $e');
    return false;
  }
};
