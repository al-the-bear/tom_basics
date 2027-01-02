/// The scan of `tom_dirty_work --scan` with the generated files classified
/// (workspace_tooling part Hygiene, rule 2): the walk of `:skill-dirty-scan`
/// (skill_common.dart: the cloned code, fork and upstream entries deepest
/// first, each with its run worktrees, then the root) whose `generated`
/// group follows the model's table of kinds, each generated file named with
/// its kind and writing step, and a file whose kind has a freshness check
/// that the check does not confirm moved to `modified` for a decision of its
/// own (a hand edit is never committed as generated).
///
/// The rows are those of `:skill-dirty-scan --rows` with columns added at
/// the end, so a reader of the old rows (`dirty_work.py`, which takes the
/// first eight fields) reads them unchanged:
///
///     DIRTY \t <root> \t <repo> \t <group> \t <xy> \t <age> \t <path> \t <kind|-> \t <step|-> \t <fresh>
///     GROUP \t <root> \t <repo> \t <group> \t <count> \t <newest> \t <fp> \t <as-generated>
///
/// `<fresh>`: `confirmed`, `unchecked` (the kind has no check), `stale`
/// (the check does not confirm it) or `-` (no generated file);
/// `<as-generated>`: `yes` for a generated group every file of which is
/// confirmed, `no` for another generated group, `-` for the other groups.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart' show BuildArtefacts;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../ws/ws_common.dart';
import '../skill_common.dart';
import 'dirty_kinds.dart';
import 'dirty_usual.dart';

/// How the scan classifies: the kinds' table and the freshness check
/// (tests inject both).
class DwClassifier {
  /// The model's table and the rule `generated.fresh` unless given.
  const DwClassifier({DwKindOf? kindOf, DwFreshnessCheck? freshness})
    : kindOf = kindOf ?? dwDefaultKindOf,
      freshness = freshness ?? dwRuleFreshness;

  final DwKindOf kindOf;
  final DwFreshnessCheck freshness;
}

/// One uncommitted path of the classified scan.
class DwFile {
  /// The porcelain [line], its [xy] and [path], its [age], and for a
  /// generated file its [kind] and [fresh] verdict.
  const DwFile(
    this.line,
    this.xy,
    this.path,
    this.age, {
    this.kind,
    this.fresh = '-',
  });

  /// The porcelain-v1 line (what a commit or a stash needs).
  final String line;
  final String xy;
  final String path;

  /// Seconds since its last change; -1 when it does not exist.
  final int age;
  final DwKind? kind;

  /// `confirmed`, `unchecked`, `stale` or `-`.
  final String fresh;
}

/// One group of one repository.
class DwGroup {
  /// [group] with its [files] (byte-sorted by `<xy>\t<path>`), the
  /// youngest age [newest] and the [fingerprint].
  const DwGroup(this.group, this.files, this.newest, this.fingerprint);
  final String group;
  final List<DwFile> files;
  final int newest;

  /// The first 12 characters of `git hash-object` of the `<xy>\t<path>`
  /// lines: what `--apply-group` checks.
  final String fingerprint;

  /// A generated group every file of which the freshness check confirms:
  /// the decision document offers "commit as generated".
  bool get asGenerated =>
      group == 'generated' && files.every((f) => f.fresh == 'confirmed');
}

/// One repository of the scan.
class DwRepo {
  /// The repository at [abs], shown as [disp], with its [groups]; what the
  /// usual rules left out: the [ignored] never-tracked folders (rule 1) and
  /// the stamp-only [stamps] (rule 3).
  const DwRepo(
    this.abs,
    this.disp,
    this.groups, {
    this.ignored = const {},
    this.stamps = const [],
  });
  final String abs;
  final String disp;
  final List<DwGroup> groups;
  final Map<String, List<String>> ignored;
  final List<String> stamps;
}

/// The classified scan of a host.
class DwScan {
  /// The scan of the root named [label].
  DwScan(this.label, this.repos, this.unknown);

  /// The usual rules, rule 4: `<disp> NUL <group>` -> the running todos the
  /// group is left for.
  final owners = <String, String>{};

  /// The root's folder name.
  final String label;
  final List<DwRepo> repos;
  final List<String> unknown;

  /// Every uncommitted file.
  int get files => repos.fold(
    0,
    (n, r) => n + r.groups.fold(0, (m, g) => m + g.files.length),
  );

  /// Every group.
  int get groups => repos.fold(0, (n, r) => n + r.groups.length);

  /// The rows (see the library comment), closed by `SCANNED`.
  List<String> rows() => [
    for (final r in repos)
      for (final g in r.groups) ...[
        for (final f in g.files)
          [
            'DIRTY',
            label,
            r.disp,
            g.group,
            f.xy,
            '${f.age}',
            f.path,
            f.kind?.id ?? '-',
            f.kind?.step ?? '-',
            f.fresh,
          ].join('\t'),
        [
          'GROUP',
          label,
          r.disp,
          g.group,
          '${g.files.length}',
          '${g.newest}',
          g.fingerprint,
          g.group == 'generated' ? (g.asGenerated ? 'yes' : 'no') : '-',
        ].join('\t'),
        if (owners['${r.disp}\u0000${g.group}'] case final o?)
          ['OWNER', label, r.disp, g.group, o].join('\t'),
      ],
    for (final r in repos) ...[
      for (final e in r.ignored.entries)
        ['IGNORED', label, r.disp, e.key, '${e.value.length}'].join('\t'),
      for (final path in r.stamps) ['STAMP', label, r.disp, path].join('\t'),
    ],
    for (final u in unknown) ['UNKNOWN', label, u].join('\t'),
    'SCANNED\t${repos.length}',
  ];
}

int _compareBytes(String a, String b) {
  final x = utf8.encode(a), y = utf8.encode(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    if (x[i] != y[i]) return x[i] - y[i];
  }
  return x.length - y.length;
}

int _age(String file, int now) {
  if (FileSystemEntity.typeSync(file, followLinks: false) ==
      FileSystemEntityType.notFound) {
    return -1;
  }
  final stat = FileStat.statSync(file);
  if (stat.type == FileSystemEntityType.notFound) return -1;
  final age = now - stat.modified.millisecondsSinceEpoch ~/ 1000;
  return age < 0 ? 0 : age;
}

/// The group of every porcelain line of the repository at [abs]
/// (`tom_dw_group_of`, the generated group by the kinds' table, a checked
/// kind's file the check does not confirm in `modified`), as files with
/// their kind and verdict; [now] (epoch seconds) dates them.
Future<Map<String, List<DwFile>>> dwClassify(
  String root,
  String abs,
  List<String> porcelain,
  DwClassifier classifier, {
  int now = 0,
}) async {
  final out = <String, List<DwFile>>{};
  final checked = <DwFreshnessFile>[];
  final pending = <(String, String, String, DwKind)>[];
  void add(String group, DwFile f) => out.putIfAbsent(group, () => []).add(f);
  for (final line in porcelain) {
    final xy = line.substring(0, 2);
    final path = skillPorcelainPath(line);
    final age = _age(p.join(abs, path), now);
    final kind = skillSecretPattern.hasMatch(path)
        ? null
        : classifier.kindOf(path);
    if (skillSecretPattern.hasMatch(path)) {
      add('secret', DwFile(line, xy, path, age));
    } else if (kind == null) {
      add(xy == '??' ? 'new' : 'modified', DwFile(line, xy, path, age));
    } else if (!kind.hasFreshnessCheck) {
      add(
        'generated',
        DwFile(line, xy, path, age, kind: kind, fresh: 'unchecked'),
      );
    } else {
      checked.add(DwFreshnessFile(path, kind));
      pending.add((line, xy, path, kind));
    }
  }
  if (pending.isEmpty) return out;
  final confirmed = await classifier.freshness(root, abs, checked);
  for (final (line, xy, path, kind) in pending) {
    final ok = confirmed.contains(path);
    add(
      ok ? 'generated' : 'modified',
      DwFile(
        line,
        xy,
        path,
        _age(p.join(abs, path), now),
        kind: kind,
        fresh: ok ? 'confirmed' : 'stale',
      ),
    );
  }
  return out;
}

/// The `<xy>\t<path>` lines of [files], byte-sorted, newline-terminated:
/// what the fingerprint is computed over (`tom_dw_group_lines`).
String dwGroupText(List<DwFile> files) {
  final lines = [for (final f in files) '${f.xy}\t${f.path}']
    ..sort(_compareBytes);
  return '${lines.join('\n')}\n';
}

/// Scans one repository: its groups in the document's order, each with its
/// fingerprint.
Future<DwRepo> dwScanRepo(
  String root,
  String abs,
  String disp,
  DwClassifier classifier, {
  required int now,
  Map<String, String>? env,
  BuildArtefacts usual = BuildArtefacts.builtIn,
}) async {
  final g = WsGit(abs, env);
  final filtered = await skillUsualFilter(
    g,
    await skillContentPorcelain(g),
    usual,
  );
  final content = filtered.kept;
  final byGroup = await dwClassify(root, abs, content, classifier, now: now);
  final groups = <DwGroup>[];
  for (final name in skillDirtyGroups) {
    final files = byGroup[name];
    if (files == null || files.isEmpty) continue;
    files.sort(
      (a, b) => _compareBytes('${a.xy}\t${a.path}', '${b.xy}\t${b.path}'),
    );
    var newest = -1;
    for (final f in files) {
      if (f.age >= 0 && (newest < 0 || f.age < newest)) newest = f.age;
    }
    groups.add(
      DwGroup(
        name,
        files,
        newest,
        await skillFingerprint(g, dwGroupText(files)),
      ),
    );
  }
  return DwRepo(
    abs,
    disp,
    groups,
    ignored: filtered.ignored,
    stamps: filtered.stamps,
  );
}

/// The classified scan of this host (`tom_dw_scan_tree`).
Future<DwScan> dwScanTree(
  RepoSet set, {
  DwClassifier classifier = const DwClassifier(),
  Map<String, String>? env,
  DateTime? now,
  BuildArtefacts usual = BuildArtefacts.builtIn,
  String? tomRoot,
  bool readLeases = true,
}) async {
  final at = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final repos = [
    for (final (abs, disp) in await skillDirtyRepos(set, env: env))
      await dwScanRepo(
        set.root,
        abs,
        disp,
        classifier,
        now: at,
        env: env,
        usual: usual,
      ),
  ];
  final scan = DwScan(p.basename(set.root), repos, skillUnknownRepos(set));
  scan.owners.addAll(
    await skillOwnersOf(
      [
        for (final r in repos)
          (
            abs: r.abs,
            disp: r.disp,
            groups: {
              for (final g in r.groups)
                g.group: [for (final f in g.files) f.path],
            },
          ),
      ],
      await skillLoadClaims(
        tomRoot: tomRoot ?? set.root,
        dirty: [
          for (final r in repos)
            if (r.groups.isNotEmpty) r.abs,
        ],
        env: env,
        readLeases: readLeases,
      ),
      env: env,
    ),
  );
  return scan;
}

/// `tom_dw_resolve_repo <root-label> <disp>`: the repository's folder on
/// this host, or null.
Future<String?> dwResolveRepo(
  RepoSet set,
  String label,
  String disp, {
  Map<String, String>? env,
}) async {
  final own = p.basename(set.root);
  for (final (abs, d) in await skillDirtyRepos(set, env: env)) {
    if (own == label && d == disp) return abs;
  }
  return null;
}
