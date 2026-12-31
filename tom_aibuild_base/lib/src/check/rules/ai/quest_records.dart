/// Pass 11 of the `_ai` guard, QUEST RECORDS (ported from
/// `_ai/schemas/quest_records.py`): the quests' own records
/// `quests/<id>/quest.yaml`.
///
/// The quests are the folders under `_ai/quests/`; each holds a `quest.yaml`
/// with its type and repositories (schema
/// `.tom/json-schema/ai/quest.schema.json`). A repo-based quest (`repo`,
/// `multi`) has a descriptor `quest_repos/<id>.quest.yaml`: one small file
/// per quest, so a reconcile brings it everywhere without a shared list to
/// conflict over (`_ai/quests.yaml` is retired and not read). Checked:
///
/// - every quest folder has a `quest.yaml` that reads as YAML and passes the
///   schema;
/// - every `repositories:` entry is a path of the tree's composed
///   `repos.yaml` view (`.` the root), so a renamed repository shows;
/// - descriptors exist exactly for the repo-based quests and agree with the
///   record (type, url, branch, repo);
/// - the quest's key: present on every folder quest from `_ai` format
///   version 12, unique across quests;
/// - products: ids unique in a quest, a product's folder inside one of the
///   quest's repositories, no two products sharing a folder.
///
/// The guard read YAML 1.1 (PyYAML `safe_load`); the documents are read with
/// [plainYaml], which reads YAML 1.1's boolean words. PyYAML lets a
/// duplicate key win silently where `package:yaml` refuses it: such a file
/// is a `does not read as YAML` finding here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../../json_schema/json_schema_validator.dart';
import '../../../json_schema/python_semantics.dart';
import '../../rule.dart';
import 'ai_support.dart';

const _record = 'quest.yaml';
const _descriptors = 'quest_repos';
const _stubSuffix = '.quest.yaml';
const _setupKeys = ['type', 'url', 'branch', 'repo'];
const _repoBased = ['repo', 'multi'];

/// The schema, relative to the Tom root.
const questSchemaPath = '.tom/json-schema/ai/quest.schema.json';

/// The `_ai` format version that gives every folder quest its key.
const keysFormatVersion = 12;

const _deep = DeepCollectionEquality();

Object? _load(String file) => plainYaml(
  loadYamlNode(
    utf8.decode(File(file).readAsBytesSync()),
    sourceUrl: Uri.file(file),
  ),
);

/// Python's `str()` of a scalar.
String _pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  _ => '$v',
};

/// Python's iteration of `x or []`: a list's items, a string's characters, a
/// mapping's keys.
Iterable<Object?> _iter(Object? v) {
  if (v == null || v == false || v == 0 || v == '') return const [];
  if (v is List) return v;
  if (v is String) return v.split('');
  if (v is Map) return v.keys;
  throw StateError('not iterable: ${pyRepr(v)}');
}

Object? _get(Object? data, String key) => data is Map ? data[key] : null;

/// The repository paths of the tree's composed `repos.yaml` view (`.` the
/// root; each cloned workspace's own file below its path, nested ones too),
/// or null without the root's `repos.yaml`.
Set<String>? questRepoPaths(String root) {
  final f = p.join(root, 'repos.yaml');
  if (!File(f).existsSync()) return null;
  final out = {'.'};
  void add(String file, String prefix, int depth) {
    final loaded = _load(file);
    final data = (loaded == null || loaded == false)
        ? const <String, Object?>{}
        : loaded;
    if (data is! Map) throw StateError('$file holds no mapping');
    for (final e in _iter(data['repos'])) {
      if (e is! Map) continue;
      final pth = e['path'];
      if (pth == null || pth == false || pth == '' || pth == 0) continue;
      final path = prefix.isEmpty ? _pyStr(pth) : '$prefix/${_pyStr(pth)}';
      out.add(path);
      final nested = p.join(root, path, 'repos.yaml');
      if (e['kind'] == 'workspace' && depth < 8 && File(nested).existsSync()) {
        add(nested, path, depth + 1);
      }
    }
  }

  add(f, '', 0);
  return out;
}

/// The schema errors of [data] as `(where, message)`, in the shape and
/// wording of Python's `jsonschema` (Draft 2020-12), sorted by path; `where`
/// is `(top)` at the root.
List<(String, String)> questSchemaErrors(
  JsonSchemaValidator validator,
  Object? data,
) => [
  for (final e in sortedByPath(validator.errors(data)))
    (e.path.isEmpty ? '(top)' : e.location, e.message),
];

/// `(path, reason)` for every finding of the `_ai` at absolute [aiDir]; the
/// path relative to it, with `/`. [root]: the Tom root (default: beside the
/// real `_ai`). [schema]: false skips the schema; true loads it from
/// [root] (skipped when the file is not there).
List<(String, String)> checkQuestRecords(
  String aiDir, {
  String? root,
  bool schema = true,
}) {
  root ??= p.dirname(Directory(aiDir).resolveSymbolicLinksSync());
  JsonSchemaValidator? validator;
  if (schema) {
    final f = File(p.join(root, questSchemaPath));
    if (f.existsSync()) {
      validator = JsonSchemaValidator(jsonDecode(f.readAsStringSync()));
    }
  }
  final known = questRepoPaths(root);
  final qdir = p.join(aiDir, 'quests');
  final found = <(String, String)>[];
  final records = <String, Map<Object?, Object?>>{};
  List<String> list(String dir) => Directory(dir).existsSync()
      ? (Directory(dir).listSync().map((e) => p.basename(e.path)).toList()
          ..sort())
      : <String>[];
  final folders = [
    for (final n in list(qdir))
      if (FileSystemEntity.isDirectorySync(p.join(qdir, n)) &&
          !n.startsWith('.'))
        n,
  ];
  final ddir = p.join(aiDir, _descriptors);
  final stubs = <String, String>{
    for (final n in list(ddir))
      if (n.endsWith(_stubSuffix) &&
          FileSystemEntity.isFileSync(p.join(ddir, n)))
        n.substring(0, n.length - _stubSuffix.length): n,
  };

  bool judge(String rel, Object? data) {
    if (data is! Map) {
      found.add((rel, 'is no mapping (type, repositories, ...)'));
      return false;
    }
    if (validator != null) {
      for (final (where, message) in questSchemaErrors(validator, data)) {
        found.add((rel, 'schema: $where: $message'));
      }
    }
    if (known != null) {
      for (final r in _iter(data['repositories'])) {
        if (r is String && !known.contains(r)) {
          found.add((
            rel,
            'repositories: `$r` is no path of the tree\'s repos.yaml (the '
                'root\'s and the workspaces\')',
          ));
        }
      }
    }
    return true;
  }

  for (final q in folders) {
    final rel = 'quests/$q/$_record';
    final f = p.join(qdir, q, _record);
    if (!File(f).existsSync()) {
      found.add((
        rel,
        'missing: every quest folder has its quest.yaml (type, repositories)',
      ));
      continue;
    }
    final Object? data;
    try {
      data = _load(f);
    } on Object catch (e) {
      found.add((rel, 'does not read as YAML (${_message(e)})'));
      continue;
    }
    if (judge(rel, data)) {
      final record = data as Map<Object?, Object?>;
      records[q] = record;
      if (_repoBased.contains(record['type']) && !stubs.containsKey(q)) {
        found.add((
          rel,
          'a ${_pyStr(record['type'])} quest needs its descriptor '
              '$_descriptors/$q$_stubSuffix',
        ));
      }
    }
  }

  for (final q in stubs.keys.toList()..sort()) {
    final name = stubs[q]!;
    final rel = '$_descriptors/$name';
    final Object? data;
    try {
      data = _load(p.join(ddir, name));
    } on Object catch (e) {
      found.add((rel, 'does not read as YAML (${_message(e)})'));
      continue;
    }
    if (!judge(rel, data)) continue;
    final map = data as Map<Object?, Object?>;
    if (!_repoBased.contains(map['type'])) {
      found.add((
        rel,
        'a descriptor is only for a repo-based quest (type repo or multi)',
      ));
    } else if (records[q] case final record?) {
      final differ = [
        for (final k in _setupKeys)
          if (!_deep.equals(record[k], map[k])) k,
      ];
      if (differ.isNotEmpty) {
        found.add((
          rel,
          'differs from quests/$q/$_record (${differ.join(', ')})',
        ));
      }
    }
  }

  found.addAll(
    questKeysAndProducts(records, _formatVersion(aiDir) >= keysFormatVersion),
  );
  return found;
}

String _message(Object e) => switch (e) {
  YamlException(:final message) => message,
  FormatException(:final message) => message,
  FileSystemException(:final message) => message,
  _ => '$e',
};

/// Whether root-relative [folder] lies in repository path [repo] (`.` the
/// root).
bool _inside(String folder, String repo) {
  if (repo == '.') return true;
  var r = repo;
  while (r.endsWith('/')) {
    r = r.substring(0, r.length - 1);
  }
  return folder == repo || folder.startsWith('$r/');
}

/// The version `format-version.yaml` names; 0 without a readable one.
int _formatVersion(String aiDir) {
  try {
    final v = _get(_load(p.join(aiDir, 'format-version.yaml')), 'version');
    return v is int ? v : 0;
  } on Object {
    return 0;
  }
}

/// The key and product findings over every quest's record ({quest: data}).
List<(String, String)> questKeysAndProducts(
  Map<String, Map<Object?, Object?>> records, [
  bool keysRequired = true,
]) {
  final found = <(String, String)>[];
  final keys = <String, String>{};
  final folders = <String, String>{};
  for (final q in records.keys.toList()..sort()) {
    final data = records[q]!;
    final rel = 'quests/$q/$_record';
    final key = data['key'];
    if (key == null) {
      if (keysRequired && data['type'] == 'folder') {
        found.add((
          rel,
          'key: missing (the quest\'s short key for its issue ids; the _ai '
              'format migration writes it)',
        ));
      }
    } else if (key is String) {
      if (keys.containsKey(key)) {
        found.add((
          rel,
          'key `$key` is quest ${keys[key]}\'s key too: keys are unique '
              'across quests',
        ));
      } else {
        keys[key] = q;
      }
    }
    final repos = [
      for (final r in _iter(data['repositories']))
        if (r is String) r,
    ];
    final seen = <Object?>{};
    for (final pr in _iter(data['products'])) {
      if (pr is! Map) continue;
      final pid = pr['id'];
      if (seen.contains(pid)) {
        found.add((rel, 'products: the id `${_pyStr(pid)}` is there twice'));
      }
      seen.add(pid);
      final folder = pr['folder'];
      if (folder is! String) continue;
      if (!repos.any((r) => _inside(folder, r))) {
        found.add((
          rel,
          'products: `${_pyStr(pid)}`\'s folder `$folder` lies in none of '
              'the quest\'s repositories',
        ));
      }
      if (folders.containsKey(folder)) {
        found.add((
          rel,
          'products: `${_pyStr(pid)}`\'s folder `$folder` is '
              '${folders[folder]}\'s folder too',
        ));
      } else {
        folders[folder] = '`${_pyStr(pid)}@$q`';
      }
    }
  }
  return found;
}

/// The sweep's findings for the `_ai` at [scope] of [tomRoot]: one
/// `quest-record` per finding, the reason its detail; a broken read is one
/// `not-measured` finding (the guard counts it as a failure).
List<AiFinding> questRecordFindings(String tomRoot, String scope) {
  final prefix = scope.isEmpty ? '' : '$scope/';
  final aiDir = scope.isEmpty
      ? tomRoot
      : p.joinAll([tomRoot, ...scope.split('/')]);
  try {
    return [
      for (final (path, reason) in checkQuestRecords(aiDir, root: tomRoot))
        AiFinding('quest-record', '$prefix$path', detail: reason),
    ];
  } on Object catch (e) {
    return [
      AiFinding('not-measured', scope.isEmpty ? null : scope, detail: '$e'),
    ];
  }
}

/// `ai.quest-records`.
class AiQuestRecordsRule extends CheckRule {
  const AiQuestRecordsRule();

  @override
  String get id => 'ai.quest-records';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every quest folder has a valid quest.yaml naming known repositories';

  @override
  String get rationale =>
      'the quests are the folders; their records say the type and the '
      'repositories, and a renamed repository or a missing descriptor must '
      'show (_ai/schemas/quest_records.py, pass 11)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// It reads the tree's repos.yaml files and the quest schema.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    for (final f in questRecordFindings(
      context.snapshot.tomRoot,
      context.scope.path,
    ))
      f.toRuleFinding(id),
  ];
}
