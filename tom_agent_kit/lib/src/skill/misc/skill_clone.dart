/// `tom_clone` (`.claude/skills/tom_clone/tom_clone.sh`): a new machine's
/// tree of independent clones set up from repos.yaml.
///
/// 1. A target that exists with content is refused (an empty folder is
///    fine), and so is a target in a `…_wsnew` test folder without that
///    folder's `GIT_CONFIG_GLOBAL`.
/// 2. The root is cloned (`--url`) and put on repos.yaml's `root:` branch;
///    this machine is `--host` (written to `.tom/machine_id`, ignored in the
///    clone), else `TOM_REPOS_HOST`, else the host `.tom/fleet.yaml` finds.
/// 3. The workspaces, round by round; then `tom_binaries` (it carries the
///    setup tool), the entries whose folders hold it first.
/// 4. Every other entry: `tom_binaries/tom/<platform>/wssetup`, or entry by
///    entry without one (named).
/// 5. The `_ai` clone, the plain AI-state clones, the links, the
///    repo-based quests `--workspace` picks; the merge drivers and hooks.
/// 6. The report: every entry for this host cloned or not, and the last 15
///    lines of `tom_repos --check` on the new tree.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../ai/ai_merge_drivers.dart';
import '../ai/ai_paths.dart';
import '../ai/ai_quests_walk.dart';
import '../ai/ai_todo_corpus.dart';
import '../code/skill_git.dart';
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart';
import '../skill_fleet.dart';
import '../skill_repos.dart';
import 'misc_support.dart';

/// The skill's name in its messages.
const skillCloneName = 'tom_clone';

/// The usage line of `tom_clone`.
const skillCloneUsage =
    'usage: tom_clone <target-dir> --url <root url> [--host <id>] '
    '[--only <path>]... [--workspace <name>]';

/// What one `tom_clone` run is given.
typedef SkillCloneRequest = ({
  String target,
  String url,
  String? host,
  List<String> only,
  String? workspace,
});

/// One run of `tom_clone`.
class SkillClone {
  SkillClone({
    required this.request,
    required this.log,
    required this.environment,
    this.skillsLib,
    this.hostname,
    ({String platform, String exe})? platform,
    bool platformGiven = false,
  }) : _platform = platformGiven ? platform : miscWssetupPlatform();

  final SkillCloneRequest request;
  final SkillLog log;

  /// The environment the run starts with (git's configuration).
  final Map<String, String> environment;

  /// The skills' library (the merge drivers, the `_ai` probe); default the
  /// new tree's `.claude/skills/_lib`.
  final String? skillsLib;

  /// This machine's host name for the fleet setup (tests).
  final String? hostname;

  final ({String platform, String exe})? _platform;

  final _failed = <String>[];

  void _fail(String what) {
    _failed.add(what);
    log.error('  $what');
  }

  /// The skill after its argument check: 0 complete, 1 a failure (named),
  /// 2 a refusal.
  Future<int> run() async {
    final target = _refuseOrPlace();
    if (target == null) return 2;
    final env = {...environment, 'TOM_WS_ROOT': target};
    final guard = _guard(target, env);
    if (guard != null) {
      log.error(guard);
      return 2;
    }
    log.step(
      '$skillCloneName (1/5): cloning the root ${request.url} into $target',
    );
    if (log.dryRun) {
      log.info(_dryRunLine(target));
      return 0;
    }
    final cloned = await _cloneRoot(target, env);
    if (cloned != null) return cloned;
    final host = _host(target, env);
    if (host == null) return 2;
    env['TOM_REPOS_HOST'] = host;
    log.info('  host: $host');
    final lib = skillsLib ?? p.join(target, '.claude', 'skills', '_lib');
    final git = SkillGit(log, environment: env, root: target);
    final steps = SkillRepoSteps(
      root: target,
      host: host,
      git: git,
      environment: env,
      skillsLib: lib,
    );
    await _workspaces(steps);
    final binRel = await _binaries(steps);
    await _entries(steps, target, host, binRel);
    final paths = AiPaths(root: target, host: host, git: git);
    final drivers = AiMergeDrivers(paths, skillsLib: lib, environment: env);
    final aiRel = await _aiState(steps, paths, drivers, target);
    await _driversAndHooks(steps, drivers, git, target, aiRel);
    return _report(steps, target, host, env);
  }

  /// Step 1: the target refused when taken, else made absolute (its folder
  /// created and resolved); null after the refusal.
  String? _refuseOrPlace() {
    final t = request.target;
    if (miscExists(t) &&
        (!FileSystemEntity.isDirectorySync(t) ||
            FileSystemEntity.isLinkSync(t) ||
            miscNonEmptyDir(t))) {
      log.error(
        '$skillCloneName: $t exists and is not an empty folder - refusing '
        'to clobber it',
      );
      return null;
    }
    try {
      Directory(p.dirname(p.absolute(t))).createSync(recursive: true);
      return miscPhysical(t);
    } on FileSystemException {
      return null;
    }
  }

  /// The test-tree guard for the tree about to be made; null when it may
  /// be made.
  String? _guard(String target, Map<String, String> env) {
    final parent = p.dirname(target);
    if (!p.basename(parent).endsWith('_wsnew')) return null;
    final cfg = env['GIT_CONFIG_GLOBAL'] ?? '';
    if (cfg.isNotEmpty && File(cfg).existsSync()) {
      final dir = Directory(p.dirname(cfg)).resolveSymbolicLinksSync();
      if ('$dir/'.startsWith('$parent/')) return null;
    }
    return '$skillCloneName: refused - $target is in a test folder ($parent), '
        'and GIT_CONFIG_GLOBAL (${cfg.isEmpty ? 'unset' : cfg}) is not a file '
        'inside it';
  }

  String _dryRunLine(String target) {
    final h = request.host;
    final only = request.only.join(' ');
    return 'DRY-RUN: git clone ${request.url} $target, then wssetup --tree '
        '$target${h != null && h.isNotEmpty ? ' --host $h' : ''}'
        '${only.isNotEmpty ? ' --only $only' : ''}, the _ai clone, the '
        'links, the merge drivers, the hooks';
  }

  Future<ProcessResult> _git(
    String dir,
    List<String> args,
    Map<String, String> env,
  ) => Process.run('git', args, workingDirectory: dir, environment: env);

  /// Step 2: the root cloned and on its branch, `.tom/machine_id`
  /// written; null when the run goes on, else its exit code.
  Future<int?> _cloneRoot(String target, Map<String, String> env) async {
    final clone = await Process.run('git', [
      'clone',
      '--quiet',
      request.url,
      target,
    ], environment: env);
    log.err.write(clone.stderr);
    if (clone.exitCode != 0) {
      log.error('$skillCloneName: the root could not be cloned');
      return 1;
    }
    if (!File(p.join(target, 'repos.yaml')).existsSync()) {
      log.error(
        '$skillCloneName: the root has no repos.yaml - not a tree of '
        'independent clones (use tom_clone)',
      );
      return 1;
    }
    await _rootBranch(target, env);
    final h = request.host;
    if (h != null && h.isNotEmpty) {
      Directory(p.join(target, '.tom')).createSync(recursive: true);
      File(p.join(target, '.tom', 'machine_id')).writeAsStringSync('$h\n');
      final ignored = await _git(target, [
        'check-ignore',
        '-q',
        '.tom/machine_id',
      ], env);
      if (ignored.exitCode != 0) {
        File(
          p.join(target, '.git', 'info', 'exclude'),
        ).writeAsStringSync('/.tom/machine_id\n', mode: FileMode.append);
      }
    }
    return null;
  }

  Future<void> _rootBranch(String target, Map<String, String> env) async {
    String branch;
    try {
      branch =
          SkillReposQuery(
            manifestFile: p.join(target, 'repos.yaml'),
            root: target,
          ).run('root-branch').firstOrNull ??
          '';
    } on Object {
      branch = '';
    }
    if (branch.isEmpty) return;
    final cur = await _git(target, [
      'symbolic-ref',
      '-q',
      '--short',
      'HEAD',
    ], env);
    if ('${cur.stdout}'.trim() == branch) return;
    if ((await _git(target, ['checkout', '--quiet', branch], env)).exitCode ==
        0) {
      return;
    }
    final b = await _git(target, [
      'checkout',
      '--quiet',
      '-b',
      branch,
      'origin/$branch',
    ], env);
    log.err.write(b.stderr);
    if (b.exitCode != 0) {
      _fail(".: could not switch to the root branch '$branch'");
    }
  }

  /// This machine's id; null after the lines saying why it is unknown.
  String? _host(String target, Map<String, String> env) {
    final given = request.host;
    if (given != null && given.isNotEmpty) return given;
    final fromEnv = environment['TOM_REPOS_HOST'] ?? '';
    if (fromEnv.isNotEmpty) return fromEnv;
    try {
      return fleetMachine(target, hostname: hostname);
    } on FleetSetupMissing catch (e) {
      log.error(
        '$skillCloneName: the root is cloned at $target, but this machine '
        'cannot be named: ${e.message}',
      );
      log.error(
        '  give it with --host <id> (delete $target first), or add this '
        "machine to the root's",
      );
      log.error(
        '  .tom/fleet.yaml with /tom_setup_workspace on a machine that has '
        'the tree, push, and clone again.',
      );
      return null;
    }
  }

  /// Step 3: the absent workspaces, shallowest first, round by round.
  Future<void> _workspaces(SkillRepoSteps steps) async {
    log.step(
      '$skillCloneName (2/5): the workspaces (each lists the entries below '
      'it in its own repos.yaml)',
    );
    for (var round = 1; round <= 5; round++) {
      final absent = [
        for (final w in steps.workspacePresence())
          if (!w.present) w.rel,
      ]..sort(_byLengthThenText);
      if (absent.isEmpty) break;
      for (final w in absent) {
        if (w.isEmpty) continue;
        if (!await steps.workspaceClone(w)) {
          _fail('$w: the workspace could not be cloned');
        }
      }
      if (log.dryRun) break;
    }
    steps.logWorkspaces(skillCloneName);
  }

  /// `awk '{ print length($0) "\t" $0 }' | sort -n | cut -f2`.
  static int _byLengthThenText(String a, String b) {
    final c = a.length.compareTo(b.length);
    return c != 0 ? c : '${a.length}\t$a'.compareTo('${b.length}\t$b');
  }

  /// Step 3b: `tom_binaries`, the entries enclosing it first; its path.
  Future<String?> _binaries(SkillRepoSteps steps) async {
    log.step('$skillCloneName (2/5): tom_binaries (it carries the setup tool)');
    final String? binRel;
    try {
      binRel = steps
          .eachRepo(kinds: const ['binaries'], allHosts: true)
          .firstOrNull
          ?.rel;
    } on SkillReposUnreadable {
      return null;
    }
    if (binRel == null || binRel.isEmpty) return binRel;
    for (final r in _topDown(steps)) {
      if (r.rel.isEmpty || !binRel.startsWith('${r.rel}/')) continue;
      if (!await steps.repoPresentOrClone(r.rel)) {
        _fail('${r.rel}: could not be cloned');
      }
    }
    if (!await steps.repoPresentOrClone(binRel)) {
      _fail('$binRel: could not be cloned');
    }
    return binRel;
  }

  /// `each_repo [--kind ...]` read top-down (the parents first).
  List<SkillRepoRow> _topDown(SkillRepoSteps steps, {List<String>? kinds}) {
    try {
      return steps.eachRepo(kinds: kinds).reversed.toList();
    } on SkillReposUnreadable {
      return const [];
    }
  }

  /// Step 4: every other entry, by wssetup or one by one.
  Future<void> _entries(
    SkillRepoSteps steps,
    String target,
    String host,
    String? binRel,
  ) async {
    log.step('$skillCloneName (3/5): every entry for $host (wssetup)');
    final plat = _platform;
    final ws = plat == null || binRel == null || binRel.isEmpty
        ? null
        : '$target/$binRel/tom/${plat.platform}/${plat.exe}';
    final onlyArgs = [for (final o in request.only) '--only=$o'];
    if (ws != null && _executable(ws)) {
      log.info('  $ws --tree=$target --host=$host ${onlyArgs.join(' ')}');
      final code = await log.passThrough(ws, [
        '--tree=$target',
        '--host=$host',
        ...onlyArgs,
      ], environment: steps.environment);
      if (code != 0) _fail('wssetup: a clone failed (see its output above)');
      return;
    }
    log.warn(
      '  no wssetup for this platform (${plat?.platform ?? 'unknown'}) in '
      'tom_binaries - cloning entry by entry',
    );
    for (final r in _topDown(
      steps,
      kinds: const ['code', 'fork', 'upstream', 'binaries'],
    )) {
      if (r.abs.isEmpty || r.kind == 'ai') continue;
      if (!await steps.repoPresentOrClone(r.rel)) {
        _fail('${r.rel}: could not be cloned');
      }
    }
    for (final o in request.only) {
      if (!await steps.repoPresentOrClone(o)) _fail('$o: could not be cloned');
    }
  }

  static bool _executable(String path) {
    final f = File(path);
    if (!f.existsSync()) return false;
    if (Platform.isWindows) return true;
    return f.statSync().mode & 0x49 != 0;
  }

  /// Step 5: `_ai`, the plain AI-state clones, the links, the quests; the
  /// `_ai` entry's path.
  Future<String?> _aiState(
    SkillRepoSteps steps,
    AiPaths paths,
    AiMergeDrivers drivers,
    String target,
  ) async {
    log.step(
      '$skillCloneName (4/5): the _ai clone, the other AI-state clones, the '
      'links and the repo-based quests',
    );
    final aiRel = _aiRel(steps);
    if (aiRel != null && !await steps.repoPresentOrClone(aiRel)) {
      _fail('$aiRel: could not be cloned');
    }
    for (final c in paths.eachAiPlain() ?? const <AiPlainClone>[]) {
      if (c.rel.isEmpty) continue;
      if (!await steps.repoPresentOrClone(c.rel)) {
        _fail('${c.rel}: could not be cloned');
      }
    }
    await _links(steps, paths);
    if (aiRel != null && miscExists(p.join(target, aiRel, '.git'))) {
      final walk = AiQuestsWalk(paths, drivers, hostname: hostname);
      for (final q
          in walk.eachAiQuest(
                which: AiQuestWhich.missing,
                workspace: request.workspace,
              ) ??
              const <AiQuestCheckout>[]) {
        if (q.id.isEmpty) continue;
        if (!await walk.questAdd(q)) {
          _fail('quest ${q.id}: could not be set up (${q.type}, ${q.url})');
        }
      }
    }
    return aiRel;
  }

  String? _aiRel(SkillRepoSteps steps) {
    try {
      for (final r in steps.eachRepo(kinds: const ['ai'])) {
        if (r.rel.split('/').last == '_ai') return r.rel;
      }
    } on SkillReposUnreadable {
      return null;
    }
    return null;
  }

  Future<void> _links(SkillRepoSteps steps, AiPaths paths) async {
    final List<String> rows;
    try {
      rows = steps.query('links');
    } on SkillReposUnreadable {
      return;
    }
    for (final row in rows) {
      final f = miscReadTabs(row, 3);
      if (f[0].isEmpty) continue;
      if (await paths.ensureAiLink(f[0], f[2])) {
        log.info('  link: ${f[1]} -> ${f[2]}');
      } else {
        _fail('${f[1]}: the link to ${f[2]} could not be created');
      }
    }
  }

  /// Step 5b: the merge drivers and every clone's hooks.
  Future<void> _driversAndHooks(
    SkillRepoSteps steps,
    AiMergeDrivers drivers,
    SkillGit git,
    String target,
    String? aiRel,
  ) async {
    log.step('$skillCloneName (5/5): merge drivers and hooks');
    if (!await steps.registerGeneratedMergeDriver()) {
      _fail('the generated-file merge drivers could not be registered');
    }
    if (aiRel != null && !await drivers.check()) {
      _fail(
        'the _ai merge drivers do not work here yet (Node, tom_binaries) - '
        'tom_pull_ai / tom_reconcile_ai refuse to merge until they do',
      );
    }
    final silent = SkillGit(
      miscSilentLog(log),
      environment: git.environment,
      root: target,
    );
    await silent.enableRepoHooks(target);
    for (final r in _topDown(steps).reversed) {
      if (miscExists(p.join(r.abs, '.git')) && r.kind != 'upstream') {
        await silent.enableRepoHooks(r.abs);
      }
    }
    if (aiRel != null && miscExists(p.join(target, aiRel, '.git'))) {
      await AiTodoCorpus(git).enableTodoSchemaHook(p.join(target, aiRel));
    }
  }

  /// Step 6: the report and the exit code.
  int _report(
    SkillRepoSteps steps,
    String target,
    String host,
    Map<String, String> env,
  ) {
    var missing = 0;
    final rows = _topDown(steps).reversed.toList();
    for (final r in rows) {
      if (r.abs.isEmpty) continue;
      if (!miscExists(p.join(r.abs, '.git'))) {
        _fail('${r.rel} (${r.kind}): not cloned');
        missing++;
      }
    }
    log.info(
      '  ${rows.length - missing} of ${rows.length} entries for $host cloned',
    );
    _reposCheckTail(target, host);
    if (_failed.isNotEmpty) {
      log.stepDone(skillCloneName, 1, '${_failed.length} failure(s)');
      return 1;
    }
    log.stepDone(skillCloneName, 0, 'tree set up in $target');
    return 0;
  }

  /// `tom_repos.sh --check --root T --host H 2>&1 | tail -15`.
  void _reposCheckTail(String target, String host) {
    final both = StringBuffer();
    final manifest = p.join(target, 'repos.yaml');
    if (!File(manifest).existsSync()) {
      both.writeln('tom_repos: no manifest at $manifest');
    } else {
      try {
        SkillReposCheck(
          root: target,
          manifestFile: manifest,
          host: host,
          out: both,
          err: both,
        ).run();
      } on Object catch (e) {
        both.writeln('tom_repos: $e');
      }
    }
    final lines = '$both'.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    for (final l in lines.skip(lines.length > 15 ? lines.length - 15 : 0)) {
      log.out.writeln(l);
    }
  }
}
