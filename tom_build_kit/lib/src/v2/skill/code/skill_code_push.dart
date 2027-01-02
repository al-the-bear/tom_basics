/// `buildkit :skill-push-code` and `buildkit :skill-local-push`: the ports
/// of `.claude/skills/tom_push_code/tom_push_code.sh` and
/// `.claude/skills/tom_local_push/tom_local_push.sh`.
///
/// Both walk the code and fork entries of this host (deepest first) and the
/// root, after the application-lock safety net.
///
/// * `tom_push_code` publishes hand-committed work: it names every
///   repository with uncommitted work (never stages it), refuses the run on
///   an uncommitted secret-like path, and pushes every repository with
///   unpushed commits (a detached clone put back on its branch first).
///   Exit 0 everything pushed and nothing uncommitted, 1 a push failed or
///   uncommitted work was named, 2 a usage error or a refusal.
/// * `tom_local_push` pushes this machine's committed work: a detached clone
///   is re-attached, a clone on another branch than repos.yaml's left and
///   named; uncommitted work stops the run for a decision (`--dirty=ask`),
///   is held (`hold`) or committed by path (`commit-all`). Exit 0, 1 a
///   re-attach, commit or push failed, 2 usage or a refusal, 3 a decision
///   is needed.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../skill_common.dart';
import 'skill_git.dart';
import 'skill_log.dart';
import 'skill_repo_steps.dart';

/// The dirty-work preflight a lone run takes before it pushes
/// (`tom_dw_local_preflight <skill> <mode>` of `dirty_scan_lib.sh`, ported
/// by the area `dirty`): 0 nothing to decide, 3 a decision document was
/// written (the skill exits 3), anything else the scan could not be taken.
typedef SkillDirtyPreflight = Future<int> Function(String skill, String mode);

/// The default [SkillDirtyPreflight] until the area `dirty` hands its own:
/// nothing to decide.
Future<int> skillNoDirtyPreflight(String skill, String mode) async => 0;

/// One repository the push skills walk.
typedef SkillPushTarget = ({
  String abs,
  String rel,
  String kind,
  String branch,
});

/// The targets of both skills: the cloned code and fork entries (deepest
/// first, workspaces with them), then the root. [cloned] keeps only the
/// cloned ones (tom_push_code); tom_local_push skips a missing one itself.
List<SkillPushTarget> skillPushTargets(
  SkillRepoSteps steps, {
  bool cloned = true,
}) => [
  for (final r in steps.eachRepo(kinds: const ['code', 'fork']))
    if (!cloned || r.cloned)
      (abs: r.abs, rel: r.rel, kind: r.kind, branch: r.branch ?? 'main'),
  (abs: steps.root, rel: '.', kind: 'code', branch: steps.rootBranch()),
];

/// Back on its branch: the root by [SkillGit.ensureOnBranch], an entry by
/// [SkillRepoSteps.ensureOnManifestBranch], as `tom_run` (logged, skipped
/// under the dry run).
Future<bool> _reattach(SkillRepoSteps steps, SkillPushTarget t) => t.rel == '.'
    ? steps.log.run([
        'tom_ensure_on_branch',
        t.abs,
        t.branch,
      ], () => steps.git.ensureOnBranch(t.abs, t.branch))
    : steps.log.run([
        'tom_ensure_on_manifest_branch',
        t.abs,
      ], () => steps.ensureOnManifestBranch(t.abs));

/// The name of `tom_push_code` in its messages.
const skillPushCodeName = 'tom_push_code';

/// One `tom_push_code` run.
class SkillPushCode {
  SkillPushCode(this.steps);

  final SkillRepoSteps steps;
  SkillLog get log => steps.log;
  SkillGit get git => steps.git;

  static const _skill = skillPushCodeName;

  /// The run after the guard: its exit code.
  Future<int> run() async {
    steps.logWorkspaces(_skill);
    await steps.commitResolvingLocks(_skill);
    List<SkillPushTarget> targets;
    try {
      targets = skillPushTargets(steps);
    } on SkillReposUnreadable {
      targets = [
        (abs: steps.root, rel: '.', kind: 'code', branch: steps.rootBranch()),
      ];
    }
    log.info('$_skill: ${targets.length} repositories');
    final dirty = <String>[];
    final unpushed = <SkillPushTarget>[];
    var secrets = false;
    for (final t in targets) {
      final (isDirty, isAhead, clean) = await _survey(t);
      if (isDirty) dirty.add(t.rel);
      if (isAhead) unpushed.add(t);
      if (!clean) secrets = true;
    }
    if (secrets) {
      log.error(
        '$_skill: refusing to continue - secret-pattern files are uncommitted. '
        'Remove or .gitignore them and re-run.',
      );
      log.stepDone(_skill, 2, 'secret guard');
      return 2;
    }
    var overall = 0;
    if (dirty.isNotEmpty) {
      log.warn(
        '$_skill: ${dirty.length} repositor(y/ies) have uncommitted changes. '
        'This skill never stages:',
      );
      log.warn(
        '  review each, commit what belongs together (git commit --only -- <paths>), then run it again',
      );
      log.warn(
        '  (tom_dirty_work --fleet: one decision document for every uncommitted group).',
      );
      for (final d in dirty) {
        log.echo('  - $d');
      }
      overall = 1;
    }
    var pushed = 0;
    for (final t in unpushed) {
      final r = await _push(t);
      if (r) {
        pushed++;
      } else {
        overall = 1;
      }
    }
    steps.lockCommitsReport(_skill);
    if (overall == 0) {
      log.stepDone(_skill, 0, '$pushed repositor(y/ies) pushed');
    } else {
      log.stepDone(_skill, 1, 'see above');
    }
    return overall;
  }

  /// Steps 1 and 2 for one repository: `(dirty, ahead, no secret)`.
  Future<(bool, bool, bool)> _survey(SkillPushTarget t) async {
    final g = git.at(t.abs);
    final content = await skillContentPorcelain(g, untracked: 'normal');
    await g.run([
      'fetch',
      '-q',
      'origin',
      '+refs/heads/${t.branch}:refs/remotes/origin/${t.branch}',
    ]);
    var ahead = <String>[];
    if (await g.hasRef('refs/remotes/origin/${t.branch}')) {
      final out = await g.out([
        'log',
        '--oneline',
        'refs/remotes/origin/${t.branch}..HEAD',
      ]);
      ahead = [
        for (final l in out.split('\n'))
          if (l.isNotEmpty) l,
      ];
    }
    if (content.isEmpty && ahead.isEmpty) return (false, false, true);
    log.echo('=== ${t.rel}');
    var clean = true;
    if (content.isNotEmpty) {
      for (final l in content) {
        log.echo('  $l');
      }
      clean = skillSecretScanPorcelain(content, t.rel, log);
    }
    if (ahead.isNotEmpty) {
      log.echo('  unpushed:');
      for (final l in ahead) {
        log.echo('    $l');
      }
    }
    return (content.isNotEmpty, ahead.isNotEmpty, clean);
  }

  Future<bool> _push(SkillPushTarget t) async {
    if (!await git.at(t.abs).ok(['symbolic-ref', '-q', 'HEAD'])) {
      log.info("  ${t.rel}: detached - back on '${t.branch}' first");
      if (!await _reattach(steps, t)) {
        log.error(
          "  ${t.rel}: could not be put back on '${t.branch}' - not pushed",
        );
        return false;
      }
    }
    log.info('  push: ${t.rel}');
    return git.pushCheckedOutBranch(t.abs, t.rel);
  }
}

/// The name of `tom_local_push` in its messages.
const skillLocalPushName = 'tom_local_push';

/// The `--dirty=` modes of `tom_local_push`.
const skillLocalPushDirtyModes = ['ask', 'hold', 'usual', 'commit-all'];

/// One `tom_local_push` run.
class SkillLocalPush {
  SkillLocalPush(
    this.steps, {
    this.dirty = 'ask',
    this.message,
    this.preflight = skillNoDirtyPreflight,
    DateTime? now,
  }) : now = now ?? DateTime.now();

  final SkillRepoSteps steps;

  /// `--dirty=`: ask, hold or commit-all.
  final String dirty;

  /// The commit message of `--dirty=commit-all`; default
  /// `chore: local push - commit local work in <repo> on <host> at <iso>`.
  final String? message;

  /// The dirty-work preflight of `--dirty=ask`.
  final SkillDirtyPreflight preflight;
  final DateTime now;

  final held = <String>[];
  final left = <String>[];

  SkillLog get log => steps.log;
  SkillGit get git => steps.git;

  static const _skill = skillLocalPushName;

  /// The run after the guard: its exit code.
  Future<int> run() async {
    await steps.commitResolvingLocks(_skill);
    if (dirty == 'ask' || dirty == 'usual') {
      final pf = await preflight(_skill, dirty);
      if (pf == 3) {
        log.stepDone(
          _skill,
          3,
          'decision needed on uncommitted work - nothing committed or pushed',
        );
        return 3;
      }
      if (pf != 0) {
        log.stepDone(
          _skill,
          1,
          'no scan for uncommitted work - nothing committed or pushed',
        );
        return 1;
      }
    }
    log.info("$_skill: pushing this host's committed work, per repository");
    steps.logWorkspaces(_skill);
    var overall = 0;
    List<SkillPushTarget> targets;
    try {
      targets = skillPushTargets(steps, cloned: false);
    } on SkillReposUnreadable {
      targets = [
        (abs: steps.root, rel: '.', kind: 'code', branch: steps.rootBranch()),
      ];
    }
    for (final t in targets) {
      if (!await pushRepo(t)) overall = 1;
    }
    for (final h in held) {
      log.warn('  HELD  $h');
    }
    for (final l in left) {
      log.warn('  LEFT  $l');
    }
    if (held.isNotEmpty) {
      log.warn(
        '  Decide what happens to the held work: tom_dirty_work --fleet, or '
        '--dirty=commit-all if it is all yours.',
      );
    }
    steps.lockCommitsReport(_skill);
    if (overall == 0) {
      log.stepDone(_skill, 0);
    } else {
      log.stepDone(_skill, 1, 'see above');
    }
    return overall;
  }

  /// `local_push_repo <abs> <rel> <branch>`: `true` pushed or nothing to
  /// do, `false` failed.
  Future<bool> pushRepo(SkillPushTarget t) async {
    if (!_isClone(t.abs)) return true;
    final g = git.at(t.abs);
    final sym = await g.run(['symbolic-ref', '-q', '--short', 'HEAD']);
    final cur = sym.exitCode == 0 ? '${sym.stdout}'.trim() : '';
    if (cur.isNotEmpty && cur != t.branch) {
      left.add("${t.rel}: on branch '$cur', repos.yaml says '${t.branch}'");
      log.warn(
        "  ${t.rel}: on branch '$cur' (repos.yaml: '${t.branch}') - left there, not pushed",
      );
      return true;
    }
    if (cur.isEmpty) {
      log.info("  (${t.rel}) detached - back on '${t.branch}'");
      if (!await _reattach(steps, t)) {
        log.error("  ${t.rel}: could not be put back on '${t.branch}'");
        return false;
      }
    }
    var ok = true;
    final content = await skillContentPorcelain(g);
    if (content.isNotEmpty) {
      final n = content.length;
      if (dirty == 'commit-all') {
        if (!skillSecretScanPorcelain(content, t.rel, log)) {
          log.error('  ${t.rel}: secret-pattern files - not committed');
          return false;
        }
        log.info('  (${t.rel}) committing $n path(s) (--dirty=commit-all)');
        final msg =
            message ??
            'chore: local push - commit local work in ${t.rel} on '
                '${steps.host} at ${skillIsoDate(now)}';
        if (!await git.commitPaths(t.abs, msg, content)) {
          log.error('  ${t.rel}: commit failed');
          ok = false;
        }
      } else {
        held.add('${t.rel}: $n path(s)');
        log.warn(
          '  (${t.rel}) holding $n uncommitted path(s) - not committed (--dirty=$dirty)',
        );
      }
    }
    if (!await git.pushCheckedOutBranch(t.abs, t.rel)) ok = false;
    return ok;
  }

  static bool _isClone(String abs) =>
      FileSystemEntity.typeSync(p.join(abs, '.git')) !=
      FileSystemEntityType.notFound;
}
