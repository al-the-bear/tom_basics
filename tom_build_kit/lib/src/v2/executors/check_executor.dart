/// Native v2 executor for the `:check` command: the workspace tooling's
/// rules over a selection of the workspace (tom_aibuild_base `CheckRunner`),
/// one record in the one result format.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/d4rt.dart'
    show scriptConditions, scriptRulesOf;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../version.versioner.dart';

/// The name of the command.
const String checkCommandName = 'check';

/// Runs the rules — the native ones and those the build files declare as
/// D4rt scripts — with the build files' conditions; prints the run report
/// (or the record as JSON) and hands the record to the run recorder.
class CheckExecutor extends CommandExecutor {
  CheckExecutor({this.out, this.rules = builtinRules, this.today});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// The rules (tests hand their own).
  final List<CheckRule> rules;

  /// The date exceptions' `until` is compared with (tests).
  final DateTime? today;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            ':check selects its own scopes (-p, --repo, --path, --scope, '
            '--rule)',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(checkCommandName);
    final fix = options['fix'] == true;
    if (fix && options['staged'] == true) {
      return const ToolResult.failure(
        ':check: --fix repairs the working tree; a staged run judges the '
        'commit being made and repairs nothing',
        exitCode: 2,
      );
    }
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findWorkspaceRootOrNull(start) ?? start;
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      log: stderr.writeln,
    );
    final jobsRaw = options['jobs'] ?? args.extraOptions['jobs'];
    final jobs =
        int.tryParse('${jobsRaw ?? ''}') ??
        Platform.numberOfProcessors.clamp(1, 8);
    final d4rtJobsRaw = options['d4rt-jobs'] ?? args.extraOptions['d4rt-jobs'];
    final run = await CheckRunner(
      model,
      rules: [...rules, ...scriptRulesOf(model), ...toolRulesOf(model)],
      options: CheckOptions(
        // Every worker unless `--d4rt-jobs` says: compiled, an interpreter
        // warms in 2-5 ms, and more D4rt workers ran the pilot's batches
        // faster (build_tom 01a_wst9; doc/buildkit_user_guide.md).
        interpreterJobs: int.tryParse('${d4rtJobsRaw ?? ''}') ?? jobs,
        conditions: scriptConditions(model),
        selection: CheckSelection(
          projects: args.projectPatterns,
          repositories: _list(options['repo']),
          paths: _list(options['path']),
          rules: _list(options['rule']),
          changed: options['changed'] == true,
          scopes: _list(options['scope']),
          staged: options['staged'] == true,
        ),
        useCache: options['no-cache'] != true,
        fix: fix,
        jobs: jobs,
        toolVersion: BuildkitVersionInfo.versionShort,
        today: today,
      ),
    ).run();
    final record = run.record;
    RunRecorder.contribute(record);
    if (fix) {
      // With --json the repairs go to stderr, so stdout stays one document.
      (options['json'] == true ? stderr : sink).writeln(fixReport(run));
    }
    if (options['json'] == true) {
      sink.writeln(const JsonEncoder.withIndent('  ').convert(record.toJson()));
    } else {
      sink.writeln(renderRunText(record, verbose: args.verbose));
      if (options['timings'] == true) {
        sink.writeln(_timings(run));
      }
    }
    final failed = record.items
        .where(
          (i) =>
              i.status == ResultStatus.fail || i.status == ResultStatus.error,
        )
        .length;
    return failed == 0
        ? const ToolResult.success()
        : ToolResult.failure(
            ':check: $failed item(s) failed',
            exitCode: record.exitCode,
          );
  }

  /// What `--fix` did: each file a repair wrote, each note it left for a
  /// human, and the counts (the lines of the `_ai` guard's `--fix`).
  static String fixReport(CheckRun run) {
    final written = <String>{};
    final notes = <String>[];
    for (final f in run.fixes) {
      written.addAll(f.result.written);
      notes.addAll(f.result.notes);
    }
    return [
      for (final w in written.toList()..sort()) '  repaired: $w',
      for (final n in notes) '  left for a human: $n',
      'fix: ${written.length} file(s) repaired   ${notes.length} note(s) '
          'left for a human',
    ].join('\n');
  }

  /// An option's values: repeated, comma-separated, or both
  /// (`--rule docs.as-is,project`).
  static List<String> _list(Object? v) => [
    for (final e in switch (v) {
      final List<dynamic> l => l,
      final String s => [s],
      _ => const [],
    })
      for (final part in '$e'.split(','))
        if (part.trim().isNotEmpty) part.trim(),
  ];

  static String _timings(CheckRun run) {
    final lines = <String>['', '=== Timings ==='];
    for (final part in run.record.parts) {
      lines.add('  ${part.name.padRight(48)} ${formatDuration(part.duration)}');
    }
    final timed = [
      for (final i in run.record.items)
        if (i.duration != null && !i.fromCache) i,
    ]..sort((a, b) => b.duration!.compareTo(a.duration!));
    if (timed.isNotEmpty) {
      lines.add('  slowest items:');
      for (final i in timed.take(10)) {
        lines.add(
          '    ${'${i.id} ${i.scope.path}'.padRight(46)} '
          '${formatDuration(i.duration!)}',
        );
      }
    }
    if (run.interpreterFirst.isNotEmpty) {
      final warm = [...run.interpreterWarm]..sort();
      lines.add(
        '  d4rt: ${run.interpreterFirst.length} warm-up(s) '
        '(first items ${run.interpreterFirst.map((f) => formatDuration(f.duration)).join(', ')}), '
        '${warm.length} warm item(s)'
        '${warm.isEmpty ? '' : ', median ${formatDuration(warm[warm.length ~/ 2])}'}',
      );
    }
    final cached = run.record.items.where((i) => i.fromCache).length;
    lines.add(
      '  ${run.batches.length} batch(es) run, $cached item(s) from the cache '
      '(${run.record.cacheHits ?? 0} hit(s), ${run.record.cacheMisses ?? 0} '
      'miss(es))',
    );
    return lines.join('\n');
  }
}
