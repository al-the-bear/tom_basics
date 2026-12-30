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
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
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
      return _refuse(
        sink,
        '--fix repairs the working tree; a staged run judges the commit '
        'being made and repairs nothing',
      );
    }
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findWorkspaceRootOrNull(start) ?? start;
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      log: stderr.writeln,
    );
    // `--repo` and `--path` as the user typed them: relative to the folder
    // buildkit runs in (the model resolves a relative path against the Tom
    // root, which is another folder in a workspace below it).
    final repositories = [
      for (final r in _list(options['repo'])) args.resolveInvocationPath(r),
    ];
    final paths = [
      for (final x in _list(options['path'])) args.resolveInvocationPath(x),
    ];
    final refusal = _selectionRefusal(model, repositories, paths);
    if (refusal != null) return _refuse(sink, refusal);
    final allRules = [...rules, ...scriptRulesOf(model), ...toolRulesOf(model)];
    final ruleNames = _list(options['rule']);
    final staged = options['staged'] == true;
    final ruleRefusal = ruleSelectionRefusal(allRules, ruleNames, staged);
    if (ruleRefusal != null) return _refuse(sink, ruleRefusal);
    // A relative `--scope` as typed in the folder buildkit runs in, when it
    // names a path there (its links resolved: a workspace folder's `_ai` is
    // the root's); else as the model reads it (relative to the Tom root:
    // `--scope _ai` from the root).
    final scopes = [
      for (final s in _list(options['scope'])) _scopeAsTyped(args, s),
    ];
    final jobsRaw = options['jobs'] ?? args.extraOptions['jobs'];
    final jobs =
        int.tryParse('${jobsRaw ?? ''}') ??
        Platform.numberOfProcessors.clamp(1, 8);
    final d4rtJobsRaw = options['d4rt-jobs'] ?? args.extraOptions['d4rt-jobs'];
    final run = await CheckRunner(
      model,
      rules: allRules,
      options: CheckOptions(
        // Every worker unless `--d4rt-jobs` says: compiled, an interpreter
        // warms in 2-5 ms, and more D4rt workers ran the pilot's batches
        // faster (build_tom 01a_wst9; doc/buildkit_user_guide.md).
        interpreterJobs: int.tryParse('${d4rtJobsRaw ?? ''}') ?? jobs,
        conditions: scriptConditions(model),
        selection: CheckSelection(
          projects: args.projectPatterns,
          repositories: repositories,
          paths: paths,
          rules: ruleNames,
          changed: options['changed'] == true,
          scopes: scopes,
          staged: staged,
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
    if ((repositories.isNotEmpty || paths.isNotEmpty) && record.items.isEmpty) {
      // Nothing checked is no pass: a narrowed run that matched nothing
      // would otherwise answer "every item passed".
      return _refuse(
        sink,
        '--repo / --path matched no item of the selected rules; nothing was '
        'checked',
      );
    }
    // A staged run judges the commit being made: one that stages nothing
    // the staged rules judge has no item, and that is a pass (the `_ai`
    // hook's `--scope _ai --staged` on such a commit).
    if (scopes.isNotEmpty && record.items.isEmpty && !staged) {
      return _refuse(
        sink,
        '--scope ${scopes.join(',')} matched no item of the selected rules; '
        'nothing was checked',
      );
    }
    final off = switchedOffRules(allRules, ruleNames, record.items);
    if (off.isNotEmpty && options['json'] != true) {
      for (final line in off) {
        sink.writeln('Note: :check: $line');
      }
    }
    if (ruleNames.isNotEmpty &&
        record.items.isNotEmpty &&
        record.items.every(_isOff)) {
      return _refuse(
        sink,
        'every item of --rule ${ruleNames.join(',')} is switched off (the '
        'note above names why); nothing was checked',
      );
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

  /// Why the `--rule` names [names] are refused before the run, or null:
  /// a name that is no rule of [rules] and no group of them (`links`
  /// selects `links.*`) is named with the nearest known rules; a name whose
  /// rules all run only with `--staged` (or only without it, [staged])
  /// says so. A run that selected nothing would otherwise answer "every
  /// item passed".
  static String? ruleSelectionRefusal(
    List<CheckRule> rules,
    List<String> names,
    bool staged,
  ) {
    bool matches(CheckRule r, String w) => r.id == w || r.id.startsWith('$w.');
    final unknown = [
      for (final w in names)
        if (!rules.any((r) => matches(r, w))) w,
    ];
    if (unknown.isNotEmpty) {
      final ids = {for (final r in rules) r.id}.toList()..sort();
      return [
        for (final w in unknown)
          '--rule $w: no rule of this run has that name or group'
              '${_nearest(w, ids).isEmpty ? '' : '; nearest: ${_nearest(w, ids).join(', ')}'}',
      ].join('; ');
    }
    for (final w in names) {
      final matched = rules.where((r) => matches(r, w));
      final runnable = matched.where(
        (r) => staged ? r.staged != StagedUse.skip : r.staged != StagedUse.only,
      );
      if (runnable.isEmpty) {
        return staged
            ? '--rule $w: its rules judge no commit; run it without --staged'
            : '--rule $w: its rules judge a commit only; run it with --staged';
      }
    }
    return null;
  }

  /// One line per `--rule` name of [names] whose items in [items] are all
  /// switched off (`checks: off:`, an opt-in rule not switched on, a
  /// condition that is false), with the reasons.
  static List<String> switchedOffRules(
    List<CheckRule> rules,
    List<String> names,
    List<ResultItem> items,
  ) {
    final out = <String>[];
    for (final w in names) {
      final mine = [
        for (final i in items)
          if (i.id == w || i.id.startsWith('$w.')) i,
      ];
      if (mine.isEmpty || !mine.every(_isOff)) continue;
      final reasons = {
        for (final i in mine) '${i.id}: ${i.reason!.substring(5)}',
      }.toList()..sort();
      out.add(
        '--rule $w is switched off for every item selected '
        '(${mine.length}): ${reasons.join('; ')}',
      );
    }
    return out;
  }

  static bool _isOff(ResultItem i) =>
      i.status == ResultStatus.skip && (i.reason?.startsWith('off: ') ?? false);

  /// The three known ids nearest to [name] (edit distance, at most half its
  /// length), the ones of its group first.
  static List<String> _nearest(String name, List<String> ids) {
    final group = name.contains('.')
        ? name.substring(0, name.indexOf('.'))
        : name;
    final scored = [
      for (final id in ids)
        (id: id, d: _distance(name, id) - (id.startsWith('$group.') ? 1 : 0)),
    ]..sort((a, b) => a.d != b.d ? a.d.compareTo(b.d) : a.id.compareTo(b.id));
    final limit = (name.length / 2).ceil();
    return [
      for (final s in scored.take(3))
        if (s.d <= limit) s.id,
    ];
  }

  static int _distance(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        cur[j] = [
          prev[j] + 1,
          cur[j - 1] + 1,
          prev[j - 1] + cost,
        ].reduce((x, y) => x < y ? x : y);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  static String _scopeAsTyped(CliArgs args, String scope) {
    if (p.isAbsolute(scope)) return scope;
    final here = args.resolveInvocationPath(scope);
    if (FileSystemEntity.typeSync(here) == FileSystemEntityType.notFound) {
      return scope;
    }
    return p.normalize(File(here).resolveSymbolicLinksSync());
  }

  /// A refusal of the command line, exit 2, written where the report goes:
  /// the runner does not print a standalone command's failure message.
  static ToolResult _refuse(StringSink sink, String why) {
    sink.writeln('Error: :check: $why');
    return ToolResult.failure(':check: $why', exitCode: 2);
  }

  /// Why the selection is refused before the run: a `--repo` that is no
  /// repository of the workspace, or a `--path` that does not exist; null
  /// when it stands. [repositories] and [paths] are absolute.
  static String? _selectionRefusal(
    WorkspaceModel model,
    List<String> repositories,
    List<String> paths,
  ) {
    for (final repo in repositories) {
      final rel = model.paths.relative(repo);
      final known =
          rel != null &&
          model.repositories.any(
            (r) => r.onDisk && model.paths.key(r.path) == model.paths.key(rel),
          );
      if (!known) {
        return '--repo $repo: no repository of the workspace (repos.yaml) '
            'is there';
      }
    }
    for (final path in paths) {
      if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
        return '--path $path: no such file or folder';
      }
    }
    return null;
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
