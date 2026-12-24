/// The project-id rules (workspace_tooling DP-part-rules-7): a project's
/// identity in `buildkit.yaml` — `project_id` (the pattern is tom_build_base's
/// `projectIdPattern`, the one place it is written), its listed name and its
/// custom natures — and what breaks them among the projects of one workspace
/// folder.
///
/// - `project.id` (project): the project has a `project_id`, it matches the
///   pattern, and its custom natures follow theirs;
/// - `project.id-unique` (workspace): no `project_id` and no name is used by
///   two projects, and no `project_id` is a quest's issue key (project ids
///   and quest keys are one namespace: both prefix issue and test ids).
///
/// `buildkit :projects --check-ids` answers the same findings
/// ([identityFindings]) as a listing.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show customNatureError, projectIdError, projectNameError;
import 'package:yaml/yaml.dart';

import '../rule.dart';

/// A project's identity, as the workspace model lists it.
class ProjectIdEntry {
  const ProjectIdEntry({
    required this.path,
    required this.id,
    required this.idFromBuildkit,
    required this.name,
    this.customNatures = const [],
  });

  /// The project's path (relative to the Tom root, or to the listing's
  /// root), with `/`.
  final String path;

  /// `project_id`, else [name].
  final String id;

  /// Whether [id] is the `project_id` of `buildkit.yaml`.
  final bool idFromBuildkit;

  final String name;

  /// The custom natures `buildkit.yaml` declares, as written.
  final List<String> customNatures;
}

/// One identity finding.
class IdentityFinding {
  const IdentityFinding(
    this.kind,
    this.paths, {
    this.id,
    this.name,
    this.nature,
    this.reason,
  });

  /// `missing-id`, `invalid-id`, `duplicate-id`, `duplicate-name`,
  /// `invalid-nature` or `quest-key`.
  final String kind;

  /// The projects' paths, sorted.
  final List<String> paths;
  final String? id;
  final String? name;
  final String? nature;
  final String? reason;

  /// The kinds one project's own `buildkit.yaml` decides.
  static const projectKinds = {'missing-id', 'invalid-id', 'invalid-nature'};

  Map<String, Object> toJson() => {
    'kind': kind,
    'paths': paths,
    'id': ?id,
    'name': ?name,
    'nature': ?nature,
    'reason': ?reason,
  };
}

/// What breaks a single project's identity: no `project_id`, one breaking
/// `projectIdError`, a custom nature breaking `customNatureError`.
List<IdentityFinding> ownIdentityFindings(ProjectIdEntry project) => [
  if (!project.idFromBuildkit)
    IdentityFinding('missing-id', [project.path], name: project.name)
  else if (projectIdError(project.id) case final reason?)
    IdentityFinding(
      'invalid-id',
      [project.path],
      id: project.id,
      reason: reason,
    ),
  for (final nature in project.customNatures)
    if (customNatureError(nature) case final reason?)
      IdentityFinding(
        'invalid-nature',
        [project.path],
        nature: nature,
        reason: reason,
      ),
];

/// What breaks the identity rules among [projects] (one workspace folder):
/// each project's own findings ([ownIdentityFindings]), each `project_id`
/// and each name used more than once (with every path), and each
/// `project_id` that is a quest's issue key ([questKeys]).
List<IdentityFinding> identityFindings(
  List<ProjectIdEntry> projects, {
  Map<String, List<String>> questKeys = const {},
}) {
  final sorted = [...projects]..sort((a, b) => a.path.compareTo(b.path));
  final own = [for (final project in sorted) ...ownIdentityFindings(project)];
  return [
    ...own.where((f) => f.kind != 'invalid-nature'),
    ...sharedIdentityFindings(sorted, questKeys: questKeys),
    ...own.where((f) => f.kind == 'invalid-nature'),
  ];
}

/// The findings only the projects together decide: duplicate ids and names,
/// ids that are quest keys.
List<IdentityFinding> sharedIdentityFindings(
  List<ProjectIdEntry> projects, {
  Map<String, List<String>> questKeys = const {},
}) {
  final sorted = [...projects]..sort((a, b) => a.path.compareTo(b.path));
  Map<String, List<String>> pathsBy(String? Function(ProjectIdEntry) key) {
    final map = <String, List<String>>{};
    for (final project in sorted) {
      final k = key(project);
      if (k != null) map.putIfAbsent(k, () => []).add(project.path);
    }
    return map;
  }

  final ids = pathsBy((x) => x.idFromBuildkit ? x.id : null);
  return [
    for (final e in ids.entries)
      if (e.value.length > 1)
        IdentityFinding('duplicate-id', e.value, id: e.key),
    for (final e in pathsBy((x) => x.name).entries)
      if (e.value.length > 1)
        IdentityFinding(
          'duplicate-name',
          e.value,
          name: e.key,
          reason: projectNameError(e.key, [e.key]),
        ),
    for (final e in ids.entries)
      if (questKeys[e.key] case final quests?)
        IdentityFinding(
          'quest-key',
          e.value,
          id: e.key,
          reason:
              'is also the issue key of quest ${quests.join(', ')}: project '
              'ids and quest keys are one namespace',
        ),
  ];
}

/// The issue keys of the quests of the `_ai` folder at or above [root]
/// (`key:` of `_ai/quests/<quest>/quest.yaml`, and of the descriptors in
/// `_ai/quest_repos/`, which keep a retired quest's key reserved), each with
/// the quests holding it; empty without an `_ai` folder.
Map<String, List<String>> questKeys(String root) {
  String? ai;
  for (var dir = p.normalize(p.absolute(root)); ; dir = p.dirname(dir)) {
    if (Directory(p.join(dir, '_ai', 'quests')).existsSync()) {
      ai = p.join(dir, '_ai');
      break;
    }
    if (p.dirname(dir) == dir) break;
  }
  if (ai == null) return const {};
  final keys = <String, List<String>>{};
  void add(File record, String quest) {
    try {
      final doc = loadYaml(record.readAsStringSync());
      final key = doc is Map ? doc['key'] : null;
      if (key != null) (keys['$key'] ??= []).add(quest);
    } on YamlException {
      // A record that does not read holds no key; the _ai checks report it.
    }
  }

  final quests = Directory(p.join(ai, 'quests'));
  for (final dir in quests.listSync().whereType<Directory>()) {
    final record = File(p.join(dir.path, 'quest.yaml'));
    if (record.existsSync()) add(record, p.basename(dir.path));
  }
  final descriptors = Directory(p.join(ai, 'quest_repos'));
  if (descriptors.existsSync()) {
    for (final f in descriptors.listSync().whereType<File>()) {
      final name = p.basename(f.path);
      if (!name.endsWith('.quest.yaml')) continue;
      final quest = name.substring(0, name.length - '.quest.yaml'.length);
      if (keys.values.any((q) => q.contains(quest))) continue;
      add(f, quest);
    }
  }
  return keys;
}

RuleFinding _toRuleFinding(String ruleId, IdentityFinding f) => RuleFinding(
  '$ruleId.${f.kind}',
  switch (f.kind) {
    'missing-id' => 'the project has no `project_id` in its buildkit.yaml',
    'invalid-id' => 'the `project_id` breaks the pattern: ${f.reason}',
    'invalid-nature' => 'a custom nature breaks its rule: ${f.reason}',
    'duplicate-id' =>
      '`${f.id}` is the `project_id` of ${f.paths.length} projects: '
          '${f.paths.join(', ')}',
    'duplicate-name' =>
      '`${f.name}` is the name of ${f.paths.length} projects: '
          '${f.paths.join(', ')}',
    _ => '`${f.id}` ${f.reason}',
  },
  file: '${f.paths.first}/buildkit.yaml',
  evidence: f.id ?? f.name ?? f.nature,
  repeat: 'buildkit :projects --all --check-ids',
);

/// `project.id`.
class ProjectIdRule extends CheckRule {
  const ProjectIdRule();

  @override
  String get id => 'project.id';

  @override
  int get version => 1;

  @override
  String get title =>
      'The project has a project_id of 2 to 8 upper-case letters and digits';

  @override
  String get rationale =>
      'workspace_tooling DP-part-rules-7 (a): `project_id` in buildkit.yaml '
      'matches tom_build_base\'s projectIdPattern; custom natures follow '
      'theirs';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleInputs get inputs => const RuleInputs(globs: ['buildkit.yaml']);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final Object? doc;
    try {
      doc = s.yaml('${context.scope.path}/buildkit.yaml');
    } on YamlException {
      return const []; // The schema rule reports a file that does not parse.
    }
    final projectId = doc is Map ? doc['project_id'] : null;
    final natures = doc is Map ? doc['natures'] : null;
    final project = ProjectIdEntry(
      path: context.scope.path,
      id: projectId == null ? '' : '$projectId',
      idFromBuildkit: projectId != null,
      name: context.scope.projectId ?? p.basename(context.scope.path),
      customNatures: switch (natures) {
        final List<Object?> l => [for (final n in l) '$n'],
        final String n => [n],
        _ => const [],
      },
    );
    return [
      for (final f in ownIdentityFindings(project)) _toRuleFinding(id, f),
    ];
  }
}

/// `project.id-unique`.
class ProjectIdUniqueRule extends CheckRule {
  const ProjectIdUniqueRule();

  @override
  String get id => 'project.id-unique';

  @override
  int get version => 1;

  @override
  String get title =>
      'No project_id or project name is used twice, and no id is a quest key';

  @override
  String get rationale =>
      'workspace_tooling DP-part-rules-7 (a): a project id is unique in its '
      'workspace folder; project ids and quest keys are one namespace '
      '(build_tom issues_in_quests.md § 4.4)';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  /// It compares every project's buildkit.yaml and the quests' keys: never
  /// cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    for (final f in sharedIdentityFindings(
      context.scope.projects,
      questKeys: questKeys(context.snapshot.tomRoot),
    ))
      _toRuleFinding(id, f),
  ];
}
