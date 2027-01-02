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
/// The rules for pull and reconcile (the root's `repo_skills.md` § 2.4), as
/// the script applies them since al_the_bear pullrules1:
/// - rule 6: a lone pull (not under a fleet run, not a dry run) that finds
///   real changes here - uncommitted files that are no build artefacts and
///   not untracked, or local commits with real changes on no remote - stops
///   before anything moves with exit 3 and the tom_dirty_work decision
///   document (`--dirty=ask`, the default); `--dirty=hold` pulls around them;
/// - rule 3: `--targets=<file>` takes the commit recorded for a repository
///   (when it is on origin) instead of `origin/<branch>`;
/// - rule 5: a conflict of real changes is aborted, printed as
///   `TOM_CONFLICT <repo> <file> <ours> <theirs> <base>`, and a lone pull puts
///   the conflicts into the decision document (exit 3 when they are its only
///   failures);
/// - rule 8: untracked files are reported, never committed.
///
/// Exit 0 every repository pulled, 1 a repository failed or was left, 2 a
/// usage error or a refusal, 3 a decision is needed.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show BuildArtefacts, BuildArtefactsException;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show RepoSet, ReposManifestException;

import '../dirty/dirty_doc.dart' show dwCovered, dwReadScan;
import '../dirty/dirty_preflight.dart'
    show dwScanTsv, dwScanTsvPath, skillDirtyRenderDecisionDoc;
import '../skill_common.dart' show skillScanTree;
import '../skill_repos.dart';
import 'skill_artefacts.dart';
import 'skill_git.dart';
import 'skill_log.dart';
import 'skill_repo_steps.dart';

/// The modes of `--dirty`.
const skillPullCodeDirtyModes = ['ask', 'hold', 'usual'];

/// The skill's name in its messages.
const skillPullCodeName = 'tom_pull_code';

/// One `tom_pull_code` run on a root whose steps are [steps].
class SkillPullCode {
  SkillPullCode(
    this.steps, {
    this.registerDrivers = true,
    this.dirty = 'ask',
    this.targets,
    this.now,
  });

  final SkillRepoSteps steps;

  /// `--dirty`: `ask` (rule 6: stop for the decision) or `hold`.
  final String dirty;

  /// `--targets`: the commits the driver recorded (rule 3).
  final SkillTargets? targets;

  /// The time the decision documents are named and dated with (tests).
  final DateTime? now;

  /// The conflicts of real changes, one line each: repository, file, ours,
  /// theirs and base, tab-separated (rule 5).
  final conflicts = <String>[];

  Map<String, String> get _env => steps.environment;
  bool get _fleetRun => _env['TOM_FR_FLEET_RUN'] == '1';
  late final SkillRole _role = skillRoleOf(null, _env) == SkillRole.peer
      ? SkillRole.peer
      : SkillRole.driver;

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
    final asked = await _askFirst();
    if (asked != null) return asked;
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

  /// Rule 6: real changes here are asked about before anything moves; the
  /// exit code when the run stops, null to go on. A fleet pull asked once
  /// for every peer before its pass; a dry run goes on.
  Future<int?> _askFirst() async {
    if (_fleetRun || dryRun) return null;
    final List<String> rows;
    try {
      final set = RepoSet.discover(root);
      if (set == null) throw const FileSystemException('no repos.yaml');
      final tomRoot = skillTomRoot(set.root, _env);
      final scan = await skillScanTree(
        set,
        env: git.environment,
        now: now,
        role: _role,
        artefacts: BuildArtefacts.load(tomRoot ?? set.root),
        tomRoot: tomRoot,
      );
      rows = scan.rows();
      // The host a lone pull runs on is its driver: its scan rows carry no
      // UNPUSHED rows, so they come from the scan itself (`tom_dw_unpushed_rows`).
      if (_role == SkillRole.driver) {
        for (final r in scan.repos) {
          for (final u in r.unpushed) {
            rows.add(
              [
                'UNPUSHED',
                scan.label,
                r.disp,
                u.sha,
                u.subject.replaceAll('\t', ' '),
              ].join('\t'),
            );
          }
        }
      }
    } on Object catch (e) {
      if (e is! FileSystemException &&
          e is! ReposManifestException &&
          e is! BuildArtefactsException) {
        rethrow;
      }
      if (dirty != 'hold') {
        log.warn(
          '$_skill: the scan for real changes did not run (exit 1) - pulling '
          'around whatever is uncommitted',
        );
      }
      return null;
    }
    List<String> fieldsOf(String r) => r.split('\t');
    final untracked = rows.where((r) {
      final f = fieldsOf(r);
      return f.first == 'DIRTY' && f.length > 3 && f[3] == 'new';
    }).length;
    if (untracked > 0) {
      log.info(
        '$_skill: $untracked untracked file(s) that are not ignored - left as '
        'they are (rule 8)',
      );
    }
    final real = rows.where((r) {
      final f = fieldsOf(r);
      return (f.first == 'DIRTY' &&
              f.length > 3 &&
              f[3] != 'new' &&
              f[3] != 'generated') ||
          f.first == 'UNPUSHED';
    }).length;
    if (real == 0 || dirty == 'hold') return null;
    final host = steps.host;
    const kept = {
      'DIRTY',
      'GROUP',
      'UNKNOWN',
      'SCANNED',
      'ARTEFACT',
      'UNPUSHED',
      'OWNER',
      'IGNORED',
      'STAMP',
    };
    final tsv = dwScanTsvPath(root, now ?? DateTime.now());
    final String doc;
    try {
      Directory(p.dirname(tsv)).createSync(recursive: true);
      File(tsv).writeAsStringSync(
        dwScanTsv(host, [
          for (final r in rows)
            if (kept.contains(fieldsOf(r).first)) r,
        ]),
      );
      if (dirty == 'usual') {
        // The usual rules (the root's repo_skills.md § 2.5): every group
        // covered - pull around them; else the document, the row marked.
        final c = dwCovered(dwReadScan(File(tsv).readAsStringSync()));
        if (c.covered) {
          File(tsv).deleteSync();
          log.info(
            '$_skill: --dirty=usual - every group is covered by the usual '
            'rules; pulling around them',
          );
          c.lines.forEach(log.info);
          return null;
        }
        c.lines.where((l) => l.contains('NOT COVERED')).forEach(log.warn);
      }
      doc = skillDirtyRenderDecisionDoc(tsv: tsv, skill: _skill, now: now);
    } on FileSystemException {
      log.error('$_skill: could not render the decision document');
      return 1;
    }
    log
      ..warn(
        '$_skill: DECISION NEEDED — $host has real changes (uncommitted, or '
        'committed and not pushed): nothing was pulled',
      )
      ..warn('  Decide group by group in: $doc')
      ..warn(
        "  then: tom_dirty_work --apply '$doc' --push   (a commit is pushed "
        'too), and pull again with --dirty=hold; or stop here',
      )
      ..echo('TOM_DIRTY_DECISION_DOC=$doc')
      ..stepDone(_skill, 3, 'decision needed on real changes');
    return 3;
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
    final decided = _conflictDoc();
    if (decided != null) return decided;
    if (failed.isNotEmpty || left.isNotEmpty) {
      log.stepDone(_skill, 1, 'see the repositories above');
      return 1;
    }
    log.stepDone(_skill, 0, 'pulled');
    return 0;
  }

  /// Rule 5 in a lone pull: the conflicts in one decision document (a fleet
  /// pull collects the TOM_CONFLICT lines of every host itself); 3 when they
  /// are the run's only failures, else null.
  int? _conflictDoc() {
    if (conflicts.isEmpty || _fleetRun || dryRun) return null;
    final tsv = dwScanTsvPath(root, now ?? DateTime.now());
    final String doc;
    try {
      Directory(p.dirname(tsv)).createSync(recursive: true);
      File(tsv).writeAsStringSync(
        conflicts.map((c) => '${steps.host}\tCONFLICT\t$c\n').join(),
      );
      doc = skillDirtyRenderDecisionDoc(tsv: tsv, skill: _skill, now: now);
    } on FileSystemException {
      return null;
    }
    log
      ..warn(
        '$_skill: DECISION NEEDED — conflicts of real changes, aborted, '
        'nothing changed. Decide each in: $doc',
      )
      ..warn(
        "  then: tom_dirty_work --apply '$doc'   (the incoming side, this "
        "host's side, or both kept for a merge by hand)",
      )
      ..echo('TOM_DIRTY_DECISION_DOC=$doc');
    final repos = {for (final c in conflicts) c.split('\t').first};
    if (left.isEmpty && failed.length == repos.length) {
      log.stepDone(_skill, 3, 'decision needed on conflicts of real changes');
      return 3;
    }
    return null;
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
    // Rule 3: the target the driver recorded, when it is on origin.
    var remote = 'origin/$branch';
    final want = targets?.of(rel);
    if (targets != null && want == null) {
      log.warn('  $rel: not in the target - takes origin/$branch');
    } else if (want != null) {
      if (await g.ok(['merge-base', '--is-ancestor', want, 'origin/$branch'])) {
        remote = want;
      } else {
        final short = want.length > 12 ? want.substring(0, 12) : want;
        log.warn(
          '  $rel: the target $short is not on origin - takes origin/$branch',
        );
      }
    }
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
      // Rule 5: a conflict of real changes is the user's to decide; reported
      // per file with both sides and the base, the merge aborted.
      final ours = await g.out(['rev-parse', 'HEAD']);
      final theirs = await g.out(['rev-parse', remote]);
      final base = await g.out(['merge-base', 'HEAD', remote]);
      final files = [
        for (final f in (await g.out([
          'diff',
          '--name-only',
          '--diff-filter=U',
        ])).split('\n'))
          if (f.isNotEmpty) f,
      ];
      for (final f in files) {
        conflicts.add([rel, f, ours, theirs, base].join('\t'));
        log.echo(['TOM_CONFLICT', rel, f, ours, theirs, base].join('\t'));
      }
      await g.run(['merge', '--abort']);
      final shown = remote.length > 40 ? remote.substring(0, 40) : remote;
      _failed(
        rel,
        'merge of $shown conflicts in ${files.length} file(s) - aborted, '
        'nothing changed; decided in the decision document',
      );
    }
  }
}
