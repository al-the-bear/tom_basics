/// `buildkit :doc-index`: the package section of the workspace folder's
/// documentation index `_doc/README.md`, written from the package tree.
///
/// **The packages** are the Dart and Flutter packages under `tom_ai/` that
/// `buildkit :projects --all` lists (also those the navigation excludes keep
/// from the build commands, such as `ai_build/`, `cloud/` and the forks in
/// `xternal/`). Samples, fixtures, templates, examples and test packages are
/// left out: a folder below the group named in [docIndexLeftOutSegments], or
/// a folder or package name ending in one of [docIndexLeftOutSuffixes]. A
/// package's group is its folder under `tom_ai/`.
///
/// **Each row** links the package's `README.md` and its `doc/` folder when
/// they exist (`doc/` when git tracks a file in it), and says whether it is
/// published: a pubspec without `publish_to: none`.
///
/// **The section** sits between [docIndexStart] and [docIndexEnd]; the rest
/// of the file is written by hand.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

/// The name of the command.
const String docIndexCommandName = 'doc-index';

/// The markers around the written section.
const docIndexStart = '<!-- package-index:start -->';
const docIndexEnd = '<!-- package-index:end -->';

/// Folders below a package's group that hold no package of the index.
const docIndexLeftOutSegments = {
  'test',
  'tests',
  'example',
  'examples',
  'samples',
  'fixtures',
  'template',
  'issues',
  'conformance',
  'tool',
};

/// Folder or package name endings of packages the index leaves out.
const docIndexLeftOutSuffixes = ['_test', '_tests', '_samples', '_example'];

/// One row of the index.
class DocIndexPackage {
  const DocIndexPackage({
    required this.group,
    required this.name,
    required this.path,
    required this.readme,
    required this.doc,
    required this.published,
  });

  final String group;
  final String name;

  /// Relative to the workspace folder, with `/`.
  final String path;
  final bool readme;
  final bool doc;
  final bool published;
}

bool _leftOut(String s) => docIndexLeftOutSuffixes.any(s.endsWith);

/// The packages of the index among [paths] (project paths relative to
/// [workspace], with `/`), sorted by group and name. [tracksFiles] says
/// whether git tracks a file under a folder (tests hand a stub).
List<DocIndexPackage> docIndexPackages(
  String workspace,
  Iterable<String> paths, {
  bool Function(String folder)? tracksFiles,
}) {
  final tracked = tracksFiles ?? gitTracksFiles;
  final found = <DocIndexPackage>[];
  for (final path in paths) {
    final parts = path.split('/');
    if (parts.length < 2 || parts.first != 'tom_ai') continue;
    if (parts
        .skip(2)
        .any((s) => docIndexLeftOutSegments.contains(s) || _leftOut(s))) {
      continue;
    }
    final folder = p.join(workspace, p.joinAll(parts));
    final pubspec = File(p.join(folder, 'pubspec.yaml'));
    if (!pubspec.existsSync()) continue;
    final Object? spec;
    try {
      spec = loadYaml(pubspec.readAsStringSync());
    } on YamlException {
      continue;
    }
    final map = spec is YamlMap ? spec : null;
    final name = '${map?['name'] ?? parts.last}';
    if (_leftOut(name)) continue;
    final docFolder = p.join(folder, 'doc');
    found.add(
      DocIndexPackage(
        group: parts[1],
        name: name,
        path: path,
        readme: File(p.join(folder, 'README.md')).existsSync(),
        doc: Directory(docFolder).existsSync() && tracked(docFolder),
        published: '${map?['publish_to'] ?? ''}'.trim() != 'none',
      ),
    );
  }
  found.sort((a, b) {
    final c = a.group.compareTo(b.group);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return found;
}

/// Whether git tracks a file under [folder] (an ignored-only folder is no
/// documentation; a link to it shows an empty folder on GitHub).
bool gitTracksFiles(String folder) {
  final r = Process.runSync('git', [
    'ls-files',
    '--',
    '.',
  ], workingDirectory: folder);
  return r.exitCode == 0 && '${r.stdout}'.trim().isNotEmpty;
}

/// The section for [packages], markers included; a group title links the
/// group's README when [workspace] has one.
String docIndexSection(String workspace, List<DocIndexPackage> packages) {
  final byGroup = <String, List<DocIndexPackage>>{};
  for (final pkg in packages) {
    byGroup.putIfAbsent(pkg.group, () => []).add(pkg);
  }
  final published = packages.where((p) => p.published).length;
  final lines = <String>[
    docIndexStart,
    '',
    'Written by `buildkit :doc-index` from the package tree '
        '(`buildkit :projects --all`): ${packages.length} Dart and Flutter '
        'packages, $published of them published on pub.dev. Run it again after '
        'adding, moving or publishing a package; `buildkit :doc-index --check` '
        'says whether this section is current. Samples, fixtures and test '
        'packages are left out.',
  ];
  for (final group in byGroup.keys.toList()..sort()) {
    final readme = File(p.join(workspace, 'tom_ai', group, 'README.md'));
    final title = readme.existsSync()
        ? '[`$group/`](../tom_ai/$group/README.md)'
        : '`$group/`';
    lines.addAll([
      '',
      '### $title',
      '',
      '| Package | README | doc/ | Published |',
      '| --- | --- | --- | --- |',
    ]);
    for (final pkg in byGroup[group]!) {
      final rel = '../${pkg.path}';
      final readmeCell = pkg.readme ? '[README]($rel/README.md)' : '—';
      final docCell = pkg.doc ? '[doc/]($rel/doc/)' : '—';
      lines.add(
        '| `${pkg.name}` | $readmeCell | $docCell | '
        '${pkg.published ? 'yes' : 'no'} |',
      );
    }
  }
  lines.addAll(['', docIndexEnd]);
  return lines.join('\n');
}

/// [text] with its section replaced by [section]; null when it has no
/// markers.
String? replaceDocIndexSection(String text, String section) {
  final start = text.indexOf(docIndexStart);
  final end = text.indexOf(docIndexEnd);
  if (start < 0 || end < start) return null;
  return text.substring(0, start) +
      section +
      text.substring(end + docIndexEnd.length);
}

/// Runs `:doc-index`: writes the section, or with `--check` says whether it
/// is current. Exit 0 written or current, 1 stale (`--check`), 2 not
/// measured (no index, no markers).
class DocIndexExecutor extends CommandExecutor {
  DocIndexExecutor({this.out});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':doc-index reads the whole package tree',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final o = args.optionsFor(docIndexCommandName);
    final check = o['check'] == true || args.dryRun;
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final workspace = findWorkspaceRootOrNull(start) ?? start;
    final index = File(p.join(workspace, '_doc', 'README.md'));
    final text = index.existsSync() ? index.readAsStringSync() : '';
    if (!text.contains(docIndexStart) || !text.contains(docIndexEnd)) {
      sink.writeln(
        'NOT MEASURED: ${index.path} has no $docIndexStart ... $docIndexEnd '
        'markers',
      );
      return const ToolResult.failure(
        ':doc-index: no index to write',
        exitCode: 2,
      );
    }
    final model = await WorkspaceModel.discover(
      workspace,
      projectRoot: workspace,
      log: (_) {},
    );
    final paths = [for (final pr in model.projects) pr.listing.path];
    final updated = replaceDocIndexSection(
      text,
      docIndexSection(workspace, docIndexPackages(workspace, paths)),
    )!;
    final rel = p.relative(index.path, from: workspace);
    if (updated == text) {
      sink.writeln('doc-index: $rel is up to date');
      return const ToolResult.success();
    }
    if (check) {
      sink.writeln(
        'STALE: the package section of $rel differs from the tree; run '
        'buildkit :doc-index',
      );
      return const ToolResult.failure(':doc-index: stale', exitCode: 1);
    }
    index.writeAsStringSync(updated);
    sink.writeln('doc-index: written $rel');
    return const ToolResult.success();
  }
}
