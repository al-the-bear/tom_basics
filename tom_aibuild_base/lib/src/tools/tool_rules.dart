/// The rules of `checks: tools:`: a program of a project's `tools:` section
/// run as a check. It is compiled through the shared [ToolCache] (as
/// `buildkit :tool` runs it) and started with its declared arguments in its
/// project's folder; exit 0 passes, any other exit is one finding carrying
/// the program's last lines and the command that repeats it.
library;

import 'package:path/path.dart' as p;
import '../check/rule.dart';
import '../check/rules/rule_process.dart';
import '../config/checks_config.dart';
import '../config/typed_config.dart' show ConfigOrigin;
import '../model/layout.dart' show Project;
import '../model/workspace_model.dart';
import 'tool_cache.dart';

/// A rule that runs [declaration]'s program and judges its exit code.
class ToolRule extends CheckRule {
  ToolRule({
    required this.declaration,
    required this.scopePath,
    required this.runClass,
    required this.project,
    required this.model,
  });

  final ToolRuleDeclaration declaration;

  /// The scope it checks, relative to the Tom root.
  final String scopePath;

  /// The project declaring the program; null when the one named does not
  /// exist (the rule then reports that).
  final Project? project;
  final WorkspaceModel model;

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
  RuleInputs get inputs {
    final entry = _toolEntryPath;
    return RuleInputs(
      globs: declaration.inputs,
      rootFiles: [?entry],
      deterministic: declaration.deterministic,
    );
  }

  @override
  CheckSeverity get severity => declaration.severity ?? CheckSeverity.error;

  @override
  String? get condition => declaration.applies;

  /// The program's entry point relative to the Tom root, when it is known.
  String? get _toolEntryPath {
    final tool = project == null
        ? null
        : model.projectConfig(project!)?.tools[declaration.tool];
    if (tool == null) return null;
    return project!.path.isEmpty ? tool.entry : '${project!.path}/${tool.entry}';
  }

  /// The command that repeats the check by hand.
  String get _repeat => [
    'buildkit',
    if (project != null) ...['-p', project!.id],
    ':tool',
    declaration.tool,
    if (declaration.args.isNotEmpty) ...['--', ...declaration.args],
  ].join(' ');

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final owner = project;
    if (owner == null) {
      return [
        RuleFinding(
          '$id.no-project',
          'the project `${declaration.project}` declaring the tool '
              '`${declaration.tool}` does not exist',
        ),
      ];
    }
    final tool = model.projectConfig(owner)?.tools[declaration.tool];
    if (tool == null) {
      return [
        RuleFinding(
          '$id.no-tool',
          'the tools: section of ${owner.path}/buildkit.yaml declares no '
              '`${declaration.tool}`',
          file: '${owner.path}/buildkit.yaml',
        ),
      ];
    }
    final CompiledTool compiled;
    try {
      compiled = await ToolCache(
        p.join(model.paths.join(model.projectScope), toolCacheFolder),
      ).ensure(projectDir: owner.absolutePath, projectId: owner.id, tool: tool);
    } on ToolCacheException catch (e) {
      return [
        RuleFinding(
          '$id.not-compiled',
          '${declaration.tool} does not compile: ${e.message}',
          file: _toolEntryPath,
          repeat: _repeat,
        ),
      ];
    }
    final run = await runTool(
      compiled.binary,
      declaration.args,
      workingDirectory: owner.absolutePath,
    );
    if (run.missing) {
      return [RuleFinding('$id.not-started', run.stderr, repeat: _repeat)];
    }
    if (run.exitCode == 0) return const [];
    final output = tail('${run.stdout}\n${run.stderr}', 20);
    final last = output.split('\n').lastWhere(
      (l) => l.trim().isNotEmpty,
      orElse: () => '',
    );
    return [
      RuleFinding(
        '$id.failed',
        '${declaration.tool} exited with ${run.exitCode}'
            '${last.isEmpty ? '' : ': ${last.trim()}'}',
        evidence: output,
        repeat: _repeat,
      ),
    ];
  }
}

/// The rules [model]'s build files declare under `checks: tools:`.
List<CheckRule> toolRulesOf(WorkspaceModel model) => [
  for (final t in model.toolRules)
    ToolRule(
      declaration: t.declaration,
      scopePath: t.scopePath,
      runClass: switch (t.level) {
        ConfigOrigin.project => RuleRunClass.project,
        ConfigOrigin.repository => RuleRunClass.repository,
        _ => RuleRunClass.workspace,
      },
      project: t.project,
      model: model,
    ),
];
