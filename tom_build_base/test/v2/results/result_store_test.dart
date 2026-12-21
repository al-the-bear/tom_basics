/// Where run records are kept: per project, and at the workspace folder for
/// a run over several projects; `last.json`; the last 20 runs per place.
///
/// Test IDs: BLDBAS-RST-1..4.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  late Directory ws;
  setUp(() {
    ws = Directory(
      Directory.systemTemp.createTempSync('bb_rst_').resolveSymbolicLinksSync(),
    );
    for (final d in ['a', 'b']) {
      Directory(p.join(ws.path, d)).createSync();
    }
  });
  tearDown(() => ws.deleteSync(recursive: true));

  ResultItem item(String project, {String id = ':compiler'}) => ResultItem(
    kind: ResultItemKind.buildStep,
    id: id,
    scope: ResultScope(ResultScopeKind.project, project),
    status: ResultStatus.pass,
  );

  RunRecord run(String id, List<ResultItem> items) => RunRecord(
    id: id,
    tool: 'buildkit',
    command: ':compiler',
    start: DateTime.utc(2026, 12, 21),
    end: DateTime.utc(2026, 12, 21, 0, 0, 1),
    root: ws.path,
    exitCode: 0,
    items: items,
  );

  test('BLDBAS-RST-1: a run over several projects: each project its part, '
      'the workspace folder the whole run', () {
    final files = const ResultStore().store(
      run('20261221-000000-h-0001', [item('a'), item('b')]),
      workspaceRoot: ws.path,
    );
    expect(files, hasLength(3));
    final a = const ResultStore().read(p.join(ws.path, 'a'));
    expect(a.single.items.single.scope.path, 'a');
    final whole = const ResultStore().read(ws.path).single;
    expect(whole.items, hasLength(2));
    expect(const ResultStore().last(ws.path)!.id, '20261221-000000-h-0001');
    final pointer =
        jsonDecode(
              File(
                p.join(ws.path, 'testlog', 'results', 'last.json'),
              ).readAsStringSync(),
            )
            as Map;
    expect(pointer['file'], '20261221-000000-h-0001.json');
  });

  test(
    'BLDBAS-RST-2: a run over one project is stored in that project only',
    () {
      final files = const ResultStore().store(
        run('20261221-000000-h-0002', [item('a')]),
        workspaceRoot: ws.path,
      );
      expect(files, [
        p.join(
          ws.path,
          'a',
          'testlog',
          'results',
          '20261221-000000-h-0002.json',
        ),
      ]);
      expect(Directory(p.join(ws.path, 'testlog')).existsSync(), isFalse);
    },
  );

  test('BLDBAS-RST-3: a run without project items is stored at the '
      'workspace folder', () {
    const store = ResultStore();
    store.store(
      run('20261221-000000-h-0003', [
        const ResultItem(
          kind: ResultItemKind.process,
          id: ':ws-update',
          scope: ResultScope.workspace(),
          status: ResultStatus.pass,
        ),
      ]),
      workspaceRoot: ws.path,
    );
    expect(store.last(ws.path)!.command, ':compiler');
  });

  test('BLDBAS-RST-4: the last 20 runs are kept, the oldest pruned', () {
    const store = ResultStore();
    for (var i = 0; i < 25; i++) {
      store.write(
        run('20261221-0000${i.toString().padLeft(2, '0')}-h-0000', [item('a')]),
        ws.path,
      );
    }
    final runs = store.read(ws.path);
    expect(runs, hasLength(keepRuns));
    expect(runs.first.id, '20261221-000005-h-0000');
    expect(store.last(ws.path)!.id, '20261221-000024-h-0000');
  });
}
