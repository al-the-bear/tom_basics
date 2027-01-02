/// The repo-based quests of an `_ai`: the port of
/// `.claude/skills/_lib/ai_quests.py` (al_the_bear 02_aifmt-1, questrec2).
///
/// The quests ARE the folders under `_ai/quests/`. A folder quest is tracked
/// in `_ai` and walked with it. A repo-based quest is ignored in `_ai`; it
/// has a descriptor `_ai/quest_repos/<id>.quest.yaml`:
///
/// * `type: repo` — `_ai/quests/<id>/` is a clone of `url`, branch `branch`
///   (default main);
/// * `type: multi` — `_ai/quests/<id>/` is a worktree of the bare clone
///   `_ai/.quest-repos/<repo.name>.git`, branch `quest/<id>`.
///
/// A repo-based quest checked out here without a descriptor is read from
/// its own `quests/<id>/quest.yaml`. No descriptor and no checkout means no
/// repo-based quest, which is no error. A workspace picks its quests in
/// `_ai/workspaces/<workspace>.yaml` (`quests:`); without a list every quest
/// is picked.
///
/// Why not tom_aibuild_base's `AiState`: it reads the same files for the
/// workspace model, but with another contract — every folder quest, the
/// record merged over the descriptor, a quest id never checked, a problem
/// worded for the model. The skills need ai_quests.py's: the descriptor
/// alone when there is one, a checkout's record only for a `repo` / `multi`
/// quest with a `.git`, and the problems in ai_quests.py's words (`check`
/// prints them, the fleet reads them).
///
/// [aiQuestRegistry] is the shared registry: `:skill-fleet-status`, the
/// stash triage and the AI skills read it.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// One repo-based quest (a row of `ai_quests.py rows`): `bare` and `path`
/// relative to the `_ai`, with `/` (`bare` is `-` for a repo quest).
typedef AiQuest = ({
  String id,
  String type,
  String branch,
  String url,
  String bare,
  String path,
});

/// The descriptors' folder (`DESCRIPTORS`).
const aiQuestDescriptors = 'quest_repos';

/// The suffix of a descriptor (`SUFFIX`).
const aiQuestSuffix = '.quest.yaml';

/// A checkout's record (`RECORD`).
const aiQuestRecord = 'quest.yaml';

/// The bare clones' folder of the multi-quest repositories (`QUEST_REPOS`).
const aiQuestRepos = '.quest-repos';

/// The branch of a repo quest without one (`DEFAULT_BRANCH`).
const aiQuestDefaultBranch = 'main';

/// ai_quests.py's usage: its module docstring, verbatim (`sys.exit(__doc__)`
/// prints it).
const aiQuestsUsage =
    r'''The repo-based quests of an `_ai` for the AI skills (al_the_bear 02_aifmt-1, questrec2).

The quests ARE the folders under `_ai/quests/`. A folder quest is tracked in
`_ai` and walked with it. A repo-based quest is ignored in `_ai`; it has a
descriptor `_ai/quest_repos/<id>.quest.yaml` (tracked in `_ai`, so every host
learns of it at its next reconcile; written by the Tom AI extension when the quest
is created or added; schema `.tom/json-schema/ai/quest.schema.json`):

  type: repo     `_ai/quests/<id>/` is a clone of `url`,    -> walked like a code
  url, branch    branch `branch` (default main)                repository
  type: multi    `_ai/quests/<id>/` is a worktree of the     -> one fetch per bare
  repo: {name,   bare clone `_ai/.quest-repos/<name>.git`,     clone, a merge per
         url}    branch `quest/<id>`                           worktree

A repo-based quest checked out here without a descriptor is read from its own
`quests/<id>/quest.yaml` (the same keys). There is no list of every quest (the
former `_ai/quests.yaml` is retired, questrec3). No descriptor and no checkout means no
repo-based quest at all, which is no error.

A workspace picks its quests in `_ai/workspaces/<workspace>.yaml` (`quests:`);
without a list every quest is picked.

Commands (tab-separated rows, no header; the bash side is `_lib/ai_quests_lib.sh`):

  rows   <ai> [--workspace W]   every repo-based quest (picked by W when given):
                                id, type, branch, url, bare (multi: the bare
                                clone, repo: `-`), path - both relative to
                                `_ai` with `/` (the bash side joins them, so
                                Windows keeps its Git Bash form)
  check  <ai>                   problems of the descriptors, one per line; exit 1
                                when there are any
''';

/// Python's `re.match(r"^[A-Za-z0-9_]+$")`: `$` also before a final newline.
bool aiQuestIdValid(String id) => RegExp(r'^[A-Za-z0-9_]+\n?$').hasMatch(id);

/// Python's truthiness of a YAML value.
bool _truthy(Object? v) => switch (v) {
  null => false,
  final bool b => b,
  final num n => n != 0,
  final String s => s.isNotEmpty,
  final Iterable<Object?> l => l.isNotEmpty,
  final Map<Object?, Object?> m => m.isNotEmpty,
  _ => true,
};

/// Python's `str()` of a YAML scalar.
String _pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  _ => '$v',
};

/// Python's `repr()` of the `type` value a problem names.
String _pyRepr(Object? v) {
  if (v is! String) return _pyStr(v);
  final q = v.contains("'") && !v.contains('"') ? '"' : "'";
  final body = v
      .replaceAll(r'\', r'\\')
      .replaceAll('\n', r'\n')
      .replaceAll('\t', r'\t');
  return q == "'" ? "'${body.replaceAll("'", r"\'")}'" : '"$body"';
}

/// A file that does not read as YAML.
class _Unreadable {
  const _Unreadable(this.message);
  final String message;
}

/// `_load`: the YAML of [file], null when it is missing, [_Unreadable] when
/// it does not parse.
Object? _load(String file) {
  final f = File(file);
  if (!f.existsSync()) return null;
  try {
    return loadYaml(f.readAsStringSync());
  } on YamlException catch (e) {
    return _Unreadable(e.message);
  } on FileSystemException catch (e) {
    return _Unreadable(e.message);
  }
}

List<String> _sortedNames(String dir) {
  if (FileSystemEntity.typeSync(dir) != FileSystemEntityType.directory) {
    return const [];
  }
  return [for (final e in Directory(dir).listSync()) p.basename(e.path)]
    ..sort();
}

bool _exists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

/// `_setups`: `{id: (setup, where)}` — the descriptors, then the records of
/// repo-based quests checked out here that have none.
Map<String, ({Object? data, String where})> _setups(
  String ai,
  List<String> problems,
) {
  final found = <String, ({Object? data, String where})>{};
  final ddir = p.join(ai, aiQuestDescriptors);
  for (final name in _sortedNames(ddir)) {
    if (!name.endsWith(aiQuestSuffix)) continue;
    final id = name.substring(0, name.length - aiQuestSuffix.length);
    final where = '$aiQuestDescriptors/$name';
    if (!aiQuestIdValid(id)) {
      problems.add('$where: `$id` is no valid quest id');
      continue;
    }
    final data = _load(p.join(ddir, name));
    if (data is _Unreadable) {
      problems.add('$where: does not read as YAML (${data.message})');
      continue;
    }
    found[id] = (data: data, where: where);
  }
  final qdir = p.join(ai, 'quests');
  for (final id in _sortedNames(qdir)) {
    if (found.containsKey(id) ||
        !aiQuestIdValid(id) ||
        !_exists(p.join(qdir, id, '.git'))) {
      continue;
    }
    final where = 'quests/$id/$aiQuestRecord';
    final data = _load(p.join(qdir, id, aiQuestRecord));
    if (data is _Unreadable) {
      problems.add('$where: does not read as YAML (${data.message})');
      continue;
    }
    if (data is Map && const ['repo', 'multi'].contains(data['type'])) {
      found[id] = (data: data, where: where);
    }
  }
  return found;
}

/// `registry`: the valid repo-based quests of the `_ai` at [ai], sorted by
/// id, and the problems of the descriptors, in ai_quests.py's words.
({List<AiQuest> quests, List<String> problems}) aiQuestRegistry(String ai) {
  final problems = <String>[];
  final out = <AiQuest>[];
  final setups = _setups(ai, problems);
  for (final id in setups.keys.toList()..sort()) {
    final (:data, :where) = setups[id]!;
    if (data is! Map) {
      problems.add('$where: is no mapping (type, url, ...)');
      continue;
    }
    final quest = _quest(id, data, where, problems);
    if (quest != null) out.add(quest);
  }
  return (quests: out, problems: problems);
}

AiQuest? _quest(String id, Map q, String where, List<String> problems) {
  final kind = q['type'];
  final path = 'quests/$id';
  if (kind == 'repo') {
    if (!_truthy(q['url'])) {
      problems.add('$where: type repo without url');
      return null;
    }
    return (
      id: id,
      type: 'repo',
      branch: _truthy(q['branch']) ? _pyStr(q['branch']) : aiQuestDefaultBranch,
      url: _pyStr(q['url']),
      bare: '-',
      path: path,
    );
  }
  if (kind == 'multi') {
    final repo = q['repo'] is Map ? q['repo'] as Map : const {};
    final name = repo['name'];
    final url = repo['url'];
    if (!_truthy(name) || !aiQuestIdValid(_pyStr(name)) || !_truthy(url)) {
      problems.add('$where: type multi without repo: {name, url}');
      return null;
    }
    return (
      id: id,
      type: 'multi',
      branch: 'quest/$id',
      url: _pyStr(url),
      bare: '$aiQuestRepos/${_pyStr(name)}.git',
      path: path,
    );
  }
  problems.add(
    '$where: type ${_pyRepr(kind)} - a descriptor is only for a repo or '
    'multi quest',
  );
  return null;
}

/// Thrown when a workspace's quest list does not read.
class AiQuestsUnreadable implements Exception {
  const AiQuestsUnreadable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `picked`: the quest ids [workspace] picks, or null (every quest: no
/// workspace, no file, no `quests:` list). Throws [AiQuestsUnreadable] for
/// a list file that does not parse.
Set<String>? aiQuestPicked(String ai, String? workspace) {
  if (workspace == null || workspace.isEmpty) return null;
  final file = p.join(ai, 'workspaces', '$workspace.yaml');
  final data = _load(file);
  if (data is _Unreadable) {
    throw AiQuestsUnreadable('$file: ${data.message}');
  }
  if (data is! Map || data['quests'] is! List) return null;
  return {for (final q in data['quests'] as List) _pyStr(q)};
}

/// One registry row as `rows` prints it.
String aiQuestRow(AiQuest q) =>
    [q.id, q.type, q.branch, q.url, q.bare, q.path].join('\t');

/// `ai_quests.py <argv>`: `rows <ai> [--workspace W]` or `check <ai>`, its
/// lines written to [out] and [err]; answers the exit code (1 for a usage
/// error, after the usage on [err]).
int aiQuestsMain(List<String> argv, StringSink out, StringSink err) {
  if (argv.length < 2 || !const ['rows', 'check'].contains(argv[0])) {
    err.writeln(aiQuestsUsage);
    return 1;
  }
  final cmd = argv[0];
  final ai = p.normalize(p.absolute(argv[1]));
  String? workspace;
  final at = argv.indexOf('--workspace');
  if (at >= 0) {
    if (at + 1 >= argv.length) {
      err.writeln('ai_quests: --workspace needs a value');
      return 1;
    }
    workspace = argv[at + 1];
  }
  final (:quests, :problems) = aiQuestRegistry(ai);
  if (cmd == 'check') {
    problems.forEach(out.writeln);
    return problems.isEmpty ? 0 : 1;
  }
  for (final pr in problems) {
    err.writeln('ai_quests: $pr');
  }
  final Set<String>? want;
  try {
    want = aiQuestPicked(ai, workspace);
  } on AiQuestsUnreadable catch (e) {
    err.writeln('ai_quests: $e');
    return 1;
  }
  for (final q in quests) {
    if (want != null && !want.contains(q.id)) continue;
    out.writeln(aiQuestRow(q));
  }
  return 0;
}
