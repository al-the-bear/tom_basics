/// Pass 8 of the guard, OWNERSHIP: a todo file outside `_ai` that nothing
/// owns (ported from `_ai/schemas/todo_ownership.py`).
///
/// A `*.todo.yaml` is owned in one of two ways. Inside `_ai` it belongs to a
/// quest. Outside `_ai` there is exactly one kind: `workspace.todo.yaml`, one
/// per workspace root, beside the root's `.code-workspace` file. Any other
/// todo file outside `_ai` is owned by nobody.
///
/// A pass because a stray file validates: `workspace.backup.todo.yaml` sat
/// in a workspace root for seven months after the backup mechanism that
/// wrote it was removed, and every sweep validated it again. A file that
/// validates forever is not caught by checking what is in it.
///
/// Kinds: `stray-todo-file` (outside `_ai`, not named `workspace.todo.yaml`)
/// and `misplaced-workspace-todo` (named so, in a folder that holds no
/// `.code-workspace` file). Warnings: a stray file is a question for a
/// person, and refusing to converge over one would leave the fleet
/// divergent, the worse state.
///
/// What was looked at is part of the answer ([OwnershipMeasure.state]): a
/// root with an `_ai` and no todo file outside it was not reached, since
/// every workspace root carries a `workspace.todo.yaml`; the rule reports
/// that as cannot-run, never as clean.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// The one todo file name owned outside `_ai`.
const ownedTodoName = 'workspace.todo.yaml';

/// The rule, as the findings state it.
const ownershipRule =
    'outside `_ai` the only todo file is `workspace.todo.yaml`, one per '
    'workspace root, beside that root\'s `.code-workspace` file';

/// What the pass looked at, and what it found there.
class OwnershipMeasure {
  OwnershipMeasure(
    this.state, {
    this.outside = const [],
    this.findings = const [],
  });

  /// `checked`, `no-ai` (the root has no `_ai`), `is-ai` (the root is the
  /// `_ai` clone) or `empty` (no todo file outside `_ai`: not reached).
  final String state;

  /// The files outside `_ai`, relative to the root.
  final List<String> outside;
  final List<AiFinding> findings;
}

String _real(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return p.normalize(p.absolute(path));
    }
  }
}

bool _isAiClone(String root) =>
    Directory(p.join(root, 'quests')).existsSync() &&
    Directory(p.join(root, 'schemas')).existsSync();

/// Whether [dir] holds a `*.code-workspace` entry (a glob `*`: no hidden
/// names).
bool _hasWorkspaceMarker(String dir) {
  try {
    return Directory(dir).listSync(followLinks: false).any((e) {
      final name = p.basename(e.path);
      return !name.startsWith('.') && name.endsWith('.code-workspace');
    });
  } on FileSystemException {
    return false;
  }
}

/// Judges every file of [files] (relative to [root], the corpus walk's own
/// list, so this pass sees what the others saw) that lies outside
/// `<root>/_ai`.
OwnershipMeasure measureOwnership(List<String> files, String root) {
  final realRoot = _real(root);
  if (_isAiClone(realRoot)) return OwnershipMeasure('is-ai');
  final ai = p.join(realRoot, '_ai');
  if (!Directory(ai).existsSync()) return OwnershipMeasure('no-ai');
  final inside = '${_real(ai)}${p.separator}';
  final outside = [
    for (final rel in files)
      if (!_real(p.joinAll([root, ...rel.split('/')])).startsWith(inside)) rel,
  ]..sort();
  if (outside.isEmpty) return OwnershipMeasure('empty');

  final findings = <AiFinding>[];
  for (final rel in outside) {
    final abs = p.joinAll([root, ...rel.split('/')]);
    final where = p.dirname(abs);
    if (p.basename(rel) != ownedTodoName) {
      findings.add(
        AiFinding(
          'stray-todo-file',
          rel,
          target: rel,
          detail: 'no quest and no workspace owns this file -- $ownershipRule',
        ),
      );
    } else if (!_hasWorkspaceMarker(where)) {
      final whereRel = p.posix.dirname(rel);
      findings.add(
        AiFinding(
          'misplaced-workspace-todo',
          rel,
          target: rel,
          detail:
              '$whereRel holds no `.code-workspace` file, so it is not a '
              'workspace root -- $ownershipRule',
        ),
      );
    }
  }
  return OwnershipMeasure('checked', outside: outside, findings: findings);
}

/// None of it blocks: a stray file is a question for a person.
List<AiFinding> ownershipBlocking(OwnershipMeasure measured) => const [];

/// The lines a report prints: one verdict, then each finding.
List<String> describeOwnership(OwnershipMeasure measured) {
  switch (measured.state) {
    case 'is-ai':
      return [
        'ownership: not applicable -- the root is the `_ai` clone, and every '
            'file in it belongs to a quest',
      ];
    case 'no-ai':
      return [
        'ownership: not checked -- the root has no `_ai`, so nothing under it '
            'can be outside one',
      ];
    case 'empty':
      return [
        'ownership: NOT CHECKED -- no todo file was found outside `_ai`, and '
            'every workspace root carries a `workspace.todo.yaml`. The walk '
            'did not reach what this pass judges; a clean verdict here would '
            'describe nothing',
      ];
  }
  final n = measured.outside.length;
  if (measured.findings.isEmpty) {
    return [
      'ownership: $n todo file(s) outside `_ai`, each a `workspace.todo.yaml` '
          'at a workspace root',
    ];
  }
  return [
    'ownership: ${measured.findings.length} of $n todo file(s) outside `_ai` '
        'are owned by nothing',
    '    the rule: $ownershipRule',
    for (final f in measured.findings) '    ${f.kind}: ${f.path}',
  ];
}

/// `ai.ownership`: outside `_ai` the only todo file is a workspace root's
/// `workspace.todo.yaml` (pass 8). Warnings: the guard reports and never
/// blocks.
class AiOwnershipRule extends CheckRule {
  const AiOwnershipRule();

  @override
  String get id => 'ai.ownership';

  @override
  int get version => 1;

  @override
  String get title =>
      'Outside _ai the only todo file is a workspace root\'s '
      'workspace.todo.yaml';

  @override
  String get rationale =>
      'a todo file nothing owns validates forever and is challenged never '
      '(_ai/schemas/todo_ownership.py, pass 8)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// It judges every todo file under the Tom root, outside `_ai`.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final tomRoot = context.snapshot.tomRoot;
    final measured = measureOwnership(corpusOnDisk(tomRoot).files, tomRoot);
    if (measured.state == 'empty' || measured.state == 'no-ai') {
      throw RuleCannotRun(describeOwnership(measured).single);
    }
    return [for (final f in measured.findings) f.toRuleFinding(id)];
  }
}
