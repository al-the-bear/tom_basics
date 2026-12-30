/// What the generic commands need from the application that runs them
/// (`buildkit`, later `agentkit`) and may not take from a library of their
/// own: the tool's definition and version, the D4rt engine, the analyzer
/// checks, the quests' issue keys and the fleet setup (decision CS-2 of
/// `03b_agkit2`). tom_build_kit_base depends on tom_build_base only; the
/// application fills these from tom_aibuild_base and its own code and
/// installs them once, before it runs a command ([BuildKitHooks.install]).
library;

import 'package:tom_build_base/tom_build_base_v2.dart'
    show PipelineStepHandler, ToolDefinition;

import '../unreferenced/exported_symbol.dart';

/// The version of the tool the commands run in, as its
/// `version.versioner.dart` states it.
class ToolVersion {
  /// The version stamps of one tool build.
  const ToolVersion({
    required this.version,
    required this.versionShort,
    required this.versionLong,
    required this.buildNumber,
    required this.gitCommit,
    required this.buildTime,
    required this.dartSdkVersion,
  });

  /// The semantic version, e.g. `1.70.0`.
  final String version;

  /// The version with its build number.
  final String versionShort;

  /// The version with build number, commit and build time.
  final String versionLong;

  /// The build number.
  final int buildNumber;

  /// The commit the tool was built from.
  final String gitCommit;

  /// When the tool was built.
  final String buildTime;

  /// The Dart SDK the tool was built with.
  final String dartSdkVersion;
}

/// A script run through [BuildKitHooks.runScript] failed; [message] is what
/// the engine reported.
class ScriptRunException implements Exception {
  /// A failed script run.
  const ScriptRunException(this.message);

  /// What the engine reported.
  final String message;

  @override
  String toString() => message;
}

/// Runs the D4rt script [source] (from [path]) in this process, with
/// [initSource] run first; throws a [ScriptRunException] when it fails.
typedef ScriptRunner =
    Future<void> Function(String source, String path, {String? initSource});

/// What the API-summary check found in one package (`:apisummary`).
class ApiSummaryOutcome {
  /// One package's result.
  const ApiSummaryOutcome({
    required this.summaryFileCount,
    required this.apiSymbols,
    required this.claims,
    required this.missing,
    required this.stale,
  });

  /// How many `api_summary_*.md` files the package has.
  final int summaryFileCount;

  /// The public symbols of the package.
  final int apiSymbols;

  /// The symbols the summaries name.
  final int claims;

  /// Public symbols no summary names, as printed.
  final List<String> missing;

  /// Names in the summaries that are not in the API, as printed.
  final List<String> stale;

  /// Whether the package has a summary to compare.
  bool get measured => summaryFileCount > 0;

  /// Whether the summaries and the API agree.
  bool get clean => missing.isEmpty && stale.isEmpty;
}

/// The folder of a package's API summaries.
const kApiSummaryDir = 'doc/api';

/// Compares the package [packageName] at [packageDir] with its API
/// summaries.
typedef ApiSummaryChecker =
    ApiSummaryOutcome Function(String packageDir, String packageName);

/// The public API of the package [packageName] at [packageDir]: what its
/// `lib/*.dart` entry points export (`:unreferenced`).
typedef ExportedSymbolReader =
    List<ExportedSymbol> Function(String packageDir, String packageName);

/// The issue keys of the quests at or above [root], each with the quests
/// holding it (a project id must not take one, `:projects --check-ids`).
typedef QuestKeyReader = Map<String, List<String>> Function(String root);

/// The gitleaks findings a release refuses, from gitleaks' JSON report
/// [reportText] (null when it wrote none), the tree prefix [treeSlash], the
/// allow pattern [allow] and the allowed `path TAB rule` lines
/// [allowGitleaks] (`:package`, `:release`).
typedef ReleaseLeakCheck =
    List<String> Function(
      String? reportText,
      String treeSlash,
      String allow,
      List<String> allowGitleaks,
    );

/// The pattern of names a release snapshot of the tree at [root] must not
/// hold (the fleet's hosts and private paths; a default without a fleet).
typedef PrivatePatternReader = String Function(String root);

/// The application's part of the generic commands. A hook left null makes
/// the command that needs it fail with an [UnsupportedError] naming it.
class BuildKitHooks {
  /// The hooks of one application.
  const BuildKitHooks({
    required this.tool,
    required this.version,
    this.runScript,
    this.pipelineStepHandlers = const {},
    this.checkApiSummary,
    this.exportedSymbols,
    this.questKeys,
    this.releaseLeaks,
    this.privatePattern,
  });

  /// The application's tool definition (`:pipeline` parses its steps with
  /// it).
  final ToolDefinition tool;

  /// The application's version (`:status`, the incremental steps' inputs,
  /// `wssetup`).
  final ToolVersion version;

  /// The D4rt engine (`:dcli`, `dcli` pipeline steps).
  final ScriptRunner? runScript;

  /// The handlers of pipeline steps beyond tom_build_base's own (`d4rt`).
  final Map<String, PipelineStepHandler> pipelineStepHandlers;

  /// The API-summary check (`:apisummary`).
  final ApiSummaryChecker? checkApiSummary;

  /// The exported-symbol reader (`:unreferenced`).
  final ExportedSymbolReader? exportedSymbols;

  /// The quests' issue keys (`:projects --check-ids`).
  final QuestKeyReader? questKeys;

  /// The gitleaks report check (`:package`, `:release`).
  final ReleaseLeakCheck? releaseLeaks;

  /// The private-name pattern (`:package`, `:release`).
  final PrivatePatternReader? privatePattern;

  static BuildKitHooks? _installed;

  /// Installs the application's [hooks]; a second call replaces them.
  static void install(BuildKitHooks hooks) => _installed = hooks;

  /// The installed hooks; a [StateError] before the application installed
  /// them.
  static BuildKitHooks get current =>
      _installed ??
      (throw StateError(
        'the application has not installed its BuildKitHooks '
        '(BuildKitHooks.install) before running a command',
      ));

  /// [hook], or an [UnsupportedError] saying that this tool cannot do
  /// [what].
  static T need<T extends Object>(T? hook, String what) =>
      hook ?? (throw UnsupportedError('$what is not available in this tool'));
}
