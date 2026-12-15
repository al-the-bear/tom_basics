import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base.dart';

/// The Needs-attention store from Dart (build_tom tomattn1): the format of
/// the VS Code extension's `doc/needs_attention_store.md` (needattn1).
///
/// Test IDs: BLDBAS-ATT-1..9.

/// The item of the format document's example, as written there.
const _docItem = '''
{
  "version": 1,
  "id": "att-261215-101500-k3f9",
  "created": "2026-12-15T10:15:00.000Z",
  "updated": "2026-12-15T10:20:00.000Z",
  "source": { "host": "bigbeast", "quest": "tom_secrets_manager", "run": "ci", "script": "tom_ci", "cwd": "/work/tom_secrets_manager", "pid": 4711 },
  "title": "The CI run waits on a stale Flutter lock",
  "text": "The lock `bin/cache/lockfile` is held by no process.\\n\\nClear it, or let the run go on waiting.",
  "mode": "wait",
  "actions": [
    { "id": "clear", "label": "Clear the lock", "kind": "run", "command": "rm -f bin/cache/lockfile", "cwd": "/opt/flutter" },
    { "id": "keep", "label": "Keep waiting", "kind": "answer" }
  ]
}
''';

/// The answer of the format document's example.
const _docAnswer =
    '{ "id": "att-261215-101500-k3f9", "action": "clear", "at": '
    '"2026-12-15T10:21:04.000Z", "by": { "window": "8f2a91c0_4b7de211", '
    '"host": "bigbeast" } }';

void main() {
  late Directory root;
  late TomAttention store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('bb_attention_');
    store = TomAttention(
      root: root.path,
      script: 'attention_test',
      pollInterval: const Duration(milliseconds: 20),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  File itemFile(String id) => File(p.join(root.path, 'items', '$id.json'));
  File closedFile(String id) => File(p.join(root.path, 'closed', '$id.json'));
  void writeAnswer(String id, String action) =>
      File(p.join(root.path, 'answers', '$id.json'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'id': id,
            'action': action,
            'at': DateTime.now().toUtc().toIso8601String(),
            'by': {'window': 'w1', 'host': 'h'},
          }),
        );

  test('BLDBAS-ATT-1: the format document\'s example item and answer read as '
      'written [2026-12-15]', () {
    final item = AttentionItem.fromJson(jsonDecode(_docItem));
    expect(item.id, 'att-261215-101500-k3f9');
    expect(item.mode, AttentionMode.wait);
    expect(item.source.host, 'bigbeast');
    expect(item.source.quest, 'tom_secrets_manager');
    expect(item.source.pid, 4711);
    expect(item.actions.map((a) => a.id), ['clear', 'keep']);
    expect(item.actions.first.kind, AttentionActionKind.run);
    expect(item.actions.first.command, 'rm -f bin/cache/lockfile');
    expect(item.actions.first.cwd, '/opt/flutter');
    expect(item.closed, isFalse);
    // Written back, it holds the same keys and values.
    expect(item.toJson(), jsonDecode(_docItem));

    final answer = AttentionAnswer.fromJson(jsonDecode(_docAnswer));
    expect(answer.id, 'att-261215-101500-k3f9');
    expect(answer.action, 'clear');
    expect(answer.at, DateTime.utc(2026, 12, 15, 10, 21, 4));
  });

  test('BLDBAS-ATT-2: post writes a valid item with a generated id and its '
      'source filled in [2026-12-15]', () {
    final id = store.post(
      title: 'A lock to clear',
      text: 'Details',
      mode: AttentionMode.wait,
      quest: 'tom_secrets_manager',
      run: 'ci',
      actions: const [
        AttentionAction.run('clear', 'Clear', command: 'rm -f x'),
        AttentionAction.answer('keep', 'Keep waiting'),
      ],
    );
    expect(id, matches(RegExp(r'^att-\d{6}-\d{6}-[a-z0-9]{4}$')));
    final json = jsonDecode(itemFile(id).readAsStringSync()) as Map;
    expect(json['version'], 1);
    expect(json['id'], id);
    expect(DateTime.parse(json['created'] as String).isUtc, isTrue);
    expect(json['title'], 'A lock to clear');
    expect(json['text'], 'Details');
    expect(json['mode'], 'wait');
    final source = json['source'] as Map;
    expect(source['host'], isNotEmpty);
    expect(source['host'], isNot(contains('.')), reason: 'the short host name');
    expect(source['script'], 'attention_test');
    expect(source['cwd'], Directory.current.path);
    expect(source['pid'], pid);
    expect(source['quest'], 'tom_secrets_manager');
    expect(source['run'], 'ci');
    expect(json['actions'], [
      {'id': 'clear', 'label': 'Clear', 'kind': 'run', 'command': 'rm -f x'},
      {'id': 'keep', 'label': 'Keep waiting', 'kind': 'answer'},
    ]);
    // It reads back as the extension would.
    expect(AttentionItem.fromJson(json).id, id);
  });

  test('BLDBAS-ATT-3: a write is atomic: through a dot-named temporary file in '
      'the same folder, none left behind; an existing id is refused '
      '[2026-12-15]', () {
    final id = store.post(title: 'One');
    final names = Directory(
      p.join(root.path, 'items'),
    ).listSync().map((e) => p.basename(e.path)).toList();
    expect(names, ['$id.json']);
    expect(attentionTempName('x', 42), '.x.json.42.tmp');
    expect(
      () => store.post(title: 'Again', id: id),
      throwsA(isA<AttentionException>()),
    );
  });

  test('BLDBAS-ATT-4: an invalid item or action is refused and nothing is '
      'written [2026-12-15]', () {
    for (final (actions, reason) in [
      (const [AttentionAction.answer('dismiss', 'X')], 'dismiss is reserved'),
      (const [AttentionAction.answer('.x', 'X')], 'leading dot'),
      (
        const [
          AttentionAction.answer('a', 'A'),
          AttentionAction.answer('a', 'B'),
        ],
        'the same id twice',
      ),
      (
        const [AttentionAction.run('r', 'R', command: '')],
        'run without a command',
      ),
      (
        const [AttentionAction.copy('c', 'C', command: ' ')],
        'copy without a command',
      ),
      (
        const [AttentionAction.queueTodo('q', 'Q', todo: 'no-slash')],
        'todo not <quest>/<id>',
      ),
      (
        const [AttentionAction.sendPrompt('s', 'S', prompt: '')],
        'sendPrompt without a prompt',
      ),
      (const [AttentionAction.answer('a', '')], 'no label'),
    ]) {
      expect(
        () => store.post(title: 'T', actions: actions),
        throwsA(isA<AttentionException>()),
        reason: reason,
      );
    }
    expect(() => store.post(title: ' '), throwsA(isA<AttentionException>()));
    expect(
      () => store.post(title: 'T', id: 'a/b'),
      throwsA(isA<AttentionException>()),
    );
    expect(Directory(p.join(root.path, 'items')).existsSync(), isFalse);
  });

  test('BLDBAS-ATT-5: waitForAnswer returns the action the user took '
      '[2026-12-15]', () async {
    final id = store.post(
      title: 'Choose',
      mode: AttentionMode.wait,
      actions: const [AttentionAction.answer('yes', 'Yes')],
    );
    expect(store.answerOf(id), isNull);
    final waiting = store.waitForAnswer(id);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    writeAnswer(id, 'yes');
    final result = await waiting;
    expect(result.outcome, AttentionWaitOutcome.answered);
    expect(result.answer!.action, 'yes');
    expect(store.answerOf(id)!.action, 'yes');
  });

  test('BLDBAS-ATT-6: waitForAnswer ends on a timeout, and on an item closed '
      'without an answer [2026-12-15]', () async {
    final id = store.post(title: 'Nobody answers', mode: AttentionMode.wait);
    final timedOut = await store.waitForAnswer(
      id,
      timeout: const Duration(milliseconds: 100),
    );
    expect(timedOut.outcome, AttentionWaitOutcome.timedOut);
    expect(timedOut.answer, isNull);

    final waiting = store.waitForAnswer(id);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(store.close(id), isTrue);
    expect((await waiting).outcome, AttentionWaitOutcome.closed);

    expect(
      () => store.waitForAnswer('att-000000-000000-none'),
      throwsA(isA<AttentionException>()),
      reason: 'no such item',
    );
  });

  test('BLDBAS-ATT-7: close moves the item to closed/ with closed: true; a '
      'second close and an unknown id answer false [2026-12-15]', () {
    final id = store.post(title: 'Done soon');
    expect(store.close(id), isTrue);
    expect(itemFile(id).existsSync(), isFalse);
    final closed = jsonDecode(closedFile(id).readAsStringSync()) as Map;
    expect(closed['closed'], isTrue);
    expect(closed['updated'], isNotNull);
    expect(store.close(id), isFalse);
    expect(store.close('att-000000-000000-none'), isFalse);
    expect(store.item(id)!.closed, isTrue);
  });

  test('BLDBAS-ATT-8: list gives the open items newest first; closed ones only '
      'on request; an item with closed: true counts as closed; dot files and '
      'files that are no item are skipped [2026-12-15]', () {
    final a = store.post(title: 'A', id: 'att-261215-100000-aaaa');
    final b = store.post(title: 'B', id: 'att-261215-100001-bbbb');
    final c = store.post(title: 'C', id: 'att-261215-100002-cccc');
    store.close(b);
    final cJson = jsonDecode(itemFile(c).readAsStringSync()) as Map;
    itemFile(c).writeAsStringSync(jsonEncode({...cJson, 'closed': true}));
    File(p.join(root.path, 'items', '.half.json.1.tmp')).writeAsStringSync('{');
    File(p.join(root.path, 'items', 'broken.json')).writeAsStringSync('nope');
    // `created` decides the order: make a the newest.
    final aJson = jsonDecode(itemFile(a).readAsStringSync()) as Map;
    itemFile(a).writeAsStringSync(
      jsonEncode({...aJson, 'created': '2099-01-01T00:00:00.000Z'}),
    );

    expect(store.list().map((e) => e.item.id), [a]);
    expect(store.list(includeClosed: true).map((e) => e.item.id).toSet(), {
      a,
      b,
      c,
    });
    expect(store.list(includeClosed: true).first.item.id, a);
  });

  test('BLDBAS-ATT-9: the store folder is ~/.tom/attention (USERPROFILE on '
      'Windows), TOM_ATTENTION_DIR overriding it [2026-12-15]', () {
    expect(
      defaultAttentionRoot(environment: {'HOME': '/home/u'}, windows: false),
      p.join('/home/u', '.tom', 'attention'),
    );
    expect(
      defaultAttentionRoot(
        environment: {'USERPROFILE': r'C:\Users\u'},
        windows: true,
      ),
      p.join(r'C:\Users\u', '.tom', 'attention'),
    );
    expect(
      defaultAttentionRoot(
        environment: {'HOME': '/home/u', 'TOM_ATTENTION_DIR': '/tmp/att'},
        windows: false,
      ),
      '/tmp/att',
    );
  });
}
