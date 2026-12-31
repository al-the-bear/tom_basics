/// The commit scope of `_ai` (ported from `_ai/schemas/commit_scope.py`):
/// refuse a commit that carries a neighbouring session's work.
///
/// `_ai` is ONE clone symlinked into every workspace mount, and several agent
/// sessions write it at once. A session running `git add -A` or
/// `git commit -a` stages whatever its neighbours have in the working tree,
/// under a message describing something else; tracked files move, untracked
/// new files do not, so `main` ends up internally inconsistent (2026-08-03:
/// a guard that imported a module the commit left behind, unloadable on
/// `main` for 27 minutes).
///
/// Detection rather than prevention: a private `GIT_INDEX_FILE` makes
/// staging private, but `git add -A` walks the shared WORKING TREE, so the
/// neighbour's files are captured anyway (the two-session tests measure
/// it). The remedy is a scope rule, cheap because the corpus is already
/// scoped: one quest per commit, `schemas/` on its own, and inside a quest
/// the todo files apart from the trail every open session writes. Two
/// sessions editing one AUTHORED file of one quest are not told apart:
/// that needs session identity.
///
/// The engine ([checkScope], [checkUntrackedImports], [checkCommitScope])
/// is a pure function over repository-relative staged paths, so the commit
/// guard calls it; the git reading ([readStagedPaths], [readTrackedPy],
/// [readIndexSource]) is separate and thin.
library;

import 'dart:convert';
import 'dart:io';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';
import 'todo_schema_guard.dart'
    show commitRepo, stagedPaths, stagedRunDirectory;

/// A commit is scoped to one quest.
const questPrefix = 'quests/';

/// Shared infrastructure, its own commit: mixing it with a quest directory
/// is the incident's exact shape.
const sharedPrefix = 'schemas/';

/// The deliberate way out for the genuinely cross-quest commit (a corpus
/// repair). Typed per invocation: a hatch that can be left on is an off
/// switch.
const wideCommitEnv = 'TOM_AI_WIDE_COMMIT';

// Python's `$` (re.match without MULTILINE) also matches before a final
// newline; `\n?$` gives the same verdict.

/// The files whoever does the work writes.
final _todoFamily = RegExp(r'^quests/[^/]+/todos[^/]*\.todo\.yaml\n?$');

/// The files every open session writes, all the time.
final _trailFamily = RegExp(
  r'^quests/[^/]+/(?:'
  r'live-trail[^/]*\.md'
  r'|history/.+'
  r'|config/extension_config\.[^/]+\.[^/]+\.yaml'
  r'|qa\.[^/]+\.[^/]+\.md'
  r'|memory/candidates\.[^/]+\.md'
  r'|session-todo\.[^/]+'
  r')\n?$',
);

/// Python's `\s` on `str` (the characters `str.isspace` accepts), which is
/// not JavaScript's: it has `\x1c`-`\x1f` and `\x85`, and lacks `﻿`.
const _pySpace =
    r'[\t\n\x0b\x0c\r\x1c-\x1f \x85\xa0  -   '
    r'  　]';

/// `import x` / `from x import ...` at the start of a line. Module-level
/// only: a nested import is a deliberate lazy import. Python's MULTILINE `^`
/// follows `\n` only (Dart's would follow `\r` too), hence the lookbehind.
final _importRe = RegExp(
  '(?:^|(?<=\\n))(?:import|from)$_pySpace+([A-Za-z_][A-Za-z0-9_]*)',
);

/// `todo`, `trail`, or null for every other file.
String? familyOf(String path) {
  if (_todoFamily.hasMatch(path)) return 'todo';
  if (_trailFamily.hasMatch(path)) return 'trail';
  return null;
}

/// The quest directory [path] belongs to, or null.
String? questOf(String path) {
  if (!path.startsWith(questPrefix)) return null;
  final rest = path.substring(questPrefix.length).split('/');
  return rest.length > 1 ? rest[0] : null;
}

/// Whether [environment] (default the process's) asks for a wide commit:
/// [wideCommitEnv] set to anything but empty or `0`.
bool wideCommitAllowed([Map<String, String>? environment]) {
  final v = (environment ?? Platform.environment)[wideCommitEnv] ?? '';
  return v != '' && v != '0';
}

/// Findings for a staged set that spans more than one session's work:
/// `multi-quest`, `shared-mixed`, `family-mixed` (texts as the guard prints
/// them). [staged] is the repository-relative paths in the index;
/// [allowWide] defaults to [wideCommitAllowed] over [environment].
List<AiFinding> checkScope(
  List<String> staged, {
  bool? allowWide,
  Map<String, String>? environment,
}) {
  if (allowWide ?? wideCommitAllowed(environment)) return const [];

  // Python keeps the truthy names: `quests//x` (an empty name) is none.
  final quests = _sorted({
    for (final p in staged)
      if (questOf(p) case final q? when q.isNotEmpty) q,
  });
  final shared = _sorted([
    for (final p in staged)
      if (p.startsWith(sharedPrefix)) p,
  ]);

  final findings = <AiFinding>[];
  if (quests.length > 1) {
    findings.add(
      AiFinding(
        'multi-quest',
        null,
        detail:
            'this commit touches ${quests.length} quest directories '
            "(${quests.join(', ')}) -- a session's work is scoped to one",
      ),
    );
  }
  if (quests.isNotEmpty && shared.isNotEmpty) {
    findings.add(
      AiFinding(
        'shared-mixed',
        null,
        detail:
            'this commit mixes shared $sharedPrefix with quest work '
            "(${quests.join(', ')}) -- commit the shared change on its own",
      ),
    );
  }

  for (final quest in quests) {
    final own = [
      for (final p in staged)
        if (questOf(p) == quest) p,
    ];
    final trail = _sorted([
      for (final p in own)
        if (familyOf(p) == 'trail') p,
    ]);
    if (trail.isNotEmpty && own.any((p) => familyOf(p) == 'todo')) {
      var shown = trail.take(3).map(_basename).join(', ');
      if (trail.length > 3) shown += ', and ${trail.length - 3} more';
      findings.add(
        AiFinding(
          'family-mixed',
          null,
          target: quest,
          detail:
              "this commit stages $quest's todo file together with its trail "
              '($shown) -- every open session writes the trail, so commit it '
              'on its own',
        ),
      );
    }
  }
  return findings;
}

/// Findings (`orphan-import`) for a staged module importing a sibling the
/// commit leaves behind: the half that actually broke `main`, which no scope
/// rule catches.
///
/// Narrow on purpose: a module is reported only when a file of that name
/// EXISTS beside the importer on disk ([siblingExists]) and is not in
/// [known] (every module name the commit WILL have, tracked plus staged).
/// Without the disk check `os` and `sys` would be reported everywhere. No
/// escape hatch: a commit that cannot import itself is never meant.
/// [readSource] answers a staged file's content (null: none); [pathPrefix]
/// is put before the importer's path in the finding (the repository's path
/// relative to the Tom root, e.g. `_ai/`).
List<AiFinding> checkUntrackedImports(
  List<String> staged,
  Set<String> known,
  String? Function(String path) readSource,
  bool Function(String rel) siblingExists, {
  String pathPrefix = '',
}) {
  final findings = <AiFinding>[];
  for (final path in _sorted(staged)) {
    if (!path.endsWith('.py')) continue;
    final src = readSource(path);
    if (src == null) continue;
    final here = _dirname(path);
    final mods = _sorted({for (final m in _importRe.allMatches(src)) m[1]!});
    for (final mod in mods) {
      if (known.contains(mod)) continue;
      final sibling = here.isEmpty
          ? '$mod.py'
          : here.endsWith('/')
          ? '$here$mod.py'
          : '$here/$mod.py';
      if (!siblingExists(sibling)) continue;
      findings.add(
        AiFinding(
          'orphan-import',
          '$pathPrefix$path',
          target: mod,
          detail:
              '$path imports `$mod`, which is present on disk ($sibling) but '
              'NOT in this commit',
        ),
      );
    }
  }
  return findings;
}

/// The importable module names [paths] provides inside [directory].
Set<String> moduleNames(Iterable<String> paths, String directory) => {
  for (final p in paths)
    if (_dirname(p) == directory && _basename(p).endsWith('.py'))
      _basename(p).substring(0, _basename(p).length - 3),
};

/// Both passes as the commit guard runs them: the scope over every staged
/// path, the orphan imports over the staged `schemas/` modules against the
/// modules of [trackedPy] plus [staged] in `schemas`.
List<AiFinding> checkCommitScope({
  required List<String> staged,
  required List<String> trackedPy,
  required String? Function(String path) readSource,
  required bool Function(String rel) siblingExists,
  bool? allowWide,
  Map<String, String>? environment,
  String pathPrefix = '',
}) => [
  ...checkScope(staged, allowWide: allowWide, environment: environment),
  ...checkUntrackedImports(
    [
      for (final p in staged)
        if (p.startsWith(sharedPrefix)) p,
    ],
    moduleNames([...trackedPy, ...staged], 'schemas'),
    readSource,
    siblingExists,
    pathPrefix: pathPrefix,
  ),
];

// ---------------------------------------------------------------- git

/// A git listing as REAL paths: `-z` (git's default quoting renders a
/// non-ASCII byte as an octal escape, so a path would fall out of every
/// suffix filter), decoded strictly (a path that is not UTF-8 throws
/// [TodoParseError] rather than becoming a name that is silently not
/// found). [prefix] goes before every path: `quests/<id>/` for a quest
/// checkout, which is judged as that quest's folder of `_ai`.
Future<List<String>> gitPaths(
  String repoDir,
  List<String> args, {
  String prefix = '',
  Map<String, String>? environment,
}) async {
  final r = await Process.run(
    'git',
    ['-C', repoDir, args.first, '-z', ...args.skip(1)],
    environment: environment,
    includeParentEnvironment: environment == null,
    stdoutEncoding: null,
    stderrEncoding: utf8,
  );
  if (r.exitCode != 0) {
    throw ProcessException('git', args, '${r.stderr}'.trim(), r.exitCode);
  }
  final out = decodeTodoBytes(
    r.stdout as List<int>,
    origin: 'git ${args.join(' ')}',
  );
  return [
    for (final p in out.split('\u0000'))
      if (p.isNotEmpty) '$prefix$p',
  ];
}

/// Paths added, copied or modified in the index (deletions cannot regress).
Future<List<String>> readStagedPaths(
  String repoDir, {
  String prefix = '',
  Map<String, String>? environment,
}) => gitPaths(
  repoDir,
  const ['diff', '--cached', '--name-only', '--diff-filter=ACM'],
  prefix: prefix,
  environment: environment,
);

/// Every tracked `.py` (the index, so a module staged in this commit
/// counts: a fresh clone of the commit gets it).
Future<List<String>> readTrackedPy(
  String repoDir, {
  String prefix = '',
  Map<String, String>? environment,
}) async => [
  for (final p in await gitPaths(
    repoDir,
    const ['ls-files'],
    prefix: prefix,
    environment: environment,
  ))
    if (p.endsWith('.py')) p,
];

/// The staged content of [path] (`git show :<path>`), null when the index
/// has none; not UTF-8 throws [TodoParseError].
Future<String?> readIndexSource(
  String repoDir,
  String path, {
  String prefix = '',
  Map<String, String>? environment,
}) async {
  final rel = prefix.isNotEmpty && path.startsWith(prefix)
      ? path.substring(prefix.length)
      : path;
  final r = await Process.run(
    'git',
    ['-C', repoDir, 'show', ':$rel'],
    environment: environment,
    includeParentEnvironment: environment == null,
    stdoutEncoding: null,
    stderrEncoding: utf8,
  );
  if (r.exitCode != 0) return null;
  return decodeTodoBytes(r.stdout as List<int>, origin: 'git show :$rel');
}

// --------------------------------------------------------------- rule

/// `ai.commit-scope`: a commit of `_ai` holds one session's work.
class AiCommitScopeRule extends CheckRule {
  const AiCommitScopeRule();

  @override
  String get id => 'ai.commit-scope';

  @override
  int get version => 1;

  @override
  String get title =>
      "A commit of _ai holds one session's work and can import itself";

  @override
  String get rationale =>
      '_ai is one clone shared by concurrent sessions: git add -A publishes '
      "a neighbour's working tree under this commit's message. One quest per "
      'commit, schemas/ on its own, a todo file apart from its trail, no '
      'staged module importing a sibling left behind; TOM_AI_WIDE_COMMIT=1 '
      'lets a deliberate wide commit through '
      '(_ai/schemas/commit_scope.py, repo_remote_execution.md § 3)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.only;

  /// It reads the git index and the environment: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!context.snapshot.staged) return const [];
    final scope = context.scope.path;
    final aiDir = context.snapshot.absolute(scope);
    final prefix = scope.isEmpty ? '' : '$scope/';
    // The repository being committed, as the guard reads it: `_ai`, or a
    // quest checkout whose paths read `quests/<id>/<path>`.
    final repo = await commitRepo(aiDir, cwd: stagedRunDirectory(aiDir));
    if (repo == null) {
      throw RuleCannotRun(
        'not checked: the repository committed is neither $aiDir nor one '
        'of its quest checkouts (quests/<id>/)',
      );
    }
    final repoDir = repo.dir;
    try {
      final staged = await stagedPaths(repo);
      final schemaPy = [
        for (final p in staged)
          if (p.startsWith(sharedPrefix) && p.endsWith('.py')) p,
      ];
      final sources = {
        for (final p in schemaPy) p: await readIndexSource(repoDir, p),
      };
      final trackedPy = schemaPy.isEmpty
          ? const <String>[]
          : await readTrackedPy(repoDir);
      final findings = checkCommitScope(
        staged: staged,
        trackedPy: trackedPy,
        readSource: (p) => sources[p],
        siblingExists: (rel) =>
            File(context.snapshot.absolute('$prefix$rel')).existsSync(),
        pathPrefix: prefix,
      );
      return [
        for (final f in findings)
          f.toRuleFinding(
            id,
            repeat: f.kind == 'orphan-import'
                ? null
                : 'name the paths you commit, or repeat a deliberate wide '
                      'commit with $wideCommitEnv=1',
          ),
      ];
    } on TodoParseError catch (e) {
      // The guard fails the commit on a torn read: closed on content.
      return [
        AiFinding(
          'torn-read',
          scope.isEmpty ? null : scope,
          detail: 'cannot read the staged paths: ${e.message}',
        ).toRuleFinding(id),
      ];
    }
  }
}

// ------------------------------------------------------------ helpers

/// Python's `sorted` on `str`: by code point, not UTF-16 unit.
List<String> _sorted(Iterable<String> items) =>
    items.toList()..sort(_compareCodePoints);

int _compareCodePoints(String a, String b) {
  final ra = a.runes.toList();
  final rb = b.runes.toList();
  final n = ra.length < rb.length ? ra.length : rb.length;
  for (var i = 0; i < n; i++) {
    if (ra[i] != rb[i]) return ra[i] - rb[i];
  }
  return ra.length - rb.length;
}

/// `os.path.basename` (POSIX).
String _basename(String path) => path.substring(path.lastIndexOf('/') + 1);

/// `os.path.dirname` (POSIX): trailing slashes of the head stripped unless
/// it is all slashes.
String _dirname(String path) {
  final i = path.lastIndexOf('/') + 1;
  var head = path.substring(0, i);
  if (head.isNotEmpty && head != '/' * head.length) {
    head = head.replaceFirst(RegExp(r'/+$'), '');
  }
  return head;
}
