/// The repository-level steps of the fleet skills: the port of the parts of
/// `.claude/skills/_lib/repos_lib.sh`, `core_lib.sh`, `merge_drivers_lib.sh`
/// and `test_tree_guard.sh` the code skills need.
///
/// * the root ([skillTomRoot], `ws_root` / `tom_root`), this machine
///   ([skillCurrentMachine], `current_machine` / `tom_require_fleet_setup`);
/// * the test-tree guard ([skillTestTreeRefusal],
///   [skillTestTreeGuardScript]: `tom_refuse_unguarded_test_tree`,
///   `test_tree_guard.sh`);
/// * the view of repos.yaml for this host ([SkillRepoSteps.eachRepo],
///   `each_repo`; [SkillRepoSteps.repoRow], `_tom_repo_row`; the unknown
///   repositories, the workspaces and their presence);
/// * putting a clone back on its manifest branch
///   ([SkillRepoSteps.ensureOnManifestBranch]);
/// * cloning a missing entry or moving a moved one
///   ([SkillRepoSteps.repoPresentOrClone]);
/// * the application-lock safety net ([SkillRepoSteps.commitResolvingLocks],
///   `tom_commit_resolving_locks` on buildkit's `:locks --commit-dirty`) and
///   its report;
/// * registering the generated-file merge drivers
///   ([SkillRepoSteps.registerGeneratedMergeDriver]).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../binaries/binaries_depth.dart';
import '../../executors/locks_executor.dart';
import '../../merge_drivers/merge_driver_probe.dart';
import '../../merge_drivers/merge_l1.dart';
import '../skill_fleet.dart';
import '../skill_repos.dart';
import 'skill_git.dart';
import 'skill_log.dart';

/// The root marker of a Tom workspace.
const skillRootMarker = '.tom/tom_root.yaml';

/// `ws_root` / `tom_root`: `TOM_WS_ROOT` when set, else the nearest folder
/// at or above [start] holding `.tom/tom_root.yaml`; null outside a
/// workspace.
String? skillTomRoot(String start, Map<String, String> environment) {
  final given = environment['TOM_WS_ROOT'] ?? '';
  if (given.isNotEmpty) return given;
  var dir = p.normalize(p.absolute(start));
  while (true) {
    if (File(p.join(dir, p.joinAll(skillRootMarker.split('/')))).existsSync()) {
      return dir;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}

/// The error line `ws_root` prints outside a workspace.
String skillTomRootError(String start) =>
    'ws_root: not inside a Tom workspace (no .tom/tom_root.yaml above '
    r'$PWD='
    '$start)';

/// `current_machine` / `tom_require_fleet_setup`: this machine's fleet id,
/// or the setup's problem as [FleetSetupMissing].
String skillCurrentMachine(String root, {String? hostname}) =>
    fleetMachine(root, hostname: hostname);

/// Whether [root] is a migration test tree: its parent folder's name ends
/// in `_wsnew`.
bool skillIsTestTree(String root) =>
    p.basename(p.dirname(root)).endsWith('_wsnew');

/// The test-tree guard (`tom_refuse_unguarded_test_tree`): null when a run
/// may go on — [root] is null (outside a workspace), is no test tree, or
/// `GIT_CONFIG_GLOBAL` names a file inside the test folder — else the three
/// error lines the skill prints before it exits 2.
List<String>? skillTestTreeRefusal(
  String? root,
  Map<String, String> environment, {
  String who = 'this skill',
}) {
  if (root == null || !skillIsTestTree(root)) return null;
  final parent = p.dirname(root);
  final cfg = environment['GIT_CONFIG_GLOBAL'] ?? '';
  if (cfg.isNotEmpty && File(cfg).existsSync()) {
    try {
      final realParent = Directory(parent).resolveSymbolicLinksSync();
      final realCfg = p.join(
        Directory(p.dirname(cfg)).resolveSymbolicLinksSync(),
        p.basename(cfg),
      );
      if (p.isWithin(realParent, realCfg)) return null;
    } on FileSystemException {
      // falls through to the refusal
    }
  }
  return [
    '$who: refused - the root $root is a test tree (in $parent), and '
        'GIT_CONFIG_GLOBAL (${cfg.isEmpty ? 'unset' : cfg}) is not a file inside $parent.',
    "  With the host's own global git config a run here would repoint this host's merge drivers into the test tree.",
    '  Copy ~/.gitconfig to $parent/gitconfig and run with GIT_CONFIG_GLOBAL=$parent/gitconfig.',
  ];
}

/// `test_tree_guard.sh [<skill>]` as a function: the guard's refusal on
/// [log] and 2, or `TOM_TEST_TREE_GUARD_OK <root>` on stdout and 0.
int skillTestTreeGuardScript(
  String start,
  Map<String, String> environment,
  SkillLog log, {
  String who = 'test_tree_guard',
}) {
  final root = skillTomRoot(start, environment);
  final refusal = skillTestTreeRefusal(root, environment, who: who);
  if (refusal != null) {
    refusal.forEach(log.error);
    return 2;
  }
  log.echo('TOM_TEST_TREE_GUARD_OK ${root ?? '?'}');
  return 0;
}

/// One row of `each_repo` (repos.py's `entries`).
class SkillRepoRow {
  const SkillRepoRow({
    required this.abs,
    required this.rel,
    required this.kind,
    this.branch,
    this.pin,
    required this.url,
  });

  /// Parses `<abs> TAB <rel> TAB <kind> TAB <branch> TAB <pin> TAB <url>`.
  factory SkillRepoRow.parse(String line) {
    final f = line.split('\t');
    String? v(int i) =>
        i < f.length && f[i] != '-' && f[i].isNotEmpty ? f[i] : null;
    return SkillRepoRow(
      abs: f[0],
      rel: f[1],
      kind: f[2],
      branch: v(3),
      pin: v(4),
      url: f.length > 5 ? f[5] : '',
    );
  }

  final String abs;
  final String rel;

  /// code, fork, ai, binaries, upstream or workspace.
  final String kind;
  final String? branch;
  final String? pin;
  final String url;

  /// The row as each_repo prints it.
  String get line =>
      [abs, rel, kind, branch ?? '-', pin ?? '-', url].join('\t');

  bool get cloned =>
      FileSystemEntity.typeSync(p.join(abs, '.git')) !=
      FileSystemEntityType.notFound;
}

/// repos.yaml cannot be read (`_tom_repos_py` failed): [message] is what
/// the script printed, if anything.
class SkillReposUnreadable implements Exception {
  const SkillReposUnreadable(this.message);
  final String? message;
  @override
  String toString() => message ?? 'repos.yaml cannot be read';
}

/// What a lock commit did (`TOM_LOCK_COMMITS`):
/// `<repository> <sha> (<packages>)`.
typedef SkillLockCommit = ({String repository, String sha, String packages});

/// The repository-level steps of one skill run on the Tom root [root], as
/// host [host].
class SkillRepoSteps {
  SkillRepoSteps({
    required this.root,
    required this.host,
    required this.git,
    Map<String, String>? environment,
    String? skillsLib,
    this.locksRunner,
  }) : environment = environment ?? Platform.environment,
       skillsLib = skillsLib ?? p.join(root, '.claude', 'skills', '_lib');

  /// The Tom root.
  final String root;

  /// This machine's fleet id (`current_machine`).
  final String host;

  /// Git on one repository, with the run's log.
  final SkillGit git;

  /// The environment the skill runs in (`TOM_REPOS_HOST`, ...).
  final Map<String, String> environment;

  /// The skills' library (the merge drivers' sources): by default the
  /// root's `.claude/skills/_lib`.
  final String skillsLib;

  /// How `:locks --commit-dirty` runs `pub get` (tests: a stub).
  final LocksProcessRunner? locksRunner;

  /// The lock commits of this run (`TOM_LOCK_COMMITS`).
  final lockCommits = <SkillLockCommit>[];

  SkillLog get log => git.log;

  String get _manifest => p.join(root, kReposManifestFile);

  /// The host the logs name: `TOM_REPOS_HOST`, else [host].
  String get reposHost {
    final h = environment['TOM_REPOS_HOST'] ?? '';
    return h.isEmpty ? host : h;
  }

  /// `_tom_repos_py <query>`: repos.py's rows for this host; throws
  /// [SkillReposUnreadable] (the reason already logged when there is no
  /// repos.yaml).
  List<String> query(
    String query, {
    List<String>? kinds,
    bool allHosts = false,
    bool allWorkspaces = false,
  }) {
    if (!File(_manifest).existsSync()) {
      log.error('repos_lib: no repos.yaml at the root $root');
      throw const SkillReposUnreadable(null);
    }
    try {
      return SkillReposQuery(
        manifestFile: _manifest,
        root: root,
        host: host,
        kinds: kinds,
        allHosts: allHosts,
        allWorkspaces: allWorkspaces,
      ).run(query);
    } on ReposManifestException catch (e) {
      throw SkillReposUnreadable('$e');
    } on FileSystemException catch (e) {
      throw SkillReposUnreadable(e.message);
    }
  }

  /// `each_repo [--kind k,...] [--all-hosts]`: this host's entries, deepest
  /// first (an absent workspace never listed).
  List<SkillRepoRow> eachRepo({List<String>? kinds, bool allHosts = false}) => [
    for (final l in query('entries', kinds: kinds, allHosts: allHosts))
      if (l.isNotEmpty) SkillRepoRow.parse(l),
  ];

  /// `_tom_repos_py root-branch || echo main`.
  String rootBranch() {
    try {
      final b = query('root-branch').firstOrNull ?? '';
      return b.isEmpty ? 'main' : b;
    } on SkillReposUnreadable {
      return 'main';
    }
  }

  /// `_tom_repos_py root-url || true`.
  String rootUrl() {
    try {
      return query('root-url').firstOrNull ?? '';
    } on SkillReposUnreadable {
      return '';
    }
  }

  /// `_tom_repo_row <abs or rel path>`: the entry's row (of any host), null
  /// when the path is no entry.
  SkillRepoRow? repoRow(String path) {
    final bare = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final want = bare.startsWith('$root/')
        ? bare.substring(root.length + 1)
        : bare;
    final List<SkillRepoRow> rows;
    try {
      rows = eachRepo(allHosts: true);
    } on SkillReposUnreadable {
      return null;
    }
    for (final r in rows) {
      if (r.rel == want || r.abs == bare) return r;
    }
    return null;
  }

  /// `tom_repo_branch <path>`: the branch the entry follows; null for no
  /// entry and for an upstream.
  String? repoBranch(String path) => repoRow(path)?.branch;

  /// `tom_unknown_nested_repos`: every repository under the root that is no
  /// entry of repos.yaml.
  List<String> unknownNestedRepos() {
    try {
      return query('unknown');
    } on SkillReposUnreadable {
      return const [];
    }
  }

  /// `tom_workspace_presence`: every workspace entry, `(rel, present)`,
  /// deepest first.
  List<({String rel, bool present})> workspacePresence() {
    try {
      return [
        for (final l in query('workspaces'))
          if (l.isNotEmpty)
            (rel: l.split('\t')[1], present: l.split('\t')[2] == 'present'),
      ];
    } on SkillReposUnreadable {
      return const [];
    }
  }

  /// `tom_log_workspaces <skill>`: one info line naming the workspaces this
  /// host has and those it has not; nothing without workspaces.
  void logWorkspaces(String skill) {
    final rows = workspacePresence();
    if (rows.isEmpty) return;
    final on = [
      for (final r in rows)
        if (r.present) r.rel,
    ];
    final off = [
      for (final r in rows)
        if (!r.present) r.rel,
    ];
    final h = reposHost;
    log.info(
      '$skill: workspaces on $h: ${on.isEmpty ? '(none)' : on.join(', ')}'
      '${off.isEmpty ? '' : '; not on $h: ${off.join(', ')}'}',
    );
  }

  /// `_tom_in_absent_workspace <rel>`.
  bool _inAbsentWorkspace(String want) => workspacePresence().any(
    (w) => !w.present && (want == w.rel || want.startsWith('${w.rel}/')),
  );

  static bool _exists(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  /// Whether [abs] is taken by something that is no empty folder (the
  /// scripts' `[[ -e || -L ]] && { [[ ! -d || -L ]] || [[ -n $(ls -A) ]] }`).
  static bool _taken(String abs) {
    if (!_exists(abs)) return false;
    if (FileSystemEntity.isLinkSync(abs) ||
        !FileSystemEntity.isDirectorySync(abs)) {
      return true;
    }
    return Directory(abs).listSync().isNotEmpty;
  }

  Future<bool> _mkdirP(String dir) => log.run(['mkdir', '-p', dir], () async {
    Directory(dir).createSync(recursive: true);
    return true;
  });

  Future<bool> _clone(List<String> args) =>
      log.runProcess('git', args, environment: environment);

  /// `tom_workspace_clone <rel>`: clones a workspace entry that is not on
  /// this host, on its branch; `true` when it is there afterwards.
  Future<bool> workspaceClone(String rel) async {
    final want = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
    SkillRepoRow? row;
    try {
      for (final l in query(
        'entries',
        kinds: const ['workspace'],
        allHosts: true,
        allWorkspaces: true,
      )) {
        final r = SkillRepoRow.parse(l);
        if (r.rel == want) {
          row = r;
          break;
        }
      }
    } on SkillReposUnreadable {
      row = null;
    }
    if (row == null) {
      log.error(
        'tom_workspace_clone: $want is no workspace entry of repos.yaml',
      );
      return false;
    }
    if (File(p.join(row.abs, '.git')).existsSync() ||
        Directory(p.join(row.abs, '.git')).existsSync()) {
      return true;
    }
    if (_taken(row.abs)) {
      log.error(
        'tom_workspace_clone: ${row.rel} exists and is no clone - not touched',
      );
      return false;
    }
    log.info('  (${row.rel}) workspace not on this host: cloning ${row.url}');
    if (!await _mkdirP(p.dirname(row.abs))) return false;
    return _clone([
      'clone',
      '--quiet',
      '--branch',
      '${row.branch}',
      row.url,
      row.abs,
    ]);
  }

  /// `tom_repo_present_or_clone <path>`: present — nothing; moved — the
  /// unknown clone whose origin is the entry's url is moved to its path;
  /// missing — cloned on its branch (an upstream detached at its pin); in an
  /// absent workspace — nothing. `false` for no entry, a place taken by
  /// something that is no clone, two candidates, or a git failure.
  Future<bool> repoPresentOrClone(String path) async {
    var want = path;
    if (want.startsWith('$root/')) want = want.substring(root.length + 1);
    final bare = want.endsWith('/') ? want.substring(0, want.length - 1) : want;
    if (_inAbsentWorkspace(bare)) {
      log.info(
        '  ($want) in a workspace that is not on this host - not cloned (presence decides)',
      );
      return true;
    }
    final row = repoRow(path);
    if (row == null) {
      log.error('tom_repo_present_or_clone: $path is no entry of repos.yaml');
      return false;
    }
    if (row.cloned) return true;
    if (_taken(row.abs)) {
      log.error(
        'tom_repo_present_or_clone: ${row.rel} exists and is no clone - not touched',
      );
      return false;
    }
    String? moved;
    for (final cand in unknownNestedRepos()) {
      if (cand.isEmpty) continue;
      final origin = await git.at(p.join(root, cand)).originUrl();
      if (!skillSameUrl(origin, row.url)) continue;
      if (moved != null) {
        log.error(
          'tom_repo_present_or_clone: ${row.rel}: two unknown clones of '
          '${row.url} ($moved, $cand) - not moved; remove one',
        );
        return false;
      }
      moved = cand;
    }
    if (moved != null) return _move(row, moved);
    log.info('  (${row.rel}) not cloned: cloning ${row.url}');
    if (!await _mkdirP(p.dirname(row.abs))) return false;
    if (row.kind == 'upstream') {
      if (!await _clone([
        'clone',
        '--quiet',
        '--no-checkout',
        row.url,
        row.abs,
      ])) {
        return false;
      }
      return git.tomRun(row.abs, [
        'checkout',
        '--quiet',
        '--detach',
        '${row.pin}',
      ]);
    }
    if (row.kind == 'binaries') {
      // Only the newest binaries (diskcare3): depth 1, from a file:// URL
      // when origin is a local path; origin stays the url repos.yaml names.
      if (!await _clone([
        'clone',
        '--quiet',
        '--depth',
        '$binariesCloneDepth',
        '--branch',
        '${row.branch}',
        binariesDepthUrl(row.url),
        row.abs,
      ])) {
        return false;
      }
      return git.tomRun(row.abs, ['remote', 'set-url', 'origin', row.url]);
    }
    return _clone([
      'clone',
      '--quiet',
      '--branch',
      '${row.branch}',
      row.url,
      row.abs,
    ]);
  }

  Future<bool> _move(SkillRepoRow row, String moved) async {
    log.info(
      '  (${row.rel}) moved in repos.yaml: the clone at $moved goes to ${row.rel}',
    );
    if (FileSystemEntity.isDirectorySync(row.abs) &&
        !await log.run(['rmdir', row.abs], () async {
          try {
            Directory(row.abs).deleteSync();
            return true;
          } on FileSystemException catch (e) {
            log.err.writeln(
              'rmdir: ${row.abs}: ${e.osError?.message ?? e.message}',
            );
            return false;
          }
        })) {
      return false;
    }
    if (!await _mkdirP(p.dirname(row.abs))) return false;
    final from = p.join(root, moved);
    return log.run(['mv', from, row.abs], () async {
      try {
        Directory(from).renameSync(row.abs);
        return true;
      } on FileSystemException catch (e) {
        log.err.writeln('mv: $from: ${e.osError?.message ?? e.message}');
        return false;
      }
    });
  }

  /// `tom_ensure_on_manifest_branch <path>`: HEAD the attached branch of its
  /// entry without losing a commit — code, ai and binaries as
  /// [SkillGit.ensureOnBranch]; a fork only fast-forwarded (refused when
  /// diverged); an upstream left at its pin. `false` for no entry or no
  /// clone, and for a refused fork.
  Future<bool> ensureOnManifestBranch(String path) async {
    final row = repoRow(path);
    if (row == null) {
      log.error(
        'tom_ensure_on_manifest_branch: $path is no entry of repos.yaml',
      );
      return false;
    }
    if (row.kind == 'upstream') return true;
    final g = git.at(row.abs);
    if (!await g.ok(['rev-parse', '--git-dir'])) {
      log.error('tom_ensure_on_manifest_branch: ${row.rel} is not cloned');
      return false;
    }
    final branch = row.branch ?? 'main';
    if (row.kind != 'fork') return git.ensureOnBranch(row.abs, branch);
    return _forkOnBranch(row, branch);
  }

  Future<bool> _forkOnBranch(SkillRepoRow row, String branch) async {
    final g = git.at(row.abs);
    final sym = await g.run(['symbolic-ref', '-q', '--short', 'HEAD']);
    final cur = sym.exitCode == 0 ? '${sym.stdout}'.trim() : '';
    if (cur == branch) return true;
    final head = await g.run(['rev-parse', 'HEAD']);
    if (head.exitCode != 0) return false;
    final c = '${head.stdout}'.trim();
    Future<bool> checkout(List<String> args) async =>
        await log.passThrough('git', [
          '-C',
          row.abs,
          'checkout',
          '--quiet',
          ...args,
        ], environment: environment) ==
        0;
    if (!await g.hasRef('refs/heads/$branch')) {
      final remote = 'refs/remotes/origin/$branch';
      if (await g.hasRef(remote) &&
          !await g.contains(remote, c) &&
          !await g.contains(c, remote)) {
        log.error(
          'tom_ensure_on_manifest_branch: ${row.rel} (fork) is at $c, which has '
          'diverged from origin/$branch - not attached; a fork is only fast-forwarded',
        );
        return false;
      }
      if (cur.isNotEmpty) {
        log.error(
          "tom_ensure_on_manifest_branch: ${row.rel} (fork) is on '$cur', "
          "repos.yaml says '$branch', and there is no local '$branch' - not switched",
        );
        return false;
      }
      return checkout(['-B', branch, c]);
    }
    final b = await g.out(['rev-parse', 'refs/heads/$branch']);
    if (cur.isNotEmpty) return checkout([branch]);
    if (b == c || await g.contains(c, b)) return checkout([branch]);
    if (await g.contains(b, c)) return checkout(['-B', branch, c]);
    log.error(
      'tom_ensure_on_manifest_branch: ${row.rel} (fork) is detached at $c, which '
      "has diverged from '$branch' ($b) - not attached; a fork is only fast-forwarded",
    );
    return false;
  }

  /// `tom_commit_resolving_locks <skill>`: the lock safety net, run before
  /// the check for uncommitted work — buildkit's `:locks --commit-dirty`
  /// commits every modified tracked application lock whose `pub get
  /// --enforce-lockfile` passes as `Locks: refresh (host)`; each commit
  /// is logged and kept in [lockCommits], each failing lock named. Nothing
  /// else is committed. Never fails.
  Future<void> commitResolvingLocks(String skill) async {
    final lines = StringBuffer();
    try {
      await LocksExecutor(
        out: lines,
        runner: locksRunner,
      ).executeWithoutTraversal(
        CliArgs(
          root: root,
          dryRun: log.dryRun,
          commandArgs: {
            locksCommandName: PerCommandArgs(
              commandName: locksCommandName,
              options: {'commit-dirty': true, 'host': reposHost},
            ),
          },
        ),
      );
    } on Object {
      return; // `2>/dev/null`, always 0
    }
    for (final line in '$lines'.split('\n')) {
      final space = line.indexOf(' ');
      if (space < 0) continue;
      final f = line.substring(space + 1).split('\t');
      String at(int i) => i < f.length ? f[i] : '';
      switch (line.substring(0, space)) {
        case 'LOCKCOMMIT':
          lockCommits.add((repository: at(0), sha: at(1), packages: at(2)));
          log.info(
            '$skill: Locks: refresh ($reposHost) committed in ${at(0)} (${at(1)}): ${at(2)}',
          );
        case 'WOULDCOMMIT':
          log.info(
            '$skill: DRY-RUN - would commit Locks: refresh ($reposHost) in ${at(0)}: ${at(2)}',
          );
        case 'LOCKHELD':
          log.warn(
            '$skill: ${at(0)}/${at(1)} goes with its uncommitted pubspec.yaml - it stays uncommitted work (${at(2)})',
          );
        case 'LOCKFAIL':
          log.warn(
            '$skill: ${at(0)}/${at(1)} does not resolve - it stays uncommitted work (${at(2)})',
          );
      }
    }
  }

  /// `tom_lock_commits_report <skill>`: the lock commits of this run per
  /// repository; nothing when there were none.
  void lockCommitsReport(String skill) {
    if (lockCommits.isEmpty) return;
    log.info('$skill: lock commits (Locks: refresh), per repository:');
    for (final c in lockCommits) {
      log.info('    ${c.repository} ${c.sha} (${c.packages})');
    }
  }

  /// Whether both generated-file merge drivers are registered in the
  /// global configuration.
  Future<bool> mergeDriversRegistered() async {
    final g = git.at(root);
    return await g.ok([
          'config',
          '--global',
          '--get',
          'merge.generated-newer-wins.driver',
        ]) &&
        await g.ok([
          'config',
          '--global',
          '--get',
          'merge.pubspec-lock-last-changed.driver',
        ]);
  }

  /// `tom_register_generated_merge_driver`: registers
  /// `generated-newer-wins` and `pubspec-lock-last-changed` in the global
  /// configuration, run through buildkit (`:merge-driver`; [buildkit], else
  /// the running buildkit, else the PATH's), and binds the generated files to
  /// them through the global `core.attributesFile` (the skills'
  /// `tom_generated.gitattributes`); `false` when a file is missing or git
  /// config fails. A buildkit that does not know the drivers yet (before
  /// 1.103.0) leaves them to the skills' Python drivers, as the bash library
  /// does, so a host keeps one set whichever tool runs.
  Future<bool> registerGeneratedMergeDriver({String? buildkit}) async {
    final drivers = p.join(skillsLib, 'merge_drivers');
    final attrSrc = p.join(drivers, 'tom_generated.gitattributes');
    final g = git.at(root);
    Future<bool> set(String key, String value) =>
        g.ok(['config', '--global', key, value]);
    const l1 = [generatedNewerWins, pubspecLockLastChanged];
    final bk = resolveBuildkit(given: buildkit, environment: environment);
    if (File(attrSrc).existsSync() &&
        bk != null &&
        buildkitKnowsMergeDrivers(bk, l1, environment: environment)) {
      final problem = registerMergeDrivers(bk, l1, environment: environment);
      if (problem != null) {
        log.warn(problem);
        return false;
      }
      return set('core.attributesFile', _native(attrSrc));
    }
    return _registerPythonL1(drivers, attrSrc, set);
  }

  /// The L1 drivers as the skills' Python scripts, for a host whose
  /// buildkit predates them (the former registration, unchanged).
  Future<bool> _registerPythonL1(
    String drivers,
    String attrSrc,
    Future<bool> Function(String, String) set,
  ) async {
    final driverSrc = p.join(drivers, 'tom_generated_newer_wins.py');
    if (!File(driverSrc).existsSync()) {
      log.warn(
        "merge driver source missing: $driverSrc — cannot register 'generated-newer-wins'",
      );
      return false;
    }
    if (!File(attrSrc).existsSync()) {
      log.warn(
        "merge driver attributes file missing: $attrSrc — cannot bind 'generated-newer-wins'",
      );
      return false;
    }
    final py = Platform.isWindows ? 'py -3' : 'python3';
    if (!await set(
          'merge.generated-newer-wins.name',
          l1MergeDriverTitles[generatedNewerWins]!,
        ) ||
        !await set(
          'merge.generated-newer-wins.driver',
          '$py "${_native(driverSrc)}" %O %A %B %L %P',
        ) ||
        !await set('core.attributesFile', _native(attrSrc))) {
      return false;
    }
    final lockSrc = p.join(drivers, 'tom_pubspec_lock_last_changed.py');
    if (!File(lockSrc).existsSync()) {
      log.warn(
        "merge driver source missing: $lockSrc — cannot register 'pubspec-lock-last-changed'",
      );
      return false;
    }
    return await set(
          'merge.pubspec-lock-last-changed.name',
          l1MergeDriverTitles[pubspecLockLastChanged]!,
        ) &&
        await set(
          'merge.pubspec-lock-last-changed.driver',
          '$py "${_native(lockSrc)}" %O %A %B %L %P',
        );
  }

  static String _native(String path) =>
      Platform.isWindows ? path.replaceAll(r'\', '/') : path;
}
