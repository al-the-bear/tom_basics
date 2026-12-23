/// `:projects`: the workspace's projects as buildkit's own commands see them,
/// as a table or, with `--json`, as one JSON document on stdout.
///
/// The listing is the traversal of every project command: the same
/// `buildkit_master.yaml` navigation defaults and the same `-p`, `-r`,
/// `--exclude-projects`, `--group` selection. The VS Code extension reads it
/// (`tomAi_listProjects`, `tomAi_getWorkspaceInfo`) instead of a generated
/// workspace manifest, with `--all`: every project of the tree, past the
/// `navigation:` excludes that keep whole subtrees from the build commands.
/// `--all` lists the projects of the workspace model (tom_aibuild_base
/// `WorkspaceModel`), discovered with that selection; without it the listing
/// is tom_build_base's `listProjectsFor`.
///
/// `--check-ids` checks the listed projects' identity (tom_build_base's
/// `projectIdError`, `projectNameError`, `customNatureError`) among the
/// projects of one workspace folder, which is what buildkit lists; it exits 1
/// on findings. `--natures` counts every nature in use.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

/// The `formatVersion` of the JSON document; raised only when a change is not
/// backwards compatible (a field removed or its meaning changed).
const projectsJsonFormatVersion = 1;

/// Executor of `:projects`.
class ProjectsExecutor extends CommandExecutor {
  /// Where the document or table goes (stdout; a buffer in tests).
  final StringSink out;

  ProjectsExecutor({StringSink? out}) : out = out ?? stdout;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'projects uses executeWithoutTraversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final root = p.normalize(
      p.absolute(
        args.root ??
            findWorkspaceRootOrNull(Directory.current.path) ??
            Directory.current.path,
      ),
    );
    final options = args.optionsFor('projects');
    final json = options['json'] == true;
    final all = options['all'] == true;
    final checkIds = options['check-ids'] == true;
    final listNatures = options['natures'] == true;

    final projects = all
        ? await _modelProjects(args, root)
        : await runZoned(
            () => listProjectsFor(args, executionRoot: root),
            // The walk reports skipped folders with print(); on stdout those
            // lines would break the JSON document, so they go to stderr.
            zoneSpecification: ZoneSpecification(
              print: (self, parent, zone, line) => stderr.writeln(line),
            ),
          );

    if (checkIds) return _checkIds(projects, root: root, all: all, json: json);
    if (listNatures) {
      return _natures(projects, root: root, all: all, json: json);
    }

    if (json) {
      out.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'formatVersion': projectsJsonFormatVersion,
          'tool': 'buildkit',
          'root': root,
          'all': all,
          'count': projects.length,
          'projects': [for (final project in projects) project.toJson()],
        }),
      );
    } else {
      for (final project in projects) {
        out.writeln(
          '${project.path.padRight(56)} ${project.id.padRight(28)} '
          '${project.natures.join(',')}',
        );
      }
      out.writeln('${projects.length} project(s)');
    }
    return ToolResult.success();
  }

  /// `--all`: the projects of the workspace model holding [root], its
  /// project scope [root], selected by [args] without the navigation
  /// defaults.
  Future<List<ListedProject>> _modelProjects(CliArgs args, String root) async {
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      projectSelection: args.toProjectTraversalInfo(executionRoot: root),
      log: stderr.writeln,
    );
    return [for (final project in model.projects) project.listing];
  }

  /// `--check-ids`: the findings (see [identityFindings]); exit 1 when any.
  ToolResult _checkIds(
    List<ListedProject> projects, {
    required String root,
    required bool all,
    required bool json,
  }) {
    final findings = identityFindings(projects, questKeys: questKeys(root));
    if (json) {
      out.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'formatVersion': projectsJsonFormatVersion,
          'tool': 'buildkit',
          'check': 'ids',
          'root': root,
          'all': all,
          'count': projects.length,
          'findings': [for (final f in findings) f.toJson()],
        }),
      );
    } else {
      for (final f in findings) {
        final subject = f.id ?? f.name ?? f.nature ?? '';
        out.writeln('${f.kind.padRight(15)} $subject');
        for (final path in f.paths) {
          out.writeln('    $path');
        }
        if (f.reason != null) out.writeln('    ${f.reason}');
      }
      out.writeln(
        findings.isEmpty
            ? '${projects.length} project(s), no findings'
            : '${findings.length} finding(s) in ${projects.length} project(s)',
      );
    }
    return findings.isEmpty
        ? ToolResult.success()
        : ToolResult.failure(
            ':projects --check-ids: ${findings.length} finding(s)',
            exitCode: 1,
          );
  }

  /// `--natures`: every nature in use with its project count.
  ToolResult _natures(
    List<ListedProject> projects, {
    required String root,
    required bool all,
    required bool json,
  }) {
    final counts = <String, int>{};
    final custom = <String>{};
    for (final project in projects) {
      for (final nature in project.natures.toSet()) {
        counts[nature] = (counts[nature] ?? 0) + 1;
      }
      custom.addAll(project.customNatures);
    }
    final names = counts.keys.toList()..sort();
    // Who declared each declared nature, as the root sees the declarations.
    final declaredBy = {
      for (final d in NatureRegistry.instance.forFolder(root)) d.name: d.source,
    };
    if (json) {
      out.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'formatVersion': projectsJsonFormatVersion,
          'tool': 'buildkit',
          'root': root,
          'all': all,
          'count': projects.length,
          'natures': [
            for (final n in names)
              {
                'name': n,
                'count': counts[n],
                'custom': custom.contains(n),
                if (declaredBy[n] != null) 'declaredBy': declaredBy[n],
              },
          ],
        }),
      );
    } else {
      for (final n in names) {
        out.writeln(
          '${n.padRight(28)} ${'${counts[n]}'.padLeft(5)}'
          '${custom.contains(n) ? '  (custom)' : ''}'
          '${declaredBy[n] != null ? '  (declared by ${declaredBy[n]})' : ''}',
        );
      }
      out.writeln('${names.length} nature(s) in ${projects.length} project(s)');
    }
    return ToolResult.success();
  }
}

/// One finding of `:projects --check-ids`.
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

  Map<String, Object> toJson() => {
    'kind': kind,
    'paths': paths,
    'id': ?id,
    'name': ?name,
    'nature': ?nature,
    'reason': ?reason,
  };
}

/// What breaks the identity rules among [projects] (one workspace folder's
/// listing): each project without a `project_id`, each `project_id` breaking
/// `projectIdError`, each `project_id` and each name used more than once (with
/// every path), each custom nature breaking `customNatureError`.
List<IdentityFinding> identityFindings(
  List<ListedProject> projects, {
  Map<String, List<String>> questKeys = const {},
}) {
  final sorted = [...projects]..sort((a, b) => a.path.compareTo(b.path));
  final findings = <IdentityFinding>[];
  for (final project in sorted) {
    if (!project.idFromBuildkit) {
      findings.add(
        IdentityFinding('missing-id', [project.path], name: project.name),
      );
    } else if (projectIdError(project.id) case final reason?) {
      findings.add(
        IdentityFinding(
          'invalid-id',
          [project.path],
          id: project.id,
          reason: reason,
        ),
      );
    }
  }
  Map<String, List<String>> pathsBy(String? Function(ListedProject) key) {
    final map = <String, List<String>>{};
    for (final project in sorted) {
      final k = key(project);
      if (k != null) map.putIfAbsent(k, () => []).add(project.path);
    }
    return map;
  }

  for (final e in pathsBy((x) => x.idFromBuildkit ? x.id : null).entries) {
    if (e.value.length > 1) {
      findings.add(IdentityFinding('duplicate-id', e.value, id: e.key));
    }
  }
  for (final e in pathsBy((x) => x.name).entries) {
    if (e.value.length > 1) {
      findings.add(
        IdentityFinding(
          'duplicate-name',
          e.value,
          name: e.key,
          reason: projectNameError(e.key, [e.key]),
        ),
      );
    }
  }
  for (final project in sorted) {
    for (final nature in project.customNatures) {
      if (customNatureError(nature) case final reason?) {
        findings.add(
          IdentityFinding(
            'invalid-nature',
            [project.path],
            nature: nature,
            reason: reason,
          ),
        );
      }
    }
  }
  for (final e in pathsBy((x) => x.idFromBuildkit ? x.id : null).entries) {
    final quests = questKeys[e.key];
    if (quests == null) continue;
    findings.add(
      IdentityFinding(
        'quest-key',
        e.value,
        id: e.key,
        reason:
            'is also the issue key of quest ${quests.join(', ')}: project ids '
            'and quest keys are one namespace (build_tom issues_in_quests.md '
            '§ 4.4)',
      ),
    );
  }
  return findings;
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
