/// The `*.todo.yaml` corpus the `_ai` scope's rules judge (ported from
/// `_ai/schemas/todo_validation.py`, the guard's shared core): discovery,
/// the strict reader, the documents beside it and the code workspaces below
/// the Tom root.
///
/// Three properties of the corpus fail silently when they are got wrong:
///
/// 1. **Symlinks.** `_ai` is one clone symlinked into every workspace mount.
///    [findCorpusFiles] walks the Tom root without following links and
///    dedupes by real path anyway, so a file is read once.
/// 2. **Dates.** YAML 1.1 (PyYAML, which wrote the guard) reads an unquoted
///    `2026-07-17` as a date and the guard turned it back into the string;
///    `package:yaml` keeps it a string. Both hand the schema `type: string`.
/// 3. **Duplicate mapping keys.** Last-wins would validate a value nobody
///    wrote; `package:yaml` refuses them, and [parseTodoYaml] reports them as
///    [TodoParseError.duplicateKey].
///
/// The guard read YAML 1.1, where an unquoted `yes` / `on` is a boolean;
/// [parseTodoYaml] reads those plain words as YAML 1.1 does, so a document
/// is judged the same on both sides.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../rule.dart';

/// Folder names no corpus walk enters (`SKIP_DIRS` of the guard).
const corpusSkippedFolders = {
  '.git',
  'node_modules',
  'build',
  '.dart_tool',
  '.venv',
  'ztmp',
};

/// Folders of test fixtures, never live todo files: a `*.todo.yaml` below
/// one is a test's input (a conformance fixture, a test's corpus), wherever
/// it is.
const corpusFixtureFolders = {'fixtures', 'test'};

/// Whether [dir] is a linked worktree beside a main clone
/// (`<main clone>@<branch>`): a name holding `@` and a `.git` file pointing
/// into the main clone's `.git/worktrees/`. Its files are a branch's copy,
/// not the live corpus. A session folder (`sessions/default@default`) has
/// the `@` but no such `.git` file, and stays.
bool isLinkedWorktree(Directory dir) {
  if (!p.basename(dir.path).contains('@')) return false;
  final git = File(p.join(dir.path, '.git'));
  if (!git.existsSync()) return false;
  try {
    final text = git.readAsStringSync();
    return text.startsWith('gitdir:') &&
        text.replaceAll(r'\', '/').contains('/worktrees/');
  } on FileSystemException {
    return false;
  }
}

/// Whether the corpus walk leaves folder [dir] out: the build and tool
/// folders ([corpusSkippedFolders]), test fixture folders
/// ([corpusFixtureFolders]) and linked worktrees ([isLinkedWorktree]).
bool skippedCorpusFolder(Directory dir) {
  final name = p.basename(dir.path);
  return corpusSkippedFolders.contains(name) ||
      corpusFixtureFolders.contains(name) ||
      isLinkedWorktree(dir);
}

/// The suffix of a todo file.
const corpusSuffix = '.todo.yaml';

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

/// A todo file that does not read as a YAML document: torn mid-write, not
/// UTF-8, not YAML, or a mapping key written twice ([duplicateKey]).
class TodoParseError implements Exception {
  const TodoParseError(this.message, {this.duplicateKey = false});

  final String message;

  /// A key appears twice in one mapping: content, not timing, so it is not
  /// worth reading the file again.
  final bool duplicateKey;

  @override
  String toString() => message;
}

final _yaml11True = RegExp(r'^(?:yes|Yes|YES|true|True|TRUE|on|On|ON)$');
final _yaml11False = RegExp(r'^(?:no|No|NO|false|False|FALSE|off|Off|OFF)$');

/// [text] (a todo file) as plain JSON values: maps with string keys, lists,
/// scalars; YAML 1.1's plain booleans read as booleans.
///
/// Throws [TodoParseError] when it is no YAML document.
Object? parseTodoYaml(String text, {String origin = '<text>'}) {
  final YamlNode node;
  try {
    node = loadYamlNode(text, sourceUrl: Uri.file(origin));
  } on YamlException catch (e) {
    final dup = e.message.contains('Duplicate mapping key');
    throw TodoParseError('$origin: ${e.message}', duplicateKey: dup);
  }
  return plainYaml(node);
}

/// [node] as plain JSON values, with YAML 1.1's boolean words.
Object? plainYaml(YamlNode node) {
  if (node is YamlMap) {
    return <String, Object?>{
      for (final e in node.nodes.entries)
        '${plainYaml(e.key as YamlNode)}': plainYaml(e.value),
    };
  }
  if (node is YamlList) return [for (final n in node.nodes) plainYaml(n)];
  final s = node as YamlScalar;
  if (s.style == ScalarStyle.PLAIN && s.value is String) {
    final v = s.value as String;
    if (_yaml11True.hasMatch(v)) return true;
    if (_yaml11False.hasMatch(v)) return false;
  }
  return s.value;
}

/// Reads [bytes] as UTF-8, strictly: a file that is no UTF-8 is a
/// [TodoParseError], never a document with replacement characters.
String decodeTodoBytes(List<int> bytes, {String origin = '<bytes>'}) {
  try {
    return utf8.decode(bytes);
  } on FormatException catch (e) {
    throw TodoParseError('$origin: not UTF-8 (${e.message})');
  }
}

/// The todo mappings of a parsed file, skipping anything malformed (the
/// schema reports those).
List<Map<String, Object?>> todosOf(Object? data) {
  if (data is! Map) return const [];
  final todos = data['todos'];
  if (todos is! List) return const [];
  return [
    for (final t in todos)
      if (t is Map<String, Object?>) t,
  ];
}

/// Every physical `*.todo.yaml` under [root], relative to it with `/`,
/// sorted, each exactly once: the walk follows no link, dedupes by real
/// path, and leaves out the folders [skippedCorpusFolder] names (test
/// fixtures and linked worktrees hold no live todo file).
List<String> findCorpusFiles(String root) {
  final seen = <String, String>{};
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
        if (!skippedCorpusFolder(e)) walk(e);
      } else if (name.endsWith(corpusSuffix) && _isFileEntry(e)) {
        String real;
        try {
          real = e.resolveSymbolicLinksSync();
        } on FileSystemException {
          real = e.path;
        }
        seen.putIfAbsent(real, () => _rel(root, e.path));
      }
    }
  }

  walk(Directory(root));
  return seen.values.toList()..sort();
}

/// Whether a walked entry is a file as `os.walk` lists one: a file, or a
/// link that resolves to a file (a linked folder is listed but never
/// entered).
bool _isFileEntry(FileSystemEntity e) =>
    e is File ||
    (e is Link &&
        FileSystemEntity.typeSync(e.path) == FileSystemEntityType.file);

String _rel(String root, String path) =>
    p.split(p.relative(path, from: root)).join('/');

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
      } else if (name.endsWith('.md') && _isFileEntry(e)) {
        final rel = _rel(root, e.path);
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
        found.add(_rel(root, e.path));
        continue;
      }
      frontier.add((e.path, level + 1));
    }
  }
  return found;
}

/// The corpus as one pass sees it: every todo file's text and parsed data,
/// keyed by its path relative to [root] (with `/`).
class AiCorpus {
  AiCorpus({
    required this.root,
    required this.files,
    required this.texts,
    required this.data,
    required this.parseErrors,
  });

  /// [texts] read with [parseTodoYaml]: a file that does not parse is in
  /// [parseErrors], not in [data].
  factory AiCorpus.fromTexts(String root, Map<String, String> texts) {
    final data = <String, Object?>{};
    final errors = <String, TodoParseError>{};
    for (final e in texts.entries) {
      try {
        data[e.key] = parseTodoYaml(e.value, origin: e.key);
      } on TodoParseError catch (err) {
        errors[e.key] = err;
      }
    }
    final files = texts.keys.toList()..sort();
    return AiCorpus(
      root: root,
      files: files,
      texts: Map.of(texts),
      data: data,
      parseErrors: errors,
    );
  }

  /// The corpus on disk under [root]: every file [findCorpusFiles] finds,
  /// read strictly; a file torn mid-write is read once more before it is
  /// believed.
  factory AiCorpus.onDisk(String root) {
    final texts = <String, String>{};
    final errors = <String, TodoParseError>{};
    final data = <String, Object?>{};
    final files = findCorpusFiles(root);
    for (final rel in files) {
      final abs = p.joinAll([root, ...rel.split('/')]);
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final text = decodeTodoBytes(
            File(abs).readAsBytesSync(),
            origin: abs,
          );
          texts[rel] = text;
          data[rel] = parseTodoYaml(text, origin: abs);
          errors.remove(rel);
          break;
        } on FileSystemException catch (e) {
          errors[rel] = TodoParseError('$abs: ${e.message}');
          break;
        } on TodoParseError catch (e) {
          errors[rel] = e;
          if (e.duplicateKey) break;
          if (attempt == 0) sleep(const Duration(milliseconds: 250));
        }
      }
    }
    return AiCorpus(
      root: root,
      files: files,
      texts: texts,
      data: data,
      parseErrors: errors,
    );
  }

  /// The Tom root the paths are relative to, absolute.
  final String root;

  /// Every todo file, sorted.
  final List<String> files;

  /// The text of every file that could be read.
  final Map<String, String> texts;

  /// The parsed data of every file that parses.
  final Map<String, Object?> data;

  /// Why a file does not parse.
  final Map<String, TodoParseError> parseErrors;

  /// Absolute path of root-relative [rel].
  String absolute(String rel) => p.joinAll([root, ...rel.split('/')]);
}

final _onDisk = <String, AiCorpus>{};
final _documents = <String, List<String>>{};
final _codeRoots = <String, List<String>>{};

/// The corpus on disk under [root], read once per isolate and run: the
/// `_ai` scope's rules run in one batch and share it.
AiCorpus corpusOnDisk(String root) =>
    _onDisk.putIfAbsent(root, () => AiCorpus.onDisk(root));

/// [findDocuments] of [root], once per isolate.
List<String> documentsOnDisk(String root) =>
    _documents.putIfAbsent(root, () => findDocuments(root));

/// [codeRoots] of [root], once per isolate.
List<String> codeRootsOnDisk(String root) =>
    _codeRoots.putIfAbsent(root, () => codeRoots(root));

/// Forgets what [corpusOnDisk], [documentsOnDisk] and [codeRootsOnDisk]
/// read (a long-lived process between runs; the tests).
void forgetCorpusCaches() {
  _onDisk.clear();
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
