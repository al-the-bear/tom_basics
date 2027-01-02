/// The dirty work's usual rules (the root's `repo_skills.md` § 2.5; al_the_bear
/// dirtyusual1): what the scans decide without a question.
///
/// 1. **Ignored by rule.** An untracked file in a folder that is never
///    tracked (`neverTracked:` of `.tom/build_artefacts.yaml`: `testlog/`,
///    `build/`, ...) is no uncommitted work: it leaves the groups, and
///    [skillRepairNeverTracked] adds the missing line to the repository's own
///    `.gitignore` and commits it alone.
/// 2. **Locks** - the lock safety net (`:locks --commit-dirty`), which also
///    takes an example's and a fork's tracked lock.
/// 3. **Stamps.** A file whose change is its build stamp alone (`stamps:` of
///    the same file, `.generated-by`) is no change: it leaves the groups.
/// 4. **A running todo's work is left.** [SkillClaims] reads who claims a
///    path: the leases of this host's queue runs and the in-progress todos'
///    `scope.projects` / `resources`; a group every file of which is claimed
///    names its owner.
/// 5. Everything else is the user's, with a proposal (the decision
///    document).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart' show BuildArtefacts;
import 'package:yaml/yaml.dart';

import '../../ws/ws_common.dart';
import '../skill_common.dart';
import '../skill_fleet.dart' show fleetHostname;

// ------------------------------------------------------------ rules 1 and 3

/// What the usual rules take out of a repository's porcelain lines.
class SkillUsualFiltered {
  SkillUsualFiltered(this.kept, this.ignored, this.stamps);

  /// The lines that stay uncommitted work.
  final List<String> kept;

  /// Rule 1: the never-tracked folder (`<segments>/`, repository-relative)
  /// -> its untracked paths.
  final Map<String, List<String>> ignored;

  /// Rule 3: the paths whose change is their stamp alone.
  final List<String> stamps;

  /// The folder names (last segment) [ignored] needs in `.gitignore`.
  Set<String> get ignoredNames => {
    for (final f in ignored.keys) f.substring(0, f.length - 1).split('/').last,
  };
}

/// Applies rules 1 and 3 to the porcelain [lines] of the repository [g].
Future<SkillUsualFiltered> skillUsualFilter(
  WsGit g,
  List<String> lines,
  BuildArtefacts artefacts,
) async {
  final kept = <String>[];
  final ignored = <String, List<String>>{};
  final stamps = <String>[];
  for (final line in lines) {
    final xy = line.substring(0, 2);
    final path = skillPorcelainPath(line);
    if (xy == '??') {
      final folder = artefacts.neverTrackedFolderOf(path);
      if (folder != null) {
        ignored.putIfAbsent(folder, () => []).add(path);
        continue;
      }
    } else if (!xy.contains('D') &&
        !xy.contains('A') &&
        !xy.contains('U') &&
        !xy.contains('R')) {
      final stamp = artefacts.stampOf(path);
      if (stamp != null) {
        final head = await g.run(['show', 'HEAD:$path']);
        final file = File(p.join(g.dir, path));
        if (head.exitCode == 0 &&
            file.existsSync() &&
            stamp.stampOnly('${head.stdout}', file.readAsStringSync())) {
          stamps.add(path);
          continue;
        }
      }
    }
    kept.add(line);
  }
  return SkillUsualFiltered(kept, ignored, stamps);
}

/// Rule 1's repair in the repository [abs] (shown as [disp]): the names of
/// [names] its root `.gitignore` lacks, appended under a comment and
/// committed alone as `gitignore <names> (the usual rules)`. Answers one
/// line: `REPAIRED <disp>\t<sha>\t<names>`, `WOULDREPAIR <disp>\t-\t<names>`
/// (dry run) or `REPAIRHELD <disp>\t<names>\t<why>` (the `.gitignore` has
/// uncommitted changes, an operation is in progress, the commit failed);
/// null when nothing was missing.
Future<String?> skillRepairNeverTracked(
  String abs,
  String disp,
  Set<String> names, {
  bool dryRun = false,
  Map<String, String>? env,
}) async {
  final g = WsGit(abs, env);
  final file = File(p.join(abs, '.gitignore'));
  final existed = file.existsSync();
  final text = existed ? file.readAsStringSync() : '';
  final present = {
    for (final l in const LineSplitter().convert(text)) l.trim(),
  };
  final missing = [
    for (final n in names.toList()..sort())
      if (!present.contains('$n/') &&
          !present.contains(n) &&
          !present.contains('/$n/'))
        n,
  ];
  if (missing.isEmpty) return null;
  final list = missing.map((n) => '$n/').join(' ');
  final status = await g.out(['status', '--porcelain', '--', '.gitignore']);
  if (status.trim().isNotEmpty) {
    return 'REPAIRHELD $disp\t$list\tits .gitignore has uncommitted changes';
  }
  final gitDir = await g.out(['rev-parse', '--absolute-git-dir']);
  for (final op in const [
    'MERGE_HEAD',
    'CHERRY_PICK_HEAD',
    'REVERT_HEAD',
    'rebase-merge',
    'rebase-apply',
  ]) {
    if (gitDir.isNotEmpty &&
        FileSystemEntity.typeSync(p.join(gitDir, op)) !=
            FileSystemEntityType.notFound) {
      return 'REPAIRHELD $disp\t$list\tan operation is in progress';
    }
  }
  if (dryRun) return 'WOULDREPAIR $disp\t-\t$list';
  final sep = text.isEmpty || text.endsWith('\n') ? '' : '\n';
  file.writeAsStringSync(
    '$text$sep\n# never tracked (the usual rules, repo_skills.md § 2.5)\n'
    '${missing.map((n) => '$n/').join('\n')}\n',
  );
  // `commit --only` takes a new file only once git knows it.
  if (!existed) await g.run(['add', '-N', '--', '.gitignore']);
  final commit = await g.run([
    'commit',
    '-q',
    '--only',
    '-m',
    'gitignore $list (the usual rules)',
    '-m',
    'Folders that are never tracked (neverTracked: of '
        '.tom/build_artefacts.yaml); committed by the dirty-work scan.',
    '--',
    '.gitignore',
  ]);
  if (commit.exitCode != 0) {
    // Undo our own lines, so the repository is as we found it.
    if (existed) {
      file.writeAsStringSync(text);
    } else {
      await g.run(['rm', '-q', '--cached', '--', '.gitignore']);
      file.deleteSync();
    }
    return 'REPAIRHELD $disp\t$list\tthe commit failed: '
        '${'${commit.stderr}${commit.stdout}'.trim().split('\n').last}';
  }
  final sha = await g.out(['rev-parse', '--short', 'HEAD']);
  return 'REPAIRED $disp\t$sha\t$list';
}

// ------------------------------------------------------------------ rule 4

/// One claim: [owner] (`<quest>/<todo>`, or `<quest>/<run>` for a lease
/// without a todo) on a repository ([repo], its normalised url) and, when
/// given, a [path] prefix inside it, or on [projects] by name.
class SkillClaim {
  const SkillClaim({
    required this.owner,
    required this.source,
    this.repo,
    this.path,
    this.projects = const [],
  });

  /// `<quest>/<todo>` or `<quest>/<run>`.
  final String owner;

  /// `lease` or `todo`.
  final String source;

  /// `github.com/<owner>/<repository>`, or null for a project claim.
  final String? repo;

  /// A repository-relative prefix (`tom_build_kit/`), or null: all of it.
  final String? path;

  /// Project names (lower case) the claim covers.
  final List<String> projects;
}

/// `github.com/<owner>/<repository>` of a git url or a resource's
/// repository part; null when it names none.
String? skillRepoKey(String url) {
  var u = url.trim();
  if (u.isEmpty) return null;
  u = u.replaceFirst(RegExp(r'^(git|https?|ssh)://'), '');
  u = u.replaceFirst(RegExp(r'^[^@/]+@'), '');
  u = u.replaceFirst(':', '/');
  if (u.endsWith('.git')) u = u.substring(0, u.length - 4);
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  return u.isEmpty ? null : u.toLowerCase();
}

/// A resource in the resource notation
/// (`git://<server>/<owner>/<repository>[@<branch>][#<path>]`) as
/// (repository key, path prefix or null); null for another notation.
(String, String?)? skillResource(String resource) {
  if (!resource.startsWith('git://')) return null;
  var rest = resource.substring(6);
  String? path;
  final hash = rest.indexOf('#');
  if (hash >= 0) {
    path = rest.substring(hash + 1);
    rest = rest.substring(0, hash);
  }
  final at = rest.indexOf('@');
  if (at >= 0) rest = rest.substring(0, at);
  final key = skillRepoKey(rest);
  if (key == null) return null;
  if (path != null) {
    path = path.replaceAll(r'\', '/');
    while (path!.startsWith('/')) {
      path = path.substring(1);
    }
    if (path.isEmpty) {
      path = null;
    } else if (!path.endsWith('/') && !path.contains('.')) {
      path = '$path/';
    }
  }
  return (key, path);
}

/// Who claims what (rule 4): the [claims] read by [SkillClaims.load].
class SkillClaims {
  SkillClaims(this.claims);

  final List<SkillClaim> claims;

  /// No claims.
  static final none = SkillClaims(const []);

  /// The claims of this host: the in-progress todos of the quests under
  /// [aiRoot] (`quests/*/*.todo.yaml`, the live files), and, for each of
  /// [repos] (absolute paths), its lease table's active leases held by
  /// [machine] (default this host's name). A lease table is read with one
  /// fetch of `refs/tom-leases/table` into `refs/tom-leases-local/table`;
  /// [readLeases] false leaves them out (tests).
  static Future<SkillClaims> load({
    required String? aiRoot,
    required Iterable<String> repos,
    String? machine,
    DateTime? now,
    Map<String, String>? env,
    bool readLeases = true,
  }) async {
    final out = <SkillClaim>[];
    if (aiRoot != null) out.addAll(todoClaims(aiRoot));
    if (readLeases) {
      final host = (machine ?? fleetHostname()).toLowerCase();
      final at = now ?? DateTime.now();
      final tables = await Future.wait([
        for (final r in repos) _leaseTable(WsGit(r, env)),
      ]);
      for (final leases in tables) {
        out.addAll(leaseClaims(leases, machine: host, now: at));
      }
    }
    return SkillClaims(out);
  }

  /// The claims of the in-progress todos under [aiRoot].
  static List<SkillClaim> todoClaims(String aiRoot) {
    final out = <SkillClaim>[];
    final quests = Directory(p.join(aiRoot, 'quests'));
    if (!quests.existsSync()) return out;
    for (final q in quests.listSync().whereType<Directory>()) {
      final quest = p.basename(q.path);
      final List<FileSystemEntity> files;
      try {
        files = q.listSync();
      } on FileSystemException {
        continue;
      }
      for (final f in files.whereType<File>()) {
        final name = p.basename(f.path);
        if (!name.endsWith('.todo.yaml') ||
            name.contains('-archived') ||
            name.contains('-deleted') ||
            name.contains('-suggested')) {
          continue;
        }
        Object? doc;
        try {
          doc = loadYaml(f.readAsStringSync());
        } on Object {
          continue;
        }
        final todos = doc is YamlMap ? doc['todos'] : null;
        if (todos is! YamlList) continue;
        for (final t in todos) {
          if (t is! YamlMap || t['status'] != 'in-progress') continue;
          final id = t['id'];
          if (id is! String) continue;
          final owner = '$quest/$id';
          final scope = t['scope'];
          final projects = <String>[
            if (scope is YamlMap) ...[
              if (scope['project'] is String) scope['project'] as String,
              if (scope['projects'] is YamlList)
                for (final x in scope['projects'] as YamlList)
                  if (x is String) x,
            ],
          ];
          if (projects.isNotEmpty) {
            out.add(
              SkillClaim(
                owner: owner,
                source: 'todo',
                projects: [for (final x in projects) x.toLowerCase()],
              ),
            );
          }
          final resources = t['resources'];
          if (resources is YamlList) {
            for (final r in resources) {
              final res = r is String ? skillResource(r) : null;
              if (res == null) continue;
              out.add(
                SkillClaim(
                  owner: owner,
                  source: 'todo',
                  repo: res.$1,
                  path: res.$2,
                ),
              );
            }
          }
        }
      }
    }
    return out;
  }

  /// The claims of a lease table's [leases] (its `leases` list): those
  /// renewed within 30 minutes of [now] and held by [machine].
  static List<SkillClaim> leaseClaims(
    List<Object?> leases, {
    required String machine,
    required DateTime now,
  }) {
    final out = <SkillClaim>[];
    for (final l in leases) {
      if (l is! Map) continue;
      final holder = l['holder'];
      if (holder is! Map) continue;
      final m = '${holder['machine'] ?? ''}'.split('.').first.toLowerCase();
      if (m != machine) continue;
      final renewed = DateTime.tryParse('${l['renewedAt'] ?? ''}');
      if (renewed == null || now.difference(renewed).inMinutes > 30) continue;
      final quest = '${holder['quest'] ?? '?'}';
      final todo = holder['todo'];
      final owner = todo is String && todo.isNotEmpty
          ? '$quest/$todo'
          : '$quest/${holder['run'] ?? '?'}';
      final resources = l['resources'];
      if (resources is! List) continue;
      for (final r in resources) {
        final res = r is String ? skillResource(r) : null;
        if (res == null) continue;
        out.add(
          SkillClaim(owner: owner, source: 'lease', repo: res.$1, path: res.$2),
        );
      }
    }
    return out;
  }

  static Future<List<Object?>> _leaseTable(WsGit g) async {
    const remote = 'refs/tom-leases/table';
    const local = 'refs/tom-leases-local/table';
    final ls = await g.run(['ls-remote', 'origin', remote]);
    if (ls.exitCode != 0 || '${ls.stdout}'.trim().isEmpty) return const [];
    final f = await g.run([
      'fetch',
      '-q',
      '--no-write-fetch-head',
      'origin',
      '+$remote:$local',
    ]);
    if (f.exitCode != 0) return const [];
    final msg = await g.out(['log', '-1', '--format=%B', local]);
    try {
      final table = jsonDecode(msg);
      final leases = table is Map ? table['leases'] : null;
      return leases is List ? leases : const [];
    } on FormatException {
      return const [];
    }
  }

  /// The owners of [path] (repository-relative) in the repository at [abs]
  /// with the normalised url [repoKey] (null: not known): `owner (source)`.
  Set<String> ownersOf(String abs, String? repoKey, String path) {
    final out = <String>{};
    List<String>? names;
    for (final c in claims) {
      if (c.repo != null) {
        if (repoKey == null || c.repo != repoKey) continue;
        final prefix = c.path;
        if (prefix != null &&
            !(prefix.endsWith('/')
                ? path.startsWith(prefix)
                : path == prefix)) {
          continue;
        }
        out.add('${c.owner} (${c.source})');
      } else if (c.projects.isNotEmpty) {
        names ??= _projectNames(abs, path);
        if (names.any(c.projects.contains)) {
          out.add('${c.owner} (${c.source})');
        }
      }
    }
    return out;
  }

  /// The owner label of a group: the owners every one of [paths] has, or
  /// null when one of them has none.
  String? groupOwner(String abs, String? repoKey, Iterable<String> paths) {
    Set<String>? common;
    for (final path in paths) {
      final o = ownersOf(abs, repoKey, path);
      if (o.isEmpty) return null;
      common = common == null ? o : {...common, ...o};
    }
    if (common == null || common.isEmpty) return null;
    return (common.toList()..sort()).join(', ');
  }

  /// The names of the package [path] lies in: the nearest folder of it (up
  /// to the repository) holding a `pubspec.yaml`, `buildkit.yaml` or
  /// `package.json` - its folder name, its pubspec `name:`, its buildkit
  /// `project_id:` - lower case.
  static List<String> _projectNames(String abs, String path) {
    var dir = p.dirname(p.join(abs, path));
    while (true) {
      final names = <String>[];
      final pub = File(p.join(dir, 'pubspec.yaml'));
      final bk = File(p.join(dir, 'buildkit.yaml'));
      final pkg = File(p.join(dir, 'package.json'));
      if (pub.existsSync() || bk.existsSync() || pkg.existsSync()) {
        names.add(p.basename(dir));
        for (final (file, key) in [
          (
            pub,
            RegExp(r'''^name:\s*['"]?([A-Za-z0-9_.-]+)''', multiLine: true),
          ),
          (
            bk,
            RegExp(
              r'''^project_id:\s*['"]?([A-Za-z0-9_.-]+)''',
              multiLine: true,
            ),
          ),
        ]) {
          if (!file.existsSync()) continue;
          final m = key.firstMatch(file.readAsStringSync());
          if (m != null) names.add(m.group(1)!);
        }
        return [for (final n in names) n.toLowerCase()];
      }
      if (p.equals(dir, abs) || p.dirname(dir) == dir) return const [];
      dir = p.dirname(dir);
    }
  }
}

/// One repository's groups as [skillOwnersOf] reads them.
typedef SkillOwnedRepo = ({
  String abs,
  String disp,
  Map<String, List<String>> groups,
});

/// The owners of the groups of [repos] by [claims]: `<disp> NUL <group>` ->
/// the owners' label, for each group every file of which is claimed.
Future<Map<String, String>> skillOwnersOf(
  List<SkillOwnedRepo> repos,
  SkillClaims claims, {
  Map<String, String>? env,
}) async {
  final out = <String, String>{};
  if (claims.claims.isEmpty) return out;
  for (final r in repos) {
    if (r.groups.isEmpty) continue;
    final key = skillRepoKey(await WsGit(r.abs, env).originUrl());
    for (final e in r.groups.entries) {
      final owner = claims.groupOwner(r.abs, key, e.value);
      if (owner != null) out['${r.disp}\u0000${e.key}'] = owner;
    }
  }
  return out;
}

/// The claims for a scan of the Tom root [tomRoot] whose repositories with
/// uncommitted groups are [dirty]: the todos of its `_ai`, the leases of
/// those repositories ([readLeases] false: none). No claims without
/// [dirty].
Future<SkillClaims> skillLoadClaims({
  required String? tomRoot,
  required List<String> dirty,
  Map<String, String>? env,
  bool readLeases = true,
}) async {
  if (dirty.isEmpty) return SkillClaims.none;
  String? ai;
  if (tomRoot != null) {
    final dir = Directory(p.join(tomRoot, '_ai'));
    if (dir.existsSync()) ai = dir.resolveSymbolicLinksSync();
  }
  return SkillClaims.load(
    aiRoot: ai,
    repos: dirty,
    env: env,
    readLeases: readLeases,
  );
}
