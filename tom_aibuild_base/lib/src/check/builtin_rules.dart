/// The rules `buildkit :check` runs, in id order.
library;

import 'rule.dart';
import 'rules/ai/ai_layout.dart';
import 'rules/ai/commit_scope.dart';
import 'rules/ai/document_claims.dart';
import 'rules/ai/quest_records.dart';
import 'rules/ai/todo_artefacts.dart';
import 'rules/ai/todo_blocking.dart';
import 'rules/ai/todo_claims.dart';
import 'rules/ai/todo_dispatch.dart';
import 'rules/ai/todo_ownership.dart';
import 'rules/ai/todo_references.dart';
import 'rules/ai/todo_release.dart';
import 'rules/ai/todo_scope.dart';
import 'rules/ai/todo_schema_guard.dart';
import 'rules/ai/todo_shape.dart';
import 'rules/api_names_rule.dart';
import 'rules/api_signatures_rule.dart';
import 'rules/attributions_rule.dart';
import 'rules/dartdoc_build_rule.dart';
import 'rules/generated_analyze_rule.dart';
import 'rules/dart_compiles_rule.dart';
import 'rules/shipped_imports_rule.dart';
import 'rules/shipped_paths_rule.dart';
import 'rules/dartdoc_coverage_rule.dart';
import 'rules/citation_rules.dart';
import 'rules/cli_options_rule.dart';
import 'rules/duplicated_doc_lines_rule.dart';
import 'rules/release_set_rules.dart';
import 'rules/bundled_copies_rule.dart';
import 'rules/downstream_rule.dart';
import 'rules/section_refs_rule.dart';
import 'rules/source_paths_rule.dart';
import 'rules/line_citations_rule.dart';
import 'rules/toc_rule.dart';
import 'rules/svg_wellformed_rule.dart';
import 'rules/readme_status_rule.dart';
import 'rules/pubspec_boilerplate_rule.dart';
import 'rules/dart_blocks_rule.dart';
import 'rules/dart_samples_rule.dart';
import 'rules/error_keys_rule.dart';
import 'rules/doc_inventory_rules.dart';
import 'rules/api_summary_rule.dart';
import 'rules/artifact_rules.dart';
import 'rules/build_file_rules.dart';
import 'rules/code_pattern_rules.dart';
import 'rules/config_reference_rule.dart';
import 'rules/current_state_rules.dart';
import 'rules/dart_analyze_rule.dart';
import 'rules/dartdoc_references_rule.dart';
import 'rules/dart_format_rule.dart';
import 'rules/docspecs_rule.dart';
import 'rules/fork_rules.dart';
import 'rules/json_schema_rule.dart';
import 'rules/generated_fresh_rule.dart';
import 'rules/generator_skew_rule.dart';
import 'rules/link_rules.dart';
import 'rules/lock_rules.dart';
import 'rules/markdown_lint_rule.dart';
import 'rules/marker_rules.dart';
import 'rules/prerequisites_rule.dart';
import 'rules/project_identity.dart';
import 'rules/quest_record_rules.dart';
import 'rules/retired_references_rule.dart';
import 'rules/schemas_fresh_rule.dart';
import 'rules/table_paths_rule.dart';
import 'rules/test_roots_rule.dart';
import 'rules/todo_rules.dart';
import 'rules/vanished_names_rule.dart';
import 'rules/version_stamp_rule.dart';

/// Every rule of the workspace tooling: the shared validations every
/// project gets (analysis, format, Markdown lint, generated files), the
/// link and reference rules, the lock policy, the document rules
/// (configuration reference, API names, figures, indexes, prerequisites),
/// the current-state rules, the project-id rules, the repository,
/// build-file and todo rules of the agent container's `_bin` checks, the
/// workspace's own, and the `_ai` scope's: the todo-corpus guard of
/// `_ai/schemas` (its twelve passes, the commit guard and the commit scope).
const List<CheckRule> builtinRules = [
  SchemasFreshRule(),
  DartAnalyzeRule(),
  DartFormatRule(),
  DartFormatPackageRule(),
  DartdocReferencesRule(),
  VanishedNamesRule(),
  GeneratedFreshRule(),
  DeadLinkRule(),
  AbsoluteLinkRule(),
  GuidelineLinkRule(),
  ReferenceLinkRule(),
  AnchorLinkRule(),
  MarkdownLintRule(),
  LocksTrackedRule(),
  LocksCurrentRule(),
  LocksSdkRule(),
  LocksPathRule(),
  ConfigReferenceRule(),
  ApiNamesRule(),
  ApiSummaryRule(),
  ApiSignaturesRule(),
  OverviewTypesRule(),
  ClassInventoryRule(),
  TestInventoryRule(),
  KindsRule(),
  ModuleDependenciesRule(),
  DependenciesRule(),
  DartBlocksRule(),
  DartSamplesRule(),
  ErrorKeysRule(),
  AttributionsRule(),
  SectionRefsRule(),
  SourcePathsRule(),
  LineCitationsRule(),
  TocRule(),
  SvgWellformedRule(),
  ReadmeStatusRule(),
  PubspecBoilerplateRule(),
  DartdocBuildRule(),
  GeneratedAnalyzeRule(),
  DartCompilesRule(),
  ShippedImportsRule(),
  ShippedPathsRule(),
  DartdocCoverageRule(),
  ReleaseClosureRule(),
  ReleaseDriftRule(),
  ReleaseArchiveIgnoresRule(),
  BundledCopiesRule(),
  DuplicatedDocLinesRule(),
  CliOptionsRule(),
  TodoCitationsRule(),
  RegisterIdsRule(),
  DownstreamRule(),
  DocsFiguresRule(),
  DocsIndexRule(),
  DocsPrerequisitesRule(),
  DocsAsIsRule(),
  DocsNoAiCitationsRule(),
  ProjectIdRule(),
  ProjectIdUniqueRule(),
  ForkPinsRule(),
  ForkNamesRule(),
  BuildFileSchemaRule(),
  BuildMasterSchemaRule(),
  CloneRootRule(),
  RetiredBuildReferencesRule(),
  VersionStampRule(),
  QuestRecordsRule(),
  QuestShortDescriptionsRule(),
  TodoModelSchemaRule(),
  TodoBlocksRule(),
  DocsRunnerOutputRule(),
  DocSpecsRule(),
  JsonSchemaRule(),
  TablePathsRule(),
  MachinePathsRule(),
  TrackedGeneratedRule(),
  ForbiddenPatternsRule(),
  AnalyzerExcludesRule(),
  GeneratorSkewRule(),
  AiShapeRule(),
  AiReferencesRule(),
  AiClaimsRule(),
  AiQuotationsRule(),
  AiScopeRule(),
  AiArtefactsRule(),
  AiDispatchRule(),
  AiOwnershipRule(),
  AiBlockingRule(),
  AiLayoutRule(),
  AiQuestRecordsRule(),
  AiReleasesRule(),
  AiReleasesAdvisoryRule(),
  AiCommitScopeRule(),
  AiCommitGuardRule(),
  AiCommitGuardAdvisoryRule(),
];
