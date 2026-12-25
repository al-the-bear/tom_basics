/// The repo-based quests of `_ai` in the AI skills: the port of
/// `.claude/skills/_lib/ai_quests_lib.sh` (al_the_bear 02_aifmt-1,
/// ai_format_migration.md QM-9).
///
/// * `repo` — `_ai/quests/<id>/` is a clone of its own repository, on
///   `branch`: fetch, merge `origin/<branch>`, push.
/// * `multi` — `_ai/quests/<id>/` is a worktree of the bare clone
///   `_ai/.quest-repos/<repo>.git`, branch `quest/<id>`: ONE fetch per bare
///   clone, then a merge in each worktree, push.
///
/// Both are ignored in `_ai`, so the `_ai` walk does not see them; these
/// walk the ones THIS host has. The merges run through the `_ai` merge
/// drivers. A snapshot commits every change in the checkout, as the `_ai`
/// snapshot does: quest state is machine-written.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../code/skill_git.dart';
import '../code/skill_log.dart';
import 'ai_merge_drivers.dart';
import 'ai_paths.dart';
import 'ai_quests.dart';
import 'ai_support.dart';

/// `TOM_AIQ_FETCH_REFSPEC`: a bare quest clone fetches into
/// remote-tracking refs, never touching the `quest/<id>` branches its
/// worktrees have checked out.
const aiQuestFetchRefspec = '+refs/heads/*:refs/remotes/origin/*';

/// Which quests [AiQuestsWalk.eachAiQuest] lists.
enum AiQuestWhich { present, missing, all }

/// One row of `each_ai_quest`: the registry row with `bare` and `path`
/// absolute (`bare` `-` for a repo quest).
typedef AiQuestCheckout = AiQuest;

/// The tab-separated line `each_ai_quest` prints for [q].
String aiQuestCheckoutLine(AiQuestCheckout q) =>
    [q.id, q.type, q.branch, q.url, q.bare, q.path].join('\t');

/// The repo-based quests of the `_ai` of [paths], walked by the AI skills.
class AiQuestsWalk {
  AiQuestsWalk(this.paths, this.drivers, {String? hostname, DateTime? now})
    : _hostname = hostname,
      _now = now;

  final AiPaths paths;

  /// The `_ai` merge drivers (the `.gitattributes` refresh before a merge).
  final AiMergeDrivers drivers;

  final String? _hostname;
  final DateTime? _now;

  SkillGit get git => paths.git;
  SkillLog get log => paths.log;

  /// `each_ai_quest [--missing|--all] [--workspace W]`: the repo-based
  /// quests present here (default), missing here, or all; null when the
  /// registry cannot be read (ai_quests.py failed).
  List<AiQuestCheckout>? eachAiQuest({
    AiQuestWhich which = AiQuestWhich.present,
    String? workspace,
  }) {
    final ai = paths.eachAiClone()?.firstOrNull;
    if (ai == null || ai.isEmpty || !aiExists(p.join(ai, '.git'))) {
      return const [];
    }
    final (:quests, :problems) = aiQuestRegistry(ai);
    for (final pr in problems) {
      log.err.writeln('ai_quests: $pr');
    }
    final Set<String>? want;
    try {
      want = aiQuestPicked(ai, workspace);
    } on AiQuestsUnreadable catch (e) {
      log.err.writeln('ai_quests: $e');
      return null;
    }
    final out = <AiQuestCheckout>[];
    for (final q in quests) {
      if (want != null && !want.contains(q.id)) continue;
      final abs = '$ai/${q.path}';
      final present = aiExists(p.join(abs, '.git'));
      if (which == AiQuestWhich.present && !present) continue;
      if (which == AiQuestWhich.missing && present) continue;
      out.add((
        id: q.id,
        type: q.type,
        branch: q.branch,
        url: q.url,
        bare: q.bare == '-' ? '-' : '$ai/${q.bare}',
        path: abs,
      ));
    }
    return out;
  }

  Future<bool> _gitDir(String bare, List<String> args) => log.runProcess(
    'git',
    ['--git-dir=$bare', ...args],
    environment: git.environment,
  );

  /// `_tom_aiq_ensure_bare <bare> <url>`: the bare clone of a multi-quest
  /// repository, with the remote-tracking refspec, fetched.
  Future<bool> ensureBare(String bare, String url) async {
    if (!Directory(bare).existsSync()) {
      try {
        Directory(p.dirname(bare)).createSync(recursive: true);
      } on FileSystemException {
        return false;
      }
      if (!await log.runProcess('git', [
        'clone',
        '-q',
        '--bare',
        url,
        bare,
      ], environment: git.environment)) {
        return false;
      }
    }
    final fetch = await git.at(paths.root).out([
      '--git-dir=$bare',
      'config',
      '--get',
      'remote.origin.fetch',
    ]);
    if (fetch != aiQuestFetchRefspec &&
        !await _gitDir(bare, [
          'config',
          'remote.origin.fetch',
          aiQuestFetchRefspec,
        ])) {
      return false;
    }
    return _gitDir(bare, ['fetch', '-q', '--prune', 'origin']);
  }

  /// `tom_ai_quest_add <row>`: a missing quest set up as the QUEST
  /// MANAGEMENT panel does — cloned (repo), or a worktree of the bare clone
  /// (multi; a local `quest/<id>` it still has is checked out as it is,
  /// never reset); the checkout's `core.hooksPath` is `_ai/.githooks`.
  Future<bool> questAdd(AiQuestCheckout q) async {
    if (aiExists(q.path) && aiHasContent(q.path)) {
      log.error(
        'quest ${q.id}: ${q.path} exists and is no checkout - not touched '
        '(QUEST MANAGEMENT names it)',
      );
      return false;
    }
    switch (q.type) {
      case 'repo':
        if (!await log.runProcess('git', [
          'clone',
          '-q',
          '-b',
          q.branch,
          q.url,
          q.path,
        ], environment: git.environment)) {
          log.error('quest ${q.id}: clone of ${q.url} failed');
          return false;
        }
      case 'multi':
        if (!await _addWorktree(q)) return false;
      default:
        log.error('quest ${q.id}: unknown type ${q.type}');
        return false;
    }
    final at = q.path.lastIndexOf('/quests/');
    final ai = at < 0 ? q.path : q.path.substring(0, at);
    await git.tomRun(q.path, ['config', 'core.hooksPath', '$ai/.githooks']);
    log.info('quest ${q.id}: set up at ${q.path} (${q.type}, ${q.branch})');
    return true;
  }

  Future<bool> _addWorktree(AiQuestCheckout q) async {
    final (:id, :branch, :bare, :url, :path, type: _) = q;
    if (!await ensureBare(bare, url)) {
      log.error('quest $id: bare clone $bare of $url failed');
      return false;
    }
    final g = git.at(paths.root);
    Future<bool> has(String ref) =>
        g.ok(['--git-dir=$bare', 'rev-parse', '-q', '--verify', ref]);
    if (!await has('refs/remotes/origin/$branch')) {
      log.error('quest $id: $url has no branch $branch');
      return false;
    }
    final added = await has('refs/heads/$branch')
        ? await _gitDir(bare, ['worktree', 'add', '-q', path, branch])
        : await _gitDir(bare, [
            'worktree',
            'add',
            '-q',
            '-b',
            branch,
            path,
            'origin/$branch',
          ]);
    if (!added) {
      log.error('quest $id: worktree of $branch failed');
      return false;
    }
    await git.tomRun(path, [
      'branch',
      '-q',
      '--set-upstream-to=origin/$branch',
      branch,
    ]);
    return true;
  }

  Future<void> _conflictedPaths(String path) async {
    final names = await git.at(path).out([
      'diff',
      '--name-only',
      '--diff-filter=U',
    ]);
    for (final l in names.split('\n')) {
      if (l.isNotEmpty) log.err.writeln('  $l');
    }
  }

  /// `_tom_aiq_sync_one <mode> <tag> <row>`: 0, 1 or 3 (a conflict: hard
  /// stop). The fetch was done by [walk].
  Future<int> syncOne(String mode, String tag, AiQuestCheckout q) async {
    final t = '$tag[quest ${q.id}]';
    final g = git.at(q.path);
    if ((await g.out(['ls-files', '--unmerged'])).isNotEmpty) {
      log.error(
        '$t: unmerged paths - resolve the conflict and commit, then re-run',
      );
      await _conflictedPaths(q.path);
      return 3;
    }
    final cur = await g.out(['symbolic-ref', '-q', '--short', 'HEAD']);
    if (cur != q.branch) {
      log.error(
        "$t: on '${cur.isEmpty ? 'detached' : cur}', not ${q.branch} - not "
        'synced (QUEST MANAGEMENT switches it)',
      );
      return 1;
    }
    if (mode != 'pull' && !await _snapshot(t, q.path)) return 1;
    final merged = await _merge(mode, t, q);
    if (merged != 0) return merged;
    if (mode == 'pull') return 0;
    final ahead = await g.run([
      'rev-list',
      '--count',
      'origin/${q.branch}..HEAD',
    ]);
    final count = ahead.exitCode == 0 ? '${ahead.stdout}'.trim() : 'new';
    if (count != '0' &&
        !await git.tomRun(q.path, [
          'push',
          '-q',
          'origin',
          'HEAD:refs/heads/${q.branch}',
        ])) {
      log.error('$t: push failed');
      return 1;
    }
    return 0;
  }

  /// `add -A` and, when anything is staged, the snapshot commit.
  Future<bool> _snapshot(String t, String path) async {
    if (!await git.tomRun(path, ['add', '-A'])) {
      log.error('$t: add failed');
      return false;
    }
    final staged = await git.at(path).out(['diff', '--cached', '--name-only']);
    if (staged.isEmpty) return true;
    if (!await aiSnapshotCommit(
      git,
      path,
      ['-q'],
      hostname: _hostname,
      now: _now,
    )) {
      log.error('$t: commit failed');
      return false;
    }
    return true;
  }

  Future<int> _merge(String mode, String t, AiQuestCheckout q) async {
    final g = git.at(q.path);
    final ref = 'origin/${q.branch}';
    if (!await g.hasRef('refs/remotes/$ref')) {
      if (mode == 'pull') {
        log.warn('$t: origin has no ${q.branch} yet - nothing to merge');
      }
      return 0;
    }
    if (await g.out(['rev-parse', 'HEAD']) == await g.out(['rev-parse', ref])) {
      return 0;
    }
    await drivers.refreshMergeAttributes(q.path, ref);
    if (await log.runProcess('git', [
      ...skillGitMergeDefaults,
      '-C',
      q.path,
      'merge',
      '-q',
      '--no-edit',
      ref,
    ], environment: git.environment)) {
      return 0;
    }
    log.error('$t: merge of $ref surfaced conflicts:');
    await _conflictedPaths(q.path);
    if (mode == 'reconcile') {
      await aiRunQuiet(git, q.path, ['merge', '--abort']);
      log.error('  merge aborted (tree restored) - resolve it, then re-run');
    } else {
      log.error('  resolve them, then: git -C "${q.path}" commit');
    }
    return 3;
  }

  /// `tom_ai_quests_walk <pull|push|reconcile> <tag>`: one fetch per bare
  /// clone and per single-quest clone, then per quest [syncOne]; 0, 1 (a
  /// quest failed) or 3 (a conflict: hard stop).
  Future<int> walk(String mode, String tag) async {
    final rows = eachAiQuest();
    if (rows == null) {
      log.error(
        '$tag: the repo-based quests (_ai/quest_repos/) could not be read',
      );
      return 1;
    }
    if (rows.isEmpty) return 0;
    var rc = 0;
    final seen = <String>{};
    for (final q in rows) {
      if (q.type == 'multi') {
        if (!seen.add(q.bare)) continue;
        if (!await ensureBare(q.bare, q.url)) {
          log.error('$tag: fetch of ${q.bare} failed');
          rc = 1;
        }
      } else if (!await git.tomRun(q.path, ['fetch', '-q', 'origin'])) {
        log.error('$tag[quest ${q.id}]: fetch failed');
        rc = 1;
      }
    }
    for (final q in rows) {
      final r = await syncOne(mode, tag, q);
      if (r == 0) {
        final head = await git.at(q.path).out(['rev-parse', '--short', 'HEAD']);
        log.stepDone(
          '$tag[quest ${q.id}]',
          0,
          '${q.type}, ${q.branch} at $head',
        );
      } else {
        log.stepDone('$tag[quest ${q.id}]', 1, '${q.type}, ${q.branch}');
        if (r == 3) return 3;
        rc = 1;
      }
    }
    return rc;
  }
}

/// `tom_run env TOM_AI_WIDE_COMMIT=1 git -C repo commit [extra] -m
/// "chore: snapshot ai state on HOST at ISO"`: the deliberate wide commit,
/// the permission given to this one command only.
Future<bool> aiSnapshotCommit(
  SkillGit git,
  String repo,
  List<String> extra, {
  String? hostname,
  DateTime? now,
}) {
  final msg =
      'chore: snapshot ai state on ${hostname ?? aiShortHostname()} at '
      '${skillIsoDate(now)}';
  final args = ['-C', repo, 'commit', ...extra, '-m', msg];
  return git.log.run(
    ['env', 'TOM_AI_WIDE_COMMIT=1', 'git', ...args],
    () async =>
        await git.log.passThrough(
          'git',
          args,
          environment: {
            ...(git.environment ?? Platform.environment),
            'TOM_AI_WIDE_COMMIT': '1',
          },
        ) ==
        0,
  );
}

/// `tom_run git -C <repo> <args> 2>/dev/null || true`: logged like any
/// run, git's stderr dropped.
Future<void> aiRunQuiet(SkillGit git, String repo, List<String> args) =>
    git.log.run(['git', '-C', repo, ...args], () async {
      try {
        final r = await Process.run('git', [
          '-C',
          repo,
          ...args,
        ], environment: git.environment);
        final o = '${r.stdout}';
        if (o.isNotEmpty) git.log.out.write(o.endsWith('\n') ? o : '$o\n');
      } on ProcessException {
        // `|| true`
      }
      return true;
    });
