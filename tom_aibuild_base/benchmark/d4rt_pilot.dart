// The D4rt pilot of the workspace tooling (build_tom 01a_wst9): how fast a
// D4rt rule is against native Dart and the Python script it replaces, cold
// and warm, and how the check runner should run D4rt rules (batched per
// project or one rule over all projects; how many D4rt workers).
//
//   dart compile exe benchmark/d4rt_pilot.dart -o <out>/d4rt_pilot
//   <out>/d4rt_pilot <workspace folder> [--rounds 20]
//
// Run it on a quiet machine; it reads, never writes, the workspace (the
// runner's caches go to a temporary folder).
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/d4rt.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

const _pilotScope = 'tom_ai/core';
const _pilotScript = 'tool/checks/tooling_table.dart';

/// The benchmark's project rules with the files each reads.
const _benchRules = {
  'pubspec_description': ['pubspec.yaml'],
  'readme_title': ['README.md'],
  'doc_links': ['**.md'],
};

Future<void> main(List<String> args) async {
  final workspace = p.normalize(p.absolute(args.first));
  final roundsAt = args.indexOf('--rounds');
  final rounds = roundsAt < 0 ? 20 : int.parse(args[roundsAt + 1]);
  final scripts = p.join(p.dirname(Platform.script.toFilePath()), 'scripts');
  final benchDir = Directory(scripts).existsSync()
      ? scripts
      : p.join(workspace, 'tom_ai/basics/tom_aibuild_base/benchmark/scripts');

  final discover = Stopwatch()..start();
  final model = await WorkspaceModel.discover(
    workspace,
    projectRoot: workspace,
  );
  print(
    'model: ${model.projects.length} projects, '
    '${discover.elapsedMilliseconds} ms',
  );

  await _pilot(model, workspace, rounds);
  await _projectRules(model, benchDir);
}

// ---------------------------------------------------------------------------
// The pilot rule: D4rt cold and warm, native, Python.

Future<void> _pilot(WorkspaceModel model, String workspace, int rounds) async {
  final scopeAbs = p.join(workspace, _pilotScope);
  final scope = model.paths.relative(scopeAbs)!;
  final files = listScopeFiles(model.root.path, scopeAbs);
  final source = File(p.join(scopeAbs, _pilotScript)).readAsStringSync();
  CheckContext context() => CheckContext(
    RuleScope(RuleRunClass.repository, scope),
    ScopeSnapshot(tomRoot: model.root.path, scopePath: scope, files: files),
    const {},
  );

  final cold = Stopwatch()..start();
  final first = context();
  await ScriptEngine.instance.call(source, _pilotScript, 'check', first);
  final coldMs = cold.elapsedMicroseconds / 1000;
  final warm = <double>[];
  for (var i = 0; i < rounds; i++) {
    final c = context();
    final w = Stopwatch()..start();
    await ScriptEngine.instance.call(source, _pilotScript, 'check', c);
    warm.add(w.elapsedMicroseconds / 1000);
  }
  final native = <double>[];
  for (var i = 0; i < rounds; i++) {
    final w = Stopwatch()..start();
    _nativeToolingTable(context());
    native.add(w.elapsedMicroseconds / 1000);
  }
  final python = <double>[];
  for (var i = 0; i < 5; i++) {
    final w = Stopwatch()..start();
    final r = Process.runSync('python3', [
      'tool/check_tooling_table.py',
    ], workingDirectory: scopeAbs);
    python.add(w.elapsedMicroseconds / 1000);
    if (r.exitCode != 0) print('python exit ${r.exitCode}');
  }
  print('pilot tom-core.tooling-table (${first.findingCount} findings):');
  print('  d4rt cold (engine, bridges, parse, run): ${_ms(coldMs)}');
  print(
    '  d4rt warm median of $rounds: ${_ms(_median(warm))} '
    '(min ${_ms(warm.reduce((a, b) => a < b ? a : b))})',
  );
  print('  native Dart median: ${_ms(_median(native))}');
  print('  python3 (process) median of 5: ${_ms(_median(python))}');
  print(
    '  d4rt warm / native: '
    '${(_median(warm) / _median(native)).toStringAsFixed(1)}x',
  );
}

/// The native Dart port of the pilot rule, for the comparison.
void _nativeToolingTable(CheckContext c) {
  final section = c.section('README.md', '## Repository tooling');
  if (section == null) return;
  final onDisk = {for (final f in c.files('tool/*.py')) f.substring(5)};
  final listed = {
    for (final m in RegExp(
      r'^\|\s*\[`tool/([A-Za-z0-9_]+\.py)`\]',
      multiLine: true,
    ).allMatches(section))
      m.group(1)!,
  };
  final invoked = {
    for (final m in RegExp(
      r'^python3 tool/([A-Za-z0-9_]+\.py)',
      multiLine: true,
    ).allMatches(section))
      m.group(1)!,
  };
  for (final n in onDisk.difference(listed)) {
    c.finding('x.unlisted', n);
  }
  for (final n in listed.difference(onDisk)) {
    c.finding('x.stale', n);
  }
  for (final n in onDisk.where((n) => n.startsWith('check_'))) {
    if (!invoked.contains(n)) c.finding('x.undocumented', n);
  }
}

// ---------------------------------------------------------------------------
// D4rt project rules over every project: batches and workers.

Future<void> _projectRules(WorkspaceModel model, String benchDir) async {
  final tmp = Directory.systemTemp.createTempSync('d4rt_pilot_');
  try {
    List<CheckRule> rulesFor(Iterable<String> names) => [
      for (final name in names)
        for (final project in model.projects)
          ScriptRule(
            declaration: ScriptRuleDeclaration(
              rule: 'bench.${name.replaceAll('_', '-')}',
              script: '$name.dart',
              title: name,
              inputs: _benchRules[name]!,
            ),
            scopePath: project.path,
            // The script is read from the benchmark's folder.
            scriptPath: model.paths.relative(p.join(benchDir, '$name.dart'))!,
            runClass: RuleRunClass.project,
            project: ScriptProject.of(project),
          ),
    ];

    Future<({Duration wall, CheckRun run})> run(
      List<CheckRule> rules,
      int jobs,
      int d4rtJobs,
    ) async {
      final w = Stopwatch()..start();
      final r = await CheckRunner(
        model,
        rules: rules,
        options: CheckOptions(
          jobs: jobs,
          interpreterJobs: d4rtJobs,
          useCache: false,
          cacheFolder: p.join(tmp.path, 'v'),
          hashCacheFile: p.join(tmp.path, 'h.json'),
        ),
      ).run();
      return (wall: w.elapsed, run: r);
    }

    final jobs = Platform.numberOfProcessors.clamp(1, 8);
    final all = rulesFor(_benchRules.keys);
    String part(CheckRun r, String name) {
      final x = r.record.parts.where((x) => x.name == name);
      return x.isEmpty ? '-' : _ms(x.first.duration.inMicroseconds / 1000);
    }

    // A first run fills the hash cache the cache keys are taken from; the
    // runs measured below find it filled, as a run in a workspace does.
    await run(all, jobs, 2);
    print(
      'project rules: ${_benchRules.length} D4rt rules x '
      '${model.projects.length} projects, $jobs workers, no cache',
    );
    for (final d4rtJobs in [1, 2, 4, 8]) {
      if (d4rtJobs > jobs) break;
      final r = await run(all, jobs, d4rtJobs);
      final first = [for (final f in r.run.interpreterFirst) f.duration];
      final warm = [
        for (final d in r.run.interpreterWarm) d.inMicroseconds / 1000,
      ];
      print(
        '  batched, $d4rtJobs D4rt worker(s): ${_ms(r.wall.inMicroseconds / 1000)} '
        'wall (cache keys ${part(r.run, 'cache keys')}, batches '
        '${part(r.run, 'batches')}); first items ${first.map((d) => _ms(d.inMicroseconds / 1000)).join(', ')}; '
        '${warm.length} warm items, median ${_ms(_median(warm))}',
      );
    }
    var oneByOne = Duration.zero;
    final perRule = <String>[];
    for (final name in _benchRules.keys) {
      final r = await run(rulesFor([name]), jobs, 2);
      oneByOne += r.wall;
      perRule.add('$name ${part(r.run, 'batches')}');
    }
    print(
      '  one rule over all projects at a time (3 runs, 2 D4rt workers): '
      '${_ms(oneByOne.inMicroseconds / 1000)} wall (batches: '
      '${perRule.join(', ')})',
    );
  } finally {
    tmp.deleteSync(recursive: true);
  }
}

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  return s[s.length ~/ 2];
}

String _ms(double ms) => ms >= 1000
    ? '${(ms / 1000).toStringAsFixed(2)} s'
    : '${ms.toStringAsFixed(1)} ms';
