/// Native v2 executor for the `:tom-resources` command: an application's
/// resource files (texts, authorization) assembled from its packages' files
/// with Tom Core's structural resolver and checked against the text
/// language and the code ([runTomResources]), per project of the traversal
/// that has a `tom-resources:` section.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../tomresources/tom_resources.dart';

/// Assembles (or, with `--check`, compares) one project's resource files.
class TomResourcesExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final check = args.optionsFor('tom-resources')['check'] == true;
    return runTomResourcesStep(context, check: check, dryRun: args.dryRun);
  }
}

/// The step of [context]'s project: what `:tom-resources` does, and what
/// `:build` does first. A project without a `tom-resources:` section
/// succeeds with nothing to do.
Future<ItemResult> runTomResourcesStep(
  CommandContext context, {
  bool check = false,
  bool dryRun = false,
}) async {
  final relative = p.relative(context.path, from: context.executionRoot);
  final rel = relative == '.' ? context.name : relative;
  final projectDir = p.normalize(p.absolute(context.path));
  // Straight to stdout: print() runs through the console-markdown zone.
  final TomResourcesRun? run;
  try {
    run = await runTomResources(projectDir, check: check || dryRun);
  } on TomResourcesException catch (e) {
    stdout.writeln('  $rel: resources: $e');
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: 'resources: $e',
    );
  }
  if (run == null) {
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'no tom-resources section',
    );
  }
  for (final warning in run.warnings) {
    stdout.writeln('  $rel: warning: $warning');
  }
  for (final finding in run.findings) {
    stdout.writeln(
      '  $rel: ${finding.level.name}: ${finding.kind}: ${finding.message}',
    );
  }
  if (run.hasErrors) {
    final errors = run.findings.where((f) => f.isError).length;
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: 'resources: the check found $errors error(s); nothing was written',
    );
  }
  for (final file in run.written) {
    stdout.writeln('  $rel: wrote $file');
  }
  if (check || dryRun) {
    for (final file in run.differing) {
      stdout.writeln(
        '  $rel: ${dryRun && !check ? 'would write' : 'differs from a fresh assembly'}: $file',
      );
    }
    if (check && run.differing.isNotEmpty) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            '${run.differing.length} resource file(s) differ from a fresh '
            'assembly: run buildkit :tom-resources',
      );
    }
  }
  final summary =
      '${run.written.length} written, ${run.unchanged.length} unchanged'
      '${run.warnings.isEmpty ? '' : ', ${run.warnings.length} warning(s)'}';
  stdout.writeln('  $rel: resources: $summary');
  return ItemResult.success(
    path: context.path,
    name: context.name,
    message: summary,
  );
}
