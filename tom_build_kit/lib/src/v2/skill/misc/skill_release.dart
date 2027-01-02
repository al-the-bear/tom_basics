/// `tom_release` (`.claude/skills/tom_release/tom_release.sh`): one workspace
/// folder's public code repositories published as ONE commit in a release
/// repository.
///
/// The workspace folder is found by its name (`root`, or a folder below the
/// root holding an `_ai` entry and a `.tom` or a CLAUDE.md). Its included
/// repositories — repos.yaml's code (and workspace) entries at or below it,
/// cloned here and public on GitHub, never below an `xternal` / `external`
/// folder — must be on their branch, committed and pushed. Their committed
/// trees are exported into the release repository (or the dry-run folder),
/// shallowest first; the excludes of `.tom/release.yaml` are taken out; the
/// tree is checked for fleet-private names and by gitleaks; RELEASE.yaml is
/// written; then committed, tagged `v<n>` and pushed (never forced).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../ai/ai_support.dart';
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart';
import '../skill_fleet.dart';
import 'misc_support.dart';

/// The skill's name in its messages.
const skillReleaseName = 'tom_release';

/// The marker file of a dry-run folder this skill made.
const skillReleaseDryMarker = '.tom_release_dryrun';

/// What one `tom_release` run is given (after its command line).
typedef SkillReleaseRequest = ({
  String workspace,
  String? out,
  bool noPull,
  String allow,
  String? releaseDir,
  String? releaseUrl,
  bool private,
});

/// `tom_pull` before the run; its exit code.
typedef SkillReleasePull = Future<int> Function();

/// A workspace folder: its name and absolute path.
typedef SkillReleaseWorkspace = ({String name, String dir});

/// One included repository: absolute path, path below the workspace (`.`
/// its top), path below the root, branch, url.
typedef SkillReleaseRepo = ({
  String abs,
  String sub,
  String rel,
  String branch,
  String url,
});

/// The folders the workspace scan does not enter (`find -prune`).
const _scanPrune = {
  'ztmp',
  'build',
  '.dart_tool',
  'node_modules',
  '.git',
  '.worktrees',
};

/// `tom_release_workspaces`: `root` and every folder below [root] that
/// holds an `_ai` entry and a `.tom` folder or a CLAUDE.md, sorted.
List<SkillReleaseWorkspace> skillReleaseWorkspaces(String root) {
  final found = <String>{};
  void walk(String dir) {
    final List<FileSystemEntity> items;
    try {
      items = Directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in items) {
      final name = p.basename(e.path);
      if (_scanPrune.contains(name) || e.path == p.join(root, '_ai')) continue;
      if (name == '_ai') {
        final d = p.dirname(e.path);
        if (d != root &&
            (Directory(p.join(d, '.tom')).existsSync() ||
                File(p.join(d, 'CLAUDE.md')).existsSync())) {
          found.add('${p.basename(d)}\t$d');
        }
      }
      if (e is Directory) walk(e.path);
    }
  }

  walk(root);
  final lines = found.toList()..sort();
  return [
    (name: 'root', dir: root),
    for (final l in lines)
      (
        name: l.substring(0, l.indexOf('\t')),
        dir: l.substring(l.indexOf('\t') + 1),
      ),
  ];
}

/// The configuration of `.tom/release.yaml`: its pattern lines
/// (`<glob>\t<rule>`).
typedef SkillReleaseConfig = ({
  bool ownRepository,
  List<String> exclude,
  List<String> allowFleet,
  List<String> allowGitleaks,
});

/// Reads `.tom/release.yaml` as the script's Python does; throws
/// [FormatException] when it does not read.
SkillReleaseConfig skillReleaseConfig(String file) {
  final Object? doc;
  try {
    doc = loadYaml(File(file).readAsStringSync());
  } on YamlException catch (e) {
    throw FormatException(e.message);
  } on FileSystemException catch (e) {
    throw FormatException(e.message);
  }
  final d = doc is YamlMap ? doc : YamlMap();
  final allow = d['allow'] is YamlMap ? d['allow'] as YamlMap : YamlMap();
  List<String> lines(Object? items) => [
    if (items is YamlList)
      for (final it in items)
        if (it is YamlMap)
          '${_py(it['path'], '')}\t${_py(it['rule'], '')}'
        else
          '${_py(it, 'None')}\t',
  ];
  return (
    ownRepository: d['own_repository'] == true,
    exclude: lines(d['exclude']),
    allowFleet: lines(allow['fleet_names']),
    allowGitleaks: lines(allow['gitleaks']),
  );
}

/// A value as the script's Python formats it: [empty] for none or a falsy
/// one, `True` / `False` for booleans.
String _py(Object? v, String empty) => switch (v) {
  null => empty,
  false => empty == 'None' ? 'False' : empty,
  '' => empty == 'None' ? '' : empty,
  true => 'True',
  _ => '$v',
};

/// The patterns of [lines] (their first column, when not empty).
List<String> skillReleasePatterns(List<String> lines) => [
  for (final l in lines)
    if (l.split('\t').first.isNotEmpty) l.split('\t').first,
];

/// Whether [path] matches [pattern]: literally, as a folder (a pattern
/// ending in `/`), or as an `fnmatchcase` glob.
bool skillReleaseMatches(String path, String pattern) =>
    path == pattern ||
    (pattern.endsWith('/') && '$path/'.startsWith(pattern)) ||
    fleetGlobMatches(path, pattern);

/// `_tom_release_match`: the [paths] a pattern of [lines] matches.
List<String> skillReleaseMatch(List<String> lines, List<String> paths) {
  final pats = skillReleasePatterns(lines);
  return [
    for (final path in paths)
      if (pats.any((pat) => skillReleaseMatches(path, pat))) path,
  ];
}

/// The gitleaks findings the release refuses: `<rule> <file>:<line>` each,
/// or `gitleaks wrote no readable report`.
List<String> skillReleaseLeaks(
  String? reportText,
  String treeSlash,
  String allow,
  List<String> allowGitleaks,
) {
  final rules = [
    for (final l in allowGitleaks)
      if (l.split('\t').first.isNotEmpty)
        (
          pat: l.split('\t').first,
          rule: l.contains('\t') ? l.substring(l.indexOf('\t') + 1) : '',
        ),
  ];
  bool allowed(String rel, String ruleId) => rules.any(
    (r) =>
        skillReleaseMatches(rel, r.pat) && (r.rule.isEmpty || r.rule == ruleId),
  );
  Object? found;
  try {
    found = reportText == null
        ? throw const FormatException()
        : jsonDecode(reportText);
  } on FormatException {
    return const ['gitleaks wrote no readable report'];
  }
  final allowRe = allow.isEmpty ? null : RegExp(allow);
  return [
    for (final f in found is List ? found : const [])
      if (f is Map)
        if (!'${f['File'] ?? ''}'.contains('/.git/') &&
            !(allowRe != null && allowRe.hasMatch('${f['Match'] ?? ''}')) &&
            !allowed(
              '${f['File']}'.replaceAll(treeSlash, ''),
              '${f['RuleID'] ?? ''}',
            ))
          '${f['RuleID']} ${'${f['File']}'.replaceAll(treeSlash, '')}:${f['StartLine']}',
  ];
}

/// The run's sorting of the included repositories: shallowest first (`.`
/// depth 0, else its segment count), then by the path below the workspace.
List<SkillReleaseRepo> skillReleaseSorted(List<SkillReleaseRepo> repos) {
  int depth(SkillReleaseRepo r) => r.sub == '.' ? 0 : r.sub.split('/').length;
  return [...repos]..sort((a, b) {
    final d = depth(a).compareTo(depth(b));
    return d != 0 ? d : a.sub.compareTo(b.sub);
  });
}

/// The visibility of [url] from the fixture's file (`url TAB visibility`
/// lines): upper case, `?` when the file does not name it.
String skillReleaseVisibilityFromFile(String file, String url) {
  for (final line in File(file).readAsLinesSync()) {
    final f = line.split('\t');
    if (f.first == url) return (f.length > 1 ? f[1] : '').toUpperCase();
  }
  return '?';
}

/// The exit of a [SkillRelease] step that ends the run.
class _Stop implements Exception {
  const _Stop(this.code);
  final int code;
}

/// One run of `tom_release`.
class SkillRelease {
  SkillRelease({
    required this.request,
    required this.steps,
    required this.log,
    required this.environment,
    required this.workingDirectory,
    this.pull,
    DateTime? now,
  }) : now = now ?? DateTime.now();

  final SkillReleaseRequest request;

  /// The repos.yaml view for this host (the root and its host).
  final SkillRepoSteps steps;
  final SkillLog log;
  final Map<String, String> environment;

  /// The folder the skill was started in (`$PWD`).
  final String workingDirectory;

  /// `tom_pull`; null: it fails (no pull).
  final SkillReleasePull? pull;
  final DateTime now;

  String get root => steps.root;
  String get host => steps.host;
  bool get dry => log.dryRun;

  late final String _ts = miscLocalMinute(now);

  late SkillReleaseWorkspace _ws;
  late String _wsRel;
  String? _conf;
  SkillReleaseConfig _config = (
    ownRepository: false,
    exclude: const [],
    allowFleet: const [],
    allowGitleaks: const [],
  );
  final _inc = <SkillReleaseRepo>[];
  final _left = <String>[];
  final _bad = <String>[];
  late String _tree;
  late String _relDir;
  late String _relUrl;
  late String _version;
  late String _scratch;
  var _excluded = 0;

  /// The run after its preamble: 0 released, clean or nothing changed, 1 a
  /// check refused, 2 a usage error or a missing release repository.
  Future<int> run() async {
    try {
      _findWorkspace();
      _scratch = p.join(
        root,
        'ztmp',
        'tom_release_${request.workspace}_${miscStamp(now)}_$pid',
      );
      Directory(_scratch).createSync(recursive: true);
      try {
        return await _body();
      } finally {
        try {
          Directory(_scratch).deleteSync(recursive: true);
        } on FileSystemException {
          // `rm -rf` of the trap
        }
      }
    } on _Stop catch (s) {
      return s.code;
    }
  }

  Future<int> _body() async {
    _readConfig();
    await _consider();
    await _ready();
    await _releaseRepository();
    await _export();
    _applyExcludes();
    final refused = await _checks();
    _writeReleaseYaml();
    await _difference();
    if (refused.isNotEmpty) return _refuse(refused);
    if (dry) return _dryEnd();
    return _commitTagPush();
  }

  void _findWorkspace() {
    final all = skillReleaseWorkspaces(root);
    final hits = [
      for (final w in all)
        if (w.name == request.workspace) w,
    ];
    if (hits.length != 1) {
      log.error(
        hits.isEmpty
            ? "$skillReleaseName: no workspace folder named '${request.workspace}' under $root. The workspace folders:"
            : "$skillReleaseName: ${hits.length} workspace folders are named '${request.workspace}' - not released. The workspace folders:",
      );
      for (final w in all) {
        log.error('    ${w.name}  (${w.dir})');
      }
      throw const _Stop(2);
    }
    _ws = hits.single;
    _wsRel = _ws.dir == root ? '' : p.relative(_ws.dir, from: root);
  }

  void _readConfig() {
    final conf = p.join(_ws.dir, '.tom', 'release.yaml');
    if (!File(conf).existsSync()) return;
    _conf = conf;
    try {
      _config = skillReleaseConfig(conf);
    } on FormatException {
      log.error('$skillReleaseName: $conf cannot be read');
      throw const _Stop(2);
    }
    int count(List<String> l) => l.where((x) => x.isNotEmpty).length;
    log.info(
      '  configuration: ${p.relative(conf, from: root)} (own repository: '
      '${_config.ownRepository}, ${count(_config.exclude)} exclude(s), '
      '${count(_config.allowFleet)} fleet-name allow(s), '
      '${count(_config.allowGitleaks)} gitleaks allow(s))',
    );
  }

  Future<String> _visibility(String url) async {
    final file = environment['TOM_RELEASE_VISIBILITY'] ?? '';
    if (file.isNotEmpty) return skillReleaseVisibilityFromFile(file, url);
    final slug = url
        .replaceFirst('git@github.com:', '')
        .replaceFirst('https://github.com/', '')
        .replaceFirst(RegExp(r'\.git$'), '');
    try {
      final r = await Process.run(aiWhich('gh', environment) ?? 'gh', [
        'api',
        'repos/$slug',
        '--jq',
        '.visibility',
      ], environment: environment);
      final out = '${r.stdout}'.toUpperCase();
      if (r.exitCode == 0) return out.trim();
      return out.trim().isEmpty ? '?' : '${out.trim()}\n?';
    } on ProcessException {
      return '?';
    }
  }

  Future<void> _consider() async {
    final rootUrl = steps.rootUrl();
    final rootBranch = steps.rootBranch();
    final List<SkillRepoRow> rows;
    try {
      rows = steps.eachRepo();
    } on SkillReposUnreadable {
      log.error('$skillReleaseName: repos.yaml cannot be read');
      throw const _Stop(2);
    }
    await _consider1(root, '.', 'code', rootBranch, rootUrl);
    for (final r in rows) {
      if (r.abs.isEmpty) continue;
      await _consider1(r.abs, r.rel, r.kind, r.branch ?? '-', r.url);
    }
    final sorted = skillReleaseSorted(_inc);
    _inc
      ..clear()
      ..addAll(sorted);
    log.step(
      '$skillReleaseName: workspace ${request.workspace} (${_ws.dir}) on '
      '$host${dry ? ' - dry run' : ''}',
    );
    log.info(
      '  ${_inc.length} repository(ies) go into the release, ${_left.length} '
      'left out',
    );
    if (_inc.isEmpty) {
      log.error(
        '$skillReleaseName: no public code repository at or below '
        '${request.workspace} - nothing to release',
      );
      throw const _Stop(1);
    }
  }

  Future<void> _consider1(
    String abs,
    String rel,
    String kind,
    String branch,
    String url,
  ) async {
    final String sub;
    if (_wsRel.isNotEmpty) {
      if (rel == _wsRel) {
        sub = '.';
      } else if (rel.startsWith('$_wsRel/')) {
        sub = rel.substring(_wsRel.length + 1);
      } else {
        return;
      }
    } else {
      sub = rel;
    }
    final slashed = '/$rel/';
    if (slashed.contains('/xternal/') || slashed.contains('/external/')) {
      _left.add('$rel\tbelow an xternal/external folder');
      return;
    }
    if (kind != 'code' && kind != 'workspace') {
      _left.add('$rel\tkind $kind');
      return;
    }
    if (!miscExists(p.join(abs, '.git'))) {
      _left.add('$rel\tnot cloned on $host');
      return;
    }
    var vis = await _visibility(url);
    if (sub == '.' && _config.ownRepository) vis = 'PUBLIC';
    if (vis != 'PUBLIC') {
      _left.add(
        '$rel\t${vis == '?' ? 'visibility unknown' : 'private'} on GitHub',
      );
      return;
    }
    _inc.add((abs: abs, sub: sub, rel: rel, branch: branch, url: url));
  }

  Future<ProcessResult> _git(String dir, List<String> args) => Process.run(
    'git',
    ['-C', dir, ...args],
    environment: environment,
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );

  Future<String> _out(String dir, List<String> args) async =>
      '${(await _git(dir, args)).stdout}'.trim();

  Future<bool> _ok(String dir, List<String> args) async =>
      (await _git(dir, args)).exitCode == 0;

  Future<void> _ready() async {
    if (!request.noPull) {
      log.step('$skillReleaseName: tom_pull');
      final code = pull == null ? 1 : await pull!();
      if (code != 0) {
        log.error(
          '$skillReleaseName: tom_pull failed - not released (see above)',
        );
        throw const _Stop(1);
      }
    }
    for (final r in _inc) {
      await _readyOne(r);
    }
    if (_bad.isEmpty) return;
    log.error(
      dry
          ? '$skillReleaseName: a real run would refuse - every repository must be committed, pushed and on its branch:'
          : '$skillReleaseName: not released - every repository must be committed, pushed and on its branch:',
    );
    for (final b in _bad) {
      log.error('    $b');
    }
    if (!dry) {
      log.stepDone(
        skillReleaseName,
        1,
        '${_bad.length} repository(ies) not ready',
      );
      throw const _Stop(1);
    }
  }

  Future<void> _readyOne(SkillReleaseRepo r) async {
    final sym = await _git(r.abs, ['symbolic-ref', '-q', '--short', 'HEAD']);
    final cur = sym.exitCode == 0 ? '${sym.stdout}'.trim() : '(detached)';
    if (cur != r.branch) {
      _bad.add('${r.rel}: on $cur, not on its branch ${r.branch}');
      return;
    }
    final status = '${(await _git(r.abs, ['status', '--porcelain'])).stdout}';
    final dirty = status
        .split('\n')
        .take(5)
        .join('\n')
        .replaceFirst(RegExp(r'\n+$'), '');
    if (dirty.isNotEmpty) {
      final joined = dirty.replaceAll('\n', ';');
      _bad.add(
        '${r.rel}: uncommitted changes: '
        '${joined.length > 160 ? joined.substring(0, 160) : joined}',
      );
    }
    if (!await _ok(r.abs, [
      'fetch',
      '-q',
      'origin',
      '+refs/heads/${r.branch}:refs/remotes/origin/${r.branch}',
    ])) {
      _bad.add('${r.rel}: git fetch failed');
      return;
    }
    Future<String> count(String range) async {
      final c = await _git(r.abs, ['rev-list', '--count', range]);
      return c.exitCode == 0 ? '${c.stdout}'.trim() : '?';
    }

    final ahead = await count('origin/${r.branch}..HEAD');
    final behind = await count('HEAD..origin/${r.branch}');
    if (ahead != '0') {
      _bad.add(
        '${r.rel}: $ahead commit(s) not pushed - a release holds only commits on GitHub',
      );
    }
    if (behind != '0') {
      log.warn(
        '  ${r.rel}: $behind commit(s) behind origin/${r.branch} (released as it is here; tom_pull takes them in)',
      );
    }
  }

  Future<void> _releaseRepository() async {
    final parent = p.dirname(root);
    _relDir =
        request.releaseDir ?? p.join(parent, '${request.workspace}_release');
    _relUrl = request.releaseUrl ?? _defaultUrl();
    final last = await _lastVersion();
    _version = 'v${last + 1}';
    if (dry) {
      _dryFolder(parent);
    } else {
      await _releaseClone();
    }
  }

  String _defaultUrl() {
    var owner = steps
        .rootUrl()
        .replaceFirst('git@github.com:', '')
        .replaceFirst('https://github.com/', '');
    final slash = owner.indexOf('/');
    if (slash >= 0) owner = owner.substring(0, slash);
    return 'git@github.com:$owner/${request.workspace}_release.git';
  }

  Future<int> _lastVersion() async {
    final nums = <int>[];
    if (Directory(p.join(_relDir, '.git')).existsSync()) {
      await _git(_relDir, ['fetch', '-q', '--tags', 'origin']);
      for (final t in (await _out(_relDir, [
        'tag',
        '-l',
        'v[0-9]*',
      ])).split('\n')) {
        final m = RegExp(r'^v(\d+)$').firstMatch(t.trim());
        if (m != null) nums.add(int.parse(m[1]!));
      }
    } else if (dry) {
      final r = await Process.run('git', [
        'ls-remote',
        '--tags',
        _relUrl,
        'v*',
      ], environment: environment);
      for (final l in '${r.stdout}'.split('\n')) {
        final m = RegExp(r'refs/tags/v(\d+)$').firstMatch(l.trim());
        if (m != null) nums.add(int.parse(m[1]!));
      }
    }
    nums.sort();
    return nums.isEmpty ? 0 : nums.last;
  }

  void _dryFolder(String parent) {
    _tree =
        request.out ?? p.join(parent, '${request.workspace}_release_dryrun');
    if (miscExists(_tree) &&
        !File(p.join(_tree, skillReleaseDryMarker)).existsSync() &&
        miscNonEmptyDir(_tree)) {
      log.error(
        '$skillReleaseName: $_tree exists and is no dry-run folder of this '
        'skill - not touched; give --out another folder',
      );
      throw const _Stop(2);
    }
    if (miscExists(_tree)) Directory(_tree).deleteSync(recursive: true);
    Directory(_tree).createSync(recursive: true);
    File(p.join(_tree, skillReleaseDryMarker)).writeAsStringSync('');
  }

  Future<void> _releaseClone() async {
    if (!Directory(p.join(_relDir, '.git')).existsSync()) {
      if (miscExists(_relDir)) {
        log.error(
          '$skillReleaseName: $_relDir exists and is no clone - not touched',
        );
        throw const _Stop(2);
      }
      log.info('  cloning the release repository $_relUrl into $_relDir');
      final c = await Process.run('git', [
        'clone',
        '-q',
        _relUrl,
        _relDir,
      ], environment: environment);
      if (c.exitCode != 0) {
        log.error(
          '$skillReleaseName: the release repository $_relUrl cannot be cloned. Create it first, e.g.:',
        );
        log.error(
          '    gh repo create ${_relUrl.replaceFirst('git@github.com:', '')} --public   (then turn GitHub Actions off: no CI on GitHub)',
        );
        throw const _Stop(2);
      }
    }
    if ((await _out(_relDir, ['status', '--porcelain'])).isNotEmpty) {
      log.error(
        '$skillReleaseName: $_relDir has uncommitted changes - not touched',
      );
      throw const _Stop(2);
    }
    if (await _hasHead(_relDir)) {
      final br = await _out(_relDir, ['symbolic-ref', '--short', 'HEAD']);
      if (!await _ok(_relDir, ['pull', '-q', '--ff-only', 'origin', br])) {
        log.error(
          '$skillReleaseName: $_relDir cannot be fast-forwarded to its origin - not touched',
        );
        throw const _Stop(2);
      }
    } else {
      await _git(_relDir, ['symbolic-ref', 'HEAD', 'refs/heads/main']);
    }
    _tree = _relDir;
    for (final e in Directory(_tree).listSync(followLinks: false)) {
      if (p.basename(e.path) == '.git') continue;
      e.deleteSync(recursive: true);
    }
  }

  Future<bool> _hasHead(String repo) =>
      _ok(repo, ['rev-parse', '-q', '--verify', 'HEAD']);

  Future<void> _export() async {
    log.step(
      '$skillReleaseName: exporting ${_inc.length} committed tree(s) into $_tree',
    );
    for (final r in _inc) {
      final dest = r.sub == '.' ? _tree : p.join(_tree, r.sub);
      Directory(dest).createSync(recursive: true);
      if (!await _archive(r.abs, dest)) {
        log.error('$skillReleaseName: git archive of ${r.rel} failed');
        throw const _Stop(1);
      }
      log.info(
        '  ${r.rel} -> ${r.sub}  (${await _out(r.abs, ['rev-parse', '--short', 'HEAD'])})',
      );
    }
  }

  /// `git -C <repo> archive --format=tar HEAD | tar -x -C <dest>`.
  Future<bool> _archive(String repo, String dest) async {
    final git = await Process.start('git', [
      '-C',
      repo,
      'archive',
      '--format=tar',
      'HEAD',
    ], environment: environment);
    final tar = await Process.start('tar', ['-x', '-C', dest]);
    final errs = [
      git.stderr.transform(utf8.decoder).join(),
      tar.stderr.transform(utf8.decoder).join(),
    ];
    final drained = tar.stdout.drain<void>();
    await git.stdout.pipe(tar.stdin);
    final codes = await Future.wait([git.exitCode, tar.exitCode]);
    await drained;
    for (final e in await Future.wait(errs)) {
      if (e.isNotEmpty) log.err.write(e);
    }
    return codes.every((c) => c == 0);
  }

  /// The files of the tree, relative, without `.git/` and the marker.
  List<String> _treeFiles({bool withMarker = false}) {
    final out = <String>[];
    void walk(String dir, String rel) {
      for (final e in Directory(dir).listSync(followLinks: false)) {
        final name = p.basename(e.path);
        final r = rel.isEmpty ? name : '$rel/$name';
        if (rel.isEmpty && name == '.git') continue;
        if (e is Directory) {
          walk(e.path, r);
        } else if (e is File) {
          if (!withMarker && name == skillReleaseDryMarker) continue;
          out.add(r);
        }
      }
    }

    walk(_tree, '');
    return out;
  }

  void _applyExcludes() {
    if (_config.exclude.isEmpty) return;
    final gone = skillReleaseMatch(_config.exclude, _treeFiles());
    for (final g in gone) {
      final f = File(p.join(_tree, g));
      if (f.existsSync()) f.deleteSync();
    }
    _excluded = gone.length;
    if (gone.isNotEmpty) _deleteEmptyDirs(_tree);
    log.info(
      '  $_excluded file(s) left out by the excludes of .tom/release.yaml',
    );
  }

  /// `find <tree> -mindepth 1 -type d -empty ! -path <tree>/.git/* -delete`.
  void _deleteEmptyDirs(String dir) {
    for (final e in Directory(dir).listSync(followLinks: false)) {
      if (e is! Directory) continue;
      if (dir == _tree && p.basename(e.path) == '.git') continue;
      _deleteEmptyDirs(e.path);
      if (Directory(e.path).listSync().isEmpty) e.deleteSync();
    }
  }

  Future<List<String>> _checks() async {
    final String privateRe;
    try {
      privateRe = fleetPrivateRe(fleetLoad(root));
    } on FleetSetupMissing catch (e) {
      log.err.writeln(e.message);
      throw const _Stop(2);
    }
    final refused = <String>[];
    if (!request.private) refused.addAll(await _fleetNames(privateRe));
    final leaks = await _gitleaks();
    if (leaks.isNotEmpty) {
      refused.add('gitleaks findings not covered by --allow:');
      refused.addAll(leaks.map((l) => '    $l'));
    }
    return refused;
  }

  Future<List<String>> _fleetNames(String re) async {
    final r = await Process.run('grep', [
      '-rlIiE',
      '--exclude-dir=.git',
      re,
      '.',
    ], workingDirectory: _tree);
    var hits = [
      for (final l in '${r.stdout}'.split('\n'))
        if (l.isNotEmpty) l.replaceFirst(RegExp(r'^\./'), ''),
    ]..sort();
    if (hits.isNotEmpty && _config.allowFleet.isNotEmpty) {
      final allowed = skillReleaseMatch(_config.allowFleet, hits);
      if (allowed.isNotEmpty) {
        log.info(
          '  fleet names: ${allowed.length} file(s) allowed by .tom/release.yaml',
        );
      }
      hits = [
        for (final h in hits)
          if (!allowed.contains(h)) h,
      ];
    }
    if (hits.isEmpty) return const [];
    return [
      'fleet-private names (host names, VPN addresses, /Users/<name> paths) in ${hits.length} file(s):',
      for (final h in hits) '    $h',
    ];
  }

  Future<List<String>> _gitleaks() async {
    final report = p.join(_scratch, 'gitleaks.json');
    try {
      await Process.run(aiWhich('gitleaks', environment) ?? 'gitleaks', [
        'dir',
        _tree,
        '--report-path',
        report,
        '--no-banner',
        '--exit-code',
        '0',
      ], environment: environment);
    } on ProcessException {
      // `>/dev/null 2>&1`: an unreadable report is the finding
    }
    String? text;
    try {
      text = File(report).readAsStringSync();
    } on FileSystemException {
      text = null;
    }
    return skillReleaseLeaks(
      text,
      '$_tree/',
      request.allow,
      _config.allowGitleaks,
    );
  }

  void _writeReleaseYaml() {
    final b = StringBuffer()
      ..writeln(
        '# The release of workspace ${request.workspace}: the committed tree of every repository below, at its path.',
      )
      ..write(
        'version: $_version\ndate: "$_ts"\nhost: $host\nworkspace: ${request.workspace}\n',
      );
    if (_conf != null) {
      b.writeln(
        'configuration: {file: "${p.relative(_conf!, from: _ws.dir)}", '
        'own_repository: ${_config.ownRepository}, files_excluded: $_excluded}',
      );
    }
    b.writeln('repositories:');
    for (final r in _inc) {
      final head =
          '${Process.runSync('git', ['-C', r.abs, 'rev-parse', 'HEAD'], environment: environment).stdout}'
              .trim();
      b.writeln(
        '  - {path: "${r.sub}", url: "${r.url}", branch: "${r.branch}", commit: $head}',
      );
    }
    b.writeln('left_out:');
    if (_left.isEmpty) b.writeln('  []');
    for (final l in _left) {
      final tab = l.indexOf('\t');
      b.writeln(
        '  - {path: "${l.substring(0, tab)}", why: "${l.substring(tab + 1)}"}',
      );
    }
    File(p.join(_tree, 'RELEASE.yaml')).writeAsStringSync('$b');
  }

  Future<void> _difference() async {
    if (Directory(p.join(_relDir, '.git')).existsSync() &&
        await _hasHead(_relDir)) {
      if (!dry) return;
      final gitDir = '--git-dir=${p.join(_relDir, '.git')}';
      final work = '--work-tree=$_tree';
      final stat = await Process.run(
        'git',
        [
          gitDir,
          work,
          '-c',
          'core.quotepath=off',
          'diff',
          '--stat=120',
          'HEAD',
          '--',
          '.',
          ':!$skillReleaseDryMarker',
          ':!RELEASE.yaml',
        ],
        workingDirectory: workingDirectory,
        environment: environment,
      );
      final statLines = [
        for (final l in '${stat.stdout}'.split('\n'))
          if (l.isNotEmpty) l,
      ];
      final diffstat = statLines.isEmpty ? '' : statLines.last;
      final others = await Process.run(
        'git',
        [gitDir, work, 'ls-files', '--others'],
        workingDirectory: _tree,
        environment: environment,
      );
      final newFiles = [
        for (final l in '${others.stdout}'.split('\n'))
          if (l.isNotEmpty && l != skillReleaseDryMarker && l != 'RELEASE.yaml')
            l,
      ].length;
      final desc = await _out(_relDir, ['describe', '--tags', '--always']);
      log.info(
        '  against the last release ($desc): '
        '${diffstat.isEmpty ? 'no change to tracked files' : diffstat}; '
        '$newFiles new file(s)',
      );
      return;
    }
    log.info(
      '  no earlier release: ${_treeFiles().length} file(s) in this first release',
    );
  }

  int _refuse(List<String> refused) {
    log.error(
      '$skillReleaseName: refused - the checks of the exported tree found:',
    );
    for (final r in refused) {
      log.error('  $r');
    }
    if (!dry) {
      Process.runSync('git', [
        '-C',
        _tree,
        'reset',
        '-q',
        '--hard',
      ], environment: environment);
      Process.runSync('git', [
        '-C',
        _tree,
        'clean',
        '-qfd',
      ], environment: environment);
    }
    log.stepDone(skillReleaseName, 1, 'the checks refused the release');
    return 1;
  }

  int _dryEnd() {
    if (_bad.isNotEmpty) {
      log.error(
        '$skillReleaseName: dry run of $_version built in $_tree, but a real run would refuse (${_bad.length} repository(ies) not ready, above)',
      );
      log.stepDone(
        skillReleaseName,
        1,
        'dry run of $_version in $_tree; not ready for a real run',
      );
      return 1;
    }
    log.step(
      '$skillReleaseName: dry run clean - $_version would be released from $_tree (nothing written to a repository, nothing pushed)',
    );
    log.stepDone(skillReleaseName, 0, 'dry run of $_version in $_tree');
    return 0;
  }

  Future<int> _commitTagPush() async {
    await _git(_tree, ['add', '--all', '--force', '.']);
    if (await _hasHead(_tree) &&
        await _ok(_tree, [
          'diff',
          '--cached',
          '--quiet',
          '--',
          '.',
          ':!RELEASE.yaml',
        ])) {
      await _git(_tree, ['reset', '-q', '--hard']);
      final desc = await _out(_tree, ['describe', '--tags', '--always']);
      log.step(
        '$skillReleaseName: nothing changed since the last release ($desc) - no new release',
      );
      log.stepDone(skillReleaseName, 0, 'nothing to release');
      return 0;
    }
    final msg =
        'release $_version $_ts\n\nWorkspace ${request.workspace}, released on $host: the committed tree of ${_inc.length} repository(ies);\nRELEASE.yaml names each with its commit.';
    if (!await _ok(_tree, ['commit', '-q', '-m', msg])) {
      log.error('$skillReleaseName: the release commit failed');
      return 1;
    }
    if (!await _ok(_tree, [
      'tag',
      '-a',
      _version,
      '-m',
      'release $_version $_ts',
    ])) {
      log.error('$skillReleaseName: tag $_version failed');
      return 1;
    }
    final br = await _out(_tree, ['symbolic-ref', '--short', 'HEAD']);
    final push = await _git(_tree, [
      'push',
      '-q',
      'origin',
      'HEAD:refs/heads/$br',
      'refs/tags/$_version',
    ]);
    log.out.write('${push.stdout}${push.stderr}');
    if (push.exitCode != 0) {
      log.error(
        '$skillReleaseName: the push of $_version was rejected (never forced) - the commit and tag stay in $_tree; pull the release repository and run again',
      );
      return 1;
    }
    final short = await _out(_tree, ['rev-parse', '--short', 'HEAD']);
    log.step('$skillReleaseName: released $_version ($short) to $_relUrl');
    log.stepDone(skillReleaseName, 0, 'released $_version');
    return 0;
  }
}
