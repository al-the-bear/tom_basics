/// Pass 2 of the `_ai` todo-corpus guard: referential integrity (ported
/// from `_ai/schemas/todo_references.py`).
///
/// `dependencies`, `blocked_by` and `comprised_of` are arrays of strings to
/// the schema, so an edge naming a todo that was renamed, archived under
/// another id or never filed is valid YAML and a valid document: it does not
/// fail, it stops meaning anything. This pass checks that the edges, and the
/// qualified refs `<file>.todo.yaml/<id>` in written documents, name
/// something that exists.
///
/// **Resolution scope.** An edge resolves inside its own quest file family
/// ([groupKey]: `todos.<q>` with its archived, deleted and suggested
/// siblings in one folder) and nowhere wider. On the corpus no edge resolved
/// only workspace-wide while 40 bland ids (`security-audit`, `wt-1`) are
/// defined by unrelated quests, so a workspace-wide fallback could only ever
/// invent a confident wrong answer. Workspace-wide lookup survives as the
/// diagnostic of a stranded edge ([TodoIndex.elsewhere]).
///
/// **Vocabulary.** `dependencies` takes todo ids; `blocked_by` also a quest
/// or a `quest/todo` pair; `comprised_of` a pair but no bare quest.
///
/// **Policy.** An unresolvable edge is an error unless declared in
/// [knownStranded] with its reason; a declared exemption that matches nothing
/// is itself an error (`exemption-stale`), so repairing an edge and deleting
/// its exemption are one commit and the list stays a description of the
/// corpus, not of its past.
///
/// The index and the resolution functions take any [AiCorpus] (the disk, or
/// git blobs through [AiCorpus.fromTexts]): the commit guard reuses them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// The members of a quest's file family; a suggested todo's edges name the
/// quest's todos, so the suggestion files belong to it.
const groupPrefixes = [
  'todos-archived.',
  'todos-deleted.',
  'todos-suggested-archived.',
  'todos-suggested-deleted.',
  'todos-suggested.',
  'todos.',
];

/// The fields whose entries are edges to other todos.
const edgeFields = ['dependencies', 'blocked_by', 'comprised_of'];

/// The fields that may name a bare quest.
const questOkFields = {'blocked_by'};

/// The fields that may name a `quest/todo` pair (resolved as far as its
/// quest half).
const qualifiedOkFields = {'blocked_by', 'comprised_of'};

/// A qualified ref, `<ws-relative-path>/<file>.todo.yaml/<id>`. The id
/// class takes the id scheme's day letters past ASCII (`ä ñ ö ß ü`).
final qualifiedRef = RegExp(
  r'(?<file>[A-Za-z0-9_./-]*\.todo\.yaml)/(?<id>[A-Za-z0-9_äñößü-]+)',
);

final _refChar = RegExp(r'[A-Za-z0-9_./\-äñößü]');
const _refAnchor = '.todo.yaml/';

/// Every [qualifiedRef] match of [text] as (file, id, end), the same as
/// `qualifiedRef.allMatches(text)` but fast on documents of many megabytes.
///
/// Every character of a match is a ref character and nothing looks behind or
/// past it, so a match lies inside one maximal run of ref characters and
/// depends only on that run: the regex runs on the runs holding the literal
/// `.todo.yaml/` a match needs, not on the whole text (Dart's backtracking
/// over a 20 MB document takes seconds).
Iterable<(String, String, int)> qualifiedRefMatches(String text) sync* {
  var anchor = text.indexOf(_refAnchor);
  while (anchor >= 0) {
    var start = anchor;
    while (start > 0 && _refChar.hasMatch(text[start - 1])) {
      start--;
    }
    var end = anchor;
    while (end < text.length && _refChar.hasMatch(text[end])) {
      end++;
    }
    final run = text.substring(start, end);
    for (final m in qualifiedRef.allMatches(run)) {
      yield (m.namedGroup('file')!, m.namedGroup('id')!, start + m.end);
    }
    anchor = text.indexOf(_refAnchor, end);
  }
}

/// The key of a declared stranded edge: (file basename, todo id, field,
/// target), so a coincidental match in another quest inherits nothing.
typedef StrandedKey = (String, String?, String, String);

/// Edges that do not resolve and are tolerated, each with its reason.
///
/// Empty, and kept: the mechanism is wanted for an edge that genuinely
/// cannot be made to resolve, and the alternative (a warning) was rejected.
/// What must not happen is it growing back unnoticed.
const knownStranded = <StrandedKey, String>{};

/// Qualified refs that are illustrations, not assertions: (document
/// basename, ref) with the reason. Written down rather than guessed at by a
/// heuristic, which would suppress real refs in backticks too.
const knownIllustrativeRefs = <(String, String), String>{
  (
    'quest_todos.md',
    '_ai/quests/vscode_extension/todos.vscode_extension.todo.yaml/abc123',
  ): 'syntax example in the guideline that defines the ref format',
};

/// The ellipsis a display cut ends a value with: a ref followed by it is
/// the start of a real ref, checked by prefix.
const truncationMark = '…';

/// The kinds that are written-down debt and fiction: tolerated, never
/// failing a run.
const toleratedReferenceKinds = {'stranded-known', 'ref-illustrative'};

/// The quest file family of [path]: (folder, name without the family
/// prefix). The folder is part of it so two quests' `session-todo.*` files
/// never share a namespace.
(String, String) groupKey(String path) {
  final dir = p.posix.dirname(path);
  final base = p.posix.basename(path);
  for (final prefix in groupPrefixes) {
    if (base.startsWith(prefix)) return (dir, base.substring(prefix.length));
  }
  return (dir, base);
}

/// The quest [path] belongs to: its `quest:` declaration (a file can be
/// moved), else the segment after `quests/` (never the file itself).
String? questOf(String path, Object? data) {
  if (data is Map && data['quest'] is String) return data['quest'] as String;
  final parts = path.replaceAll(r'\', '/').split('/');
  final i = parts.indexOf('quests');
  if (i >= 0 && i + 1 < parts.length - 1) return parts[i + 1];
  return null;
}

/// Every id in a corpus, addressable the three ways resolution needs; built
/// once and queried per edge.
class TodoIndex {
  TodoIndex(this.corpus) {
    for (final e in corpus.data.entries) {
      final path = e.key;
      final quest = questOf(path, e.value);
      if (quest != null) quests.add(quest);
      final ids = <String, Map<String, Object?>>{};
      final counts = <String, int>{};
      for (final todo in todosOf(e.value)) {
        final tid = todo['id'];
        if (tid is! String) continue;
        counts[tid] = (counts[tid] ?? 0) + 1;
        ids[tid] = todo;
        perGroup
            .putIfAbsent(groupKey(path), () => {})
            .putIfAbsent(tid, () => [])
            .add(path);
        everywhere.putIfAbsent(tid, () => []).add(path);
      }
      perFile[path] = ids;
      for (final tid in counts.keys.toList()..sort()) {
        if (counts[tid]! > 1) duplicates.add((path, tid, counts[tid]!));
      }
    }
  }

  final AiCorpus corpus;

  /// path -> {id -> todo}.
  final perFile = <String, Map<String, Map<String, Object?>>>{};

  /// group key -> {id -> [paths]}.
  final perGroup = <(String, String), Map<String, List<String>>>{};

  /// id -> [paths].
  final everywhere = <String, List<String>>{};

  /// The quests the corpus declares or lies in.
  final quests = <String>{};

  /// (path, id, count): ids defined more than once in one file.
  final duplicates = <(String, String, int)>[];

  /// Whether [target] names a todo reachable from [path]: its own file,
  /// then its family; nothing wider.
  bool resolves(String path, String target) {
    if (perFile[path]?.containsKey(target) ?? false) return true;
    return perGroup[groupKey(path)]?.containsKey(target) ?? false;
  }

  /// Files outside [path]'s family that define [target]. Diagnostic only:
  /// it must never decide an edge.
  List<String> elsewhere(String path, String target) {
    final own = (perGroup[groupKey(path)]?[target] ?? const []).toSet();
    return [
      for (final q in everywhere[target] ?? const <String>[])
        if (!own.contains(q)) q,
    ];
  }
}

/// Whether [target] names a quest, or a `quest/todo` pair as far as its
/// quest half (the todo half needs files a partial view may not hold).
///
/// The quests are the corpus's and the folders under the `quests/` tree
/// [path] lives in: a quest that keeps no todo YAML is still a quest.
bool namesAQuest(TodoIndex index, String path, String target) {
  final quests = {...index.quests, ...questDirectories(index.corpus, path)};
  if (quests.contains(target)) return true;
  final slash = target.indexOf('/');
  if (slash >= 0) {
    final head = target.substring(0, slash);
    final tail = target.substring(slash + 1);
    return tail.isNotEmpty && quests.contains(head);
  }
  return false;
}

final _questDirCache = <String, Set<String>>{};

/// Every quest folder under the `quests/` root [path] lives in, read from
/// disk (relative paths against the corpus root) and cached per root; a
/// path outside a quests tree yields none.
Set<String> questDirectories(AiCorpus corpus, String path) {
  final parts = path.replaceAll(r'\', '/').split('/');
  final i = parts.indexOf('quests');
  if (i < 0) return const {};
  final rel = parts.sublist(0, i + 1).join('/');
  final root = p.isAbsolute(rel) ? rel : p.join(corpus.root, rel);
  return _questDirCache.putIfAbsent(root, () {
    try {
      return {
        for (final e in Directory(root).listSync(followLinks: false))
          if (!p.basename(e.path).startsWith('.') &&
              FileSystemEntity.isDirectorySync(e.path))
            p.basename(e.path),
      };
    } on FileSystemException {
      return const {};
    }
  });
}

/// Forgets the quest folders [questDirectories] read (the tests).
void forgetQuestDirectories() => _questDirCache.clear();

void _checkEdges(
  TodoIndex index,
  Map<StrandedKey, String> stranded,
  List<AiFinding> out,
) {
  for (final e in index.corpus.data.entries) {
    final path = e.key;
    for (final todo in todosOf(e.value)) {
      final tid = todo['id'];
      final tidText = tid?.toString();
      for (final field in edgeFields) {
        final values = todo[field];
        if (values is! List) continue;
        for (final target in values) {
          if (target is! String) continue;
          if (target == tid) {
            out.add(
              AiFinding(
                'self-edge',
                path,
                todoId: tidText,
                field: field,
                target: target,
                detail: 'a todo cannot depend on itself',
              ),
            );
            continue;
          }
          if (index.resolves(path, target)) continue;
          if (questOkFields.contains(field) &&
              namesAQuest(index, path, target)) {
            continue;
          }
          if (qualifiedOkFields.contains(field) &&
              target.contains('/') &&
              namesAQuest(index, path, target)) {
            continue;
          }
          final exempt =
              stranded[(p.posix.basename(path), tidText, field, target)];
          if (exempt != null && exempt.isNotEmpty) {
            out.add(
              AiFinding(
                'stranded-known',
                path,
                todoId: tidText,
                field: field,
                target: target,
                detail: exempt,
              ),
            );
            continue;
          }
          final other = index.elsewhere(path, target);
          var hint = '';
          if (other.isNotEmpty) {
            final names = (other.map(p.posix.basename).toList()..sort()).join(
              ', ',
            );
            hint =
                '; an id of this name exists in $names -- '
                'a different quest\'s todo, not this one';
            // Naming the legal form turns a diagnosis into a repair: without
            // it the obvious way to silence the check is to delete the edge.
            final quests = {
              for (final q in other) ?questOf(q, index.corpus.data[q]),
            }.toList()..sort();
            if (quests.length == 1 && field == 'dependencies') {
              hint +=
                  '. If the edge is deliberate, a cross-quest '
                  'reference belongs in `blocked_by` as '
                  '`${quests[0]}/$target`; `dependencies` '
                  'takes ids from this quest only';
            }
          }
          out.add(
            AiFinding(
              'stranded',
              path,
              todoId: tidText,
              field: field,
              target: target,
              detail: 'names no todo in this quest$hint',
            ),
          );
        }
      }
    }
  }
}

/// An id defined twice in one file makes both unaddressable; across quests
/// the same id is normal.
void _checkDuplicates(TodoIndex index, List<AiFinding> out) {
  for (final (path, tid, n) in index.duplicates) {
    out.add(
      AiFinding(
        'duplicate-id',
        path,
        todoId: tid,
        detail: 'defined $n times in this file',
      ),
    );
  }
}

int _compareStrandedKeys(StrandedKey a, StrandedKey b) {
  for (final (x, y) in [(a.$1, b.$1), (a.$2 ?? '', b.$2 ?? ''), (a.$3, b.$3)]) {
    final c = x.compareTo(y);
    if (c != 0) return c;
  }
  return a.$4.compareTo(b.$4);
}

/// A declared exemption that excuses nothing stays armed for an edge nobody
/// watches. Judged only for files the corpus holds: a partial view has not
/// disproved an entry it never looked at.
void _checkStaleExemptions(
  TodoIndex index,
  Map<StrandedKey, String> stranded,
  List<AiFinding> out,
) {
  final used = {
    for (final f in out)
      if (f.kind == 'stranded-known')
        (p.posix.basename(f.path ?? ''), f.todoId, f.field!, f.target!),
  };
  final seen = {
    for (final path in index.corpus.data.keys) p.posix.basename(path),
  };
  final keys = stranded.keys.toList()..sort(_compareStrandedKeys);
  for (final key in keys) {
    if (used.contains(key) || !seen.contains(key.$1)) continue;
    out.add(
      AiFinding(
        'exemption-stale',
        key.$1,
        todoId: key.$2,
        field: key.$3,
        target: key.$4,
        detail:
            'declared in KNOWN_STRANDED but the edge no longer exists -- '
            'delete the entry in the same commit that repaired it',
      ),
    );
  }
}

int _compareFindings(AiFinding a, AiFinding b) {
  for (final (x, y) in [
    (a.kind, b.kind),
    (a.path ?? 'None', b.path ?? 'None'),
    (a.todoId ?? '', b.todoId ?? ''),
    (a.field ?? '', b.field ?? ''),
  ]) {
    final c = x.compareTo(y);
    if (c != 0) return c;
  }
  return (a.target ?? '').compareTo(b.target ?? '');
}

/// Every referential defect of [corpus]'s edges and ids, in a stable order,
/// with the index it built. [stranded] is the declared debt (the tests pass
/// their own).
(List<AiFinding>, TodoIndex) checkReferenceCorpus(
  AiCorpus corpus, {
  Map<StrandedKey, String> stranded = knownStranded,
}) {
  final index = TodoIndex(corpus);
  final out = <AiFinding>[];
  _checkDuplicates(index, out);
  _checkEdges(index, stranded, out);
  _checkStaleExemptions(index, stranded, out);
  out.sort(_compareFindings);
  return (out, index);
}

/// [isTrail] for a corpus path: a root-relative path is read as if it began
/// with `/`, so a marker like `/history/` matches its first segment too.
bool _trail(String path) => isTrail(path.startsWith('/') ? path : '/$path');

/// Every qualified ref in [documents] (path -> text) resolves in the named
/// file's family (a ref written while its todo was live still names it once
/// archived); the file half is matched by basename, as the mounts differ.
/// Trails are skipped, whatever the caller passed.
List<AiFinding> checkQualifiedRefs(
  TodoIndex index,
  Map<String, String> documents, {
  Map<(String, String), String> illustrative = knownIllustrativeRefs,
}) {
  final byBase = <String, List<String>>{};
  for (final path in index.perFile.keys) {
    byBase.putIfAbsent(p.posix.basename(path), () => []).add(path);
  }
  final out = <AiFinding>[];
  final docs = documents.keys.toList()..sort();
  for (final doc in docs) {
    if (_trail(doc)) continue;
    final text = documents[doc]!;
    for (final (refFile, refId, end) in qualifiedRefMatches(text)) {
      final ref = '$refFile/$refId';
      final base = p.posix.basename(refFile);
      final excuse = illustrative[(p.posix.basename(doc), ref)];
      if (excuse != null && excuse.isNotEmpty) {
        out.add(
          AiFinding('ref-illustrative', doc, target: ref, detail: excuse),
        );
        continue;
      }
      final targets = byBase[base];
      if (targets == null || targets.isEmpty) {
        out.add(
          AiFinding(
            'ref-no-file',
            doc,
            target: ref,
            detail: 'no corpus file named $base',
          ),
        );
        continue;
      }
      final truncated = text.startsWith(truncationMark, end);
      final family = [
        for (final t in targets) index.perGroup[groupKey(t)] ?? const {},
      ];
      final found = truncated
          ? family.any((ids) => ids.keys.any((tid) => tid.startsWith(refId)))
          : family.any((ids) => ids.containsKey(refId));
      if (!found) {
        out.add(
          AiFinding(
            'ref-no-todo',
            doc,
            target: ref,
            detail:
                '$base and its archived/deleted siblings define no '
                "todo '$refId'${truncated ? ' (nor one starting so)' : ''}",
          ),
        );
      }
    }
  }

  // An excuse for a ref no longer in the document is a live exemption
  // nobody watches; judged only for documents this walk read.
  final used = {
    for (final f in out)
      if (f.kind == 'ref-illustrative') (p.posix.basename(f.path!), f.target!),
  };
  final seen = {
    for (final d in documents.keys)
      if (!_trail(d)) p.posix.basename(d),
  };
  final keys = illustrative.keys.toList()
    ..sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
  for (final key in keys) {
    if (used.contains(key) || !seen.contains(key.$1)) continue;
    out.add(
      AiFinding(
        'exemption-stale',
        key.$1,
        target: key.$2,
        detail:
            'declared in KNOWN_ILLUSTRATIVE_REFS but the document no longer '
            'carries this ref -- delete the entry',
      ),
    );
  }

  out.sort((a, b) {
    for (final (x, y) in [
      (a.kind, b.kind),
      (a.path ?? 'None', b.path ?? 'None'),
    ]) {
      final c = x.compareTo(y);
      if (c != 0) return c;
    }
    return (a.target ?? '').compareTo(b.target ?? '');
  });
  return out;
}

/// The findings that fail a run: all but the written-down debt and fiction.
List<AiFinding> referenceBlocking(List<AiFinding> findings) => [
  for (final f in findings)
    if (!toleratedReferenceKinds.contains(f.kind)) f,
];

/// `{kind: count}` for a one-line verdict.
Map<String, int> summarizeFindings(List<AiFinding> findings) {
  final out = <String, int>{};
  for (final f in findings) {
    out[f.kind] = (out[f.kind] ?? 0) + 1;
  }
  return out;
}

/// The documents under [tomRoot] ([documentsOnDisk]) with their text, read
/// as the guard reads them: UTF-8 with replacement characters, universal
/// newlines; an unreadable one is left out.
Map<String, String> readDocuments(String tomRoot) {
  final out = <String, String>{};
  for (final rel in documentsOnDisk(tomRoot)) {
    try {
      final bytes = File(
        p.joinAll([tomRoot, ...rel.split('/')]),
      ).readAsBytesSync();
      out[rel] = _universalNewlines(
        const Utf8Decoder(allowMalformed: true).convert(bytes),
      );
    } on FileSystemException {
      continue;
    }
  }
  return out;
}

String _universalNewlines(String s) =>
    s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// The whole pass on the disk under [tomRoot]: the corpus's edges and ids,
/// then the qualified refs of the documents.
List<AiFinding> checkReferencesOnDisk(String tomRoot) {
  final (findings, index) = checkReferenceCorpus(corpusOnDisk(tomRoot));
  return [...findings, ...checkQualifiedRefs(index, readDocuments(tomRoot))];
}

/// `ai.references`: every edge and qualified ref of the todo corpus names a
/// todo that exists; no id twice in a file; no stale exemption.
class AiReferencesRule extends CheckRule {
  const AiReferencesRule();

  @override
  String get id => 'ai.references';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every todo edge and qualified todo ref names a todo that exists';

  @override
  String get rationale =>
      'quest_todos.md: dependencies / blocked_by / comprised_of and the '
      '`<file>.todo.yaml/<id>` refs are read by planners; an edge to a '
      'renamed or never-filed todo is valid YAML that quietly stops meaning '
      'anything (_ai/schemas/todo_references.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  @override
  CheckSeverity get severity => CheckSeverity.error;

  /// It reads the fleet root's todo files and documents: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    for (final f in checkReferencesOnDisk(context.snapshot.tomRoot))
      if (!toleratedReferenceKinds.contains(f.kind)) f.toRuleFinding(id),
  ];
}
