/// `buildkit :skill-reconcile-code`: the per-host part of
/// `tom_reconcile_code` (buildkit_ws_commands.md § 1.6;
/// `.claude/skills/tom_reconcile_code/tom_reconcile_code.sh`), under its
/// rules:
///
/// 1. A repository under the root that is no entry of repos.yaml stops the
///    run before anything is touched (`skill-unknown`, exit 1).
/// 2. The merge drivers `generated-newer-wins` and
///    `pubspec-lock-last-changed` must be registered (`skill-driver`, exit 1).
/// 3. Uncommitted work is never committed: a lone run with any stops first
///    (`skill-decision`, exit 3); `--dirty=hold` (or a fleet run,
///    `TOM_FR_FLEET_RUN=1`, or `-n`) goes on and holds it.
/// 4. The code, fork and upstream entries deepest first, then the root: a
///    missing one cloned; code put on its branch, fetched, `origin/<branch>`
///    merged, pushed (a rejected push merged and retried once); a fork only
///    fast-forwarded (a diverged one fails); an upstream put at its pin; a
///    repository whose uncommitted files the merge would overwrite held.
///    `--own-since <file>` commits the files this run wrote after that
///    baseline (`:skill-dirty-scan --baseline`), nothing else.
///
/// The rules for pull and reconcile (the root's `repo_skills.md` § 2.4):
///
/// * `--targets <file>` (rule 3): the commit the driver recorded for a
///   repository when the fleet run started is merged instead of the newest
///   `origin/<branch>`; a repository the file does not name, or whose commit
///   is not on origin after the fetch, is merged as before and named
///   (`skill-untargeted`). A push origin rejects because it moved past the
///   target is held for the next round.
/// * `--role peer` (or `TOM_FR_ROLE=peer`; rules 4 and 7): a modified build
///   artefact (`.tom/build_artefacts.yaml`) is put back to the committed file
///   before anything merges; local commits that are on no remote and change
///   only build artefacts are dropped (a backup ref under `refs/tom/dropped/`
///   keeps them); in a merge the target's side wins for build artefacts. The
///   driver (the default role) merges as before.
/// * A merge conflict of real changes (rule 5) is aborted, nothing changed,
///   and reported file by file with its three commits (the `conflicts` list
///   of the JSON), for the skill's one decision document.
///
/// Exit 0 every repository reconciled or held, 1 a failure or an unknown
/// repository, 2 a usage error or a refusal, 3 a decision is needed.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show BuildArtefacts, BuildArtefactsException, isXternalFork;

import '../ws/ws_common.dart';
import 'code/skill_artefacts.dart';
import 'code/skill_code_push.dart' show SkillDirtyPreflight;
import 'code/skill_code_reconcile.dart';
import 'code/skill_git.dart';
import 'code/skill_log.dart';
import 'code/skill_repo_steps.dart';
import 'dirty/dirty_preflight.dart' show skillDirtyPreflightHook;
import 'skill_common.dart';
import 'skill_messages.dart';

/// The drivers every reconcile needs (registered by the skills' install.sh).
const skillMergeDrivers = ['generated-newer-wins', 'pubspec-lock-last-changed'];

/// One `:skill-reconcile-code` run.
class SkillReconcileRun {
  SkillReconcileRun({
    required this.set,
    this.hold = false,
    this.ownSince,
    this.dryRun = false,
    DateTime? now,
    this.gitEnvironment,
    this.fleetRun = false,
    this.role = SkillRole.driver,
    this.targets,
    this.artefacts = BuildArtefacts.builtIn,
    this.tomRoot,
  }) : now = now ?? DateTime.now();

  /// The host's role in the fleet run (rule 4: a peer puts artefacts back).
  final SkillRole role;

  /// The target revisions of `--targets` (rule 3), or null.
  final SkillTargets? targets;

  /// The build-artefact kinds (rule 7).
  final BuildArtefacts artefacts;

  /// The Tom root the repositories' paths are relative to for the lock
  /// policy (default: the root of [set]).
  final String? tomRoot;

  bool get _peer => role == SkillRole.peer;

  final RepoSet set;
  final bool hold;

  /// The baseline file of `--own-since`.
  final String? ownSince;
  final bool dryRun;
  final DateTime now;
  final Map<String, String>? gitEnvironment;

  /// Under a fleet run the orchestrator asked about uncommitted work already.
  final bool fleetRun;

  late final RunReport report;
  final changed = <({String rel, String what})>[];
  final held = <({String rel, String why})>[];
  final failed = <({String rel, String why})>[];

  /// The build artefacts put back on a peer, per repository.
  final restored = <({String rel, List<String> files})>[];

  /// The artefact-only local commits dropped on a peer.
  final dropped = <({String rel, List<String> commits, String backup})>[];

  /// The conflicting files of real changes, with the three commits.
  final conflicts =
      <({String rel, String file, String ours, String theirs, String base})>[];

  /// The repositories merged without their target, and why.
  final untargeted = <({String rel, String why})>[];
  var repositories = 0;
  Set<String>? _baseline;

  WsGit _git(String dir) => WsGit(dir, gitEnvironment);
  String _id(String rel) => rel == '.' ? '' : rel;

  String _would(String done, String would) => dryRun ? would : done;

  void _changed(String rel, String what) {
    changed.add((rel: rel, what: what));
    report.changed(ReportDone(_id(rel), [what]));
  }

  void _held(String rel, String why, {List<String> files = const []}) {
    held.add((rel: rel, why: why));
    report.add(
      skillHeld.raise(
        repository: _id(rel),
        finding: why,
        evidence: [if (files.isNotEmpty) ReportEvidence('files', files)],
        state: 'Left in place, never committed.',
      ),
    );
  }

  bool _failed(String rel, String why) {
    failed.add((rel: rel, why: why));
    report.add(
      skillFailed.raise(
        repository: _id(rel),
        finding: why,
        state: 'Left as it was; the other repositories went on.',
      ),
    );
    return false;
  }

  int get exitCode => report.exitCode;

  Future<RunReport> run() async {
    final entries = skillEntries(set, kinds: _walkedKinds);
    final root = skillRoot(set);
    report = RunReport(
      tool: 'buildkit',
      command: ':skill-reconcile-code',
      root: set.root,
      host: set.host,
      started: now,
      given: [
        if (hold) '--dirty=hold',
        if (ownSince != null) '--own-since=$ownSince',
        if (_peer) '--role=peer',
        if (targets?.file case final f?) '--targets=$f',
      ],
      names: RepoNames(['', for (final e in entries) e.rel]),
    );

    // 1. Unknown repositories: reported, nothing touched.
    final unknown = skillUnknownRepos(set);
    if (unknown.isNotEmpty) {
      report.add(
        skillUnknown.raise(
          finding:
              '${unknown.length} repositor${unknown.length == 1 ? 'y' : 'ies'} '
              'under the root that repos.yaml does not list - nothing '
              'reconciled:',
          evidence: [ReportEvidence('paths', unknown)],
          state: 'Nothing was changed; they are never committed.',
        ),
      );
      return report;
    }

    // 2. The merge drivers.
    final g0 = _git(set.root);
    final missingDrivers = [
      for (final d in skillMergeDrivers)
        if (!await g0.ok(['config', '--get', 'merge.$d.driver'])) d,
    ];
    if (missingDrivers.isNotEmpty) {
      report.add(
        skillDriver.raise(
          finding: 'Not registered: ${missingDrivers.join(', ')}.',
          evidence: [ReportEvidence('drivers', missingDrivers)],
          state: 'Nothing was changed.',
        ),
      );
      return report;
    }

    // 3. Uncommitted work: a lone run asks first.
    if (!fleetRun && !hold) {
      final scan = await skillScanTree(
        set,
        env: gitEnvironment,
        now: now,
        role: role,
        artefacts: artefacts,
        tomRoot: tomRoot,
      );
      if (scan.files > 0) {
        final ev = [
          for (final r in scan.repos)
            if (r.groups.isNotEmpty)
              ReportEvidence(r.disp, [
                for (final g in r.groups)
                  '${g.group}: ${g.files.length} (${g.fingerprint})',
              ], label: '${r.disp}:'),
        ];
        if (dryRun) {
          report.add(
            skillUncommitted.raise(
              finding:
                  'Would stop for a decision on ${scan.files} uncommitted '
                  'file(s) in ${scan.groups} group(s).',
              evidence: ev,
              state: 'Dry run: nothing changed.',
            ),
          );
        } else {
          report.add(
            skillDecision.raise(
              finding:
                  '${scan.files} uncommitted file(s) in ${scan.groups} '
                  'group(s) this run did not make.',
              evidence: ev,
              state: 'Nothing was changed.',
            ),
          );
          return report;
        }
      }
    }
    if (ownSince != null) _baseline = skillReadBaseline(ownSince!);

    // 4. The walk, deepest first; the root last.
    for (final e in entries) {
      await _walk(e);
    }
    repositories++;
    report.lookedAt.add('');
    await _branchRepo(root);

    // 5. What the merges added: a merged repos.yaml (the root's or a
    // workspace's) can list entries the walk did not know when it started.
    // They are walked now, until the view lists nothing new (al_the_bear
    // wsrepos3). A workspace that is not cloned here stays out (presence
    // decides).
    if (!dryRun) {
      final walked = {for (final e in entries) e.rel};
      for (var round = 0; round < _maxRereads; round++) {
        final fresh = [
          for (final e in skillEntries(_reread(), kinds: _walkedKinds))
            if (!walked.contains(e.rel)) e,
        ];
        if (fresh.isEmpty) break;
        for (final e in fresh) {
          walked.add(e.rel);
          await _walk(e);
        }
      }
    }
    return report;
  }

  /// The kinds the walk takes (`code` takes the workspaces too).
  static const _walkedKinds = {'code', 'fork', 'upstream'};

  /// How often the view is read again: one more round per level of nested
  /// workspaces a merge can bring.
  static const _maxRereads = 5;

  /// The set again, as the files on disk say now.
  RepoSet _reread() => RepoSet.load(
    root: set.root,
    manifestPath: set.manifestPath,
    host: set.host,
  );

  /// One entry: cloned when missing, then put at its pin or reconciled.
  Future<void> _walk(SkillEntry e) async {
    repositories++;
    report.lookedAt.add(e.rel);
    if (!e.cloned) {
      if (!await _clone(e)) return;
      if (dryRun) return;
    }
    if (e.kind == 'upstream') {
      await _toPin(e);
    } else {
      await _branchRepo(e);
    }
  }

  Future<bool> _clone(SkillEntry e) async {
    final at = Directory(e.abs);
    if (FileSystemEntity.typeSync(e.abs, followLinks: false) !=
            FileSystemEntityType.notFound &&
        (FileSystemEntity.isLinkSync(e.abs) ||
            !FileSystemEntity.isDirectorySync(e.abs) ||
            at.listSync().isNotEmpty)) {
      return _failed(
        e.rel,
        'missing, and ${e.rel} exists and is no clone - not touched',
      );
    }
    if (dryRun) {
      _changed(e.rel, 'would clone (it is missing)');
      return true;
    }
    at.parent.createSync(recursive: true);
    final g = _git(at.parent.path);
    final r = e.kind == 'upstream'
        ? await g.run(['clone', '--quiet', '--no-checkout', e.url!, e.abs])
        : await g.run([
            'clone',
            '--quiet',
            '--branch',
            e.branch!,
            e.url!,
            e.abs,
          ]);
    if (r.exitCode == 0 && e.kind == 'upstream') {
      final c = await _git(e.abs)
          .run(['checkout', '--quiet', '--detach', e.pin!]);
      if (c.exitCode != 0) {
        return _failed(
          e.rel,
          'missing, and the checkout of its pin failed: ${WsGit.text(c)}',
        );
      }
    }
    if (r.exitCode != 0) {
      return _failed(e.rel, 'missing, and the clone failed: ${WsGit.text(r)}');
    }
    _changed(e.rel, 'cloned (it was missing)');
    return true;
  }

  /// An upstream at its pin.
  Future<void> _toPin(SkillEntry e) async {
    final g = _git(e.abs);
    final pin = e.pin!;
    final head = await g.out(['rev-parse', 'HEAD']);
    if (head == pin) return;
    if (!await g.ok(['cat-file', '-e', '$pin^{commit}'])) {
      if (!dryRun && !await g.ok(['fetch', '--quiet', '--tags', 'origin'])) {
        _failed(e.rel, 'fetch for the pin failed');
        return;
      }
    }
    final content = [
      for (final l in await skillContentPorcelain(g)) skillPorcelainPath(l),
    ];
    if (content.isNotEmpty) {
      final moved = (await g.out(['diff', '--name-only', head, pin]))
          .split('\n');
      final blocking = [
        for (final f in content)
          if (moved.contains(f)) f,
      ];
      if (blocking.isNotEmpty) {
        _held(
          e.rel,
          'uncommitted files the move to the pin would overwrite - not moved',
          files: blocking,
        );
        return;
      }
    }
    if (!dryRun && !await g.ok(['checkout', '--quiet', '--detach', pin])) {
      _failed(e.rel, 'checkout of the pin ${pin.substring(0, 12)} failed');
      return;
    }
    _changed(
      e.rel,
      _would(
        'moved to its pin ${pin.substring(0, 12)}',
        'would move to its pin ${pin.substring(0, 12)}',
      ),
    );
  }

  /// A code or fork repository, or the root.
  Future<void> _branchRepo(SkillEntry e) async {
    final g = _git(e.abs);
    final branch = e.branch!;
    if (e.isRoot) {
      final cur = await g.out(['symbolic-ref', '-q', '--short', 'HEAD']);
      if (cur != branch) {
        _failed(
          e.rel,
          "the root is on '${cur.isEmpty ? 'a detached HEAD' : cur}', "
          "repos.yaml's root branch is '$branch'",
        );
        return;
      }
    } else if (!await _ensureOnBranch(e, g)) {
      return;
    }
    final art = _artefactsOf(e);
    if (_peer && !await _putBack(e, g, art)) return;
    final content = await skillContentPorcelain(g);
    if (ownSince != null) {
      if (!await _commitOwn(e, g, content)) return;
    } else if (content.isNotEmpty) {
      _held(
        e.rel,
        '${content.length} uncommitted path(s), left in place',
        files: [for (final l in content) skillPorcelainPath(l)],
      );
    }
    if (!dryRun && !await g.ok(['fetch', '--quiet', 'origin'])) {
      _failed(e.rel, 'git fetch failed');
      return;
    }
    if (!await g.hasRef('refs/remotes/origin/$branch')) {
      _failed(
        e.rel,
        "origin has no branch '$branch' - nothing taken in or pushed "
        '(publishing a branch is a decision)',
      );
      return;
    }
    if (_peer && !await _dropArtefactCommits(e, g, branch, art)) return;
    final into = await _mergeRef(e, g, branch);
    final taken = await _takeIn(e, g, branch, art, into);
    if (taken != 0) return;
    await _pushOut(e, g, branch, art, into);
  }

  /// The build artefacts of [e] in this run's role.
  SkillArtefacts _artefactsOf(SkillEntry e) {
    final rel = p
        .relative(e.abs, from: tomRoot ?? set.root)
        .replaceAll(r'\', '/');
    return SkillArtefacts.of(
      artefacts,
      e.abs,
      rootRelative: rel,
      role: role,
      fork: e.kind == 'fork' || isXternalFork(rel),
    );
  }

  /// Rule 4: every modified tracked build artefact back to the committed
  /// file. A new one (untracked, or added and not in HEAD) is no change of a
  /// committed file and is left (rule 8). False when one could not be put
  /// back.
  Future<bool> _putBack(SkillEntry e, WsGit g, SkillArtefacts art) async {
    final files = <String>[];
    for (final line in await skillContentPorcelain(g)) {
      final xy = line.substring(0, 2);
      if (xy == '??' || xy.contains('R') || xy.contains('U')) continue;
      final path = skillPorcelainPath(line);
      if (!art.isArtefact(path)) continue;
      if (!await g.ok(['cat-file', '-e', 'HEAD:$path'])) continue;
      files.add(path);
    }
    if (files.isEmpty) return true;
    if (!dryRun) {
      final r = await g.run(['checkout', '--quiet', 'HEAD', '--', ...files]);
      if (r.exitCode != 0) {
        return _failed(
          e.rel,
          'the build artefacts could not be put back: ${WsGit.text(r)}',
        );
      }
    }
    restored.add((rel: e.rel, files: files));
    _changed(
      e.rel,
      '${_would('put back', 'would put back')} ${files.length} build '
      'artefact(s) to the committed file: ${files.join(', ')}',
    );
    return true;
  }

  /// Rule 4 (PR-2): the local commits that are on no remote and change only
  /// build artefacts are dropped; a backup ref keeps them. A range that also
  /// changes a real file, or that is not the whole way back to origin's
  /// history, is kept and merged. False when the drop failed.
  Future<bool> _dropArtefactCommits(
    SkillEntry e,
    WsGit g,
    String branch,
    SkillArtefacts art,
  ) async {
    final local = (await g.out(['rev-list', 'HEAD', '--not', '--remotes']))
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    if (local.isEmpty) return true;
    final base = await g.out(['merge-base', 'HEAD', 'origin/$branch']);
    if (base.isEmpty) return true;
    final range = (await g.out(['rev-list', '$base..HEAD']))
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    if (range.length != local.length || !range.every(local.contains)) {
      return true;
    }
    final files = (await g.out(['diff', '--name-only', base, 'HEAD']))
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    if (files.any((f) => !art.isArtefact(f))) return true;
    final backup =
        'refs/tom/dropped/$branch/${now.toUtc().toIso8601String().replaceAll(RegExp('[-:.]'), '')}';
    if (!dryRun) {
      final head = await g.out(['rev-parse', 'HEAD']);
      if (!await g.ok(['update-ref', backup, head])) {
        return _failed(e.rel, 'the backup ref $backup could not be written');
      }
      final r = await g.run(['reset', '--quiet', '--keep', base]);
      if (r.exitCode != 0) {
        return _failed(
          e.rel,
          'the local commits holding only build artefacts could not be '
          'dropped (backup $backup): ${WsGit.text(r)}',
        );
      }
    }
    dropped.add((rel: e.rel, commits: range, backup: backup));
    _changed(
      e.rel,
      '${_would('dropped', 'would drop')} ${range.length} local commit(s) '
      'holding only build artefacts, on no remote (backup $backup)',
    );
    return true;
  }

  /// What the walk merges (rule 3): the target commit of `--targets` when
  /// it is on origin, else `origin/<branch>` (named when targets were given).
  Future<({String ref, bool targeted})> _mergeRef(
    SkillEntry e,
    WsGit g,
    String branch,
  ) async {
    final remote = 'origin/$branch';
    final t = targets;
    if (t == null) return (ref: remote, targeted: false);
    final sha = t.of(e.rel);
    String? why;
    if (sha == null) {
      why = 'not in the targets file ${t.file ?? ''}'.trim();
    } else if (!await g.ok(['cat-file', '-e', '$sha^{commit}']) ||
        !await g.ok(['merge-base', '--is-ancestor', sha, remote])) {
      why = 'its target $sha is not on $remote after the fetch';
    }
    if (why == null) return (ref: sha!, targeted: true);
    untargeted.add((rel: e.rel, why: why));
    report.add(
      skillUntargeted.raise(
        repository: _id(e.rel),
        finding: '$why - $remote merged instead.',
        state: 'Merged as without --targets.',
      ),
    );
    return (ref: remote, targeted: false);
  }

  /// Puts the clone on its manifest branch without losing a commit
  /// (`tom_ensure_on_manifest_branch`): code as `tom_ensure_on_branch`, a fork
  /// fast-forward only.
  Future<bool> _ensureOnBranch(SkillEntry e, WsGit g) async {
    final branch = e.branch!;
    final cur = await g.out(['symbolic-ref', '-q', '--short', 'HEAD']);
    if (cur == branch) return true;
    if (dryRun) {
      _changed(e.rel, 'would put it on $branch');
      return true;
    }
    Future<bool> git(List<String> args) async {
      final r = await g.run(args);
      if (r.exitCode == 0) return true;
      return _failed(
        e.rel,
        "not on its manifest branch '$branch': ${WsGit.text(r)}",
      );
    }

    final c = await g.out(['rev-parse', 'HEAD']);
    final hasLocal = await g.hasRef('refs/heads/$branch');
    if (e.kind != 'fork') {
      if (cur.isNotEmpty) {
        return (await g.ok(['checkout', '--quiet', branch])) ||
            await git(['checkout', '--quiet', '-B', branch]);
      }
      if (!hasLocal) return git(['checkout', '--quiet', '-B', branch]);
      final b = await g.out(['rev-parse', 'refs/heads/$branch']);
      if (b == c || await g.contains(c, b)) {
        return git(['checkout', '--quiet', branch]);
      }
      if (await g.contains(b, c)) {
        return git(['checkout', '--quiet', '-B', branch, c]);
      }
      if (!await git(['checkout', '--quiet', branch])) return false;
      return git(['merge', '--no-edit', '-q', c]);
    }
    // A fork: fast-forward only.
    if (!hasLocal) {
      final remote = 'refs/remotes/origin/$branch';
      if (await g.hasRef(remote) &&
          !await g.contains(remote, c) &&
          !await g.contains(c, remote)) {
        return _failed(
          e.rel,
          'fork is at $c, which has diverged from origin/$branch - not '
          'attached; a fork is only fast-forwarded',
        );
      }
      if (cur.isNotEmpty) {
        return _failed(
          e.rel,
          "fork is on '$cur', repos.yaml says '$branch', and there is no "
          "local '$branch' - not switched",
        );
      }
      return git(['checkout', '--quiet', '-B', branch, c]);
    }
    final b = await g.out(['rev-parse', 'refs/heads/$branch']);
    if (cur.isNotEmpty) return git(['checkout', '--quiet', branch]);
    if (b == c || await g.contains(c, b)) {
      return git(['checkout', '--quiet', branch]);
    }
    if (await g.contains(b, c)) {
      return git(['checkout', '--quiet', '-B', branch, c]);
    }
    return _failed(
      e.rel,
      "fork is detached at $c, which has diverged from '$branch' ($b) - not "
      'attached; a fork is only fast-forwarded',
    );
  }

  /// With `--own-since`: commits the paths this run wrote; every other
  /// uncommitted path is held.
  Future<bool> _commitOwn(SkillEntry e, WsGit g, List<String> content) async {
    if (content.isEmpty) return true;
    bool isOwn(String line) =>
        !_baseline!.contains('${e.abs}\t${skillPorcelainPath(line)}');
    final own = [
      for (final l in content)
        if (isOwn(l)) l,
    ];
    final foreign = [
      for (final l in content)
        if (!isOwn(l)) l,
    ];
    if (foreign.isNotEmpty) {
      _held(
        e.rel,
        '${foreign.length} uncommitted path(s) this run did not make, left in place',
        files: [for (final l in foreign) skillPorcelainPath(l)],
      );
    }
    if (own.isEmpty) return true;
    final secret = [
      for (final l in own)
        if (skillSecretPattern.hasMatch(skillPorcelainPath(l)))
          skillPorcelainPath(l),
    ];
    if (secret.isNotEmpty) {
      return _failed(
        e.rel,
        "this run's own files include secret-pattern paths - not committed: "
        '${secret.join(', ')}',
      );
    }
    final paths = <String>{
      for (final l in own) ...[
        skillPorcelainPath(l),
        if (l.substring(3).contains(' -> '))
          l.substring(3, l.lastIndexOf(' -> ')).replaceAll('"', ''),
      ],
    }.toList();
    if (!dryRun) {
      final add = await g.run(['add', '-A', '--', ...paths]);
      final msg =
          'chore: reconcile ${e.rel} on ${set.host} at ${wsIsoMinute(now)}';
      final staged = await g.out([
        'diff',
        '--cached',
        '--name-only',
        '--',
        ...paths,
      ]);
      if (add.exitCode != 0 ||
          (staged.isNotEmpty &&
              !await g.ok(['commit', '-q', '-m', msg, '--', ...paths]))) {
        return _failed(e.rel, "commit of this run's own files failed");
      }
    }
    _changed(
      e.rel,
      '${_would('committed', 'would commit')} ${own.length} path(s) this '
      'run wrote (since the --own-since baseline)',
    );
    return true;
  }

  /// Brings [into] (`origin/<branch>`, or the target) in: 0 done or nothing
  /// to do, 1 failed, 2 held.
  Future<int> _takeIn(
    SkillEntry e,
    WsGit g,
    String branch,
    SkillArtefacts art,
    ({String ref, bool targeted}) into,
  ) async {
    final remote = into.ref;
    final what = into.targeted
        ? 'its target ${remote.substring(0, 12)}'
        : remote;
    final behind =
        int.tryParse(await g.out(['rev-list', '--count', 'HEAD..$remote'])) ??
        0;
    if (behind == 0) return 0;
    final content = [
      for (final l in await skillContentPorcelain(g)) skillPorcelainPath(l),
    ];
    if (content.isNotEmpty) {
      final base = await g.out(['merge-base', 'HEAD', remote]);
      final incoming = base.isEmpty
          ? const <String>[]
          : (await g.out(['diff', '--name-only', base, remote])).split('\n');
      final blocking = [
        for (final f in content)
          if (incoming.contains(f)) f,
      ];
      if (blocking.isNotEmpty) {
        _held(
          e.rel,
          '${blocking.length} uncommitted path(s) the incoming $behind '
          'commit(s) would overwrite - not merged',
          files: blocking,
        );
        return 2;
      }
    }
    if (e.kind == 'fork') {
      if (!await g.contains('HEAD', remote)) {
        _failed(
          e.rel,
          'fork has diverged from $what - not merged (a fork is only '
          'fast-forwarded)',
        );
        return 1;
      }
      if (!dryRun && !await g.ok(['merge', '--quiet', '--ff-only', remote])) {
        _failed(e.rel, 'fast-forward to $what failed');
        return 1;
      }
      _changed(
        e.rel,
        '${_would('fast-forwarded', 'would fast-forward')} $behind commit(s)',
      );
      return 0;
    }
    if (dryRun) {
      _changed(e.rel, 'would take in $behind commit(s)');
      return 0;
    }
    final ours = await g.out(['rev-parse', 'HEAD']);
    final theirs = await g.out(['rev-parse', remote]);
    final base = await g.out(['merge-base', 'HEAD', remote]);
    final from = into.targeted ? what : remote;
    // A peer with local commits (HEAD is no ancestor of the target) merges
    // them with the target's side for build artefacts; one without
    // fast-forwards to exactly the target.
    if (_peer && !await g.contains('HEAD', remote)) {
      return _peerMerge(e, g, art, (
        ours: ours,
        theirs: theirs,
        base: base,
        from: from,
        behind: behind,
      ));
    }
    if (await g.ok([
      '-c',
      'merge.ff=true',
      'merge',
      '--quiet',
      '--no-edit',
      remote,
    ])) {
      _changed(e.rel, 'took in $behind commit(s) from $from');
      return 0;
    }
    return _conflicted(
      e,
      g,
      ours: ours,
      theirs: theirs,
      base: base,
      from: from,
    );
  }

  /// A peer's merge of local commits with the target (rule 4): the target's
  /// side wins for every build artefact both sides changed; real changes
  /// merge as usual, and a conflict of them aborts the merge.
  Future<int> _peerMerge(
    SkillEntry e,
    WsGit g,
    SkillArtefacts art,
    ({String ours, String theirs, String base, String from, int behind}) m,
  ) async {
    Set<String> changedSince(String c) => {
      for (final l in _lines(_diffCache[c] ?? '')) l,
    };
    _diffCache[m.ours] = await g.out(['diff', '--name-only', m.base, m.ours]);
    _diffCache[m.theirs] = await g.out([
      'diff',
      '--name-only',
      m.base,
      m.theirs,
    ]);
    final both = changedSince(m.ours).intersection(changedSince(m.theirs));
    final targetWins = [
      for (final f in both)
        if (art.isArtefact(f)) f,
    ]..sort();
    final started = await g.run([
      'merge',
      '--quiet',
      '--no-ff',
      '--no-commit',
      m.theirs,
    ]);
    if (!await g.hasRef('MERGE_HEAD')) {
      // Nothing merged: an error before the merge started.
      _failed(
        e.rel,
        'merge of ${m.from} did not start: ${WsGit.text(started)}',
      );
      return 1;
    }
    for (final f in targetWins) {
      final inTarget = await g.ok(['cat-file', '-e', '${m.theirs}:$f']);
      final r = inTarget
          ? await g.run(['checkout', m.theirs, '--', f])
          : await g.run(['rm', '-q', '--', f]);
      if (r.exitCode != 0) {
        return _conflicted(
          e,
          g,
          ours: m.ours,
          theirs: m.theirs,
          base: m.base,
          from: m.from,
        );
      }
    }
    final unmerged = _lines(
      await g.out(['diff', '--name-only', '--diff-filter=U']),
    );
    if (unmerged.isNotEmpty) {
      return _conflicted(
        e,
        g,
        ours: m.ours,
        theirs: m.theirs,
        base: m.base,
        from: m.from,
      );
    }
    if (!await g.ok(['commit', '--quiet', '--no-edit'])) {
      return _conflicted(
        e,
        g,
        ours: m.ours,
        theirs: m.theirs,
        base: m.base,
        from: m.from,
      );
    }
    _changed(
      e.rel,
      'took in ${m.behind} commit(s) from ${m.from}'
      '${targetWins.isEmpty ? '' : '; the target\'s side kept for '
                '${targetWins.length} build artefact(s): ${targetWins.join(', ')}'}',
    );
    return 0;
  }

  final _diffCache = <String, String>{};

  static List<String> _lines(String text) =>
      text.split('\n').where((l) => l.isNotEmpty).toList();

  /// A merge of real changes that conflicts (rule 5): the files and their
  /// three commits recorded, the merge aborted (nothing changed), the
  /// repository failed.
  Future<int> _conflicted(
    SkillEntry e,
    WsGit g, {
    required String ours,
    required String theirs,
    required String base,
    required String from,
  }) async {
    final files = _lines(
      await g.out(['diff', '--name-only', '--diff-filter=U']),
    );
    if (await g.hasRef('MERGE_HEAD')) await g.run(['merge', '--abort']);
    for (final f in files) {
      conflicts.add((
        rel: e.rel,
        file: f,
        ours: ours,
        theirs: theirs,
        base: base,
      ));
    }
    failed.add((
      rel: e.rel,
      why:
          'merge of $from conflicts (${files.isEmpty ? 'it did not start' : files.join(' ')}) '
          '- aborted, resolve by hand',
    ));
    report.add(
      skillFailed.raise(
        repository: _id(e.rel),
        finding:
            'merge of $from conflicts (${files.isEmpty ? 'it did not start' : files.join(' ')}) '
            '- aborted, resolve by hand',
        evidence: [
          if (files.isNotEmpty)
            ReportEvidence('conflicts', [
              for (final f in files)
                '$f  ours ${_short(ours)}  theirs ${_short(theirs)}  '
                    'base ${_short(base)}',
            ]),
        ],
        state: 'Left as it was; the other repositories went on.',
      ),
    );
    return 1;
  }

  static String _short(String sha) =>
      sha.length > 12 ? sha.substring(0, 12) : sha;

  /// Pushes what origin lacks, never forced; a rejected push is retried once
  /// after a fetch and a merge — unless the walk merged a target: origin
  /// moved past it, so the push waits for the next round (held).
  Future<void> _pushOut(
    SkillEntry e,
    WsGit g,
    String branch,
    SkillArtefacts art,
    ({String ref, bool targeted}) into,
  ) async {
    final remote = 'origin/$branch';
    Future<int> ahead() async =>
        int.tryParse(await g.out(['rev-list', '--count', '$remote..HEAD'])) ??
        0;
    var n = await ahead();
    if (n == 0) return;
    if (dryRun) {
      _changed(e.rel, 'would push $n commit(s)');
      return;
    }
    final push = ['push', '--quiet', 'origin', 'HEAD:refs/heads/$branch'];
    if (await g.ok(push)) {
      _changed(e.rel, 'pushed $n commit(s)');
      return;
    }
    if (into.targeted) {
      _held(
        e.rel,
        'origin/$branch has commits after the target - $n commit(s) not '
        'pushed this round (the next round takes them)',
      );
      return;
    }
    if (!await g.ok(['fetch', '--quiet', 'origin'])) {
      _failed(e.rel, 'fetch after the rejected push failed');
      return;
    }
    final taken = await _takeIn(e, g, branch, art, into);
    if (taken != 0) return;
    n = await ahead();
    if (await g.ok(push)) {
      _changed(e.rel, 'pushed $n commit(s) (after the retry)');
      return;
    }
    _failed(e.rel, 'push to $remote rejected twice');
  }

  Map<String, Object?> toJson() => {
    'repositories': repositories,
    'changed': [
      for (final c in changed) {'repository': c.rel, 'what': c.what},
    ],
    'held': [
      for (final h in held) {'repository': h.rel, 'why': h.why},
    ],
    'failed': [
      for (final f in failed) {'repository': f.rel, 'why': f.why},
    ],
    'role': role.name,
    'restored': [
      for (final r in restored) {'repository': r.rel, 'files': r.files},
    ],
    'dropped': [
      for (final d in dropped)
        {'repository': d.rel, 'commits': d.commits, 'backup': d.backup},
    ],
    'conflicts': [
      for (final c in conflicts)
        {
          'repository': c.rel,
          'file': c.file,
          'ours': c.ours,
          'theirs': c.theirs,
          'base': c.base,
        },
    ],
    'untargeted': [
      for (final u in untargeted) {'repository': u.rel, 'why': u.why},
    ],
  };
}

/// `:skill-reconcile-code` (see the library comment).
class SkillReconcileExecutor extends CommandExecutor {
  SkillReconcileExecutor({this.out, this.now, this.gitEnvironment});

  final StringSink? out;
  final DateTime? now;
  final Map<String, String>? gitEnvironment;

  @override
  Future<ItemResult> execute(
    CommandContext context,
    CliArgs args,
  ) async => ItemResult.failure(
    path: context.path,
    name: context.name,
    error:
        ':skill-reconcile-code runs over the whole tree, without the traversal',
  );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final opts = args.optionsFor('skill-reconcile-code');
    final json = opts['json'] == true;
    final dirty = (opts['dirty'] as String?) ?? 'ask';
    var ownSince = opts['own-since'] as String?;
    var targetsFile = opts['targets'] as String?;
    final started = now ?? DateTime.now();
    final env = gitEnvironment ?? Platform.environment;
    final role = skillRoleOf(opts['role'] as String?, env);
    if (role == null) {
      sink.writeln(
        "Error: --role must be driver or peer (got '${opts['role'] ?? env['TOM_FR_ROLE']}').",
      );
      return ToolResult.failure(
        '--role: ${opts['role'] ?? env['TOM_FR_ROLE']}',
        exitCode: ReportExitCode.refused,
      );
    }
    if (dirty != 'ask' && dirty != 'hold' && dirty != 'usual') {
      sink.writeln("Error: --dirty must be ask, hold or usual (got '$dirty').");
      return ToolResult.failure(
        '--dirty: $dirty',
        exitCode: ReportExitCode.refused,
      );
    }
    final found = await skillDiscover(
      args: args,
      command: ':skill-reconcile-code',
      given: [
        if (dirty != 'ask') '--dirty=$dirty',
        if (ownSince != null) '--own-since=$ownSince',
        if (role == SkillRole.peer) '--role=peer',
        if (targetsFile != null) '--targets=$targetsFile',
      ],
      json: json,
      sink: sink,
      started: started,
    );
    if (found.refused != null) return found.refused!;
    final set = found.set!;
    if (ownSince != null) {
      if (!p.isAbsolute(ownSince)) ownSince = p.join(set.root, ownSince);
      if (!File(ownSince).existsSync()) {
        sink.writeln('Error: --own-since baseline not readable: $ownSince');
        return ToolResult.failure(
          '--own-since: $ownSince',
          exitCode: ReportExitCode.refused,
        );
      }
    }
    SkillTargets? targets;
    if (targetsFile != null) {
      if (!p.isAbsolute(targetsFile)) {
        targetsFile = p.join(set.root, targetsFile);
      }
      try {
        targets = SkillTargets.read(targetsFile);
      } on FileSystemException {
        sink.writeln('Error: --targets file not readable: $targetsFile');
        return ToolResult.failure(
          '--targets: $targetsFile',
          exitCode: ReportExitCode.refused,
        );
      } on FormatException catch (e) {
        sink.writeln('Error: ${e.message}');
        return ToolResult.failure(
          '--targets: ${e.message}',
          exitCode: ReportExitCode.refused,
        );
      }
    }
    final tomRoot = skillTomRoot(set.root, env);
    final BuildArtefacts kinds;
    try {
      kinds = BuildArtefacts.load(tomRoot ?? set.root);
    } on BuildArtefactsException catch (e) {
      sink.writeln('Error: the build-artefact list cannot be read: $e');
      return ToolResult.failure(
        'build artefacts: $e',
        exitCode: ReportExitCode.refused,
      );
    }
    // Without --json the command is the skill tom_reconcile_code (its
    // entry point `exec buildkit :skill-reconcile-code "$@"`): the script's
    // steps around the run, and the run read back as the script read it.
    final skill = json
        ? null
        : _skillSteps(args, set, sink, opts['quiet'] == true);
    if (skill != null) {
      final pre = await skill.prelude(dirty, role);
      if (pre != null) return _exitOf(pre);
    }
    final run = SkillReconcileRun(
      set: set,
      // usual: the preflight checked the groups; what it let pass is held.
      hold: dirty != 'ask',
      ownSince: ownSince,
      dryRun: args.dryRun,
      now: started,
      gitEnvironment: gitEnvironment,
      fleetRun:
          (gitEnvironment?['TOM_FR_FLEET_RUN'] ??
              Platform.environment['TOM_FR_FLEET_RUN']) ==
          '1',
      role: role,
      targets: targets,
      artefacts: kinds,
      tomRoot: tomRoot,
    );
    await run.run();
    final report = skillJson(run.report, 'reconcile', run.toJson());
    if (skill != null) {
      return _exitOf(await skill.epilogue(report, run.exitCode, started));
    }
    sink.writeln(report);
    final code = run.exitCode;
    return _exitOf(code);
  }

  ToolResult _exitOf(int code) => code == 0
      ? const ToolResult.success()
      : ToolResult.failure(':skill-reconcile-code: exit $code', exitCode: code);

  _SkillSteps _skillSteps(
    CliArgs args,
    RepoSet set,
    StringSink sink,
    bool quiet,
  ) => _SkillSteps(
    args: args,
    set: set,
    log: SkillLog(out: sink, dryRun: args.dryRun, quiet: quiet),
    environment: gitEnvironment,
  );
}

/// What the skill tom_reconcile_code does around the run (build_tom
/// 04_wst2): the test-tree guard, the merge drivers, the lock safety net,
/// the step line and the workspaces before it; the report saved to
/// `ztmp/tom_reconcile_code_<timestamp>_<pid>.json`, checked against the
/// exit code and rendered after it, and on exit 3 the decision document.
class _SkillSteps {
  _SkillSteps({
    required this.args,
    required this.set,
    required this.log,
    this.environment,
  }) : steps = SkillRepoSteps(
         root: set.root,
         host: set.host,
         git: SkillGit(log, environment: environment, root: set.root),
         environment: environment,
       );

  final CliArgs args;
  final RepoSet set;
  final SkillLog log;
  final Map<String, String>? environment;
  final SkillRepoSteps steps;

  Map<String, String> get _env => environment ?? Platform.environment;

  late final SkillDirtyPreflight _preflight = skillDirtyPreflightHook(
    root: set.root,
    host: set.host,
    log: log,
    environment: environment,
  );

  /// Null to go on, else the exit code.
  Future<int?> prelude(String dirty, SkillRole role) async {
    final refusal = skillTestTreeRefusal(
      skillTomRoot(set.root, _env) ?? set.root,
      _env,
      who: skillReconcileCodeName,
    );
    if (refusal != null) {
      refusal.forEach(log.error);
      return 2;
    }
    final pre = await skillReconcileCodePrelude(
      steps,
      dirty: dirty,
      preflight: _preflight,
      lockSafetyNet: role == SkillRole.driver,
    );
    if (pre != null) return pre;
    log.step(
      '$skillReconcileCodeName on ${set.host}: ${set.root}'
      '${args.dryRun ? ' (dry run)' : ''} - buildkit :skill-reconcile-code',
    );
    steps.logWorkspaces(skillReconcileCodeName);
    return null;
  }

  Future<int> epilogue(String report, int rc, DateTime started) async {
    final file = p.join(
      set.root,
      'ztmp',
      'tom_reconcile_code_${_stamp(started)}_$pid.json',
    );
    try {
      Directory(p.dirname(file)).createSync(recursive: true);
      File(file).writeAsStringSync('$report\n');
    } on FileSystemException {
      // The report still reaches the agreement check below.
    }
    return skillReconcileCodeEpilogue(
      steps,
      report,
      rc,
      jsonFile: file,
      preflight: _preflight,
    );
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }
}
