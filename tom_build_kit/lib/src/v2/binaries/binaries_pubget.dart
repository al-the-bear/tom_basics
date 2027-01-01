/// The projects the full binaries build resolves (`pub get`): those it
/// compiles and those whose generated files the freshness check reads, not
/// every project the traversal reaches (build_tom bkpubget1). On Windows a
/// `pub get` costs about five seconds a project; most projects of the
/// workspace compile nothing.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

import '../executors/compiler_executor.dart' show compilesOnPlatform;
import '../executors/regenerate_executor.dart'
    show RegenerateExecutor, bridgesKind, reflectionKind;

/// A project the full build resolves, and why.
class BinPubgetProject {
  const BinPubgetProject({
    required this.dir,
    required this.compiles,
    required this.checked,
  });

  /// The project folder (absolute).
  final String dir;

  /// It compiles something on this platform (`:compiler`).
  final bool compiles;

  /// The freshness check reads its bridges or reflection files.
  final bool checked;

  /// The name `-p` selects it by: its folder name.
  String get name => p.basename(dir);
}

/// The full build's `pub get` set: [projects], and how many Dart projects of
/// the workspace were [leftOut] (they compile nothing here and the check
/// reads none of their files).
class BinPubgetSelection {
  const BinPubgetSelection(this.projects, this.leftOut);

  final List<BinPubgetProject> projects;
  final int leftOut;

  int get compiling => projects.where((x) => x.compiles).length;
  int get checkedOnly => projects.where((x) => !x.compiles).length;

  /// The line the build prints.
  String get summary =>
      ':pubget for ${projects.length} project(s) ($compiling compile, '
      '$checkedOnly checked only); $leftOut left out (no compile, not '
      'checked)';
}

/// The projects of the workspace [root] (every project of its scope, those
/// the navigation keeps from the build commands included) a full binaries
/// build on [platform] resolves: each Dart project that compiles something
/// there, or has a bridges or reflection step the freshness check
/// (`:regenerate --check --only bridges --only reflection`) reads.
Future<BinPubgetSelection> binPubgetSelection(
  String root, {
  required String platform,
}) async {
  final model = await WorkspaceModel.discover(
    root,
    projectRoot: root,
    log: (_) {},
  );
  final projects = <BinPubgetProject>[];
  var leftOut = 0;
  for (final project in model.projects) {
    final dir = project.absolutePath;
    if (!File(p.join(dir, 'pubspec.yaml')).existsSync()) continue;
    final compiles = compilesOnPlatform(dir, root, platform: platform);
    final checked = RegenerateExecutor.stepsOf(
      project,
      model,
    ).any((s) => s.kind == bridgesKind || s.kind == reflectionKind);
    if (compiles || checked) {
      projects.add(
        BinPubgetProject(dir: dir, compiles: compiles, checked: checked),
      );
    } else {
      leftOut++;
    }
  }
  projects.sort((a, b) => a.dir.compareTo(b.dir));
  return BinPubgetSelection(projects, leftOut);
}

/// The project folders a buildkit run from [root] worked on: the `>>> <path>`
/// lines of its [output] (paths relative to [root]), absolute.
Set<String> binProjectsInOutput(String output, String root) => {
  for (final line in output.split('\n'))
    if (line.startsWith('>>> '))
      p.normalize(p.join(root, line.substring(4).trim())),
};
