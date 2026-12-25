/// The AI skills: `buildkit :skill-pull-ai`, `:skill-push-ai` and
/// `:skill-reconcile-ai`, the ports of `tom_pull_ai.sh`, `tom_push_ai.sh`
/// and `tom_reconcile_ai.sh`.
///
/// Each walks every DISTINCT physical AI-state clone of this machine
/// ([AiPaths.eachAiRepo]: the `_ai` with its symlinked mounts once, then
/// the plain AI-state clones), then the repo-based quests of `_ai`
/// ([AiQuestsWalk.walk]). Before any merge the `_ai` merge drivers are
/// registered and probed ([AiMergeDrivers.check]); a failure stops the run.
/// The snapshot skills commit EVERY change of a clone (`git add -A`, AI
/// state is machine-written) as the deliberate wide commit
/// (`TOM_AI_WIDE_COMMIT=1` on that one command).
library;

import 'dart:io';

import '../code/skill_git.dart';
import '../code/skill_log.dart';
import 'ai_merge_drivers.dart';
import 'ai_paths.dart';
import 'ai_quests_walk.dart';
import 'ai_todo_corpus.dart';
import 'ai_support.dart';

/// The open writers of a mount's AI runtime files (`lsof`, filtered), or ''.
typedef AiHotFiles = Future<String> Function(String aiPath);

/// The registration and probe of the `_ai` merge drivers.
typedef AiDriverCheck = Future<bool> Function();

final _hotFile = RegExp(
  r'(live-trail\.md|\.anthropic\.(prompts|answers)\.md|\.entry\.queue\.yaml)$',
);

/// The pull's safety check: `lsof` lines naming a file under
/// `<mount>/quests` or `<mount>/queue/` that is an AI runtime file; '' when
/// `lsof` is not installed.
Future<String> aiLsofHotFiles(String aiPath) async {
  if (aiWhich('lsof') == null) return '';
  try {
    final r = await Process.run('lsof', const []);
    return [
      for (final l in '${r.stdout}'.split('\n'))
        if ((l.contains('$aiPath/quests') || l.contains('$aiPath/queue/')) &&
            _hotFile.hasMatch(l))
          l,
    ].join('\n');
  } on ProcessException {
    return '';
  }
}

/// What the three skills share for one run on [paths]' root.
class AiSkillRun {
  AiSkillRun({
    required this.paths,
    required this.drivers,
    AiTodoCorpus? corpus,
    AiQuestsWalk? quests,
    AiDriverCheck? driverCheck,
    this.hotFiles = aiLsofHotFiles,
    Map<String, String>? environment,
    this.hostname,
    this.now,
  }) : environment = environment ?? Platform.environment,
       corpus = corpus ?? AiTodoCorpus(paths.git, environment: environment),
       quests =
           quests ?? AiQuestsWalk(paths, drivers, hostname: hostname, now: now),
       driverCheck = driverCheck ?? drivers.check;

  final AiPaths paths;
  final AiMergeDrivers drivers;
  final AiTodoCorpus corpus;
  final AiQuestsWalk quests;
  final AiDriverCheck driverCheck;
  final AiHotFiles hotFiles;

  /// The environment read (`TOM_FR_FLEET_RUN`, the sweep interval).
  final Map<String, String> environment;

  /// The snapshot commits' host name (default `hostname -s`).
  final String? hostname;

  /// The snapshot commits' time (default now).
  final DateTime? now;

  SkillGit get git => paths.git;
  SkillLog get log => paths.log;
  bool get dryRun => log.dryRun;

  /// The default branch of [ai]'s origin (`origin/HEAD`), else `main`.
  Future<String> defaultBranch(String ai) async {
    final head = await git.at(ai).out([
      'symbolic-ref',
      '--short',
      'refs/remotes/origin/HEAD',
    ]);
    final b = head.replaceFirst(RegExp('^origin/'), '');
    return b.isEmpty ? 'main' : b;
  }

  /// `git -C <ai> diff --name-only --diff-filter=U | sed 's|^|  |' >&2`.
  Future<void> conflictedPaths(String ai) async {
    final names = await git.at(ai).out([
      'diff',
      '--name-only',
      '--diff-filter=U',
    ]);
    for (final l in names.split('\n')) {
      if (l.isNotEmpty) log.err.writeln('  $l');
    }
  }

  /// `tom_run git -c merge.ff=true -C <ai> merge --no-edit <ref>`.
  Future<bool> merge(String ai, String ref) => log.runProcess('git', [
    ...skillGitMergeDefaults,
    '-C',
    ai,
    'merge',
    '--no-edit',
    ref,
  ], environment: git.environment);

  /// The snapshot commit of a mount.
  Future<bool> snapshot(String ai) =>
      aiSnapshotCommit(git, ai, const [], hostname: hostname, now: now);

  /// The short HEAD of [ai], or `?`.
  Future<String> shortHead(String ai) async {
    final h = await git.at(ai).out(['rev-parse', '--short', 'HEAD']);
    return h.isEmpty ? '?' : h;
  }

  /// `each_ai_clone | head -1` with `.git`: the canonical `_ai`, or null.
  String? canonicalAi() {
    final ai = paths.eachAiClone()?.firstOrNull;
    return ai != null && Directory('$ai/.git').existsSync() ? ai : null;
  }

  /// `tom_ai_is_agent_state` and `tom_enable_todo_schema_hook` of [ai]
  /// (never fatal).
  Future<void> armGuard(String ai) async {
    if (AiPaths.isAgentState(ai)) await corpus.enableTodoSchemaHook(ai);
  }
}

/// `tom_pull_ai`: the remote merged into every AI-state clone; no push.
class SkillPullAi {
  SkillPullAi(this.run);

  final AiSkillRun run;
  SkillLog get log => run.log;

  /// The run: its exit code (0, or 1 a mount failed or the drivers failed).
  Future<int> call() async {
    if (!await run.driverCheck()) {
      log.error('tom_pull_ai: aborting before any merge.');
      return 1;
    }
    var rc = 0;
    var seenAny = false;
    if (!await run.paths.healAiMounts()) rc = 1;
    for (final ai in await run.paths.eachAiRepo()) {
      seenAny = true;
      if (!Directory('$ai/.git').existsSync()) {
        log.info('tom_pull_ai: $ai would be cloned (dry-run) — skipping sync');
        continue;
      }
      if (await pullOne(ai)) {
        await run.armGuard(ai);
        log.stepDone('tom_pull_ai[$ai]', 0, 'at ${await run.shortHead(ai)}');
      } else {
        log.stepDone('tom_pull_ai[$ai]', 1, 'merge/fetch failed');
        rc = 1;
      }
    }
    if (seenAny && await run.quests.walk('pull', 'tom_pull_ai') != 0) rc = 1;
    if (!seenAny) {
      log.info(
        'tom_pull_ai: no tom_agent_state mounts present — skipping (machine '
        'not yet bootstrapped)',
      );
      log.stepDone('tom_pull_ai', 0, 'skipped (no mounts)');
      return 0;
    }
    final canonical = run.canonicalAi();
    if (canonical != null) {
      final interval =
          int.tryParse(run.environment['TOM_TODO_SWEEP_INTERVAL_MIN'] ?? '') ??
          60;
      final code = await run.corpus.check(canonical, run.paths.root, interval);
      log.stepDone(
        'tom_pull_ai[todo-corpus]',
        code,
        'fleet-wide *.todo.yaml sweep (throttled)',
      );
    }
    log.stepDone('tom_pull_ai', rc, 'synced all present mounts');
    return rc;
  }

  /// `pull_one_ai_mount <ai>`: the safety check, fetch, the
  /// `.gitattributes` refresh, merge.
  Future<bool> pullOne(String ai) async {
    final tag = 'tom_pull_ai[$ai]';
    final hot = await run.hotFiles(ai);
    if (hot.isNotEmpty) {
      log.warn('$tag: open writers detected on AI runtime files —');
      for (final l in hot.split('\n')) {
        final f = l.trim().split(RegExp(r'\s+'));
        log.err.writeln('  ${f.last}');
      }
      log.warn(
        '  Drivers should handle the common cases gracefully; continuing.',
      );
    }
    final branch = await run.defaultBranch(ai);
    log.info('$tag: fetch + merge origin/$branch');
    if (!await run.git.tomRun(ai, ['fetch', 'origin', branch])) {
      log.error('$tag: fetch failed');
      return false;
    }
    await run.drivers.refreshMergeAttributes(ai, 'origin/$branch');
    if (!await run.merge(ai, 'origin/$branch')) {
      log.error(
        '$tag: merge produced conflicts — files needing manual resolution:',
      );
      if (!run.dryRun) await run.conflictedPaths(ai);
      log.error('  Resolve manually then: git -C "$ai" commit');
      return false;
    }
    return true;
  }
}

/// `tom_push_ai`: every AI-state clone snapshotted, the remote absorbed,
/// pushed.
class SkillPushAi {
  SkillPushAi(this.run);

  final AiSkillRun run;
  SkillLog get log => run.log;

  /// The run: its exit code.
  Future<int> call() async {
    if (!await run.driverCheck()) {
      log.error('tom_push_ai: aborting before any merge.');
      return 1;
    }
    var rc = 0;
    var seenAny = false;
    for (final l in run.paths.eachAiLink() ?? const <AiMountRow>[]) {
      await run.paths.ensureAiLink(l.path, l.target);
    }
    for (final ai in await run.paths.eachAiRepo()) {
      if (!Directory('$ai/.git').existsSync()) {
        log.info('tom_push_ai: no clone at $ai — skipping (mount not present)');
        continue;
      }
      seenAny = true;
      if (await pushOne(ai)) {
        log.stepDone('tom_push_ai[$ai]', 0, 'pushed');
      } else {
        log.stepDone('tom_push_ai[$ai]', 1, 'failed');
        rc = 1;
      }
    }
    if (seenAny && await run.quests.walk('push', 'tom_push_ai') != 0) rc = 1;
    if (!seenAny) {
      log.info('tom_push_ai: no tom_agent_state mounts present — skipping');
      log.stepDone('tom_push_ai', 0, 'skipped (no mounts)');
      return 0;
    }
    log.stepDone('tom_push_ai', rc, 'pushed all present mounts');
    return rc;
  }

  /// `push_one_ai_mount <ai>`: add, (no-op | snapshot), absorb, push.
  Future<bool> pushOne(String ai) async {
    final tag = 'tom_push_ai[$ai]';
    final branch = await run.defaultBranch(ai);
    final git = run.git;
    if (!await git.tomRun(ai, ['add', '-A'])) {
      log.error('$tag: add failed');
      return false;
    }
    final g = git.at(ai);
    if ((await g.out(['status', '--porcelain'])).isEmpty) {
      if ((await g.out(['rev-list', '@{u}..'])).isEmpty) {
        log.info('$tag: clean + no unpushed commits — no-op');
        return true;
      }
      log.info('$tag: clean working tree, but unpushed commits exist');
    } else if (!await run.snapshot(ai)) {
      log.error('$tag: commit failed');
      return false;
    }
    if (!await git.tomRun(ai, ['fetch', 'origin', branch])) {
      log.error('$tag: fetch failed');
      return false;
    }
    await run.drivers.refreshMergeAttributes(ai, 'origin/$branch');
    if (!await run.merge(ai, 'origin/$branch')) {
      log.error(
        '$tag: merge surfaced conflicts — files needing manual resolution:',
      );
      if (!run.dryRun) await run.conflictedPaths(ai);
      log.error('  Resolve manually then re-run tom_push_ai');
      return false;
    }
    if (!await git.tomRun(ai, ['push', 'origin', branch])) {
      log.error('$tag: push failed');
      return false;
    }
    return true;
  }
}

/// `tom_reconcile_ai`: two sequential passes of snapshot, absorb, push
/// over every AI-state clone, so every mount ends at one HEAD.
class SkillReconcileAi {
  SkillReconcileAi(this.run);

  final AiSkillRun run;
  SkillLog get log => run.log;

  var _rc = 0;
  var _seenAny = false;
  var _hardStop = false;

  /// The run: its exit code (0, or 1 a mount failed or a conflict stopped
  /// it).
  Future<int> call() async {
    if (!await run.driverCheck()) {
      log.error('tom_reconcile_ai: aborting before any merge.');
      return 1;
    }
    for (var pass = 1; pass <= 2; pass++) {
      await _pass(pass);
      if (_hardStop) break;
    }
    if (!_seenAny) {
      log.info(
        'tom_reconcile_ai: no tom_agent_state mounts present — skipping',
      );
      log.stepDone('tom_reconcile_ai', 0, 'skipped (no mounts)');
      return 0;
    }
    await _sweep();
    if (_rc == 0) {
      log.stepDone('tom_reconcile_ai', 0, 'all mounts reconciled (2 passes)');
    } else if (_hardStop) {
      log.stepDone(
        'tom_reconcile_ai',
        1,
        'STOPPED — unresolved conflict needs manual resolution (see above)',
      );
    } else {
      log.stepDone(
        'tom_reconcile_ai',
        1,
        'one or more mounts failed — see above',
      );
    }
    return _rc;
  }

  Future<void> _pass(int pass) async {
    log.info('tom_reconcile_ai: pass $pass/2');
    if (!await run.paths.healAiMounts()) _rc = 1;
    for (final ai in await run.paths.eachAiRepo()) {
      _seenAny = true;
      if (!Directory('$ai/.git').existsSync()) {
        log.info(
          'tom_reconcile_ai: $ai would be cloned (dry-run) — skipping reconcile',
        );
        continue;
      }
      final ret = await reconcileOne(ai, pass);
      if (ret == 0) {
        if (pass == 2) await run.armGuard(ai);
        log.stepDone(
          'tom_reconcile_ai[$ai]',
          0,
          'pass $pass — head=${await run.shortHead(ai)}',
        );
      } else if (ret == 3) {
        log.stepDone(
          'tom_reconcile_ai[$ai]',
          1,
          'pass $pass — CONFLICT (manual resolution required)',
        );
        _rc = 1;
        _hardStop = true;
        break;
      } else {
        log.stepDone('tom_reconcile_ai[$ai]', 1, 'pass $pass — FAILED');
        _rc = 1;
      }
    }
    if (!_hardStop && _seenAny) {
      final r = await run.quests.walk(
        'reconcile',
        'tom_reconcile_ai pass=$pass',
      );
      if (r == 3) {
        _rc = 1;
        _hardStop = true;
      } else if (r != 0) {
        _rc = 1;
      }
    }
  }

  Future<void> _sweep() async {
    if (run.environment['TOM_FR_FLEET_RUN'] == '1') {
      log.info(
        '  todo-corpus sweep: deferred to the fleet orchestrator (once, after '
        'every pass)',
      );
      return;
    }
    if (_hardStop) return;
    final canonical = run.canonicalAi();
    if (canonical == null) return;
    final code = await run.corpus.check(canonical, run.paths.root);
    log.stepDone(
      'tom_reconcile_ai[todo-corpus]',
      code,
      'fleet-wide *.todo.yaml sweep',
    );
  }

  /// `reconcile_one_ai_mount <ai> <pass>`: 0, 1 or 3 (a hard stop).
  Future<int> reconcileOne(String ai, int pass) async {
    final tag = 'tom_reconcile_ai[$ai] pass=$pass';
    final branch = await run.defaultBranch(ai);
    final git = run.git;
    final g = git.at(ai);
    if ((await g.out(['ls-files', '--unmerged'])).isNotEmpty) {
      log.error(
        '$tag: unmerged paths present — refusing to auto-commit a conflicted tree:',
      );
      await run.conflictedPaths(ai);
      log.error('  Resolve the conflict, commit, then re-run tom_reconcile_ai');
      return 3;
    }
    if (!await git.tomRun(ai, ['add', '-A'])) {
      log.error('$tag: add failed');
      return 1;
    }
    if ((await g.out(['diff', '--cached', '--name-only'])).isNotEmpty) {
      if (!await run.snapshot(ai)) {
        log.error('$tag: commit failed');
        return 1;
      }
    } else if ((await g.out(['rev-list', '@{u}..'])).isEmpty) {
      log.info('$tag: working tree clean — checking remote');
    } else {
      log.info('$tag: clean working tree, unpushed commits exist');
    }
    if (!await git.tomRun(ai, ['fetch', 'origin', branch])) {
      log.error('$tag: fetch failed');
      return 1;
    }
    final merged = await _absorb(ai, tag, branch);
    if (merged != 0) return merged;
    if ((await g.out(['rev-list', '@{u}..'])).isEmpty) {
      log.info('$tag: nothing to push');
      return 0;
    }
    if (!await git.tomRun(ai, ['push', 'origin', branch])) {
      log.error('$tag: push failed');
      return 1;
    }
    return 0;
  }

  Future<int> _absorb(String ai, String tag, String branch) async {
    final g = run.git.at(ai);
    final local = await g.out(['rev-parse', 'HEAD']);
    final remote = await g.out(['rev-parse', 'origin/$branch']);
    if (remote.isEmpty || remote == local) {
      log.info('$tag: already up-to-date with origin/$branch');
      return 0;
    }
    await run.drivers.refreshMergeAttributes(ai, 'origin/$branch');
    if (await run.merge(ai, 'origin/$branch')) return 0;
    log.error('$tag: merge surfaced conflicts — manual resolution required:');
    if (!run.dryRun) await run.conflictedPaths(ai);
    await aiRunQuiet(run.git, ai, ['merge', '--abort']);
    log.error(
      '  Merge aborted (tree restored). Resolve upstream, then re-run tom_reconcile_ai',
    );
    return 3;
  }
}
