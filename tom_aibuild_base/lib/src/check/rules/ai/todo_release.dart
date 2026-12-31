/// Pass 12 of the `_ai` guard, the release model across todos and files
/// (ported from `_ai/schemas/todo_release.py`).
///
/// The release model of tom_todo_model adds keys whose rules span todos,
/// files and quests, which a schema cannot see: reference entries (pointers)
/// to a todo of another quest, groups with `phases`, release todos and their
/// release phase todos, candidates and change-set groups, the `product` of a
/// quest's record, and the `processes` started on a todo. The model's own
/// resolver holds the same rules; this pass holds them over the files of the
/// whole `_ai` tree.
///
/// **Scope.** A todo file directly in `<ai>/quests/<quest>/` of the `_ai`
/// checked belongs to that quest (not the machine-local `session-todo*`
/// files, not the suggested todos). A `quests/<quest>/` folder elsewhere (a
/// test fixture's tree) is no quest of this `_ai`: judging it against this
/// `_ai`'s products and ids reported errors no quest has. A todo is looked up
/// in its quest's live files, then the `-archived` and `-deleted` siblings; a
/// rename stub (a cancelled entry titled `<old>: renamed to <new>` in a
/// `-deleted` file) leads to the new id. The rules judge live todos only.
///
/// **Errors** (`ai.releases`): `refMissing`, `refDeleted`, `refStale`,
/// `refIdMismatch`, `refToRef`, `refCycle`, `phasesMembers`,
/// `phaseDependency`, `releaseFields`, `releaseInGroup`, `releaseDuplicate`,
/// `releasePhaseMembership`, `groupInTwoReleases`, `productMismatch`,
/// `productUnknown`, `candidatesDuplicate`, `candidateInTwoGroups`,
/// `changeSetDuplicate`, `changeSetMembership`.
///
/// **Warnings** (`ai.releases-advisory`, never counted by the guard):
/// `flowDefinitionMissing`, `flowStatusUnknown`, `processPositionUnknown`,
/// `projectUnknown`.
///
/// Values are turned into text as Python's `str()` does ([pyStr]), and
/// non-list values are iterated as Python iterates them ([pyIter]), so a
/// malformed field gives the same verdict on both sides.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// The kinds the guard reports and never counts.
const releaseWarningKinds = {
  'flowDefinitionMissing',
  'flowStatusUnknown',
  'processPositionUnknown',
  'projectUnknown',
};

/// The findings that count toward the guard's exit code (`blocking`).
List<AiFinding> blockingReleaseFindings(List<AiFinding> findings) => [
  for (final f in findings)
    if (!releaseWarningKinds.contains(f.kind)) f,
];

const _siblings = ['live', 'archived', 'deleted'];
final _stubTitle = RegExp(r'^(\S+): renamed to (\S+)$');

/// `STUB_TITLE.match`: Python's `$` also matches before one final newline.
RegExpMatch? _pyMatchStub(String title) =>
    _stubTitle.firstMatch(title) ??
    (title.endsWith('\n')
        ? _stubTitle.firstMatch(title.substring(0, title.length - 1))
        : null);

/// Python's `str()` of a parsed YAML value.
String pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  String s => s,
  _ => _pyRepr(v),
};

String _pyRepr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  String s => "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'",
  List<Object?> l => '[${l.map(_pyRepr).join(', ')}]',
  Map<Object?, Object?> m =>
    '{${m.entries.map((e) => '${_pyRepr(e.key)}: ${_pyRepr(e.value)}').join(', ')}}',
  _ => '$v',
};

/// Python's truth value of a parsed YAML value.
bool pyTruthy(Object? v) => switch (v) {
  null => false,
  bool b => b,
  num n => n != 0,
  String s => s.isNotEmpty,
  Iterable<Object?> i => i.isNotEmpty,
  Map<Object?, Object?> m => m.isNotEmpty,
  _ => true,
};

/// What Python's `for x in v` visits: a list's items, a mapping's keys, a
/// string's characters; nothing for a scalar (where Python would raise).
Iterable<Object?> pyIter(Object? v) => switch (v) {
  List<Object?> l => l,
  Map<Object?, Object?> m => m.keys,
  String s => s.split(''),
  _ => const [],
};

/// `v or []` iterated.
Iterable<Object?> _orEmpty(Object? v) => pyTruthy(v) ? pyIter(v) : const [];

Object? _get(Object? map, String key) => map is Map ? map[key] : null;

/// One todo entry of a quest's file.
class ReleaseEntry {
  ReleaseEntry(this.quest, this.path, this.sibling, this.data);

  final String quest;

  /// Relative to the Tom root, with `/`.
  final String path;

  /// `live`, `archived` or `deleted`.
  final String sibling;
  final Map<String, Object?> data;

  String get id => pyStr(data['id']);
  String get ref => '$quest/$id';
  bool get isPointer => data['ref'] != null;
  List<String> get members => [
    for (final m in _orEmpty(data['comprised_of'])) pyStr(m),
  ];
  bool get isGroup => data['status'] == 'group' || members.isNotEmpty;
  Object? get kind => data['group_kind'];
}

String _real(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return p.normalize(path);
    }
  }
}

/// `(quest, sibling)` of a todo file directly in `<ai>/quests/<quest>/`
/// (absolute [path]), or null for any other file. With [questsDir] (the
/// checked `_ai`'s `quests/`, absolute) only a quest folder in it counts.
(String, String)? releaseQuestFile(String path, {String? questsDir}) {
  final parent = p.dirname(p.normalize(p.absolute(path)));
  if (p.basename(p.dirname(parent)) != 'quests') return null;
  if (questsDir != null && _real(p.dirname(parent)) != _real(questsDir)) {
    return null;
  }
  var first = p.basename(path).split('.').first;
  // A suggested todo is no todo of the quest until it is added.
  if (first.startsWith('todos-suggested')) return null;
  var sibling = 'live';
  for (final state in ['archived', 'deleted']) {
    if (first.endsWith('-$state')) {
      first = first.substring(0, first.length - state.length - 1);
      sibling = state;
    }
  }
  if (first == 'session-todo') return null;
  return (p.basename(parent), sibling);
}

(String, String) _qualify(String member, String quest) {
  final i = member.indexOf('/');
  if (i < 0) return (quest, member);
  return (member.substring(0, i), member.substring(i + 1));
}

/// The quests' todos, indexed; resolved as the model's resolver does it.
class ReleaseIndex {
  /// [corpus] over the Tom root; [aiDir] the checked `_ai` (absolute), null
  /// to take every `quests/<quest>/` folder.
  ReleaseIndex(AiCorpus corpus, String? aiDir) {
    final questsDir = aiDir == null ? null : p.join(aiDir, 'quests');
    for (final rel in corpus.files) {
      if (!corpus.data.containsKey(rel)) continue;
      final where = releaseQuestFile(
        corpus.absolute(rel),
        questsDir: questsDir,
      );
      final data = corpus.data[rel];
      if (where == null || data is! Map) continue;
      final (quest, sibling) = where;
      for (final item in _orEmpty(data['todos'])) {
        if (item is! Map<String, Object?> || item['id'] == null) continue;
        final entry = ReleaseEntry(quest, rel, sibling, item);
        final byId = index.putIfAbsent(quest, () => {});
        final current = byId[entry.id];
        if (current == null ||
            _siblings.indexOf(sibling) < _siblings.indexOf(current.sibling)) {
          byId[entry.id] = entry;
        }
      }
    }
  }

  /// quest → id → entry.
  final Map<String, Map<String, ReleaseEntry>> index = {};

  Iterable<ReleaseEntry> live() sync* {
    for (final quest in index.keys.toList()..sort()) {
      for (final entry in index[quest]!.values) {
        if (entry.sibling == 'live') yield entry;
      }
    }
  }

  ReleaseEntry? find(String quest, String id) => index[quest]?[id];

  /// The record and the findings (kind, detail) on the way to it.
  (ReleaseEntry?, List<(String, String)>) resolve(String quest, String id) {
    final found = <(String, String)>[];
    final entry = find(quest, id);
    if (entry == null) {
      return (null, [('refMissing', '$quest/$id does not exist')]);
    }
    var current = entry;
    if (entry.isPointer) {
      final (tq, tid) = _qualify(pyStr(entry.data['ref']), quest);
      if (tid != entry.id) {
        found.add((
          'refIdMismatch',
          "the pointer's id ${entry.id} is not its record's id $tid",
        ));
      }
      final target = find(tq, tid);
      if (target == null) {
        return (
          null,
          [...found, ('refMissing', 'the record $tq/$tid does not exist')],
        );
      }
      if (target.isPointer) {
        return (
          null,
          [
            ...found,
            (
              'refToRef',
              '$tq/$tid is itself a pointer to ${pyStr(target.data['ref'])}: '
                  'a pointer names a record',
            ),
          ],
        );
      }
      current = target;
    }
    final chain = [current.ref];
    while (current.sibling == 'deleted') {
      final title = current.data['title'];
      final matched = _pyMatchStub(pyTruthy(title) ? pyStr(title) : '');
      if (!(matched != null &&
          matched.group(1) == current.id &&
          current.data['status'] == 'cancelled')) {
        break;
      }
      final nxt = '${current.quest}/${matched.group(2)}';
      if (chain.contains(nxt)) {
        return (
          null,
          [
            ...found,
            (
              'refCycle',
              'rename stubs lead in a circle: ${[...chain, nxt].join(' → ')}',
            ),
          ],
        );
      }
      chain.add(nxt);
      found.add((
        'refStale',
        '${current.ref} was renamed to ${matched.group(2)}',
      ));
      final target = find(current.quest, matched.group(2)!);
      if (target == null) {
        return (
          null,
          [...found, ('refMissing', 'the renamed todo $nxt does not exist')],
        );
      }
      current = target;
    }
    if (current.sibling == 'deleted') {
      found.add((
        'refDeleted',
        '${current.ref} is deleted (${p.basename(current.path)})',
      ));
    }
    return (current, found);
  }

  ReleaseEntry? record(String quest, String member) {
    final (q, i) = _qualify(member, quest);
    return resolve(q, i).$1;
  }
}

Object? _loadYamlFile(String path) {
  try {
    final text = utf8.decode(File(path).readAsBytesSync());
    return plainYaml(loadYamlNode(text));
  } on Object {
    return null;
  }
}

Set<String> _products(String aiDir, String quest) {
  final data = _loadYamlFile(p.join(aiDir, 'quests', quest, 'quest.yaml'));
  return {
    for (final x in _orEmpty(_get(data, 'products')))
      if (x is Map) pyStr(x['id']),
  };
}

typedef _Process = (bool exists, Object? definition, Object? facet);

_Process _process(String aiDir, String name, Map<String, _Process> cache) =>
    cache.putIfAbsent(name, () {
      final folder = p.join(aiDir, 'processes', name);
      return (
        Directory(folder).existsSync(),
        _loadYamlFile(p.join(folder, '$name.process.yaml')),
        _loadYamlFile(p.join(folder, '$name.flow.yaml')),
      );
    });

/// `{phase: {step: {substeps}}}` of a process definition (a gate and a
/// post-gate are steps).
Map<String, Map<String, Set<String>>> _positions(Object? definition) {
  final out = <String, Map<String, Set<String>>>{};
  for (final phase in _orEmpty(_get(definition, 'phases'))) {
    if (phase is! Map) continue;
    final steps = <String, Set<String>>{};
    for (final step in [
      ..._orEmpty(phase['steps']),
      phase['gate'],
      phase['postGate'],
    ]) {
      if (step is Map && pyTruthy(step['id'])) {
        steps[pyStr(step['id'])] = {
          for (final s in _orEmpty(step['substeps']))
            if (s is Map) pyStr(s['id']),
        };
      }
    }
    out[pyStr(phase['id'])] = steps;
  }
  return out;
}

String _orBlank(Object? v) => pyTruthy(v) ? pyStr(v) : '';

/// The `(phase, step, substep)` levels of a position: `phase/step[/substep]`,
/// a mapping with them, or a mapping with `levels` (the run state's process
/// stack; only the levels of [process] are this process's).
List<(String, String, String)> _levels(Object? position, String process) {
  if (position is String) {
    final parts = [...position.split('/'), '', '', ''];
    return [(parts[0], parts[1], parts[2])];
  }
  if (position is Map) {
    final levels = position['levels'];
    if (levels is List) {
      return [
        for (final lv in levels)
          if (lv is Map &&
              (lv['process'] == null ||
                  lv['process'] == '' ||
                  lv['process'] == process))
            (
              _orBlank(lv['phase']),
              _orBlank(lv['step']),
              _orBlank(lv['substep']),
            ),
      ];
    }
    return [
      (
        _orBlank(position['phase']),
        _orBlank(position['step']),
        _orBlank(position['substep']),
      ),
    ];
  }
  return const [];
}

/// The release model's findings over [corpus]. [aiDir] is the checked `_ai`
/// (absolute: quest records, processes); [projects] the listed project
/// names, or null to skip the `scope.projects` warning.
List<AiFinding> checkReleases(
  AiCorpus corpus,
  String aiDir, {
  Set<String>? projects,
}) {
  final c = ReleaseIndex(corpus, aiDir);
  final found = <AiFinding>[];
  final seen = <String>{};

  void add(String kind, ReleaseEntry entry, String detail) {
    final key = jsonEncode([kind, entry.path, entry.id, detail]);
    if (seen.add(key)) {
      found.add(AiFinding(kind, entry.path, todoId: entry.id, detail: detail));
    }
  }

  final processCache = <String, _Process>{};
  final productsOf = <String, Set<String>>{};
  final holders = <String, List<ReleaseEntry>>{};
  final releases = <String, List<ReleaseEntry>>{};
  final candidates = <(String, String), List<ReleaseEntry>>{};
  final changeSets = <String, List<ReleaseEntry>>{};

  for (final entry in c.live()) {
    final d = entry.data;
    if (entry.isPointer) {
      for (final (kind, detail) in c.resolve(entry.quest, entry.id).$2) {
        add(kind, entry, detail);
      }
      continue;
    }
    final quest = entry.quest;
    final known = productsOf.putIfAbsent(quest, () => _products(aiDir, quest));
    final product = d['product'];
    if (product != null && !known.contains(pyStr(product))) {
      add(
        'productUnknown',
        entry,
        "${pyStr(product)} is no product of $quest's quest.yaml",
      );
    }
    final kind = entry.kind;
    if (pyTruthy(kind) && !entry.isGroup) {
      add(
        'releaseFields',
        entry,
        'group_kind ${pyStr(kind)} on a todo that is no group',
      );
    }
    if (kind == 'release') {
      final missing = [
        for (final k in ['release', 'product'])
          if (d[k] == null) k,
      ];
      if (missing.isNotEmpty) {
        add(
          'releaseFields',
          entry,
          'a release todo needs ${missing.join(' and ')}',
        );
      } else {
        if (pyStr(d['release']).split('@').first != pyStr(product)) {
          add(
            'releaseFields',
            entry,
            'release ${pyStr(d['release'])} names another product than ${pyStr(product)}',
          );
        }
        releases.putIfAbsent(pyStr(d['release']), () => []).add(entry);
      }
    }
    if (kind == 'release_phase' && d['release_phase'] == null) {
      add('releaseFields', entry, 'a release phase todo needs release_phase');
    }
    if (kind == 'candidates') {
      if (product == null) {
        add('releaseFields', entry, 'a candidates group needs product');
      } else {
        candidates.putIfAbsent((quest, pyStr(product)), () => []).add(entry);
      }
    }
    if (kind == 'change_set') {
      final missing = [
        for (final k in ['release', 'product'])
          if (d[k] == null) k,
      ];
      if (missing.isNotEmpty) {
        add(
          'releaseFields',
          entry,
          'a change-set group needs ${missing.join(' and ')}',
        );
      } else {
        if (pyStr(d['release']).split('@').first != pyStr(product)) {
          add(
            'releaseFields',
            entry,
            'release ${pyStr(d['release'])} names another product than ${pyStr(product)}',
          );
        }
        changeSets.putIfAbsent(pyStr(d['release']), () => []).add(entry);
      }
    }
    if (entry.isGroup) {
      for (final m in entry.members) {
        final record = c.record(quest, m);
        if (record != null) {
          holders.putIfAbsent(record.ref, () => []).add(entry);
        }
      }
    }
    _checkPhases(c, entry, add);
    _checkCycle(c, entry, add);
    _checkProcesses(entry, aiDir, processCache, add);
    if (projects != null) {
      final scope = d['scope'];
      final names = scope is Map
          ? _orEmpty(pyTruthy(scope) ? scope['projects'] : null)
          : const <Object?>[];
      for (final name in names) {
        if (!projects.contains(pyStr(name))) {
          add(
            'projectUnknown',
            entry,
            'scope.projects: ${pyStr(name)} is no listed project',
          );
        }
      }
    }
  }

  for (final MapEntry(key: release, value: todos) in releases.entries) {
    if (todos.length > 1) {
      for (final t in todos) {
        add(
          'releaseDuplicate',
          t,
          'the release $release has ${todos.length} release todos: '
              '${todos.map((x) => x.ref).join(', ')}',
        );
      }
    }
  }
  for (final MapEntry(key: (quest, product), value: groups)
      in candidates.entries) {
    if (groups.length > 1) {
      for (final g in groups) {
        add(
          'candidatesDuplicate',
          g,
          'the product $product of $quest has ${groups.length} candidates groups: '
              '${groups.map((x) => x.id).join(', ')}',
        );
      }
    }
  }
  for (final MapEntry(key: release, value: groups) in changeSets.entries) {
    if (groups.length > 1) {
      for (final g in groups) {
        add(
          'changeSetDuplicate',
          g,
          'the release $release has ${groups.length} change-set groups: '
              '${groups.map((x) => x.ref).join(', ')}',
        );
      }
    }
  }
  _checkCandidateMembership(c, candidates, add);

  final releaseOf = <String, Map<String, ReleaseEntry>>{};
  for (final todos in releases.values) {
    for (final rel in todos) {
      for (final m in rel.members) {
        final record = c.record(rel.quest, m);
        if (record == null) continue;
        releaseOf.putIfAbsent(record.ref, () => {})[rel.ref] = rel;
        if (record.kind == 'release_phase') {
          for (final pm in record.members) {
            final pr = c.record(record.quest, pm);
            if (pr != null) {
              releaseOf.putIfAbsent(pr.ref, () => {})[rel.ref] = rel;
            }
          }
        }
      }
      _checkProducts(c, rel, add);
    }
  }

  for (final entry in c.live()) {
    if (entry.isPointer) continue;
    final held = holders[entry.ref] ?? const <ReleaseEntry>[];
    String heldText() =>
        held.isEmpty ? 'none' : held.map((h) => h.ref).join(', ');
    if (entry.kind == 'release' && held.isNotEmpty) {
      add(
        'releaseInGroup',
        entry,
        'a release todo is a member of no group; it is in ${heldText()}',
      );
    }
    if (entry.kind == 'release_phase' &&
        (held.length != 1 || held.first.kind != 'release')) {
      add(
        'releasePhaseMembership',
        entry,
        'a release phase todo is a member of exactly one release todo and of '
            'no other group; it is in ${heldText()}',
      );
    }
    if (entry.kind == 'change_set' && entry.data['product'] != null) {
      final product = pyStr(entry.data['product']);
      if (held.length != 1 ||
          held.first.kind != 'candidates' ||
          pyStr(held.first.data['product']) != product) {
        add(
          'changeSetMembership',
          entry,
          'a change-set group is a member of exactly the candidates group of '
              '$product; it is in ${heldText()}',
        );
      }
    }
    final inReleases = releaseOf[entry.ref];
    if (entry.isGroup && inReleases != null && inReleases.length > 1) {
      add(
        'groupInTwoReleases',
        entry,
        'a group belongs to at most one release todo; it belongs to '
            '${(inReleases.keys.toList()..sort()).join(', ')}',
      );
    }
  }
  return found;
}

typedef _Add = void Function(String kind, ReleaseEntry entry, String detail);

void _checkProcesses(
  ReleaseEntry entry,
  String aiDir,
  Map<String, _Process> cache,
  _Add add,
) {
  for (final pr in _orEmpty(entry.data['processes'])) {
    if (pr is! Map || !pyTruthy(pr['process'])) continue;
    final name = pyStr(pr['process']);
    final (exists, definition, facet) = _process(aiDir, name, cache);
    if (!exists) {
      add(
        'flowDefinitionMissing',
        entry,
        'the process $name has no folder _ai/processes/$name/',
      );
      continue;
    }
    final status = pr['status'];
    if (status != null) {
      if (facet is! Map) {
        add(
          'flowDefinitionMissing',
          entry,
          'the process $name has a status (${pyStr(status)}) and no flow facet $name.flow.yaml',
        );
      } else if (!{
        for (final s in _orEmpty(facet['statuses']))
          if (s is Map) pyStr(s['id']),
      }.contains(pyStr(status))) {
        add(
          'flowStatusUnknown',
          entry,
          '${pyStr(status)} is no status of the flow facet $name.flow.yaml',
        );
      }
    }
    final position = pr['position'];
    if (position == null) continue;
    final known = _positions(definition);
    for (final (phase, step, substep) in _levels(position, name)) {
      if (phase.isEmpty) continue;
      if (!known.containsKey(phase)) {
        add('processPositionUnknown', entry, '$name has no phase $phase');
      } else if (step.isNotEmpty && !known[phase]!.containsKey(step)) {
        add(
          'processPositionUnknown',
          entry,
          "$name's phase $phase has no step $step",
        );
      } else if (substep.isNotEmpty &&
          !(known[phase]![step] ?? const <String>{}).contains(substep)) {
        add(
          'processPositionUnknown',
          entry,
          "$name's step $phase/$step has no sub-step $substep",
        );
      }
    }
  }
}

/// A todo is a member of at most one candidates group, directly or through
/// the groups nested in it (stage, deferred and change-set groups).
void _checkCandidateMembership(
  ReleaseIndex c,
  Map<(String, String), List<ReleaseEntry>> candidates,
  _Add add,
) {
  final holders = <String, Set<String>>{};
  final records = <String, ReleaseEntry>{};
  for (final groups in candidates.values) {
    for (final group in groups) {
      final stack = [group];
      final seen = {group.ref};
      while (stack.isNotEmpty) {
        final g = stack.removeLast();
        for (final m in g.members) {
          final record = c.record(g.quest, m);
          if (record == null || seen.contains(record.ref)) continue;
          seen.add(record.ref);
          holders.putIfAbsent(record.ref, () => {}).add(group.ref);
          records[record.ref] = record;
          if (record.isGroup) stack.add(record);
        }
      }
    }
  }
  for (final MapEntry(key: ref, value: groups) in holders.entries) {
    if (groups.length > 1) {
      add(
        'candidateInTwoGroups',
        records[ref]!,
        'a todo is a member of at most one candidates group; it is in '
            '${(groups.toList()..sort()).join(', ')}',
      );
    }
  }
}

void _checkPhases(ReleaseIndex c, ReleaseEntry group, _Add add) {
  final phases = group.data['phases'];
  if (!pyTruthy(phases)) return;
  if (!group.isGroup) {
    add('phasesMembers', group, 'phases is on a group only');
    return;
  }
  final listed = [
    for (final ph in pyIter(phases))
      if (ph is List)
        for (final m in ph) pyStr(m),
  ];
  final members = group.members;
  final counts = <String, int>{};
  for (final m in listed) {
    counts[m] = (counts[m] ?? 0) + 1;
  }
  final twice = (counts.keys.where((m) => counts[m]! > 1).toSet().toList()
    ..sort());
  final extra = (listed.toSet().difference(members.toSet()).toList()..sort());
  final missing = (members.toSet().difference(listed.toSet()).toList()..sort());
  if (twice.isNotEmpty || extra.isNotEmpty || missing.isNotEmpty) {
    add(
      'phasesMembers',
      group,
      'phases must list every member of comprised_of exactly once:'
          '${twice.isNotEmpty ? ' twice ${twice.join(', ')};' : ''}'
          '${extra.isNotEmpty ? ' not a member ${extra.join(', ')};' : ''}'
          '${missing.isNotEmpty ? ' missing ${missing.join(', ')};' : ''}',
    );
  }
  final phaseOf = <String, int>{};
  final records = <String, (int, ReleaseEntry)>{};
  var k = 0;
  for (final ph in pyIter(phases)) {
    for (final m in ph is List ? ph : const <Object?>[]) {
      final r = c.record(group.quest, pyStr(m));
      if (r != null) {
        phaseOf[r.ref] = k;
        records[pyStr(m)] = (k, r);
      }
    }
    k++;
  }
  for (final (k, r) in records.values) {
    for (final dep in _orEmpty(r.data['dependencies'])) {
      final dr = c.record(r.quest, pyStr(dep));
      final dk = dr != null ? phaseOf[dr.ref] : null;
      if (dk != null && dk >= k) {
        add(
          'phaseDependency',
          group,
          '${r.ref} (phase ${k + 1}) depends on ${dr!.ref} (phase ${dk + 1}): '
              'a dependency points only to members of earlier phases',
        );
      }
    }
  }
}

/// A chain of groups and pointers from [group] back to a group on it.
void _checkCycle(ReleaseIndex c, ReleaseEntry group, _Add add) {
  if (!group.isGroup) return;
  void walk(ReleaseEntry entry, List<String> stack) {
    for (final m in entry.members) {
      final r = c.record(entry.quest, m);
      if (r == null || !r.isGroup) continue;
      final at = stack.indexOf(r.ref);
      if (at >= 0) {
        final chain = [...stack.sublist(at), r.ref];
        if (chain.first == group.ref) {
          add(
            'refCycle',
            group,
            'groups and pointers lead back: ${chain.join(' → ')}',
          );
        }
        continue;
      }
      walk(r, [...stack, r.ref]);
    }
  }

  walk(group, [group.ref]);
}

/// Members of the release todo in its quest (through release phase todos and
/// nested groups) set no other product; a member of another quest is that
/// quest's.
void _checkProducts(ReleaseIndex c, ReleaseEntry release, _Add add) {
  final product = release.data['product'];
  final seen = {release.ref};
  final frontier = [release];
  while (frontier.isNotEmpty) {
    final entry = frontier.removeLast();
    for (final m in entry.members) {
      final r = c.record(entry.quest, m);
      if (r == null || seen.contains(r.ref)) continue;
      seen.add(r.ref);
      if (r.quest != release.quest) continue;
      final pr = r.data['product'];
      if (pr != null && product != null && pyStr(pr) != pyStr(product)) {
        add(
          'productMismatch',
          r,
          'product ${pyStr(pr)} in the release ${pyStr(release.data['release'])} '
              'of product ${pyStr(product)} (${release.ref})',
        );
      }
      frontier.add(r);
    }
  }
}

/// The files that make a folder a project, as the workspace's listing reads
/// them (buildkit `:projects`, the extension's listing): every language, not
/// only Dart and npm, or a todo scoping a Python runtime is called unknown.
const projectMarkers = {
  'buildkit.yaml',
  'tsconfig.json',
  'pyproject.toml',
  'setup.py',
  'setup.cfg',
  'pom.xml',
  'build.gradle',
  'build.gradle.kts',
  'go.mod',
  'Cargo.toml',
  'CMakeLists.txt',
  'meson.build',
};

const _listingSkipped = {
  '.git',
  'node_modules',
  'build',
  '.dart_tool',
  '.venv',
  'ztmp',
  'out',
  'dist',
};

/// Python's `\w` is Unicode-aware; Dart's is ASCII, hence the classes.
final _pubspecName = RegExp(
  r'''^name:\s*['"]?([\p{L}\p{N}_.-]+)''',
  multiLine: true,
  unicode: true,
);
final _packageName = RegExp(r'"name"\s*:\s*"([^"]+)"');

/// The project names under [roots] (absolute): every `pubspec.yaml`'s and
/// `package.json`'s `name`, and the name of every folder holding one of them
/// or another project marker. A bounded walk ([depth] levels below a root
/// are entered); folders with `@` (release worktrees), dot folders, build
/// output and dependency folders are skipped; links are not followed.
Set<String> listedProjects(Iterable<String> roots, {int depth = 6}) {
  final names = <String>{};
  void walk(String dir, int level) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    final files = <String>{};
    final dirs = <String>[];
    for (final e in entries) {
      final name = p.basename(e.path);
      final isDir =
          e is Directory ||
          (e is Link && FileSystemEntity.isDirectorySync(e.path));
      if (isDir) {
        // A linked folder is listed but never entered (os.walk).
        if (e is Directory) dirs.add(name);
      } else {
        files.add(name);
      }
    }
    if (files.any(projectMarkers.contains)) names.add(p.basename(dir));
    for (final marker in ['pubspec.yaml', 'package.json']) {
      if (!files.contains(marker)) continue;
      names.add(p.basename(dir));
      final String text;
      try {
        text = utf8.decode(File(p.join(dir, marker)).readAsBytesSync());
      } on Object {
        continue;
      }
      final m = marker == 'pubspec.yaml'
          ? _pubspecName.firstMatch(text)
          : _packageName.firstMatch(text);
      if (m != null) names.add(m.group(1)!);
    }
    if (level >= depth) return;
    for (final d in dirs) {
      if (_listingSkipped.contains(d) || d.contains('@') || d.startsWith('.')) {
        continue;
      }
      walk(p.join(dir, d), level + 1);
    }
  }

  for (final root in roots) {
    walk(p.normalize(p.absolute(root)), 0);
  }
  return names;
}

/// The project names of the code workspaces below [tomRoot].
Set<String> listedProjectsOf(String tomRoot) => listedProjects([
  for (final r in codeRootsOnDisk(tomRoot))
    r.isEmpty ? tomRoot : p.joinAll([tomRoot, ...r.split('/')]),
]);

abstract class _ReleaseRuleBase extends CheckRule {
  const _ReleaseRuleBase();

  @override
  int get version => 1;

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  @override
  StagedUse get staged => StagedUse.skip;

  bool get advisory;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final tomRoot = context.snapshot.tomRoot;
    final aiDir = p.joinAll([
      tomRoot,
      ...context.scope.path.split('/').where((s) => s.isNotEmpty),
    ]);
    final found = checkReleases(
      corpusOnDisk(tomRoot),
      aiDir,
      projects: advisory ? listedProjectsOf(tomRoot) : null,
    );
    return [
      for (final f in found)
        if (releaseWarningKinds.contains(f.kind) == advisory)
          f.toRuleFinding(id),
    ];
  }
}

/// `ai.releases`: the release model's errors.
class AiReleasesRule extends _ReleaseRuleBase {
  const AiReleasesRule();

  @override
  String get id => 'ai.releases';

  @override
  String get title =>
      'Pointers resolve; phases, release todos, products and candidates '
      'groups follow the release model';

  @override
  String get rationale =>
      'The release model spans todos, files and quests, which no schema '
      'sees: a pointer to a deleted or renamed record, a release served '
      'twice, a group in two releases mislead every tool that walks the '
      'model (_ai/schemas/todo_release.py)';

  @override
  bool get advisory => false;

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['quests/*/*.todo.yaml', 'quests/*/quest.yaml']);
}

/// `ai.releases-advisory`: processes at unknown positions and statuses,
/// scoped projects nobody lists.
class AiReleasesAdvisoryRule extends _ReleaseRuleBase {
  const AiReleasesAdvisoryRule();

  @override
  String get id => 'ai.releases-advisory';

  @override
  String get title =>
      'Processes on todos name known processes, positions and statuses; '
      'scope.projects names listed projects';

  @override
  String get rationale =>
      'A process position or flow status the definition no longer has, or '
      'a project no listing knows, is a sign of drift worth a look, never '
      'a block (_ai/schemas/todo_release.py, warnings)';

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  @override
  bool get advisory => true;

  /// It reads the code workspaces' project listing: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);
}
