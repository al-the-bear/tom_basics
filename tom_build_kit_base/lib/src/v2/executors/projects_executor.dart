/// `:projects`: the workspace's projects as buildkit's own commands see them,
/// as a table or, with `--json`, as one JSON document on stdout.
///
/// The listing is the traversal of every project command: the same
/// `buildkit_master.yaml` navigation defaults and the same `-p`, `-r`,
/// `--exclude-projects`, `--group` selection. The VS Code extension reads it
/// (`tomAi_listProjects`, `tomAi_getWorkspaceInfo`) instead of a generated
/// workspace manifest, with `--all`: every project of the tree, past the
/// `navigation:` excludes that keep whole subtrees from the build commands.
/// `--all` lists the projects of the workspace model (`WorkspaceModel`),
/// discovered with that selection; without it the listing
/// is tom_build_base's `listProjectsFor`.
///
/// `--check-ids` lists what breaks the listed projects' identity among the
/// projects of one workspace folder, which is what buildkit lists
/// ([identityFindings], the findings of tom_aibuild_base's rules
/// `project.id` and `project.id-unique`; the quests' issue keys from the
/// application, `BuildKitHooks.questKeys`); it exits 1 on findings. `--natures` counts every nature in use.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../buildkit_hooks.dart';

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
    final findings = identityFindings([
      for (final x in projects)
        ProjectIdEntry(
          path: x.path,
          id: x.id,
          idFromBuildkit: x.idFromBuildkit,
          name: x.name,
          customNatures: x.customNatures,
        ),
    ], questKeys: BuildKitHooks.need(
      BuildKitHooks.current.questKeys,
      'reading the quests\' issue keys',
    )(root));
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
