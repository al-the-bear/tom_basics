/// The order `:publish` visits its selection in: a dependency, and a hosted
/// dev dependency in the selection, before the package that needs it
/// (`pub publish --dry-run` resolves dev dependencies too); a cycle through
/// a dev dependency is broken by the dependencies.
///
/// Test IDs: BK-PUB-47.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';

/// Records the packages `:publish` is run on, in order.
class _RecordingExecutor extends CommandExecutor {
  _RecordingExecutor(this.visited);
  final List<String> visited;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    visited.add(context.name);
    return ItemResult.success(path: context.path, name: context.name);
  }
}

void main() {
  late Directory tmp;
  late String ws;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_pub_order_');
    ws = p.join(tmp.resolveSymbolicLinksSync(), 'ws');
    Directory(ws).createSync();
    File(p.join(ws, 'buildkit_master.yaml')).writeAsStringSync('');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void package(String name, {String deps = '', String devDeps = ''}) {
    final dir = Directory(p.join(ws, name))..createSync();
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync(
      'name: $name\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n'
      '${deps.isEmpty ? '' : 'dependencies:\n$deps'}'
      '${devDeps.isEmpty ? '' : 'dev_dependencies:\n$devDeps'}',
    );
  }

  Future<List<String>> order(List<String> selection) async {
    final visited = <String>[];
    final previous = Directory.current;
    Directory.current = ws;
    try {
      final result = await ToolRunner(
        tool: buildkitTool,
        executors: {
          ...createBuildkitExecutors(),
          'publish': _RecordingExecutor(visited),
        },
        output: StringBuffer(),
      ).run([for (final s in selection) ...['-p', s], ':publish']);
      expect(result.success, isTrue);
    } finally {
      Directory.current = previous;
    }
    return visited;
  }

  test('BK-PUB-47: a selected hosted dev dependency is published before '
      'the package whose dry run resolves it; a dev cycle gives way to the '
      'dependency [2027-01-02]', () async {
    expect(publishCommand.devDependencyOrder, isTrue);
    // lib_a's tests need lib_z (hosted): alphabetical order would be a, z.
    package('lib_a', devDeps: '  lib_z: ^1.0.0\n');
    package('lib_z');
    expect(await order(['lib_a', 'lib_z']), ['lib_z', 'lib_a']);

    // lib_z now depends on lib_a: the dependency wins, lib_a first.
    package('lib_z', deps: '  lib_a: ^1.0.0\n');
    expect(await order(['lib_a', 'lib_z']), ['lib_a', 'lib_z']);
  });
}
