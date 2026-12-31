/// Pass 6 of the `_ai` guard, ARTEFACTS (ported from
/// `_ai/schemas/todo_artefacts.py`): a live todo names a file in
/// `scope.files` that is not where it says.
///
/// The incident: a todo said to copy a test into
/// `test/stdlib/collection/`; the port had existed for forty todos at the
/// flat `test/` path under another basename. A check for "every scoped file
/// already exists" would flag 93% of the live todos (a todo scopes the files
/// it will change) and would not have caught it: the signature is "the file
/// is not where the todo says, and something very like it is". So the check
/// is inverted:
///
/// - `artefact-elsewhere`: absent, and a file whose name matches or contains
///   the named one is in the same package; the one worth a person's look.
/// - `artefact-unresolved`: no directory on the path exists below the
///   workspace (a missing workspace prefix); a scope nothing resolves claims
///   nothing while looking like it claims something.
/// - `artefact-absent`: absent, nothing similar; the ordinary case of a todo
///   that will create a file.
///
/// The search root is the package (the nearest `pubspec.yaml`): the nearest
/// existing ancestor misses a file two levels up, the workspace is 283k
/// files. Warning, never error: a todo that will create a file is supposed
/// to name a path that does not exist.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// A todo nobody will act on cannot be waiting on an artefact.
const _closedStatuses = {'completed', 'cancelled'};

/// Terminal corpus files (archived, deleted) and suggestions: their todos
/// keep the status they had when moved, so a status filter misses them.
const terminalFileMarkers = ['-archived.', '-deleted.', 'todos-suggested.'];

/// Copies of other people's code, or build output.
const _skipDirs = {
  '.git',
  '.dart_tool',
  'build',
  'node_modules',
  'ztmp',
  '.venv',
  'testlog',
  '.symlinks',
  '.idea',
  'Pods',
};

/// Candidates named per finding: enough to start a search.
const _maxHints = 3;

/// Below this a stem matches half the tree (`core.dart`).
const _minStem = 7;

const _kindOrder = {
  'artefact-elsewhere': 0,
  'artefact-unresolved': 1,
  'artefact-absent': 2,
};

/// Python's iteration of `x or []`: a list's items, a string's characters, a
/// mapping's keys.
Iterable<Object?> _iter(Object? v) {
  if (v == null || v == false || v == 0 || v == '') return const [];
  if (v is List) return v;
  if (v is String) return v.split('');
  if (v is Map) return v.keys;
  throw StateError('not iterable: $v');
}

/// `(todo id, files)` for every open todo of [data] naming concrete files.
List<(Object?, List<String>)> _live(Object? data) {
  final out = <(Object?, List<String>)>[];
  for (final todo in todosOf(data)) {
    if (_closedStatuses.contains(todo['status'])) continue;
    final scope = todo['scope'];
    if (scope is! Map) continue;
    final files = [
      for (final f in _iter(scope['files']))
        if (f is String && f.trim().isNotEmpty && !f.trim().endsWith('/'))
          f.trim(),
    ];
    if (files.isNotEmpty) out.add((todo['id'], files));
  }
  return out;
}

/// The nearest ancestor of [absolute] holding a `pubspec.yaml`, bounded by
/// [stop] so an unresolvable path cannot adopt a package above the
/// workspace.
String? _packageRoot(String absolute, String stop) {
  var here = p.dirname(absolute);
  while (here.startsWith(stop) && here != p.dirname(here)) {
    if (File(p.join(here, 'pubspec.yaml')).existsSync()) return here;
    here = p.dirname(here);
  }
  return null;
}

/// The deepest existing ancestor directory of [absolute] below [stop]: what
/// separates "not written yet" from "malformed". Stopping before [stop] is
/// load-bearing: the workspace root always exists, and a path with no real
/// segment would otherwise search the whole workspace.
String? _nearestExistingDir(String absolute, String stop) {
  var here = p.dirname(absolute);
  while (here.startsWith(stop) && here != stop && here != p.dirname(here)) {
    if (Directory(here).existsSync()) return here;
    here = p.dirname(here);
  }
  return null;
}

/// Files under [searchRoot] whose name matches or contains [absolute]'s, in
/// `os.walk` order (a folder's files, then its folders, depth first).
List<String> _candidates(String absolute, String searchRoot) {
  final base = p.basename(absolute);
  final stem = base.endsWith('.dart')
      ? base.substring(0, base.length - 5)
      : base;
  final found = <String>[];
  bool walk(String dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return false;
    }
    final subdirs = <String>[];
    for (final e in entries) {
      final name = p.basename(e.path);
      final isDir =
          e is Directory ||
          (e is Link && FileSystemEntity.isDirectorySync(e.path));
      if (isDir) {
        if (e is Directory && !_skipDirs.contains(name)) subdirs.add(e.path);
        continue;
      }
      if (name == base || (stem.length >= _minStem && name.contains(stem))) {
        found.add(e.path);
        if (found.length >= _maxHints) return true;
      }
    }
    for (final d in subdirs) {
      if (walk(d)) return true;
    }
    return false;
  }

  walk(searchRoot);
  return found;
}

/// The workspace root [absolute] was resolved against (a string prefix, as
/// the guard compares).
String _owningRoot(String absolute, List<String> roots) {
  for (final root in roots) {
    if (absolute.startsWith(root)) return root;
  }
  return roots.first;
}

/// `(absolute, exists)` for [path] against the first root that has it, else
/// the first root: a multi-workspace run must not call every path absent.
(String, bool) _resolve(String path, List<String> roots) {
  for (final root in roots) {
    final absolute = p.join(root, path);
    if (FileSystemEntity.typeSync(absolute) != FileSystemEntityType.notFound) {
      return (absolute, true);
    }
  }
  return (roots.isEmpty ? path : p.join(roots.first, path), false);
}

String? _pyStr(Object? v) => v?.toString();

/// Every live `scope.files` path of [corpus] (root-relative todo file →
/// parsed data) that is not on disk, worst kind first. [roots] are the
/// absolute code workspaces (`codeRoots`); none: nothing is judged.
List<AiFinding> checkArtefacts(
  Map<String, Object?> corpus,
  List<String> roots,
) {
  if (roots.isEmpty) return const [];
  final findings = <AiFinding>[];
  for (final path in corpus.keys.toList()..sort()) {
    final base = p.posix.basename(path);
    if (terminalFileMarkers.any(base.contains)) continue;
    for (final (todoId, files) in _live(corpus[path])) {
      final id = _pyStr(todoId);
      for (final named in files) {
        final (absolute, exists) = _resolve(named, roots);
        if (exists) continue;
        final stop = _owningRoot(absolute, roots);
        if (_nearestExistingDir(absolute, stop) == null) {
          findings.add(
            AiFinding(
              'artefact-unresolved',
              path,
              todoId: id,
              field: 'scope.files',
              target: named,
              detail:
                  'no directory on this path exists -- check the workspace '
                  'prefix; a scope nothing can resolve claims nothing while '
                  'looking like it claims something',
            ),
          );
          continue;
        }
        // A workspace file belonging to no package is a good path: search
        // the deepest existing directory instead.
        final package =
            _packageRoot(absolute, stop) ??
            _nearestExistingDir(absolute, stop)!;
        final hints = _candidates(absolute, package);
        if (hints.isNotEmpty) {
          findings.add(
            AiFinding(
              'artefact-elsewhere',
              path,
              todoId: id,
              field: 'scope.files',
              target: named,
              detail:
                  'absent, but the package holds: '
                  '${hints.map((h) => p.relative(h, from: package)).join(', ')}',
            ),
          );
        } else {
          findings.add(
            AiFinding(
              'artefact-absent',
              path,
              todoId: id,
              field: 'scope.files',
              target: named,
              detail: 'absent, and nothing like it in ${p.basename(package)}',
            ),
          );
        }
      }
    }
  }
  final indexed = findings.indexed.toList()
    ..sort((a, b) {
      final x = a.$2, y = b.$2;
      var c = _kindOrder[x.kind]!.compareTo(_kindOrder[y.kind]!);
      if (c == 0) c = (x.todoId ?? '').compareTo(y.todoId ?? '');
      if (c == 0) c = (x.target ?? '').compareTo(y.target ?? '');
      return c == 0 ? a.$1.compareTo(b.$1) : c;
    });
  return [for (final (_, f) in indexed) f];
}

String? _git(String root, List<String> args) {
  try {
    final r = Process.runSync('git', ['-C', root, ...args]);
    if (r.exitCode != 0) return null;
    return '${r.stdout}'.trim();
  } on ProcessException {
    return null;
  }
}

String _real(String path) {
  try {
    return Directory(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return p.normalize(path);
  }
}

/// `<short HEAD> of <commit date>` for [root] when it is its own checkout;
/// null otherwise. Asked from a folder inside a repository git answers with
/// the enclosing repository's HEAD, a revision of something else.
String? _revision(String root) {
  final top = _git(root, ['rev-parse', '--show-toplevel']);
  if (top == null || top.isEmpty || _real(top) != _real(root)) return null;
  return _git(root, ['log', '-1', '--format=%h of %cs']);
}

/// One line per root: what the paths were resolved against and at which
/// revision. The pass cannot tell a deleted path from one this machine has
/// not fetched; the same corpus gave 11 absent paths on one host and 55 on
/// two whose trees were behind, so it states its ground. [roots] absolute.
List<String> artefactsGround(List<String> roots) {
  if (roots.isEmpty) {
    return const [
      'resolved against nothing: no code workspace was found, so no path was '
          'checked',
    ];
  }
  return [
    for (final root in [...roots]..sort())
      if (_revision(root) case final revision?)
        'resolved against $root at $revision'
      else
        'resolved against $root, which is not a git checkout of its own',
  ];
}

/// `ai.artefacts`.
class AiArtefactsRule extends CheckRule {
  const AiArtefactsRule();

  @override
  String get id => 'ai.artefacts';

  @override
  int get version => 1;

  @override
  String get title =>
      'A live todo\'s scope.files names files that are where it says';

  @override
  String get rationale =>
      'a todo pointed at a path renamed out from under it sits in-progress '
      'over work already done (_ai/schemas/todo_artefacts.py, pass 6; '
      'advisory)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// It resolves paths against the code workspaces of the Tom root.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final tomRoot = context.snapshot.tomRoot;
    final roots = [
      for (final r in codeRootsOnDisk(tomRoot))
        r.isEmpty ? tomRoot : p.joinAll([tomRoot, ...r.split('/')]),
    ];
    return [
      for (final f in checkArtefacts(corpusOnDisk(tomRoot).data, roots))
        f.toRuleFinding(id),
    ];
  }
}
