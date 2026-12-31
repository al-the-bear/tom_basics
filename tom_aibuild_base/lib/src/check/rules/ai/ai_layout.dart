/// Pass 10 of the `_ai` guard, LAYOUT (ported from `_ai/schemas/ai_layout.py`
/// with `ai_layout_exceptions.txt`): the allow-list of what may live at the
/// top level of `_ai` and at a quest's.
///
/// Without a guard every new tool, session or idea adds a folder at the top:
/// four were removed in phase 0 of the format migration and one came back
/// within the hour. Two rules, judged per path:
///
/// 1. **Top level.** A path's first segment is one of [aiTopLevel];
///    `quest_repos/` holds only the repo-based quests' descriptors
///    `quest_repos/<id>.quest.yaml`.
/// 2. **A quest's top level** (`quests/<q>/...`). A file directly in the
///    quest folder is Markdown, the `.code-workspace`, a `*.todo.yaml` or the
///    record `quest.yaml`. A folder is one of the layout's ([questLayoutDirs],
///    anything inside) or a document folder of any name holding documents,
///    not code.
///
/// A repo-based quest is judged by the same rules, its paths read as
/// `quests/<id>/<path>`; its top level may also hold the quest rules
/// (`.gitattributes`, `.gitignore`).
///
/// The commit guard judges the paths a commit adds; the sweep every tracked
/// path. Paths there when the guard came in are listed in the exceptions
/// file; an exception matching no stray any more is itself a finding, so the
/// list only shrinks. [checkLayout] and [staleExceptions] are pure: the git
/// calls are the caller's.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// The first segments a tracked path of `_ai` may have (`quests.yaml`, the
/// former quest list, is retired: the quests are the folders).
const aiTopLevel = {
  '.gitignore',
  '.gitattributes',
  'format-version.yaml',
  '.githooks',
  'processes',
  'roles',
  'role-types',
  'schemas',
  'workspaces',
  'quests',
  'quest_repos',
  'aspect_guidelines',
};

/// The folders of a quest's layout; anything inside them is the owner's
/// business (configuration, notes, memory, prompts, histories).
const questLayoutDirs = {'config', 'notes', 'memory', 'prompt', 'history'};

/// Files a repo-based quest's top level may hold besides the others.
const questRepoFiles = {'.gitattributes', '.gitignore'};

/// The file kinds of a document folder.
const documentExtensions = {
  '.md',
  '.markdown',
  '.txt',
  '.pdf',
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.svg',
  '.webp',
  '.drawio',
  '.excalidraw',
  '.mmd',
  '.puml',
  '.html',
  '.htm',
  '.yaml',
  '.yml',
  '.json',
  '.csv',
  '.tsv',
  '.log',
  '.pptx',
  '.docx',
  '.xlsx',
  '.odt',
  '.ods',
  '.odp',
};

/// Files a document folder may hold whatever their extension.
const documentNames = {'.gitkeep'};

/// The exceptions file, in `<_ai>/schemas/`.
const layoutExceptionsFile = 'ai_layout_exceptions.txt';

/// `QUEST_TOP_FILES` (`*.md`, `*.code-workspace`, `*.todo.yaml`,
/// `quest.yaml`) as `fnmatch` reads them.
bool _questTopFile(String name) =>
    name.endsWith('.md') ||
    name.endsWith('.code-workspace') ||
    name.endsWith('.todo.yaml') ||
    name == 'quest.yaml';

/// `os.path.splitext`'s extension: leading dots belong to the name.
String _extension(String name) {
  var lead = 0;
  while (lead < name.length && name[lead] == '.') {
    lead++;
  }
  final dot = name.lastIndexOf('.');
  return dot < lead ? '' : name.substring(dot);
}

/// The reason [path] (`_ai`-relative, `/`) breaks the layout, or null.
/// [questRepo]: a repo-based quest's file, read as `quests/<id>/<path>`.
String? judgeLayout(String path, {bool questRepo = false}) {
  final parts = path.split('/');
  if (!aiTopLevel.contains(parts[0])) {
    return '`${parts[0]}` is no top-level entry of `_ai` (allowed: '
        '${(aiTopLevel.toList()..sort()).join(', ')})';
  }
  if (parts[0] == 'quest_repos') {
    if (parts.length == 2 && parts[1].endsWith('.quest.yaml')) return null;
    return '`quest_repos/` holds only the descriptors of the repo-based '
        'quests, `quest_repos/<id>.quest.yaml` - not '
        '`${parts.sublist(1).join('/')}`';
  }
  if (parts[0] != 'quests' || parts.length < 3) return null;
  final name = parts.last;
  if (parts.length == 3) {
    if (_questTopFile(name)) return null;
    if (questRepo && questRepoFiles.contains(name)) return null;
    return 'a quest\'s top level holds Markdown documents, its '
        '`.code-workspace`, `*.todo.yaml` files and `quest.yaml` - not '
        '`$name` (put it in a document folder, or in config/ when it is '
        'configuration)';
  }
  final folder = parts[2];
  if (questLayoutDirs.contains(folder)) return null;
  final ext = _extension(name).toLowerCase();
  if (documentExtensions.contains(ext) || documentNames.contains(name)) {
    return null;
  }
  return '`$folder/` is a document folder of the quest, and `$name` is no '
      'document (code and tools belong in a code repository)';
}

final _pyLineBreaks = RegExp(
  '\r\n|[\n\r\u000b\u000c\u001c\u001d\u001e\u0085  ]',
);

/// The exception paths of an exceptions file's [text] (`#` comments).
List<String> readLayoutExceptions(String text) {
  final out = <String>[];
  final lines = text.split(_pyLineBreaks);
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  for (final raw in lines) {
    final line = raw.split('#').first.trim();
    if (line.isNotEmpty) out.add(line);
  }
  return out;
}

/// `(path, reason)` for every path of [paths] that breaks the layout and is
/// no exception.
List<(String, String)> checkLayout(
  Iterable<String> paths, [
  Iterable<String> exceptions = const [],
  bool questRepo = false,
]) {
  final allowed = exceptions.toSet();
  return [
    for (final path in paths)
      if (!allowed.contains(path))
        if (judgeLayout(path, questRepo: questRepo) case final reason?)
          (path, reason),
  ];
}

/// The exceptions that match no tracked path, or no longer break the
/// layout.
List<String> staleExceptions(
  Iterable<String> tracked,
  Iterable<String> exceptions,
) {
  final have = tracked.toSet();
  return [
    for (final e in exceptions)
      if (!have.contains(e) || judgeLayout(e) == null) e,
  ];
}

/// The tracked paths of the repository at absolute [repo]
/// (`git ls-files -z`); throws [StateError] when git fails or its answer is
/// no UTF-8.
List<String> trackedPaths(String repo) {
  final ProcessResult r;
  try {
    r = Process.runSync('git', [
      '-C',
      repo,
      'ls-files',
      '-z',
    ], stdoutEncoding: null);
  } on ProcessException catch (e) {
    throw StateError('`git ls-files` in $repo failed ($e)');
  }
  if (r.exitCode != 0) {
    throw StateError('`git ls-files` in $repo failed (exit ${r.exitCode})');
  }
  final String out;
  try {
    out = utf8.decode(r.stdout as List<int>);
  } on FormatException catch (e) {
    throw StateError('`git ls-files` in $repo failed ($e)');
  }
  return [
    for (final s in out.split('\u0000'))
      if (s.isNotEmpty) s,
  ];
}

/// The sweep's findings for the `_ai` at [scope] (Tom-root-relative) of
/// [tomRoot], from [tracked] and the exceptions file's [exceptions]: a
/// `stray` per path outside the layout, a `stale-exception` per exception
/// that matches nothing.
List<AiFinding> layoutFindings(
  String scope,
  List<String> tracked,
  List<String> exceptions,
) {
  final prefix = scope.isEmpty ? '' : '$scope/';
  final exceptionsPath = '${prefix}schemas/$layoutExceptionsFile';
  return [
    for (final (path, reason) in checkLayout(tracked, exceptions))
      AiFinding('stray', '$prefix$path', detail: reason),
    for (final path in staleExceptions(tracked, exceptions))
      AiFinding(
        'stale-exception',
        exceptionsPath,
        target: path,
        detail: '`$path` matches no stray any more - remove the line',
      ),
  ];
}

/// `ai.layout`.
class AiLayoutRule extends CheckRule {
  const AiLayoutRule();

  @override
  String get id => 'ai.layout';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every tracked path of _ai fits its layout, and no exception is stale';

  @override
  String get rationale =>
      'without an allow-list every tool or idea adds a folder at the top of '
      '_ai (ai_format_migration.md § 1, § 3.2; _ai/schemas/ai_layout.py, '
      'pass 10)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// It asks git for the tracked paths.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final scope = context.scope.path;
    final List<String> tracked;
    try {
      tracked = trackedPaths(s.absolute(scope));
    } on StateError catch (e) {
      // The guard counts an unmeasured layout as a failure.
      return [RuleFinding('not-measured', e.message, file: scope)];
    }
    final file = File(
      p.join(s.absolute(scope), 'schemas', layoutExceptionsFile),
    );
    List<String> exceptions;
    try {
      exceptions = readLayoutExceptions(_universalText(file.readAsBytesSync()));
    } on FileSystemException {
      exceptions = const [];
    }
    return [
      for (final f in layoutFindings(scope, tracked, exceptions))
        f.toRuleFinding(id),
    ];
  }
}

/// [bytes] as UTF-8 with Python's universal newlines.
String _universalText(List<int> bytes) =>
    utf8.decode(bytes).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
