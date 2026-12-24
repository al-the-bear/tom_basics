/// `buildkit :skill-pull-code`: the port of
/// `.claude/skills/tom_pull_code/tom_pull_code.sh` — take in the code
/// others published and put the upstreams at their pin, per repository of
/// repos.yaml, each on its own.
///
/// 0. The root first (it holds repos.yaml), pulled like a code repository.
/// 1. Present or clone, top-down: a missing entry cloned, a moved one moved.
/// 2. Per code and fork entry (deepest first): origin re-pointed to the
///    entry's url (never in a test tree), a replaced origin history named
///    and left, the clone put back on its manifest branch, then
///    `merge --ff-only`; a diverged branch merged only when nothing tracked
///    is uncommitted (a fork never), a conflict aborted for that repository.
/// 3. Per upstream: checked out at its pin.
/// 4. What a pulled repos.yaml added, walked round by round.
///
/// Exit 0 every repository pulled, 1 a repository failed or was left, 2 a
/// usage error or a refusal.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../skill_repos.dart';
import 'skill_git.dart';
import 'skill_log.dart';
import 'skill_repo_steps.dart';

/// The skill's name in its messages.
const skillPullCodeName = 'tom_pull_code';

/// One `tom_pull_code` run on a root whose steps are [steps].
class SkillPullCode {
  SkillPullCode(this.steps, {this.registerDrivers = true});

  final SkillRepoSteps steps;

  /// Whether a missing merge driver is registered first (the script does).
  final bool registerDrivers;

  final changed = <String>[];
  final left = <String>[];
  final failed = <String>[];

  SkillLog get log => steps.log;
  SkillGit get git => steps.git;
  String get root => steps.root;
  bool get dryRun => log.dryRun;
  late final bool _inTestTree = skillIsTestTree(root);

  static const _skill = skillPullCodeName;

  void _changed(String rel, String what) {
    changed.add('$rel: $what');
    log.info('  $rel: $what');
  }

  void _left(String rel, String why) {
    left.add('$rel: $why');
    log.warn('  $rel: left - $why');
  }

  void _failed(String rel, String why) {
    failed.add('$rel: $why');
    log.error('  $rel: $why');
  }

  /// The run after the guard: its exit code.
  Future<int> run() async {
    if (registerDrivers) await _drivers();
    log.step('$_skill: the root (it holds repos.yaml)');
    await pullRepo(root, '.', 'code', steps.rootBranch(), steps.rootUrl());
    final List<SkillRepoRow> rows;
    try {
      rows = steps.eachRepo(kinds: const ['code', 'fork', 'upstream']);
    } on SkillReposUnreadable {
      log.error('$_skill: repos.yaml cannot be read');
      return 2;
    }
    steps.logWorkspaces(_skill);
    await walkEntries(rows);
    await _rereads(rows);
    return _report();
  }

  Future<void> _drivers() async {
    if (await steps.mergeDriversRegistered()) return;
    if (dryRun) {
      log.info('DRY-RUN: tom_register_generated_merge_driver');
    } else if (!await steps.registerGeneratedMergeDriver()) {
      log.warn(
        '$_skill: the generated-file merge drivers could not be registered - '
        'a merge may surface generated-file conflicts',
      );
    }
  }

  /// Step 4: the entries a pulled repos.yaml added, until nothing new.
  Future<void> _rereads(List<SkillRepoRow> rows) async {
    var seen = {for (final r in rows) r.rel};
    for (var round = 1; round <= 5; round++) {
      final List<SkillRepoRow> now;
      try {
        now = steps.eachRepo(kinds: const ['code', 'fork', 'upstream']);
      } on SkillReposUnreadable {
        break;
      }
      final fresh = [
        for (final r in now)
          if (!seen.contains(r.rel)) r,
      ];
      if (fresh.isEmpty) break;
      log.step('$_skill: entries a pulled repos.yaml added (round $round)');
      await walkEntries(fresh);
      seen = {for (final r in now) r.rel};
    }
  }

  int _report() {
    final unknown = steps.unknownNestedRepos();
    if (unknown.isNotEmpty) {
      log.warn(
        '$_skill: repositories under the root that are no entry of repos.yaml (not touched):',
      );
      for (final u in unknown) {
        if (u.isNotEmpty) log.warn('    $u');
      }
    }
    log.step(
      '$_skill: ${changed.length} changed, ${left.length} left, '
      '${failed.length} failed',
    );
    for (final x in left) {
      log.warn('  LEFT   $x');
    }
    for (final x in failed) {
      log.error('  FAILED $x');
    }
    if (failed.isNotEmpty || left.isNotEmpty) {
      log.stepDone(_skill, 1, 'see the repositories above');
      return 1;
    }
    log.stepDone(_skill, 0, 'pulled');
    return 0;
  }

  /// `walk_entries <rows>`: steps 1 to 3 for [rows].
  Future<void> walkEntries(List<SkillRepoRow> rows) async {
    log.step(
      '$_skill: entries present (clone a missing one, move a moved one)',
    );
    for (final r in rows.reversed) {
      if (r.cloned) continue;
      if (await steps.repoPresentOrClone(r.rel)) {
        if (r.cloned || dryRun) {
          _changed(r.rel, 'now present (cloned or moved)');
        }
      } else {
        _failed(r.rel, 'could not be cloned or moved');
      }
    }
    log.step('$_skill: code and fork repositories');
    for (final r in rows) {
      if (r.kind == 'upstream') continue;
      await pullRepo(r.abs, r.rel, r.kind, r.branch ?? 'main', r.url);
    }
    log.step('$_skill: upstreams at their pin');
    for (final r in rows) {
      if (r.kind == 'upstream' && r.cloned) await _toPin(r);
    }
  }

  Future<void> _toPin(SkillRepoRow r) async {
    final pin = r.pin ?? '';
    final g = git.at(r.abs);
    if (await g.out(['rev-parse', 'HEAD']) == pin) return;
    final short = pin.length > 12 ? pin.substring(0, 12) : pin;
    if (!await g.ok(['cat-file', '-e', '$pin^{commit}']) &&
        !await git.tomRun(r.abs, ['fetch', '-q', '--tags', 'origin'])) {
      _failed(r.rel, 'fetch failed - pin $pin not available');
      return;
    }
    if (await git.tomRun(r.abs, ['checkout', '-q', '--detach', pin])) {
      _changed(r.rel, 'checked out at its pin $short');
    } else {
      _failed(r.rel, 'could not check out its pin $short');
    }
  }

  /// `pull_repo <abs> <rel> <kind> <branch> <url>`: one code or fork
  /// repository, or the root (`.`).
  Future<void> pullRepo(
    String abs,
    String rel,
    String kind,
    String branch,
    String url,
  ) async {
    if (FileSystemEntity.typeSync(p.join(abs, '.git')) ==
        FileSystemEntityType.notFound) {
      if (!dryRun) _failed(rel, 'not cloned');
      return;
    }
    if (!await _origin(abs, rel, url)) return;
    final g = git.at(abs);
    if (!await g.ok([
      'fetch',
      '-q',
      'origin',
      '+refs/heads/$branch:refs/remotes/origin/$branch',
    ])) {
      _failed(rel, 'fetch of origin/$branch failed');
      return;
    }
    if (await g.ok(['rev-parse', '--verify', '--quiet', 'HEAD']) &&
        !await g.ok(['merge-base', 'HEAD', 'origin/$branch'])) {
      _failed(
        rel,
        "origin's history was replaced - this clone holds the old one; not "
        'pulled. Re-clone it: move the folder away, then run $_skill again',
      );
      return;
    }
    final onBranch = rel == '.'
        ? await git.ensureOnBranch(abs, branch)
        : await steps.ensureOnManifestBranch(abs);
    if (!onBranch) {
      _failed(rel, "could not be put back on its branch '$branch'");
      return;
    }
    await _merge(abs, rel, kind, branch);
  }

  /// The origin as repos.yaml says (never re-pointed in a test tree);
  /// `false` when re-pointing failed.
  Future<bool> _origin(String abs, String rel, String url) async {
    final stored = await git.at(abs).originUrl();
    if (url.isEmpty || skillSameUrl(stored, url)) return true;
    if (_inTestTree) {
      log.info(
        "  $rel: origin $stored differs from repos.yaml ($url) - a test tree's origin, left as it is",
      );
      return true;
    }
    if (await git.tomRun(abs, ['remote', 'set-url', 'origin', url])) {
      _changed(rel, 'origin re-pointed: $stored -> $url');
      return true;
    }
    _failed(rel, 'origin could not be re-pointed to $url');
    return false;
  }

  Future<void> _merge(
    String abs,
    String rel,
    String kind,
    String branch,
  ) async {
    final g = git.at(abs);
    final remote = 'origin/$branch';
    final behind =
        int.tryParse(await g.out(['rev-list', '--count', 'HEAD..$remote'])) ??
        0;
    final ahead =
        int.tryParse(await g.out(['rev-list', '--count', '$remote..HEAD'])) ??
        0;
    if (behind == 0) return;
    if (ahead == 0) {
      if (await git.tomRun(abs, ['merge', '-q', '--ff-only', remote])) {
        _changed(rel, 'fast-forwarded $behind commit(s)');
      } else {
        _left(
          rel,
          'the fast-forward would overwrite uncommitted files - commit or '
          'decide them (tom_dirty_work) first',
        );
      }
      return;
    }
    if (kind == 'fork') {
      _failed(
        rel,
        'fork diverged from $remote ($ahead local, $behind remote) - a fork '
        'is only fast-forwarded',
      );
      return;
    }
    final tracked = await g.run([
      'status',
      '--porcelain',
      '--untracked-files=no',
    ]);
    if ('${tracked.stdout}'.isNotEmpty) {
      _left(
        rel,
        'diverged ($ahead local, $behind remote) and holds uncommitted work - '
        'not merged; use a reconcile once the work is committed or decided',
      );
      return;
    }
    if (await git.tomRun(abs, [
      ...skillGitMergeDefaults,
      'merge',
      '-q',
      '--no-edit',
      remote,
    ])) {
      _changed(
        rel,
        'merged $behind remote commit(s) into $ahead local (not pushed: '
        'tom_local_push or a reconcile publishes it)',
      );
    } else {
      await g.run(['merge', '--abort']);
      _failed(
        rel,
        'merge of $remote conflicts - aborted, nothing changed; resolve it in '
        'this repository',
      );
    }
  }
}
