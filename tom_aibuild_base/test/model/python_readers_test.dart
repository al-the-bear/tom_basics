/// The model's repositories against the two Python readers it replaces, on
/// this host's live tree: the fleet skills' `.claude/skills/_lib/repos.py`
/// (the composed `repos.yaml` view, the unknown clones) and the agent
/// container's `_bin/workspace_repos.py` (the cloned entries). Presence
/// differs per host, so the test is run on every fleet host (mbp, bigbeast,
/// legiondary01); it reads the tree and writes nothing.
///
/// Compared, per class: every entry of the view (path, kind, branch, pin,
/// url, hosts, the file that lists it, present or not), the entries cloned
/// here, the entries this host should have and has not (missing), the
/// unmanaged clones, the quest checkouts and the unknown clones. The
/// tool-owned clones (run worktrees under `.worktrees/`, the bare clones of
/// `_ai/.quest-repos/`) have no class in the Python readers, which leave them
/// out as no repositories: the model's must appear in none of the Python
/// readers' lists.
///
/// One difference is decided, not fixed: the model looks for unknown clones
/// the way tom_build_base's `RepoSet` walks, leaving out hidden folders,
/// names holding `@` and the always-skipped folders (`ztmp`, `build`,
/// `node_modules`, `coverage`, `__pycache__`, `.dart_tool`, ...), while
/// `repos.py` enters every folder that is no symlink but `ztmp*`,
/// `node_modules`, `.dart_tool`, `.worktrees`, `.git` and `build`. A clone
/// the Python walk finds in a folder the model leaves out is printed and not
/// counted as a difference. (An `unmanaged:` clone in such a folder is
/// classed by the model all the same.)
///
/// The live root is the folder holding `.tom/tom_root.yaml` above this
/// package (or `TOM_LIVE_ROOT`); the readers are the root's and the agent
/// container's (or the files `TOM_REPOS_PY` and `TOM_WORKSPACE_REPOS_PY`
/// name: a host whose checkout is behind is run with the readers' current
/// code, its own tree as the data, without a reconcile). Without the Python
/// readers the test is skipped.
///
/// Test IDs: AIBBAS-PYR-1..2.
@Tags(['live-tree'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The Python side: both readers loaded as modules, their answers as one
/// JSON document. Arguments: the root, the host id, `repos.py`,
/// `workspace_repos.py`. workspace_repos.py is handed the same `repos.py`
/// module it would load from the root.
const _helper = r'''
import importlib.util, json, os, sys

root, host, repos_py, wsr_py = sys.argv[1:5]

def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

repos = load("repos", repos_py)
wsr = load("workspace_repos", wsr_py)
wsr._repos_reader = lambda _root: repos

view = repos.compose(os.path.join(root, "repos.yaml"), root)
entries = [{
    "path": e["path"], "kind": e["kind"], "branch": e.get("branch"),
    "pin": e.get("pin"), "url": e["url"], "hosts": e.get("hosts"),
    "workspace": e.get("workspace", ""), "present": e.get("present", True),
} for e in view.repos]
present = [e for e in view.repos if e.get("present", True)]

def cloned(rel):
    return os.path.exists(os.path.join(root, *rel.split("/"), ".git"))

ai_paths = [e["path"] for e in present if e["kind"] == "ai"]
quest_clones = []
for ai in ai_paths:
    quests = os.path.join(root, *ai.split("/"), "quests")
    if os.path.isdir(quests):
        for name in sorted(os.listdir(quests)):
            rel = f"{ai}/quests/{name}"
            if cloned(rel) and repos.is_quest_checkout(rel, ai_paths):
                quest_clones.append(rel)

unmanaged = [u["path"] for u in view.unmanaged]
print(json.dumps({
    "findings": view.findings,
    "entries": entries,
    "cloned": [r for r in wsr.repositories(root, kinds=repos.KINDS, root=root) if r],
    "missing": [e["path"] for e in present
                if repos.for_host(e, host) and not cloned(e["path"])],
    "unmanaged": [u for u in unmanaged if cloned(u)],
    "questClones": quest_clones,
    "unknown": repos.unknown_repos(root, {e["path"] for e in view.repos},
                                   set(unmanaged), ai_paths),
}))
''';

/// The Tom root above this package (live-root: ok -- this test's subject is
/// this host's live tree, which it only reads).
Future<String?> _liveRoot() async {
  final env = Platform.environment['TOM_LIVE_ROOT'];
  if (env != null && env.isNotEmpty) return p.normalize(p.absolute(env));
  final lib = await Isolate.resolvePackageUri(
    Uri.parse('package:tom_aibuild_base/tom_aibuild_base.dart'),
  );
  if (lib == null) return null;
  for (var dir = p.dirname(lib.toFilePath()); ; dir = p.dirname(dir)) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    if (p.dirname(dir) == dir) return null;
  }
}

/// The agent container under [root]: the folder holding
/// `_bin/workspace_repos.py`, found among the workspace entries.
String? _container(String root, WorkspaceModel model) {
  for (final w in model.presentWorkspaceFolders) {
    if (File(
      p.join(w.absolutePath, '_bin', 'workspace_repos.py'),
    ).existsSync()) {
      return w.absolutePath;
    }
  }
  return null;
}

List<String> _sorted(Iterable<Object?> xs) =>
    [for (final x in xs) '$x']..sort();

void main() {
  String? root;
  String? container;
  WorkspaceModel? model;
  Map<String, Object?> python = const {};

  setUpAll(() async {
    root = await _liveRoot();
    if (root == null) return;
    final env = Platform.environment;
    final reposPy = File(
      env['TOM_REPOS_PY'] ??
          p.join(root!, '.claude', 'skills', '_lib', 'repos.py'),
    );
    if (!reposPy.existsSync()) return;
    model = await WorkspaceModel.discover(root!);
    container = _container(root!, model!);
    final wsrPy =
        env['TOM_WORKSPACE_REPOS_PY'] ??
        (container == null
            ? null
            : p.join(container!, '_bin', 'workspace_repos.py'));
    if (wsrPy == null || !File(wsrPy).existsSync()) return;
    final tmp = Directory.systemTemp.createTempSync('aibb_pyr_');
    try {
      final script = File(p.join(tmp.path, 'readers.py'))
        ..writeAsStringSync(_helper);
      final (exe, pre) = Platform.isWindows
          ? ('py', ['-3'])
          : ('python3', <String>[]);
      final r = await Process.run(exe, [
        ...pre,
        script.path,
        root!,
        model!.host,
        reposPy.path,
        wsrPy,
      ]);
      if (r.exitCode != 0) {
        throw StateError('the Python readers failed: ${r.stderr}');
      }
      python = jsonDecode(r.stdout as String) as Map<String, Object?>;
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });

  List<String> pyList(String key) => _sorted(python[key]! as List<Object?>);

  List<String> modelClass(RepoClass c) => _sorted([
    for (final r in model!.repositories)
      if (r.repoClass == c && !r.isRoot) r.path,
  ]);

  test('AIBBAS-PYR-1: the entries of the composed view: path, kind, branch, '
      'pin, url, hosts, the file listing it, present', () {
    if (python.isEmpty) {
      markTestSkipped('no live Tom root with the Python readers here');
      return;
    }
    expect(python['findings'], isEmpty);
    String row(Object? e) {
      final m = e! as Map<String, Object?>;
      return [
        m['path'],
        m['kind'],
        m['branch'] ?? '-',
        m['pin'] ?? '-',
        m['url'],
        (m['hosts'] as List<Object?>?)?.join(',') ?? '*',
        m['workspace'],
        m['present'],
      ].join(' | ');
    }

    expect(
      _sorted([
        for (final e in model!.entries)
          [
            e.path,
            e.kind.name,
            e.branch ?? '-',
            e.pin ?? '-',
            e.url,
            e.hosts?.join(',') ?? '*',
            e.workspace,
            e.present,
          ].join(' | '),
      ]),
      _sorted([for (final e in python['entries']! as List<Object?>) row(e)]),
    );
  });

  test('AIBBAS-PYR-2: the clones on this host, class by class: entry, '
      'missing, unmanaged, quest clone, unknown; tool-owned in no Python '
      'list', () {
    if (python.isEmpty) {
      markTestSkipped('no live Tom root with the Python readers here');
      return;
    }
    expect(modelClass(RepoClass.entry), pyList('cloned'), reason: 'entry');
    expect(modelClass(RepoClass.missing), pyList('missing'), reason: 'missing');
    expect(
      modelClass(RepoClass.unmanaged),
      pyList('unmanaged'),
      reason: 'unmanaged',
    );
    expect(
      modelClass(RepoClass.questClone),
      pyList('questClones'),
      reason: 'quest clone',
    );
    bool modelSkips(String rel) => rel
        .split('/')
        .any(
          (n) => isSkippedFolderName(n) || RepoSet.skippedFolders.contains(n),
        );
    final skipped = pyList('unknown').where(modelSkips).toList();
    if (skipped.isNotEmpty) {
      print(
        '[python readers] unknown clones in folders the model leaves out '
        '(decided difference): ${skipped.join(', ')}',
      );
    }
    expect(modelClass(RepoClass.unknown), [
      for (final u in pyList('unknown'))
        if (!modelSkips(u)) u,
    ], reason: 'unknown');
    final pythonPaths = {
      for (final key in ['cloned', 'unknown', 'unmanaged', 'questClones'])
        ...pyList(key),
    };
    final toolOwned = [
      ...modelClass(RepoClass.toolOwned),
      for (final r in model!.repositories)
        for (final w in r.worktrees) w.path,
    ];
    expect(toolOwned.where(pythonPaths.contains), isEmpty);
    print(
      '[python readers] host ${model!.host}: '
      '${model!.entries.length} entries, '
      '${modelClass(RepoClass.entry).length} cloned, '
      '${modelClass(RepoClass.missing).length} missing, '
      '${modelClass(RepoClass.unknown).length} unknown, '
      '${toolOwned.length} tool-owned',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
