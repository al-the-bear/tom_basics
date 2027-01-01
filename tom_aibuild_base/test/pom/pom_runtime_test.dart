/// The POM's running state ([PomRuntime]): the locked whole-file write with
/// its revision stamp (decision DP-part-ts-api-4), the queue entries,
/// settings and inbox, the watch, the sessions, the chat variables and
/// panel state, memory and review records, and the Needs-attention store's
/// answers, read marker, notice claim, todo note and pruning.
///
/// Test IDs: AIBBAS-PRT-1..24.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

late Directory tmp;
late Pom pom;

const _entryName = 'host1_ws_270101_093000_q.prompt.entry.queue.yaml';

Map<String, Object?> _entry({String status = 'pending'}) => {
  'meta': {'id': 'e1', 'quest': 'q', 'status': status},
  'prompt-queue': [
    {'id': 'P1', 'type': 'main', 'prompt-text': 'Do it.'},
  ],
};

Map<String, Object?> _inbox(String text) => {
  'inbox': 1,
  'from': {'quest': 'q2', 'run': 'default'},
  'text': text,
};

String _read(String path) => File(path).readAsStringSync();

final _entryCodec = RecordCodec<QueueEntry>(
  QueueEntry.fromJson,
  (r) => r.validate(),
);

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pom_runtime_');
    final root = p.join(tmp.resolveSymbolicLinksSync(), 'root');
    Directory(p.join(root, '_ai')).createSync(recursive: true);
    pom = Pom(aiFolder: p.join(root, '_ai'), root: root, host: 'host1');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('the locked write', () {
    test('AIBBAS-PRT-1: a stale revision, or an existing file with createOnly, '
        'is refused (changed) and nothing is written', () {
      final file = p.join(pom.queue.folder, _entryName);
      expect(pom.queue.writeEntry(_entryName, _entry()).ok, isTrue);
      final stale = pom.queue.readEntry(_entryName).revision;
      expect(
        pom.queue.writeEntry(_entryName, _entry(status: 'sent')).ok,
        isTrue,
      );
      final before = _read(file);
      final r = pom.queue.writeEntry(
        _entryName,
        _entry(status: 'error'),
        expectedRevision: stale,
      );
      expect(r.ok, isFalse);
      expect(r.code, 'changed');
      expect(
        pom.queue.writeEntry(_entryName, _entry(), createOnly: true).code,
        'changed',
      );
      expect(_read(file), before);
    });

    test('AIBBAS-PRT-2: a fresh lock of another writer refuses the write '
        '(locked); the file stays', () {
      final file = p.join(pom.queue.folder, _entryName);
      pom.queue.writeEntry(_entryName, _entry());
      final before = _read(file);
      final release = acquireFileLock(realTargetOf(file), host: 'other');
      try {
        final r = pom.queue.writeEntry(
          _entryName,
          _entry(status: 'sent'),
          lockWait: const Duration(milliseconds: 100),
        );
        expect(r.code, 'locked');
      } finally {
        release();
      }
      expect(_read(file), before);
    });

    test(
      'AIBBAS-PRT-3: a result the class refuses writes nothing (invalid)',
      () {
        pom.queue.writeEntry(_entryName, _entry());
        final r = pom.queue.updateEntry(
          _entryName,
          (current) => {...current, 'prompt-queue': 'no list'},
        );
        expect(r.ok, isFalse);
        expect(r.code, 'invalid');
        expect(pom.queue.readEntry(_entryName).problems, isEmpty);
      },
    );

    test('AIBBAS-PRT-4: an update rewrites the whole file as the TypeScript '
        'API writes it: its schema line, the extension\'s folding at 120', () {
      final file = p.join(pom.queue.folder, _entryName);
      final long = List.filled(30, 'word').join(' ');
      File(file)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          // Another writer's layout: no schema line, folded at 60.
          'meta:\n  id: e1\n  status: pending\n'
          'prompt-queue:\n  - id: P1\n    type: main\n'
          '    prompt-text: >-\n'
          '      ${long.substring(0, 59)}\n'
          '      ${long.substring(60)}\n',
        );
      final r = pom.queue.updateEntry(
        _entryName,
        (current) => {
          ...current,
          'meta': {...current['meta'] as Map, 'status': 'sent'},
        },
        now: DateTime.utc(2027, 1, 1, 9),
      );
      expect(r.ok, isTrue, reason: r.error);
      expect(
        _read(file),
        renderRunningState(
          {
            'meta': {
              'id': 'e1',
              'status': 'sent',
              'updated': '2027-01-01T09:00:00.000Z',
              'created': '2027-01-01T09:00:00.000Z',
            },
            'prompt-queue': [
              {'id': 'P1', 'type': 'main', 'prompt-text': long},
            ],
          },
          RunningStateFormat.yaml,
          head: queueEntrySchemaLine,
        ),
      );
      expect(_read(file), contains('    prompt-text: word word'));
    });

    test('AIBBAS-PRT-5: null deletes the file; keepRunningState leaves it', () {
      final file = p.join(pom.queue.folder, _entryName);
      pom.queue.writeEntry(_entryName, _entry());
      final kept = lockedRewrite(
        file,
        _entryCodec,
        (_) => keepRunningState,
        format: RunningStateFormat.yaml,
        lockHost: 'host1',
      );
      expect(kept.ok && !kept.wrote, isTrue);
      expect(pom.queue.deleteEntry(_entryName).ok, isTrue);
      expect(File(file).existsSync(), isFalse);
      expect(pom.queue.updateEntry(_entryName, (c) => c).code, 'missing');
    });
  });

  group('queue', () {
    test('AIBBAS-PRT-6: a new entry gets its schema line and meta stamps; the '
        'listing names the workspace\'s entries oldest first', () {
      final at = DateTime(2027, 1, 1, 9, 30);
      final name = queueEntryFileName(
        host: 'Host1.local',
        workspace: 'ws',
        time: at,
        quest: 'q',
        token: 'A b',
      );
      expect(
        name,
        'host1_local_ws_270101_093000-a_b_q.prompt.entry.queue.yaml',
      );
      pom.queue.writeEntry(_entryName, _entry(), now: at);
      final read = pom.queue.readEntry(_entryName);
      expect(read.problems, isEmpty);
      final meta = (read.json! as Map)['meta'] as Map;
      expect(meta['created'], at.toUtc().toIso8601String());
      expect(meta['updated'], meta['created']);
      expect(_read(read.path), startsWith('$queueEntrySchemaLine\n'));
      expect(pom.queue.entryFiles('ws'), [_entryName]);
      expect(pom.queue.entryFiles('other'), isEmpty);
    });

    test('AIBBAS-PRT-7: run settings are merged key by key and removed; '
        'another quest\'s runs stay', () {
      pom.queue.setRunSettings('q2', 'default', {'auto-send-enabled': false});
      pom.queue.setRunSettings('q', 'r1', {'auto-send-enabled': true});
      pom.queue.setRunSettings('q', 'r1', {'auto-send-delay': 5});
      var runs =
          (pom.queue.readSettings().json! as Map)['runs-by-quest'] as Map;
      expect(runs['q'], {
        'r1': {'auto-send-enabled': true, 'auto-send-delay': 5},
      });
      pom.queue.setRunSettings('q', 'r1', null);
      runs = (pom.queue.readSettings().json! as Map)['runs-by-quest'] as Map;
      expect(runs.keys, ['q2']);
      expect(pom.queue.setRunSettings('q', 'none', null).wrote, isFalse);
    });

    test('AIBBAS-PRT-8: an inbox file is created never over another; an '
        'invalid item writes nothing', () {
      final name = queueInboxFileName('host1', 'ws', DateTime(2027), 't1');
      expect(pom.queue.writeInboxItem(name, _inbox('One')).ok, isTrue);
      final again = pom.queue.writeInboxItem(name, _inbox('Two'));
      expect(again.code, 'exists');
      expect(_read(p.join(pom.queue.folder, name)), contains('One'));
      expect(
        pom.queue.writeInboxItem('x$queueInboxSuffix', {'inbox': 1}).code,
        'invalid',
      );
      expect(pom.queue.inboxFiles('ws'), [name]);
      expect(
        Directory(
          pom.queue.folder,
        ).listSync().where((e) => p.basename(e.path).startsWith('.')),
        isEmpty,
        reason: 'no temporary file left',
      );
    });

    test(
      'AIBBAS-PRT-9: of two windows claiming one inbox file exactly one '
      'gets it; a stale claim is listed, taken again, rejected or finished',
      () {
        final name = queueInboxFileName('host1', 'ws', DateTime(2027), 't1');
        pom.queue.writeInboxItem(name, _inbox('One'));
        final first = pom.queue.claimInboxFile(name, 'w1');
        final second = pom.queue.claimInboxFile(name, 'w2');
        expect([first.ok, second.ok], [true, false]);
        expect(second.code, 'taken');
        expect(p.basename(first.path!), '$name.claimed-w1');
        expect(pom.queue.readInboxFile(first.path!).problems, isEmpty);
        final claimed = File(first.path!)
          ..setLastModifiedSync(
            DateTime.now().subtract(const Duration(hours: 1)),
          );
        final stale = pom.queue.staleInboxClaims('ws');
        expect(stale, ['$name.claimed-w1']);
        final again = pom.queue.claimInboxFile(stale.single, 'w2');
        expect(p.basename(again.path!), '$name.claimed-w2');
        expect(claimed.existsSync(), isFalse);
        expect(pom.queue.staleInboxClaims('ws'), isEmpty, reason: 'touched');
        final rejected = pom.queue.rejectClaimedInboxFile(again.path!);
        expect(p.basename(rejected), '$name.rejected');
        pom.queue.finishClaimedInboxFile(rejected);
        expect(File(rejected).existsSync(), isFalse);
      },
    );

    test('AIBBAS-PRT-10: the watch reports changed files by revision, not its '
        'own writes nor touches', () async {
      final changes = <RunningStateFileChange>[];
      final watch = pom.queue.watch(changes.addAll);
      try {
        final r = pom.queue.writeEntry(_entryName, _entry());
        watch.noteOwnWrite(r.path, r.revision);
        expect(watch.scan(), isEmpty, reason: 'its own write');
        final file = File(p.join(pom.queue.folder, _entryName));
        file.setLastModifiedSync(DateTime.now());
        expect(watch.scan(), isEmpty, reason: 'a touch without a change');
        pom.queue.writeEntry(_entryName, _entry(status: 'sent'));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final seen = [...changes, ...watch.scan()];
        expect(seen.map((c) => p.basename(c.path)), contains(_entryName));
        file.deleteSync();
        expect(watch.scan().single.revision, isNull);
      } finally {
        await watch.close();
      }
    });
  });

  group('sessions', () {
    test('AIBBAS-PRT-11: a session is written as two-space JSON with its '
        'stamps; createOnly, update and delete', () {
      final s = pom.sessions;
      final at = DateTime.utc(2027, 1, 1, 9);
      expect(s.write('q', 'chat', {'model': 'm1'}, now: at).ok, isTrue);
      final file = s.file('q', 'chat');
      expect(
        file,
        endsWith(p.join('q', 'history', 'host1', 'chat.session.json')),
      );
      final json = jsonDecode(_read(file)) as Map;
      expect(json['createdAt'], '2027-01-01T09:00:00.000Z');
      expect(_read(file), endsWith('}\n'));
      expect(_read(file), contains('\n  "model": "m1"'));
      expect(s.write('q', 'chat', {}, createOnly: true).code, 'changed');
      final later = DateTime.utc(2027, 1, 1, 10);
      s.update('q', 'chat', (c) => {...c, 'model': 'm2'}, now: later);
      final updated = jsonDecode(_read(file)) as Map;
      expect(updated['model'], 'm2');
      expect(updated['createdAt'], '2027-01-01T09:00:00.000Z');
      expect(updated['updatedAt'], '2027-01-01T10:00:00.000Z');
      expect(s.update('q', 'none', (c) => c).code, 'missing');
      s.write('q', 'x@r1', {});
      expect(s.list('q'), ['chat', 'x@r1']);
      expect(s.delete('q', 'chat').ok, isTrue);
      expect(s.list('q'), ['x@r1']);
      expect(() => s.file('q', '../x'), throwsArgumentError);
    });
  });

  group('chat variables and panels', () {
    test('AIBBAS-PRT-12: built-in and custom variables of the default run go '
        'into the window\'s file, each change logged', () {
      final m = pom.machineState;
      final r = m.setChatVariables(
        'ws',
        {
          'quest': 'q',
          'activeProjects': ['a', 'b'],
          'unit': 'g1',
        },
        source: ChatVariableSource.agent,
        requestId: 'req1',
      );
      expect(r.ok, isTrue, reason: r.error);
      final set = m.readChatVariables('ws');
      expect(set.problems, isEmpty);
      final json = set.json! as Map;
      expect(json['quest'], 'q');
      expect(json['activeProjects'], ['a', 'b']);
      expect(json['custom'], {'unit': 'g1'});
      expect(json['todoFile'], 'all');
      final log = json['changeLog'] as List;
      expect(log.map((e) => (e as Map)['key']), [
        'quest',
        'activeProjects',
        'unit',
      ]);
      expect((log.last as Map)['source'], 'agent');
      expect((log.last as Map)['requestId'], 'req1');
      m.setChatVariables('ws', {'unit': ''}, source: ChatVariableSource.user);
      expect((m.readChatVariables('ws').json! as Map)['custom'], isEmpty);
    });

    test('AIBBAS-PRT-13: a run\'s custom variables go into its own file, '
        'logged in the window\'s log with the run', () {
      final m = pom.machineState;
      m.setChatVariables(
        'ws',
        {'subject': 'release 1.2', 'role': 'dev'},
        source: ChatVariableSource.user,
        run: 'r1',
      );
      final run = m.readRunChatVariables('ws', 'r1');
      expect(run.problems, isEmpty);
      expect((run.json! as Map)['custom'], {'subject': 'release 1.2'});
      final window = m.readChatVariables('ws').json! as Map;
      expect(window['custom'], isEmpty);
      expect(window['role'], 'dev');
      final log = window['changeLog'] as List;
      expect(
        log.firstWhere((e) => (e as Map)['key'] == 'subject'),
        containsPair('run', 'r1'),
      );
      expect(
        log.firstWhere((e) => (e as Map)['key'] == 'role'),
        isNot(contains('run')),
      );
    });

    test('AIBBAS-PRT-14: the change log keeps the last '
        '$chatVariableChangeLogMax entries', () {
      final m = pom.machineState;
      for (var i = 0; i < chatVariableChangeLogMax + 5; i++) {
        m.setChatVariables('ws', {'n': '$i'}, source: ChatVariableSource.mcp);
      }
      final log = (m.readChatVariables('ws').json! as Map)['changeLog'] as List;
      expect(log, hasLength(chatVariableChangeLogMax));
      expect((log.last as Map)['newValue'], '${chatVariableChangeLogMax + 4}');
    });

    test('AIBBAS-PRT-15: machine-local state files: names, JSON for the '
        'window state, a change under the lock', () {
      final m = pom.machineState;
      expect(
        p.basename(m.localStateFile(LocalStateKind.timedRequests, ['ws'])),
        'host1_ws.timed.yaml',
      );
      expect(
        p.basename(
          m.localStateFile(LocalStateKind.promptPanel, ['ws', 'anthropic']),
        ),
        'ws.anthropic.prompt-panel.yaml',
      );
      final r = m.updateLocalState(
        LocalStateKind.windowState,
        ['w1'],
        (_) => {
          'windowId': '2066b56b_c627bb2b',
          'workspace': 'ws',
          'activeQuest': 'q',
          'status': <Object?>[],
        },
      );
      expect(r.ok, isTrue, reason: r.error);
      final file = m.localStateFile(LocalStateKind.windowState, ['w1']);
      expect(_read(file), startsWith('{\n  "windowId": "2066b56b_c627bb2b"'));
      expect(
        m
            .readLocalState(LocalStateKind.windowState, ['w1'])
            .record!
            .activeQuest,
        'q',
      );
    });
  });

  group('memory and reviews', () {
    test('AIBBAS-PRT-16: a section\'s body is replaced where it stands; a `##` '
        'line in fenced code stays in its section; a missing one is added', () {
      final memory = pom.memory('q');
      File(memory.file('facts.md'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '# Facts\n\n## One\n\nold\n\n```\n## not a heading\n```\n\n'
          '## Two\n\nkept\n',
        );
      memory.replaceSection('facts.md', 'One', 'new');
      expect(
        _read(memory.file('facts.md')),
        '# Facts\n\n## One\n\nnew\n\n## Two\n\nkept\n',
      );
      memory.replaceSection('facts.md', 'Three', 'added');
      expect(_read(memory.file('facts.md')), endsWith('## Three\n\nadded\n'));
    });

    test('AIBBAS-PRT-17: facts are stamped, deduplicated and written newest '
        'first', () {
      final memory = pom.memory('q');
      memory.addFacts('facts.md', ['first'], now: DateTime.utc(2027, 1, 1, 9));
      memory.addFacts('facts.md', [
        'second',
        '- 2027-01-01T09:00:00.000Z [host1] first',
      ], now: DateTime.utc(2027, 1, 1, 10));
      expect(
        _read(memory.file('facts.md')),
        '- 2027-01-01T10:00:00.000Z [host1] second\n'
        '- 2027-01-01T09:00:00.000Z [host1] first\n',
      );
    });

    test('AIBBAS-PRT-18: candidates name their session and curated file; this '
        'host\'s file only; removed by a predicate', () {
      final memory = pom.memory('q');
      memory.addCandidates(
        ['A fact.'],
        session: 'chat@r1',
        now: DateTime.utc(2027, 1, 1, 9),
      );
      memory.addCandidates(
        ['B fact.'],
        targetFile: 'facts-x.md',
        now: DateTime.utc(2027, 1, 1, 10),
      );
      final file = memory.file(candidatesFileName('host1'));
      expect(
        _read(file).split('\n').first,
        '- 2027-01-01T10:00:00.000Z [host1] {session= file=facts-x.md} B fact.',
      );
      expect(_read(file), contains('{session=chat@r1 file=facts.md} A fact.'));
      final entries =
          pom.readMemoryCandidates('q', 'host1')!['entries'] as List;
      expect(entries, hasLength(2));
      memory.removeCandidates((c) => c.text == 'A fact.');
      expect(_read(file), isNot(contains('A fact.')));
      expect(memory.files(), [candidatesFileName('host1')]);
    });

    test('AIBBAS-PRT-19: a review record is written whole and reads back; an '
        'invalid one writes nothing', () {
      final memory = pom.memory('q');
      final record = {
        'unit': 'g1',
        'quest': 'q',
        'round': 1,
        'verdict': 'failed',
        'at': '2027-01-01T09:00:00.000Z',
        'ranges': <Object?>[],
        'checks': [
          {'check': 'tests', 'result': 'failed', 'note': 'a | b'},
        ],
        'findings': [
          {
            'id': 'R1-1',
            'severity': 'blocking',
            'check': 'tests',
            'text': 'A test fails.',
            'change': 'Fix it.',
          },
        ],
      };
      final r = memory.writeReview(record);
      expect(r.ok, isTrue, reason: r.error);
      expect(memory.reviewRounds('g1'), [1]);
      final back = pom.readReviewRecord('q', 'g1', 1)!;
      expect(back.verdict, 'failed');
      expect(back.findings.single.change, 'Fix it.');
      expect(back.checks.firstWhere((c) => c.check == 'tests').note, 'a | b');
      expect(back.checks, hasLength(reviewChecks.length));
      expect(
        memory.writeReview({...record, 'verdict': 'maybe'}).code,
        'invalid',
      );
      expect(memory.reviewRounds('g1'), [1]);
    });
  });

  group('Needs attention', () {
    late AttentionStore store;
    setUp(() => store = pom.attention(p.join(tmp.path, 'attention')));

    test('AIBBAS-PRT-20: the POM\'s store posts for its host; an answer '
        'written reads back and ends a wait', () async {
      final id = store.post(title: 'T', mode: AttentionMode.wait);
      expect(store.item(id)!.source.host, 'host1');
      expect(store.waiting().map((i) => i.id), [id]);
      store.writeAnswer(id, 'keep', window: 'w1');
      expect(store.answerOf(id)!.by.window, 'w1');
      expect(store.waiting(), isEmpty);
      final result = await store.waitForAnswer(id);
      expect(result.outcome, AttentionWaitOutcome.answered);
      expect(
        () => store.writeAnswer('a/b', 'keep', window: 'w1'),
        throwsA(isA<AttentionException>()),
      );
    });

    test('AIBBAS-PRT-21: the read marker moves up only; isNew compares with '
        'it', () {
      expect(store.readSeen(), isNull);
      expect(store.markSeen('2027-01-01T09:00:00.000Z'), isTrue);
      expect(store.markSeen('2026-01-01T09:00:00.000Z'), isFalse);
      expect(store.readSeen(), '2027-01-01T09:00:00.000Z');
      final item = store.item(store.post(title: 'T'))!;
      expect(AttentionStore.isNew(item, store.readSeen()), isTrue);
      expect(AttentionStore.isNew(item, '2999-01-01T00:00:00.000Z'), isFalse);
    });

    test('AIBBAS-PRT-22: exactly one caller claims telling the user', () {
      final id = store.post(title: 'T');
      expect(store.claimNotice(id), isTrue);
      expect(store.claimNotice(id), isFalse);
      expect(store.claimNotice('../x'), isFalse);
    });

    test('AIBBAS-PRT-23: a todo made from an open item is noted once', () {
      final id = store.post(title: 'T');
      expect(store.noteTodo(id, 'q/t1'), isTrue);
      expect(store.noteTodo(id, 'q/t1'), isTrue);
      expect(store.item(id)!.todos, ['q/t1']);
      store.close(id);
      expect(store.noteTodo(id, 'q/t2'), isFalse);
    });

    test(
      'AIBBAS-PRT-24: what is older than 30 days is pruned when listing',
      () {
        final old = store.post(title: 'Old', now: DateTime.utc(2026, 1, 1));
        final fresh = store.post(title: 'Fresh');
        store.writeAnswer(old, 'dismiss', window: 'w', now: DateTime.utc(2026));
        expect(store.list().map((e) => e.item.id), [fresh]);
        expect(store.item(old), isNull);
        expect(store.answerOf(old), isNull);
      },
    );
  });
}
