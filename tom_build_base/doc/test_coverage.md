# Tom Build Base — Test Coverage

This document lists all testable features across `tom_build_base` and tracks test implementation status.

## Status Legend

- ✅ Test implemented and passing
- ⬜ Test not yet implemented

---

## Overview

| # | Feature Area | Tests | Status | Test File | Details |
| --- | --- | --- | --- | --- | --- |
| 1 | [Command Prefix Matching](#1-command-prefix-matching) | 24 | 24✅ | `v2/command_prefix_test.dart` | [→](#1-command-prefix-matching) |
| 2 | [Execute Placeholder Resolver](#2-execute-placeholder-resolver) | 55 | 55✅ | `v2/execute_placeholder_test.dart` | [→](#2-execute-placeholder-resolver) |
| 3 | [Macro Expansion](#3-macro-expansion) | 24 | 24✅ | `v2/macro_expansion_test.dart` | [→](#3-macro-expansion) |
| 4 | [CLI Argument Parser](#4-cli-argument-parser) | 117 | 117✅ | `v2/core/cli_arg_parser_test.dart` | [→](#4-cli-argument-parser) |
| 5 | [CommandDefinition](#5-commanddefinition) | 15 | 15✅ | `v2/core/command_definition_test.dart` | [→](#5-commanddefinition) |
| 6 | [Completion Generator](#6-completion-generator) | 30 | 30✅ | `v2/core/completion_generator_test.dart` | [→](#6-completion-generator) |
| 7 | [Features — Modes, Defines, Macros, Pipelines](#7-features--modes-defines-macros-pipelines) | 33 | 33✅ | `v2/core/features_test.dart` | [→](#7-features--modes-defines-macros-pipelines) |
| 8 | [Help Generator](#8-help-generator) | 37 | 37✅ | `v2/core/help_generator_test.dart` | [→](#8-help-generator) |
| 9 | [OptionDefinition](#9-optiondefinition) | 28 | 28✅ | `v2/core/option_definition_test.dart` | [→](#9-optiondefinition) |
| 10 | [ToolDefinition](#10-tooldefinition) | 55 | 55✅ | `v2/core/tool_definition_test.dart` | [→](#10-tooldefinition) |
| 11 | [ToolDefinition Serializer](#11-tooldefinition-serializer) | 20 | 20✅ | `v2/core/tool_definition_serializer_test.dart` | [→](#11-tooldefinition-serializer) |
| 12 | [Wiring Loader](#12-wiring-loader) | 21 | 21✅ | `v2/core/wiring_loader_test.dart` | [→](#12-wiring-loader) |
| 13 | [Pipeline Config](#13-pipeline-config) | 12 | 12✅ | `v2/core/pipeline_config_test.dart` | [→](#13-pipeline-config) |
| 14 | [Pipeline Executor](#14-pipeline-executor) | 12 | 12✅ | `v2/core/pipeline_executor_test.dart` | [→](#14-pipeline-executor) |
| 15 | [ToolRunner](#15-toolrunner) | 65 | 65✅ | `v2/core/tool_runner_test.dart` | [→](#15-toolrunner) |
| 16 | [ToolRunner — Nested Tools](#16-toolrunner--nested-tools) | 22 | 22✅ | `v2/core/tool_runner_nested_test.dart` | [→](#16-toolrunner--nested-tools) |
| 17 | [Nested Tool Executor](#17-nested-tool-executor) | 16 | 16✅ | `v2/core/nested_tool_executor_test.dart` | [→](#17-nested-tool-executor) |
| 18 | [Folder Scanner](#18-folder-scanner) | 27 | 27✅ | `v2/traversal/folder_scanner_test.dart` | [→](#18-folder-scanner) |
| 19 | [Nature Detector](#19-nature-detector) | 39 | 39✅ | `v2/traversal/nature_detector_test.dart` | [→](#19-nature-detector) |
| 20 | [Nature Filter](#20-nature-filter) | 20 | 20✅ | `v2/traversal/nature_filter_test.dart` | [→](#20-nature-filter) |
| 21 | [Filter Pipeline](#21-filter-pipeline) | 57 | 57✅ | `v2/traversal/filter_pipeline_test.dart` | [→](#21-filter-pipeline) |
| 22 | [Build Order](#22-build-order) | 15 | 15✅ | `v2/traversal/build_order_test.dart` | [→](#22-build-order) |
| 23 | [Traversal Info](#23-traversal-info) | 22 | 22✅ | `v2/traversal/traversal_info_test.dart` | [→](#23-traversal-info) |
| 24 | [Build Base Integration](#24-build-base-integration) | 22 | 22✅ | `v2/traversal/build_base_integration_test.dart` | [→](#24-build-base-integration) |
| 25 | [Comprehensive Traversal](#25-comprehensive-traversal) | 56 | 56✅ | `v2/traversal/traversal_comprehensive_test.dart` | [→](#25-comprehensive-traversal) |
| 26 | [Pub Cache Integrity](#26-pub-cache-integrity) | 8 | 8✅ | `v2/core/pub_cache_integrity_test.dart` | [→](#26-pub-cache-integrity) |
| 27 | [Console Encoding](#27-console-encoding) | 9 | 9✅ | `console_encoding_test.dart` | [→](#27-console-encoding) |
| 28 | [Output Format](#28-output-format) | 10 | 10✅ | `v2/core/output_format_test.dart` | [→](#28-output-format) |
| 29 | [Run Summary](#29-run-summary) | 21 | 21✅ | `v2/core/run_summary_test.dart` | [→](#29-run-summary) |
| 30 | [Mklink Executor](#30-mklink-executor) | 3 | 3✅ | `v2/core/mklink_executor_test.dart` | [→](#30-mklink-executor) |
| 31 | [Repository Id Lookup](#31-repository-id-lookup) | 4 | 4✅ | `v2/traversal/repository_id_lookup_test.dart` | [→](#31-repository-id-lookup) |
| 32 | [Workspace Utils](#32-workspace-utils) | 30 | 30✅ | `v2/workspace_utils_test.dart` | [→](#32-workspace-utils) |
| 33 | [Command Option Position](#33-command-option-position) | 6 | 6✅ | `v2/core/command_option_position_test.dart` | [→](#33-command-option-position) |
| 34 | [Dry-run Contract](#34-dry-run-contract) | 14 | 14✅ | `v2/core/dry_run_contract_test.dart` | [→](#34-dry-run-contract) |
| 35 | [Tool Origin](#35-tool-origin) | 14 | 14✅ | `v2/core/tool_origin_test.dart` | [→](#35-tool-origin) |
| 36 | [Pub Cache Pre-flight](#36-pub-cache-pre-flight) | 6 | 6✅ | `v2/core/pub_cache_preflight_test.dart` | [→](#36-pub-cache-pre-flight) |
| 37 | [Coverage Doc Guard](#37-coverage-doc-guard) | 2 | 2✅ | `test_coverage_doc_test.dart` | [→](#37-coverage-doc-guard) |
| 38 | [Seam Engine](#38-seam-engine) | 26 | 26✅ | `seams/seams_test.dart` | [→](#38-seam-engine) |
| 39 | [CI Lock](#39-ci-lock) | 4 | 4✅ | `ci/ci_lock_test.dart` | [→](#39-ci-lock) |
| 40 | [CI Process Runner](#40-ci-process-runner) | 4 | 4✅ | `ci/ci_process_test.dart` | [→](#40-ci-process-runner) |
| 41 | [CI Run, Summary and Tool](#41-ci-run-summary-and-tool) | 14 | 14✅ | `ci/ci_run_test.dart` | [→](#41-ci-run-summary-and-tool) |
| 42 | [Flutter Package Check](#42-flutter-package-check) | 8 | 8✅ | `v2/traversal/flutter_package_test.dart` | [→](#42-flutter-package-check) |
| 43 | [Context Boundaries](#43-context-boundaries) | 14 | 14✅ | `v2/boundaries/context_boundaries_test.dart` | [→](#43-context-boundaries) |
| 44 | [Item Exit Codes and Process Trees](#44-item-exit-codes-and-process-trees) | 5 | 5✅ | `v2/core/item_exit_code_test.dart` | [→](#44-item-exit-codes-and-process-trees) |
| 45 | [Repeated Multi Options](#45-repeated-multi-options) | 5 | 5✅ | `v2/core/multi_option_repeat_test.dart` | [→](#45-repeated-multi-options) |
| 46 | [Project Groups](#46-project-groups) | 16 | 16✅ | `v2/traversal/project_groups_test.dart` | [→](#46-project-groups) |
| 47 | [Language Natures](#47-language-natures) | 19 | 19✅ | `v2/traversal/language_natures_test.dart` | [→](#47-language-natures) |
| 48 | [Project Listing](#48-project-listing) | 8 | 8✅ | `v2/traversal/project_listing_test.dart` | [→](#48-project-listing) |
| 49 | [Broken Pipe](#49-broken-pipe) | 3 | 3✅ | `v2/core/broken_pipe_test.dart` | [→](#49-broken-pipe) |
| 50 | [Option Suppression Refused](#50-option-suppression-refused) | 4 | 4✅ | `v2/core/option_suppression_test.dart` | [→](#50-option-suppression-refused) |
| 51 | [--list Runs Nothing](#51---list-runs-nothing) | 9 | 9✅ | `v2/core/list_flag_test.dart` | [→](#51---list-runs-nothing) |
| 52 | [Standalone Tools](#52-standalone-tools) | 6 | 6✅ | `v2/core/standalone_tool_test.dart` | [→](#52-standalone-tools) |
| 53 | [After the Traversal](#53-after-the-traversal) | 5 | 5✅ | `v2/core/after_traversal_test.dart` | [→](#53-after-the-traversal) |
| 54 | [Projects at Once](#54-projects-at-once) | 5 | 5✅ | `v2/core/parallel_jobs_test.dart` | [→](#54-projects-at-once) |
| 55 | [Windows Paths in the Filters](#55-windows-paths-in-the-filters) | 6 | 6✅ | `v2/traversal/windows_path_filter_test.dart` | [→](#55-windows-paths-in-the-filters) |
| 56 | [Repeated Options](#56-repeated-options) | 8 | 8✅ | `v2/core/repeated_option_test.dart` | [→](#56-repeated-options) |
| 57 | [Console Styling](#57-console-styling) | 6 | 6✅ | `v2/core/console_styling_test.dart` | [→](#57-console-styling) |
| 58 | [Help Command](#58-help-command) | 8 | 8✅ | `v2/core/help_command_test.dart` | [→](#58-help-command) |
| 59 | [Required Environment](#59-required-environment) | 10 | 10✅ | `v2/core/required_environment_test.dart` | [→](#59-required-environment) |
| 60 | [Tool Sections Without Defines](#60-tool-sections-without-defines) | 4 | 4✅ | `tool_section_test.dart` | [→](#60-tool-sections-without-defines) |
| 61 | [Master File Edits](#61-master-file-edits) | 3 | 3✅ | `v2/core/master_yaml_edit_test.dart` | [→](#61-master-file-edits) |
| 62 | [Stand-Alone Commands](#62-stand-alone-commands) | 16 | 16✅ | `v2/core/strict_command_options_test.dart` | [→](#62-stand-alone-commands) |
| 63 | [Git Mode Skips](#63-git-mode-skips) | 12 | 12✅ | `v2/traversal/git_repo_finder_skip_test.dart` | [→](#63-git-mode-skips) |
| 64 | [Repository Selection by Path](#64-repository-selection-by-path) | 6 | 6✅ | `v2/traversal/module_filter_path_test.dart` | [→](#64-repository-selection-by-path) |
| 65 | [Workspace Recursion](#65-workspace-recursion) | 9 | 9✅ | `v2/core/workspace_recursion_test.dart` | [→](#65-workspace-recursion) |
| 66 | [Wired Executor Wrapper](#66-wired-executor-wrapper) | 2 | 2✅ | `v2/core/wired_executor_wrapper_test.dart` | [→](#66-wired-executor-wrapper) |
| 67 | [Repository Set](#67-repository-set) | 14 | 14✅ | `v2/repos/repo_set_test.dart` | [→](#67-repository-set) |
| 68 | [Run Report](#68-run-report) | 9 | 9✅ | `v2/report/run_report_test.dart` | [→](#68-run-report) |
| 69 | [Folders with `@`](#69-folders-with-) | 9 | 9✅ | `v2/traversal/at_folder_skip_test.dart` | [→](#69-folders-with-) |
| 70 | [Project Identity](#70-project-identity) | 8 | 8✅ | `v2/traversal/project_identity_test.dart` | [→](#70-project-identity) |
| 71 | [Literal Console Text](#71-literal-console-text) | 10 | 10✅ | `v2/core/console_literal_test.dart` | [→](#71-literal-console-text) |
| 72 | [Unknown Options](#72-unknown-options) | 10 | 10✅ | `v2/core/unknown_option_test.dart` | [→](#72-unknown-options) |
| 73 | [Nested Invocation in Verbose Mode](#73-nested-invocation-in-verbose-mode) | 3 | 3✅ | `v2/core/nested_invocation_verbose_test.dart` | [→](#73-nested-invocation-in-verbose-mode) |
| 74 | [Command Option Precedence](#74-command-option-precedence) | 6 | 6✅ | `v2/core/command_option_precedence_test.dart` | [→](#74-command-option-precedence) |
| 75 | [Needs Attention Store](#75-needs-attention-store) | 9 | 9✅ | `attention/attention_store_test.dart` | [→](#75-needs-attention-store) |
| 76 | [tom_attention Command](#76-tom_attention-command) | 9 | 9✅ | `attention/attention_tool_test.dart` | [→](#76-tom_attention-command) |
| 77 | [Workspaces in repos.yaml](#77-workspaces-in-reposyaml) | 13 | 13✅ | `v2/repos/repos_workspaces_test.dart` | [→](#77-workspaces-in-reposyaml) |
| 78 | [Result Format](#78-result-format) | 6 | 6✅ | `v2/results/result_format_test.dart` | [→](#78-result-format) |
| 79 | [Result Store](#79-result-store) | 4 | 4✅ | `v2/results/result_store_test.dart` | [→](#79-result-store) |
| 80 | [Run Recorder](#80-run-recorder) | 5 | 5✅ | `v2/results/run_recorder_test.dart` | [→](#80-run-recorder) |
| 81 | [Executors That Apply](#81-executors-that-apply) | 3 | 3✅ | `v2/core/applies_to_test.dart` | [→](#81-executors-that-apply) |
| 82 | [Declared Natures](#82-declared-natures) | 10 | 10✅ | `v2/traversal/declared_natures_test.dart` | [→](#82-declared-natures) |
| 83 | [Wired Option Values](#83-wired-option-values) | 4 | 4✅ | `v2/core/wired_option_values_test.dart` | [→](#83-wired-option-values) |
| 84 | [Nested Invocation Folder](#84-nested-invocation-folder) | 4 | 4✅ | `v2/core/nested_invocation_folder_test.dart` | [→](#84-nested-invocation-folder) |
| 85 | [Command Usage Exit Code](#85-command-usage-exit-code) | 2 | 2✅ | `v2/core/command_usage_exit_code_test.dart` | [→](#85-command-usage-exit-code) |
| 86 | [Repeated Commands](#86-repeated-commands) | 5 | 5✅ | `v2/core/repeated_command_test.dart` | [→](#86-repeated-commands) |
| 87 | [Pipeline Arguments](#87-pipeline-arguments) | 11 | 11✅ | `v2/core/pipeline_arguments_test.dart` | [→](#87-pipeline-arguments) |
| 88 | [Configuration Name](#88-configuration-name) | 4 | 4✅ | `v2/core/config_name_test.dart` | [→](#88-configuration-name) |
| — | **Total** | **1374** | **1374✅** | | |

> Every row links to a section, and the counts are measured from
> `dart test --reporter json -j 1` rather than maintained by hand. Run it
> serially: several files in this suite share process state and report
> spurious failures under `-j 4`.
>
> Three files — mklink executor, repository id lookup, workspace utils — carry
> no ID in their test names, so their tables describe the tests by behaviour
> and leave the ID column blank rather than invent identifiers the tests do
> not have.

---

## 1. Command Prefix Matching

**Test file:** `test/v2/command_prefix_test.dart`

Tests for `ToolDefinition.findCommand` prefix matching logic.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_CPM_01a–c | Exact name match (3 tests) | ✅ | `versioner`, `compiler`, `cleanup` match exactly. |
| BB_CPM_02a–c | Exact alias match (3 tests) | ✅ | Single-char, multi-char, and `clean` alias match. |
| BB_CPM_03a–d | Unambiguous name prefix (4 tests) | ✅ | `vers`, `version`, `dep`, `depen` resolve uniquely. |
| BB_CPM_04a–d | Ambiguous prefix returns null (4 tests) | ✅ | `co` → null, etc. Ambiguous prefixes handled. |
| BB_CPM_05a–d | `findCommandsWithPrefix` (4 tests) | ✅ | Returns all matching commands for a prefix. |
| BB_CPM_06a–b | Unknown command returns null (2 tests) | ✅ | `xyz`, empty string → null. |
| BB_CPM_07a–d | Exact match priority over prefix (4 tests) | ✅ | `run` matches `run` not `runner`. |

---

## 2. Execute Placeholder Resolver

**Test file:** `test/v2/execute_placeholder_test.dart`

Comprehensive tests for `ExecutePlaceholderResolver` — 55 tests covering all placeholder types.

### Path Placeholders (BLDBAS-EPH-01–04)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_EPH_01 | `%{root}` resolves to workspace root | ✅ | Absolute workspace root path. |
| BB_EPH_02 | `%{folder}` resolves to absolute path | ✅ | Current folder absolute path. |
| BB_EPH_03 | `%{folder.name}` resolves to basename | ✅ | Folder basename only. |
| BB_EPH_04 | `%{folder.relative}` resolves to relative path | ✅ | Path relative to workspace root. |

### Platform Placeholders (BLDBAS-EPH-05–07)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_EPH_05 | `%{current-os}` | ✅ | Operating system name. |
| BB_EPH_06 | `%{current-arch}` | ✅ | Architecture name. |
| BB_EPH_07 | `%{current-platform}` | ✅ | Combined os-arch platform. |

### Nature Existence (BLDBAS-EPH-08–11, 44–53)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_EPH_08–11 | `dart.exists`, `git.exists`, `flutter.exists`, `package.exists` | ✅ | Nature existence checks. |
| BB_EPH_44–53 | `console.exists`, `typescript.exists`, `vscode-extension.exists`, `buildkit.exists` + negatives | ✅ | All nature types covered. |

### Attribute Placeholders (BLDBAS-EPH-12–24)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_EPH_12–16 | Dart: `dart.name`, `dart.version`, `dart.sdk`, `dart.hasBuildRunner`, `dart.hasTests` | ✅ | Dart project attributes. |
| BB_EPH_17–20 | Git: `git.branch`, `git.commit`, `git.remote`, `git.isSubmodule` | ✅ | Git repository attributes. |
| BB_EPH_21–22 | Flutter: `flutter.platforms`, `flutter.isPlugin` | ✅ | Flutter project attributes. |
| BB_EPH_23–24 | VS Code: `vscode-extension.name`, `vscode-extension.publisher` | ✅ | VS Code extension attributes. |

### Convenience Aliases (BLDBAS-EPH-39–43)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_EPH_39–43 | `project-name`, `project-version` and variants | ✅ | Shorthand aliases for common properties. |

### Expression & Error Handling (BLDBAS-EPH-25–38, 54–55)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_EPH_25 | Unknown placeholder error | ✅ | Throws `UnresolvedPlaceholderException`. |
| BB_EPH_26–29 | Ternary expressions | ✅ | `%{condition?then:else}` evaluation. |
| BB_EPH_30–32 | Full command resolution | ✅ | Multiple placeholders in one command string. |
| BB_EPH_33–35 | Condition checking | ✅ | Condition evaluation for ternary logic. |
| BB_EPH_36, 55 | Placeholder help text | ✅ | Help topic content generation. |
| BB_EPH_37–38 | UnresolvedPlaceholderException | ✅ | Exception message and properties. |
| BB_EPH_54 | `skipUnknown` mode | ✅ | Leave unknown placeholders unchanged. |

---

## 3. Macro Expansion

**Test file:** `test/v2/macro_expansion_test.dart`

Tests for `MacroExpander` — positional placeholders ($1–$9), rest placeholder ($$), nested macros, and edge cases.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_MAC_01 | Simple macro without placeholders (2 tests) | ✅ | Macro expansion without args. |
| BB_MAC_02 | Single placeholder `$1` (2 tests) | ✅ | First argument substitution. |
| BB_MAC_03 | Multiple placeholders `$1 $2` (2 tests) | ✅ | Multi-argument substitution. |
| BB_MAC_04 | Rest placeholder `$$` (2 tests) | ✅ | All remaining arguments. |
| BB_MAC_05 | Combined `$n` and `$$` | ✅ | Named + rest args together. |
| BB_MAC_06 | Nested macro expansion | ✅ | Macro referencing another macro. |
| BB_MAC_07 | Missing arguments use empty strings (3 tests) | ✅ | Graceful handling of missing args. |
| BB_MAC_08 | Undefined macro | ✅ | Returns original tokens unchanged. |
| BB_MAC_09 | Multiple macros in args | ✅ | Multiple macro invocations in one line. |
| BB_MAC_10 | `@` in middle of token is literal | ✅ | Not treated as macro prefix. |
| BB_MAC_11 | Quoted arguments with spaces (2 tests) | ✅ | Quoted args preserved as single arg. |
| BB_MAC_12 | Escaping | ✅ | Escape sequences in macros. |
| — | `getRequiredArgCount` (5 tests) | ✅ | Counts required arguments from placeholders. |

---

## 4. CLI Argument Parser

**Test file:** `test/v2/core/cli_arg_parser_test.dart`

Exhaustive tests for `CliArgs` — 96 tests covering option parsing, command extraction, bundled flags, and complex command lines.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_CLI_1–5 | `CliArgs` constructor and defaults | ✅ | Default values, empty args. |
| BB_CLI_6–8 | `effectiveRecursive`, `isHelpOrVersion` | ✅ | Computed properties. |
| BB_CLI_9–12 | `toProjectTraversalInfo`, `toGitTraversalInfo` | ✅ | Traversal conversion. |
| BB_CLI_13–15 | `PerCommandArgs` | ✅ | Per-command option parsing. |
| BB_CLI_16–32 | Long options (`--help` through `--build-order`) | ✅ | All long option flags. |
| BB_CLI_33–44 | Short options (`-h` through `-f`) | ✅ | All abbreviations. |
| BB_CLI_45–49 | Bundled short options (`-rv`, `-rvb`) | ✅ | Combined flag bundles. |
| BB_CLI_50–55 | Commands parsing | ✅ | Command extraction from args. |
| BB_CLI_56–62 | Per-command options | ✅ | Options scoped to commands. |
| BB_CLI_63–68 | Positional arguments, extra/unknown | ✅ | Arg list handling edge cases. |
| BB_CLI_69–80 | Complex command lines (buildkit, testkit, git) | ✅ | Real-world scenarios. |
| BB_CLI_81–84 | Conflicting abbreviations (`-c`) | ✅ | Abbreviation collision handling. |
| BB_CLI_85–88 | Nested tool options | ✅ | Parent-child option passing. |
| BB_CLI_89–92 | Macro/define greedy positional parsing, `--modes` | ✅ | Modes flag and define parsing. |
| BB_NEGFLAG_1–8 | Negatable flags and flag defaults | ✅ | `--no-<flag>` for a declared negatable flag, declared flag defaults, and the narrowing that leaves every other `--no-` name alone. |

---

## 5. CommandDefinition

**Test file:** `test/v2/core/command_definition_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_CMD_1–3 | GitTraversalOrder enum | ✅ | innerFirst, outerFirst, topRepo values. |
| BB_CMD_4–5 | Creation with required/all fields | ✅ | Constructor variants. |
| BB_CMD_6–8 | `allOptions` with/without traversal | ✅ | Option collection based on traversal. |
| BB_CMD_9–10 | Command option ordering | ✅ | Options maintain declaration order. |
| BB_CMD_11–13 | Usage string generation | ✅ | With/without aliases. |
| BB_CMD_14 | `toString` | ✅ | Debug string representation. |
| BB_CMD_15 | Required natures configuration | ✅ | Nature constraints. |

---

## 6. Completion Generator

**Test file:** `test/v2/core/completion_generator_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_CMP_1–10 | Bash completion | ✅ | Function, commands, options, no-commands tools. |
| BB_CMP_11–20 | Zsh completion | ✅ | Same coverage for zsh. |
| BB_CMP_21–30 | Fish completion | ✅ | Same coverage for fish. |

---

## 7. Features — Modes, Defines, Macros, Pipelines

**Test file:** `test/v2/core/features_test.dart`

Tests for the recently implemented features: modes, persistent defines, runtime macros, and pipelines.

### Modes

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_MOD_01 | `--modes` flag parsed correctly | ✅ | Single and comma-separated modes. |
| BB_MOD_02 | Mode-specific defines activated | ✅ | DEV mode activates DEV defines. |
| BB_MOD_03 | Multiple modes merge | ✅ | DEV,CI modes both applied. |
| BB_MOD_04 | No modes = global defines only | ✅ | Base behavior without modes. |

### Defines

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_DEF_01 | `:define key=value` adds persistent define | ✅ | Define command processing. |
| BB_DEF_02 | `:defines` lists all defines | ✅ | List command output. |
| BB_DEF_03 | `:undefine key` removes define | ✅ | Remove command processing. |
| BB_DEF_04 | Define placeholder `@{key}` resolution | ✅ | Substitution in YAML values. |

### Macros

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_MCR_01 | `:macro name=command` adds macro | ✅ | Macro definition. |
| BB_MCR_02 | `:macros` lists all macros | ✅ | List command output. |
| BB_MCR_03 | `:unmacro name` removes macro | ✅ | Remove command. |
| BB_MCR_04 | `@name` expands macro | ✅ | Macro invocation. |
| BB_MCR_05 | Macro with `$1` placeholder | ✅ | Positional argument substitution. |

### Execute Placeholders (in features context)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_PLH_02–04 | `folder.name`, `folder.relative`, `root` | ✅ | Path placeholders in execute context. |
| BB_PLH_05–06 | Dart property and ternary expressions | ✅ | Nature-aware placeholders. |
| BB_PLH_07–08 | `current-os`, `current-platform` | ✅ | Platform placeholders. |

### Pipelines

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_PIP_01 | Pipeline loads from master YAML | ✅ | Pipeline definition parsing. |
| BB_PIP_02 | Pipeline phases (precore, core, postcore) | ✅ | Phase ordering. |
| BB_PIP_03 | `shell:` command prefix | ✅ | Shell execution. |
| BB_PIP_04 | `shell-scan:` command prefix | ✅ | Shell with folder scanning. |
| BB_PIP_05 | `stdin:` command prefix | ✅ | Stdin piping. |
| BB_PIP_06 | `tool:` command prefix | ✅ | Nested tool execution. |
| BB_PIP_07 | Option precedence in pipelines | ✅ | Step options override pipeline. |
| BB_PIP_08 | Pipeline dry-run | ✅ | Preview without execution. |
| BB_PIP_09 | Multi-workspace pipeline | ✅ | Cross-workspace execution. |
| BB_PIP_10 | Pipeline step placeholder resolution | ✅ | `%{...}` in pipeline steps. |

---

## 8. Help Generator

**Test file:** `test/v2/core/help_generator_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_HLP_1–10 | Tool help output | ✅ | Name, version, description, usage, options, commands, aliases, hidden, footer, hint. |
| BB_HLP_11–20 | Command help output | ✅ | Name, description, aliases, options, traversal, per-command filters, examples, usage. |
| BB_HLP_21–33 | Summary help | ✅ | Basic usage, multi-command list, truncation, flag/option formatting, defaults. |
| BLDBAS-HLP-34 | Details and exit codes | ✅ | A command's `details` follow its description and its `exitCodes` get their own section before the examples; neither without them. |
| BLDBAS-HLP-35 | Prefixless commands | ✅ | Tool help, command help and the usage summary of a tool with `prefixlessCommands` name the commands without the colon. |
| BLDBAS-HLP-36 | Wide options | ✅ | An option wider than the column gets its description on the next line at the column; one that fits stays on its line. |
| BLDBAS-HLP-37 | Code spans outside the zone | ✅ | A footer's code span (`` `lib/**/*.dart` ``) is written without its backticks when nothing renders the help. |
| BLDBAS-HLP-38 | Code spans in the zone | ✅ | Rendered plain and styled, the code span keeps its asterisks; the markdown around it is still rendered. |
| BLDBAS-HLP-39 | Code spans in descriptions | ✅ | A command's and an option's description keep their code spans through the rendering. |
| BLDBAS-HLP-40 | Plain help | ✅ | `generatePlainToolHelp` (special_commands) writes the footer's code span the same way, outside and inside the zone. |
| BLDBAS-HLP-41 | Framework option globs | ✅ | `--include-test-projects`, `--test-projects-only` and `--no-skip` keep `zom_*` and `*_skip.yaml` in rendered help. |

---

## 9. OptionDefinition

**Test file:** `test/v2/core/option_definition_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_OPT_1–7 | Flag options | ✅ | `.flag()` constructor, negatable, defaults. |
| BB_OPT_8–14 | Value options | ✅ | `.option()` constructor, abbreviations, allowed values. |
| BB_OPT_15–18 | Multi options | ✅ | `.multi()` constructor, multiple values. |
| BB_OPT_19–22 | `toString`, `usageString` | ✅ | Display formatting. |
| BB_OPT_23–25 | `isPerCommand` tagging | ✅ | Per-command vs global scope. |
| BB_OPT_26–28 | Standard traversal options | ✅ | Built-in option instances. |

---

## 10. ToolDefinition

**Test file:** `test/v2/core/tool_definition_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_TDF_1–8 | Construction and properties | ✅ | Name, description, version, mode, features. |
| BB_TDF_9–15 | Command lookup | ✅ | `findCommand`, `findCommandsWithPrefix`. |
| BB_TDF_16–22 | `isValidCommand`, hidden, default | ✅ | Command validation and defaults. |
| BB_TDF_23–30 | `allOptions`, `usageString` | ✅ | Option collection and display. |
| BB_TDF_31–40 | Single/multi-command modes | ✅ | Mode-specific behavior. |
| BB_TDF_41–48 | DSL builder API | ✅ | `ToolDefinition.build()` pattern. |
| BB_TDF_49–55 | `copyWith`, `CommandListOps` | ✅ | `.without()`, `.replacing()`, `.plus()`. |

---

## 11. ToolDefinition Serializer

**Test file:** `test/v2/core/tool_definition_serializer_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_SER_1–5 | Round-trip fidelity | ✅ | Serialize → deserialize preserves all fields. |
| BB_SER_6–10 | Minimal/full fields | ✅ | Handles sparse and complete definitions. |
| BB_SER_11–15 | Commands and options | ✅ | Nested structures serialize correctly. |
| BB_SER_16–19 | Nested tools, aliases, edge cases | ✅ | Complex definition scenarios. |
| BLDBAS-SER-18 | Command natures | ✅ | A command's `works_with_natures` and `required_natures` survive the dump, so a wired multi-command tool runs in its projects. |

---

## 12. Wiring Loader

**Test file:** `test/v2/core/wiring_loader_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_WIR_1–5 | YAML loading | ✅ | Load wiring definitions from YAML files. |
| BB_WIR_6–10 | Command wiring | ✅ | Wire commands from parent to nested tools. |
| BB_WIR_11–14 | Option resolution | ✅ | Resolve options across wired tools. |
| BB_WIR_15–17 | Configuration merging | ✅ | Merge wiring config with tool definitions. |
| BLDBAS-WRL-18 | A standalone entry named by its key | ✅ | `fakegen: {binary: <absolute path>}` wires `:fakegen` and runs that binary. |
| BLDBAS-WRL-19 | YAML replaces the code default of the same command | ✅ | Also with another binary (a path). |
| BLDBAS-WRL-20 | A standalone entry's command | ✅ | Its `name`, else the base name of its binary (folder and `.exe` stripped). |
| BLDBAS-WRL-21 | The nested tool's `--force` | ✅ | `supportsForce` is set when the wired tool's definitions declare `--force`, else not. |

---

## 13. Pipeline Config

**Test file:** `test/v2/core/pipeline_config_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_PPC_1–3 | Step definitions | ✅ | Pipeline step parsing from YAML. |
| BB_PPC_4–6 | Option inheritance | ✅ | Steps inherit pipeline options. |
| BB_PPC_7–9 | YAML pipeline configuration | ✅ | Full pipeline YAML loading. |
| BLDBAS-PLC-12 | Step handler prefixes | ✅ | A registered handler's prefix (`d4rt`) is a command; without the registration it stays unknown. |

---

## 14. Pipeline Executor

**Test file:** `test/v2/core/pipeline_executor_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_PPE_1 | Step ordering | ✅ | Steps execute in declared order. |
| BB_PPE_2 | Error handling | ✅ | Step failures propagate correctly. |
| BB_PPE_3 | Dry-run behavior | ✅ | Preview without execution. |
| BB_PPE_4 | Multi-step execution | ✅ | Sequential step processing. |
| BLDBAS-PLX-9 | A step's short-form options | ✅ | A step written with `-s` / `-R` keeps its own value; the run's is not appended (it would be the option twice). |
| BLDBAS-PLX-10 | Step handlers | ✅ | A handler command runs in-process through its handler; a dry run only previews it; a failing handler fails the pipeline. |

---

## 15. ToolRunner

**Test file:** `test/v2/core/tool_runner_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_TRN_1–8 | Command dispatch | ✅ | Routing to correct command executors. |
| BB_TRN_9–14 | Option parsing | ✅ | Global and per-command options. |
| BB_TRN_15–20 | Help/version output | ✅ | `--help`, `--version`, `help <command>`. |
| BB_TRN_21–26 | Verbose/dry-run modes | ✅ | `--verbose`, `--dry-run` propagation. |
| BB_TRN_27–32 | Error handling | ✅ | Invalid commands, missing args. |
| BB_TRN_33–38 | Help topic dispatch | ✅ | `help <topic>` displays topic content. |
| BB_TRN_39–42 | Integration with ToolDefinition | ✅ | Full lifecycle with real definitions. |
| BLDBAS-RUN-81 | Pipeline step handlers | ✅ | `ToolRunner.pipelineStepHandlers` loads handler commands and runs them in-process. |

---

## 16. ToolRunner — Nested Tools

**Test file:** `test/v2/core/tool_runner_nested_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_NTR_1–5 | Parent-child dispatch | ✅ | Parent routes to nested tool. |
| BB_NTR_6–10 | Option inheritance | ✅ | Parent options forwarded to child. |
| BB_NTR_11–15 | Nested help | ✅ | `help` for nested commands. |
| BB_NTR_16–20 | Multi-level hierarchies | ✅ | Deeply nested tool chains. |
| BLDBAS-RUN-75 | `--nested`, single command, only `execute` | ✅ | A single-command tool whose executor implements only `execute` runs it once on the current directory (a generator buildkit runs nested). |
| BLDBAS-RUN-76 | `--nested`, a command without traversal, only `execute` | ✅ | The same for a command of a multi-command tool that does not require traversal. |

---

## 17. Nested Tool Executor

**Test file:** `test/v2/core/nested_tool_executor_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_NTE_1–4 | Nested command resolution | ✅ | Find and execute nested commands. |
| BB_NTE_5–8 | Argument forwarding | ✅ | Args passed through to nested tool. |
| BB_NTE_9–11 | Error propagation | ✅ | Nested errors bubble up correctly. |
| BB_NTE_12–14 | Lazy loading | ✅ | Nested tools loaded on demand. |
| BLDBAS-NTE-17 | A host's `--force` | ✅ | Forwarded to a nested tool that declares `--force`, not to one that does not (it would refuse it). |

---

## 18. Folder Scanner

**Test file:** `test/v2/traversal/folder_scanner_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_FSC_1–4 | Recursive scanning | ✅ | Deep directory scanning. |
| BB_FSC_5–8 | Non-recursive scanning | ✅ | Single-level scanning. |
| BB_FSC_9–12 | Exclusion patterns | ✅ | Glob-based dir exclusion during scan. |
| BB_FSC_13–15 | Hidden folder handling | ✅ | `.hidden` directories skipped. |
| BB_FSC_16–17 | Symlink behavior | ✅ | Symlinks not followed by default. |
| BLDBAS-V2-SCN-ALWAYS-1 | Always-skip folders at any depth | ✅ | Nested `ztmp/`, `build/`, `node_modules/` and `_ai/` holding a `pubspec.yaml` are never scanned. |
| BLDBAS-V2-SCN-ALWAYS-2 | Symlinked `_ai` mount | ✅ | A `_ai` link is not followed. |
| BLDBAS-V2-SCN-ALWAYS-3 | The set | ✅ | `kAlwaysSkipDirectories` holds `ztmp`, `_ai`, `build`. |
| BLDBAS-V2-SCN-ALWAYS-4 | `--no-skip` | ✅ | `ignoreSkipMarkers` walks into a marked folder but still not into `ztmp/` or `build/`. |
| BLDBAS-REC-1 | `recursive: false` | ✅ | A project whose `buildkit.yaml` says `recursive: false` keeps every tool's walk out of its subfolders, also with `-r`. |
| BLDBAS-REC-2 | Other values | ✅ | `recursive: true`, and a `recursive: false` nested under a tool section, do not stop the walk. |
| BLDBAS-V2-GIT-7 | `findTopRepo`, both shapes | ✅ | Nested repositories as submodule checkouts and as independent clones: the topmost repository is found from a nested project and from a nested repository (one run per shape). |

---

## 19. Nature Detector

**Test file:** `test/v2/traversal/nature_detector_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_NAT_1–6 | Dart package/console/server detection | ✅ | `pubspec.yaml` presence and content. |
| BB_NAT_7–12 | Flutter app/plugin detection | ✅ | Flutter SDK dependency. |
| BB_NAT_13–18 | Git repo/submodule detection | ✅ | `.git/` presence. |
| BB_NAT_19–24 | TypeScript detection | ✅ | `package.json` / `tsconfig.json`. |
| BB_NAT_25–30 | VS Code extension detection | ✅ | `package.json` with VS Code fields. |
| BB_NAT_31–34 | BuildKit project detection | ✅ | `buildkit.yaml` / `buildkit_master.yaml`. |
| BB_NAT_35–38 | Tom project detection | ✅ | `buildkit.yaml` / `tom_master.yaml`. |
| BLDBAS-NAT-39–41 | Project identity | ✅ | `project_id`, `name`, `description`, `license` from `buildkit.yaml`; `project-id` / `short-id` are no id; `tom_project.yaml` marks nothing. |

---

## 20. Nature Filter

**Test file:** `test/v2/traversal/nature_filter_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_NTF_1–5 | Required nature filtering | ✅ | Filter folders by required natures. |
| BB_NTF_6–10 | Glob pattern matching | ✅ | Glob-based folder selection. |
| BB_NTF_11–15 | Include/exclude combinations | ✅ | Combined filter logic. |
| BB_NTF_16–20 | Multi-nature conditions | ✅ | AND/OR nature requirements. |

---

## 21. Filter Pipeline

**Test file:** `test/v2/traversal/filter_pipeline_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-FLT-1–4, 30–34 | Project filter | ✅ | `--project` by folder pattern, `project_id` and name from `buildkit.yaml`, case-insensitive, mixed. |
| BLDBAS-FLT-41–47 | Project filter by path | ✅ | Absolute paths (native, forward-slash, backslash) and paths through links. |
| BLDBAS-FLT-5–8, 35–36 | Exclude filter | ✅ | Path patterns, names, globs, project ids and names. |
| BLDBAS-FLT-9–14 | Test projects and combinations | ✅ | `zom_*` excluded by default, `--test`, `--test-only`; include and exclude together. |
| BLDBAS-FLT-15–20 | Git-mode filters | ✅ | `--modules`, `--skip-modules`, path exclude and `zom_*` on the repositories of a workspace-shaped fixture, once with submodule checkouts and once with independent clones (each run counted). |
| BLDBAS-FLT-21–24 | FolderScanner | ✅ | Recursive and root-only scans, recursion excludes, hidden folders. |
| BLDBAS-FLT-25–27 | GitRepoFinder | ✅ | On a fixture tree, never the live workspace, in both shapes: nested repositories found, as submodule checkouts (`.git` file) and as independent clones (`.git` folder the parent ignores); those under `build/`, `node_modules/` and hidden folders not; none in a plain folder. The skips of git mode: [§ 63](#63-git-mode-skips). |
| BLDBAS-FLT-28–29 | FolderSorter | ✅ | Inner-first and outer-first order. |
| BLDBAS-FLT-48 | FolderSorter ties | ✅ | Repositories at the same depth are ordered by path, whatever the order of the walk. |
| BLDBAS-FLT-37–40 | RepositoryIdLookup | ✅ | Id to name, case-insensitive, unknown ids unchanged, `isRepositoryId`. |

---

## 22. Build Order

**Test file:** `test/v2/traversal/build_order_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_BLD_1–4 | Topological sort | ✅ | Dependency-based ordering. |
| BB_BLD_5–8 | Cycle detection | ✅ | Circular dependency handling. |
| BB_BLD_9–12 | Independent package ordering | ✅ | Stable order for unrelated packages. |

---

## 23. Traversal Info

**Test file:** `test/v2/traversal/traversal_info_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_TVI_1–6 | Project traversal info construction | ✅ | Creation and defaults. |
| BB_TVI_7–12 | Git traversal info construction | ✅ | Git-specific traversal data. |
| BB_TVI_13–16 | Option merging | ✅ | CLI options merged into traversal info. |
| BB_TVI_17–22 | Serialization | ✅ | Traversal info to/from serialized form. |

---

## 24. Build Base Integration

**Test file:** `test/v2/traversal/build_base_integration_test.dart`

Full integration test using filesystem fixtures — end-to-end workspace scanning, detection, filtering, and ordering.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_INT_1–6 | Scanning with detection | ✅ | Scan + auto-detect natures. |
| BB_INT_7–12 | Filtering with natures | ✅ | Filter scanned results by nature. |
| BB_INT_13–17 | Build ordering | ✅ | Dependencies resolved + sorted. |
| BB_INT_18–22 | End-to-end traversal | ✅ | Full pipeline: scan → detect → filter → order. |

---

## 25. Comprehensive Traversal

**Test file:** `test/v2/traversal/traversal_comprehensive_test.dart`

56 tests covering complex workspace scenarios — the most thorough traversal test suite. The git traversal
tests (TRV-GIT-1–4) run on both shapes of nested repositories, submodule checkouts and independent clones
(`TraversalFixture(shape:)`); TRV-GIT-5 checks that `-i` and `-o` give the same order on both.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BB_CTV_1–10 | Complex workspace structures | ✅ | Multi-level, mixed project types. |
| BB_CTV_11–20 | Nested git repos | ✅ | Submodules, overlapping repos. |
| BB_CTV_21–30 | Mixed project types | ✅ | Dart + Flutter + TypeScript + VS Code. |
| BB_CTV_31–40 | Module boundaries | ✅ | Module inclusion/exclusion. |
| BB_CTV_41–45 | Skip files | ✅ | Various skip file scenarios. |
| BB_CTV_46–51 | Edge cases | ✅ | Empty dirs, symlinks, special chars. |

---

## 26. Pub Cache Integrity

**Test file:** `test/v2/core/pub_cache_integrity_test.dart`

`PubCacheIntegrity` stats every hosted entry of a project's `pubspec.lock`
against the pub cache. A locked package whose directory is missing produces no
resolution error — `dart pub get` reports success, because the lock is
satisfiable — and surfaces much later as `Undefined name` at every use site,
which reads as an upstream rename (scd8_aicx).

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-PCI-1 | Complete cache | ✅ | Every locked package present reports nothing. |
| BLDBAS-PCI-2 | Missing directory | ✅ | Reported with package, version and expected path. |
| BLDBAS-PCI-3 | Directory without `pubspec.yaml` | ✅ | Reported; repair deletes it first, since pub walks past a directory that exists. |
| BLDBAS-PCI-4 | Non-hosted sources | ✅ | `path` / `sdk` entries are not checked. |
| BLDBAS-PCI-5 | Unusual host directory | ✅ | Found under any host directory, so pub's encoding is not reproduced. |
| BLDBAS-PCI-6 | Unresolved project | ✅ | No lock file means nothing to check. |
| BLDBAS-PCI-7 | Report content | ✅ | Names package, path and remedy, and says it is not an API change. |
| BLDBAS-PCI-8 | `PUB_CACHE` | ✅ | The environment decides where the cache is. |

---

## 27. Console Encoding

**Test file:** `test/console_encoding_test.dart`

`decodeProcessOutput` turns a subprocess's raw bytes into a String. The bug it
exists for is double decoding: bytes already decoded once and decoded again
render as mojibake, and ENC07 pins that the reported shape does not come back.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| ENC01 | UTF-8 with non-ASCII | ✅ | Non-ASCII bytes decode to the expected characters. |
| ENC02 | Pure ASCII | ✅ | Round-trips unchanged. |
| ENC03 | Already a String | ✅ | Passed through rather than decoded a second time. |
| ENC04 | Null input | ✅ | Maps to the empty string. |
| ENC05 | Empty byte list | ✅ | Decodes to the empty string. |
| ENC06 | Malformed bytes | ✅ | Tolerated without throwing. |
| ENC07 | The reported mojibake | ✅ | The double-decode shape from the bug report is not reproduced. |
| ENC08 | `enableUtf8Console` | ✅ | Completes without throwing on this host. |
| ENC09 | `enableUtf8Console` twice | ✅ | Idempotent, so calling it repeatedly is safe. |

---

## 28. Output Format

**Test file:** `test/v2/core/output_format_test.dart`

`OutputFormat` parses a format name; `OutputSpec` parses `format:file`, where
the file half is optional and only the FIRST colon splits the two — a Windows
path in the file half would otherwise be cut at its drive letter.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-OUT-1 | Canonical names | ✅ | Parsed case-insensitively. |
| BLDBAS-OUT-2 | Aliases | ✅ | `text` / `markdown` resolve to their canonical formats. |
| BLDBAS-OUT-3 | Null, empty, unknown | ✅ | Return null rather than a default. |
| BLDBAS-OUT-4 | Format-only spec | ✅ | Targets stdout. |
| BLDBAS-OUT-5 | `format:file` | ✅ | The file path is captured. |
| BLDBAS-OUT-6 | Aliases inside a spec | ✅ | Resolve as they do standalone. |
| BLDBAS-OUT-7 | Trailing empty file part | ✅ | Yields no file, not an empty filename. |
| BLDBAS-OUT-8 | Only the first colon splits | ✅ | The file half may itself contain colons. |
| BLDBAS-OUT-9 | Null / empty / unknown format | ✅ | The whole spec returns null. |
| BLDBAS-OUT-10 | `defaultSpec` | ✅ | Plain format to stdout. |

---

## 29. Run Summary

**Test file:** `test/v2/core/run_summary_test.dart`

A skipped item is a SUCCESS that is listed separately: it must not affect the
exit code, and it must not be silently indistinguishable from work that ran.
`renderRunSummary` is what the operator reads at the end of a traversal.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| SUMM01 | `ItemResult.skipped` | ✅ | A skip is a non-failing success. |
| SUMM02 | Plain success | ✅ | Not marked skipped. |
| SUMM03 | Failure | ✅ | Not marked skipped. |
| SUMM04 | Skips in `fromItems` | ✅ | Do not count as failures. |
| SUMM05 | Empty item list | ✅ | Renders nothing. |
| SUMM06 | All success | ✅ | Renders the clean footer. |
| SUMM07 | Any failure | ✅ | Renders an Errors section instead of the clean footer. |
| SUMM08 | Error tally | ✅ | Counts distinct projects, not distinct failures. |
| SUMM09 | A skip | ✅ | Renders a Skipped section above the footer. |
| SUMM10 | Skips and errors | ✅ | Both sections render, skips first. |
| SUMM11 | Skip without a message | ✅ | Falls back to a default label. |
| SUMM12 | Item without a command name | ✅ | The colon segment is omitted. |
| SUMM13 | Block whitespace | ✅ | No leading or trailing newline. |
| SUMM14 | Timing | ✅ | Per command: projects, summed time, the three slowest; the total with startup and traversal; before the footer. |
| SUMM15 | No timing; minutes | ✅ | Untimed items render no Timing section; `2m 05.4s`. |
| SUMM16 | ToolRunner times projects | ✅ | Each item carries its duration and command; `runToCompletion` prints the Timing section. |
| SUMM17 | Pipeline timing | ✅ | A pipeline prints each command's time and its total. |
| SUMM18 | Projects at once | ✅ | More project time than the run took is reported as projects running at once, not as startup. |
| SUMM19 | No empty slowest list | ✅ | No slowest list when every project took next to no time. |
| SUMM20 | Pipeline timing text | ✅ | A multi-line command named by its first line; a dry run prints no timing. |
| SUMM21 | The `default` executor | ✅ | A failed or skipped item of a single-command tool's `default` executor is listed without `:default`. |

---

## 30. Mklink Executor

**Test file:** `test/v2/core/mklink_executor_test.dart`

Creates a symbolic link from two positional arguments. Replacing an existing
destination requires `--force`, so a link never silently overwrites something.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| — | Create a link | ✅ | Target and link are taken as positional arguments. |
| — | `--force` | ✅ | An existing destination is replaced. |
| — | Existing destination without `--force` | ✅ | Fails rather than overwriting. |

---

## 31. Repository Id Lookup

**Test file:** `test/v2/traversal/repository_id_lookup_test.dart`

Resolves a repository id from `tom_repository.yaml`, falling back to the folder
name so a repository without a declared name still resolves to something
stable.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| — | Resolution from metadata | ✅ | Ids come from `tom_repository.yaml`. |
| — | Case-insensitive lookup | ✅ | Id matching ignores case. |
| — | Unknown values | ✅ | Remain unchanged rather than being blanked. |
| — | Missing `name` | ✅ | Falls back to the folder name. |

---

## 32. Workspace Utils

**Test file:** `test/v2/workspace_utils_test.dart`

Three concerns: where the workspace root is, which directories a scan descends
into, and whether the paths a caller passed stay inside the execution root. The second is a containment
check — an absolute path or a `..` that escapes the root is refused, so a tool
cannot be pointed at the rest of the filesystem by argument.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| — | Root: nearest marker | ✅ | `findWorkspaceRootOrNull` returns the nearest directory with `buildkit_master.yaml`, from below or from the root itself. |
| — | Root: nested workspace | ✅ | The inner workspace wins over the one around it. |
| — | Root: not outside an unmanaged clone | ✅ | A start inside a clone a `repos.yaml` above lists under `unmanaged:` has no root unless the clone has its own `buildkit_master.yaml`. |
| — | Root: retired markers | ✅ | `tom_workspace.yaml`, `tom.code-workspace`, `.tom_metadata/` below the root mark nothing. |
| — | Root: none | ✅ | Without `buildkit_master.yaml` the answer is null, not the start path. |
| — | Root: deprecated finder | ✅ | `findWorkspaceRoot` keeps its start-path fallback. |
| — | Always-skip directories | ✅ | A recursive scan skips `ztmp` and the other always-skip directories. |
| — | `ztmp` registration | ✅ | Registered as an always-skip directory. |
| — | No project patterns | ✅ | Validation returns null. |
| — | Ids, names, globs | ✅ | Non-absolute patterns are accepted. |
| — | Absolute path equal to the root | ✅ | Accepted. |
| — | Absolute path within the root | ✅ | Accepted. |
| — | Absolute path outside the root | ✅ | Rejected. |
| — | Several patterns, one offending | ✅ | Rejected on the first offender. |
| — | Scan equal to the root | ✅ | Accepted. |
| — | Scan within the root | ✅ | Accepted. |
| — | Scan outside the root | ✅ | Rejected. |
| — | Relative scan inside the root | ✅ | Accepted, resolved against the cwd. |
| — | Relative scan escaping via `..` | ✅ | Rejected. |
| — | Existence: no patterns | ✅ | Returns null. |
| — | Existence: id / name patterns | ✅ | Ignored — they are not paths. |
| — | Existence: glob patterns | ✅ | Ignored, since a glob may legitimately match nothing. |
| — | Existence: relative path present | ✅ | Accepted. |
| — | Existence: relative non-glob absent | ✅ | Rejected. |
| — | Existence: absolute present | ✅ | Accepted. |
| — | Existence: absolute absent within the root | ✅ | Rejected. |
| — | Existence: several, one missing | ✅ | Rejected on the first missing path. |

---

## 33. Command Option Position

**Test file:** `test/v2/core/command_option_position_test.dart`

The parser routes an option by WHERE it was written: before the command name it
lands in `extraOptions`, after it in `commandArgs[<command>].options`. An
executor reading only one silently ignored the other — and the documented form
is the trailing one, so the form everyone is told to use was the one being
dropped. `CliArgs.optionsFor` merges both.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-OPTPOS-1 | Option before the command | ✅ | Found. |
| BLDBAS-OPTPOS-2 | Option after the command | ✅ | Found — this is the case that was dropped. |
| BLDBAS-OPTPOS-3 | Abbreviated option after the command | ✅ | Keeps its value. |
| BLDBAS-OPTPOS-4 | Both positions | ✅ | The per-command one wins. |
| BLDBAS-OPTPOS-5 | Aliases | ✅ | Options land under the name the caller typed, so a short form must be named; the lookup finds nothing without it. |
| BLDBAS-OPTPOS-6 | Command with no options | ✅ | Yields the globals. |

---

## 34. Dry-run Contract

**Test file:** `test/v2/core/dry_run_contract_test.dart`

A tool that does not implement a dry run must REFUSE `-n` / `--dry-run` rather
than accept the flag and do the work anyway — accepting it is the failure, not
a convenience. Help follows the same feature flag, so a tool never advertises a
mode it does not have, and the flag is forwarded to a nested tool only when
that tool supports it.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-DRYRUN-1 | `-n` and `--dry-run` refused | ✅ | A tool declaring `dryRun: false` refuses both spellings and writes nothing. |
| BLDBAS-DRYRUN-2 | The refusal message | ✅ | Names the tool and says it has no dry-run mode. |
| BLDBAS-DRYRUN-3 | Supporting tool | ✅ | The guard does not fire. |
| BLDBAS-DRYRUN-4 | Without the flag | ✅ | The same tool still runs normally. |
| BLDBAS-DRYRUN-5 | `-n` with `--help` | ✅ | Shows help rather than refusing. |
| BLDBAS-DRYRUN-6 | Help, no dry-run mode | ✅ | The flag is not advertised. |
| BLDBAS-DRYRUN-7 | Help, dry-run mode | ✅ | The flag is advertised. |
| BLDBAS-DRYRUN-8 | `allGlobalOptions` | ✅ | Omits dry-run when the feature is off. |
| BLDBAS-DRYRUN-9 | Nested, unsupported | ✅ | `--dry-run` is not forwarded. |
| BLDBAS-DRYRUN-10 | Nested, supported | ✅ | `--dry-run` is forwarded. |
| BLDBAS-DRYRUN-11 | Host dry run, unsupported nested tool | ✅ | Reported instead of being run. |
| BLDBAS-DRYRUN-12 | Host dry run, supported nested tool | ✅ | Still run. |
| BLDBAS-DRYRUN-13 | Command-scoped help | ✅ | Follows the flag too. |

---

## 35. Tool Origin

**Test file:** `test/v2/core/tool_origin_test.dart`

A version banner that does not say WHICH copy printed it cannot settle the
question it is asked for. Under AOT the answer is the running executable; under
JIT it is the SCRIPT, not the `dart` that ran it — reporting the interpreter
would name the same path for every tool on the machine.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-ORIGIN-1 | AOT binary | ✅ | Reports the executable that is running. |
| BLDBAS-ORIGIN-2 | JIT run | ✅ | Reports the script, not the `dart` that ran it. |
| BLDBAS-ORIGIN-3 | The three source origins | ✅ | Distinguishable from one another. |
| BLDBAS-ORIGIN-4 | Windows `dart` | ✅ | Recognised as an interpreter. |
| BLDBAS-DARTEXE-1–8 | `resolveDartExecutable` | ✅ | The same question asked where getting it wrong re-enters the tool: an AOT tool must never resolve to itself. DART_SDK, FLUTTER_ROOT, PATH (a Flutter `bin/` on PATH supplies its bundled `cache/dart-sdk/bin/dart`, since on Windows it holds only `dart.bat`), and the bare-name last resort. |
| BLDBAS-ORIGIN-5–6 | The origin line written literally | ✅ | A Windows path marked literal keeps its backslashes through the console-markdown rendering; the runner writes the origin line under `--version` marked literal. |

---

## 36. Pub Cache Pre-flight

**Test file:** `test/v2/core/pub_cache_preflight_test.dart`

The two shared entry points that let a caller act on §26's check in an `if`:
`PubCacheIntegrity.preflight` for any tool, and
`CommandExecutor.pubCachePreflight` for an executor, which returns a failure
`ItemResult`. Every test injects a fake cache, so none can be perturbed by the
state of the real `~/.pub-cache`.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-PCPF-1 | Complete cache | ✅ | Returns null — nothing to stop for. |
| BLDBAS-PCPF-2 | Missing package | ✅ | Names the package, its location and the repair, and does not name a package the cache can supply. |
| BLDBAS-PCPF-3 | Unresolved project | ✅ | No lock means nothing can be missing from it, so this is not a finding. |
| BLDBAS-PCPF-4 | Executor, complete cache | ✅ | The executor proceeds to its real work. |
| BLDBAS-PCPF-5 | Executor, missing package | ✅ | Stopped with a failure naming the package, before its real work. |
| BLDBAS-PCPF-6 | Failure content | ✅ | Carries the full report — expected path, repair, and that it is not an API change. |

---

## 37. Coverage Doc Guard

**Test file:** `test/test_coverage_doc_test.dart`

This document is the thing being tested. It had drifted 141 tests and seven
files behind the suite before anyone measured it, and drifted the same way
again afterwards — four files added since carried no row. The failure is quiet
by construction: a stale document still reads as current.

Only the two rot modes decidable WITHOUT running the suite are guarded, which
is what keeps the check cheap. A row whose count disagrees with the tests that
file really runs needs a live run, and is left to the instruction above:
measure with `dart test --reporter json -j 1`.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-COVDOC-1 | Every test file has a row | ✅ | A new test file with no row fails here — the drift that actually happened. |
| BLDBAS-COVDOC-2 | The total matches its rows | ✅ | Catches a row updated without the footer, or the reverse. |

---

## 38. Seam Engine

**Test file:** `test/seams/seams_test.dart`

The engine of `package:tom_build_base/seams.dart`. Each primitive is held on
the shapes that make a naive scan wrong, each walk on a fixture tree written
under the package's `ztmp/`, and each rule with a case that must fail beside
one that must pass.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| SEAMS-SRC-1 | Directives | ✅ | Read up to the first declaration; a commented-out or quoted directive is not one; a one-line block comment does not end the scan; a conditional alternative is one. |
| SEAMS-SRC-2 | Comment stripping | ✅ | Strings (raw ones too) are kept whole and line breaks survive. |
| SEAMS-SRC-3 | Interpolation | ✅ | A quote inside `${…}` does not end the string. |
| SEAMS-SRC-4 | Top-level declarations | ✅ | Classified by keyword, including a return type on its own line and a record return type. |
| SEAMS-SRC-5 | Call arguments | ✅ | End at the matching parenthesis, past one inside a string. |
| SEAMS-SRC-6 | Top-level variables | ✅ | Only with `includeVariables`; every declarator, generic types and initializers read correctly. |
| SEAMS-GRAPH-1–3 | Import closures | ✅ | Package, sibling and per-directory walks, and what an entry point reaches. |
| SEAMS-GRAPH-4–5 | Pubspecs and packages | ✅ | Three blocks with path, runtime and SDK dependencies apart; packages by directory and by prefix, never in hidden folders. |
| SEAMS-GRAPH-6–7 | Dependency reach | ✅ | Path dependencies followed with the chain named; an unresolved hosted dependency reported; a resolved one followed through `package_config.json`. |
| SEAMS-GRAPH-8 | Exported declarations | ✅ | `show`, `hide` and parts applied; declared type names. |
| SEAMS-GRAPH-9 | Exported variables | ✅ | Only with `includeVariables`; `show` and `hide` applied. |
| SEAMS-RULE-1–3 | Entry-point rules | ✅ | A banned package, a banned URI, a missing required package and a missing entry point each fail; a conforming entry point passes. |
| SEAMS-UP-1–5 | Climbing to a root | ✅ | Upward literals in path calls and `.parent` climbs are reported with their line; directives, data and comments are not. |
| SEAMS-RUN-1–3 | Running audits | ✅ | Exit 0 with the given sentence, quiet output, exit 1 naming every violation; roots found by their landmarks. |

---

## 39. CI Lock

**Test file:** `test/ci/ci_lock_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| CI-LOCK-1 | Take and release | ✅ | A free lock is taken at once; release is idempotent. |
| CI-LOCK-2 | One holder | ✅ | A second holder waits, and the wait is reported. |
| CI-LOCK-3 | A session's mkdir | ✅ | A lock taken with a plain `mkdir` is honoured. |
| CI-LOCK-4 | Released on failure | ✅ | The runner releases the lock when a child fails. |

---

## 40. CI Process Runner

**Test file:** `test/ci/ci_process_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| CI-STEP-1 | Whole logs | ✅ | Every line of every command goes to the log, in order. |
| CI-STEP-2 | First failure stops | ✅ | A failing command stops the step. |
| CI-STEP-3 | Cannot start | ✅ | A missing executable is a red, not a crash. |
| CI-STEP-4 | Test counts | ✅ | Read from the last progress line, through colours and carriage returns. |

---

## 41. CI Run, Summary and Tool

**Test file:** `test/ci/ci_run_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| CI-SUMMARY-1–4 | The summary line | ✅ | Green names the stages and logs; red names every red step and its log; nothing run is red; skips are counted apart. |
| CI-STAGES-1–2 | Stage resolution | ✅ | `all` expands in order, repeats dropped, unknown names throw; `inAll` leaves a stage out of `all` only. |
| CI-STAGES-3 | Test tags | ✅ | Counted only from an annotation in a test file. |
| CI-STAGES-4–5 | Packages and the lock path | ✅ | Named relative to the root, Flutter detected; the lock path's three cases. |
| CI-RUN-1–3 | A whole run | ✅ | Stages past a red with one log per step and `summary.txt`; a step needing a missing flutter is red without running; a step that does not produce its file is red. |
| CI-TOOL-1–2 | The command line | ✅ | One command per stage plus `all`; the named stages run once, in order; a red summary is a failed result. |

---

## 42. Flutter Package Check

**Test file:** `test/v2/traversal/flutter_package_test.dart`

`isFlutterPackage` / `pubspecDeclaresFlutterSdk`: the one rule for "is this a Flutter package?" that the nature
detector, `ci.dart` and the tools (testkit's choice of `flutter test`) share.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-FLP-1 | Flutter SDK dependency | ✅ | `dependencies: flutter: sdk: flutter` counts. |
| BLDBAS-FLP-2 | Plain Dart package | ✅ | No Flutter dependency, or none at all. |
| BLDBAS-FLP-3 | `flutter_test` alone | ✅ | A dev dependency on `flutter_test` does not count. |
| BLDBAS-FLP-4 | `flutter` from pub.dev | ✅ | A hosted `flutter` constraint is not the SDK. |
| BLDBAS-FLP-5 | Map input | ✅ | A plain `Map` works like a `YamlMap`; null and text are false. |
| BLDBAS-FLP-6 | From disk | ✅ | `isFlutterPackage` reads the pubspec. |
| BLDBAS-FLP-7 | Missing or unreadable pubspec | ✅ | False, no exception. |
| BLDBAS-FLP-8 | One rule | ✅ | `ciIsFlutterPackage` and `NatureDetector` agree on a Flutter package. |

---

## 43. Context Boundaries

**Test file:** `test/v2/boundaries/context_boundaries_test.dart`

`checkContextBoundaries` over fixture packages (two contexts and shared code, written to a temporary folder), and the
directive scanner it reads imports with.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-CB-1 | Directives | ✅ | Imports, exports, parts, `part of` and conditional imports, with their URIs and lines. |
| BLDBAS-CB-2 | Comments and strings | ✅ | A directive inside a comment, a string or an interpolation does not count. |
| BLDBAS-CB-3 | Clean package | ✅ | Public entries, shared code and a part file: clean, with library and import counts. |
| BLDBAS-CB-4 | `internal-import` | ✅ | Importing another context's internal library names file, line, imported library and context. |
| BLDBAS-CB-5 | `undeclared-dependency` | ✅ | Importing a context not in `dependsOn`, even its public entry. |
| BLDBAS-CB-6 | Exports | ✅ | An export crosses a boundary like an import. |
| BLDBAS-CB-7 | Part files | ✅ | A part file's imports belong to its library's context. |
| BLDBAS-CB-8 | Shared code | ✅ | Libraries no context claims import and are imported freely. |
| BLDBAS-CB-9 | Rotted rules | ✅ | A glob, a public entry and a dependency that match nothing are rule errors. |
| BLDBAS-CB-10 | Overlap | ✅ | A library two contexts claim is a rule error. |
| BLDBAS-CB-11 | No rules | ✅ | Not measured, never clean. |
| BLDBAS-CB-12 | Invalid section | ✅ | A section without contexts, or a context defined twice. |
| BLDBAS-CB-13 | Tests | ✅ | `test/` is read only when asked; its context globs can rot too. |
| BLDBAS-CB-14 | JSON | ✅ | The report renders every finding with file, line and imported library. |

---

## 44. Item Exit Codes and Process Trees

**Test file:** `test/v2/core/item_exit_code_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-EXIT-1 | Default exit codes | ✅ | A success is 0, a failure without its own code 1. |
| BLDBAS-EXIT-2 | Items' own codes | ✅ | Failed items' `exitCode`s add up; one without a code counts 1. |
| BLDBAS-EXIT-3 | Cap | ✅ | Capped at 125, so a count of 256 never reads as success. |
| BLDBAS-EXIT-4 | Through the runner | ✅ | The tagged results keep an executor's code; `runToCompletion` sets the process exit code to it. |
| BLDBAS-KILL-1 | `killProcessTree` | ✅ | A shell and the two processes it started are all gone. |

---

## 45. Repeated Multi Options

**Test file:** `test/v2/core/multi_option_repeat_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-MULTI-1 | After the command | ✅ | `--module a --module b` keeps both, `=` form too. |
| BLDBAS-MULTI-2 | Before the command | ✅ | The same for an option written before the command name. |
| BLDBAS-MULTI-3 | Once | ✅ | A single occurrence stays a plain string. |
| BLDBAS-MULTI-4 | Single-value option | ✅ | Still takes the last value. |
| BLDBAS-MULTI-5 | Alias | ✅ | Repeated after a command alias as well. |

---

## 46. Project Groups

**Test file:** `test/v2/traversal/project_groups_test.dart`

Groups are derived from the directory walk: git repositories and
`buildkit_group.yaml` directories (`--group`). BLDBAS-GRP-1–8 run on both shapes
of nested repositories (submodule checkouts, independent clones).

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-GRP-1 | Repository group | ✅ | A git repository selects its projects by its folder name. |
| BLDBAS-GRP-2 | Nested repository | ✅ | A submodule checkout (`.git` file) and an independent clone (`.git` folder) count; the root-relative path names the group too. |
| BLDBAS-GRP-3 | `buildkit_group.yaml` | ✅ | Named by its `name:`, else its folder; a named group is not known by its folder. |
| BLDBAS-GRP-4 | Several groups | ✅ | Their union is selected. |
| BLDBAS-GRP-5 | No `--group` | ✅ | Every project is selected. |
| BLDBAS-GRP-6 | Unknown group | ✅ | Reported as an unmatched selector; nothing runs. |
| BLDBAS-GRP-7 | Parsing | ✅ | Global, before or after the command, comma-separated or repeated; reaches `ProjectTraversalInfo.groups`. |
| BLDBAS-GRP-8 | `tom_ai` group | ✅ | A `buildkit_group.yaml` with `name: tom_ai` in a plain folder (no repository) is the group `tom_ai`; the repository inside is a group by its name and path. |

---

## 47. Language Natures

**Test file:** `test/v2/traversal/language_natures_test.dart`

The natures of the SOM runtime languages other than Dart, and Scala (sbt); the
fixtures copy the `tom_som_<lang>_runtime` layouts.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-LNG-1 | JavaScript | ✅ | `package.json` without `tsconfig.json`: name, version, scripts. |
| BLDBAS-LNG-2 | TypeScript | ✅ | `tsconfig.json`: a language project, never also JavaScript. |
| BLDBAS-LNG-3 | Python | ✅ | `pyproject.toml` `[project]`; `setup.py` / `setup.cfg`. |
| BLDBAS-LNG-4 | Java | ✅ | `pom.xml` own artifactId / version (not parent, comment or dependency); Gradle. |
| BLDBAS-LNG-5 | Go | ✅ | `go.mod` module path. |
| BLDBAS-LNG-6 | Rust | ✅ | `Cargo.toml` `[package]`. |
| BLDBAS-LNG-7 | C / C++ | ✅ | Makefile or CMake; any C++ source makes it C++. |
| BLDBAS-LNG-8 | Docs Makefile | ✅ | No sources: no project. |
| BLDBAS-LNG-9 | Dart | ✅ | No language nature on a Dart project. |
| BLDBAS-LNG-10 | Selection | ✅ | `LanguageProjectFolder` / `NativeProjectFolder` select their subtypes; Dart natures none. |
| BLDBAS-LNG-11 | YAML tool definition | ✅ | Every nature name parses. |
| BLDBAS-LNG-12 | Placeholders | ✅ | `%{<lang>.exists}`, `%{language}`. |
| BLDBAS-LNG-13 | Scan | ✅ | A language project is not descended into without `-r`. |
| BLDBAS-LNG-14 | Version files | ✅ | Read and write in pubspec, package.json, pyproject, Cargo, pom, build.sbt; nothing else changes. |
| BLDBAS-LNG-15 | No version | ✅ | Go and C state none. |
| BLDBAS-LNG-16 | ToolRunner | ✅ | A command's abstract natures select the same folders through ToolRunner as through traversal. |
| BLDBAS-LNG-17 | Scala | ✅ | `build.sbt`: `name :=` and `version :=`; a project folder. |
| BLDBAS-LNG-18 | C / C++ built with Meson or Bazel | ✅ | a `meson.build` with `project(` (not a subdir's), `MODULE.bazel` / `WORKSPACE.bazel` / `WORKSPACE`; a Makefile wins. |
| BLDBAS-LNG-19 | C built by Ceedling | ✅ | a `project.yml` with Ceedling's `:project:` section; another `project.yml` is none; a Makefile wins. |

## 48. Project Listing

**Test file:** `test/v2/traversal/project_listing_test.dart`

The projects a traversal selects, as `buildkit :projects --json` prints them.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-PLS-1 | Listing | ✅ | Dart and language projects with identity from `buildkit.yaml` (else the project file), version, language, type and natures; skipped, nested and `zom_` projects are left out. |
| BLDBAS-PLS-2 | `-r` | ✅ | Fixture projects inside a project are listed with recursion. |
| BLDBAS-PLS-3 | Navigation defaults | ✅ | `listProjectsFor` applies `buildkit_master.yaml` `navigation:` (`exclude-projects`); `navigationDefaults: false` leaves them out. |
| BLDBAS-PLS-4 | `TraversalDefaults.load` | ✅ | Reads the navigation section; null without one. |
| BLDBAS-PLS-5 | JSON | ✅ | Absent fields are left out. |
| BLDBAS-PLS-6 | Primary nature | ✅ | Flutter before Dart before the other languages. |
| BLDBAS-PLS-7 | Nature names | ✅ | The short names of the natures. |
| BLDBAS-PLS-8 | The visit callback | ✅ | `listProjects(visit:)` hands each listed project with its folder's context, its `buildkit.yaml` as read. |

## 49. Broken Pipe

**Test file:** `test/v2/core/broken_pipe_test.dart` (BLDBAS-PIPE-1 and 3 run the fixture tools in `test/fixtures/broken_pipe/`, compiled once with `dart compile exe`)

A tool whose output is piped into something that stops reading (`head -1`,
`grep -m1`, a pager) must end quietly with the exit code it has so far, not
die with an uncaught EPIPE and a stack trace. The fixtures in
`test/fixtures/broken_pipe/` run as real processes.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-PIPE-1 | `stdout.writeln` into `head -1` | ✅ | One line, nothing on stderr, exit 0. |
| BLDBAS-PIPE-2 | `isBrokenPipe` | ✅ | EPIPE (and the Windows codes) yes, other errors no. |
| BLDBAS-PIPE-3 | A ToolRunner tool's `--help` into `head -1` | ✅ | Through ConsoleMarkdownSink: one line, nothing on stderr, exit 0. |

---

## 50. Option Suppression Refused

**Test file:** `test/v2/core/option_suppression_test.dart`

The commands of a run share one traversal, so an option cannot be taken away
from one of them. `-X-` and `--name-` are refused instead of being read as an
option with the value `-`.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-SUPP-1 | `:cmd -s-` | ✅ | One argument error naming `-s-`; `scan` stays unset (not `-`). |
| BLDBAS-SUPP-2 | Every form, either side of a command | ✅ | `-v-`, `-n-`, `-r-`, `--scan-`, `--verbose-` before and after a command; two at once give two errors. |
| BLDBAS-SUPP-3 | Values are untouched | ✅ | `-sdir-`, `--scan dir-`, `--scan=-`, a lone `-` and ordinary options give no error. |
| BLDBAS-SUPP-4 | ToolRunner refuses the run | ✅ | An `Error:` line naming `-v-`, a failed result, no command runs. |

---

## 51. --list Runs Nothing

**Test file:** `test/v2/core/list_flag_test.dart`

`--list` lists and never runs: alone the commands and pipelines, with a
command the projects it would run on, with a pipeline its steps.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-LIST-1 | `--list :cmd` | ✅ | Each project the command would visit is listed; its executor is never called. |
| BLDBAS-LIST-2 | Several commands, `-l`, flag after the command | ✅ | No executor called. |
| BLDBAS-LIST-3 | A command without traversal | ✅ | Named, not run. |
| BLDBAS-LIST-4 | `--list` alone | ✅ | Lists the commands (no "No command specified"). |
| BLDBAS-LIST-5 | `--list :define` | ✅ | The master file is unchanged. |
| BLDBAS-LIST-6 | `--list <pipeline>` | ✅ | Its steps are listed; its shell step does not run. |
| BLDBAS-LIST-7 | `handlesListMode` | ✅ | An executor with its own list mode is called with `listOnly` set; the others are not. |
| BLDBAS-LIST-8 | A single-command tool | ✅ | Its `--list` lines name the tool (`alpha  singletool  not run (--list)`, `singletool runs once, ...`), never the executor key `:default`. |
| BLDBAS-LIST-9 | A multi-command tool | ✅ | Its `--list` lines keep `:<command>`. |

---

## 52. Standalone Tools

**Test file:** `test/v2/core/standalone_tool_test.dart`

A single-command tool that visits no projects (a daemon, a server) runs once,
and its own global options keep their short forms.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-STA-1 | Runs once | ✅ | `executeWithoutTraversal` once, no project visited; its failure is the run's. |
| BLDBAS-STA-2 | Own short forms win | ✅ | `-p` is the tool's `--port`, `-f` its `--foreground`; no `--project`, no `--force`. |
| BLDBAS-STA-3 | Value forms, hidden option, stray argument | ✅ | `--instance watcher` and `--instance=watcher`; a positional argument does not stop the run. |
| BLDBAS-STA-4 | `--version` | ✅ | Prints the `versionString`; nothing runs. |
| BLDBAS-STA-5 | `--help` | ✅ | The tool's and the shared options; no hidden option, no traversal-only option. |
| BLDBAS-STA-6 | Only `execute` | ✅ | An executor that does not implement `executeWithoutTraversal` has `execute` run once on the current directory. |

---

## 53. After the Traversal

**Test file:** `test/v2/core/after_traversal_test.dart`

`CommandExecutor.afterTraversal` lets an executor sum up over every project
it visited.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-AFT-1 | Called once | ✅ | After the traversal, with every visited project's result. |
| BLDBAS-AFT-2 | Per command | ✅ | With two commands each gets only the results tagged with its own name. |
| BLDBAS-AFT-3 | Its failure counts | ✅ | A returned failure fails the run; an exception becomes a failure item. |
| BLDBAS-AFT-4 | Not under `--list` | ✅ | The executor neither runs nor sums up. |
| BLDBAS-AFT-5 | Default | ✅ | Answers nothing; the run's results are unchanged. |

---

## 54. Projects at Once

**Test file:** `test/v2/core/parallel_jobs_test.dart`

`CommandDefinition.parallel` and `--jobs`.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-JOBS-1 | At once, at most `--jobs` | ✅ | Four sleeping projects with `--jobs 2`: two at a time, in under 80 % of the time of `--jobs 1`, which runs them one after another (relative, so machine load slows both alike). |
| BLDBAS-JOBS-2 | Output and results | ✅ | Each project's lines together; results in traversal order; a failure does not stop the others. |
| BLDBAS-JOBS-3 | Not parallel | ✅ | A command without `parallel` ignores `--jobs`. |
| BLDBAS-JOBS-4 | Several commands | ✅ | Folders at once only when every command is parallel. |
| BLDBAS-JOBS-5 | `--list`; default | ✅ | `--list` runs nothing; without `--jobs` more than one job on a machine with several CPUs. |

---

## 55. Windows Paths in the Filters

**Test file:** `test/v2/traversal/windows_path_filter_test.dart` (the filters under the Windows path context, on any host)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-WINX-1–2 | `navigation: exclude` on Windows paths | ✅ | Each pattern form (`dir/**`, `a/b/**`, `**/x`) excludes its `C:\...` folder; all together keep only the other projects. |
| BLDBAS-WINX-3–4 | Relative path patterns on Windows paths | ✅ | `--exclude-projects` (also with the drive letter in another case) and `--project` match the relative Windows path. |
| BLDBAS-WINX-5 | `--recursion-exclude` | ✅ | A Windows path matches as the POSIX one does. |
| BLDBAS-WINX-6 | POSIX parity | ✅ | The same patterns give the same result on POSIX paths. |

---

## 56. Repeated Options

**Test file:** `test/v2/core/repeated_option_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-RPO-1 | `-s a -s b` refused | ✅ | In every written form; the error names `--scan`, both values and the comma form `--scan a,b`. |
| BLDBAS-RPO-2 | Other one-value options | ✅ | `--root`, `--config`, a tool option, a command option and `--jobs` given twice are refused, also with the same value. |
| BLDBAS-RPO-3 | What may repeat | ✅ | `--project`, `--exclude`, flags, a declared multi option; one value per command. |
| BLDBAS-RPO-4 | `scanRoots` | ✅ | `--scan a,b` gives two roots and no error; no `--scan` gives `.`. |
| BLDBAS-RPO-5 | The run stops | ✅ | A repeated option fails the run before any project. |
| BLDBAS-RPO-6–7 | Several roots | ✅ | `--scan a,b` visits the projects of both; overlapping roots visit a project once. |
| BLDBAS-RPO-8 | Roots in the workspace | ✅ | A root outside the workspace refuses the run. |

---

## 57. Console Styling

**Test file:** `test/v2/core/console_styling_test.dart` (BLDBAS-STYLE-1–4 run the fixture tool `test/fixtures/console_styling/styled_tool.dart` as a process, compiled once with `dart compile exe`)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-STYLE-1 | Piped output | ✅ | `--help` and an `Error:` line through a pipe carry no escape code; the markers are removed. |
| BLDBAS-STYLE-2 | `NO_COLOR` | ✅ | No escape code, also with `FORCE_COLOR` set. |
| BLDBAS-STYLE-3 | `FORCE_COLOR` | ✅ | Styles a pipe; `FORCE_COLOR=0` does not. |
| BLDBAS-STYLE-4 | A terminal | ✅ | Under `script` (a pseudo-terminal) the help is styled. |
| BLDBAS-STYLE-5 | The decision | ✅ | Terminal on, no terminal off, `NO_COLOR` off (empty means unset), `FORCE_COLOR` on unless `0` / `false`. |
| BLDBAS-STYLE-6 | Rendering | ✅ | Styled output has escape codes; plain output keeps the text, drops markers and a tool's own codes; `ConsoleMarkdownSink(styled: false)`. |

## 58. Help Command

**Test file:** `test/v2/core/help_command_test.dart` (BLDBAS-HELPCMD-8 and -9 run the fixture tools `test/fixtures/help_command/host_tool.dart` and `nested_tool.dart` as processes, compiled once with `dart compile exe`)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-HELPCMD-1 | `help <command>` | ✅ | Prints what `:<command> --help` prints. |
| BLDBAS-HELPCMD-2 | Alias, prefix | ✅ | An alias and an unambiguous prefix name the command. |
| BLDBAS-HELPCMD-3 | `help :<command>` | ✅ | The command's help, not the tool overview. |
| BLDBAS-HELPCMD-4 | Topics, built-ins | ✅ | A help topic is found as before; `help macro` / `help :macro` print the built-in macro help. |
| BLDBAS-HELPCMD-5 | Unknown, ambiguous | ✅ | A name that is no topic and no command (with or without colon) is an unknown help topic; an ambiguous prefix lists its commands. |
| BLDBAS-HELPCMD-6 | `help` alone | ✅ | Prints the tool overview. |
| BLDBAS-HELPCMD-7 | `--nested help <command>` | ✅ | A nested tool answers with the command's help (how a host delegates a wired command's help) and runs nothing. |
| BLDBAS-HELPCMD-8 | `help <wired command>` | ✅ | A host takes the help of a wired command from its nested tool (`help fakegen`, `help :fakegen`); with the binary missing it names the command and reports the binary missing, and its own commands' help still works. |
| BLDBAS-HELPCMD-9 | Nested help rendered once | ✅ | The host writes the nested tool's help as the nested tool printed it: a code-spanned glob in the nested tool's footer (`lib/**/*.dart`) keeps its asterisks through `help fakegen`. |

---

## 59. Required Environment

**Test file:** `test/v2/core/required_environment_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-ENV-1 | Errors stop a run | ✅ | A missing variable at error level stops a regular run before any command; the output says how to fix it: the setup instructions and `<tool> <setup-pipeline>`. |
| BLDBAS-ENV-2 | Not checked | ✅ | Help, version, `--nested` and the setup pipeline itself run despite the error. |
| BLDBAS-ENV-3 | Warnings | ✅ | Warnings do not stop a run and show only with `--verbose`. |
| BLDBAS-ENV-4 | `binaryPath` | ✅ | A binary in `binaryPath` or its `<os>-<arch>/` folder counts as present. |
| BLDBAS-ENV-5 | `%{version-constraint}` | ✅ | A missing binary's `error` gets the constraint substituted. |
| BLDBAS-ENV-6 | `doctor` | ✅ | Reports the errors and how to fix them, runs no command. |
| BLDBAS-ENV-7 | Working directory gone | ✅ | The checks find no workspace and do not throw. |
| BLDBAS-ENV-8 | Commands that need no environment | ✅ | A run of `needsEnvironment: false` commands only (by name or alias) is not stopped; next to a command that needs it, the run is checked. |
| BLDBAS-ENV-9 | A required folder that is an unfollowable link | ✅ | A `folders:` entry whose path is a link to a missing target fails with its error plus the link, its target and the command that recreates it (`ln -sfn`, on Windows `mklink /J`); once the target is there, the run passes. |
| BLDBAS-ENV-10 | `requiredFolderLinkNote` | ✅ | Nothing for a folder or a missing path; for a link its target; on Windows the target with backslashes and without `\??\`, and `mklink /J`. |
| BLDBAS-ENV-11 | a tool's own `doctor` | ✅ | A tool that defines a `doctor` command runs it in place of the base's report; its environment is checked first, as for every command. |

---

## 60. Tool Sections Without Defines

**Test file:** `test/tool_section_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-TSEC-1 | `isDefinesKey` | ✅ | `defines` and `<MODE>-defines` are defines keys, nothing else. |
| BLDBAS-TSEC-2 | `withoutDefines` | ✅ | Drops the section's defines keys, keeps the rest (nested maps as plain maps). |
| BLDBAS-TSEC-3 | `TomBuildConfig.readToolSection` | ✅ | A tool's section of `buildkit.yaml` without its defines; a section of only defines is none; a section that is no map is handed on as it is. |
| BLDBAS-TSEC-4 | `toolOptions` | ✅ | `TomBuildConfig.load` puts no defines into `toolOptions`. |

---

## 61. Master File Edits

**Test file:** `test/v2/core/master_yaml_edit_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-MYE-1 | `:define` / `:undefine` | ✅ | Edit the defines in place; the file's comments and schema line stay. |
| BLDBAS-MYE-2 | `:macro` / `:unmacro` | ✅ | Edit `macros:` in place; the comments stay. |
| BLDBAS-MYE-3 | Round trip | ✅ | Adding and removing a define leaves the file byte for byte as it was. |

---

## 62. Stand-Alone Commands

**Test file:** `test/v2/core/strict_command_options_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-SCO-1 | Positionals per command | ✅ | `:a x :b y` gives `:a` `[x]` and `:b` `[y]` in `PerCommandArgs.positionalArgs`; `CliArgs.positionalArgs` keeps all. |
| BLDBAS-SCO-2 | Without strict options | ✅ | Per-command positionals do not depend on `strictCommandOptions`. |
| BLDBAS-SCO-3 | A command's negatable flag | ✅ | `--no-x` after a command sets its flag `x` false, strict or not. |
| BLDBAS-SCO-4 | Values | ✅ | Abbreviations, single and repeated values, `splitCommas`, flags and positionals of a strict command. |
| BLDBAS-SCO-5 | Defaults | ✅ | A strict command gets the declared default of each option it was not given. |
| BLDBAS-SCO-6 | Undeclared options | ✅ | An option the command does not declare is an argument error; `--help`, `-v` and `--version` stay run-wide. |
| BLDBAS-SCO-7 | A command flag under a global name | ✅ | A command's own `-v`, `--dry-run`, `--root` are its own, not the run's. |
| BLDBAS-SCO-8 | Checks | ✅ | A value outside `allowedValues`, a missing `mandatory` option, a value option without a value, a flag with one. |
| BLDBAS-SCO-9 | Flag or value by command | ✅ | A name is a flag or a value option according to the command it is written after. |
| BLDBAS-SCO-10 | Off by default | ✅ | Without `strictCommandOptions` nothing is checked or defaulted. |
| BLDBAS-SCO-11 | Running commands | ✅ | Commands without traversal run in order; on success the runner writes nothing. |
| BLDBAS-SCO-12 | Exit codes (×3) | ✅ | A failing command stops the run with its own code, 1, 2 or 3. |
| BLDBAS-SCO-13 | Usage errors | ✅ | `usageErrorExitCode` and `errorOutput` for an undeclared option and an unknown command; nothing runs. |
| BLDBAS-SCO-14 | Version and help | ✅ | `--version` prints `versionString`; `builtInHelpTopics: false` leaves the master-YAML topics out; a command's help shows its allowed values and `--no-x`. |

---

## 63. Git Mode Skips

**Test file:** `test/v2/traversal/git_repo_finder_skip_test.dart`

Every test runs on both shapes of nested repositories (submodule checkouts,
independent clones).

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-GSK-1 | Always-skipped folders | ✅ | No repository under a name of `kAlwaysSkipDirectories` (`ztmp`, `_ai`, `build`, ...) or a hidden folder is listed, at any depth, with or without `--no-skip`. |
| BLDBAS-GSK-2 | Symlinked `_ai` | ✅ | A `_ai` symlink is not followed; its target is listed where it really lies. |
| BLDBAS-GSK-3 | Skip markers | ✅ | `tom_skip.yaml` and `buildkit_skip.yaml` skip the folder and everything below it; a repository holding a marker is not listed. |
| BLDBAS-GSK-4 | `--no-skip` | ✅ | `ignoreSkipMarkers` lists the marked folders. |
| BLDBAS-GSK-5 | Nested workspaces | ✅ | A nested `buildkit_master.yaml` stops the walk, the execution root's own does not; rooted in the nested workspace its repositories are listed; `--no-skip` walks in. |
| BLDBAS-GSK-6 | Through the parser | ✅ | `-i` and `-i --no-skip` reach `GitRepoFinder` through `toGitTraversalInfo` and `BuildBase.traverse`. |

---

## 64. Repository Selection by Path

**Test file:** `test/v2/traversal/module_filter_path_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-MOD-1 | By name | ✅ | `--modules <name>` selects an independent clone (a `.git` directory) by its folder name, case-insensitive. |
| BLDBAS-MOD-2 | Whole segments | ✅ | `tom_basics` selects `tom_basics`, not `tom_basics_console`; `xternal/tom_dcli` matches that run of segments; `dcli` matches nothing; the same for `--skip-modules`. |
| BLDBAS-MOD-3 | By repository ID | ✅ | An ID selects the folder holding its `tom_repository.yaml` (`WEBWK` selects `app_webwork`, named `webwork`); the configured name does too. |
| BLDBAS-MOD-4 | `--skip-modules` | ✅ | Drops a repository by name and by ID. |
| BLDBAS-MOD-5 | Submodule name | ✅ | A submodule checkout also matches by its submodule name from `gitdir: .../modules/<name>`. |
| BLDBAS-MOD-6 | `isSubmodule` | ✅ | True when `.git` is a file (a worktree too), false for a `.git` directory. |

---

## 65. Workspace Recursion

**Test file:** `test/v2/core/workspace_recursion_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-WSR-1 | Skipped without `-w` | ✅ | A nested workspace (its own `buildkit_master.yaml`) below the scan root is skipped with `Skipping subworkspace: <name>`; its projects are not run. |
| BLDBAS-WSR-2 | Run with `-w` | ✅ | The tool runs in the nested workspace with the run's arguments, and that run in its own nested workspace: every project is run, each workspace once. |
| BLDBAS-WSR-3 | Arguments handed on | ✅ | The nested run gets the run's options without the scan roots (`-s`, `--scan`). |
| BLDBAS-WSR-4 | Pinned traversal | ✅ | `--root`, `--project`, `--exclude` or `--group` keep the nested workspaces out, with `Skipped workspace: <name>, global traversal option specified.` |
| BLDBAS-WSR-5 | A failing nested run | ✅ | Fails the run. |
| BLDBAS-WSR-6 | `-w -l` | ✅ | Lists the projects of the nested workspaces too, running nothing. |
| BLDBAS-WSR-7 | A skip file wins | ✅ | A nested workspace holding `tom_skip.yaml` (a clone a tool owns) is left out, also with `-w`, with the skip message. |
| BLDBAS-WSR-8 | `selfInvocation` | ✅ | A compiled binary runs itself; under the Dart VM, the VM with its flags and the script; a script that is no file gives null. |
| BLDBAS-WSR-9 | The program starts itself | ✅ | A tool run under the Dart VM with an empty PATH runs its nested workspaces with itself: every project is visited. |

---

## 66. Wired Executor Wrapper

**Test file:** `test/v2/core/wired_executor_wrapper_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-WEW-1 | The wrapper runs | ✅ | `ToolRunner(wiredExecutorWrapper:)` is put around a wired nested command; the executor it returns runs in each project and runs the nested tool. |
| BLDBAS-WEW-2 | Without a wrapper | ✅ | The wired nested command runs as wired. |

---

## 67. Repository Set

**Test file:** `test/v2/repos/repo_set_test.dart` (each test builds its tree of fake repositories in a temporary folder, never the live workspace)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-RSET-1 | Classes | ✅ | Every clone on disk and every entry for this host, each in its class (entry with kind, quest clone, unmanaged, tool-owned, unknown, missing) with its expected branch (the entry's, `root.branch`, the quest's descriptor `_ai/quest_repos/<id>.quest.yaml` or its own `quest.yaml`: `branch` of a repo quest, `quest/<id>` of a multi-quest one); `ztmp`, `node_modules` and the `_ai` link never looked at. |
| BLDBAS-RSET-2 | Host filtering | ✅ | Only this host's entries are missing; an on-demand entry on disk is an entry. |
| BLDBAS-RSET-3 | The git set | ✅ | The root, code, fork, ai and binaries entries and the quest clones; upstreams, unmanaged, tool-owned, unknown and missing ones left out; a build skip marker hides nothing. |
| BLDBAS-RSET-4 | Nested workspaces | ✅ | A repository holding a workspace is a boundary named for `-w`; a workspace inside a repository (a test fixture) is none. |
| BLDBAS-RSET-5 | `-w` through ToolRunner | ✅ | Every repository of the git set runs exactly once, each with its entry; the fixture workspace inside a repository is never run. |
| BLDBAS-RSET-6 | `%{repo.*}` | ✅ | kind, class, branch, pin, url, path, exists; unresolved outside git mode or without a pin. |
| BLDBAS-RSET-7 | Project mode | ✅ | Every upstream is skipped without a marker file (FolderScanner and BuildBase.traverse). |
| BLDBAS-RSET-8 | Without repos.yaml | ✅ | Git mode walks the folders as before; skip markers still hide a repository. |
| BLDBAS-RSET-9 | `--manifest` | ✅ | A repos.yaml kept elsewhere is used; the parser takes the option before or after the command, and into `GitTraversalInfo`. |
| BLDBAS-RSET-10 | An invalid manifest | ✅ | Every problem is named. |
| BLDBAS-RSET-11 | A tree of its own | ✅ | A run started inside an unmanaged clone or a scratch folder below the root gets no set from the root's repos.yaml. |
| BLDBAS-RSET-12 | Descriptions | ✅ | An entry's and the root's one-line `description` are read; an empty one is a problem, a missing one is not. |
| BLDBAS-RSET-13 | Unknown keys and a newer version | ✅ | An unknown key at the top, in `root:`, an entry, a link or an `unmanaged:` item, and `version: 2`, are notes: the file is read; a clean file has none; a version below 1 is an error. |
| BLDBAS-RSET-14 | Quest records | ✅ | A quest clone's branch and URL come from its descriptor `_ai/quest_repos/<id>.quest.yaml` (a repo quest without `branch` is on `main`), else from its own `quest.yaml`; a descriptor of a quest not checked out adds no member; `_ai/quests.yaml` is not read. |
| BLDBAS-RSET-15 | The fork registry | ✅ | A fork entry's `upstream`, `license`, `package` (else the folder's name) and `consumers` are read and validated (an invalid URL, package or consumer, a consumer twice are problems); on another kind the keys are notes. |

---

## 68. Run Report

**Test file:** `test/v2/report/run_report_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-REP-1 | A message block | ✅ | Label, repository, branch, the code at the right edge; the finding, the evidence (indented and labelled), the state, every option aligned with its explanation lines (a case's own explanation), `Repeat with:` the first option's command line. |
| BLDBAS-REP-2 | The layout | ✅ | Header, summary line with the exit code, Needs you / Warnings / Notes / Done in that order, no Refused without a refusal; the footer; a refusal with a run option. |
| BLDBAS-REP-3 | Done and `-v` | ✅ | The first 20 files per repository, the rest counted; `-v` lists every file and the repositories with nothing to do. |
| BLDBAS-REP-4 | The command line to repeat | ✅ | One repository; a second merged into an option given (`--skip a,b`, also `--skip=a,b`); a value option; a run option given once; shell quoting; an ambiguous segment named by its path. |
| BLDBAS-REP-5 | Repository names | ✅ | Unique last segment, else the path; `.` for the root; unknown (with the paths containing it) and ambiguous (with each candidate) names are `RepoNameException`. |
| BLDBAS-REP-6 | Selections | ✅ | An option acts only on the repositories it names; repeated and `=` forms; an ambiguous name refused. |
| BLDBAS-REP-7 | Exit codes | ✅ | 0 (warnings, notes), 1 (an error), 2 (a refusal), 3 (a decision), the highest wins. |
| BLDBAS-REP-8 | JSON | ✅ | The header, summary, every message with code, level, repository, branch, evidence by kind, state and options `{option, explanation, commandLine}`, done, unchanged. |
| BLDBAS-REP-9 | Help topics | ✅ | One per code from the catalog, with summary, section, exit code and each option's syntax; duplicate and unknown codes refused; `<tool> help <code>` through ToolRunner. |

## 69. Folders with `@`

**Test file:** `test/v2/traversal/at_folder_skip_test.dart` (a main clone `code/` and its feature worktree `code@feature-x/` beside it, with a link from the worktree to a project of the main clone, in a temporary folder)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-ATF-1 | The shared predicate | ✅ | `isSkippedFolderName`: a name with `@` or a hidden name is skipped, others are not. |
| BLDBAS-ATF-2 | Folder scanner | ✅ | No project under the `@` folder from the root, with and without `--no-skip`; the project the link there points to is found once. |
| BLDBAS-ATF-3 | Started inside | ✅ | A scan started in the `@` folder finds its projects. |
| BLDBAS-ATF-4 | Git repository finder | ✅ | The worktree is not listed from the root (`--no-skip` too); started inside it, it is. |
| BLDBAS-ATF-5 | Dart project scan | ✅ | `scanForDartProjects` skips an `@` folder recursively and one level deep; started inside it finds its projects. |
| BLDBAS-ATF-6 | Package search | ✅ | `prefixedPackagesIn` finds no package under an `@` folder. |
| BLDBAS-ATF-7 | Repository set | ✅ | A worktree beside its main clone is no member of the set. |
| BLDBAS-ATF-8 | A run inside a worktree | ✅ | `RepoSet.discover` started in an `@` folder answers null (a tree of its own). |
| BLDBAS-ATF-9 | Repository id lookup | ✅ | A `tom_repository.yaml` under an `@` folder registers no id. |

## 70. Project Identity

**Test file:** `test/v2/traversal/project_identity_test.dart` (the rules as functions; the listing and the selector on a workspace in a temporary folder with a `project_id`, list and scalar `natures:` and a project without `buildkit.yaml`)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-PID-1 | `projectIdError` | ✅ | 2 to 8 upper-case letters and digits, starting with a letter; empty, too short, too long, lower-case, underscore, a leading digit and a hyphen each named. |
| BLDBAS-PID-2 | `projectNameError` | ✅ | Empty or blank, and a name another project has. |
| BLDBAS-PID-3 | `customNatureError` | ✅ | The pattern `^[a-z][a-z0-9-]*$`; a detected nature's name (`detectedNatureNames`). |
| BLDBAS-PID-4 | `idFromBuildkit` | ✅ | True for a `project_id`, false where the name stands in; in the JSON. |
| BLDBAS-PID-5 | `customNatures` | ✅ | After the detected natures in `natures` and on their own; a list or one name; `[]` without; in the JSON. |
| BLDBAS-PID-6 | `--nature` | ✅ | Selects by custom and detected natures alike, several as a union; without it every project. |
| BLDBAS-PID-7 | An unmatched `--nature` | ✅ | Reported (`unmatchedNatures`, `describeUnmatchedNatures`), nothing runs. |
| BLDBAS-PID-8 | Parsing | ✅ | Comma-separated and repeated, carried into the project traversal. |

---

## 71. Literal Console Text

**Test file:** `test/v2/core/console_literal_test.dart` (the rendering as functions; the runner on a one-project workspace in a temporary folder, writing to a console-markdown sink and to a plain buffer)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-LIT-1 | The problem | ✅ | Unmarked `src/__tests__/a.ts` comes out changed. |
| BLDBAS-LIT-2 | `markConsoleLiteral` | ✅ | A marked path, glob, `~` and `^` come out as written, plain and styled; the markup around them still renders. |
| BLDBAS-LIT-3 | `consoleLiteral` | ✅ | Marks only where `print` is rendered; outside a zone the text as it is. |
| BLDBAS-LIT-4 | The sink | ✅ | `ConsoleMarkdownSink` writes marked text as it is. |
| BLDBAS-LIT-5 | Item errors | ✅ | The runner writes an item error as written, in the status line and in the summary. |
| BLDBAS-LIT-6 | A plain sink | ✅ | A runner writing to a test buffer puts no marker in its text. |
| BLDBAS-LIT-7 | A code span | ✅ | `C:\a\b`, `lib/**/*.dart`, `src/__tests__/a.ts` in backticks come out as written, without the backticks. |
| BLDBAS-LIT-8 | A styled code span | ✅ | Keeps console_markdown's dim style around its literal content; the markup around it still renders. |
| BLDBAS-LIT-9 | Backticks that open no span | ✅ | An escaped backtick stays a backtick, a lone one stays; a literal marker inside a span stays literal. |
| BLDBAS-LIT-10 | `print` in the zone | ✅ | `print` inside `runWithConsoleMarkdown` writes a code span as it is. |

---

## 72. Unknown Options

**Test file:** `test/v2/core/unknown_option_test.dart` (the parser on test definitions; the runner for the exit code)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-UNK-1 | Refused, with a suggestion | ✅ | `--barel` names `--barrel`; nothing close, no suggestion; `-z` shown as `-z`. |
| BLDBAS-UNK-2 | Before anything runs | ✅ | The run stops with the tool's `usageErrorExitCode` (1 or 2), no command runs. |
| BLDBAS-UNK-3 | Framework options | ✅ | `--scan`, `-p`, `--config`, `-n`, `--guide` refused by a tool without them; a declared `--config` is accepted into `configPath`. |
| BLDBAS-UNK-4 | After a command | ✅ | An option of neither the command nor the tool is refused, naming the command; another command's option too. |
| BLDBAS-UNK-5 | A tool option after a command | ✅ | Accepted and stored as the tool's (`extraOptions`), seen by `optionsFor` too. |
| BLDBAS-UNK-6 | Before the commands | ✅ | An option only commands declare must be one of the run's commands, or the default command. |
| BLDBAS-UNK-7 | A command the definition does not know | ✅ | Its options are left as given (a wired nested tool checks them). |
| BLDBAS-UNK-8 | `--no-<flag>` and `--help` | ✅ | Only a declared negatable flag has `--no-`; `--help` is shown despite an unknown option. |
| BLDBAS-UNK-9 | Help and acceptance agree | ✅ | Every option of a traversal tool's help is accepted, `--root`, `--list`, `--workspace-recursion`, `--include-test-projects`, `--test-projects-only`, `--nested`, `--jobs` among them. |
| BLDBAS-UNK-10 | No definition | ✅ | A parser without a tool definition keeps every option as given. |

---

## 73. Nested Invocation in Verbose Mode

**Test file:** `test/v2/core/nested_invocation_verbose_test.dart` (a host over fake nested tools, shell scripts answering `--dump-definitions`, on a one-project workspace in a temporary folder)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-NIV-1 | The invocation | ✅ | `-v` prints `[nested] <binary> --nested --verbose --force` before running a nested tool that declares `--force`; the nested tool receives exactly that; nothing without `-v`. |
| BLDBAS-NIV-2 | An option left out | ✅ | `--force not forwarded: plaingen does not declare it` for a nested tool without `--force`. |
| BLDBAS-NIV-3 | A runnable line | ✅ | Arguments with a space or quote are shell-quoted; a glob comes through the console-markdown rendering as written. |

---

## 74. Command Option Precedence

**Test file:** `test/v2/core/command_option_precedence_test.dart` (the parser on a definition whose commands declare framework-named options; the runner for a tool without a dry-run mode)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-COP-1 | A command's `--exclude` | ✅ | Reaches the command's options, not the exclude patterns. |
| BLDBAS-COP-2 | A command's `--dry-run`, `--force`, `--list` | ✅ | The command's flags; `dryRun`, `force`, `listOnly` stay off. |
| BLDBAS-COP-3 | A command without them | ✅ | They stay the framework's, as before. |
| BLDBAS-COP-4 | Before the commands | ✅ | The framework's, also for a command that declares them. |
| BLDBAS-COP-5 | `flagFor` | ✅ | Reads a flag from the command's options or the framework field. |
| BLDBAS-COP-6 | A tool without a dry-run mode | ✅ | Runs a command whose own `--dry-run` it declares (tsm `grants --dry-run`). |

---

## 75. Needs Attention Store

**Test file:** `test/attention/attention_store_test.dart` (a store in a temporary folder)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-ATT-1 | The format's examples | ✅ | The item and answer of the extension's `needs_attention_store.md` read as written and write back unchanged. |
| BLDBAS-ATT-2 | `post` | ✅ | A valid item: generated `att-<yymmdd>-<hhmmss>-<4>` id, UTC `created`, source host (short), script, cwd, pid, quest, run. |
| BLDBAS-ATT-3 | Atomic writes | ✅ | Through `.<id>.json.<pid>.tmp`, none left behind; an existing id refused. |
| BLDBAS-ATT-4 | Validation | ✅ | Reserved, dotted or doubled action ids, missing command / todo / prompt / label, a bad item id or empty title refused; nothing written. |
| BLDBAS-ATT-5 | Waiting, answered | ✅ | `waitForAnswer` returns the action the user took. |
| BLDBAS-ATT-6 | Waiting, timeout and closed | ✅ | A timeout and an item closed without an answer end the wait; an unknown id is refused. |
| BLDBAS-ATT-7 | `close` | ✅ | Moves the item to `closed/` with `closed: true`; a second close is false. |
| BLDBAS-ATT-8 | `list` | ✅ | Newest first; closed ones only on request; `closed: true` in `items/` counts as closed; dot files and non-items skipped. |
| BLDBAS-ATT-9 | The folder | ✅ | `~/.tom/attention`, `USERPROFILE` on Windows, `TOM_ATTENTION_DIR` overriding. |

---

## 76. tom_attention Command

**Test file:** `test/attention/attention_tool_test.dart` (the tool through `ToolRunner` on a temporary store; the compiled binary as a process)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-ATTCMD-1 | `post` | ✅ | Writes the item and prints its id; an action spec's value may hold colons. |
| BLDBAS-ATTCMD-2 | `post --wait` | ✅ | Blocks until answered, prints the action, closes the item. |
| BLDBAS-ATTCMD-3 | `post --wait --timeout` | ✅ | Exit 3, the item closed; `--timeout` without `--wait` a usage error. |
| BLDBAS-ATTCMD-4 | `wait` | ✅ | Prints the action and leaves the item open; exit 3 on a timeout, 4 when closed, 1 for an unknown id. |
| BLDBAS-ATTCMD-5 | `close` | ✅ | Closes an open item; a second close fails. |
| BLDBAS-ATTCMD-6 | `list` | ✅ | Tab-separated, newest first; `--all` adds the closed ones. |
| BLDBAS-ATTCMD-7 | Usage errors | ✅ | Exit 2 for a missing `--title`, another command's option, a bad timeout, a missing id; a malformed action exit 1, nothing written. |
| BLDBAS-ATTCMD-8 | The binary | ✅ | Compiled and run as a process with `TOM_ATTENTION_DIR`: stdout, exit codes, `--version`. |
| BLDBAS-ATTCMD-9 | The version | ✅ | `tom_attention --version` is the pubspec's version. |

---

## 77. Workspaces in repos.yaml

**Test file:** `test/v2/repos/repos_workspaces_test.dart` (repos.yaml version 2; each test builds its tree in a temporary folder, never the live workspace)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-RWS-1 | The composed view | ✅ | `ReposManifest.read` adds the file of every cloned workspace, nested ones included, its paths prefixed; each entry names its workspace. |
| BLDBAS-RWS-2 | An absent workspace | ✅ | Its own entry, `present` false; nothing below its folder, whichever file lists it. |
| BLDBAS-RWS-3 | Links and unmanaged | ✅ | Prefixed with their workspace's path. |
| BLDBAS-RWS-4 | Version 1 | ✅ | A version 1 root file is read as before. |
| BLDBAS-RWS-5 | Two files | ✅ | An entry listed in the root's file and a workspace's is refused. |
| BLDBAS-RWS-6 | A workspace's file | ✅ | With `root:`, or of version 1, refused, naming the file. |
| BLDBAS-RWS-7 | No hosts | ✅ | A workspace entry with `hosts:` is refused (presence decides). |
| BLDBAS-RWS-8 | One file alone | ✅ | A root file with `workspace:` refused; a workspace file parses with `workspaceFile: true`. |
| BLDBAS-RWS-9 | RepoSet | ✅ | Workspaces are members of the git set; an absent one is no missing clone, nor anything below it. |
| BLDBAS-RWS-10 | The root from inside a workspace | ✅ | `findReposRoot`, `RepoSet.discover` and `upstreamPaths` pass over a workspace's own repos.yaml to the root's; a workspace cloned without its root has none. |
| BLDBAS-RWS-11 | Collecting the problems | ✅ | With `collectProblems`, an entry listed in two files is a problem in `ReposManifest.problems`; the first file keeps it, the view is composed. |
| BLDBAS-RWS-12 | A workspace's file on top | ✅ | `ReposManifest.read` reads a workspace's own `repos.yaml` as a tree of its own. |
| BLDBAS-RWS-13 | A manifest already read; covers | ✅ | `RepoSet.load(manifest:)` takes it; `RepoSet.covers` leaves out unmanaged clones and skipped folders. |

---

## 78. Result Format

**Test file:** `test/v2/results/result_format_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-RES-1 | JSON both ways | ✅ | A run with every field (findings, exception, test details, parts, load) survives JSON. |
| BLDBAS-RES-2 | Wire names | ✅ | Statuses, sub-statuses, kinds and scopes as the format names them. |
| BLDBAS-RES-3 | Quiet | ✅ | `quiet` renders the total line alone. |
| BLDBAS-RES-4 | The text | ✅ | Summary line, failures grouped by rule with their findings, passed groups in one line, the exit footer, the total line. |
| BLDBAS-RES-5 | Verbose | ✅ | `-v` lists the items of the passed groups. |
| BLDBAS-RES-6 | Run ids | ✅ | Sort by start, name the host. |

---

## 79. Result Store

**Test file:** `test/v2/results/result_store_test.dart` (each test writes into a temporary folder)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-RST-1 | Several projects | ✅ | Each project its part, the workspace folder the whole run; `last.json`. |
| BLDBAS-RST-2 | One project | ✅ | Stored in that project only. |
| BLDBAS-RST-3 | No project items | ✅ | Stored at the workspace folder. |
| BLDBAS-RST-4 | Pruning | ✅ | The last 20 runs are kept. |

---

## 80. Run Recorder

**Test file:** `test/v2/results/run_recorder_test.dart` (a temporary workspace with two projects)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-REC-1 | A command over projects | ✅ | An item per project, the parts, the exit code; the whole run at the workspace folder. |
| BLDBAS-REC-2 | A command without projects | ✅ | One process item. |
| BLDBAS-REC-3 | A pipeline | ✅ | Its steps are parts of its record. |
| BLDBAS-REC-4 | Not recorded | ✅ | Help, version and a runner without a recorder write nothing. |
| BLDBAS-REC-5 | A command's own record | ✅ | `RunRecorder.contribute` replaces the generic record; the startup parts and arguments are added. |

---

## 81. Executors That Apply

**Test file:** `test/v2/core/applies_to_test.dart`

`CommandExecutor.appliesTo`: a project the executor has no work in is passed
over quietly, as one without the command's natures is.

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-APL-1 | A multi-command run | ✅ | The executor runs only where it applies; no line and no summary entry for the other project; the other command still runs there. |
| BLDBAS-APL-2 | `--list` | ✅ | The other project is not listed. |
| BLDBAS-APL-3 | A single-command tool | ✅ | The same, with no result for the other project. |

---

## 82. Declared Natures

**Test file:** `test/v2/traversal/declared_natures_test.dart` (temporary workspaces with a `buildkit_master.yaml` declaring natures, and Dart, Python and Go projects)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-DNAT-1 | Parsing | ✅ | A declaration with its tests and `toMap`; refused, naming where and what: a standard or malformed name, an unknown test or key, `key:` without `in:`, `in:` alone, `pattern:` without a file, `**`, a bad regular expression, no entries, an empty entry, `when:` not a list, `natures:` not a map. |
| BLDBAS-DNAT-2 | The tests | ✅ | `buildkit:` key paths, `key:` in YAML / JSON / TOML (tables, dotted keys, multi-line arrays), `file:` globs in a subfolder and `pattern:`; all tests of an entry, any entry. |
| BLDBAS-DNAT-3 | `dependency:` | ✅ | `projectDependencies` of pubspec.yaml, package.json, pyproject.toml (PEP 621, extras, optional, Poetry), requirements.txt, Cargo.toml (inline and table forms, per target), go.mod, pom.xml, build.gradle.kts, build.sbt, CMakeLists.txt; Python names normalised. |
| BLDBAS-DNAT-4 | The generator natures | ✅ | `d4rt` and `reflection` are the built-in declarations, detected as `D4rtGeneratorFolder` / `ReflectionGeneratorFolder`; `configuredIn`. |
| BLDBAS-DNAT-5 | `NatureRegistry` | ✅ | Built-in, tool definitions, the nearest `buildkit_master.yaml` (`nested_tools:`, then its own `natures:`), a later one replacing a name; a nested workspace's own file; a changed file read again; a malformed one an error naming the file. |
| BLDBAS-DNAT-6 | The listing | ✅ | A nature a chained tool declares in `nested_tools:` is listed for a Dart, a Python and a Go project (not as a custom nature), and in the JSON. |
| BLDBAS-DNAT-7 | `--nature` | ✅ | Selects the projects with the declared nature. |
| BLDBAS-DNAT-8 | `worksWithNatureNames` | ✅ | A command restricted by name runs only where the nature holds, in a multi-command and a single-command tool. |
| BLDBAS-DNAT-9 | Tool definitions | ✅ | `natures:` and lower-case `works_with_natures` names through `--dump-definitions`; an unknown type name still ignored; the tool's run registers its declarations. |
| BLDBAS-DNAT-10 | One name once | ✅ | A declared nature a project also lists in `buildkit.yaml` is named once. |

---

## 83. Wired Option Values

**Test file:** `test/v2/core/wired_option_values_test.dart` (a fake nested multi-command tool in a temporary workspace, declaring a value option and a flag; wired in code, or from the workspace's `buildkit_master.yaml`)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-WOV-1 | A value option of a wired command | ✅ | The arguments are parsed again once lazy wiring has added the commands, so `--out build/x` reaches the nested tool with its value and `--fast` stays a flag. |
| BLDBAS-WOV-2 | `--out=<value>` | ✅ | The value given with `=` arrives the same. |
| BLDBAS-WOV-3 | Wired from the `-R` workspace | ✅ | Started outside the workspace, the tool wires the `nested_tools:` of the workspace `-R` names. |
| BLDBAS-WOV-4 | A run-wide flag after a wired command | ✅ | `--force` after a wired command of a strict tool stays the host's flag instead of being refused; the nested tool checks the command's options. |

---

## 84. Nested Invocation Folder

**Test file:** `test/v2/core/nested_invocation_folder_test.dart` (`buildNestedArgs`, a nested shell-script tool, `CliArgs.invocationDirectory` and `resolveInvocationPath`)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-NIF-1 | Positionals forwarded | ✅ | The command's positional arguments follow its options in the nested tool's arguments. |
| BLDBAS-NIF-2 | The host's start folder | ✅ | The nested tool, run in the project's folder, gets `TOM_NESTED_HOST_DIR` (the folder the host was started in) and the positionals. |
| BLDBAS-NIF-3 | The invocation folder | ✅ | The host's start folder when nested and set, else the current folder. |
| BLDBAS-NIF-4 | A user path resolved | ✅ | A relative path joined to the invocation folder and normalized; an absolute one only normalized. |

---

## 85. Command Usage Exit Code

**Test file:** `test/v2/core/command_usage_exit_code_test.dart` (a strict tool with two commands, one setting `usageExitCode: 2`)

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-CUEC-1 | A command's own exit code | ✅ | An option the command does not declare ends the run with its `usageExitCode`; the command alone passes. |
| BLDBAS-CUEC-2 | The tool's exit code | ✅ | A command without one keeps the tool's `usageErrorExitCode`. |

---

## 86. Repeated Commands

**Test file:** `test/v2/core/repeated_command_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-RPC-1 | Own arguments per occurrence | ✅ | `:validate a --root-type SBP :validate b c --root-type RSP`: two occurrences, each with its positionals and option, no error. |
| BLDBAS-RPC-2 | One-value option within an occurrence | ✅ | `--root-type` twice after one `:validate` is still refused. |
| BLDBAS-RPC-3 | `forOccurrence` | ✅ | Each occurrence's view: its own `commandArgs` entry and positionals (leading ones kept); a command given once is the run itself. |
| BLDBAS-RPC-4 | Without traversal | ✅ | A repeated command that visits no projects runs `executeWithoutTraversal` once per occurrence with its own positionals and options. |
| BLDBAS-RPC-5 | With traversal | ✅ | A repeated traversal command visits each project once per occurrence with that occurrence's option; `afterTraversal` runs once. |

---

## 87. Pipeline Arguments

**Test file:** `test/v2/core/pipeline_arguments_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-PARG-1 | POSIX quoting | ✅ | An argument quoted for bash reads back as one word (spaces, quotes, `$`, backticks, empty). |
| BLDBAS-PARG-2 | Windows cmd quoting | ✅ | Arguments quoted by the C runtime's rules (quotes, trailing backslashes, `&`, empty). |
| BLDBAS-PARG-3 | Splitting words | ✅ | `tomSplitCommandWords` reads double quotes, escapes and empty words. |
| BLDBAS-PARG-4 | Expansion | ✅ | `%{args}`, `%{args.<n>}` (empty past the end) and `%{args.count}`. |
| BLDBAS-PARG-5 | Tool-step tokens | ✅ | A token that is exactly `%{args}` becomes the arguments themselves. |
| BLDBAS-PARG-6 | `defaultArgs:` | ✅ | Read as a list or as one string of words; none without it. |
| BLDBAS-PARG-7 | The words after `--` | ✅ | `:pipeline ci -- :test 'two words'` gives them as passthrough arguments. |
| BLDBAS-PARG-8 | A real shell step | ✅ | Each argument reaches the program as one argument; without any, the defaults. |
| BLDBAS-PARG-9 | A handler step | ✅ | Gets the arguments quoted in its body and as `PipelineStepRequest.arguments`. |
| BLDBAS-PARG-10 | Tool and print steps | ✅ | The dry-run preview shows the arguments as given. |
| BLDBAS-PARG-11 | cmd command lines | ✅ | Double quotes reach `cmd` as `%TOM_CMD_QUOTE%`; on Windows a quoted path, `&` in quotes and `%CD%` work through `ProcessRunner.runShell`. |

---

## 88. Configuration Name

**Test file:** `test/v2/core/config_name_test.dart`

| ID | Feature | Status | Description |
| --- | --- | --- | --- |
| BLDBAS-CFGN-1 | The default | ✅ | `configName` defaults to the name; `copyWith(name:)` keeps a set one and lets a defaulted one follow. |
| BLDBAS-CFGN-2 | Pipelines | ✅ | A tool reads the pipelines of `<configName>_master.yaml`; steps named after its `pipelineName` parse. |
| BLDBAS-CFGN-3 | Defines | ✅ | `:define` writes into `<configName>_master.yaml`, under the `<configName>:` section; no file of the tool's own name. |
| BLDBAS-CFGN-4 | Serializer | ✅ | `--dump-definitions` writes `config_name:`, and it reads back. |

---

## Test Gaps & Potential Additions

The current test suite is comprehensive. Areas where additional tests could be valuable:

| Area | Current | Gap | Priority |
| --- | --- | --- | --- |
| `ToolRunner` help topic injection from master YAML | ✅ Tested | Could add more edge cases for auto-injection of masterYamlHelpTopics | Low |
| `{TOOL}` placeholder in help topics | Partially tested via help generator | End-to-end test with actual tool name | Low |
| Pipeline `stdin:` with `%{...}` placeholders | ✅ Tested in features | Integration test with real stdin pipe | Low |
| `--dump-definitions` output format | Tested in ToolRunner | Validate complete YAML structure | Low |
| ConfigLoader with nested `@{...}` in `@[...]` | ✅ Recursive test exists | Additional nesting depth scenarios | Low |

Overall coverage assessment: **Excellent — 1370 tests covering all features.**
