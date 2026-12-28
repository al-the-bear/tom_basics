/// `buildkit :ws-install <url> <target>`: a new host's tree set up from the
/// root's (or a workspace's) repository, in one command (build_tom 04_wst4,
/// workspace_tooling part Bootstrap, decisions BP-5 and BP-6). A host is set up
/// with two steps typed by hand:
///
/// 1. `git clone <tom_binaries url>`;
/// 2. `<tom_binaries>/tom/<platform>/buildkit :ws-install <url> <target>`.
///
/// The run:
///
/// 1. **Prerequisites, before anything is written:** git with a user name and
///    e-mail; the URL reachable (`git ls-remote`, which proves the key or
///    token); the target empty or absent (or this tree: a re-run); the platform
///    one of the fleet's (darwin-arm64, linux-x64, win32-x64) with its folder in
///    the `tom_binaries` the command runs from; free disk space; on Windows the
///    right to create symbolic links. Node, the Dart SDK and Docker are
///    reported when missing, never a stop.
/// 2. **The root**, cloned and put on its branch; the host id in
///    `.tom/machine_id`.
/// 3. **The workspaces**, round by round.
/// 4. **`tom_binaries`**: where `repos.yaml` has the entry, a symbolic link at
///    its path to the clone the command runs from (DP-part-bootstrap-1).
/// 5. **Every other entry**, by wssetup's code in-process: code and forks on
///    their branch, upstreams at their pin, the ignore blocks.
/// 6. **The host's parts:** the `_ai` clone, the plain AI-state clones, the
///    links and the repo-based quests; every clone's `core.hooksPath`; the
///    merge drivers (`:merge-drivers --register`, and the generated-file
///    drivers as the skills register them); the skills' entry points in
///    `~/.tom/bin`; `TOM_BINARY_PATH` and the PATH block in the shell files
///    every shell reads (on Windows the user environment); `~/tac`, the folder
///    holding `tom_binaries`, when absent.
/// 7. **The report:** each entry cloned or not, each host part done or not,
///    and the tail of `:skill-repos --check`.
///
/// A re-run on the tree repairs and never pulls: what is cloned is left as it
/// is, what is missing is cloned, branches are reported, PATH, hooks, drivers
/// and entry points are written again.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../platform_utils.dart';
import '../../wssetup/wssetup.dart';
import '../merge_drivers/merge_driver_probe.dart';
import '../merge_drivers/merge_drivers.dart';
import '../skill/ai/ai_merge_drivers.dart' show AiMergeDrivers;
import '../skill/ai/ai_paths.dart';
import '../skill/ai/ai_quests_walk.dart';
import '../skill/ai/ai_todo_corpus.dart';
import '../skill/code/skill_git.dart';
import '../skill/code/skill_log.dart';
import '../skill/code/skill_repo_steps.dart';
import '../skill/skill_fleet.dart';
import '../skill/skill_repos.dart';

/// The platforms whose binaries the fleet builds (DP-part-bootstrap-2).
const wsInstallPlatforms = ['darwin-arm64', 'linux-x64', 'win32-x64'];

/// The first and last line of the PATH block in a shell file (the same
/// block `bootstrap_binaries.sh` wrote, so a re-run replaces it).
const wsInstallBlockBegin =
    '# >>> tom binaries (managed by tom_build_kit/bootstrap_binaries.sh) >>>';
const wsInstallBlockEnd = '# <<< tom binaries <<<';

/// What one run is given.
class WsInstallRequest {
  const WsInstallRequest({
    required this.url,
    required this.target,
    this.host,
    this.only = const [],
    this.workspace,
    this.dryRun = false,
    this.binaries,
    this.minFreeGb = 5,
  });

  /// The root's (or a workspace's) repository.
  final String url;

  /// The folder the tree goes into.
  final String target;

  /// This host's fleet id; default: the root's `.tom/fleet.yaml` finds it.
  final String? host;

  /// Only these entries (also on-demand ones and other hosts'), as wssetup
  /// and tom_clone take `--only`.
  final List<String> only;

  /// The repo-based quests of this workspace only.
  final String? workspace;

  final bool dryRun;

  /// The `tom_binaries` clone; default: the one this buildkit runs from.
  final String? binaries;

  /// The least free disk space at the target, in GiB.
  final int minFreeGb;
}

/// One host part's outcome in the report.
typedef WsInstallPart = ({String part, bool ok, String detail});

/// One run of `:ws-install`.
class WsInstall {
  WsInstall({
    required this.request,
    required this.log,
    Map<String, String>? environment,
    String? platform,
    this.buildkit,
    this.hostname,
    this.windows,
    this.skillsLib,
  }) : environment = environment ?? Platform.environment,
       platform = platform ?? PlatformUtils.getCurrentPlatform();

  final WsInstallRequest request;
  final SkillLog log;

  /// The environment git runs with; `HOME` is where the shell files and
  /// `~/.tom/bin` are.
  final Map<String, String> environment;

  /// This host's platform folder name.
  final String platform;

  /// The buildkit git runs for the merge drivers; default: this buildkit,
  /// else the platform folder's.
  final String? buildkit;

  /// This machine's host name for the fleet setup (tests).
  final String? hostname;

  /// Whether this is Windows (tests); default the platform's.
  final bool? windows;

  /// The skills' library (the generated-file merge drivers); default the
  /// new tree's `.claude/skills/_lib`.
  final String? skillsLib;

  bool get _windows => windows ?? Platform.isWindows;

  final _failed = <String>[];
  final _parts = <WsInstallPart>[];

  void _fail(String what) {
    _failed.add(what);
    log.error('  $what');
  }

  void _part(String part, bool ok, [String detail = '']) {
    _parts.add((part: part, ok: ok, detail: detail));
    if (!ok) _failed.add('$part${detail.isEmpty ? '' : ': $detail'}');
  }

  /// The run: 0 complete, 1 a failure (named), 2 refused before anything
  /// was written.
  Future<int> run() async {
    final target = p.normalize(p.absolute(request.target));
    final binaries = _binariesClone();
    log.step(':ws-install (1/7): prerequisites');
    final refusals = await _prerequisites(target, binaries);
    if (refusals.isNotEmpty) {
      for (final r in refusals) {
        log.error('  $r');
      }
      log.stepDone(':ws-install', 2, 'nothing written');
      return 2;
    }
    final repair = _isClone(target);
    if (request.dryRun) {
      log.info(
        'DRY-RUN: ${repair ? 'repair $target' : 'git clone ${request.url} $target'}, '
        'the workspaces, tom_binaries linked to $binaries, every entry '
        '(wssetup), the _ai clone, links and quests, hooks, merge drivers, '
        'entry points, TOM_BINARY_PATH and PATH',
      );
      return 0;
    }
    final env = {...environment, 'TOM_WS_ROOT': target};
    log.step(
      ':ws-install (2/7): the root ${repair ? '(already cloned: left as it is)' : '${request.url} into $target'}',
    );
    if (!repair && !await _cloneRoot(target, env)) {
      log.stepDone(':ws-install', 1, 'the root could not be cloned');
      return 1;
    }
    final host = _host(target);
    if (host == null) return 1;
    _writeMachineId(target, host);
    log.info('  host: $host');
    env['TOM_REPOS_HOST'] = host;
    if (!_diskOk(target, after: true)) return 1;
    final git = SkillGit(log, environment: env, root: target);
    final steps = SkillRepoSteps(
      root: target,
      host: host,
      git: git,
      environment: env,
      skillsLib: skillsLib,
    );
    await _workspaces(steps);
    _linkBinaries(steps, binaries);
    await _entries(target, host, env);
    final paths = AiPaths(root: target, host: host, git: git);
    final drivers = AiMergeDrivers(
      paths,
      skillsLib: steps.skillsLib,
      environment: env,
    );
    final aiRel = await _aiState(steps, paths, drivers, target);
    await _hooks(steps, git, target, aiRel);
    await _mergeDrivers(steps, binaries);
    _entryPoints(target);
    await _pathBlock(binaries);
    return _report(steps, target, host);
  }

  // ── prerequisites ─────────────────────────────────────────────────────

  /// The `tom_binaries` clone: given, else the one this buildkit runs from
  /// (`<tom_binaries>/tom/<platform>/buildkit`).
  String _binariesClone() {
    final given = request.binaries;
    if (given != null && given.isNotEmpty) {
      return p.normalize(p.absolute(given));
    }
    final exeDir = p.dirname(Platform.resolvedExecutable);
    return p.normalize(p.join(exeDir, '..', '..'));
  }

  Future<List<String>> _prerequisites(String target, String binaries) async {
    final out = <String>[];
    final gitVersion = await _run('git', ['--version']);
    if (gitVersion == null || gitVersion.exitCode != 0) {
      return [
        'git is not installed: install git (https://git-scm.com) and run again',
      ];
    }
    for (final key in ['user.name', 'user.email']) {
      final r = await _run('git', ['config', '--get', key]);
      if (r == null || r.exitCode != 0 || '${r.stdout}'.trim().isEmpty) {
        out.add('git has no $key: git config --global $key "<yours>"');
      }
    }
    final reach = await _run('git', [
      'ls-remote',
      '--exit-code',
      request.url,
      'HEAD',
    ]);
    if (reach == null || reach.exitCode != 0) {
      out.add(
        '${request.url} cannot be read: check the URL and your SSH key or '
        'token (git ls-remote ${request.url})',
      );
    }
    if (_isClone(target)) {
      final origin = await _run('git', [
        '-C',
        target,
        'config',
        '--get',
        'remote.origin.url',
      ]);
      if (!skillSameUrl('${origin?.stdout ?? ''}'.trim(), request.url)) {
        out.add(
          '$target is a clone of another repository '
          '(${'${origin?.stdout ?? ''}'.trim()}): give an empty or absent folder',
        );
      }
    } else if (FileSystemEntity.typeSync(target) !=
            FileSystemEntityType.notFound &&
        (!FileSystemEntity.isDirectorySync(target) ||
            Directory(target).listSync().isNotEmpty)) {
      out.add(
        '$target exists and is not empty: give an empty or absent folder',
      );
    }
    if (!wsInstallPlatforms.contains(platform)) {
      out.add(
        'this platform ($platform) has no binaries in the fleet: '
        '${wsInstallPlatforms.join(', ')}',
      );
    } else if (!Directory(p.join(binaries, 'tom', platform)).existsSync()) {
      out.add(
        'no platform folder $platform in tom_binaries ($binaries): run the '
        'buildkit of a tom_binaries clone (<tom_binaries>/tom/$platform/buildkit), '
        'or give --binaries',
      );
    } else if (!_isClone(binaries)) {
      out.add('$binaries is no clone of tom_binaries');
    }
    if (_windows && !_canSymlink()) {
      out.add(
        'this Windows account may not create symbolic links: turn on '
        'Developer Mode (Settings, For developers) or run as administrator',
      );
    }
    if (!_diskOk(target, after: false)) {
      out.add('less than ${request.minFreeGb} GiB free at $target');
    }
    for (final (tool, why) in [
      ('node', 'the VS Code extension and markdownlint'),
      ('dart', 'building and testing the Dart packages'),
      ('docker', 'the test profiles with services'),
    ]) {
      final r = await _run(tool, ['--version']);
      if (r == null || r.exitCode != 0) {
        log.warn(
          '  $tool is not installed (needed for $why); the install goes on',
        );
      }
    }
    return out;
  }

  Future<ProcessResult?> _run(String exe, List<String> args) async {
    try {
      return await Process.run(exe, args, environment: environment);
    } on ProcessException {
      return null;
    }
  }

  bool _canSymlink() {
    final dir = Directory.systemTemp.createTempSync('ws_install_link_');
    try {
      Link(p.join(dir.path, 'l')).createSync(dir.path);
      return true;
    } on FileSystemException {
      return false;
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  /// Free space at the target (or its nearest existing parent) against
  /// [WsInstallRequest.minFreeGb]; `repos.yaml` estimates no sizes, so the
  /// check after the root's clone uses the same floor.
  bool _diskOk(String target, {required bool after}) {
    var dir = target;
    while (!Directory(dir).existsSync() && p.dirname(dir) != dir) {
      dir = p.dirname(dir);
    }
    final free = _freeGb(dir);
    if (free == null) return true;
    if (after && free < request.minFreeGb) {
      _fail(
        'less than ${request.minFreeGb} GiB free at $target after the root ($free GiB)',
      );
      log.stepDone(':ws-install', 1, 'not enough disk space');
      return false;
    }
    return free >= request.minFreeGb;
  }

  int? _freeGb(String dir) {
    try {
      if (_windows) {
        final r = Process.runSync('powershell', [
          '-NoProfile',
          '-Command',
          "(Get-Item '$dir').PSDrive.Free",
        ]);
        final bytes = int.tryParse('${r.stdout}'.trim());
        return bytes == null ? null : bytes ~/ (1 << 30);
      }
      final r = Process.runSync('df', ['-Pk', dir]);
      final lines = '${r.stdout}'.trim().split('\n');
      if (r.exitCode != 0 || lines.length < 2) return null;
      final kb = int.tryParse(lines.last.split(RegExp(r'\s+'))[3]);
      return kb == null ? null : kb ~/ (1 << 20);
    } on ProcessException {
      return null;
    }
  }

  bool _isClone(String dir) =>
      FileSystemEntity.typeSync(p.join(dir, '.git')) !=
      FileSystemEntityType.notFound;

  // ── the root ──────────────────────────────────────────────────────────

  Future<bool> _cloneRoot(String target, Map<String, String> env) async {
    Directory(p.dirname(target)).createSync(recursive: true);
    final clone = await Process.run('git', [
      'clone',
      '--quiet',
      request.url,
      target,
    ], environment: env);
    log.err.write(clone.stderr);
    if (clone.exitCode != 0) {
      _fail('the root could not be cloned');
      return false;
    }
    if (!File(p.join(target, 'repos.yaml')).existsSync()) {
      _fail('the repository has no repos.yaml: not the root of a tree');
      return false;
    }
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
    if (branch.isNotEmpty) {
      final cur = await Process.run('git', [
        '-C',
        target,
        'symbolic-ref',
        '-q',
        '--short',
        'HEAD',
      ], environment: env);
      if ('${cur.stdout}'.trim() != branch) {
        final co = await Process.run('git', [
          '-C',
          target,
          'checkout',
          '--quiet',
          branch,
        ], environment: env);
        if (co.exitCode != 0) {
          _fail(".: could not switch to the root branch '$branch'");
        }
      }
    }
    return true;
  }

  String? _host(String target) {
    final given = request.host;
    if (given != null && given.isNotEmpty) return given;
    try {
      return fleetMachine(target, hostname: hostname);
    } on FleetSetupMissing catch (e) {
      _fail('this machine cannot be named: ${e.message} - give --host <id>');
      log.stepDone(':ws-install', 1, 'no host id');
      return null;
    }
  }

  void _writeMachineId(String target, String host) {
    final file = File(p.join(target, '.tom', 'machine_id'));
    if (file.existsSync() && file.readAsStringSync().trim() == host) return;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('$host\n');
    final ignored = Process.runSync('git', [
      '-C',
      target,
      'check-ignore',
      '-q',
      '.tom/machine_id',
    ], environment: environment);
    if (ignored.exitCode != 0) {
      File(
        p.join(target, '.git', 'info', 'exclude'),
      ).writeAsStringSync('/.tom/machine_id\n', mode: FileMode.append);
    }
  }

  // ── the workspaces, tom_binaries, the entries ─────────────────────────

  Future<void> _workspaces(SkillRepoSteps steps) async {
    log.step(':ws-install (3/7): the workspaces');
    for (var round = 1; round <= 5; round++) {
      final absent = [
        for (final w in steps.workspacePresence())
          if (!w.present && w.rel.isNotEmpty) w.rel,
      ]..sort((a, b) => a.length.compareTo(b.length));
      if (absent.isEmpty) break;
      var progress = false;
      for (final w in absent) {
        if (await steps.workspaceClone(w)) {
          progress = true;
        } else {
          _fail('$w: the workspace could not be cloned');
        }
      }
      if (!progress) break;
    }
    steps.logWorkspaces(':ws-install');
  }

  /// Step 4: `tom_binaries` at its path, a link to the clone the command
  /// runs from; nothing when `repos.yaml` has no such entry.
  void _linkBinaries(SkillRepoSteps steps, String binaries) {
    log.step(':ws-install (4/7): tom_binaries');
    String? rel;
    try {
      rel = steps
          .eachRepo(kinds: const ['binaries'], allHosts: true)
          .firstOrNull
          ?.rel;
    } on SkillReposUnreadable {
      rel = null;
    }
    if (rel == null || rel.isEmpty) {
      log.info('  repos.yaml has no tom_binaries entry: nothing linked');
      return;
    }
    final at = p.join(steps.root, p.joinAll(rel.split('/')));
    _tacLink(p.dirname(at));
    final link = Link(at);
    final real = Directory(binaries).resolveSymbolicLinksSync();
    if (link.existsSync()) {
      final ok = Directory(at).resolveSymbolicLinksSync() == real;
      _part(
        'tom_binaries link',
        ok,
        ok
            ? '$rel -> $binaries'
            : '$rel links elsewhere (${link.targetSync()})',
      );
      return;
    }
    if (FileSystemEntity.typeSync(at) != FileSystemEntityType.notFound) {
      final same = Directory(at).resolveSymbolicLinksSync() == real;
      _part(
        'tom_binaries link',
        true,
        same
            ? '$rel is the clone this buildkit runs from'
            : '$rel is a clone of its own: left as it is',
      );
      return;
    }
    try {
      Directory(p.dirname(at)).createSync(recursive: true);
      link.createSync(binaries);
      log.info('  link: $rel -> $binaries');
      _part('tom_binaries link', true, '$rel -> $binaries');
    } on FileSystemException catch (e) {
      _part('tom_binaries link', false, '$rel: ${e.message}');
    }
  }

  /// `~/tac`: the folder holding `tom_binaries` (the agent container), where
  /// `build_binaries.sh` and `buildkit_master.yaml`'s required environment
  /// look; made when absent (bootstrap_binaries.sh made it before), else
  /// left as it is.
  void _tacLink(String folder) {
    final home = environment['HOME'] ?? environment['USERPROFILE'] ?? '';
    if (home.isEmpty) return;
    final tac = p.join(home, 'tac');
    if (FileSystemEntity.typeSync(tac, followLinks: false) !=
        FileSystemEntityType.notFound) {
      final to = FileSystemEntity.isLinkSync(tac)
          ? Link(tac).targetSync()
          : tac;
      _part('~/tac', true, 'exists ($to): left as it is');
      return;
    }
    try {
      Link(tac).createSync(folder);
      _part('~/tac', true, '$tac -> $folder');
    } on FileSystemException catch (e) {
      _part('~/tac', false, '$tac: ${e.message}');
    }
  }

  /// Step 5: every other entry, by wssetup's code.
  Future<void> _entries(
    String target,
    String host,
    Map<String, String> env,
  ) async {
    log.step(':ws-install (5/7): every entry for $host (wssetup)');
    try {
      final result = await runWssetup(
        WssetupRequest(
          tree: target,
          folder: '',
          host: host,
          only: request.only,
          workingDirectory: target,
          gitEnvironment: env,
        ),
      );
      for (final line in result.render().split('\n')) {
        log.out.writeln('  $line');
      }
      for (final item in result.items.where((i) => i.isFailure)) {
        _fail('${item.path}: ${item.detail}');
      }
    } on Object catch (e) {
      _fail('wssetup: $e');
    }
  }

  // ── the host's parts ──────────────────────────────────────────────────

  Future<String?> _aiState(
    SkillRepoSteps steps,
    AiPaths paths,
    AiMergeDrivers drivers,
    String target,
  ) async {
    log.step(
      ':ws-install (6/7): the _ai clone, the AI-state clones, the links and the quests',
    );
    String? aiRel;
    try {
      for (final r in steps.eachRepo(kinds: const ['ai'])) {
        if (r.rel.split('/').last == '_ai') aiRel = r.rel;
      }
    } on SkillReposUnreadable {
      aiRel = null;
    }
    if (aiRel != null && !await steps.repoPresentOrClone(aiRel)) {
      _fail('$aiRel: could not be cloned');
    }
    for (final c in paths.eachAiPlain() ?? const <AiPlainClone>[]) {
      if (c.rel.isNotEmpty && !await steps.repoPresentOrClone(c.rel)) {
        _fail('${c.rel}: could not be cloned');
      }
    }
    List<String> links;
    try {
      links = steps.query('links');
    } on SkillReposUnreadable {
      links = const [];
    }
    for (final row in links) {
      final f = row.split('\t');
      if (f.length < 3 || f[0].isEmpty) continue;
      if (await paths.ensureAiLink(f[0], f[2])) {
        log.info('  link: ${f[1]} -> ${f[2]}');
      } else {
        _fail('${f[1]}: the link to ${f[2]} could not be created');
      }
    }
    if (aiRel != null &&
            Directory(p.join(target, aiRel, '.git')).existsSync() ||
        aiRel != null && File(p.join(target, aiRel, '.git')).existsSync()) {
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

  Future<void> _hooks(
    SkillRepoSteps steps,
    SkillGit git,
    String target,
    String? aiRel,
  ) async {
    log.step(':ws-install (7/7): hooks, merge drivers, entry points, PATH');
    final silent = SkillGit(
      SkillLog(
        out: _NullSink(),
        err: _NullSink(),
        dryRun: log.dryRun,
        quiet: true,
      ),
      environment: git.environment,
      root: target,
    );
    var hooked = 0;
    final repos = <String>[target];
    try {
      repos.addAll([
        for (final r in steps.eachRepo())
          if (r.kind != 'upstream' && _isClone(r.abs)) r.abs,
      ]);
    } on SkillReposUnreadable {
      // The root alone.
    }
    for (final r in repos) {
      if (await silent.enableRepoHooks(r)) hooked++;
    }
    if (aiRel != null && _isClone(p.join(target, aiRel))) {
      await AiTodoCorpus(git).enableTodoSchemaHook(p.join(target, aiRel));
    }
    _part(
      'hooks',
      true,
      'core.hooksPath set in $hooked of ${repos.length} clone(s) (those with .githooks/)',
    );
  }

  Future<void> _mergeDrivers(SkillRepoSteps steps, String binaries) async {
    final exe = _windows ? 'buildkit.exe' : 'buildkit';
    final own = File(p.join(binaries, 'tom', platform, exe));
    final bk = resolveBuildkit(
      given: buildkit ?? (own.existsSync() ? own.path : null),
      environment: environment,
    );
    if (bk == null) {
      _part('merge drivers', false, 'no buildkit to register');
    } else {
      final problem = registerMergeDrivers(
        bk,
        aiMergeDrivers.keys.toList(),
        environment: environment,
      );
      _part(
        'merge drivers',
        problem == null,
        problem ?? 'the six _ai drivers -> $bk',
      );
    }
    // The generated-file drivers, through the same buildkit, bound by the
    // skills' attributes file.
    final l1 = await steps.registerGeneratedMergeDriver(buildkit: bk);
    _part(
      'generated-file merge drivers',
      l1,
      l1
          ? 'generated-newer-wins, pubspec-lock-last-changed'
          : 'not registered (the skills library is missing)',
    );
  }

  /// The skills' entry points in `~/.tom/bin` (install.sh): one link per
  /// `.claude/skills/tom_*/tom_*.sh`.
  void _entryPoints(String target) {
    final skills = Directory(p.join(target, '.claude', 'skills'));
    if (!skills.existsSync()) {
      log.info('  no .claude/skills in the root: no entry points');
      return;
    }
    final home = environment['HOME'] ?? environment['USERPROFILE'] ?? '';
    final bin = environment['TOM_BIN_DIR'] ?? p.join(home, '.tom', 'bin');
    var linked = 0;
    try {
      Directory(bin).createSync(recursive: true);
      final dirs =
          skills
              .listSync()
              .whereType<Directory>()
              .where((d) => p.basename(d.path).startsWith('tom_'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final d in dirs) {
        final name = p.basename(d.path);
        final script = File(p.join(d.path, '$name.sh'));
        if (!script.existsSync()) continue;
        final link = Link(p.join(bin, name));
        if (link.existsSync() || File(link.path).existsSync()) {
          if (link.existsSync() && link.targetSync() == script.path) {
            linked++;
            continue;
          }
          File(link.path).deleteSync();
        }
        link.createSync(script.path);
        linked++;
      }
      _part('entry points', true, '$linked skill(s) linked in $bin');
    } on FileSystemException catch (e) {
      _part('entry points', false, '$bin: ${e.message}');
    }
  }

  /// `TOM_BINARY_PATH` and the platform folder on PATH: a block at the top of
  /// `~/.zshenv` and `~/.bashrc` (the files every shell reads), on Windows the
  /// user environment.
  Future<void> _pathBlock(String binaries) async {
    final tomPath = p.join(binaries, 'tom');
    if (_windows) {
      final dir = p.join(tomPath, platform);
      final script =
          "[Environment]::SetEnvironmentVariable('TOM_BINARY_PATH', '$tomPath', 'User'); "
          "\$p = [Environment]::GetEnvironmentVariable('Path', 'User'); "
          "if (-not ((\$p -split ';') -contains '$dir')) { "
          "[Environment]::SetEnvironmentVariable('Path', '$dir;' + \$p, 'User') }";
      final r = await _run('powershell', ['-NoProfile', '-Command', script]);
      _part(
        'PATH',
        r != null && r.exitCode == 0,
        'the user environment: TOM_BINARY_PATH=$tomPath, $dir on Path',
      );
      return;
    }
    final home = environment['HOME'] ?? '';
    final block = wsInstallPathBlock(tomPath, platform);
    final files = [
      for (final f in ['.zshenv', '.bashrc']) p.join(home, f),
    ];
    try {
      for (final f in files) {
        wsInstallWriteBlock(File(f), block);
      }
      _part(
        'PATH',
        true,
        'TOM_BINARY_PATH=$tomPath and $platform on PATH in ${files.join(', ')}',
      );
    } on FileSystemException catch (e) {
      _part('PATH', false, e.message);
    }
  }

  // ── the report ────────────────────────────────────────────────────────

  int _report(SkillRepoSteps steps, String target, String host) {
    log.step(':ws-install: report');
    var cloned = 0;
    var total = 0;
    try {
      for (final r in steps.eachRepo(allHosts: request.only.isNotEmpty)) {
        if (r.abs.isEmpty) continue;
        if (request.only.isNotEmpty && !request.only.contains(r.rel)) continue;
        total++;
        if (_isClone(r.abs)) {
          cloned++;
        } else {
          _fail('${r.rel} (${r.kind}): not cloned');
        }
      }
    } on SkillReposUnreadable catch (e) {
      _fail('repos.yaml: $e');
    }
    log.info('  entries for $host: $cloned of $total cloned');
    for (final part in _parts) {
      final line =
          '  ${part.ok ? 'done' : 'NOT DONE'}  ${part.part}${part.detail.isEmpty ? '' : ': ${part.detail}'}';
      part.ok ? log.info(line) : log.error(line);
    }
    final check = StringBuffer();
    try {
      SkillReposCheck(
        root: target,
        manifestFile: p.join(target, 'repos.yaml'),
        host: host,
        out: check,
        err: check,
      ).run();
    } on Object catch (e) {
      check.writeln('tom_repos: $e');
    }
    final lines = '$check'.trimRight().split('\n');
    for (final l in lines.skip(lines.length > 15 ? lines.length - 15 : 0)) {
      log.out.writeln('  $l');
    }
    if (_failed.isNotEmpty) {
      log.stepDone(
        ':ws-install',
        1,
        '${_failed.length} failure(s): ${_failed.join('; ')}',
      );
      return 1;
    }
    log.stepDone(':ws-install', 0, 'the tree is set up in $target');
    return 0;
  }
}

/// The PATH block of the shell files.
String wsInstallPathBlock(String tomBinaryPath, String platform) => [
  wsInstallBlockBegin,
  'export TOM_BINARY_PATH="$tomBinaryPath"',
  'case ":\$PATH:" in *":\$TOM_BINARY_PATH/$platform:"*) ;; '
      '*) export PATH="\$TOM_BINARY_PATH/$platform:\$PATH" ;; esac',
  wsInstallBlockEnd,
].join('\n');

/// [block] at the top of [file], replacing a block written earlier, every
/// other line kept as it was.
void wsInstallWriteBlock(File file, String block) {
  final old = file.existsSync() ? file.readAsStringSync() : '';
  final rest = <String>[];
  var skip = false;
  for (final line in old.isEmpty ? <String>[] : old.split('\n')) {
    if (line == wsInstallBlockBegin) {
      skip = true;
      continue;
    }
    if (skip && line == wsInstallBlockEnd) {
      skip = false;
      continue;
    }
    if (!skip) rest.add(line);
  }
  while (rest.isNotEmpty && rest.last.isEmpty) {
    rest.removeLast();
  }
  final text = rest.isEmpty ? '$block\n' : '$block\n${rest.join('\n')}\n';
  if (text == old) return;
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}

class _NullSink implements StringSink {
  @override
  void write(Object? object) {}
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {}
  @override
  void writeCharCode(int charCode) {}
  @override
  void writeln([Object? object = '']) {}
}
