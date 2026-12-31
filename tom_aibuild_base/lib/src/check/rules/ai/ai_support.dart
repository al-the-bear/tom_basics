/// What the `_ai` scope's rules share besides the corpus: the finding of a
/// pass ([AiFinding]), the rule target, the documents and code workspaces
/// below the Tom root and the trails a reference is never judged in. The
/// todo corpus itself is the POM's: [AiCorpus] reads through the POM's
/// corpus walk and tolerant load, and the strict text read
/// ([parseTodoYaml], [plainYaml], [decodeTodoBytes]) is the POM's too;
/// both are re-exported here, so a rule needs this one import.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../pom/corpus_walk.dart';
import '../../../pom/guard_corpus.dart';
import '../../rule.dart';

export '../../../pom/corpus_walk.dart'
    show
        corpusFixtureFolders,
        corpusSkippedFolders,
        corpusSuffix,
        findCorpusFiles,
        isLinkedWorktree,
        skippedCorpusFolder;
export '../../../pom/guard_corpus.dart'
    show AiCorpus, corpusOnDisk, forgetCorpusOnDisk;
export '../../../pom/todo_text_read.dart'
    show TodoParseError, decodeTodoBytes, parseTodoYaml, plainYaml, todosOf;

/// The marker of the build-tool tests' workspace clone
/// (`.git/tom_workspace_clone.json`): it mirrors committed state and is no
/// code workspace.
const workspaceCloneMarker = 'tom_workspace_clone.json';

/// Path fragments of append-only logs (trails, histories, sent prompts): a
/// reference in one is a true statement about the past and is never judged.
const trailMarkers = [
  '/queue/sent-prompts/',
  '/history/',
  'live-trail.md',
  '.anthropic.answers.md',
  '.anthropic.prompts.md',
  '.copilot.answers.md',
  '/trail/',
];

/// Whether root-relative or absolute [path] is an append-only log.
bool isTrail(String path) {
  final s = path.replaceAll(r'\', '/');
  return trailMarkers.any(s.contains);
}

/// Every Markdown document under [root] that could carry a qualified todo
/// reference, relative to it: the trails and histories left out
/// (`collect_documents` of the guard).
List<String> findDocuments(String root) {
  final out = <String>[];
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (!corpusSkippedFolders.contains(name)) walk(e);
      } else if (name.endsWith('.md') && isCorpusFileEntry(e)) {
        final rel = corpusRelativePath(root, e.path);
        if (!isTrail('/$rel')) out.add(rel);
      }
    }
  }

  walk(Directory(root));
  return out..sort();
}

/// Every folder under [root] that is a code workspace (holds `tom_ai/core`),
/// relative to it (`''` for [root] itself); at most [depth] levels down, the
/// build-tool tests' workspace clone left out (`code_roots` of the guard).
List<String> codeRoots(String root, {int depth = 6}) {
  final found = <String>[];
  if (Directory(p.join(root, 'tom_ai', 'core')).existsSync()) found.add('');
  final frontier = <(String, int)>[(root, 0)];
  while (frontier.isNotEmpty) {
    final (here, level) = frontier.removeLast();
    if (level >= depth) continue;
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(here).listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is! Directory || name.startsWith('.')) continue;
      if (File(p.join(e.path, '.git', workspaceCloneMarker)).existsSync()) {
        continue;
      }
      if (Directory(p.join(e.path, 'tom_ai', 'core')).existsSync()) {
        found.add(corpusRelativePath(root, e.path));
        continue;
      }
      frontier.add((e.path, level + 1));
    }
  }
  return found;
}

final _documents = <String, List<String>>{};
final _codeRoots = <String, List<String>>{};

/// [findDocuments] of [root], once per isolate.
List<String> documentsOnDisk(String root) =>
    _documents.putIfAbsent(root, () => findDocuments(root));

/// [codeRoots] of [root], once per isolate.
List<String> codeRootsOnDisk(String root) =>
    _codeRoots.putIfAbsent(root, () => codeRoots(root));

/// Forgets what [corpusOnDisk], [documentsOnDisk] and [codeRootsOnDisk]
/// read (a long-lived process between runs; the tests).
void forgetCorpusCaches() {
  forgetCorpusOnDisk();
  _documents.clear();
  _codeRoots.clear();
}

/// The `ai` repository kind every rule of the `_ai` scope targets.
const aiCorpusTarget = RuleTarget(repositoryKinds: {'ai'});

/// A finding of a pass, as the guard's engines report one: its [kind], the
/// file, the todo and field it concerns, the [target] it names and why.
class AiFinding {
  const AiFinding(
    this.kind,
    this.path, {
    this.todoId,
    this.field,
    this.target,
    this.detail = '',
    this.line,
  });

  /// The engine's kind (`stranded`, `duplicate-id`, `count`, ...).
  final String kind;

  /// Relative to the Tom root, with `/`; null for a finding about no file.
  final String? path;
  final String? todoId;
  final String? field;
  final String? target;
  final String detail;
  final int? line;

  /// The subject an exception's `match` compares with, and what the parity
  /// review keys a finding by: the todo, its field and the target.
  String get subject => [
    if (todoId != null && todoId!.isNotEmpty) todoId!,
    if (field != null && field!.isNotEmpty) field!,
    if (target != null && target!.isNotEmpty) target!,
  ].join(' ');

  /// As rule [ruleId] reports it: code `<rule id>.<kind>` (the codes of
  /// every rule), message the subject and the detail.
  RuleFinding toRuleFinding(String ruleId, {String? repeat}) => RuleFinding(
    '$ruleId.$kind',
    [if (subject.isNotEmpty) subject, if (detail.isNotEmpty) detail].join(': '),
    file: path,
    line: line,
    evidence: subject.isEmpty ? null : subject,
    repeat: repeat,
  );

  @override
  String toString() => '$kind: $path: $subject: $detail';
}
