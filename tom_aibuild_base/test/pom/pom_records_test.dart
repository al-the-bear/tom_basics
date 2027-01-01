/// The POM's records, configuration and journals ([PomRecords]): document
/// edits with their revision check, the quest configuration under the lock
/// protocol and its layers, the append-only journals, the Q&A trail's atomic
/// files and `$schema` line, process ids and positions, memory and reviews.
///
/// Test IDs: AIBBAS-PRR-1..21.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

late Directory tmp;
late String root;
late Pom pom;

void _write(String path, String text) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
}

String _read(String path) => File(path).readAsStringSync();

const _questRecord = '''
# The record.
type: folder # kept
key: QQ
products:
  - id: prod1
    name: Product one
''';

const _questConfig = '''
workspaceFolder: ws
defaultResources:
  - git://github.com/o/r1#a/
  - git://github.com/o/r2#b/
config:
  leases:
    enabled: true
  review:
    setting: review
revisioning_mode: main
''';

HostTrailEntry _turn(String id, String time) => HostTrailEntry.fromJson({
  'id': id,
  'time': time,
  'host': 'host1',
  'session': 'default@default',
  'profile': 'p',
  'model': 'm',
  'prompt': 'Do it.',
  'answer': 'Done.',
});

QaJournalEntry _answer(String id) => QaJournalEntry.fromJson({
  'id': id,
  'kind': 'answer',
  'time': '2027-01-01T09:31:00.000Z',
  'host': 'host1',
  'session': 'default@default',
  'tool': 'tomAi_askUser',
  'title': 'Which way?',
  'questionId': 'q-$id',
  'answer': 'The second.',
  'source': 'vscode',
});

QaTrail _trail({String host = 'host1', String status = 'answered'}) =>
    QaTrail.fromJson({
      'format': 'tom-qa-trail',
      'formatVersion': 1,
      'id': 'q-ask_1',
      'kind': 'question',
      'status': status,
      'quest': 'q',
      'host': host,
      'run': 'default',
      'session': 'default@default',
      'tool': 'tomAi_askUser',
      'time': '2027-01-01T09:30:00.000Z',
      'title': 'Which way — now?',
      'questions': ['One?\n\nTwo lines.'],
    });

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pom_records_');
    root = p.join(tmp.resolveSymbolicLinksSync(), 'root');
    _write(p.join(root, '.tom', 'tom_root.yaml'), 'name: t\n');
    Directory(p.join(root, '_ai')).createSync(recursive: true);
    pom = Pom(aiFolder: p.join(root, '_ai'), root: root, host: 'host1');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('records', () {
    test('AIBBAS-PRR-1: a quest record and its products are read', () {
      _write(pom.questRecordFile('q'), _questRecord);
      final read = pom.readQuestRecord('q');
      expect(read.problems, isEmpty);
      expect(read.record!.key, 'QQ');
      expect(read.revision, textRevision(_questRecord));
      expect([for (final p in pom.questProducts('q')) p.id], ['prod1']);
    });

    test('AIBBAS-PRR-2: a missing record is a problem, never a throw', () {
      final read = pom.readQuestRecord('none');
      expect(read.exists, isFalse);
      expect(read.problems.single.code, 'missing');
      expect(pom.questProducts('none'), isEmpty);
    });

    test('AIBBAS-PRR-3: an edit changes only its line, comments kept', () {
      _write(pom.questRecordFile('q'), _questRecord);
      final result = pom.editQuestRecord('q', [
        YamlDocumentEdit.at('set', '/key', 'QR'),
      ]);
      expect(result.ok, isTrue, reason: result.error);
      expect(
        _read(pom.questRecordFile('q')),
        _questRecord.replaceFirst('key: QQ', 'key: QR'),
      );
    });

    test('AIBBAS-PRR-4: an edit against a stale revision is refused', () {
      _write(pom.questRecordFile('q'), _questRecord);
      final stale = pom.readQuestRecord('q').revision;
      _write(pom.questRecordFile('q'), '$_questRecord# later\n');
      final result = pom.editQuestRecord('q', [
        YamlDocumentEdit.at('set', '/key', 'QR'),
      ], expectedRevision: stale);
      expect(result.ok, isFalse);
      expect(result.code, 'changed');
      expect(_read(pom.questRecordFile('q')), endsWith('# later\n'));
    });

    test('AIBBAS-PRR-5: an edit the class refuses writes nothing', () {
      _write(pom.questRecordFile('q'), _questRecord);
      final result = pom.editQuestRecord('q', [
        YamlDocumentEdit.at('set', '/type', 'no-such-type'),
      ]);
      expect(result.ok, isFalse);
      expect(result.code, 'invalid');
      expect(result.pointer, '/type');
      expect(_read(pom.questRecordFile('q')), _questRecord);
    });

    test(
      'AIBBAS-PRR-6: the short description and document header edit only their lines',
      () {
        _write(
          pom.shortDescriptionFile('q'),
          '# Quest (`q`)\n\nWhat it is.\n\n**State:** active\n\nMore text.\n',
        );
        final r = pom.editShortDescription('q', [
          YamlDocumentEdit.at('set', '/state', 'paused'),
        ]);
        expect(r.ok, isTrue, reason: r.error);
        expect(
          _read(pom.shortDescriptionFile('q')),
          '# Quest (`q`)\n\nWhat it is.\n\n**State:** paused\n\nMore text.\n',
        );
        _write(pom.questDocumentFile('q', 'notes'), '# Notes\n\nBody.\n');
        final h = pom.editDocumentHeader('q', 'notes', [
          YamlDocumentEdit.at('set', '/title', 'Notes of q'),
        ]);
        expect(h.ok, isTrue, reason: h.error);
        expect(
          _read(pom.questDocumentFile('q', 'notes')),
          '# Notes of q\n\nBody.\n',
        );
        expect(
          pom.readDocumentHeader('q', 'notes').record!.title,
          'Notes of q',
        );
      },
    );

    test(
      'AIBBAS-PRR-7: the workspace aspects lie in the Tom root, not in _ai',
      () {
        expect(
          pom.workspaceAspectsFile,
          p.join(root, 'workspace_aspects.yaml'),
        );
      },
    );
  });

  group('processes', () {
    test('AIBBAS-PRR-8: process ids are the folders holding a definition', () {
      _write(pom.processFile('b_proc'), 'x: 1\n');
      _write(pom.processFile('a_proc'), 'x: 1\n');
      Directory(p.join(pom.aiFolder, 'processes', 'empty')).createSync();
      expect(pom.processIds(), ['a_proc', 'b_proc']);
    });

    test(
      'AIBBAS-PRR-9: a todo\'s process positions are read, through a reference entry',
      () {
        _write(
          p.join(pom.aiFolder, 'quests', 'q', 'todos.q.todo.yaml'),
          'quest: q\ntodos:\n'
          '  - id: t1\n    title: T\n    status: in-progress\n'
          '    processes:\n'
          '      - process: p\n        run: r1\n'
          '        position: {phase: ph1, step: s1}\n'
          '  - id: ptr\n    ref: q2/t2\n',
        );
        _write(
          p.join(pom.aiFolder, 'quests', 'q2', 'todos.q2.todo.yaml'),
          'quest: q2\ntodos:\n'
          '  - id: t2\n    title: T2\n    status: in-progress\n'
          '    processes:\n'
          '      - process: p2\n        run: r2\n'
          '        position: {phase: x, step: y}\n',
        );
        expect(
          [for (final e in pom.processPositions('q', 't1')) e.process],
          ['p'],
        );
        expect(
          [for (final e in pom.processPositions('q', 'ptr')) e.process],
          ['p2'],
        );
        expect(pom.processPositions('q', 'none'), isEmpty);
      },
    );
  });

  group('quest configuration', () {
    test(
      'AIBBAS-PRR-10: an edit runs under the lock and leaves no lock behind',
      () {
        _write(pom.questConfigFile('q'), _questConfig);
        final r = pom.editQuestConfig('q', [
          YamlDocumentEdit.at('set', '/revisioning_mode', 'releasebranch-free'),
        ]);
        expect(r.ok, isTrue, reason: r.error);
        expect(
          _read(pom.questConfigFile('q')),
          contains('revisioning_mode: releasebranch-free'),
        );
        expect(
          File(lockFileOf(pom.questConfigFile('q'))).existsSync(),
          isFalse,
        );
      },
    );

    test('AIBBAS-PRR-11: a fresh lock of another writer refuses the edit', () {
      _write(pom.questConfigFile('q'), _questConfig);
      final release = acquireFileLock(
        realTargetOf(pom.questConfigFile('q')),
        host: 'other',
      );
      try {
        final r = pom.editQuestConfig('q', [
          YamlDocumentEdit.at('set', '/revisioning_mode', 'releasebranch-free'),
        ], lockWait: const Duration(milliseconds: 200));
        expect(r.ok, isFalse);
        expect(r.code, 'locked');
        expect(_read(pom.questConfigFile('q')), _questConfig);
      } finally {
        release();
      }
    });

    test('AIBBAS-PRR-12: a stale lock is taken over', () {
      _write(pom.questConfigFile('q'), _questConfig);
      final lock = File(lockFileOf(realTargetOf(pom.questConfigFile('q'))))
        ..writeAsStringSync(
          jsonEncode({'pid': 1, 'host': 'gone', 'token': 'x'}),
        );
      lock.setLastModifiedSync(
        DateTime.now().subtract(const Duration(minutes: 1)),
      );
      final r = pom.editQuestConfig('q', [
        YamlDocumentEdit.at('set', '/revisioning_mode', 'releasebranch-free'),
      ]);
      expect(r.ok, isTrue, reason: r.error);
      expect(lock.existsSync(), isFalse);
    });

    test(
      'AIBBAS-PRR-13: a missing host file is created; the layers overlay',
      () {
        _write(pom.questConfigFile('q'), _questConfig);
        final set = pom.setQuestConfigKey(
          'q',
          ['review', 'setting'],
          'no_review',
          inHostFile: true,
        );
        expect(set.ok, isTrue, reason: set.error);
        expect(File(pom.hostConfigFile('q')).existsSync(), isTrue);
        final layers = pom.readQuestConfigLayers('q');
        expect(layers.overlay, {
          'leases': {'enabled': true},
          'review': {'setting': 'no_review'},
        });
      },
    );

    test('AIBBAS-PRR-14: removing a key that is not there is done already', () {
      _write(pom.questConfigFile('q'), _questConfig);
      final r = pom.setQuestConfigKey('q', ['nothing', 'here'], null);
      expect(r.ok, isTrue, reason: r.error);
      expect(_read(pom.questConfigFile('q')), _questConfig);
      final removed = pom.setQuestConfigKey('q', ['review'], null);
      expect(removed.ok, isTrue, reason: removed.error);
      expect(_read(pom.questConfigFile('q')), isNot(contains('review')));
    });

    test(
      'AIBBAS-PRR-15: the config edit writes through a link to its real file',
      () {
        final real = p.join(root, 'elsewhere', 'extension_config.q.yaml');
        _write(real, _questConfig);
        Directory(
          p.dirname(pom.questConfigFile('q')),
        ).createSync(recursive: true);
        Link(pom.questConfigFile('q')).createSync(real);
        final r = pom.editQuestConfig('q', [
          YamlDocumentEdit.at('set', '/revisioning_mode', 'releasebranch-free'),
        ]);
        expect(r.ok, isTrue, reason: r.error);
        expect(FileSystemEntity.isLinkSync(pom.questConfigFile('q')), isTrue);
        expect(_read(real), contains('releasebranch-free'));
      },
    );
  });

  group('journals', () {
    test(
      'AIBBAS-PRR-16: the host trail is appended, the earlier turns byte for byte',
      () {
        pom.appendHostTrail(
          'q',
          _turn('0a1b2c3d_4e5f6071', '2027-01-01T09:00:00.000Z'),
        );
        final file = p.join(
          pom.questFolderOf('q'),
          'history',
          'trail.host1.md',
        );
        final first = _read(file);
        pom.appendHostTrail(
          'q',
          _turn('1a2b3c4d_5e6f7081', '2027-01-01T09:10:00.000Z'),
        );
        expect(_read(file), startsWith(first));
        final entries = pom.readHostTrail('q', 'host1')!['entries'] as List;
        expect(entries, hasLength(2));
      },
    );

    test(
      'AIBBAS-PRR-17: the Q&A journal gets its header once, then entries appended',
      () {
        pom.appendQaJournal('q', [_answer('a1')]);
        final file = p.join(pom.questFolderOf('q'), 'qa.host1.q.md');
        final first = _read(file);
        pom.appendQaJournal('q', [_answer('a2')]);
        expect(_read(file), startsWith(first));
        expect(
          pom.readQaJournal('q', 'host1')!['entries'] as List,
          hasLength(2),
        );
      },
    );

    test(
      'AIBBAS-PRR-18: the Q&A trail writes one file per entry, never over another',
      () {
        final a = pom.writeQuestQaTrail('q', _trail());
        final b = pom.writeQuestQaTrail('q', _trail());
        expect(a, isNot(b));
        expect(p.basename(b), endsWith('-2.qa.yaml'));
        expect(pom.readQuestQaTrail('q'), hasLength(2));
      },
    );

    test(
      'AIBBAS-PRR-19: the schema line names the Tom root from the real folder',
      () {
        // `_ai` mounted through a link, as a workspace folder mounts it.
        final linked = p.join(
          tmp.resolveSymbolicLinksSync(),
          'ws',
          'deep',
          '_ai',
        );
        Directory(p.dirname(linked)).createSync(recursive: true);
        Link(linked).createSync(pom.aiFolder);
        final viaLink = Pom(aiFolder: linked, root: root, host: 'host1');
        final file = viaLink.writeQuestQaTrail('q', _trail());
        final head = _read(file).split('\n').first;
        expect(
          head,
          r'# yaml-language-server: $schema=../../../../.tom/json-schema/ai/qa-trail.schema.json',
        );
        // No Tom root above: no line.
        final bare = Directory(
          p.join(tmp.path, 'bare', 'quests', 'q', 'question_and_answers'),
        )..createSync(recursive: true);
        expect(qaTrailSchemaLine(bare.path), isNull);
      },
    );

    test(
      'AIBBAS-PRR-20: a trail record is updated only by the host that wrote it',
      () {
        final file = pom.writeQuestQaTrail('q', _trail());
        pom.updateQuestQaTrail(file, _trail(status: 'closed'));
        expect(readQaTrailFile(file).status, 'closed');
        expect(
          renderQaTrail(_trail(), schemaLine: '# kept').split('\n').first,
          '# kept',
        );
        expect(
          () => pom.updateQuestQaTrail(file, _trail(host: 'host2')),
          throwsA(
            isA<PomReadException>().having((e) => e.code, 'code', 'host'),
          ),
        );
      },
    );
  });

  group('the YAML edit and comments', () {
    String rm(String text, List<Object> path) =>
        editYamlDocument(text, [YamlDocumentEdit('remove', path)]);

    test('AIBBAS-PRR-21: a removed node takes its attached comments; a '
        'separated one stays, at a removed key\'s block head at the key\'s '
        'column (as tom_aiom_ts_api, YE-11, -12, -14)', () {
      const record =
          'type: folder\n# The products below.\nproducts:\n'
          '  - id: q5_a\n    name: Q5 A\n  # the second\n'
          '  - id: q5_b\n    name: Q5 B\nkey: Q5\n';
      final once = rm(record, ['products', 1]);
      expect(
        once,
        'type: folder\n# The products below.\nproducts:\n'
        '  - id: q5_a\n    name: Q5 A\nkey: Q5\n',
        reason: 'the item with its attached comment',
      );
      expect(
        rm(once, ['products']),
        'type: folder\nkey: Q5\n',
        reason: 'the key with the comment above it',
      );
      expect(
        rm(
          'type: folder\nproducts:\n  - id: a\n  # about the rest\n\n'
          '  # the second\n  - id: b\n  - id: c\n',
          ['products', 1],
        ),
        'type: folder\nproducts:\n  - id: a\n  # about the rest\n\n'
        '  - id: c\n',
        reason: 'a comment separated by a blank line stays',
      );
      expect(
        rm(
          '# yaml-language-server: \$schema=x\nproducts:\n  - id: a\n'
          'key: K\n',
          ['products'],
        ),
        '# yaml-language-server: \$schema=x\nkey: K\n',
        reason: 'the file\'s leading comment block stays',
      );
      expect(
        rm(
          'type: folder\nproducts:\n  # stays\n\n  - id: q5_a\n'
          '    name: Q5 A\nkey: Q5\n',
          ['products'],
        ),
        'type: folder\n# stays\n\nkey: Q5\n',
        reason: 'main\'s qrecfmt2: where the list was',
      );
      expect(
        rm(
          'type: folder\nproducts:\n  # a\n\n  # b\n\n  # c\n  - id: q5_a\n'
          'key: Q5\n',
          ['products'],
        ),
        'type: folder\n# a\n\n# b\n\nkey: Q5\n',
      );
      expect(
        rm('root:\n  inner:\n    # kept\n\n    a: 1\n  other: 2\n', [
          'root',
          'inner',
        ]),
        'root:\n  # kept\n\n  other: 2\n',
      );
    });
  });
}
