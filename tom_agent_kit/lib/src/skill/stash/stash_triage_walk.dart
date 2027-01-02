/// The walk of `buildkit :skill-stash-triage` and the parts of the skills'
/// library it needs that no other area ports: `ws_root` (core_lib.sh),
/// `tom_refuse_unguarded_test_tree` and `each_repo --all-hosts`
/// (repos_lib.sh), and `each_ai_quest` with `each_ai_clone` (ai_quests_lib.sh,
/// ai_lib.sh, ai_quests.py `rows`), kept private to this area.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../ai/ai_quests.dart' show aiQuestRegistry;

/// The Tom root (`ws_root`): `TOM_WS_ROOT` when set, else the nearest folder
/// at or above [start] holding `.tom/tom_root.yaml`; null when there is none.
String? stashWsRoot(Map<String, String> environment, String start) {
  final given = environment['TOM_WS_ROOT'] ?? '';
  if (given.isNotEmpty) return given;
  var dir = start;
  while (dir != '/' && dir.isNotEmpty) {
    if (File('$dir/.tom/tom_root.yaml').existsSync()) return dir;
    final parent = p.dirname(dir);
    if (parent == dir) break;
    dir = parent;
  }
  return null;
}

/// The refusal of the test-tree guard (`tom_refuse_unguarded_test_tree`),
/// its three lines, or null when [root] may be worked in: a root in a
/// `…_wsnew` folder only with `GIT_CONFIG_GLOBAL` naming a file inside that
/// folder.
List<String>? stashTestTreeRefusal(
  String who,
  String root,
  Map<String, String> environment,
) {
  final parent = p.dirname(root);
  if (!p.basename(parent).endsWith('_wsnew')) return null;
  final cfg = environment['GIT_CONFIG_GLOBAL'] ?? '';
  if (cfg.isNotEmpty && File(cfg).existsSync()) {
    try {
      final realParent = Directory(parent).resolveSymbolicLinksSync();
      final realCfg = p.join(
        Directory(p.dirname(cfg)).resolveSymbolicLinksSync(),
        p.basename(cfg),
      );
      if (realCfg.startsWith('$realParent/')) return null;
    } on FileSystemException {
      // Unresolvable: refused below.
    }
  }
  return [
    '$who: refused - the root $root is a test tree (in $parent), and '
        'GIT_CONFIG_GLOBAL (${cfg.isEmpty ? 'unset' : cfg}) is not a file '
        'inside $parent.',
    '  With the host\'s own global git config a run here would repoint this '
        'host\'s merge drivers into the test tree.',
    '  Copy ~/.gitconfig to $parent/gitconfig and run with '
        'GIT_CONFIG_GLOBAL=$parent/gitconfig.',
  ];
}

/// The repositories the triage walks on this machine (`_tst_repos`), and the
/// error lines the reads wrote (the skill's stderr).
class StashWalk {
  StashWalk(this.repos, this.errors);

  /// The repositories, in walk order.
  final List<String> repos;

  /// What the reads wrote on stderr.
  final List<String> errors;
}

/// The repositories of [ws] for host [host]: the root, every cloned entry of
/// repos.yaml whatever its kind and `hosts:` (`each_repo --all-hosts`),
/// then the repo-based quests of the `_ai` clone checked out here. A run
/// worktree under `.worktrees/` is not walked: it shares its repository's
/// stash list.
StashWalk stashWalk(String ws, String host) {
  final repos = <String>[ws];
  final errors = <String>[];
  final manifest = _manifest(ws, errors);
  if (manifest == null) return StashWalk(repos, errors);
  for (final e in _allHostEntries(manifest)) {
    final abs = '$ws/${e.path}';
    if (_exists('$abs/.git')) repos.add(abs);
  }
  repos.addAll(_aiQuestPaths(ws, host, manifest));
  return StashWalk(repos, errors);
}

/// Whether anything (a file, a folder, a link) is at [path] (`-e`).
bool _exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

/// The composed repos.yaml of [ws], or null with the reason in [errors].
ReposManifest? _manifest(String ws, List<String> errors) {
  final file = '$ws/repos.yaml';
  if (!File(file).existsSync()) {
    errors.add('[err]  repos_lib: no repos.yaml at the root $ws');
    return null;
  }
  try {
    return ReposManifest.read(file);
  } on ReposManifestException catch (e) {
    errors.addAll([for (final f in e.problems) 'repos.py: $f']);
  } on FileSystemException catch (e) {
    errors.add('repos.py: $file cannot be read: ${e.message}');
  }
  return null;
}

/// Every present entry, deepest first, then by path (`repos.py entries
/// --all-hosts`).
List<RepoEntry> _allHostEntries(ReposManifest manifest) {
  int depth(String rel) => '/'.allMatches(rel).length;
  return [...manifest.presentEntries]..sort((a, b) {
    final d = depth(b.path).compareTo(depth(a.path));
    return d != 0 ? d : a.path.compareTo(b.path);
  });
}

/// The `_ai` clone (`each_ai_clone | head -1`): the first `kind: ai` entry
/// for [host] whose folder is named `_ai`, or null.
String? _aiClone(String ws, String host, ReposManifest manifest) {
  for (final e in manifest.presentEntries) {
    if (e.kind == RepoKind.ai &&
        e.path.split('/').last == '_ai' &&
        e.isForHost(host)) {
      return '$ws/${e.path}';
    }
  }
  return null;
}

/// The paths of the repo-based quests checked out here (`each_ai_quest`):
/// their descriptors `_ai/quest_repos/<id>.quest.yaml`, then the clones under
/// `_ai/quests/` without one whose own `quest.yaml` says `repo` or `multi`;
/// only valid ones, by id, and only those whose folder holds a `.git`.
List<String> _aiQuestPaths(String ws, String host, ReposManifest manifest) {
  final ai = _aiClone(ws, host, manifest);
  if (ai == null || !_exists('$ai/.git')) return const [];
  return [
    for (final q in aiQuestRegistry(ai).quests)
      if (_exists('$ai/${q.path}/.git')) '$ai/${q.path}',
  ];
}
