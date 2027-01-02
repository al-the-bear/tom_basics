/// The run statistics of the scripts buildkit runs (build_tom
/// tomchecks_p01_9; tom_aibuild_base `ScriptStats`, `doc/script_stats.md`).
///
/// [ScriptStatsRecorder] is buildkit's run recorder: besides the run record
/// it counts what the run ran in `testlog/results/script-stats.json` of the
/// workspace folder holding the run's root (the Tom root for a run there):
///
/// - with the global `--count-as <script id>` (what a hook's or skill's
///   wrapper passes), the whole run for that script;
/// - else a pipeline as `pipeline:<name>` and each of its steps (the parts
///   `pipeline <name>: <step>` of its record) as `pipeline:<name>/<step>`, a project program (`:tool <name>`) as
///   `tool:<name>`, each generator `:regenerate` ran as
///   `generator:<project>`;
/// - always what tom_aibuild_base's `ScriptRuns` counted during the run (the
///   check rules `rule:<id>`, the `:dcli` scripts).
library;

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show ScriptRuns, ScriptStats;
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The global option naming the script a run counts for.
const countAsOption = 'count-as';

/// The value of `--count-as` in [args] (`--count-as <id>` or
/// `--count-as=<id>`), or null.
String? countAsOf(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--$countAsOption' && i + 1 < args.length) return args[i + 1];
    if (a.startsWith('--$countAsOption=')) {
      final v = a.substring(countAsOption.length + 3);
      return v.isEmpty ? null : v;
    }
  }
  return null;
}

/// The scripts [run] counts as, with their durations (see the library
/// documentation); the runs `ScriptRuns` counted are not in it.
Map<String, Duration> scriptRunsOf(RunRecord run) {
  final total = run.end.difference(run.start);
  final countAs = countAsOf(run.arguments);
  if (countAs != null) return {countAs: total};
  final out = <String, Duration>{};
  void add(String id, Duration? d) =>
      out[id] = (out[id] ?? Duration.zero) + (d ?? Duration.zero);
  final command = run.command.trim();
  if (command.isEmpty) return out;
  if (!command.startsWith(':')) {
    // A pipeline (`buildkit <pipeline>`): the pipeline, and each step the
    // runner timed as the part `pipeline <name>: <step>`.
    add('pipeline:$command', total);
    final prefix = 'pipeline $command: ';
    for (final part in run.parts) {
      if (!part.name.startsWith(prefix)) continue;
      add(
        'pipeline:$command/${part.name.substring(prefix.length)}',
        part.duration,
      );
    }
    return out;
  }
  final commands = command.split(' ');
  if (commands.contains(':tool')) {
    final i = run.arguments.indexOf(':tool');
    if (i >= 0 &&
        i + 1 < run.arguments.length &&
        !run.arguments[i + 1].startsWith('-')) {
      add('tool:${run.arguments[i + 1]}', total);
    }
  }
  if (commands.contains(':regenerate')) {
    for (final item in run.items) {
      if (item.status == ResultStatus.skip) continue;
      if (item.id != ':regenerate' && commands.length > 1) continue;
      add('generator:${item.scope.path}', item.duration);
    }
  }
  return out;
}

/// buildkit's recorder: the run record, then the run statistics.
class ScriptStatsRecorder extends RunRecorder {
  ScriptStatsRecorder({required super.tool, super.toolVersion});

  @override
  List<String> write(RunRecord run) {
    final files = super.write(run);
    try {
      final root = run.root ?? p.current;
      final folder = findWorkspaceRootOrNull(root) ?? root;
      for (final e in scriptRunsOf(run).entries) {
        ScriptRuns.count(e.key, e.value);
      }
      ScriptRuns.flush(folder, at: run.start);
    } on Object catch (e) {
      // The statistics never fail a run.
      onError?.call(e);
    }
    return files;
  }
}

/// The statistics file buildkit counts a run in [root] in.
String scriptStatsFolderOf(String root) =>
    findWorkspaceRootOrNull(root) ?? root;

/// The statistics of the folder a run in [root] counts in.
ScriptStats scriptStatsAt(String root) =>
    ScriptStats.load(scriptStatsFolderOf(root));
