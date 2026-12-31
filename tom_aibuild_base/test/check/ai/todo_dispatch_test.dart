/// Tests of pass 7, dispatch (`ai.dispatch`), ported from
/// `_ai/schemas/test_todo_dispatch.py` (TDP-1..10), plus the port's own
/// decisions (TDP-11..16).
///
/// Test IDs: AIBBAS-TDP-1..16.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_dispatch.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';

const path = '/fake/todos.zom.todo.yaml';

late Directory tmp;

/// A one-file corpus of `(id, status)` pairs.
AiCorpus corpus(List<(String, String)> todos) => AiCorpus(
  root: tmp.path,
  files: const [path],
  texts: const {},
  data: {
    path: <String, Object?>{
      'quest': 'zom',
      'todos': [
        for (final (i, s) in todos) <String, Object?>{'id': i, 'status': s},
      ],
    },
  },
  parseErrors: const {},
);

/// `{todo id: [Claim]}` from `(id, queue status, when)` triples.
Map<Object, List<Claim>> claims(List<(String, String, String)> rows) {
  final out = <Object, List<Claim>>{};
  for (final (id, status, at) in rows) {
    out
        .putIfAbsent(id, () => [])
        .add(Claim(id, status, at, 'run-$status', 'q.queue.yaml'));
  }
  return out;
}

// The prose line is above the status line on purpose: below it, an early
// return at the real status line would protect a writer with no content
// rule at all.
const fileText = '''
quest: zom
created: 2026-08-01
updated: 2026-09-18
todos:
  - id: alpha_ahcs-one
    description: >-
      Two lines, so the surgery has to find the status line inside the block
      rather than the next one in the file.
    notes: 'in-progress is written here too, as prose: status: in-progress'
    priority: low
    status: in-progress
  - id: beta_ahcs-two
    description: also open
    status: in-progress
''';

String? tomRootAbove() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File(p.join(dir.path, '.tom', 'tom_root.yaml')).existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

void write(String rel, String text) {
  final f = File(p.join(tmp.path, rel));
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(text);
}

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_tdp_');
  });
  tearDown(() {
    forgetCorpusCaches();
    tmp.deleteSync(recursive: true);
  });

  test('AIBBAS-TDP-1: a live run is silent', () {
    final f = checkDispatchCorpus(
      corpus([('a', 'in-progress')]),
      claims([('a', 'sending', '2026-09-18')]),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TDP-2: an ended run is reported', () {
    final f = checkDispatchCorpus(
      corpus([('a', 'in-progress')]),
      claims([('a', 'sent', '2026-09-11')]),
    );
    expect(f, hasLength(1));
    expect(f[0].kind, 'dispatch-abandoned');
    expect(f[0].todoId, 'a');
    expect(f[0].detail, contains('sent'));
    expect(f[0].detail, contains('2026-09-11'));
  });

  test('AIBBAS-TDP-3: a live claim anywhere wins', () {
    final f = checkDispatchCorpus(
      corpus([('a', 'in-progress')]),
      claims([('a', 'sent', '2026-09-11'), ('a', 'sending', '2026-09-18')]),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TDP-4: an unclaimed in-progress is silent', () {
    expect(checkDispatchCorpus(corpus([('a', 'in-progress')]), {}), isEmpty);
  });

  test('AIBBAS-TDP-5: a completed todo is not reported', () {
    final f = checkDispatchCorpus(
      corpus([('a', 'completed'), ('b', 'not-started')]),
      claims([('a', 'sent', '2026-09-11'), ('b', 'sent', '2026-09-11')]),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TDP-6: reset writes only the status', () {
    final out = resetStatus(fileText, 'alpha_ahcs-one');
    expect(out, isNotNull);
    final before = fileText.split('\n');
    final after = out!.split('\n');
    final changed = [
      for (var i = 0; i < before.length && i < after.length; i++)
        if (before[i] != after[i]) (before[i], after[i]),
    ];
    expect(changed, hasLength(1));
    expect(changed[0].$1.trim(), 'status: in-progress');
    expect(changed[0].$2, '    status: not-started');
    expect(out, contains("status: in-progress'"));
  });

  test('AIBBAS-TDP-7: reset leaves the other todos alone', () {
    final out = resetStatus(fileText, 'beta_ahcs-two');
    expect(out, isNotNull);
    expect('status: not-started'.allMatches(out!).length, 1);
    expect(out, contains('    status: in-progress\n'));
  });

  test('AIBBAS-TDP-8: an absent todo is not a write', () {
    expect(resetStatus(fileText, 'gamma_ahcs-three'), isNull);
  });

  test('AIBBAS-TDP-9: nothing blocks', () {
    final f = checkDispatchCorpus(
      corpus([('a', 'in-progress')]),
      claims([('a', 'sent', '2026-09-11')]),
    );
    expect(f, isNotEmpty);
    expect(dispatchBlocking(f), isEmpty);
  });

  final liveRoot = tomRootAbove();

  test('AIBBAS-TDP-10: the corpus and the queue are read', () {
    final c = AiCorpus.onDisk(liveRoot!);
    expect(c.data.length, greaterThanOrEqualTo(10));
    final live = readClaims(queueDir(liveRoot));
    expect(live, isNotEmpty);
    final f = checkDispatchCorpus(c, live);
    expect(
      f.every((x) => x.kind == 'dispatch-abandoned' && x.todoId != null),
      isTrue,
    );
  }, skip: liveRoot == null ? 'no Tom root above the package' : false);

  // --- the port's own decisions -------------------------------------------

  test(
    'AIBBAS-TDP-11: a queue timestamp reads as the guard str() wrote it',
    () {
      expect(
        yaml11Timestamp('2026-11-16T18:08:44.552Z'),
        '2026-11-16 18:08:44.552000+00:00',
      );
      expect(yaml11Timestamp('2026-09-18'), '2026-09-18');
      expect(
        yaml11Timestamp('2026-9-8 7:05:00 +2'),
        '2026-09-08 07:05:00+02:00',
      );
      expect(yaml11Timestamp('2026-09-18T10:00:00.000'), '2026-09-18 10:00:00');
      expect(yaml11Timestamp('not a time'), isNull);
    },
  );

  test('AIBBAS-TDP-12: readClaims reads every entry naming a todo', () {
    write(
      '_ai/queue/a.queue.yaml',
      'meta:\n  id: run-a\n  status: sent\n'
          '  updated: 2026-09-11T08:00:00Z\n'
          'prompt-queue:\n  - id: P1\n    repeat-todo-id: t1\n'
          '  - id: P2\n',
    );
    write(
      '_ai/queue/b.queue.yaml',
      'meta:\n  status: sending\n  created: "2026-09-18"\n'
          'prompt-queue:\n  - id: P1\n    repeat-todo-id: t1\n',
    );
    write('_ai/queue/torn.queue.yaml', 'meta: [\n');
    write(
      '_ai/queue/.hidden.queue.yaml',
      'prompt-queue:\n  - repeat-todo-id: h\n',
    );
    final c = readClaims(queueDir(tmp.path));
    expect(c.keys, ['t1']);
    final t1 = c['t1']!;
    expect([for (final x in t1) x.entry], ['run-a', 'b.queue.yaml']);
    expect(
      [for (final x in t1) x.when],
      ['2026-09-11 08:00:00+00:00', '2026-09-18'],
    );
    expect([for (final x in t1) x.live], [false, true]);
  });

  test('AIBBAS-TDP-13: an unknown queue status counts as live', () {
    final f = checkDispatchCorpus(
      corpus([('a', 'in-progress')]),
      claims([('a', 'chat-sent', '2026-09-11')]),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TDP-14: reset keeps CRLF line ends', () {
    final out = resetStatus(
      'todos:\r\n  - id: a\r\n    status: in-progress\r\n',
      'a',
    );
    expect(out, 'todos:\r\n  - id: a\r\n    status: not-started\r\n');
  });

  test('AIBBAS-TDP-15: the rule reports an abandoned mark', () async {
    write(
      '_ai/quests/zom/todos.zom.todo.yaml',
      'quest: zom\ntodos:\n  - id: a\n    description: d\n'
          '    status: in-progress\n',
    );
    write(
      '_ai/queue/a.queue.yaml',
      'meta:\n  status: error\nprompt-queue:\n  - repeat-todo-id: a\n',
    );
    const rule = AiDispatchRule();
    final found = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.repository, '_ai'),
        parameters: const {},
        snapshot: ScopeSnapshot(
          tomRoot: tmp.path,
          scopePath: '_ai',
          files: const [],
        ),
      ),
    );
    expect([for (final f in found) f.code], ['ai.dispatch.dispatch-abandoned']);
    expect(found.single.message, contains('no timestamp'));
    expect(rule.id, 'ai.dispatch');
    expect(rule.inputs.deterministic, isFalse);
  });

  test('AIBBAS-TDP-16: the rule\'s fix resets an abandoned mark to '
      'not-started, the check after it is empty, and a mark it cannot place is '
      'a note [2026-12-27]', () async {
    const rel = '_ai/quests/zom/todos.zom.todo.yaml';
    write(
      rel,
      'quest: zom\ntodos:\n  - id: a\n    description: d\n'
      '    status: in-progress\n',
    );
    write(
      '_ai/queue/a.queue.yaml',
      'meta:\n  status: error\nprompt-queue:\n  - repeat-todo-id: a\n',
    );
    final context = RuleContext(
      scope: const RuleScope(RuleRunClass.repository, '_ai'),
      parameters: const {},
      snapshot: ScopeSnapshot(
        tomRoot: tmp.path,
        scopePath: '_ai',
        files: const [],
      ),
    );
    const rule = AiDispatchRule();
    expect(rule.fixes, isTrue);
    final result = await rule.fix(context);
    expect(result.written, [rel]);
    expect(result.notes, isEmpty);
    expect(
      File(p.join(tmp.path, rel)).readAsStringSync(),
      'quest: zom\ntodos:\n  - id: a\n    description: d\n'
      '    status: not-started\n',
    );
    expect(await rule.check(context), isEmpty);

    // A flow-style todo has no status line the surgery can place.
    write(rel, 'quest: zom\ntodos:\n  - {id: a, status: in-progress}\n');
    forgetCorpusCaches();
    final declined = await rule.fix(context);
    expect(declined.written, isEmpty);
    expect(declined.notes, [
      '$rel: a is in-progress but its status line could not be located',
    ]);
  });
}
