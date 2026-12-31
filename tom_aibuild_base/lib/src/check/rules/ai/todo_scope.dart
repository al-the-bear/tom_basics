/// Pass 5 of the guard, SCOPE: a live todo's `scope.files` names the files
/// it owns rather than a bare directory that hides them (ported from
/// `_ai/schemas/todo_scope.py`).
///
/// An audit once spent its time establishing that one test file had been
/// owned by two todos for a week; both scoped the bare directory around it,
/// which is what let the collision hide. "`scope.files` is what makes an
/// overlap greppable", and nothing enforced it.
///
/// Reported: a live todo naming a bare directory (an entry ending in `/`),
/// with the number of other live todos that name a file inside it — the
/// evidence of harm. A bare directory over a tree nobody else claims costs
/// nothing; one over nine explicit claims is nine ownership questions.
///
/// Not "two todos name the same path": measured, that is 124 paths in the
/// live corpus, almost all legitimate (an audit finding seven defects in one
/// file names it seven times). A check reporting 124 findings on its first
/// run gets switched off. The containment form is the same insight without
/// the noise.
///
/// Warnings: a bare directory is legitimate for a genuinely tree-wide todo;
/// the point is that it be a choice a reader can see, and a pass that
/// blocked over a judgement call would be routed around.
library;

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// A todo nobody will act on cannot collide with one somebody will.
const closedScopeStatuses = {'completed', 'cancelled'};

String _pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  _ => '$v',
};

final _pyWsEnds = RegExp(
  r'^[\t\n\x0B\x0C\r\x1C-\x1F \x85\xA0  -   '
  r'  　]+|[\t\n\x0B\x0C\r\x1C-\x1F \x85\xA0 '
  r' -     　]+$',
);

/// Python's `str.strip()`.
String _strip(String s) => s.replaceAll(_pyWsEnds, '');

/// What the guard's `scope.get("files") or []` iterates: a list's items, a
/// string's characters, a mapping's keys.
Iterable<Object?> _iterate(Object? files) => switch (files) {
  List() => files,
  String() => files.runes.map(String.fromCharCode),
  Map() => files.keys,
  _ => const [],
};

/// `(todo id, files)` for every open todo of [data] that names files.
List<(Object?, List<String>)> _live(Object? data) {
  final out = <(Object?, List<String>)>[];
  for (final todo in todosOf(data)) {
    if (closedScopeStatuses.contains(todo['status'])) continue;
    final scope = todo['scope'];
    if (scope is! Map) continue;
    final files = [
      for (final f in _iterate(scope['files']))
        if (f is String) _strip(f),
    ];
    if (files.isNotEmpty) out.add((todo['id'], files));
  }
  return out;
}

int _compareStr(String a, String b) => a.compareTo(b);

/// Every bare-directory scope in [corpus], sorted by file, todo and
/// directory.
List<AiFinding> checkScope(AiCorpus corpus) {
  final claims = <(String, Object?, String)>[];
  final bare = <(String, Object?, String)>[];
  final paths = corpus.data.keys.toList()..sort();
  for (final path in paths) {
    for (final (todoId, files) in _live(corpus.data[path])) {
      for (final entry in files) {
        if (entry.endsWith('/')) {
          bare.add((path, todoId, entry));
        } else {
          claims.add((path, todoId, entry));
        }
      }
    }
  }

  final findings = <AiFinding>[];
  for (final (path, todoId, directory) in bare) {
    final hiddenSet = <(String, String)>{
      for (final (_, owner, claimed) in claims)
        if (owner != todoId && claimed.startsWith(directory))
          (_pyStr(owner), claimed),
    };
    final hidden = hiddenSet.toList()
      ..sort((a, b) {
        final c = _compareStr(a.$1, b.$1);
        return c != 0 ? c : _compareStr(a.$2, b.$2);
      });
    final String detail;
    if (hidden.isNotEmpty) {
      final shown = hidden
          .take(3)
          .map((h) => '${h.$1}:${p.posix.basename(h.$2)}')
          .join(', ');
      final more = hidden.length > 3 ? ' (+${hidden.length - 3} more)' : '';
      detail =
          "scopes the bare directory '$directory', which contains "
          '${hidden.length} file(s) other live todos name explicitly -- '
          '$shown$more. Name the files this todo owns, so an overlap is '
          'greppable instead of needing a reader to compare prose.';
    } else {
      detail =
          "scopes the bare directory '$directory'. No other live todo names a "
          'file inside it, so nothing is hidden today -- but `scope.files` is '
          'the only mechanical record of what this todo owns. Name the files, '
          'or keep the directory deliberately if the todo really is '
          'tree-wide.';
    }
    findings.add(
      AiFinding(
        'scope-bare-directory',
        path,
        todoId: todoId == null ? null : _pyStr(todoId),
        field: 'scope.files',
        target: directory,
        detail: detail,
      ),
    );
  }

  // The guard's sort is stable: ties keep their order.
  final indexed = findings.indexed.toList()
    ..sort((a, b) {
      final x = a.$2, y = b.$2;
      var c = _compareStr(x.path ?? '', y.path ?? '');
      if (c == 0) c = _compareStr(x.todoId ?? '', y.todoId ?? '');
      if (c == 0) c = _compareStr(x.target ?? '', y.target ?? '');
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, f) in indexed) f];
}

/// None of them blocks: each is a judgement about how precisely a todo
/// describes itself, and a correctly written tree-wide todo would block.
List<AiFinding> scopeBlocking(List<AiFinding> findings) => const [];

/// The count per kind.
Map<String, int> summarizeScope(List<AiFinding> findings) {
  final out = <String, int>{};
  for (final f in findings) {
    out[f.kind] = (out[f.kind] ?? 0) + 1;
  }
  return out;
}

/// `ai.scope`: a live todo's `scope.files` names files rather than a bare
/// directory (pass 5). Warnings: the guard reports and never blocks.
class AiScopeRule extends CheckRule {
  const AiScopeRule();

  @override
  String get id => 'ai.scope';

  @override
  int get version => 1;

  @override
  String get title =>
      'A live todo\'s scope.files names the files it owns, not a bare '
      'directory';

  @override
  String get rationale =>
      'scope.files is what makes an ownership overlap greppable; a bare '
      'directory hides the files other todos claim '
      '(_ai/schemas/todo_scope.py, pass 5)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// The corpus is every todo file under the Tom root, not only `_ai`'s.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final corpus = corpusOnDisk(context.snapshot.tomRoot);
    return [for (final f in checkScope(corpus)) f.toRuleFinding(id)];
  }
}
