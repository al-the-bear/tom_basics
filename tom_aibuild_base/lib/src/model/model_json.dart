/// The workspace model as JSON (`buildkit :model --json`), the form the
/// Buildkit Editor reads; its schema is `buildkit_model.schema.json`
/// ([buildkitModelSchema]).
library;

import 'package:tom_build_base/tom_build_base_v2.dart' show RepoKind;

import '../check/rule.dart';
import '../config/schema_validator.dart';
import '../config/typed_config.dart';
import 'config_file.dart';
import 'layout.dart';
import 'workspace_model.dart';

/// The version of the JSON's form; raised only for a change a reader of
/// the older form cannot follow.
const modelJsonFormatVersion = 1;

/// [model] as JSON: the root, workspace folders, repositories, projects
/// (each with its effective navigation and the effective settings of every
/// rule in [rules]), every build file with its content, [rules] as
/// declared, the quests, and the discovery and configuration problems.
/// Paths are relative to the Tom root, with `/`.
Map<String, Object?> modelToJson(
  WorkspaceModel model, {
  List<CheckRule> rules = const [],
  String? toolVersion,
}) {
  final root = model.root;
  final configs = <ConfigFile>[
    for (final c in model.workspaceConfigs) c.file,
    for (final project in model.projects) ?model.projectConfig(project)?.file,
  ];
  return {
    'formatVersion': modelJsonFormatVersion,
    'toolVersion': ?toolVersion,
    'host': model.host,
    'root': {
      'path': root.path,
      'standalone': root.standalone,
      'tomRootFile': root.tomRootFile,
      'reposManifest': root.reposManifestPath,
      'configFolder': root.configFolder,
      'aiFolder': root.aiFolder,
    },
    'projectScope': model.projectScope,
    'workspaceFolders': [
      for (final w in model.workspaceFolders)
        {
          'path': w.path,
          'present': w.present,
          'description': w.description,
          'reposManifest': w.reposManifestPath,
          'config': w.master?.path,
        },
    ],
    'repositories': [for (final r in model.repositories) _repository(r)],
    'projects': [
      for (final project in model.projects) _project(model, project, rules),
    ],
    'configFiles': [for (final c in configs) _configFile(c)],
    'rules': [for (final r in rules) _rule(r)],
    'quests': [
      for (final q in model.ai.quests)
        {
          'id': q.id,
          'type': q.type.name,
          'key': q.key,
          'folder': q.folder,
          'record': q.recordPath,
          'repositories': q.repositories,
          'products': [
            for (final pr in q.products)
              {
                'id': pr.id,
                'name': pr.name,
                'description': pr.description,
                'folder': pr.folder,
                'projects': pr.projects,
              },
          ],
        },
    ],
    'problems': [for (final x in model.problems) x.toJson()],
    'configProblems': [
      for (final x in model.configProblems)
        {'file': x.file, 'key': x.key, 'message': x.message},
    ],
  };
}

Map<String, Object?> _repository(Repository r) => {
  'path': r.path,
  'class': r.repoClass.name,
  'kind': r.kind?.name,
  'isRoot': r.isRoot,
  'url': r.url,
  'branch': r.branch,
  'pin': r.pin,
  'parent': r.parent,
  'listedIn': r.listedIn,
  'description': r.description,
  'present': r.present,
  'onDisk': r.onDisk,
  'fork': r.entry?.kind == RepoKind.fork
      ? {
          'upstream': r.entry!.upstream,
          'license': r.entry!.license,
          'package': r.entry!.packageName,
          'consumers': r.entry!.consumers,
        }
      : null,
  'worktrees': [
    for (final w in r.worktrees)
      {'path': w.path, 'kind': w.kind.name, 'release': w.release},
  ],
};

Map<String, Object?> _project(
  WorkspaceModel model,
  Project project,
  List<CheckRule> rules,
) {
  final nav = model.navigationOf(project);
  return {
    'id': project.id,
    'idFromBuildkit': project.idFromBuildkit,
    'name': project.name,
    'path': project.path,
    'language': project.language,
    'primaryNature': project.primaryNature,
    'natures': project.natures,
    'customNatures': project.customNatures,
    'version': project.version,
    'description': project.description,
    'repository': project.repository,
    'workspaceFolder': project.workspaceFolder,
    'groups': project.groups.toList()..sort(),
    'manifests': project.manifestFiles,
    'config': project.config?.path,
    'governedBy': model.workspaceConfigOf(project.absolutePath)?.file.path,
    'navigation': {
      'scan': _setting(nav.scan),
      'recursive': _setting(nav.recursive),
      'exclude': _setting(nav.exclude),
      'excludeProjects': _setting(nav.excludeProjects),
      'recursionExclude': _setting(nav.recursionExclude),
    },
    'checks': [for (final rule in rules) _ruleSettings(model, project, rule)],
  };
}

Map<String, Object?> _ruleSettings(
  WorkspaceModel model,
  Project project,
  CheckRule rule,
) {
  final s = model.ruleSettings(
    rule.id,
    project.absolutePath,
    defaults: {for (final p in rule.parameters) p.name: p.defaultValue},
    defaultSeverity: rule.severity,
  );
  return {
    'rule': rule.id,
    'off': s.off == null ? null : _setting(s.off!),
    'severity': s.severity == null ? null : _setting(s.severity!),
    'parameters': {
      for (final e in s.parameters.entries) e.key: _setting(e.value),
    },
    'exceptions': [
      for (final x in s.exceptions)
        {
          'reason': x.exception.reason,
          'path': x.exception.path,
          'match': x.exception.match,
          'count': x.exception.count,
          'until': x.exception.until?.toIso8601String().substring(0, 10),
          'todo': x.exception.todo,
          'origin': x.origin.name,
          'file': x.file,
        },
    ],
  };
}

Map<String, Object?> _setting(Setting<Object?> s) => {
  'value': switch (s.value) {
    final Enum e => e.name,
    final v => plainJson(v),
  },
  'origin': s.origin.name,
  'file': s.file,
};

Map<String, Object?> _configFile(ConfigFile c) => {
  'path': c.path,
  'kind': c.kind.name,
  'schema': c.schemaRef,
  'content': plainJson(c.raw),
};

Map<String, Object?> _rule(CheckRule r) => {
  'id': r.id,
  'version': r.version,
  'title': r.title,
  'rationale': r.rationale,
  'runClass': r.runClass.name,
  'severity': r.severity.name,
  'severityLevels': [for (final l in r.severityLevels) l.name],
  'defaultOn': r.defaultOn,
  'parameters': [
    for (final p in r.parameters)
      {
        'name': p.name,
        'default': plainJson(p.defaultValue),
        'description': p.description,
        'levels': [for (final l in p.levels) l.name],
      },
  ],
};
