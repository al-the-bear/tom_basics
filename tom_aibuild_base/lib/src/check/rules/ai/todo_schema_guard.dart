/// The commit guard of the `*.todo.yaml` corpus (ported from
/// `_ai/schemas/todo_schema_guard.py`): the staged rule of the `_ai` scope,
/// which `buildkit :check --scope _ai --staged` (the `_ai` pre-commit hook)
/// runs beside `ai.commit-scope`.
///
/// **Five invariants**, because the corpus regresses from several ends:
///
/// 1. DATA: a staged todo file satisfies the staged schema (writers follow
///    the file next to them, not the schema: three sessions wrote the
///    pre-migration dialect minutes after the corpus was cleaned).
/// 2. SCHEMA: a schema edit turns no previously valid file invalid (a
///    tightened `enum` silently invalidates fifty files).
/// 3. REFERENCES: a staged file's edges name todos that exist and no file
///    defines an id twice (a schema sees the shape of an edge, never its
///    target).
/// 4. REFERENCE REGRESSION: an edge that resolved at HEAD still resolves.
///    A rename or an archive strands edges in files the commit never
///    touched, which invariant 3 alone misses.
/// 5. ERASURE: an id HEAD carries in a file the commit MODIFIES survives
///    somewhere (2026-08-21: an archive moved 18 todos, only the removal
///    half was staged; every other invariant held). Scoped to modified
///    files: deleting a whole todo file is deliberate and routine.
///
/// Plus the layout of the added paths (`ai_layout.dart`). The commit scope
/// and the orphan imports are `ai.commit-scope`'s, never reported here.
///
/// **It reads the index, not the working tree**: `git show :<path>` and
/// HEAD's blobs. An index blob is a whole object (no torn read from a
/// neighbouring session's write), and a neighbour's half-written file is not
/// this commit's problem. The on-disk sweep of the whole Tom root is
/// therefore advisory only (`ai.commit-guard-advisory`): it is the only
/// pass that can observe a torn read.
///
/// **Quest checkouts.** A repo-based quest is a checkout at
/// `<_ai>/quests/<id>/` whose hooks path is `_ai`'s: it is judged as that
/// quest's folder of `_ai`, every path it lists read `quests/<id>/<path>`
/// ([GuardRepo.prefix]), `_ai`'s staged schema, its quest rules files part
/// of its layout. Any other repository borrowing the hooks path is named in
/// one line and not checked.
///
/// **Fail closed on content.** An unreadable path list (a path that is no
/// UTF-8) is a refusal with the remedy ([brokenPathRemedy]), never "the
/// corpus is fine". The Python failed OPEN on a missing `jsonschema` (an
/// unprovisioned host): the validator here is built in, so that case does
/// not exist.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_layout.dart';
import 'commit_scope.dart' show gitPaths, readIndexSource;
import 'ai_support.dart';
import 'todo_artefacts.dart' show artefactsGround, checkArtefacts;
import 'todo_references.dart';
import 'todo_scope.dart' show checkScope;
import 'todo_shape.dart' show TodoSchemaValidator, pyStr;

/// Where the todo schema lives in the `_ai` repository.
const todoSchemaRepoPath = 'schemas/yaml/todo.schema.json';

/// What git exports into a hook about the repository being committed: right
/// for that repository, wrong for any other one the guard reads (the `_ai`
/// a quest checkout belongs to).
const hookRepositoryEnvironment = [
  'GIT_DIR',
  'GIT_WORK_TREE',
  'GIT_INDEX_FILE',
  'GIT_COMMON_DIR',
  'GIT_OBJECT_DIRECTORY',
  'GIT_ALTERNATE_OBJECT_DIRECTORIES',
  'GIT_PREFIX',
];

/// The repository a commit is made in, as the guard reads its paths: the
/// directory git runs in, the [prefix] put before every listed path and
/// taken off for every object lookup (`''` for `_ai`, `quests/<id>/` for a
/// quest checkout), and the `_ai` ([ai]) the paths are relative to.
class GuardRepo {
  GuardRepo(this.dir, {this.prefix = '', String? ai, this.environment})
    : ai = ai ?? dir;

  final String dir;
  final String prefix;
  final String ai;

  /// The hook's environment (null: the process's), for git in [dir].
  final Map<String, String>? environment;

  /// The environment for git in a repository other than the one committed.
  Map<String, String> get otherEnvironment =>
      Map.of(environment ?? Platform.environment)
        ..removeWhere((k, _) => hookRepositoryEnvironment.contains(k));

  /// `<rev>:<path>` as git names the object: without the quest prefix.
  String object(String rev, String path) {
    final rel = prefix.isNotEmpty && path.startsWith(prefix)
        ? path.substring(prefix.length)
        : path;
    return '$rev:$rel';
  }

  /// A git command in `_ai`: with the hook's environment when that is the
  /// repository committed, without it when a quest checkout is.
  Future<String?> aiGitOk(List<String> args) => _gitOk(
    args,
    dir: ai,
    environment: prefix.isEmpty ? environment : otherEnvironment,
    replace: prefix.isNotEmpty,
  );
}

/// Runs git in [dir] and decodes its output strictly (a non-UTF-8 answer is
/// a [TodoParseError], never a lenient string); throws [ProcessException]
/// when it fails. [replace]: [environment] is the whole environment.
Future<String> _git(
  List<String> args, {
  required String dir,
  Map<String, String>? environment,
  bool replace = false,
}) async {
  final r = await Process.run(
    'git',
    args,
    workingDirectory: dir,
    environment: environment,
    includeParentEnvironment: !replace,
    stdoutEncoding: null,
    stderrEncoding: utf8,
  );
  if (r.exitCode != 0) {
    throw ProcessException('git', args, '${r.stderr}'.trim(), r.exitCode);
  }
  return decodeTodoBytes(
    r.stdout as List<int>,
    origin: 'git ${args.join(' ')}',
  );
}

/// [_git], null when git fails (an object that does not exist). Absence is
/// null; undecodable content still throws: collapsing it into absence would
/// read a non-UTF-8 file as "nothing staged" and commit it unchecked.
Future<String?> _gitOk(
  List<String> args, {
  required String dir,
  Map<String, String>? environment,
  bool replace = false,
}) async {
  try {
    return await _git(
      args,
      dir: dir,
      environment: environment,
      replace: replace,
    );
  } on ProcessException {
    return null;
  }
}

/// A listing of [repo] as real paths with its prefix (`gitPaths`: `-z`,
/// decoded strictly). [optional]: a failing git answers none.
Future<List<String>> _paths(
  GuardRepo repo,
  List<String> args, {
  bool optional = false,
}) async {
  try {
    return await gitPaths(
      repo.dir,
      args,
      prefix: repo.prefix,
      environment: repo.environment,
    );
  } on ProcessException {
    if (optional) return const [];
    rethrow;
  }
}

String _real(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return p.normalize(p.absolute(path));
  }
}

bool _same(String a, String b) => _real(a) == _real(b);

/// The repository being committed (git's top level of [cwd], default the
/// process's directory: where the hook runs): `_ai` ([aiDir]) itself, a
/// quest checkout `<_ai>/quests/<id>`, or null for any other.
Future<GuardRepo?> commitRepo(
  String aiDir, {
  String? cwd,
  Map<String, String>? environment,
}) async {
  final top = (await _git(
    const ['rev-parse', '--show-toplevel'],
    dir: cwd ?? Directory.current.path,
    environment: environment,
  )).trim();
  if (_same(top, aiDir)) return GuardRepo(aiDir, environment: environment);
  if (_same(p.dirname(top), p.join(aiDir, 'quests'))) {
    return GuardRepo(
      top,
      prefix: 'quests/${p.basename(top)}/',
      ai: aiDir,
      environment: environment,
    );
  }
  return null;
}

/// The directory a `--staged` run of the `_ai` scope judges the commit
/// from: the process's (where the hook runs: `_ai` or a quest checkout),
/// or `_ai` ([aiDir]) itself when the process runs outside it — a run
/// started from the Tom root asks for `_ai`'s commit.
String stagedRunDirectory(String aiDir, {String? cwd}) {
  final here = cwd ?? Directory.current.path;
  final ai = _real(aiDir);
  final dir = _real(here);
  return dir == ai || p.isWithin(ai, dir) ? here : aiDir;
}

/// Paths the index ADDS: new, copied, or the new name of a rename.
Future<List<String>> addedPaths(GuardRepo repo) => _paths(repo, const [
  'diff',
  '--cached',
  '--name-only',
  '--diff-filter=ACR',
]);

/// Paths added, copied or modified in the index. Deletions cannot regress.
Future<List<String>> stagedPaths(GuardRepo repo) => _paths(repo, const [
  'diff',
  '--cached',
  '--name-only',
  '--diff-filter=ACM',
]);

/// Every todo file the INDEX lists (a staged addition counts).
Future<List<String>> trackedCorpus(GuardRepo repo) async => [
  for (final x in await _paths(repo, const ['ls-files']))
    if (x.endsWith(corpusSuffix)) x,
];

/// Every todo file HEAD carries. Deliberately not the index: a staged
/// deletion is gone from the index, so an index baseline would drop the
/// deleted file from both sides of invariant 4 and see nothing.
Future<List<String>> headCorpusPaths(GuardRepo repo) async => [
  for (final x in await _paths(repo, const [
    'ls-tree',
    '-r',
    '--name-only',
    'HEAD',
  ], optional: true))
    if (x.endsWith(corpusSuffix)) x,
];

/// The layout of the added paths: `(path, reason)` for every one outside
/// the layout of `_ai`, the exceptions file of `_ai`'s index excepted; a
/// quest checkout's rules files at its top are part of its layout.
Future<List<(String, String)>> checkGuardLayout(GuardRepo repo) async {
  final text =
      await repo.aiGitOk(['show', ':schemas/$layoutExceptionsFile']) ?? '';
  return checkLayout(
    await addedPaths(repo),
    readLayoutExceptions(text),
    repo.prefix.isNotEmpty,
  );
}

/// `{path: text}` for every readable blob of [paths] at [rev], in ONE
/// `git cat-file --batch` (seventy `git show` spawns cost a second on a
/// macOS host, more on Windows). Absent and undecodable objects are left
/// out: an unparseable committed blob is not this commit's doing.
Future<Map<String, String>> readBlobs(
  GuardRepo repo,
  String rev,
  List<String> paths,
) async {
  if (paths.isEmpty) return const {};
  final requests = StringBuffer();
  for (final x in paths) {
    requests.write('${repo.object(rev, x)}\n');
  }
  final Process proc;
  try {
    proc = await Process.start(
      'git',
      const ['cat-file', '--batch'],
      workingDirectory: repo.dir,
      environment: repo.environment,
    );
  } on ProcessException {
    return const {};
  }
  final out = BytesBuilder(copy: false);
  final reading = proc.stdout.forEach(out.add);
  final draining = proc.stderr.drain<void>();
  proc.stdin.add(utf8.encode(requests.toString()));
  await proc.stdin.close();
  final code = await proc.exitCode;
  await reading;
  await draining;
  if (code != 0) return const {};

  final bytes = out.takeBytes();
  final texts = <String, String>{};
  var pos = 0;
  for (final x in paths) {
    // One header per request, in request order: `<sha> <type> <size>` for a
    // hit, `<request> missing` for a miss. The order is the contract.
    final newline = bytes.indexOf(10, pos);
    if (newline < 0) break;
    final header = latin1.decode(bytes.sublist(pos, newline));
    pos = newline + 1;
    if (header.endsWith(' missing')) continue;
    final size = int.tryParse(header.substring(header.lastIndexOf(' ') + 1));
    if (size == null || !header.contains(' ')) break;
    final end = pos + size > bytes.length ? bytes.length : pos + size;
    final body = bytes.sublist(pos, end);
    pos += size + 1; // the newline git appends
    try {
      texts[x] = decodeTodoBytes(body, origin: '$rev:$x');
    } on TodoParseError {
      continue;
    }
  }
  return texts;
}

/// The todo corpus at [rev] as `{path: data}` ([paths], default the index's
/// todo files). Reference checking needs the WHOLE corpus even to judge one
/// file: an edge usually points into a file the commit never touched.
Future<Map<String, Object?>> corpusAt(
  GuardRepo repo,
  String rev, {
  List<String>? paths,
}) async {
  final wanted = paths ?? await trackedCorpus(repo);
  final corpus = <String, Object?>{};
  for (final e in (await readBlobs(repo, rev, wanted)).entries) {
    try {
      corpus[e.key] = parseTodoYaml(e.value, origin: '$rev:${e.key}');
    } on TodoParseError {
      continue;
    }
  }
  return corpus;
}

/// The index content of every staged todo file, parsed. A deletion has no
/// index blob and drops out (the file is gone from the new corpus); a file
/// that does not parse drops out too (invariant 1 blames it already).
Future<Map<String, Object?>> stagedCorpusOverrides(GuardRepo repo) async {
  final override = <String, Object?>{};
  for (final path in await stagedPaths(repo)) {
    if (!path.endsWith(corpusSuffix)) continue;
    try {
      final text = await _indexText(repo, path);
      if (text == null) continue;
      override[path] = parseTodoYaml(text, origin: path);
    } on TodoParseError {
      continue;
    }
  }
  return override;
}

Future<String?> _indexText(GuardRepo repo, String path) => readIndexSource(
  repo.dir,
  path,
  prefix: repo.prefix,
  environment: repo.environment,
);

/// The corpus as HEAD has it and as this commit would leave it, from ONE
/// pass over HEAD's blobs: HEAD minus what the index no longer lists (the
/// only reason a deletion that strands an edge is seen), plus what it
/// stages.
Future<(Map<String, Object?>, Map<String, Object?>)> corpusPair(
  GuardRepo repo,
) async {
  final old = await corpusAt(repo, 'HEAD', paths: await headCorpusPaths(repo));
  final stillTracked = (await trackedCorpus(repo)).toSet();
  final fresh = <String, Object?>{
    for (final e in old.entries)
      if (stillTracked.contains(e.key)) e.key: e.value,
  };
  fresh.addAll(await stagedCorpusOverrides(repo));
  return (old, fresh);
}

/// [corpus] (`{path: data}`, paths relative to [aiDir]) as the reference
/// engine reads it: the quest folders it looks up are under [aiDir].
AiCorpus guardCorpus(String aiDir, Map<String, Object?> corpus) {
  final files = corpus.keys.toList()..sort();
  return AiCorpus(
    root: aiDir,
    files: files,
    texts: const {},
    data: Map.of(corpus),
    parseErrors: const {},
  );
}

String? _todoIdAt(Object? data, List<Object> path) {
  if (path.length < 2 || path[0] != 'todos' || path[1] is! int) return null;
  final todos = data is Map ? data['todos'] : null;
  if (todos is! List || (path[1] as int) >= todos.length) return null;
  final todo = todos[path[1] as int];
  final id = todo is Map ? todo['id'] : null;
  return id == null ? null : pyStr(id);
}

/// The violations of [data] against [validator] as findings of [kind]: field
/// the instance path, detail python-jsonschema's message (as `errors_for`
/// writes them).
List<AiFinding> _violations(
  String kind,
  String path,
  Object? data,
  TodoSchemaValidator validator,
) => [
  for (final e in validator.iterErrors(data))
    AiFinding(
      kind,
      path,
      todoId: _todoIdAt(data, e.path),
      field: e.location.isEmpty ? null : e.location,
      detail: e.message,
    ),
];

/// A parse failure's detail; a duplicate key names the key and its line
/// (`package:yaml` says only "Duplicate mapping key", PyYAML named both).
String _parseDetail(String text, TodoParseError error) {
  var detail = error.message;
  if (error.duplicateKey) {
    try {
      loadYamlNode(text);
    } on YamlException catch (e) {
      final span = e.span;
      detail = span == null
          ? '$detail (duplicate key)'
          : '$detail (duplicate key `${span.text.trim()}` at line '
                '${span.start.line + 1})';
    }
  }
  return 'PARSE: $detail';
}

/// Invariant 1: every staged todo file satisfies [validator] (the staged
/// schema). Kind `data`; a file that does not read is one `PARSE:` finding.
Future<List<AiFinding>> checkStagedData(
  GuardRepo repo,
  TodoSchemaValidator validator,
) async {
  final findings = <AiFinding>[];
  for (final path in await stagedPaths(repo)) {
    if (!path.endsWith(corpusSuffix)) continue;
    String? text;
    try {
      text = await _indexText(repo, path);
      if (text == null) continue;
      final data = parseTodoYaml(text, origin: path);
      findings.addAll(_violations('data', path, data, validator));
    } on TodoParseError catch (e) {
      findings.add(
        AiFinding('data', path, detail: _parseDetail(text ?? '', e)),
      );
    }
  }
  return findings;
}

/// Invariant 2: no todo file of the index that was valid under [oldSchema]
/// at [corpusRev] (the last committed state, so the answer is about the
/// schema change alone) is invalid under [newSchema]. Kind `schema-edit`.
Future<List<AiFinding>> checkSchemaEdit(
  GuardRepo repo,
  Object? oldSchema,
  Object? newSchema, {
  String corpusRev = 'HEAD',
}) async {
  final oldV = TodoSchemaValidator(oldSchema);
  final newV = TodoSchemaValidator(newSchema);
  final paths = await trackedCorpus(repo);
  final texts = await readBlobs(repo, corpusRev, paths);
  final findings = <AiFinding>[];
  for (final path in paths) {
    final text = texts[path];
    if (text == null) continue;
    final Object? data;
    try {
      data = parseTodoYaml(text, origin: '$corpusRev:$path');
    } on TodoParseError {
      continue;
    }
    if (!oldV.isValid(data)) continue; // already failing: not this edit
    findings.addAll(_violations('schema-edit', path, data, newV));
  }
  return findings;
}

/// Invariant 3: the blocking reference defects in the [staged] files of
/// [fresh] (the corpus this commit leaves). Scoped to them: a neighbouring
/// quest's stranded edge is not this commit's to fix. Findings keep the
/// reference engine's kinds (`stranded`, `duplicate-id`, ...).
(List<AiFinding>, TodoIndex) checkStagedReferences(
  AiCorpus fresh,
  Set<String> staged,
) {
  final (findings, index) = checkReferenceCorpus(fresh);
  return (
    [
      for (final f in referenceBlocking(findings))
        if (staged.contains(f.path)) f,
    ],
    index,
  );
}

/// A finding's identity across two revisions, independent of its wording
/// and folder.
(String, String, String?, String?, String?) _key(AiFinding f) =>
    (f.kind, p.posix.basename(f.path ?? ''), f.todoId, f.field, f.target);

/// Invariant 4: the blocking defects of [fresh] that [old] (HEAD) did not
/// have. Sets, not counts: fixing one edge and breaking another is refused.
List<AiFinding> checkReferenceRegression(AiCorpus old, AiCorpus fresh) {
  final was = {
    for (final f in referenceBlocking(checkReferenceCorpus(old).$1)) _key(f),
  };
  return [
    for (final f in referenceBlocking(checkReferenceCorpus(fresh).$1))
      if (!was.contains(_key(f))) f,
  ];
}

/// The todo ids of one parsed file.
Set<String> idsIn(Object? data) => {
  for (final t in todosOf(data))
    if (t['id'] case final String id) id,
};

/// Invariant 5: an id a [staged] file carries at HEAD ([old]) that is
/// nowhere in [fresh]. Against the WHOLE new corpus, not the same file: an
/// archive removes an id here and adds it to a sibling. Files the commit
/// adds or deletes drop out. Kind `id-erased`.
List<AiFinding> checkIdErasure(
  Map<String, Object?> old,
  Map<String, Object?> fresh,
  Set<String> staged,
) {
  final surviving = <String>{for (final d in fresh.values) ...idsIn(d)};
  final erased = <AiFinding>[];
  for (final path in staged.toList()..sort()) {
    if (!old.containsKey(path) || !fresh.containsKey(path)) continue;
    for (final tid in idsIn(old[path]).difference(surviving).toList()..sort()) {
      erased.add(
        AiFinding(
          'id-erased',
          path,
          todoId: tid,
          detail:
              'at HEAD in this file, now nowhere in the corpus -- archiving '
              'and deleting RELOCATE a todo, so a vanished id usually means '
              'the sibling file that received it was not staged',
        ),
      );
    }
  }
  return erased;
}

/// The advisory sweep of every todo file under the Tom root ([disk]), the
/// files outside this repository included: `{path: violations}` (kind
/// `disk-invalid`, paths relative to the Tom root). A file that did not
/// read (torn, deleted since the walk) is a concurrent change, never a
/// finding.
Map<String, List<AiFinding>> checkDiskCorpus(
  AiCorpus disk,
  TodoSchemaValidator validator,
) {
  final failures = <String, List<AiFinding>>{};
  for (final rel in disk.files) {
    if (disk.parseErrors.containsKey(rel) || !disk.data.containsKey(rel)) {
      continue;
    }
    final found = _violations('disk-invalid', rel, disk.data[rel], validator);
    if (found.isNotEmpty) failures[rel] = found;
  }
  return failures;
}

/// The sweep's findings minus the files this commit was refused over
/// ([refused], relative to [aiDir]): those are reported once, under the
/// blocking heading. Only what was refused: a staged file whose index is
/// valid and whose working copy is broken is reported nowhere else.
/// Compared by real path, as the mounts differ.
Map<String, List<AiFinding>> outsideThisCommit(
  Map<String, List<AiFinding>> swept,
  String tomRoot,
  String aiDir,
  Iterable<String> refused,
) {
  final named = {for (final x in refused) _real(p.join(aiDir, x))};
  return {
    for (final e in swept.entries)
      if (!named.contains(_real(p.join(tomRoot, e.key)))) e.key: e.value,
  };
}

/// One line each for the advisory passes 5 (bare-directory scopes) and 6
/// (`scope.files` paths not on disk) over [corpus], the corpus this commit
/// leaves; the artefacts resolved against the code workspaces under
/// [tomRoot]. Printed, never gating: a tree-wide todo and a todo that will
/// create its file are correct states.
List<String> advisoryLines(Map<String, Object?> corpus, String tomRoot) {
  final scope = checkScope(guardCorpus(tomRoot, corpus));
  final hiding = scope
      .where((f) => f.detail.contains('other live todos name'))
      .length;
  final roots = [
    for (final r in codeRoots(tomRoot)) p.normalize(p.join(tomRoot, r)),
  ];
  final artefacts = checkArtefacts(corpus, roots);
  int count(String kind) => artefacts.where((f) => f.kind == kind).length;
  return [
    'todo-advisory (the corpus this commit leaves; never blocks):',
    '  scope: ${scope.length} live todo(s) scope a bare directory, '
        '$hiding hiding a file another live todo names',
    '  artefacts: ${artefacts.length} scope.files path(s) not on disk -- '
        '${count('artefact-elsewhere')} with a candidate elsewhere, '
        '${count('artefact-unresolved')} resolving to no package, '
        '${count('artefact-absent')} simply absent',
    for (final line in artefactsGround(roots)) '    $line',
    '  python3 _ai/schemas/validate_todo_corpus.py -v   names them '
        '(it reads the working tree)',
  ];
}

/// What to tell someone whose repository paths do not decode. Every
/// listing takes `-z` and names files INSIDE the clone; `rev-parse
/// --show-toplevel` names the clone's own directory, so "rename a tracked
/// path" would send them hunting in the wrong place.
String brokenPathRemedy(String detail) {
  if (detail.contains('rev-parse')) {
    return '  The directory this clone lives in is not UTF-8. Move the\n'
        '  clone to a path that is, or re-clone there.';
  }
  return '  A tracked path in this clone is not UTF-8. Run\n'
      "    git ls-files | grep '\\\\'\n"
      "  to see it in git's own quoted form (which is ASCII and\n"
      '  reversible), then rename it.';
}

/// The schema as [rev] has it, or null when absent or no JSON.
Future<Object?> schemaAt(GuardRepo repo, String rev) async {
  final text = await _gitOk(
    ['show', '$rev:$todoSchemaRepoPath'],
    dir: repo.dir,
    environment: repo.environment,
  );
  if (text == null) return null;
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// What a commit of the guard's repository amounts to.
class GuardVerdict {
  GuardVerdict({
    this.notChecked,
    this.blocking = const [],
    this.disk = const [],
    this.advisory = const [],
    this.touchedCorpus = false,
  });

  /// The one line for a repository that is neither `_ai` nor one of its
  /// quest checkouts; nothing else is judged then.
  final String? notChecked;

  /// What refuses the commit, paths relative to `_ai` (a quest checkout's
  /// with its prefix): kinds `data`, `schema-edit`, `reference`,
  /// `reference-regression`, `erasure`, `layout`, `paths-unreadable`,
  /// `schema-unreadable`.
  final List<AiFinding> blocking;

  /// The sweep's files that do not validate and are not refused here, paths
  /// relative to the Tom root (`disk-invalid`).
  final List<AiFinding> disk;

  /// The advisory lines (only on a commit that passed and touched the
  /// corpus).
  final List<String> advisory;

  /// The commit stages or deletes a todo file.
  final bool touchedCorpus;

  bool get refused => blocking.isNotEmpty;
}

AiFinding _as(String kind, AiFinding f) => AiFinding(
  kind,
  f.path,
  todoId: f.todoId,
  field: f.field,
  target: f.target,
  detail: '${f.kind}: ${f.detail}',
  line: f.line,
);

/// The guard on the commit being made: the repository of [cwd] (default the
/// process's directory) judged against `_ai` at [aiDir], the sweep over the
/// Tom root [tomRoot] ([disk], default read now; [sweep] false: no sweep,
/// no advisory lines). [environment] is the hook's (null: the process's).
Future<GuardVerdict> runGuard({
  required String aiDir,
  required String tomRoot,
  String? cwd,
  Map<String, String>? environment,
  AiCorpus? disk,
  bool sweep = true,
}) async {
  try {
    return await _runGuard(
      aiDir: aiDir,
      tomRoot: tomRoot,
      cwd: cwd,
      environment: environment,
      disk: disk,
      sweep: sweep,
    );
  } on TodoParseError catch (e) {
    // A listing that does not decode: content the guard cannot check, so a
    // refusal, never "the corpus is fine".
    return GuardVerdict(
      blocking: [
        AiFinding(
          'paths-unreadable',
          null,
          detail:
              "cannot read this repository's paths: ${e.message}\n"
              '${brokenPathRemedy(e.message)}',
        ),
      ],
    );
  }
}

Future<GuardVerdict> _runGuard({
  required String aiDir,
  required String tomRoot,
  String? cwd,
  Map<String, String>? environment,
  AiCorpus? disk,
  required bool sweep,
}) async {
  final here = cwd ?? Directory.current.path;
  final repo = await commitRepo(aiDir, cwd: here, environment: environment);
  if (repo == null) {
    final top = (await _git(
      const ['rev-parse', '--show-toplevel'],
      dir: here,
      environment: environment,
    )).trim();
    return GuardVerdict(
      notChecked:
          'todo-schema: not checked -- $top uses the hooks of $aiDir but is '
          'neither that _ai nor one of its quest checkouts (quests/<id>/)',
    );
  }

  final blocking = <AiFinding>[];
  final schemaText = await repo.aiGitOk(['show', ':$todoSchemaRepoPath']);
  Object? newSchema;
  try {
    newSchema = schemaText == null
        ? jsonDecode(
            File(
              p.joinAll([aiDir, ...todoSchemaRepoPath.split('/')]),
            ).readAsStringSync(),
          )
        : jsonDecode(schemaText);
  } on Object catch (e) {
    return GuardVerdict(
      blocking: [
        AiFinding(
          'schema-unreadable',
          todoSchemaRepoPath,
          detail: 'the staged todo schema does not read: $e',
        ),
      ],
    );
  }
  final validator = TodoSchemaValidator(newSchema);
  final stagedNow = await stagedPaths(repo);

  // The allow-list: no new top-level entry, no new file kind or code
  // folder at a quest's top level. No escape hatch: a stray is moved.
  for (final (path, reason) in await checkGuardLayout(repo)) {
    blocking.add(AiFinding('layout', path, detail: reason));
  }

  final staged = await checkStagedData(repo, validator);
  blocking.addAll(staged);

  if (stagedNow.contains(todoSchemaRepoPath)) {
    final old = await schemaAt(repo, 'HEAD');
    if (old != null) {
      blocking.addAll(await checkSchemaEdit(repo, old, newSchema));
    }
  }

  // Invariants 3-5, only when the commit touches the corpus: otherwise no
  // edge and no target can have moved, and the corpus pair is the
  // expensive read.
  final stagedTodos = {
    for (final x in stagedNow)
      if (x.endsWith(corpusSuffix)) x,
  };
  final deletesTodos = (await headCorpusPaths(
    repo,
  )).toSet().difference((await trackedCorpus(repo)).toSet()).isNotEmpty;
  final touched = stagedTodos.isNotEmpty || deletesTodos;
  Map<String, Object?> fresh = const {};
  if (touched) {
    final (old, now) = await corpusPair(repo);
    fresh = now;
    final oldCorpus = guardCorpus(aiDir, old);
    final newCorpus = guardCorpus(aiDir, now);
    final (mine, _) = checkStagedReferences(newCorpus, stagedTodos);
    blocking.addAll(mine.map((f) => _as('reference', f)));
    blocking.addAll(
      checkReferenceRegression(
        oldCorpus,
        newCorpus,
      ).map((f) => _as('reference-regression', f)),
    );
    blocking.addAll(
      checkIdErasure(old, now, stagedTodos).map((f) => _as('erasure', f)),
    );
  }

  if (!sweep) return GuardVerdict(blocking: blocking, touchedCorpus: touched);

  final swept = checkDiskCorpus(disk ?? AiCorpus.onDisk(tomRoot), validator);
  final warn = outsideThisCommit(swept, tomRoot, aiDir, {
    for (final f in staged) f.path!,
  });
  return GuardVerdict(
    blocking: blocking,
    disk: [for (final rel in warn.keys.toList()..sort()) ...warn[rel]!],
    advisory: blocking.isEmpty && touched
        ? advisoryLines(fresh, tomRoot)
        : const [],
    touchedCorpus: touched,
  );
}

/// What a CI mode answers: its exit code, its findings and its one line.
class GuardModeResult {
  GuardModeResult(this.exitCode, this.findings, this.message);

  final int exitCode;
  final List<AiFinding> findings;
  final String message;
}

/// The CI mode `--schema-diff <old> <new>`: the schema edit between two
/// commits of `_ai` ([aiDir]) judged as the hook judges the staged one,
/// over the index's todo files at [oldRev]. No CI has run since
/// 2026-10-07: an engine function, no command entry point.
Future<GuardModeResult> guardSchemaDiff(
  String aiDir,
  String oldRev,
  String newRev, {
  Map<String, String>? environment,
}) async {
  final repo = GuardRepo(aiDir, environment: environment);
  final old = await schemaAt(repo, oldRev);
  final fresh = await schemaAt(repo, newRev);
  if (old == null || fresh == null) {
    return GuardModeResult(
      0,
      const [],
      'todo-schema: no schema at $oldRev/$newRev; nothing to compare',
    );
  }
  final regressed = await checkSchemaEdit(repo, old, fresh, corpusRev: oldRev);
  if (regressed.isNotEmpty) {
    return GuardModeResult(
      1,
      regressed,
      'todo-schema: the schema edit $oldRev..$newRev invalidates files that '
      'were valid at $oldRev',
    );
  }
  return GuardModeResult(
    0,
    const [],
    'todo-schema: schema edit $oldRev..$newRev invalidates nothing',
  );
}

/// The CI mode `--refs-only [rev]`: the committed corpus at [rev] judged on
/// references alone, the whole corpus (declared debt still does not fail).
Future<GuardModeResult> guardRefsOnly(
  String aiDir, {
  String rev = 'HEAD',
  Map<String, String>? environment,
}) async {
  final repo = GuardRepo(aiDir, environment: environment);
  final corpus = await corpusAt(
    repo,
    rev,
    paths: rev == 'HEAD' ? await headCorpusPaths(repo) : null,
  );
  final (findings, index) = checkReferenceCorpus(guardCorpus(aiDir, corpus));
  final blocking = referenceBlocking(findings);
  final counts = summarizeFindings(findings);
  final keys = counts.keys.toList()..sort();
  final summary = keys.isEmpty
      ? ''
      : '   (${keys.map((k) => '$k=${counts[k]}').join(', ')})';
  return GuardModeResult(
    blocking.isEmpty ? 0 : 1,
    blocking,
    'todo-refs: ${index.everywhere.length} ids at $rev   '
    'failing: ${blocking.length}$summary',
  );
}

// --------------------------------------------------------------- rules

final _verdicts = <String, GuardVerdict>{};

/// The verdict on the commit being made, with the sweep: computed once per
/// state of the commit (the repository, its HEAD and its index) and shared
/// by the guard and its advisory, which run in one batch.
Future<GuardVerdict> _verdictOf(RuleContext context) async {
  final tomRoot = context.snapshot.tomRoot;
  final aiDir = context.snapshot.absolute(context.scope.path);
  final cwd = stagedRunDirectory(aiDir);
  final key = await _commitStateKey(aiDir, cwd);
  final known = key == null ? null : _verdicts[key];
  if (known != null) return known;
  final verdict = await runGuard(
    aiDir: aiDir,
    tomRoot: tomRoot,
    cwd: cwd,
    disk: corpusOnDisk(tomRoot),
  );
  if (key != null) _verdicts[key] = verdict;
  return verdict;
}

/// The repository of [cwd], its HEAD and its index file's size and time;
/// null when git cannot say (the verdict is then not shared).
Future<String?> _commitStateKey(String aiDir, String cwd) async {
  final out = await _gitOk(const [
    'rev-parse',
    '--show-toplevel',
    '--git-path',
    'index',
    'HEAD',
  ], dir: cwd);
  if (out == null) return null;
  final lines = const LineSplitter().convert(out.trim());
  if (lines.length < 3) return null;
  final env = Platform.environment['GIT_INDEX_FILE'];
  final index = File(p.absolute(cwd, env ?? lines[1]));
  final stat = index.statSync();
  return [
    aiDir,
    lines[0],
    lines[2],
    index.path,
    stat.size,
    stat.modified.microsecondsSinceEpoch,
  ].join('|');
}

String _prefixed(String scope, String? path) => path == null
    ? scope
    : scope.isEmpty
    ? path
    : '$scope/$path';

/// `ai.commit-guard`: the commit being made keeps the todo corpus whole
/// (invariants 1-5) and adds nothing outside the layout of `_ai`.
class AiCommitGuardRule extends CheckRule {
  const AiCommitGuardRule();

  @override
  String get id => commitGuardId;

  @override
  int get version => 1;

  @override
  String get title =>
      'A commit of _ai keeps the todo corpus valid, its edges resolved and '
      'its ids, and adds nothing outside the layout';

  @override
  String get rationale =>
      'The staged todo files fit the staged schema, a schema edit '
      'invalidates no valid file, staged edges resolve, no edge that '
      'resolved at HEAD is stranded, a modified file drops no id into '
      'nowhere, an added path fits the layout of _ai; judged on the index, '
      'never the shared working tree (_ai/schemas/todo_schema_guard.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.only;

  /// It reads the git index, HEAD and the process's directory: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!context.snapshot.staged) return const [];
    final GuardVerdict verdict;
    try {
      verdict = await _verdictOf(context);
    } on ProcessException catch (e) {
      throw RuleCannotRun('the commit guard cannot run git: $e');
    }
    if (verdict.notChecked case final line?) throw RuleCannotRun(line);
    return commitGuardFindings(context.scope.path, verdict);
  }
}

/// `ai.commit-guard-advisory`: the todo files on disk that do not validate
/// and are not this commit's, and the advisory counts of passes 5 and 6.
class AiCommitGuardAdvisoryRule extends CheckRule {
  const AiCommitGuardAdvisoryRule();

  @override
  String get id => commitGuardAdvisoryId;

  @override
  int get version => 1;

  @override
  String get title =>
      'What a commit of _ai does not carry: invalid todo files on disk, '
      'bare-directory scopes and absent scope.files paths';

  @override
  String get rationale =>
      'The on-disk sweep sees the todo files outside _ai but can observe a '
      'torn read, so it never blocks; the advisory passes ask a question '
      '(a tree-wide todo, a file still to be written) and are put in front '
      'of the committer when the numbers change '
      '(_ai/schemas/todo_schema_guard.py, SCE188)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  @override
  StagedUse get staged => StagedUse.only;

  /// It reads the git index, the Tom root's todo files and code roots.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!context.snapshot.staged) return const [];
    final GuardVerdict verdict;
    try {
      verdict = await _verdictOf(context);
    } on ProcessException catch (e) {
      throw RuleCannotRun('the commit guard cannot run git: $e');
    }
    if (verdict.notChecked case final line?) throw RuleCannotRun(line);
    return commitGuardAdvisoryFindings(verdict);
  }
}

/// The id of [AiCommitGuardRule].
const commitGuardId = 'ai.commit-guard';

/// The id of [AiCommitGuardAdvisoryRule].
const commitGuardAdvisoryId = 'ai.commit-guard-advisory';

/// [verdict]'s blocking findings as `ai.commit-guard` reports them, their
/// paths under the `_ai` [scope] (relative to the Tom root).
List<RuleFinding> commitGuardFindings(String scope, GuardVerdict verdict) => [
  for (final f in verdict.blocking)
    AiFinding(
      f.kind,
      f.kind == 'paths-unreadable' ? f.path : _prefixed(scope, f.path),
      todoId: f.todoId,
      field: f.field,
      target: f.target,
      detail: f.detail,
      line: f.line,
    ).toRuleFinding(
      commitGuardId,
      repeat: f.kind == 'erasure'
          ? 'stage the sibling file that received them, or commit with '
                '--no-verify if the erasure is intended'
          : null,
    ),
];

/// [verdict]'s sweep and advisory lines as `ai.commit-guard-advisory`
/// reports them: one `disk-invalid` per violation, one `advisory` per count
/// line (the heading and the closing pointer are the report's frame).
List<RuleFinding> commitGuardAdvisoryFindings(GuardVerdict verdict) {
  final lines = verdict.advisory;
  return [
    for (final f in verdict.disk)
      f.toRuleFinding(
        commitGuardAdvisoryId,
        repeat: 'not blocking: not part of this commit',
      ),
    if (lines.length > 2)
      for (final line in lines.sublist(1, lines.length - 1))
        AiFinding('advisory', null, detail: line.trim()).toRuleFinding(
          commitGuardAdvisoryId,
          repeat: 'buildkit :check --scope _ai',
        ),
  ];
}
