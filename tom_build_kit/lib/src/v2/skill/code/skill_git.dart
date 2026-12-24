/// Git on ONE repository, as the fleet skills do it: the port of
/// `.claude/skills/_lib/git_lib.sh` (and `each_sibling_repo` of
/// `core_lib.sh`, which its embedded-repository filter reads).
///
/// * arming a tracked hook ([SkillGit.enableRepoHooks]);
/// * the cleanliness check ([SkillGit.isClean]);
/// * the secret guard ([skillSecretScanPorcelain]);
/// * committing exactly the named paths ([SkillGit.commitPaths]), never a
///   separate embedded repository (`_ai`, a nested sibling workspace, an
///   unmapped clone);
/// * attaching a detached HEAD to its branch without losing a commit
///   ([SkillGit.ensureOnBranch]);
/// * a merge that behaves like git's default whatever the user's
///   `merge.ff` says ([skillGitMergeDefaults]), resolving conflicts confined
///   to submodule gitlinks ([SkillGit.mergeResolvingGitlinks]);
/// * a push that absorbs a concurrent remote advance
///   ([SkillGit.pushCurrent], [SkillGit.pushCheckedOutBranch]).
///
/// Every message is the script's, on the same stream (through [SkillLog]);
/// every command the script runs under `tom_run` is logged and skipped
/// under the dry run the same way.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../ws/ws_common.dart';
import '../skill_common.dart';
import 'skill_log.dart';

/// `TOM_GIT_MERGE_DEFAULTS`: every plain merge of the skills fast-forwards
/// when it can and makes a merge commit otherwise, whatever `merge.ff` the
/// user's configuration holds.
const skillGitMergeDefaults = ['-c', 'merge.ff=true'];

/// One sibling workspace of `repo_structure.md`'s `sibling_repos:` block
/// (`each_sibling_repo`).
typedef SkillSibling = ({String name, String abs, String url, String hasAi});

/// `each_sibling_repo`: the sibling workspaces the root's
/// `repo_structure.md` declares in a fenced YAML block holding
/// `sibling_repos:`; `location: nested` puts one inside [root], else it is
/// next to it. Empty without the document or the block.
List<SkillSibling> skillSiblingRepos(String root) {
  final doc = File(p.join(root, 'repo_structure.md'));
  if (!doc.existsSync()) return const [];
  final String text;
  try {
    text = doc.readAsStringSync();
  } on FileSystemException {
    return const [];
  }
  final fences = RegExp(r'```ya?ml\n(.*?)```', dotAll: true).allMatches(text);
  final block = fences
      .map((m) => m[1]!)
      .where(
        (f) => RegExp(r'^\s*sibling_repos\s*:', multiLine: true).hasMatch(f),
      )
      .firstOrNull;
  if (block == null) return const [];
  final rows = <Map<String, String>>[];
  Map<String, String>? cur;
  for (final raw in block.split('\n')) {
    final line = raw.trimRight();
    if (RegExp(r'^\s*#').hasMatch(line) || line.trim().isEmpty) continue;
    final name = RegExp(r'^\s*-\s+name:\s*(.+?)\s*$').firstMatch(line);
    if (name != null) {
      if (cur != null) rows.add(cur);
      cur = {'name': name[1]!.trim()};
      continue;
    }
    if (cur == null) continue;
    final field = RegExp(
      r'^\s+(url|has_ai|location):\s*(.+?)\s*$',
    ).firstMatch(line);
    if (field != null) {
      cur[field[1]!] = field[2]!.trim().split('#').first.trim();
    }
  }
  if (cur != null) rows.add(cur);
  final base = p.dirname(root);
  return [
    for (final r in rows)
      (
        name: r['name']!,
        abs:
            '${_rstripSlash((r['location'] ?? 'adjacent').toLowerCase() == 'nested' ? root : base)}/${r['name']}',
        url: r['url'] ?? 'TBD',
        hasAi: r['has_ai'] ?? 'false',
      ),
  ];
}

String _rstripSlash(String s) => s.replaceFirst(RegExp(r'/+$'), '');

/// `tom_secret_scan_porcelain <porcelain> <label>`: an error line for every
/// path that matches the secret pattern; `true` when none does.
bool skillSecretScanPorcelain(
  List<String> porcelain,
  String label,
  SkillLog log,
) {
  var clean = true;
  for (final line in porcelain) {
    // `read -r st path`: the first word, then the rest.
    final m = RegExp(r'^\s*(\S+)\s*(.*)$').firstMatch(line);
    final path = m == null ? '' : m[2]!.trimRight();
    if (path.isEmpty) continue;
    if (skillSecretPattern.hasMatch(path)) {
      log.error(
        '  $label: SECRET-LIKE PATH would be staged: $path — refusing auto-stage',
      );
      clean = false;
    }
  }
  return clean;
}

/// `tom_porcelain_all_paths`: every path the porcelain lines touch, both
/// sides of a rename, quotes stripped.
List<String> skillPorcelainAllPaths(List<String> porcelain) {
  final out = <String>[];
  for (final line in porcelain) {
    if (line.isEmpty) continue;
    final rest = line.length > 3 ? line.substring(3) : '';
    final arrow = rest.indexOf(' -> ');
    if (arrow >= 0) out.add(_unquote(rest.substring(0, arrow)));
    out.add(skillPorcelainPath(line));
  }
  return out;
}

String _unquote(String s) {
  var v = s;
  if (v.endsWith('"')) v = v.substring(0, v.length - 1);
  if (v.startsWith('"')) v = v.substring(1);
  return v;
}

/// Git on one repository at a time, logged through [log].
class SkillGit {
  SkillGit(this.log, {this.environment, this.root});

  /// The run's log (and its dry run).
  final SkillLog log;

  /// The environment git runs with (tests: a hermetic configuration).
  final Map<String, String>? environment;

  /// The Tom root, for the sibling workspaces of `repo_structure.md`; none:
  /// no sibling is filtered by name.
  final String? root;

  /// A [WsGit] of [dir] with this environment.
  WsGit at(String dir) => WsGit(dir, environment);

  bool get dryRun => log.dryRun;

  Future<int> _pass(String repo, List<String> args) =>
      log.passThrough('git', ['-C', repo, ...args], environment: environment);

  /// `tom_run git -C <repo> <args>`.
  Future<bool> tomRun(String repo, List<String> args) =>
      log.runProcess('git', ['-C', repo, ...args], environment: environment);

  static bool _isClone(String repo) =>
      FileSystemEntity.typeSync(p.join(repo, '.git')) !=
      FileSystemEntityType.notFound;

  /// `tom_enable_repo_hooks <repo> [<required> ...]`: points
  /// `core.hooksPath` at the tracked `.githooks/` — only when the parts that
  /// make the hook fire are there (the pre-commit hook and every [required]
  /// path); `true` live, `false` inert (named, the configuration untouched).
  Future<bool> enableRepoHooks(
    String repo, [
    List<String> required = const [],
  ]) async {
    final label = p.basename(repo);
    if (!_isClone(repo)) return false;
    final hook = File(p.join(repo, '.githooks', 'pre-commit'));
    if (!hook.existsSync()) {
      log.warn('  hooks ($label): .githooks/pre-commit is missing —');
      log.warn(
        '    this clone predates the hook; it will be live after this sync.',
      );
      return false;
    }
    for (final path in required) {
      if (FileSystemEntity.typeSync(p.join(repo, path)) !=
          FileSystemEntityType.notFound) {
        continue;
      }
      log.warn('  hooks ($label): $path is missing —');
      log.warn('    the hook would run and exit 0 without checking anything.');
      return false;
    }
    if (!Platform.isWindows && (hook.statSync().mode & 0x49) != 0x49) {
      try {
        await Process.run('chmod', ['+x', hook.path]);
      } on ProcessException {
        // `chmod ... || true`
      }
    }
    final current = await at(
      repo,
    ).out(['config', '--local', '--get', 'core.hooksPath']);
    if (current != '.githooks') {
      if (!await tomRun(repo, ['config', 'core.hooksPath', '.githooks'])) {
        return false;
      }
      log.info('  hooks ($label): enabled core.hooksPath=.githooks');
    }
    return true;
  }

  /// `is_clean <repo>`: 0 clean and nothing unpushed, 1 dirty or ahead, 2
  /// no clone or no upstream.
  Future<int> isClean(String repo) async {
    if (!_isClone(repo)) return 2;
    final g = at(repo);
    final status = await g.run(['status', '--porcelain']);
    if ('${status.stdout}'.isNotEmpty) return 1;
    if (!await g.ok([
      'rev-parse',
      '--abbrev-ref',
      '--symbolic-full-name',
      '@{u}',
    ])) {
      return 2;
    }
    if ((await g.out(['rev-list', '@{u}..'])).isNotEmpty) return 1;
    return 0;
  }

  /// `tom_direct_submodule_paths <repo>`: the direct submodules' paths read
  /// from `.gitmodules`; empty without one.
  Future<List<String>> directSubmodulePaths(String repo) async {
    final modules = p.join(repo, '.gitmodules');
    if (!File(modules).existsSync()) return const [];
    final out = await at(
      repo,
    ).out(['config', '-f', modules, '--get-regexp', r'^submodule\..*\.path$']);
    return [
      for (final l in out.split('\n'))
        if (l.trim().isNotEmpty) l.trim().split(RegExp(r'\s+')).elementAt(1),
    ];
  }

  /// `tom_path_is_unmapped_repo`: [path] (maybe with a trailing `/`) is a
  /// folder holding a `.git` and none of the [mapped] submodules.
  bool pathIsUnmappedRepo(String repo, String path, List<String> mapped) {
    final bare = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    if (bare.isEmpty) return false;
    final dir = p.join(repo, bare);
    if (!FileSystemEntity.isDirectorySync(dir) ||
        FileSystemEntity.typeSync(p.join(dir, '.git')) ==
            FileSystemEntityType.notFound) {
      return false;
    }
    return !mapped.contains(bare);
  }

  static bool _isAiPath(String path) =>
      path == '_ai' || path.startsWith('_ai.') || path.startsWith('_ai/');

  /// `tom_porcelain_drop_embedded <repo> <porcelain>`: the lines without the
  /// paths of a separate embedded repository: the `_ai` mounts and their
  /// backups, a nested sibling workspace (by name), an unmapped clone.
  Future<List<String>> porcelainDropEmbedded(
    String repo,
    List<String> porcelain,
  ) async {
    final nested = [
      if (root != null)
        for (final s in skillSiblingRepos(root!))
          if (s.abs == '$repo/${s.name}') s.name,
    ];
    final mapped = await directSubmodulePaths(repo);
    final out = <String>[];
    for (final line in porcelain) {
      if (line.isEmpty) continue;
      final path = skillPorcelainPath(line);
      if (_isAiPath(path)) continue;
      if (nested.contains(path.split('/').first)) continue;
      if (pathIsUnmappedRepo(repo, path, mapped)) continue;
      out.add(line);
    }
    return out;
  }

  /// `tom_porcelain_unmapped_repos <repo> [<porcelain>]`: the folders of the
  /// status that are git repositories but no mapped submodule.
  Future<List<String>> porcelainUnmappedRepos(
    String repo, [
    List<String>? porcelain,
  ]) async {
    var lines = porcelain ?? const <String>[];
    if (lines.isEmpty) {
      final r = await at(
        repo,
      ).run(['status', '--porcelain=v1', '--untracked-files=normal']);
      lines = [
        for (final l in '${r.stdout}'.split('\n'))
          if (l.isNotEmpty) l,
      ];
    }
    if (lines.isEmpty) return const [];
    final mapped = await directSubmodulePaths(repo);
    return [
      for (final line in lines)
        if (!_isAiPath(skillPorcelainPath(line)) &&
            pathIsUnmappedRepo(repo, skillPorcelainPath(line), mapped))
          skillPorcelainPath(line).replaceFirst(RegExp(r'/$'), ''),
    ];
  }

  /// `tom_stage_non_ai_paths <repo> <porcelain>`: `git add -A` of the listed
  /// paths (embedded repositories dropped; a path already fully staged left
  /// out); git's exit code, 0 when nothing is to stage.
  Future<int> stageNonAiPaths(String repo, List<String> porcelain) async {
    final lines = await porcelainDropEmbedded(repo, porcelain);
    final paths = [
      for (final line in lines)
        if (line.length > 1 && line[1] != ' ') skillPorcelainPath(line),
    ];
    if (paths.isEmpty) return 0;
    return _pass(repo, ['add', '-A', '--', ...paths]);
  }

  /// `tom_commit_paths <repo> <message> <porcelain>`: commits exactly the
  /// paths the porcelain names (embedded repositories dropped) with a
  /// pathspec, so nothing another session staged goes with it. `true` on
  /// success or with nothing to commit. Honours the dry run.
  Future<bool> commitPaths(
    String repo,
    String message,
    List<String> porcelain,
  ) async {
    final lines = await porcelainDropEmbedded(repo, porcelain);
    if (lines.isEmpty) return true;
    final paths = skillPorcelainAllPaths(lines);
    if (paths.isEmpty) return true;
    if (dryRun) {
      log.info(
        "DRY-RUN: git -C $repo commit -m '$message' -- <${paths.length} path(s)>",
      );
      return true;
    }
    if (await stageNonAiPaths(repo, lines) != 0) return false;
    final staged = await at(
      repo,
    ).out(['diff', '--cached', '--name-only', '--', ...paths]);
    if (staged.isEmpty) return true;
    return await _pass(repo, ['commit', '-q', '-m', message, '--', ...paths]) ==
        0;
  }

  /// `tom_ensure_on_branch <repo> [<branch>=main]`: HEAD the attached local
  /// [branch], without losing a commit reachable from HEAD or on [branch]:
  /// another branch is switched (the branch made at HEAD when absent); a
  /// detached HEAD creates, advances or joins [branch], and where both have
  /// commits it is merged into [branch]. `false` only on a real failure.
  Future<bool> ensureOnBranch(String repo, [String branch = 'main']) async {
    final g = at(repo);
    final head = await g.run(['rev-parse', '--abbrev-ref', 'HEAD']);
    final cur = head.exitCode == 0 ? '${head.stdout}'.trim() : 'HEAD';
    if (cur == branch) return true;
    Future<bool> git(List<String> args) async => await _pass(repo, args) == 0;
    if (cur != 'HEAD') {
      return await g.ok(['checkout', '--quiet', branch]) ||
          await git(['checkout', '--quiet', '-B', branch]);
    }
    final c = await g.out(['rev-parse', 'HEAD']);
    if (!await g.hasRef('refs/heads/$branch')) {
      return git(['checkout', '--quiet', '-B', branch]);
    }
    final b = await g.out(['rev-parse', 'refs/heads/$branch']);
    if (b == c) return git(['checkout', '--quiet', branch]);
    if (await g.contains(b, c)) {
      return git(['checkout', '--quiet', '-B', branch, c]);
    }
    if (await g.contains(c, b)) return git(['checkout', '--quiet', branch]);
    if (!await git(['checkout', '--quiet', branch])) return false;
    final merged = await log.passThrough('git', [
      ...skillGitMergeDefaults,
      '-C',
      repo,
      'merge',
      '--no-edit',
      c,
    ], environment: environment);
    if (merged != 0) {
      await g.run(['merge', '--abort']);
      log.error(
        '  tom_ensure_on_branch: merge of detached work into $branch conflicted in $repo',
      );
      return false;
    }
    return true;
  }

  /// `tom_merge_main_resolving_gitlinks <repo> <ref>`: merges [ref] into the
  /// current branch; a conflict confined to submodule gitlinks is resolved
  /// by taking the worktree's submodule HEAD, any other conflict aborts the
  /// merge (`false`). Honours the dry run.
  Future<bool> mergeResolvingGitlinks(String repo, String ref) async {
    if (dryRun) {
      log.info('DRY-RUN: git -C $repo merge --no-edit $ref (gitlink-aware)');
      return true;
    }
    final merged = await log.passThrough('git', [
      ...skillGitMergeDefaults,
      '-C',
      repo,
      'merge',
      '--no-edit',
      ref,
    ], environment: environment);
    if (merged == 0) return true;
    final g = at(repo);
    final conflicts = [
      for (final l in (await g.out([
        'diff',
        '--name-only',
        '--diff-filter=U',
      ])).split('\n'))
        if (l.isNotEmpty) l,
    ];
    if (conflicts.isEmpty) {
      await g.run(['merge', '--abort']);
      return false;
    }
    final modules = await directSubmodulePaths(repo);
    var real = false;
    for (final path in conflicts) {
      if (modules.contains(path)) {
        if (!await g.ok(['add', '--', path])) real = true;
      } else {
        real = true;
      }
    }
    if (real) {
      log.error(
        '  merge: non-gitlink conflict in $repo — aborting; resolve manually',
      );
      await g.run(['merge', '--abort']);
      return false;
    }
    return await _pass(repo, ['commit', '--no-edit']) == 0;
  }

  /// `tom_push_current <repo> [<branch>=main]`: pushes [branch] to origin;
  /// a rejected push fetches, merges `origin/<branch>` (gitlink-aware) and
  /// is retried once. `true` also when nothing is ahead. Never forced.
  Future<bool> pushCurrent(String repo, [String branch = 'main']) async {
    final g = at(repo);
    if (await g.hasRef('refs/remotes/origin/$branch') &&
        (await g.out(['rev-list', 'origin/$branch..$branch'])).isEmpty) {
      return true;
    }
    if (await tomRun(repo, ['push', 'origin', branch])) return true;
    log.warn(
      '  tom_push_current: push rejected in $repo — merging origin/$branch and retrying',
    );
    if (!await tomRun(repo, ['fetch', '--no-recurse-submodules', 'origin'])) {
      return false;
    }
    if (await g.hasRef('refs/remotes/origin/$branch') &&
        !await mergeResolvingGitlinks(repo, 'origin/$branch')) {
      log.error(
        '  tom_push_current: merge of origin/$branch conflicted in $repo',
      );
      return false;
    }
    return tomRun(repo, ['push', 'origin', branch]);
  }

  /// `tom_push_checked_out_branch <repo> <disp>`: pushes the branch HEAD is
  /// on (`main` when detached); a branch other than `main` that origin does
  /// not have is named and not pushed (`true`).
  Future<bool> pushCheckedOutBranch(String repo, String disp) async {
    final g = at(repo);
    final sym = await g.run(['symbolic-ref', '-q', '--short', 'HEAD']);
    final branch = sym.exitCode == 0 ? '${sym.stdout}'.trim() : 'main';
    if (branch != 'main' && !await g.hasRef('refs/remotes/origin/$branch')) {
      log.warn(
        "  $disp: on branch '$branch', which origin does not have — not pushed",
      );
      return true;
    }
    if (await pushCurrent(repo, branch)) return true;
    log.error('  $disp: push failed');
    return false;
  }

  /// `tom_rebase_in_progress <repo>`: stopped in a rebase.
  Future<bool> rebaseInProgress(String repo) async {
    final r = await at(repo).run(['rev-parse', '--absolute-git-dir']);
    if (r.exitCode != 0) return false;
    final gd = '${r.stdout}'.trim();
    return Directory(p.join(gd, 'rebase-merge')).existsSync() ||
        Directory(p.join(gd, 'rebase-apply')).existsSync();
  }
}
