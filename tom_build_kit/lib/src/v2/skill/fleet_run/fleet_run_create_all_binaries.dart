/// `tom_create_all_binaries` on the fleet run (build_tom 04_wst2): the port
/// of `.claude/skills/tom_create_all_binaries/tom_create_all_binaries.sh`.
///
/// 1. code reconcile: `tom_reconcile_code` on every online host with every
///    preflight ([FleetRun.layerPasses]); a decision needed (exit 3) or a
///    refusing preflight stops the run before anything builds;
/// 2. election: one builder per platform ([FleetRun.electBuilders]);
/// 3. builds IN PARALLEL on every elected builder: a baseline of what is
///    uncommitted (`tom_dirty_work --baseline`), then `build_binaries.{sh,ps1}`
///    under the per-host watchdog ([FleetRun.runCmdOnHost] with
///    `watchdogSeconds`), then `tom_push_binaries`; every line prefixed with
///    the host;
/// 4. versioner files, one builder after the other:
///    `tom_reconcile_code --own-since=<its baseline>`;
/// 5. `tom_pull_binaries` on every host, then the final convergence (code
///    symmetric, the convergence check, then the AI layer);
/// 6. ONE run report, the builders and any NOT BUILT platform named.
///
/// What a host runs is what the script runs there today, the driver
/// included: the repository's `build_binaries.sh` (`.ps1` through
/// PowerShell on a Git Bash host) as a plain command, and the host's own
/// skill scripts `tom_dirty_work`, `tom_push_binaries`,
/// `tom_reconcile_code` and `tom_pull_binaries` (which may be the one-line
/// `exec buildkit :skill-push-binaries` and so on). The build is a process
/// on the driver too, so the watchdog can kill its whole process tree and
/// its lines can carry the host's prefix; nothing of `:skill-build-binaries`
/// or `:skill-push-binaries` is re-implemented here.
library;

import 'dart:io';

import '../code/skill_log.dart';
import '../fleet_status/fleet_walk.dart';
import '../skill_repos.dart' show SkillReposQuery;
import 'fleet_run_engine.dart';

/// The skill's name.
const skillCreateAllBinariesName = 'tom_create_all_binaries';

/// The default per-host build watchdog (`TOM_CAB_BUILD_TIMEOUT`): 6 h; 0
/// disables it.
const skillCreateAllBinariesTimeout = 21600;

/// `build_cmd_for_shell <shell> <root>`: the build invocation on a host,
/// with `TOM_BINARY_PATH` pinned to THAT checkout's `<binRel>/tom` (a login
/// shell over ssh may name another checkout). A Git Bash host runs
/// `build_binaries.ps1` through PowerShell with a Windows-form path; any
/// other host `nice -n 10 bash -l <buildSubdir>/build_binaries.sh`.
String fleetRunBuildCommand(
  String shell,
  String root,
  String binRel,
  String buildSubdir,
) {
  if (shell == 'gitbash') {
    final posix = '$root/$binRel/tom';
    final win =
        '${posix.length > 1 ? posix.substring(1, 2) : ''}:/'
        '${posix.length > 3 ? posix.substring(3) : ''}';
    return "TOM_BINARY_PATH='$win' powershell -ExecutionPolicy Bypass -File "
        "'$buildSubdir/build_binaries.ps1'";
  }
  return "TOM_BINARY_PATH='$root/$binRel/tom' nice -n 10 bash -l "
      "'$buildSubdir/build_binaries.sh'";
}

final _nonNegative = RegExp(r'^[0-9]+$');

/// The skill's own flag (`--build-timeout <s>` / `--build-timeout=<s>`)
/// taken out of [rest]: the seconds (default [fallback]), the arguments it
/// does not know, and the error when the value is no non-negative integer.
({int seconds, List<String> unknown, String? error}) fleetRunParseBuildTimeout(
  List<String> rest, {
  String fallback = '21600',
}) {
  var value = fallback;
  final unknown = <String>[];
  for (var i = 0; i < rest.length; i++) {
    final a = rest[i];
    if (a == '--build-timeout') {
      value = ++i < rest.length ? rest[i] : '';
    } else if (a.startsWith('--build-timeout=')) {
      value = a.substring(16);
    } else if (a.isNotEmpty) {
      unknown.add(a);
    }
  }
  if (!_nonNegative.hasMatch(value)) {
    return (
      seconds: 0,
      unknown: unknown,
      error:
          '--build-timeout must be a non-negative integer of seconds (got '
          "'$value')",
    );
  }
  return (seconds: int.parse(value), unknown: unknown, error: null);
}

/// A [StringSink] that writes every line to [target] with [prefix] in front
/// (`awk -v p="  [<id>] " '{ print p $0 }'`); [close] writes a last
/// unterminated line.
class FleetRunPrefixSink implements StringSink {
  /// A sink onto [target].
  FleetRunPrefixSink(this.target, this.prefix);

  /// Where the lines go.
  final StringSink target;

  /// What each line starts with.
  final String prefix;
  final _pending = StringBuffer();

  @override
  void write(Object? obj) {
    final text = '$_pending$obj';
    _pending.clear();
    final lines = text.split('\n');
    for (final line in lines.take(lines.length - 1)) {
      target.writeln('$prefix$line');
    }
    _pending.write(lines.last);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void writeln([Object? obj = '']) => write('$obj\n');

  /// Writes what is left of an unterminated line.
  void close() {
    if (_pending.isNotEmpty) write('\n');
  }
}

/// The repository paths the builds need, from repos.yaml (no fallback onto
/// a folder layout): the binaries clone (`kind: binaries`) and the one
/// repository with `build_binaries.sh` at its top (the root or a
/// `kind: code` entry). `error` (the skill exits 2) when either is not
/// there, or more than one repository has a build script.
({String binRel, String buildSubdir, String? error}) fleetRunBuildPaths(
  String root,
  String host,
) {
  List<String> rels(List<String> kinds) {
    if (!File('$root/repos.yaml').existsSync()) return const [];
    try {
      return [
        for (final l in SkillReposQuery(
          manifestFile: '$root/repos.yaml',
          root: root,
          host: host,
          kinds: kinds,
          allHosts: true,
        ).run('entries'))
          if (l.split('\t').length > 1) l.split('\t')[1],
      ];
    } on Object {
      return const [];
    }
  }

  const skill = skillCreateAllBinariesName;
  final bin = rels(const ['binaries']);
  if (bin.isEmpty) {
    return (
      binRel: '',
      buildSubdir: '',
      error:
          '$skill: repos.yaml has no `kind: binaries` entry - the binaries '
          'clone the builds push to',
    );
  }
  final found = [
    for (final rel in [
      '.',
      ...rels(const ['code']),
    ])
      if (rel.isNotEmpty && File('$root/$rel/build_binaries.sh').existsSync())
        rel,
  ];
  if (found.length == 1) {
    return (binRel: bin.first, buildSubdir: found.single, error: null);
  }
  return (
    binRel: bin.first,
    buildSubdir: '',
    error: found.isEmpty
        ? '$skill: no repository of repos.yaml (the root or a `kind: code` '
              'entry) has build_binaries.sh at its top'
        : '$skill: more than one repository has build_binaries.sh at its '
              'top: ${found.join(' ')} - which one builds is not clear',
  );
}

/// One run of `tom_create_all_binaries` on [run] (see the library comment).
class FleetRunCreateAllBinaries {
  /// A run; [forward] the flags every sub-skill gets (`--dry-run`,
  /// `--quiet`), [buildTimeout] the watchdog in seconds (0 off).
  FleetRunCreateAllBinaries(
    this.run, {
    required this.binRel,
    required this.buildSubdir,
    required this.forward,
    this.buildTimeout = skillCreateAllBinariesTimeout,
    this.now,
  });

  /// The fleet run.
  final FleetRun run;

  /// The binaries clone, relative to a host's root.
  final String binRel;

  /// The repository with `build_binaries.sh`, relative to a host's root.
  final String buildSubdir;

  /// `fwd`.
  final List<String> forward;

  /// `TOM_CAB_BUILD_TIMEOUT`.
  final int buildTimeout;

  /// Now (the run id).
  final DateTime? now;

  SkillLog get _log => run.log;
  static const _skill = skillCreateAllBinariesName;

  /// The run: 0 everything built and converged, 1 a failure / an uncovered
  /// host / a platform NOT BUILT, 3 a decision about uncommitted work.
  Future<int> execute() async {
    _log.info(
      '$_skill: driver=${run.localId} rounds=${run.options.rounds} '
      'build-timeout=${buildTimeout}s',
    );
    run.notes.reset();
    var overall = 0;
    _log.step(
      '$_skill: ===== 1. code reconcile (before anything builds) =====',
    );
    final rc = await run.layerPasses(
      'tom_reconcile_code',
      false,
      _skill,
      forward,
    );
    if (rc == 3) {
      _log.stepDone(
        _skill,
        3,
        'decision needed on uncommitted work - nothing built',
      );
      return 3;
    }
    if (rc != 0) {
      if (run.ledger.isEmpty || run.plan.order.isEmpty) {
        _log.stepDone(_skill, 1, 'no plan (VPN down, or no reachable hosts)');
        return 1;
      }
      if (run.notes.all.join(' ').contains('pass not run')) {
        run.runReport(_skill);
        _log.stepDone(_skill, 1, 'a preflight refused - nothing built');
        return 1;
      }
      _log.warn(
        '$_skill: the code reconcile was not clean - building anyway, the '
        'final convergence repeats it',
      );
      overall = 1;
    }
    final election = run.electBuilders();
    _builderLines(election.lines);
    if (!await _buildAll(election.elected)) overall = 1;
    if (!await _finalConvergence()) overall = 1;
    for (final line in election.lines) {
      if (line.contains('NOT BUILT')) {
        overall = 1;
        run.notes.add('build: $line');
      }
    }
    if (!run.runReport(_skill)) overall = 1;
    _builderLines(election.lines);
    _log.stepDone(
      _skill,
      overall,
      overall == 0 ? 'built + reconciled' : 'see warnings above',
    );
    return overall;
  }

  void _builderLines(List<String> lines) {
    _log.info('$_skill: builders this run:');
    for (final line in lines) {
      _log.info('  $line');
    }
  }

  String _runId() {
    final t = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Steps 3 and 4: false when a build or a versioner commit failed.
  Future<bool> _buildAll(List<bool> elected) async {
    final runId = _runId();
    if (run.driverRoot != null) {
      Directory('${run.driverRoot}/ztmp').createSync(recursive: true);
    }
    final plan = run.plan;
    final builders = [
      for (final i in plan.order)
        if (elected[i]) plan.hosts[i],
    ];
    _log.step(
      '$_skill: ===== 3. builds, in parallel on ${builders.length} '
      'builder(s) =====',
    );
    final results = await Future.wait([
      for (final h in builders) _buildPrefixed(h, runId),
    ]);
    var ok = true;
    final based = <FleetHost>[];
    for (var i = 0; i < builders.length; i++) {
      final h = builders[i];
      final brc = results[i];
      if (brc == 0) {
        _log.info('  ${h.id}: built and pushed');
      } else {
        _log.warn('  ${h.id}: build step failed (exit $brc)');
        run.ledger.result(h.id, 'failed');
        ok = false;
        run.notes.add(
          'build: ${h.id} failed (exit $brc${brc == 124 ? ', watchdog' : ''})',
        );
      }
      if (brc != 2) based.add(h);
    }
    _log.step(
      '$_skill: ===== 4. versioner files (each builder\'s own, then merged) =====',
    );
    for (final h in based) {
      final baseline = _baseline(runId, h.id);
      _log.info('  [${h.id}] tom_reconcile_code --own-since=$baseline');
      if (await run.runOnHost(h, 'tom_reconcile_code', [
            ...forward,
            '--own-since=$baseline',
          ]) !=
          0) {
        _log.warn('  [${h.id}] committing its versioner files failed');
        run.ledger.result(h.id, 'failed');
        ok = false;
      }
      await run.captureCmdOnHost(h, "rm -f '$baseline'");
    }
    return ok;
  }

  static String _baseline(String runId, String id) =>
      'ztmp/tom_dirty_baseline_${runId}_$id.tsv';

  /// `( build_one <idx> ) 2>&1 | awk '{ print "  [<id>] " $0 }'`.
  Future<int> _buildPrefixed(FleetHost h, String runId) async {
    final sink = FleetRunPrefixSink(_log.out, '  [${h.id}] ');
    final via = SkillLog(
      out: sink,
      err: sink,
      dryRun: _log.dryRun,
      quiet: _log.quiet,
    );
    try {
      return await _buildOne(h, runId, via);
    } finally {
      sink.close();
    }
  }

  /// `build_one <idx>`: baseline, build under the watchdog, push.
  Future<int> _buildOne(FleetHost h, String runId, SkillLog via) async {
    if (await run.runOnHost(h, 'tom_dirty_work', [
          ...forward,
          '--baseline',
          _baseline(runId, h.id),
        ], via) !=
        0) {
      via.warn(
        'could not record the pre-build baseline - not building here (its '
        'versioner files could not be told from other work)',
      );
      return 2;
    }
    final cmd = fleetRunBuildCommand(h.shell, h.root, binRel, buildSubdir);
    via.info('build_binaries (timeout=${buildTimeout}s): $cmd');
    var rc = await run.runCmdOnHost(
      h,
      cmd,
      watchdogSeconds: buildTimeout,
      label: 'build on ${h.id}',
      via: via,
    );
    switch (rc) {
      case 0:
        via.info('build ok');
      case 124:
        via.warn(
          'build KILLED after ${buildTimeout}s (watchdog) - a step hung; '
          'pushing what was built',
        );
      default:
        via.warn('build returned $rc - pushing what was built');
    }
    if (await run.runOnHost(h, 'tom_push_binaries', forward, via) != 0) {
      via.warn('tom_push_binaries returned non-zero');
      if (rc == 0) rc = 1;
    }
    return rc;
  }

  /// Step 5: false when a pass, the convergence or the AI layer failed.
  Future<bool> _finalConvergence() async {
    var ok = true;
    _log.step('$_skill: ===== 5. tom_pull_binaries on every host =====');
    if (!await run.runPass('pull', 'tom_pull_binaries', flags: forward)) {
      ok = false;
    }
    _log.step('$_skill: ===== 5. final convergence - code =====');
    if (!await run.symmetricPasses('tom_reconcile_code', forward)) ok = false;
    if (!await run.convergenceReport(false)) ok = false;
    _log.step('$_skill: ===== 5. final convergence - AI =====');
    if (await run.layerPasses('tom_reconcile_ai', true, _skill, forward) != 0) {
      ok = false;
    }
    return ok;
  }
}
