/// tom_build_base v2 - Unified CLI framework for workspace traversal.
///
/// This library provides:
/// - Structured traversal configuration ([ProjectTraversalInfo],
///   [GitTraversalInfo])
/// - Automatic folder scanning and nature detection
/// - Filter pipelines for flexible project selection
/// - Type-safe command context ([CommandContext])
///
/// ## Quick Start
///
/// ```dart
/// import 'package:tom_build_base/tom_build_base_v2.dart';
///
/// void main() async {
///   await BuildBase.traverse(
///     info: ProjectTraversalInfo(
///       scan: '.',
///       recursive: true,
///       executionRoot: Directory.current.path,
///     ),
///     run: (ctx) async {
///       print('Processing: ${ctx.name}');
///       return true;
///     },
///   );
/// }
/// ```

// Console / process I/O encoding guard
export 'src/console_encoding.dart';

// Folder types
export 'src/v2/folder/fs_folder.dart';
export 'src/v2/folder/run_folder.dart';
export 'src/v2/folder/natures/natures.dart';

// Traversal
export 'src/v2/traversal/traversal_info.dart';
export 'src/v2/traversal/command_context.dart';
export 'src/v2/traversal/folder_scanner.dart' hide kTomSkipYaml;
export 'src/v2/traversal/filter_pipeline.dart';
export 'src/v2/traversal/project_groups.dart';
export 'src/v2/boundaries/context_boundaries.dart';
export 'src/v2/core/process_tree.dart';
export 'src/v2/boundaries/dart_directives.dart';
export 'src/v2/traversal/flutter_package.dart';
export 'src/v2/traversal/nature_detector.dart';
export 'src/v2/traversal/language_detector.dart';
export 'src/v2/traversal/project_files.dart';
export 'src/v2/traversal/project_listing.dart';
export 'src/v2/traversal/project_identity.dart';
export 'src/v2/traversal/build_base.dart';
export 'src/v2/traversal/build_order.dart';
export 'src/v2/traversal/repository_id_lookup.dart';
export 'src/v2/traversal/anchor_walker.dart';
export 'src/v2/traversal/workspace_scanner.dart';

// Tool Framework (Phase 2)
export 'src/v2/core/option_definition.dart';
export 'src/v2/core/command_definition.dart';
export 'src/v2/core/tool_definition.dart';
export 'src/v2/core/cli_arg_parser.dart';
export 'src/v2/core/help_generator.dart';
export 'src/v2/core/command_executor.dart';
// sce38: `CommandExecutor.pubCachePreflight` is part of this barrel's surface,
// so the type it checks with belongs here too — otherwise a tool importing
// only the v2 barrel can call the helper but cannot name `PubCacheIntegrity`
// to use it directly (which is what the generators do, having no executor).
export 'src/v2/core/pub_cache_integrity.dart';
export 'src/v2/core/tool_runner.dart';
export 'src/v2/core/completion_generator.dart';
export 'src/v2/core/output_format.dart';
export 'src/v2/core/macro_expansion.dart';
export 'src/v2/core/special_commands.dart';
export 'src/v2/core/help_topic.dart';
export 'src/v2/core/builtin_help_topics.dart';
export 'src/v2/core/console_markdown_zone.dart';

// Needs attention: items for the Q&A editor's Needs attention tab (tomattn1).
export 'src/attention/attention_store.dart';
export 'src/attention/attention_tool.dart';
export 'src/v2/core/tool_wiring_entry.dart';
export 'src/v2/core/tool_definition_serializer.dart';
export 'src/v2/core/pipeline_arguments.dart';
export 'src/v2/core/pipeline_config.dart';
export 'src/v2/core/pipeline_executor.dart';
export 'src/v2/core/mklink_executor.dart';
export 'src/v2/core/binary_helpers.dart';
export 'src/v2/core/required_folder_link.dart';
export 'src/v2/report/run_report.dart';
export 'src/v2/repos/repo_set.dart';
export 'src/v2/results/result_format.dart';
export 'src/v2/results/result_store.dart';
export 'src/v2/results/result_text.dart';
export 'src/v2/results/run_recorder.dart';
export 'src/v2/repos/repos_manifest.dart';
export 'src/v2/core/tool_origin.dart';
export 'src/v2/core/nested_tool_executor.dart';
export 'src/v2/core/wiring_loader.dart';

// Workspace utilities (constants, findWorkspaceRoot)
export 'src/v2/workspace_utils.dart';

// Placeholder resolution
export 'src/v2/execute_placeholder.dart';

// Navigation bridge (ArgParser integration)
export 'src/v2/navigation_bridge.dart';
