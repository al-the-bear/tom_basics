/// The code generators buildkit runs as nested tools (`:d4rtgen`,
/// `:reflectiongenerator`, `:reflector`) as incremental steps: a project
/// whose inputs did not change since the generator last succeeded there (or
/// on another host, step_inputs.dart's shared records) is skipped without
/// starting the generator.
///
/// **A generator runs only on the projects with its nature** (tom_build_base's
/// generator natures, declared natures a workspace may redefine in
/// `buildkit_master.yaml`): `:d4rtgen` on `d4rt` (a `d4rtgen:` section in
/// `buildkit.yaml`), `:reflectiongenerator` on `reflection` (a
/// `tom_reflection_generator:` or `tom_reflector:` section, or a `build.yaml`
/// configuring the `tom_reflection` builder), `:reflector` on a project with
/// its `tom_reflector:` section. Another project is passed over quietly in a
/// run over many projects ([CommandExecutor.appliesTo]); one the user named
/// (`-p`, or the folder the run scans) is skipped with the reason.
///
/// **Its configuration** is its options on the command line, the
/// workspace's `buildkit_master.yaml` and the generator's own `--version`
/// (a new generator build generates again). The files it writes into the
/// project are inputs of the next run, and it records the project as the run
/// leaves it ([DeclaresStepInputs.recordsFinalState]).
///
/// **A failed run leaves nothing behind** (step_rollback.dart): a generator
/// writes before it verifies, so when it fails every file of the project the
/// step changed (its output, and the generator lock the binaries build moved
/// first) is put back as it was before the step, and the failure says so. A
/// build that commits what it wrote then finds nothing of the failed step.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base.dart' show hasTomBuildConfig;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'generator_lock.dart';
import 'step_inputs.dart';
import 'step_rollback.dart';

/// Whether the generator wired as a command applies to a project (it has
/// the generator's nature), by command.
final Map<String, bool Function(String projectPath)> generatorApplies = {
  'd4rtgen': D4rtGeneratorFolder.configuredIn,
  'reflectiongenerator': ReflectionGeneratorFolder.configuredIn,
  'reflector': (path) => hasTomBuildConfig(path, 'tom_reflector'),
};

/// Why a project is skipped by a generator, by command: the nature it lacks.
const Map<String, String> generatorSkipReasons = {
  'd4rtgen': 'no d4rt nature: buildkit.yaml has no d4rtgen: section',
  'reflectiongenerator':
      'no reflection nature: buildkit.yaml has no tom_reflection_generator: '
      'or tom_reflector: section and no build.yaml configures the '
      'tom_reflection builder',
  'reflector': 'buildkit.yaml has no tom_reflector: section',
};

/// The [ToolRunner.wiredExecutorWrapper] of buildkit: a wired generator
/// ([generatorApplies]) runs as an [IncrementalStep]; every other wired
/// command as it is.
CommandExecutor wrapWiredGenerator(String command, CommandExecutor executor) {
  final applies = generatorApplies[command];
  return applies == null
      ? executor
      : IncrementalStep(GeneratorStep(command, executor, applies));
}

/// A wired generator that declares its inputs (see the library comment).
class GeneratorStep extends CommandExecutor with DeclaresStepInputs {
  GeneratorStep(
    this.stepName,
    this.generator,
    this.applies, {
    Map<String, String>? environment,
    GeneratorPubRunner? runPub,
    String Function()? installedGenerator,
  }) : _environment = environment ?? Platform.environment,
       _runPub = runPub,
       _installedGenerator = installedGenerator;

  final Map<String, String> _environment;
  final GeneratorPubRunner? _runPub;
  final String Function()? _installedGenerator;

  @override
  final String stepName;

  /// The wired executor that runs the generator.
  final CommandExecutor generator;

  /// Whether the generator applies to a project.
  final bool Function(String projectPath) applies;

  @override
  bool get recordsFinalState => true;

  /// The generator's projects, and a project the user named (to say why it
  /// is skipped); every other project is passed over quietly.
  @override
  bool appliesTo(CommandContext context, CliArgs args) =>
      applies(context.path) || isNamedProject(context, args, stepName);

  @override
  bool get handlesListMode => generator.handlesListMode;

  @override
  bool tracksInputs(CommandContext context, CliArgs args) =>
      applies(context.path);

  @override
  String stepConfiguration(CommandContext context, CliArgs args) =>
      '${optionsText(args.optionsFor(stepName))}\n'
      'generator ${_generatorVersion()}\n'
      '${masterConfiguration(context.path)}';

  /// In the binaries build ([generatorLockEnv]) `:d4rtgen` first moves the
  /// consumer's generator lock to the installed generator
  /// ([moveGeneratorLock]), so the consumer's freshness test certifies what
  /// it writes; a consumer that cannot take the installed generator is
  /// skipped (not regenerated, retried next run) with the reason. A failed
  /// run restores what the step changed in the project ([StepSnapshot]).
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    if (!applies(context.path)) {
      return ItemResult.skipped(
        path: context.path,
        name: context.name,
        message: generatorSkipReasons[stepName] ?? 'not configured',
      );
    }
    final snapshot = args.dryRun ? null : StepSnapshot.take(context.path);
    final ItemResult result;
    try {
      result = await _run(context, args);
    } on Object {
      snapshot?.restore();
      rethrow;
    }
    if (result.success || snapshot == null) return result;
    final restored = snapshot.restore();
    if (restored.isEmpty) return result;
    print(
      '  ${consoleLiteral(context.name)}: $stepName failed; restored '
      '${restored.length} file(s) it changed to their state before the step',
    );
    return ItemResult.failure(
      path: result.path,
      name: result.name,
      commandName: result.commandName,
      error:
          '${result.error ?? '$stepName failed'}; restored ${restored.length} '
          'file(s) it changed to their state before the step',
      exitCode: result.exitCode,
      duration: result.duration,
    );
  }

  /// The lock move of the binaries build, then the generator.
  Future<ItemResult> _run(CommandContext context, CliArgs args) async {
    if (stepName == 'd4rtgen' &&
        _environment[generatorLockEnv] == '1' &&
        !args.dryRun) {
      final target = installedGeneratorVersion(
        (_installedGenerator ?? _generatorVersion)(),
      );
      if (target != null) {
        final move = await moveGeneratorLock(
          projectPath: context.path,
          target: target,
          flutter: context.hasNature<FlutterProjectFolder>(),
          runPub: _runPub,
        );
        if (move.outcome == GeneratorLockOutcome.notAdmitted) {
          return ItemResult.skipped(
            path: context.path,
            name: context.name,
            message:
                'not regenerated: it locks $generatorPackage ${move.from} '
                '(constraint ${move.constraint ?? 'none'}) and pub upgrade '
                'gives no $target, the installed generator',
          );
        }
        if (move.outcome == GeneratorLockOutcome.moved) {
          print(
            '  ${consoleLiteral(context.name)}: $generatorPackage lock moved '
            '${move.from} -> $target (the installed generator)',
          );
        }
      }
    }
    return generator.execute(context, args);
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) =>
      generator.executeWithoutTraversal(args);

  @override
  Future<ItemResult?> afterTraversal(List<ItemResult> results, CliArgs args) =>
      generator.afterTraversal(results, args);

  /// The generator's `--version` output, by binary, asked once per run.
  static final Map<String, String> _versions = {};

  String _generatorVersion() {
    final executor = generator;
    if (executor is! NestedToolExecutor) return '';
    return _versions[executor.binary] ??= generatorVersion(executor.binary);
  }
}

/// Whether the user named the project of [context] in a run of [command]:
/// a `-p` selection (global or the command's), or the project is the folder
/// the run scans (buildkit started inside it).
bool isNamedProject(CommandContext context, CliArgs args, String command) {
  if (args.projectPatterns.isNotEmpty ||
      (args.commandArgs[command]?.projectPatterns.isNotEmpty ?? false)) {
    return true;
  }
  final traversal = context.traversal;
  final scans = traversal is ProjectTraversalInfo
      ? traversal.scan.split(',')
      : [args.scan ?? '.'];
  final here = p.normalize(p.absolute(context.path));
  return scans
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .any(
        (s) =>
            p.equals(p.normalize(p.absolute(s)), here) ||
            p.equals(p.normalize(p.join(context.executionRoot, s)), here),
      );
}

/// What [binary] answers to `--version`, or `?` when it does not answer.
String generatorVersion(String binary) {
  try {
    final result = Process.runSync(resolveBinary(binary), const [
      '--version',
    ], runInShell: Platform.isWindows);
    return result.exitCode == 0 ? '${result.stdout}'.trim() : '?';
  } on ProcessException {
    return '?';
  }
}
