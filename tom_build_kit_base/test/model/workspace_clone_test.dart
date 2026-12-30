/// The model on the build tools' workspace clone (tom_test_support
/// TomWorkspaceClone), never the live tree: the clone is a workspace without
/// its Tom root, so its tree is standalone; its projects are exactly those
/// `buildkit :projects --all` lists there, in the same order.
///
/// Test IDs: AIBBAS-CLN-1..2.
@Tags(['workspace-clone'])
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_test_support/workspace_clone.dart';

void main() {
  late TomWorkspaceClone clone;
  late WorkspaceModel model;

  setUpAll(() async {
    clone = await TomWorkspaceClone.acquire();
    model = await WorkspaceModel.discover(clone.root.path);
  });
  tearDownAll(() => clone.release());

  test('AIBBAS-CLN-1: the clone is a standalone workspace with its '
      'repositories', () {
    expect(model.root.path, clone.root.resolveSymbolicLinksSync());
    expect(model.root.standalone, isTrue);
    expect(model.workspaceFolders.map((w) => w.path), contains(''));
    final byPath = {for (final r in model.repositories) r.path: r};
    expect(byPath['']!.isRoot, isTrue);
    expect(byPath['tom_ai/basics']!.kind, RepoKind.code);
    expect(byPath['tom_ai/basics']!.onDisk, isTrue);
    expect(model.projectById('BLDBAS')!.repository, 'tom_ai/basics');
  }, timeout: const Timeout(Duration(minutes: 5)));

  test(
    'AIBBAS-CLN-2: the projects are those of the traversal, in its order',
    () async {
      final listed = await listProjects(
        ProjectTraversalInfo(
          scan: clone.root.path,
          executionRoot: clone.root.path,
        ),
      );
      expect(
        [for (final x in model.projects) x.listing.toJson()],
        [for (final x in listed) x.toJson()],
      );
      expect(model.projects.length, greaterThan(300));
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
