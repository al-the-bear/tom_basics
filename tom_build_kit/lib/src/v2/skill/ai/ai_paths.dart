/// Where the L3 AI state (`_ai` = tom_agent_state) and the L2 binaries
/// clone are, and healing a missing clone or link: the location part of
/// `.claude/skills/_lib/ai_lib.sh`.
///
/// The root's repos.yaml is the only record (skillsgeneric2): its
/// `kind: ai` entries (the agent state `_ai`, and the plain AI-state clones
/// such as tom_brain_state), its `links:` (the secondary `_ai` mount points,
/// symlinks onto the one clone) and its `kind: binaries` entry. Without the
/// file or the entry each function says which is missing and fails; nothing
/// falls back onto a folder layout.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/commands.dart'
    show binariesCloneDepth, binariesDepthUrl;

import '../code/skill_git.dart';
import '../code/skill_log.dart';
import '../skill_repos.dart';
import '../../ws/ws_common.dart';
import 'ai_support.dart';

/// One L3 mount (`_each_ai_row`): its absolute path and, for a symlink
/// onto the clone, the link's relative target ('' for a real clone).
typedef AiMountRow = ({String path, String target});

/// One plain AI-state clone (`each_ai_plain`): absolute and relative path,
/// origin url, branch (`-` for none).
typedef AiPlainClone = ({String path, String rel, String url, String branch});

/// The AI state's places on the root [root] for this host [host].
class AiPaths {
  AiPaths({required this.root, required this.host, required this.git});

  /// The Tom root (`ws_root`).
  final String root;

  /// This machine's fleet id (`current_machine`).
  final String host;

  /// Git with the run's log.
  final SkillGit git;

  SkillLog get log => git.log;

  /// `_tom_repos_manifest`: the root's repos.yaml, or null.
  String? manifest() {
    final f = p.join(root, kReposManifestFile);
    return File(f).existsSync() ? f : null;
  }

  /// `_tom_repos_query <manifest> <query>`: repos.py's rows for this host;
  /// null after repos.py's own lines when the file cannot be read.
  List<String>? query(String manifest, String query) {
    try {
      return SkillReposQuery(
        manifestFile: manifest,
        root: p.dirname(manifest),
        host: host,
      ).run(query);
    } on ReposManifestException catch (e) {
      for (final f in e.problems) {
        log.err.writeln('repos.py: $f');
      }
    } on FileSystemException catch (e) {
      log.err.writeln('repos.py: $manifest cannot be read: ${e.message}');
    }
    return null;
  }

  /// `tom_binaries_path`: the `kind: binaries` entry for this machine; null
  /// after the error line.
  String? binariesPath() {
    final manifest = this.manifest();
    if (manifest == null) {
      log.error(
        'tom_binaries_path: no repos.yaml at the root $root - the binaries '
        'clone is its `kind: binaries` entry',
      );
      return null;
    }
    final rows = query(manifest, 'binaries');
    if (rows == null) {
      log.error('tom_binaries_path: $manifest could not be read');
      return null;
    }
    final rel = rows.firstOrNull ?? '';
    if (rel.isEmpty) {
      log.error(
        'tom_binaries_path: $manifest has no `kind: binaries` entry for '
        'this machine',
      );
      return null;
    }
    return '${p.dirname(manifest)}/$rel';
  }

  /// `tom_ai_remote`: the origin URL of the agent-state entry; null after
  /// the error line.
  String? aiRemote() {
    final manifest = this.manifest();
    if (manifest == null) {
      log.error('tom_ai_remote: the root has no repos.yaml');
      return null;
    }
    final rows = query(manifest, 'ai-url');
    if (rows == null) return null;
    final url = rows.firstOrNull ?? '';
    if (url.isEmpty) {
      log.error('tom_ai_remote: repos.yaml has no `kind: ai` entry');
      return null;
    }
    return url;
  }

  /// `_each_ai_row`: one row per `_ai` mount for this machine (the clone,
  /// then the links); null after the error line.
  List<AiMountRow>? eachAiRow() {
    final manifest = this.manifest();
    if (manifest == null) {
      log.error(
        '_each_ai_row: no repos.yaml at the root $root - the _ai clone is '
        'its `kind: ai` entry',
      );
      return null;
    }
    final rows = query(manifest, 'ai-rows');
    if (rows == null) {
      log.error('_each_ai_row: $manifest could not be read');
      return null;
    }
    if (rows.join().replaceAll(RegExp(r'[\n\r\t ]'), '').isEmpty) {
      log.error(
        '_each_ai_row: $manifest has no `kind: ai` entry for this machine',
      );
      return null;
    }
    return [
      for (final r in rows)
        if (r.split('\t').first.isNotEmpty)
          (
            path: '$root/${r.split('\t').first}',
            target: r.contains('\t') ? r.substring(r.indexOf('\t') + 1) : '',
          ),
    ];
  }

  /// `each_ai_path`: every candidate mount path, symlinks included.
  List<String>? eachAiPath() => eachAiRow()?.map((r) => r.path).toList();

  /// `each_ai_clone`: the real clones (rows without a link target); null
  /// after the error line.
  List<String>? eachAiClone() =>
      eachAiRow()?.where((r) => r.target.isEmpty).map((r) => r.path).toList();

  /// `each_ai_link`: the symlink mounts with their relative targets; null
  /// after the error line.
  List<AiMountRow>? eachAiLink() =>
      eachAiRow()?.where((r) => r.target.isNotEmpty).toList();

  /// `tom_ai_path`: the primary mount (the canonical clone), or null.
  String? aiPath() => eachAiClone()?.firstOrNull;

  /// `each_ai_plain`: the plain AI-state clones for this machine; empty
  /// without a repos.yaml, null after the error line when it cannot be
  /// read.
  List<AiPlainClone>? eachAiPlain() {
    final manifest = this.manifest();
    if (manifest == null) return const [];
    final rows = query(manifest, 'ai-plain');
    if (rows == null) {
      log.error('each_ai_plain: $manifest could not be read');
      return null;
    }
    final ws = p.dirname(manifest);
    return [
      for (final r in rows)
        if (r.split('\t').first.isNotEmpty) _plain(ws, r.split('\t')),
    ];
  }

  static AiPlainClone _plain(String ws, List<String> f) => (
    path: '$ws/${f[0]}',
    rel: f[0],
    url: f.length > 1 ? f[1] : '',
    branch: f.length > 2 ? f[2] : '',
  );

  /// `each_ai_repo`: one mount path per distinct physical clone present,
  /// deduplicated by resolved git directory (the `_ai` mounts, then the
  /// plain AI-state clones).
  Future<List<String>> eachAiRepo() async {
    final candidates = [
      ...?eachAiPath(),
      for (final c in eachAiPlain() ?? const <AiPlainClone>[]) c.path,
    ];
    final seen = <String>{};
    final out = <String>[];
    for (final path in candidates) {
      if (path.isEmpty || !aiExists(p.join(path, '.git'))) continue;
      final r = await git.at(path).run(['rev-parse', '--absolute-git-dir']);
      if (r.exitCode != 0) continue;
      final String real;
      try {
        real = Directory('${r.stdout}'.trim()).resolveSymbolicLinksSync();
      } on FileSystemException {
        continue;
      }
      if (!seen.add(real)) continue;
      out.add(path);
    }
    return out;
  }

  /// `tom_ai_is_agent_state`: [path] is the agent state (a folder named
  /// `_ai`), not a plain AI-state clone.
  static bool isAgentState(String path) {
    final bare = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    return bare.split('/').last == '_ai';
  }

  Future<bool> _mkdirP(String dir) => log.run(['mkdir', '-p', dir], () async {
    try {
      Directory(dir).createSync(recursive: true);
      return true;
    } on FileSystemException {
      return false;
    }
  });

  /// `tom_ensure_ai_mount <mount>`: a missing or empty mount is cloned from
  /// [aiRemote]; one with content but no `.git` is refused.
  Future<bool> ensureAiMount(String mount) async {
    if (Directory(p.join(mount, '.git')).existsSync()) return true;
    if (aiExists(mount) && aiHasContent(mount)) {
      log.error(
        '  AI mount $mount exists with content but no .git — refusing to '
        'clone over it',
      );
      return false;
    }
    log.info('  AI mount missing — cloning tom_agent_state → $mount');
    if (!await _mkdirP(p.dirname(mount))) return false;
    final remote = aiRemote();
    if (remote == null) return false;
    if (!await log.runProcess('git', [
      'clone',
      remote,
      mount,
    ], environment: git.environment)) {
      log.error('  clone failed for $mount');
      return false;
    }
    return true;
  }

  /// `tom_ensure_ai_link <mount> <target>`: a secondary mount made the
  /// relative symlink [target]; an existing link is kept, a real folder left
  /// with a warning.
  Future<bool> ensureAiLink(String mount, String target) async {
    if (FileSystemEntity.isLinkSync(mount)) return true;
    if (aiExists(mount)) {
      log.warn(
        '  AI link $mount exists as a real path (not a symlink) — leaving '
        'as-is',
      );
      return true;
    }
    if (!await _mkdirP(p.dirname(mount))) return false;
    log.info('  AI mount → symlink $mount -> $target');
    if (Platform.isWindows) return _windowsLink(mount, target);
    return log.run([
      'ln',
      '-s',
      target,
      mount,
    ], () async => _link(mount, target));
  }

  Future<bool> _windowsLink(String mount, String target) async {
    final wt = target.replaceAll('/', r'\');
    if (log.dryRun) {
      log.info('DRY-RUN: MSYS=winsymlinks:nativestrict ln -s $wt $mount');
      return true;
    }
    if (!_link(mount, wt)) {
      log.error(
        '  native symlink creation failed for $mount (need admin/Developer '
        'Mode)',
      );
      return false;
    }
    return true;
  }

  static bool _link(String mount, String target) {
    try {
      Link(mount).createSync(target);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// `tom_ensure_ai_plain_clone <path> <url> <branch>`: a missing plain
  /// AI-state clone cloned on its branch; content without `.git` refused.
  Future<bool> ensureAiPlainClone(
    String path,
    String url,
    String branch,
  ) async {
    if (aiExists(p.join(path, '.git'))) return true;
    if (aiExists(path) && aiHasContent(path)) {
      log.error(
        '  AI clone $path exists with content but no .git — refusing to '
        'clone over it',
      );
      return false;
    }
    log.info('  AI clone missing — cloning $url → $path');
    if (!await _mkdirP(p.dirname(path))) return false;
    final args = [
      'clone',
      '--quiet',
      if (branch != '-' && branch.isNotEmpty) ...['--branch', branch],
      url,
      path,
    ];
    if (!await log.runProcess('git', args, environment: git.environment)) {
      log.error('  clone failed for $path');
      return false;
    }
    return true;
  }

  /// `tom_heal_ai_mounts`: every clone, link and plain clone in its form;
  /// `false` when one could not be healed (an enumeration that fails is
  /// named, and heals nothing).
  Future<bool> healAiMounts() async {
    var ok = true;
    for (final m in eachAiClone() ?? const <String>[]) {
      if (!await ensureAiMount(m)) ok = false;
    }
    for (final l in eachAiLink() ?? const <AiMountRow>[]) {
      if (!await ensureAiLink(l.path, l.target)) ok = false;
    }
    for (final c in eachAiPlain() ?? const <AiPlainClone>[]) {
      if (!await ensureAiPlainClone(c.path, c.url, c.branch)) ok = false;
    }
    return ok;
  }

  /// `tom_binaries_refuse_unrelated <skill> <clone> <ref>`: `true` (after
  /// the lines saying why) when [clone]'s HEAD shares no commit with [ref];
  /// `false` when they are related or the clone has no HEAD yet.
  Future<bool> binariesRefuseUnrelated(
    String skill,
    String clone,
    String ref,
  ) async {
    final g = git.at(clone);
    if (!await g.ok(['rev-parse', '--verify', '--quiet', 'HEAD'])) return false;
    if (await g.ok(['merge-base', 'HEAD', ref])) return false;
    final url = await g.run(['remote', 'get-url', 'origin']);
    final origin = url.exitCode == 0 && '${url.stdout}'.trim().isNotEmpty
        ? '${url.stdout}'.trim()
        : "<the url of repos.yaml's kind: binaries entry>";
    log.error(
      "$skill: this clone's history is unrelated to origin's (origin was "
      'recreated) - left as it is',
    );
    log.error('  delete the clone and clone it fresh:');
    log.error(
      "    rm -rf '$clone' && git -C '${p.dirname(clone)}' clone $origin",
    );
    return true;
  }

  /// `tom_binaries_trim <skill> <clone> <branch>`: keeps only origin's
  /// newest commit of tom_binaries on disk ([binariesTrim]); a reason it kept
  /// the history is a warning, never a failure.
  Future<void> binariesTrimLogged(
    String skill,
    String clone,
    String branch,
  ) async {
    if (log.dryRun) {
      log.info(
        "DRY-RUN: $skill: would keep only origin/$branch's newest commit in "
        '$clone',
      );
      return;
    }
    final kept = await binariesTrim(git.at(clone), branch);
    if (kept != null) log.warn('$skill: ${p.basename(clone)}: $kept');
  }
}

/// `tom_binaries_trim`: tom_binaries keeps only origin's newest commit on
/// disk (al_the_bear diskcare3: a full clone was 10.7 GB of old binaries, the
/// newest commit 0.6 GB). Run when the clone is at `origin/<branch>` - after
/// a pull's reset, after a push: shortens the history to depth 1 (a full
/// clone becomes shallow, which is how a pull converts one), drops the refs
/// that would keep old commits - local tags (origin has them; the releases
/// hang off origin's) and other remotes' branches - sets `tagOpt
/// --no-tags` so fetches bring no tags back, expires the reflog and prunes,
/// so the old objects really go. Local branches and other namespaces (the
/// lease table `refs/tom-leases-local`) are kept. The fetches before a
/// rebase stay unlimited: a shallow clone fetches only what origin gained
/// since its newest commit, which keeps the common ancestor the rebase and
/// the unrelated-history refusal need. Null when trimmed; else why the
/// history was kept (the clone is not at origin, the fetch or gc failed) -
/// nothing is ever lost.
Future<String?> binariesTrim(WsGit g, String branch) async {
  final head = await g.out(['rev-parse', 'HEAD']);
  final origin = await g.out(['rev-parse', 'origin/$branch']);
  if (head.isEmpty || head != origin) {
    return 'not at origin/$branch - its history is kept';
  }
  final url = binariesDepthUrl(await g.originUrl());
  final f = await g.run([
    'fetch',
    '-q',
    '--depth',
    '$binariesCloneDepth',
    url,
    '+refs/heads/$branch:refs/remotes/origin/$branch',
  ]);
  if (f.exitCode != 0) {
    return 'the depth-1 fetch failed - history kept until the next run';
  }
  await g.run(['config', 'remote.origin.tagOpt', '--no-tags']);
  final refs = await g.out([
    'for-each-ref',
    '--format=%(refname)',
    'refs/tags',
    'refs/remotes',
  ]);
  for (final ref in refs.split('\n').map((r) => r.trim())) {
    if (ref.isEmpty ||
        ref == 'refs/remotes/origin/HEAD' ||
        ref == 'refs/remotes/origin/$branch') {
      continue;
    }
    // --no-deref: a symbolic ref is deleted itself, not what it points to.
    await g.run(['update-ref', '--no-deref', '-d', ref]);
  }
  await g.run(['reflog', 'expire', '--expire=now', '--all']);
  final gc = await g.run(['gc', '--quiet', '--prune=now']);
  // A commit-graph left from before would name the pruned commits; the
  // fleet keeps it off and removes leftovers (repo_setup.md § 3).
  _removeCommitGraphs(g.dir);
  if (gc.exitCode != 0) {
    return 'git gc failed - the old objects stay until the next run';
  }
  return null;
}

void _removeCommitGraphs(String clone) {
  final info = Directory(p.join(clone, '.git', 'objects', 'info'));
  if (!info.existsSync()) return;
  for (final e in info.listSync()) {
    if (!p.basename(e.path).startsWith('commit-graph')) continue;
    e.deleteSync(recursive: true);
  }
}
