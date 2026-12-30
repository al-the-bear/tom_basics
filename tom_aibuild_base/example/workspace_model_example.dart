/// Discovers the workspace holding the current directory (or the folder
/// given) and prints what the model holds.
///
/// ```sh
/// dart run example/workspace_model_example.dart [folder]
/// ```
library;

import 'dart:io';

import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

Future<void> main(List<String> args) async {
  final watch = Stopwatch()..start();
  final model = await WorkspaceModel.discover(
    args.isEmpty ? Directory.current.path : args.first,
  );
  final ms = watch.elapsedMilliseconds;
  print(
    'root:        ${model.root.path}'
    '${model.root.standalone ? ' (standalone)' : ''}',
  );
  print('host:        ${model.host}');
  print(
    'workspaces:  ${model.workspaceFolders.length} '
    '(${model.presentWorkspaceFolders.length} present)',
  );
  print('repositories: ${model.repositories.length}');
  print(
    'projects:    ${model.projects.length} in '
    '${model.projectScope.isEmpty ? '.' : model.projectScope}',
  );
  print('problems:    ${model.problems.length}');
  for (final problem in model.problems.take(10)) {
    print('  $problem');
  }
  print('discovered in $ms ms');
  if (model.ai.exists) {
    print('quests:      ${model.ai.quests.length}');
    print('fleet hosts: ${model.ai.fleet?.hosts.length ?? 0}');
  }
}
