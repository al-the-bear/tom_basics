/// `buildkit :licenses`: the licence overview of every repository and
/// package of the tree, generated from the files.
///
/// **Measured,** per repository of the tree (the root and every cloned
/// `code`, `fork` and `workspace` entry of the `repos.yaml` files, each
/// walked with its own `git ls-files`, so a file counts once):
///
/// - the licence files (`LICENSE*`, `LICENCE*`, `COPYING*`), classified by
///   their text ([classifyLicense]);
/// - the packages: every tracked `pubspec.yaml` / `package.json` outside
///   test, example and fixture folders. A package's licence is the nearest
///   licence file in its folder or above it, up to its repository's root;
/// - `package.json`'s `license` field, compared with the file;
/// - the repository's GitHub visibility (`gh api`), unless `--offline`.
///
/// **Findings** (the rules are the user's):
///
/// - `GPL`: a GPL / LGPL / AGPL licence anywhere, vendored code included;
/// - `MISSING`: a package in a public repository with no licence file in its
///   folder or above; a public repository with no package and no licence;
/// - `MISMATCH`: a manifest `license` field naming another licence than the
///   file;
/// - `UNKNOWN`: a licence text that is none of the known licences;
/// - `NOT_MEASURED`: a package without a licence in a repository whose
///   visibility could not be read.
///
/// Forks and vendored code (a repository GitHub marks as a fork, or anything
/// below `xternal/`, `vendor/`, `vendored/`, `third_party/`) are checked for
/// copyleft only. Packages without a licence in a private repository are
/// listed, not findings.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String licensesCommandName = 'licenses';

/// A floor, not a count: the tree holds well over a hundred packages; fewer
/// means the walk did not reach them, which is no clean result.
const licensesMinimumPackages = 50;

final _licenseFile = RegExp(
  r'^(LICEN[CS]E|COPYING)(-[A-Za-z0-9.]+)?(\.(md|txt|rst|markdown))?$',
  caseSensitive: false,
);

// A file that only points elsewhere names no licence.
final _pointer = RegExp(r'see (each|the) (folder|package|sub)');

final _notShipped = RegExp(
  r'(^|/)(test|tests|example|examples|fixtures|testdata|test_fixtures'
  r'|node_modules|\.dart_tool|build|ztmp|zom_[^/]*)(/|$)',
);

final _foreign = RegExp(
  r'(^|/)(xternal|vendor|vendored|third_party|third-party)(/|$)',
);

const _copyleft = {'GPL', 'LGPL', 'AGPL'};

/// One repository.
class LicenseRepo {
  const LicenseRepo({
    required this.path,
    this.slug,
    required this.visibility,
    this.rootLicense,
    this.fork = false,
  });

  /// Relative to the root; `''` is the root itself.
  final String path;

  /// GitHub `owner/name`; null when not on GitHub.
  final String? slug;

  /// `public`, `private` or `unknown`.
  final String visibility;

  /// The licence file at its root.
  final String? rootLicense;

  /// GitHub marks it a fork of another repository.
  final bool fork;
}

/// One licence file.
class LicenseFile {
  const LicenseFile(this.repo, this.path, this.kind);
  final String repo;

  /// Relative to its repository.
  final String path;
  final String kind;
}

/// One package.
class LicensePackage {
  const LicensePackage({
    required this.repo,
    required this.dir,
    required this.name,
    required this.manifest,
    this.spdxField,
    this.licensePath,
    this.licenseKind,
  });

  final String repo;

  /// Relative to its repository.
  final String dir;
  final String name;

  /// `pubspec.yaml` or `package.json`.
  final String manifest;
  final String? spdxField;
  final String? licensePath;
  final String? licenseKind;
}

/// One finding.
class LicenseFinding {
  const LicenseFinding(this.kind, this.where, this.text);
  final String kind;
  final String where;
  final String text;
}

/// Whether [name] is a licence file's name (not `license_check.dart`).
bool isLicenseFile(String name) => _licenseFile.hasMatch(name);

/// The licence a licence file's text names; `pointer` for a file naming
/// none, `unknown` for a text it does not know.
String classifyLicense(String text) {
  final t = text.toLowerCase().split(RegExp(r'\s+')).join(' ').trim();
  if (_pointer.hasMatch(t) && t.length < 400) return 'pointer';
  // Before the GNU names: the MPL 2.0 text names the GNU licences in its
  // "Secondary License" definition.
  if (t.startsWith('mozilla public license')) return 'MPL-2.0';
  if (t.contains('gnu affero general public')) return 'AGPL';
  if (t.contains('gnu lesser general public') ||
      t.contains('gnu library general public')) {
    return 'LGPL';
  }
  if (t.contains('gnu general public license')) return 'GPL';
  if (t.contains('mozilla public license')) return 'MPL-2.0';
  if (t.contains('apache license')) return 'Apache-2.0';
  if (t.contains('permission is hereby granted, free of charge')) return 'MIT';
  if (t.contains('redistribution and use in source and binary forms')) {
    // Before "All rights reserved": a BSD text carries it in its copyright.
    if (t.contains('neither the name') || t.contains('endorse or promote')) {
      return 'BSD-3-Clause';
    }
    return 'BSD-2-Clause';
  }
  if (t.contains('permission to use, copy, modify, and/or distribute') ||
      t.contains('isc license')) {
    return 'ISC';
  }
  if (t.contains('this is free and unencumbered software')) return 'Unlicense';
  if (t.contains('all rights reserved')) return 'Proprietary';
  return 'unknown';
}

/// The licence a manifest's SPDX `license` field names; null for `SEE
/// LICENSE IN LICENSE` (it names the file).
String? classifySpdx(String field) {
  final f = field.trim().toUpperCase();
  if (f.startsWith('AGPL')) return 'AGPL';
  if (f.startsWith('LGPL')) return 'LGPL';
  if (f.startsWith('GPL')) return 'GPL';
  if (f == 'UNLICENSED') return 'Proprietary';
  if (f == 'SEE LICENSE IN LICENSE') return null;
  const known = {
    'MIT': 'MIT',
    'BSD-3-CLAUSE': 'BSD-3-Clause',
    'BSD-2-CLAUSE': 'BSD-2-Clause',
    'APACHE-2.0': 'Apache-2.0',
    'MPL-2.0': 'MPL-2.0',
    'ISC': 'ISC',
    'UNLICENSE': 'Unlicense',
  };
  return known[f] ?? 'unknown';
}

/// Whether [kind] is a copyleft licence.
bool isCopyleft(String? kind) => _copyleft.contains(kind);

/// Whether the tracked [path] is a shipped package's manifest.
bool isPackageManifest(String path) {
  final base = p.posix.basename(path);
  if (base != 'pubspec.yaml' && base != 'package.json') return false;
  final dir = p.posix.dirname(path);
  return !_notShipped.hasMatch(dir == '.' ? '' : dir);
}

/// The licence file covering [pkgDir]: its own, else the nearest folder
/// above ([filesByDir]: folder, `''` the repository root, to file).
String? nearestLicense(String pkgDir, Map<String, String> filesByDir) {
  var d = pkgDir;
  while (true) {
    final hit = filesByDir[d];
    if (hit != null) return hit;
    if (d.isEmpty) return null;
    final up = p.posix.dirname(d);
    d = up == '.' ? '' : up;
  }
}

String _join(String a, String b) => [a, b].where((x) => x.isNotEmpty).join('/');

bool _isForeign(LicenseRepo? repo, String path) =>
    (repo?.fork ?? false) || _foreign.hasMatch(path);

/// GPL anywhere; MISSING / MISMATCH / UNKNOWN only for our own code.
List<LicenseFinding> licenseFindings(
  List<LicenseRepo> repos,
  List<LicensePackage> packages,
  List<LicenseFile> files,
) {
  final out = <LicenseFinding>[];
  final byRepo = {for (final r in repos) r.path: r};
  final gplFiles = <String>{};
  for (final f in files) {
    if (isCopyleft(f.kind)) {
      gplFiles.add('${f.repo}\u0000${f.path}');
      out.add(
        LicenseFinding('GPL', _join(f.repo, f.path), '${f.kind} licence file'),
      );
    }
  }
  final withPackages = <String>{};
  for (final pkg in packages) {
    withPackages.add(pkg.repo);
    final where = _join(pkg.repo, pkg.dir).isEmpty
        ? '.'
        : _join(pkg.repo, pkg.dir);
    final vis = byRepo[pkg.repo]?.visibility ?? 'unknown';
    if (isCopyleft(pkg.licenseKind) &&
        !gplFiles.contains('${pkg.repo}\u0000${pkg.licensePath}')) {
      out.add(
        LicenseFinding(
          'GPL',
          where,
          'package ${pkg.name} is ${pkg.licenseKind} (${pkg.licensePath})',
        ),
      );
    }
    final fieldKind = pkg.spdxField == null
        ? null
        : classifySpdx(pkg.spdxField!);
    if (isCopyleft(fieldKind)) {
      out.add(
        LicenseFinding(
          'GPL',
          where,
          "${pkg.manifest} license field '${pkg.spdxField}'",
        ),
      );
    }
    if (_isForeign(byRepo[pkg.repo], _join(pkg.repo, pkg.dir))) continue;
    if (pkg.licenseKind == null) {
      if (vis == 'public') {
        out.add(
          LicenseFinding(
            'MISSING',
            where,
            'package ${pkg.name} in a public repository has no licence file',
          ),
        );
      } else if (vis == 'unknown') {
        out.add(
          LicenseFinding(
            'NOT_MEASURED',
            where,
            'package ${pkg.name} has no licence file and its repository\'s '
                'visibility is unknown',
          ),
        );
      }
      continue;
    }
    if (pkg.licenseKind == 'unknown') {
      out.add(
        LicenseFinding(
          'UNKNOWN',
          where,
          'licence text of ${pkg.licensePath} not recognised',
        ),
      );
    }
    if (fieldKind != null &&
        fieldKind != pkg.licenseKind &&
        pkg.licenseKind != 'unknown') {
      out.add(
        LicenseFinding(
          'MISMATCH',
          where,
          "${pkg.manifest} says '${pkg.spdxField}', ${pkg.licensePath} is "
              '${pkg.licenseKind}',
        ),
      );
    }
  }
  for (final r in repos) {
    if (withPackages.contains(r.path) ||
        r.rootLicense != null ||
        _isForeign(r, r.path)) {
      continue;
    }
    final where = r.path.isEmpty ? '.' : r.path;
    if (r.visibility == 'public') {
      out.add(
        LicenseFinding('MISSING', where, 'public repository without a licence'),
      );
    } else if (r.visibility == 'unknown') {
      out.add(
        LicenseFinding(
          'NOT_MEASURED',
          where,
          'repository without a licence, visibility unknown',
        ),
      );
    }
  }
  out.sort((a, b) {
    final c = a.kind.compareTo(b.kind);
    return c != 0 ? c : a.where.compareTo(b.where);
  });
  return out;
}

/// The overview as Markdown (`--write`), dated [date].
String renderLicenses(
  List<LicenseRepo> repos,
  List<LicensePackage> packages,
  List<LicenseFile> files,
  List<LicenseFinding> found,
  String date,
) {
  final vis = {for (final r in repos) r.path: r.visibility};
  final lines = <String>[
    '# Licences of the tree',
    '',
    'Generated on $date by `buildkit :licenses --write`; **do not edit by '
        'hand**, run it again. The rules: **no GPL, LGPL or AGPL licence '
        'anywhere in our repositories**, and in a **public** repository '
        'every package is covered by a licence file in its folder or a '
        'folder above it (`buildkit :licenses --help`).',
    '',
    '## Findings',
    '',
  ];
  if (found.isEmpty) {
    lines.add('None.');
  } else {
    lines.addAll(['| Kind | Where | What |', '| --- | --- | --- |']);
    for (final f in found) {
      lines.add('| ${f.kind} | `${f.where}` | ${f.text} |');
    }
  }
  final counts = <String, int>{};
  for (final pkg in packages) {
    final k = pkg.licenseKind ?? 'none';
    counts[k] = (counts[k] ?? 0) + 1;
  }
  final kinds = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  lines.addAll([
    '',
    '## Summary',
    '',
    '${repos.length} repositories, ${packages.length} packages, '
        '${files.length} licence files.',
    '',
    '| Licence | Packages |',
    '| --- | --- |',
    for (final k in kinds) '| $k | ${counts[k]} |',
    '',
    '## Repositories',
    '',
    '| Repository | GitHub | Visibility | Licence at its root |',
    '| --- | --- | --- | --- |',
  ]);
  final kindOf = {for (final f in files) '${f.repo}\u0000${f.path}': f.kind};
  for (final r in [...repos]..sort((a, b) => a.path.compareTo(b.path))) {
    final rootLic = r.rootLicense == null
        ? '—'
        : '${kindOf['${r.path}\u0000${r.rootLicense}']} (`${r.rootLicense}`)';
    final slug = r.fork ? '${r.slug} (fork)' : (r.slug ?? '—');
    lines.add(
      '| `${r.path.isEmpty ? '.' : r.path}` | $slug | ${r.visibility} | '
      '$rootLic |',
    );
  }
  lines.addAll(['', '## Packages by licence', '']);
  for (final kind in kinds) {
    lines.addAll([
      '### $kind',
      '',
      '| Package | Path | Licence file | Repository visibility |',
      '| --- | --- | --- | --- |',
    ]);
    final inKind =
        packages.where((pkg) => (pkg.licenseKind ?? 'none') == kind).toList()
          ..sort(
            (a, b) => _join(a.repo, a.dir).compareTo(_join(b.repo, b.dir)),
          );
    for (final pkg in inKind) {
      final lf = pkg.licensePath == null
          ? '—'
          : '`${_join(pkg.repo, pkg.licensePath!)}`';
      final path = _join(pkg.repo, pkg.dir).isEmpty
          ? '.'
          : _join(pkg.repo, pkg.dir);
      lines.add(
        '| `${pkg.name}` | `$path` | $lf | ${vis[pkg.repo] ?? 'unknown'} |',
      );
    }
    lines.add('');
  }
  return '${lines.join('\n').trimRight()}\n';
}

/// The walk's answer.
class LicenseWalk {
  const LicenseWalk(this.repos, this.packages, this.files);
  final List<LicenseRepo> repos;
  final List<LicensePackage> packages;
  final List<LicenseFile> files;
}

/// Asks GitHub for a repository's `(visibility, fork)` (tests hand a stub).
typedef GithubInfo = Future<(String, bool)> Function(String? slug);

/// The GitHub `owner/name` of an origin URL; null for another host.
String? githubSlug(String? url) {
  if (url == null) return null;
  final m = RegExp(
    r'^(?:git@github\.com:|https://github\.com/|ssh://git@github\.com/)'
    r'([^/]+/[^/]+?)(?:\.git)?/?$',
  ).firstMatch(url.trim());
  return m?.group(1);
}

/// Where `gh` is looked for after the PATH: the usual install folders, which
/// a non-login shell's PATH may not hold.
const ghCandidates = [
  '/opt/homebrew/bin/gh',
  '/usr/local/bin/gh',
  '/usr/bin/gh',
];

/// The `gh` binary: from the PATH, else the first of [ghCandidates] that
/// exists; null when there is none.
String? ghBinary(Map<String, String> environment) {
  final sep = Platform.isWindows ? ';' : ':';
  final names = Platform.isWindows ? ['gh.exe', 'gh'] : ['gh'];
  for (final dir in (environment['PATH'] ?? '').split(sep)) {
    if (dir.isEmpty) continue;
    for (final n in names) {
      if (File(p.join(dir, n)).existsSync()) return p.join(dir, n);
    }
  }
  for (final c in ghCandidates) {
    if (File(c).existsSync()) return c;
  }
  return null;
}

/// `(visibility, fork)` from `gh api`; `('unknown', false)` without `gh`, a
/// slug or an answer.
Future<(String, bool)> ghRepositoryInfo(String? slug) async {
  final gh = ghBinary(Platform.environment);
  if (slug == null || gh == null) return ('unknown', false);
  try {
    final r = await Process.run(gh, [
      'api',
      'repos/$slug',
      '--jq',
      r'"\(.private) \(.fork)"',
    ], runInShell: Platform.isWindows).timeout(const Duration(seconds: 30));
    if (r.exitCode != 0) return ('unknown', false);
    final parts = '${r.stdout}'.trim().split(' ');
    final vis = switch (parts.first) {
      'true' => 'private',
      'false' => 'public',
      _ => 'unknown',
    };
    return (vis, parts.length > 1 && parts[1] == 'true');
  } on Object {
    return ('unknown', false);
  }
}

/// The repositories the walk reads: the root, then each cloned `code`,
/// `fork` or `workspace` entry, sorted by path.
List<Repository> licenseRepositories(WorkspaceModel model) {
  final found = <Repository>[];
  Repository? root;
  for (final r in model.repositories) {
    if (r.isRoot) {
      root = r;
      continue;
    }
    if (!r.onDisk ||
        !Directory(p.join(r.absolutePath, '.git')).existsSync() &&
            !File(p.join(r.absolutePath, '.git')).existsSync()) {
      continue;
    }
    if (const {
      RepoKind.code,
      RepoKind.fork,
      RepoKind.workspace,
    }.contains(r.kind)) {
      found.add(r);
    }
  }
  found.sort((a, b) => a.path.compareTo(b.path));
  return [?root, ...found];
}

/// Reads the tree: the licence files and packages of every repository of
/// [repos], each repository's visibility from [github].
Future<LicenseWalk> walkLicenses(
  List<Repository> repos, {
  required GithubInfo github,
}) async {
  final outRepos = <LicenseRepo>[];
  final packages = <LicensePackage>[];
  final files = <LicenseFile>[];
  for (final repo in repos) {
    final ls = Process.runSync('git', [
      'ls-files',
      '-z',
    ], workingDirectory: repo.absolutePath);
    if (ls.exitCode != 0) continue;
    final tracked = '${ls.stdout}'.split('\u0000').where((t) => t.isNotEmpty);
    final byDir = <String, String>{};
    final kinds = <String, String>{};
    // In a folder, a LICENSE / LICENCE file before COPYING and the others.
    final licenseFiles =
        tracked.where((t) => isLicenseFile(p.posix.basename(t))).toList()
          ..sort((a, b) {
            String dir(String x) {
              final d = p.posix.dirname(x);
              return d == '.' ? '' : d;
            }

            final c = dir(a).compareTo(dir(b));
            if (c != 0) return c;
            final la = p.posix.basename(a).toUpperCase().startsWith('LICEN');
            final lb = p.posix.basename(b).toUpperCase().startsWith('LICEN');
            if (la != lb) return la ? -1 : 1;
            return a.compareTo(b);
          });
    for (final t in licenseFiles) {
      String text;
      try {
        final raw = File(p.join(repo.absolutePath, t)).readAsBytesSync();
        text = utf8.decode(
          raw.length > 20000 ? raw.sublist(0, 20000) : raw,
          allowMalformed: true,
        );
      } on FileSystemException {
        continue;
      }
      final kind = classifyLicense(text);
      files.add(LicenseFile(repo.path, t, kind));
      kinds[t] = kind;
      if (kind != 'pointer') {
        final d = p.posix.dirname(t);
        byDir.putIfAbsent(d == '.' ? '' : d, () => t);
      }
    }
    for (final t in tracked) {
      if (!isPackageManifest(t)) continue;
      final d = p.posix.dirname(t) == '.' ? '' : p.posix.dirname(t);
      final (name, field) = _readManifest(p.join(repo.absolutePath, t));
      final lp = nearestLicense(d, byDir);
      packages.add(
        LicensePackage(
          repo: repo.path,
          dir: d,
          name: name ?? p.basename(p.join(repo.absolutePath, d)),
          manifest: p.posix.basename(t),
          spdxField: field,
          licensePath: lp,
          licenseKind: lp == null ? null : kinds[lp],
        ),
      );
    }
    final slug = githubSlug(_originUrl(repo.absolutePath) ?? repo.url);
    final (vis, fork) = await github(slug);
    outRepos.add(
      LicenseRepo(
        path: repo.path,
        slug: slug,
        visibility: vis,
        rootLicense: byDir[''],
        fork: fork,
      ),
    );
  }
  return LicenseWalk(outRepos, packages, files);
}

String? _originUrl(String repo) {
  final r = Process.runSync('git', [
    'remote',
    'get-url',
    'origin',
  ], workingDirectory: repo);
  return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
}

(String?, String?) _readManifest(String path) {
  String text;
  try {
    text = File(path).readAsStringSync();
  } on FileSystemException {
    return (null, null);
  } on FormatException {
    return (null, null);
  }
  if (path.endsWith('package.json')) {
    try {
      final data = jsonDecode(text);
      if (data is! Map) return (null, null);
      final name = data['name'];
      final license = data['license'];
      return (
        name is String && name.isNotEmpty ? name : null,
        license is String ? license : null,
      );
    } on FormatException {
      return (null, null);
    }
  }
  final m = RegExp(r'^name:\s*(\S+)', multiLine: true).firstMatch(text);
  return (m?.group(1), null);
}

/// Runs `:licenses`. Exit 2 when not measured (a NOT_MEASURED finding, or
/// fewer than [licensesMinimumPackages] packages read); 1 with `--strict`
/// and a finding; else 0.
class LicensesExecutor extends CommandExecutor {
  LicensesExecutor({this.out, this.github, this.today});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// Where visibilities come from (tests); default `gh api`.
  final GithubInfo? github;

  /// The date written into `--write` (tests).
  final DateTime? today;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':licenses reads every repository of the tree',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final o = args.optionsFor(licensesCommandName);
    final offline = o['offline'] == true;
    final strict = o['strict'] == true;
    final quiet = o['quiet'] == true;
    final write = o['write'];
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final model = await WorkspaceModel.discover(
      start,
      projectRoot: start,
      log: (_) {},
    );
    final GithubInfo ask = offline
        ? (_) async => ('unknown', false)
        : (github ?? ghRepositoryInfo);
    final walk = await walkLicenses(licenseRepositories(model), github: ask);
    final found = licenseFindings(walk.repos, walk.packages, walk.files);
    for (final f in found) {
      sink.writeln('${f.kind.padRight(12)} ${f.where}: ${f.text}');
    }
    if (!quiet) {
      sink.writeln(
        '${walk.repos.length} repositories, ${walk.packages.length} packages, '
        '${walk.files.length} licence files; ${found.length} finding(s)',
      );
    }
    if (write is String && write.isNotEmpty) {
      final file = File(p.normalize(p.absolute(write)));
      final d = today ?? DateTime.now();
      final date =
          '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          renderLicenses(walk.repos, walk.packages, walk.files, found, date),
        );
      if (!quiet) sink.writeln('wrote ${file.path}');
    }
    if (walk.packages.length < licensesMinimumPackages) {
      sink.writeln(
        'NOT MEASURED: ${walk.packages.length} packages read, fewer than '
        '$licensesMinimumPackages',
      );
      return const ToolResult.failure(':licenses: not measured', exitCode: 2);
    }
    if (found.any((f) => f.kind == 'NOT_MEASURED')) {
      sink.writeln('NOT MEASURED: some repositories\' visibility is unknown');
      return const ToolResult.failure(':licenses: not measured', exitCode: 2);
    }
    if (strict && found.isNotEmpty) {
      return ToolResult.failure(
        ':licenses: ${found.length} finding(s)',
        exitCode: 1,
      );
    }
    return const ToolResult.success();
  }
}
