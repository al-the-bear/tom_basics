/// `buildkit :skill-dirty-work`: the port of the fleet skill
/// `tom_dirty_work` (`.claude/skills/tom_dirty_work/tom_dirty_work.sh` with
/// `_lib/dirty_scan_lib.sh` and `_lib/dirty_work.py`). It finds the
/// uncommitted work on every fleet host and carries out what the user
/// decides for it: `--scan` (this host, machine-readable), `--fleet` (every
/// reachable host, one decision document), `--apply <doc>` (the answers),
/// `--baseline <file>` and `--apply-group` (one group on this host).
///
/// Texts, streams and exit codes are the script's: 0 ok, 1 failure, 2
/// usage (and no fleet setup, an unguarded test tree), 3 decision needed, 4
/// refused (a group changed since the scan).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../executors/locks_executor.dart';
import '../code/skill_log.dart';
import '../fleet_status/fleet_skill_support.dart';
import '../skill_common.dart' show skillEntries, skillWriteBaseline;
import '../skill_fleet.dart';
import 'dirty_apply.dart';
import 'dirty_doc.dart';
import 'dirty_fleet.dart';
import 'dirty_preflight.dart';
import 'dirty_scan.dart';
import 'dirty_usual.dart';

/// The command's name.
const dirtyWorkCommandName = 'skill-dirty-work';

const _modes = ['scan', 'fleet', 'apply', 'baseline', 'apply-group'];

ToolResult _exit(int code, [String what = 'tom_dirty_work']) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(what, exitCode: code);

/// `:skill-dirty-work` (see the library comment).
class SkillDirtyWorkExecutor extends CommandExecutor {
  /// [out] / [err] replace stdout / stderr; [environment] the process's
  /// (`TOM_WS_ROOT`, `TOM_REPOS_HOST`, `TOM_FLEET_WS_SUFFIX`,
  /// `GIT_CONFIG_GLOBAL`, ...); [workingDirectory] where the root is looked
  /// for; [hostname] the name the fleet setup is matched with. For tests:
  /// [classifier] (the kinds' table and the freshness check),
  /// [gitEnvironment] (what git runs with), [remote] and [reachable] (the
  /// peers), [locksRunner] (`pub get` of the lock safety net), [now].
  SkillDirtyWorkExecutor({
    this.out,
    this.err,
    this.environment,
    this.workingDirectory,
    this.hostname,
    this.classifier = const DwClassifier(),
    this.gitEnvironment,
    this.remote = dwSshRun,
    this.reachable = dwSshReachable,
    this.locksRunner,
    this.now,
  });

  final StringSink? out;
  final StringSink? err;
  final Map<String, String>? environment;
  final String? workingDirectory;
  final String? hostname;
  final DwClassifier classifier;
  final Map<String, String>? gitEnvironment;
  final DwRemoteRun remote;
  final DwReachable reachable;
  final LocksProcessRunner? locksRunner;
  final DateTime? now;

  Map<String, String> get _env => environment ?? Platform.environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            ':$dirtyWorkCommandName runs over the whole tree, without the '
            'traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final opts = args.optionsFor(dirtyWorkCommandName);
    final log = SkillLog(
      out: out ?? stdout,
      err: err ?? stderr,
      dryRun: args.flagFor(dirtyWorkCommandName, 'dry-run'),
      quiet: opts['quiet'] == true,
    );
    final cwd = workingDirectory ?? Directory.current.path;
    final ws = fleetWsRoot(given: args.root, environment: _env, cwd: cwd);
    if (ws == null) {
      log.error(fleetNoRootMessage(cwd));
      return _exit(2, 'no fleet setup');
    }
    final String host;
    final Map<String, Object?> setup;
    try {
      setup = fleetLoad(ws);
      host = fleetMachine(ws, data: setup, hostname: hostname);
    } on FleetSetupMissing catch (e) {
      log.error(e.message);
      return _exit(2, 'no fleet setup');
    }
    final refusal = fleetTestTreeRefusal(
      'tom_dirty_work',
      ws,
      environment: _env,
    );
    if (refusal != null) {
      refusal.forEach(log.error);
      return _exit(2, 'an unguarded test tree');
    }
    final modes = [
      for (final m in _modes)
        if (opts[m] == true) m,
    ];
    final pos = args.commandArgs[dirtyWorkCommandName]?.positionalArgs ?? [];
    if (modes.length != 1) {
      log.error(
        'tom_dirty_work: expected --fleet, --apply <doc>, --scan, --baseline '
        '<file> or --apply-group …',
      );
      return _exit(2, 'usage');
    }
    final run = _Run(this, log, ws, host, setup, opts, pos);
    return _exit(switch (modes.single) {
      'scan' => await run.scan(),
      'baseline' => await run.baseline(),
      'apply-group' => await run.applyGroup(),
      'fleet' => await run.fleet(),
      _ => await run.apply(),
    });
  }
}

/// One run of the command.
class _Run {
  _Run(this.x, this.log, this.root, this.host, this.setup, this.opts, this.pos);

  final SkillDirtyWorkExecutor x;
  final SkillLog log;
  final String root;
  final String host;
  final Map<String, Object?> setup;
  final Map<String, dynamic> opts;
  final List<String> pos;

  Map<String, String> get env => x._env;

  /// `abs_in_ws`: relative paths taken from the root.
  String absInWs(String path) => p.isAbsolute(path) ? path : p.join(root, path);

  RepoSet? _set() {
    try {
      return RepoSet.discover(root);
    } on Object {
      return null;
    }
  }

  // ------------------------------------------------------------------ scan

  /// `--scan`: the lock safety net (its log on stderr), then the rows.
  Future<int> scan() async {
    final toErr = SkillLog(
      out: log.err,
      err: log.err,
      dryRun: log.dryRun,
      quiet: log.quiet,
    );
    await commitResolvingLocks(toErr);
    await repairNeverTracked(toErr);
    final rows = await scanRows(log);
    if (rows == null) return 1;
    for (final r in rows) {
      log.echo(r);
    }
    return 0;
  }

  /// This host's rows, or null (after the failure lines on [into]).
  Future<List<String>?> scanRows(SkillLog into) async {
    final found = await dwScanHost(
      root,
      classifier: x.classifier,
      gitEnvironment: x.gitEnvironment,
      now: x.now,
    );
    if (found.scan == null) {
      dwLogScanFailure(into, found.problem!);
      return null;
    }
    return found.scan!.rows();
  }

  /// `tom_commit_resolving_locks tom_dirty_work`: buildkit's
  /// `:locks --commit-dirty` (each modified tracked application lock whose
  /// `pub get --enforce-lockfile` passes committed as
  /// `Locks: refresh (<host>)`), its lines logged on [to]. Never fails.
  Future<void> commitResolvingLocks(SkillLog to) async {
    final reposHost = (env['TOM_REPOS_HOST'] ?? '').isNotEmpty
        ? env['TOM_REPOS_HOST']!
        : (host.isNotEmpty ? host : fleetHostname());
    final lines = StringBuffer();
    try {
      await LocksExecutor(
        out: lines,
        runner: x.locksRunner,
      ).executeWithoutTraversal(
        CliArgs(
          root: root,
          dryRun: to.dryRun,
          commandArgs: {
            locksCommandName: PerCommandArgs(
              commandName: locksCommandName,
              options: {'commit-dirty': true, 'host': reposHost},
            ),
          },
        ),
      );
    } on Object {
      return;
    }
    for (final line in '$lines'.split('\n')) {
      final space = line.indexOf(' ');
      if (space < 0) continue;
      final f = line.substring(space + 1).split('\t');
      String at(int i) => i < f.length ? f[i] : '';
      switch (line.substring(0, space)) {
        case 'LOCKCOMMIT':
          to.info(
            'tom_dirty_work: Locks: refresh ($reposHost) committed in '
            '${at(0)} (${at(1)}): ${at(2)}',
          );
        case 'WOULDCOMMIT':
          to.info(
            'tom_dirty_work: DRY-RUN - would commit Locks: refresh '
            '($reposHost) in ${at(0)}: ${at(2)}',
          );
        case 'LOCKFAIL':
          to.warn(
            'tom_dirty_work: ${at(0)}/${at(1)} does not resolve - it '
            'stays uncommitted work (${at(2)})',
          );
      }
    }
  }

  /// `tom_repair_never_tracked tom_dirty_work`: rule 1 of the usual rules
  /// (the root's `repo_skills.md` § 2.5) - a repository with untracked files
  /// in a never-tracked folder gets the folder in its own `.gitignore`,
  /// committed alone; its lines logged on [to]. Not on a peer. Never fails.
  Future<void> repairNeverTracked(SkillLog to) async {
    if ((env['TOM_FR_ROLE'] ?? '') == 'peer') return;
    final found = await dwScanHost(
      root,
      classifier: x.classifier,
      gitEnvironment: x.gitEnvironment,
      now: x.now,
      readLeases: false,
    );
    final scan = found.scan;
    final set = _set();
    if (scan == null || set == null) return;
    final upstreams = {
      for (final e in skillEntries(set, kinds: {'upstream'})) e.abs,
    };
    for (final r in scan.repos) {
      if (r.ignored.isEmpty || upstreams.contains(r.abs)) continue;
      final line = await skillRepairNeverTracked(
        r.abs,
        r.abs == set.root ? '.' : r.disp,
        {
          for (final f in r.ignored.keys)
            f.substring(0, f.length - 1).split('/').last,
        },
        dryRun: to.dryRun,
        env: x.gitEnvironment,
      );
      if (line == null) continue;
      final space = line.indexOf(' ');
      final f = line.substring(space + 1).split('\t');
      String at(int i) => i < f.length ? f[i] : '';
      switch (line.substring(0, space)) {
        case 'REPAIRED':
          to.info(
            'tom_dirty_work: ${at(0)}: ${at(2)} added to its .gitignore and '
            'committed (${at(1)}) - the usual rules, never tracked',
          );
        case 'WOULDREPAIR':
          to.info(
            'tom_dirty_work: DRY-RUN - would add ${at(2)} to the .gitignore of '
            '${at(0)}',
          );
        case 'REPAIRHELD':
          to.warn(
            'tom_dirty_work: ${at(0)}: ${at(1)} missing in its .gitignore, not '
            'added - ${at(2)}',
          );
      }
    }
  }

  // -------------------------------------------------------------- baseline

  /// `--baseline <file>`.
  Future<int> baseline() async {
    if (pos.isEmpty) {
      log.error('tom_dirty_work: --baseline needs a file');
      return 2;
    }
    final file = absInWs(pos.first);
    final set = _set();
    var n = -1;
    String? problem;
    if (set == null) {
      problem = 'No valid repos.yaml at or above $root.';
    } else {
      try {
        n = await skillWriteBaseline(set, file, env: x.gitEnvironment);
      } on FileSystemException catch (e) {
        problem = '${e.message} (${e.path})';
      }
    }
    if (problem != null) {
      log.error(
        'tom_dw_write_baseline: buildkit :skill-dirty-scan '
        '--baseline failed (exit 1):',
      );
      log.err.writeln('    $problem');
      log.error('tom_dirty_work: could not write $file');
      return 1;
    }
    log.info('tom_dirty_work: baseline of $n uncommitted path(s) → $file');
    return 0;
  }

  // ----------------------------------------------------------- apply-group

  /// `--apply-group`: one group on this host, its `APPLIED` line on
  /// stdout.
  Future<int> applyGroup() async {
    if (pos.length < 5) {
      log.error(
        'tom_dirty_work: --apply-group <root> <repo> <group> '
        '<fingerprint> <commit|stash> [<message-base64>]',
      );
      return 2;
    }
    final r = await runGroup(
      DwGroupAction(
        label: pos[0],
        disp: pos[1],
        group: pos[2],
        fingerprint: pos[3],
        action: pos[4],
        message64: pos.length > 5 ? pos[5] : '',
      ),
      log,
    );
    log.echo(r.line);
    return r.exit;
  }

  Future<DwApplied> runGroup(DwGroupAction a, SkillLog into) async {
    final set = _set();
    if (set == null) {
      return (
        exit: 1,
        line:
            'APPLIED\tfailed\t${a.label}/${a.disp} ${a.group}: repo not on '
            'this host',
      );
    }
    return dwApplyGroup(
      set,
      a,
      host: host,
      log: into,
      classifier: x.classifier,
      env: x.gitEnvironment,
      at: x.now,
    );
  }

  // ------------------------------------------------------------------ fleet

  /// `--fleet`: the plan, the preflight, the notes.
  Future<int> fleet() async {
    final dirty = opts['dirty'];
    if (dirty != null &&
        dirty != 'ask' &&
        dirty != 'hold' &&
        dirty != 'usual') {
      log.error("--dirty must be ask, hold or usual (got '$dirty')");
      return 1;
    }
    for (final flag in ['no-lock', 'force-lock']) {
      if (opts[flag] == true) {
        log.error(
          '--$flag: this skill takes no fleet lock (no repository '
          'depends on another\'s commit); drop the flag',
        );
        return 1;
      }
    }
    final options = DwFleetOptions(
      hosts: '${opts['hosts'] ?? ''}',
      from: '${opts['from'] ?? ''}',
      strict: opts['strict'] == true,
    );
    final me = options.from.isNotEmpty ? options.from : host;
    final plan = await dwFleetPlan(
      setup,
      me: me,
      options: options,
      reachable: x.reachable,
      log: log,
      suffix: env['TOM_FLEET_WS_SUFFIX'] ?? '',
    );
    if (plan == null) return 1;
    final notes = <String>[];
    var rc = await dwFleetPreflight(
      plan,
      root: root,
      me: me,
      localScan: _localScan,
      remote: x.remote,
      log: log,
      notes: notes,
      now: x.now,
    );
    for (final n in notes) {
      log.warn('  $n');
    }
    if (rc == 0 && notes.any((n) => n.contains('NOT scanned'))) rc = 1;
    return rc;
  }

  /// `tom_dirty_work --scan` on this host with its stderr dropped.
  Future<List<String>?> _localScan() async {
    final quiet = SkillLog(
      out: StringBuffer(),
      err: StringBuffer(),
      dryRun: log.dryRun,
      quiet: true,
    );
    await commitResolvingLocks(quiet);
    return scanRows(quiet);
  }

  // ------------------------------------------------------------------ apply

  /// `--apply <doc> [--unanswered=leave|recommended]`.
  Future<int> apply() async {
    if (pos.isEmpty) {
      log.error(
        'tom_dirty_work: --apply <doc> [--unanswered=leave|recommended]',
      );
      return 2;
    }
    final doc = absInWs(pos.first);
    if (pos.length > 1) {
      log.error("tom_dirty_work: unknown argument '${pos[1]}'");
      return 2;
    }
    final unanswered = '${opts['unanswered'] ?? 'leave'}';
    final file = File(doc);
    if (!file.existsSync()) {
      log.error('tom_dirty_work: no decision document at $doc');
      return 1;
    }
    final plan = _plan(file.readAsStringSync(), unanswered);
    if (plan == null) {
      log.error(
        'tom_dirty_work: the answers in $doc could not be read (see '
        'above) — nothing applied',
      );
      return 1;
    }
    final done = await dwApplyPlan(
      plan,
      me: host,
      hosts: [
        for (final r in fleetRows(setup))
          (id: r[0], ssh: r[1], root: r[2], shell: r[3]),
      ],
      local: (a) async {
        final buffer = StringBuffer();
        final inner = SkillLog(
          out: buffer,
          err: buffer,
          dryRun: log.dryRun,
          quiet: log.quiet,
        );
        final r = await runGroup(a, inner);
        buffer.writeln(r.line);
        return (exit: r.exit, out: '$buffer');
      },
      remote: x.remote,
      log: log,
      remoteRoot: (r) => dwSuffixedRoot(r, env['TOM_FLEET_WS_SUFFIX'] ?? ''),
    );
    return _record(doc, done.results, done.exit, done.acted);
  }

  /// The plan of [text], or null after the errors on stderr.
  List<DwPlanRow>? _plan(String text, String unanswered) {
    if (unanswered != 'leave' && unanswered != 'recommended') {
      log.err.writeln(
        "dirty_work.py: error: argument --unanswered: invalid choice: "
        "'$unanswered' (choose from 'leave', 'recommended')",
      );
      return null;
    }
    final plan = dwPlan(text, unanswered: unanswered);
    if (plan.errors.isEmpty) return plan.rows;
    for (final e in plan.errors) {
      log.err.writeln('dirty_work: $e');
    }
    log.err.writeln(
      'dirty_work: nothing applied - correct the answers above '
      'and run --apply again',
    );
    return null;
  }

  int _record(String doc, List<DwResult> results, int rc, int acted) {
    final base = doc.endsWith('.md') ? doc.substring(0, doc.length - 3) : doc;
    var rcAll = rc;
    try {
      File('$base.results.tsv')
          .writeAsStringSync(results.map((r) => '${r.join('\t')}\n').join());
      dwRecord(doc, results, now: x.now);
    } on FileSystemException catch (e) {
      log.err.writeln('dirty_work: ${e.message} (${e.path})');
      rcAll = 1;
    }
    if (rcAll == 0) {
      log.stepDone(
        'tom_dirty_work',
        0,
        '$acted group(s) committed/stashed; '
            'results appended to $doc',
      );
    } else {
      log.stepDone(
        'tom_dirty_work',
        1,
        'some groups were refused or failed — '
            'see $doc',
      );
    }
    return rcAll;
  }
}
