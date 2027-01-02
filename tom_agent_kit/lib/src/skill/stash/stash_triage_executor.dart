/// `buildkit :skill-stash-triage`: the port of the fleet skill
/// `tom_stash_triage` (`.claude/skills/tom_stash_triage/tom_stash_triage.sh`
/// with `_lib/stash_triage_lib.sh`). It reads every git stash on this machine
/// — the root, every cloned entry of repos.yaml whatever its kind, and the
/// repo-based quests of `_ai` — exports each one's patch first, judges it on
/// two axes (stash_triage_decisions.dart) and, only with `--drop-upstream`,
/// drops the ones that provably carry nothing, by sha.
///
/// Texts, streams and exit codes are the script's: 0 when the walk
/// completed (whatever it found), 1 when the export folder cannot be made or
/// a drop failed, 2 without the fleet setup or in an unguarded test tree.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../skill_fleet.dart';
import 'stash_triage_decisions.dart';
import 'stash_triage_git.dart';
import 'stash_triage_walk.dart';

/// The command's name.
const stashTriageCommandName = 'skill-stash-triage';

/// The skill's logging (`tom_log`): `[info]` and `[step]` on stdout (`info`
/// left out with `--quiet`), `[warn]` and `[err] ` on stderr.
class _Log {
  _Log(this.out, this.err, this.quiet);

  final StringSink out;
  final StringSink err;
  final bool quiet;

  void info(String m) {
    if (!quiet) out.writeln('[info] $m');
  }

  void step(String m) => out.writeln('[step] $m');
  void warn(String m) => err.writeln('[warn] $m');
  void error(String m) => err.writeln('[err]  $m');
}

/// The options of one run.
class _Options {
  _Options(this.exportDir, this.drop, this.oneRepo);
  final String exportDir;
  final bool drop;
  final String oneRepo;
}

/// `:skill-stash-triage` (see the library comment).
class SkillStashTriageExecutor extends CommandExecutor {
  /// [out] / [err] replace stdout / stderr; [environment] the process's
  /// (`TOM_WS_ROOT`, `GIT_CONFIG_GLOBAL`, `TST_DART`, `PATH`, ... and what
  /// git gets); [workingDirectory] where the root is looked for; [hostname]
  /// the host name the fleet setup is matched with; [now] the run's date.
  SkillStashTriageExecutor({
    this.out,
    this.err,
    this.environment,
    this.workingDirectory,
    this.hostname,
    this.now,
  });

  final StringSink? out;
  final StringSink? err;
  final Map<String, String>? environment;
  final String? workingDirectory;
  final String? hostname;
  final DateTime? now;

  Map<String, String> get _env => environment ?? Platform.environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            ':$stashTriageCommandName runs over the whole machine, without '
            'the traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final opts = args.optionsFor(stashTriageCommandName);
    // --dry-run is taken as the skill takes it (tom_parse_flags) and changes
    // nothing: the skill has no dry run of its own.
    args.flagFor(stashTriageCommandName, 'dry-run');
    final log = _Log(out ?? stdout, err ?? stderr, opts['quiet'] == true);
    final options = _Options(
      (opts['export'] as String?) ?? '',
      opts['drop-upstream'] == true,
      (opts['repo'] as String?) ?? '',
    );

    final cwd = workingDirectory ?? Directory.current.path;
    final ws = stashWsRoot(_env, cwd);
    if (ws == null) {
      log.error(
        '[err]  ws_root: not inside a Tom workspace (no .tom/tom_root.yaml '
        'above \$PWD=$cwd)',
      );
      return const ToolResult.failure('no fleet setup', exitCode: 2);
    }
    final String host;
    try {
      host = fleetMachine(ws, data: fleetLoad(ws), hostname: hostname);
    } on FleetSetupMissing catch (e) {
      log.error(e.message);
      return const ToolResult.failure('no fleet setup', exitCode: 2);
    }
    final refusal = stashTestTreeRefusal('tom_stash_triage', ws, _env);
    if (refusal != null) {
      refusal.forEach(log.error);
      return const ToolResult.failure('an unguarded test tree', exitCode: 2);
    }
    return _triage(log, options, ws, host);
  }

  /// `YYYYMMDD` of the run's date.
  String _today() {
    final d = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}${two(d.month)}${two(d.day)}';
  }

  Future<ToolResult> _triage(
    _Log log,
    _Options options,
    String ws,
    String host,
  ) async {
    final exportDir = options.exportDir.isEmpty
        ? '$ws/ztmp/stash_triage_${host}_${_today()}'
        : options.exportDir;
    try {
      Directory(exportDir).createSync(recursive: true);
    } on FileSystemException {
      log.error('cannot create the export directory: $exportDir');
      return const ToolResult.failure('no export directory', exitCode: 1);
    }

    final List<String> repos;
    if (options.oneRepo.isNotEmpty) {
      repos = [options.oneRepo];
    } else {
      final walk = stashWalk(ws, host);
      walk.errors.forEach(log.err.writeln);
      repos = walk.repos;
    }

    final tally = StashTally();
    log.step(
      'stash triage on $host — what is parked, and is any of it still needed?',
    );
    log.out
      ..writeln()
      ..writeln(stashHeaderRow());
    for (final repo in repos) {
      if (repo.isEmpty) continue;
      await _repo(log, options, ws, host, repo, exportDir, tally);
    }
    log.out.writeln();
    return _summary(log, options, host, exportDir, tally);
  }

  /// Judges (and with `--drop-upstream` drops) the stashes of one repository.
  Future<void> _repo(
    _Log log,
    _Options options,
    String ws,
    String host,
    String repo,
    String exportDir,
    StashTally tally,
  ) async {
    final git = StashGit(repo, environment);
    if (!await git.ok(['rev-parse', '--git-dir'])) return;
    final label = stashLabel(repo, ws);
    // Read the list ONCE: dropping renumbers `stash@{n}`, so every stash is
    // resolved to its immutable sha first and the list is never re-read.
    final list = await git.run([
      'stash',
      'list',
      '--date=iso',
      '--pretty=%H%x09%cd%x09%gs',
    ]);
    final rows = <String>[];
    for (final line in '${list.stdout}'.split('\n')) {
      if (line.isEmpty) continue;
      final subject = line.substring(line.lastIndexOf('\t') + 1);
      if (await stashBranchOk(git, subject)) rows.add(line);
    }
    var idx = 0;
    for (final row in rows) {
      final s = stashSplitRow(row);
      final patch =
          '$exportDir/${stashPatchName(host, label, idx, s.date)}.patch';
      await _export(git, s.sha, patch);
      final stashClass = await stashClassifyPatch(git, patch);
      final substance = await stashSubstance(
        git,
        s.sha,
        formatOnly: () =>
            stashFormatOnly(git, s.sha, environment: _env, wsRoot: ws),
      );
      final files = stashNonEmptyLines(
        '${(await git.run(['stash', 'show', '--name-only', s.sha])).stdout}',
      ).length;
      tally.count(stashClass, substance);
      log.out.writeln(
        stashRow(
          stashCut(label, 38),
          stashCut(s.sha, 6),
          stashCut(s.date, 10),
          stashClass,
          substance,
          '$files',
        ),
      );
      if (s.subject.isNotEmpty) {
        log.out.writeln(stashSubRow('↳ ${stashCut(s.subject, 90)}'));
      }
      if (options.drop && stashDisposable(stashClass, substance)) {
        await _drop(log, git, label, s.sha, patch, tally);
      }
      idx++;
    }
  }

  /// Writes the stash's patch to [patch]; a failed extraction is classified
  /// afterwards, never fatal.
  Future<void> _export(StashGit git, String sha, String patch) async {
    final bytes = await stashPatch(git, sha);
    try {
      File(patch).writeAsBytesSync(bytes);
    } on FileSystemException {
      // Classified as empty below, as the skill does.
    }
  }

  /// Drops the stash [sha] by its sha, never by an index read before.
  Future<void> _drop(
    _Log log,
    StashGit git,
    String label,
    String sha,
    String patch,
    StashTally tally,
  ) async {
    final list = await git.out(['stash', 'list', '--format=%H %gd']);
    String? ref;
    for (final line in list.split('\n')) {
      final f = line.split(RegExp(r'\s+'));
      if (f.length >= 2 && f[0] == sha) {
        ref = f[1];
        break;
      }
    }
    if (ref == null || ref.isEmpty) {
      tally.errors++;
      log.warn(
        '$label: $sha was judged droppable but is no longer in the stash '
        'list — nothing dropped',
      );
    } else if (await git.ok(['stash', 'drop', ref])) {
      tally.dropped++;
      log.out.writeln(
        stashSubRow('↳ dropped (patch kept at ${p.basename(patch)})'),
      );
    } else {
      tally.errors++;
      log.warn('could not drop $sha ($ref) in $label');
    }
  }

  ToolResult _summary(
    _Log log,
    _Options options,
    String host,
    String exportDir,
    StashTally t,
  ) {
    if (t.total == 0) {
      log.step('no stashes anywhere on $host');
      return const ToolResult.success();
    }
    log.info('  patches exported to: $exportDir');
    log.step(
      '${t.total} stash(es): ${t.upstream} already-upstream, ${t.empty} '
      'empty, ${t.clean} apply cleanly, ${t.conflicts} conflict',
    );
    log.step(
      '${t.disposable} carry nothing (already here, or '
      'trail/generated/whitespace/format only); ${t.held} hold content',
    );
    if (options.drop) {
      log.step('dropped ${t.dropped}; ${t.held} left for a human');
    } else if (t.disposable > 0) {
      log.info(
        '  re-run with --drop-upstream to remove the ${t.disposable} that '
        'carry nothing',
      );
    }
    if (t.held > 0) {
      log.warn(
        '  ${t.held} stash(es) need a judgement this tool must not make for '
        'you',
      );
    }
    if (t.errors > 0) {
      return const ToolResult.failure('a stash could not be dropped');
    }
    return const ToolResult.success();
  }
}
