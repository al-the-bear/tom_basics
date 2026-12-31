/// Pass 9 of the guard, BLOCKING: a todo's `blocking` is the reverse of
/// `blocked_by` (ported from `_ai/schemas/todo_blocking.py`).
///
/// A todo's `blocking` lists the live todos whose `blocked_by` names it, so
/// the relation reads from either end. It is derived: the VS Code
/// extension's todo writers recompute it after every write
/// (`todoBlocking.ts`, `todoBlockingSync.ts`, whose rules this mirrors). A
/// writer outside the extension (a hand edit, a script, a Dart tool) does
/// not, and this pass is what notices.
///
/// The extension's rules:
///
/// - **Scope.** A todo file directly in `_ai/quests/<quest>/` belongs to
///   that quest: inside it a todo is named by its bare id, from elsewhere
///   `<quest>/<id>`. Any other todo file (a `workspace.todo.yaml`) is its
///   own scope, unnameable from outside.
/// - **Live.** Only files that are no `-archived` / `-deleted` sibling and
///   no suggestion file: a todo in a terminal file neither blocks nor is
///   blocked.
///
/// Findings, both errors (the extension keeps both ends in step, so a
/// mismatch is a write that went around it): `blocking-stale` (a `blocking`
/// entry names a todo that is not live or does not name it back) and
/// `blocking-missing` (a live todo names it in `blocked_by` and its
/// `blocking` does not list it). Since the format migration (finishvsd10)
/// a todo without any `blocking` key is held to the same rule; how many
/// there are is still counted ([BlockingResult.unmigrated]) as information.
library;

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// Whether [path] is a terminal sibling (`-archived`, `-deleted`) or a
/// suggestion file (`todos-suggested.<quest>`, no todo of the quest until
/// the user adds it).
bool isTerminalTodoFile(String path) {
  final first = p.basename(path).split('.').first;
  return first.endsWith('-archived') ||
      first.endsWith('-deleted') ||
      first.startsWith('todos-suggested');
}

/// `(scope key, quest or null)` of the todo file at absolute [abs]; [rel]
/// names a file scope.
(String, String?) blockingScopeOf(String abs, String rel) {
  final parent = p.dirname(abs);
  if (p.basename(p.dirname(parent)) == 'quests' &&
      p.basename(p.dirname(p.dirname(parent))) == '_ai') {
    final quest = p.basename(parent);
    return ('quest:$quest', quest);
  }
  return ('file:$rel', null);
}

/// The `(scope key, id)` a `blocked_by` entry written in [scopeKey] names,
/// or null.
(String, String)? resolveBlockingRef(Object? ref, String scopeKey) {
  final value = _pyStr(ref).trim();
  if (value.isEmpty) return null;
  final slash = value.indexOf('/');
  if (slash < 0) return (scopeKey, value);
  final quest = value.substring(0, slash);
  final id = value.substring(slash + 1);
  if (quest.isEmpty || id.isEmpty || id.contains('/')) return null;
  return ('quest:$quest', id);
}

String? _nameFor(
  String blockerScope,
  String? blockerQuest,
  String blockerId,
  String targetScope,
) {
  if (blockerScope == targetScope) return blockerId;
  return blockerQuest != null ? '$blockerQuest/$blockerId' : null;
}

List<String> _strings(Object? value) => value is List
    ? [
        for (final v in value)
          if (v is String && v.trim().isNotEmpty) v,
      ]
    : const [];

/// Python's `str()` of a scalar.
String _pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  _ => '$v',
};

/// What pass 9 found, and how many todos that live todos name carry no
/// `blocking` key (information, not a finding).
class BlockingResult {
  BlockingResult(this.findings, this.unmigrated);

  final List<AiFinding> findings;
  final int unmigrated;
}

/// Pass 9 over the live files of [corpus].
BlockingResult checkBlocking(AiCorpus corpus) {
  // (scope, id) -> (path, todo, quest); a later file of one scope wins, as
  // in the guard's dict.
  final live = <(String, String), (String, Map<String, Object?>, String?)>{};
  final paths = corpus.data.keys.toList()..sort();
  for (final path in paths) {
    final data = corpus.data[path];
    if (isTerminalTodoFile(path) || data is! Map) continue;
    final (scope, quest) = blockingScopeOf(corpus.absolute(path), path);
    final todos = data['todos'];
    if (todos is! List) continue;
    for (final todo in todos) {
      if (todo is Map<String, Object?> && todo['id'] is String) {
        live[(scope, todo['id'] as String)] = (path, todo, quest);
      }
    }
  }

  final expected = <(String, String), Set<String>>{};
  for (final MapEntry(key: (scope, todoId), value: (_, todo, quest))
      in live.entries) {
    for (final ref in _strings(todo['blocked_by'])) {
      final target = resolveBlockingRef(ref, scope);
      if (target == null || !live.containsKey(target)) continue;
      final name = _nameFor(scope, quest, todoId, target.$1);
      if (name != null) expected.putIfAbsent(target, () => {}).add(name);
    }
  }

  final keys = live.keys.toList()
    ..sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
  final findings = <AiFinding>[];
  var unmigrated = 0;
  for (final key in keys) {
    final (path, todo, _) = live[key]!;
    final id = key.$2;
    final want = expected[key] ?? const <String>{};
    if (!todo.containsKey('blocking') || todo['blocking'] == null) {
      if (want.isNotEmpty) unmigrated++;
    }
    final have = _strings(todo['blocking']).toSet();
    for (final name in have.difference(want).toList()..sort()) {
      findings.add(
        AiFinding(
          'blocking-stale',
          path,
          todoId: id,
          field: 'blocking',
          target: name,
          detail:
              'names $name, but no live todo of that name has $id in its '
              'blocked_by -- a write went around the extension\'s sync; drop '
              'the entry or restore the blocked_by',
        ),
      );
    }
    for (final name in want.difference(have).toList()..sort()) {
      findings.add(
        AiFinding(
          'blocking-missing',
          path,
          todoId: id,
          field: 'blocking',
          target: name,
          detail:
              '$name has $id in its blocked_by, but $id\'s blocking does not '
              'list it -- add it (the extension writes both ends; a write '
              'went around it)',
        ),
      );
    }
  }
  return BlockingResult(findings, unmigrated);
}

/// Every finding blocks: the extension keeps both ends in step, so any
/// mismatch is real.
List<AiFinding> blockingBlocking(List<AiFinding> findings) => List.of(findings);

/// `ai.blocking`: every live todo's `blocking` is exactly the live todos
/// whose `blocked_by` names it (pass 9).
class AiBlockingRule extends CheckRule {
  const AiBlockingRule();

  @override
  String get id => 'ai.blocking';

  @override
  int get version => 1;

  @override
  String get title => 'A todo\'s blocking is the reverse of blocked_by';

  @override
  String get rationale =>
      'the extension writes both ends of the relation after every write; a '
      'mismatch is a write that went around it '
      '(_ai/schemas/todo_blocking.py, pass 9)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// The corpus is every todo file under the Tom root, not only `_ai`'s.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final corpus = corpusOnDisk(context.snapshot.tomRoot);
    return [
      for (final f in blockingBlocking(checkBlocking(corpus).findings))
        f.toRuleFinding(id),
    ];
  }
}
