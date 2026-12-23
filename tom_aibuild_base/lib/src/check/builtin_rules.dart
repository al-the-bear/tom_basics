/// The rules `buildkit :check` runs, in id order.
library;

import 'rule.dart';
import 'rules/dart_analyze_rule.dart';
import 'rules/dart_format_rule.dart';
import 'rules/generated_fresh_rule.dart';
import 'rules/markdown_lint_rule.dart';
import 'rules/schemas_fresh_rule.dart';

/// Every rule of the workspace tooling: the shared validations every
/// project gets (analysis, format, Markdown lint, generated files) and the
/// workspace's own.
const List<CheckRule> builtinRules = [
  SchemasFreshRule(),
  DartAnalyzeRule(),
  DartFormatRule(),
  GeneratedFreshRule(),
  MarkdownLintRule(),
];
