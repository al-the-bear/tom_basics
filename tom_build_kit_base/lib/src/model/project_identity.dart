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
/// `buildkit :projects --check-ids` answers these findings
/// ([identityFindings]) as a listing; tom_aibuild_base's check rules
/// `project.id` and `project.id-unique` report them as check findings.
library;

import 'package:tom_build_base/tom_build_base_v2.dart'
    show customNatureError, projectIdError, projectNameError;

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
