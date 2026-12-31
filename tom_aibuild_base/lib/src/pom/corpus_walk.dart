/// The walk of the todo corpus below a Tom root: which folders it enters,
/// which files it takes, each once. The one definition — the POM's corpus
/// load ([Pom.corpusFiles]) and the `_ai` check rules' corpus use it; the
/// TypeScript API's `findCorpusFiles` follows the same rules, and the
/// conformance case `todo_corpus_walk` holds both to the same file list.
/// The Python guard (`_ai/schemas/todo_validation.py`) walks the same way.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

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
      } else if (name.endsWith(corpusSuffix) && isCorpusFileEntry(e)) {
        String real;
        try {
          real = e.resolveSymbolicLinksSync();
        } on FileSystemException {
          real = e.path;
        }
        seen.putIfAbsent(real, () => corpusRelativePath(root, e.path));
      }
    }
  }

  walk(Directory(root));
  return seen.values.toList()..sort();
}

/// Whether a walked entry is a file as `os.walk` lists one: a file, or a
/// link that resolves to a file (a linked folder is listed but never
/// entered).
bool isCorpusFileEntry(FileSystemEntity e) =>
    e is File ||
    (e is Link &&
        FileSystemEntity.typeSync(e.path) == FileSystemEntityType.file);

/// [path] relative to [root], with `/`.
String corpusRelativePath(String root, String path) =>
    p.split(p.relative(path, from: root)).join('/');
