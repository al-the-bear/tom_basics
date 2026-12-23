/// The facade D4rt scripts of the workspace tooling import: rule scripts
/// (`void check(CheckContext c)` under a project's `tool/checks/`), step
/// scripts (`Future<void> step(StepContext c)` under `tool/steps/`) and the
/// context of eval callbacks. With DCli (`package:tom_dcli/dcli.dart`),
/// `package:path/path.dart` and `dart:` libraries it is all a script may
/// import.
library;

export 'src/check/markdown.dart'
    show MarkdownCodeBlock, MarkdownOutline, MarkdownHeading, MarkdownLink;
export 'src/d4rt/facade.dart'
    show CheckContext, EvalContext, ScriptProject, ScriptWorkspace, StepContext;
