/// The fork rules (workspace_tooling DP-part-rules-3): the fork registry is the
/// `kind: fork` entries of a workspace's `repos.yaml` (read by the model:
/// tom_build_base's [RepoEntry], [RuleScope.entries]), each with its
/// `upstream:` (the project it forks), `license:`, `package:` (the Dart
/// package it publishes, when that is not its folder's name) and `consumers:`
/// — the pubspecs that take it, relative to the workspace folder:
///
/// - `<pubspec>@<ref>`: a git dependency on the fork at that ref;
/// - `<pubspec>`: a dependency on its package, by version or by path.
///
/// `forks.pins` (workspace) holds the entries and the pubspecs to each other,
/// both ways; `forks.names` (workspace) asks GitHub that every fork's recorded
/// name is the repository's own (a rename leaves only a redirect behind).
/// Ported from the agent container's `_bin/check_fork_pins.py` and
/// `check_fork_names.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart' show RepoEntry, RepoKind;
import 'package:yaml/yaml.dart';

import '../rule.dart';

/// One fork entry of a workspace's `repos.yaml`, its path relative to the
/// workspace folder (the model's [RepoEntry] rebased).
class ForkEntry {
  ForkEntry({
    required this.path,
    required this.url,
    this.branch,
    this.package,
    this.upstream,
    this.license,
    this.consumers = const [],
  });

  /// The fork entry [e] of the composed view, relative to the folder of the
  /// `repos.yaml` listing it.
  factory ForkEntry.fromEntry(RepoEntry e) => ForkEntry(
    path: e.workspace.isEmpty
        ? e.path
        : e.path.substring(e.workspace.length + 1),
    url: e.url,
    branch: e.branch,
    package: e.package,
    upstream: e.upstream,
    license: e.license,
    consumers: e.consumers,
  );

  /// Relative to the workspace folder.
  final String path;
  final String url;
  final String? branch;
  final String? package;
  final String? upstream;
  final String? license;
  final List<String> consumers;

  /// The package its plain consumers depend on: `package:`, else the folder
  /// name.
  String get packageName => package ?? p.posix.basename(path);

  /// `owner/name` of a GitHub url, null for another host.
  String? get repository => githubRepository(url);
}

final _github = RegExp(
  r'^(?:git@github\.com:|https?://github\.com/)([\w.-]+)/([\w.-]+?)(?:\.git)?/?$',
);

/// `owner/name` of a GitHub [url] (ssh or https), null for another host.
String? githubRepository(String url) {
  final m = _github.firstMatch(url.trim());
  return m == null ? null : '${m.group(1)}/${m.group(2)}';
}

/// The fork entries and the other repository paths the workspace [scope]'s
/// own `repos.yaml` lists ([RuleScope.entries], the model's view), relative
/// to the workspace folder.
({List<ForkEntry> forks, List<String> repositories}) scopeRepos(
  RuleScope scope,
) {
  final mine = [
    for (final e in scope.entries)
      if (e.workspace == scope.path) e,
  ];
  return (
    forks: [
      for (final e in mine)
        if (e.kind == RepoKind.fork) ForkEntry.fromEntry(e),
    ],
    repositories: [for (final e in mine) ForkEntry.fromEntry(e).path],
  );
}

/// A dependency of a pubspec: its name, section and source.
class PubspecDependency {
  PubspecDependency(this.name, {this.gitUrl, this.gitRef, this.path});

  final String name;
  final String? gitUrl;
  final String? gitRef;

  /// A path dependency's target, relative to the workspace folder.
  final String? path;
}

/// The dependencies of the pubspec [text] at [pubspec] (relative to the
/// workspace folder): every section, overrides included.
List<PubspecDependency> pubspecDependencies(String pubspec, String text) {
  final Object? doc;
  try {
    doc = loadYaml(text);
  } on YamlException {
    return const [];
  }
  if (doc is! Map) return const [];
  final out = <PubspecDependency>[];
  for (final section in const [
    'dependencies',
    'dev_dependencies',
    'dependency_overrides',
  ]) {
    final deps = doc[section];
    if (deps is! Map) continue;
    for (final MapEntry(:key, :value) in deps.entries) {
      final name = '$key';
      if (value is Map && value['git'] != null) {
        final git = value['git'];
        out.add(
          PubspecDependency(
            name,
            gitUrl: git is Map ? '${git['url']}' : '$git',
            gitRef: git is Map && git['ref'] != null ? '${git['ref']}' : null,
          ),
        );
      } else if (value is Map && value['path'] != null) {
        out.add(
          PubspecDependency(
            name,
            path: p.posix.normalize(
              p.posix.join(p.posix.dirname(pubspec), '${value['path']}'),
            ),
          ),
        );
      } else {
        out.add(PubspecDependency(name));
      }
    }
  }
  return out;
}

/// What `forks.pins` finds for [forks] and the [pubspecs] (relative path →
/// text) of the workspace: `(code, message, pubspec or null, subject)`.
List<(String, String, String?, String)> forkPinFindings(
  List<ForkEntry> forks,
  Map<String, String> pubspecs,
) {
  final out = <(String, String, String?, String)>[];
  final deps = {
    for (final e in pubspecs.entries)
      e.key: pubspecDependencies(e.key, e.value),
  };
  final owners = {for (final f in forks) ?f.repository?.split('/').first};
  final listed = <String, Set<String>>{}; // fork path -> consumer pubspecs
  for (final fork in forks) {
    final mine = listed[fork.path] = {};
    for (final consumer in fork.consumers) {
      final at = consumer.indexOf('@');
      final pubspec = at < 0 ? consumer : consumer.substring(0, at);
      final ref = at < 0 ? null : consumer.substring(at + 1);
      mine.add(pubspec);
      final found = deps[pubspec];
      if (found == null) {
        out.add((
          'missing-consumer',
          '${fork.path}: the consumer $pubspec does not exist',
          null,
          pubspec,
        ));
        continue;
      }
      if (ref == null) {
        if (!found.any((d) => d.name == fork.packageName)) {
          out.add((
            'not-consumed',
            '${fork.path}: $pubspec has no dependency on '
                '${fork.packageName}',
            pubspec,
            fork.packageName,
          ));
        }
        continue;
      }
      final pins = [
        for (final d in found)
          if (d.gitUrl != null &&
              githubRepository(d.gitUrl!) == fork.repository)
            d,
      ];
      if (pins.isEmpty) {
        out.add((
          'not-pinned',
          '${fork.path}: $pubspec has no git dependency on ${fork.repository}',
          pubspec,
          '${fork.repository}',
        ));
        continue;
      }
      for (final d in pins) {
        if (d.gitRef != ref) {
          out.add((
            'ref-mismatch',
            '${fork.path}: the entry records `$ref`, and $pubspec pins '
                '`${d.gitRef}` (dependency `${d.name}`)',
            pubspec,
            '${d.gitRef}',
          ));
        }
      }
      if (fork.branch != null && ref != fork.branch) {
        out.add((
          'branch-mismatch',
          '${fork.path}: $pubspec is recorded at `$ref`, and the fork '
              'follows `${fork.branch}`',
          pubspec,
          ref,
        ));
      }
    }
  }
  // The other way: every use of a fork is recorded.
  for (final MapEntry(key: pubspec, value: found) in deps.entries) {
    if (forks.any(
      (f) => pubspec == f.path || pubspec.startsWith('${f.path}/'),
    )) {
      continue; // the fork's own packages
    }
    for (final d in found) {
      ForkEntry? fork;
      String how;
      if (d.gitUrl != null) {
        final repo = githubRepository(d.gitUrl!);
        if (repo == null || !owners.contains(repo.split('/').first)) continue;
        fork = forks.where((f) => f.repository == repo).firstOrNull;
        how = 'a git dependency on $repo at `${d.gitRef}`';
        if (fork == null) {
          out.add((
            'unknown-fork',
            '$pubspec has $how (dependency `${d.name}`), and no fork entry '
                'records $repo',
            pubspec,
            repo,
          ));
          continue;
        }
      } else if (d.path != null) {
        fork = forks
            .where((f) => d.path == f.path || d.path!.startsWith('${f.path}/'))
            .firstOrNull;
        how = 'a path dependency into ${fork?.path}';
      } else {
        fork = forks.where((f) => f.packageName == d.name).firstOrNull;
        how = 'a dependency on ${d.name}';
      }
      if (fork == null || listed[fork.path]!.contains(pubspec)) continue;
      out.add((
        'unrecorded',
        '$pubspec has $how, and the fork entry ${fork.path} does not list '
            'it among its consumers',
        pubspec,
        fork.path,
      ));
    }
  }
  return out;
}

/// The tracked pubspecs of the workspace at [workspace] (absolute) and of
/// each of its [repositories] (relative paths), relative to the workspace
/// folder; the forks' own clones are left out by the caller.
Map<String, String> trackedPubspecs(
  String workspace,
  List<String> repositories,
) {
  final out = <String, String>{};
  for (final repo in ['', ...repositories]) {
    final dir = repo.isEmpty ? workspace : p.join(workspace, repo);
    if (!Directory(p.join(dir, '.git')).existsSync() &&
        !File(p.join(dir, '.git')).existsSync()) {
      continue;
    }
    final r = Process.runSync('git', ['-C', dir, 'ls-files', '*pubspec.yaml']);
    if (r.exitCode != 0) continue;
    for (final line in LineSplitter.split('${r.stdout}')) {
      if (p.posix.basename(line) != 'pubspec.yaml') continue;
      final rel = repo.isEmpty ? line : '$repo/$line';
      final file = File(p.join(workspace, rel));
      if (!file.existsSync()) continue;
      out[rel] = file.readAsStringSync();
    }
  }
  return out;
}

/// `forks.pins`.
class ForkPinsRule extends CheckRule {
  const ForkPinsRule();

  @override
  String get id => 'forks.pins';

  @override
  int get version => 1;

  @override
  String get title =>
      'The fork entries of repos.yaml and the pubspecs that take them agree';

  @override
  String get rationale =>
      'workspace_tooling DP-part-rules-3 (a): the fork registry is the fork '
      'entries of repos.yaml; every consumer they list takes the fork as '
      'recorded, and every pubspec that takes a fork is listed';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  /// It reads every tracked pubspec of the workspace's repositories: never
  /// cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(scopeFiles: ['repos.yaml'], deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final reposFile = context.scope.path.isEmpty
        ? 'repos.yaml'
        : '${context.scope.path}/repos.yaml';
    final repos = scopeRepos(context.scope);
    if (repos.forks.isEmpty) return const [];
    final workspace = s.absolute(context.scope.path);
    final pubspecs = trackedPubspecs(workspace, repos.repositories)
      ..removeWhere(
        (k, _) =>
            repos.forks.any((f) => k == f.path || k.startsWith('${f.path}/')),
      );
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    return [
      for (final (code, message, pubspec, subject) in forkPinFindings(
        repos.forks,
        pubspecs,
      ))
        RuleFinding(
          'forks.pins.$code',
          message,
          file: pubspec == null ? reposFile : '$prefix$pubspec',
          evidence: subject,
        ),
    ];
  }
}

/// Answers the `full_name` GitHub gives for `owner/name`, null when nothing
/// is there; throws [RuleCannotRun] when GitHub cannot be asked.
typedef GithubResolver = Future<String?> Function(String repository);

/// The resolver that asks api.github.com (a token in `GITHUB_TEST_TOKEN` or
/// `GITHUB_TOKEN` buys rate limit, not access).
Future<String?> askGithub(String repository) async {
  final token =
      Platform.environment['GITHUB_TEST_TOKEN'] ??
      Platform.environment['GITHUB_TOKEN'];
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final request = await client.getUrl(
      Uri.parse('https://api.github.com/repos/$repository'),
    );
    request.headers
      ..set('Accept', 'application/vnd.github+json')
      ..set('User-Agent', 'tom-buildkit-forks-names');
    if (token != null && token.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $token');
    }
    final response = await request.close().timeout(const Duration(seconds: 20));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw RuleCannotRun(
        'GitHub answered HTTP ${response.statusCode} for $repository',
      );
    }
    final json = jsonDecode(body);
    return json is Map ? json['full_name'] as String? : null;
  } on SocketException catch (e) {
    throw RuleCannotRun('GitHub cannot be reached: ${e.message}');
  } on HandshakeException catch (e) {
    throw RuleCannotRun('GitHub cannot be reached: ${e.message}');
  } finally {
    client.close(force: true);
  }
}

/// `forks.names`.
class ForkNamesRule extends CheckRule {
  const ForkNamesRule({this.resolve = askGithub});

  /// How a name is resolved (tests answer without the network).
  final GithubResolver resolve;

  @override
  String get id => 'forks.names';

  @override
  int get version => 2;

  @override
  String get title => 'Every fork is recorded under its repository\'s own name';

  @override
  String get rationale =>
      'a renamed repository leaves a redirect that works until someone '
      'creates a repository under the freed name; a recorded name resolves '
      'to itself (_bin/check_fork_names.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  /// It asks GitHub: never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(scopeFiles: ['repos.yaml'], deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final reposFile = context.scope.path.isEmpty
        ? 'repos.yaml'
        : '${context.scope.path}/repos.yaml';
    final out = <RuleFinding>[];
    var read = 0;
    for (final fork in scopeRepos(context.scope).forks) {
      final repo = fork.repository;
      if (repo == null) continue;
      read++;
      final live = await resolve(repo);
      if (live == null) {
        out.add(
          RuleFinding(
            'forks.names.missing',
            '${fork.path}: $repo does not exist, or cannot be seen',
            file: reposFile,
            evidence: repo,
          ),
        );
      } else if (live != repo) {
        out.add(
          RuleFinding(
            'forks.names.renamed',
            '${fork.path}: recorded as $repo, actually $live — the recorded '
                'name survives only as a rename redirect',
            file: reposFile,
            evidence: repo,
          ),
        );
      }
    }
    if (read == 0) {
      out.add(
        readNothingFinding(
          'forks.names',
          '$reposFile lists no fork with its GitHub repository',
          file: reposFile,
        ),
      );
    }
    return out;
  }
}
