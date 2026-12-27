/// Tests of `ai.claims`, the port of `_ai/schemas/todo_claims.py` (pass 3 of
/// the guard: the `ACTIVE SET` header claims, the stale in-progress claim and
/// the `--fix` repair `repairHeader`).
///
/// Ports `_ai/schemas/test_todo_claims_stale.py` (TCL-1..7) and every
/// `claims_*` case of `_ai/schemas/test_todo_schema_guard.py` (TCL-8..32),
/// plus the port's own decisions (TCL-33..39).
///
/// Test IDs: AIBBAS-TCL-1..39.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/corpus.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_claims.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';
import 'package:tom_aibuild_base/src/config/checks_config.dart';

// --- test_todo_claims_stale.py ----------------------------------------------

List<String?> staleIds(
  Map<String, Object?> todo, [
  String path = '_ai/quests/q/todos.q.todo.yaml',
]) {
  final findings = <AiFinding>[];
  checkStaleInProgress(path, {
    'updated': '2026-12-16',
    'todos': [todo],
  }, findings);
  return [
    for (final f in findings)
      if (f.kind == 'claim-stale-in-progress') f.todoId,
  ];
}

const old = {'id': 't1', 'status': 'in-progress', 'updated': '2026-12-11'};
const running = {
  'process': 'p',
  'position': {
    'levels': [
      {'process': 'p', 'phase': 'a', 'step': 's', 'completed': false},
    ],
  },
};
const done = {
  'process': 'p',
  'position': {
    'levels': [
      {'process': 'p', 'phase': 'a', 'step': 's', 'completed': true},
    ],
  },
};

// --- test_todo_schema_guard.py, the claims fixture ---------------------------

String claimsFile(String header) =>
    '''
quest: demo
created: 2026-08-01
updated: 2026-08-03
$header
todos:
  - id: alpha1_ahcs-first
    description: open
    status: not-started
  - id: alpha2_ahcs-second
    description: open
    status: not-started
  - id: beta1_ahcs-third
    description: open
    status: blocked
  - id: gone1_ahcs-done
    description: finished, and therefore not part of the active set
    status: completed
''';

const goodHeader = '''
# HISTORY: earlier waves are archived. This paragraph is not a claim and must
# not be read as one.
#
# ACTIVE SET: 3 todos in two independent series, each self-contained, so no
# companion note is needed. Everything still open is a fix or a
# DECISION — no wave-scale implementation series remains.
#   alpha1..alpha2 — what the first audit produced. These name consequences of
#                    a substrate defect, so the substrate fix lands first, and
#                    every one of those has now landed.
#   beta1          — a decision the second wave produced.
#
# beta1 is the ONLY blocked id.
#
# Complete and fully archived:
#   gone1..gone9   — the first wave, archived in full.
#   older1..older4 — the second, likewise. This roll-call is styled exactly
#                    like the enumeration above it, on purpose: the only thing
#                    separating them is the blank comment line, so a fixture
#                    that did not repeat the style would leave the bound
#                    untested.''';

const demoPath = '_ai/quests/demo/todos.demo.todo.yaml';

Map<String, Object?> load(String text) =>
    Map.of(parseTodoYaml(text)! as Map<String, Object?>);

List<AiFinding> claimsOf(String header, {List<Object?>? todos}) {
  final text = claimsFile(header);
  final data = load(text);
  if (todos != null) data['todos'] = todos;
  return checkClaimsCorpus({demoPath: text}, {demoPath: data});
}

List<String> kinds(List<AiFinding> findings) => [
  for (final f in findings) f.kind,
];

(String, List<String>) repair(String header, {List<Object?>? todos}) {
  final text = claimsFile(header);
  final data = load(text);
  if (todos != null) data['todos'] = todos;
  return repairHeader(text, data);
}

Map<String, Object?> todo(String id, String status, [String d = 'o']) => {
  'id': id,
  'description': d,
  'status': status,
};

String phaseGroupFile(String header) =>
    '''
quest: demo
created: 2026-08-01
updated: 2026-08-03
$header
todos:
  - id: 03a_woneb1_ahcs-first
    description: open
    status: not-started
  - id: 05d_woneb11_ahcs-second
    description: open
    status: not-started
  - id: 05d_woneb12_ahcs-third
    description: open
    status: not-started
  - id: 06_ahcs-fourth
    description: open
    status: not-started
  - id: 05d_woneb10_ahcs-done
    description: finished, and therefore not part of the active set
    status: completed
''';

const phaseGroupHeader = '''
# ACTIVE SET: 4 todos in two independent series, each self-contained.
#   03a, 06                  — wave 1b, the groups taken whole.
#   05d_woneb11..05d_woneb12 — the fixes inside phase group 05d, listed by
#                              stem because the stems carry the meaning.
#   2026 — the year the phase groups were introduced; prose at the entry
#          column, not a series.
#
# NOTHING IS BLOCKED.''';

const drainedHeader = '''
# HISTORY: earlier waves are archived. This paragraph is not a claim and must
# not be read as one.
#
# ACTIVE SET: 0 todos in zero independent series. Every series the audits
# raised has landed; the next wave opens by writing its enumeration here.
#
# Complete and fully archived:
#   gone1..gone9   — the first wave, archived in full.''';

final driftedHeader = goodHeader
    .replaceAll('beta1 is the ONLY', 'alpha1 is the ONLY')
    .replaceAll('3 todos', '4 todos')
    .replaceAll('two independent', 'three independent')
    .replaceAll('alpha1..alpha2 —', 'alpha1..alpha9 —')
    .replaceAll('  beta1          —', '  beta1, beta5   —');

String splitSeriesFile(String header) =>
    '''
quest: demo
created: 2026-08-01
updated: 2026-08-03
$header
todos:
  - id: alpha1_ahcs-one
    description: open
    status: not-started
  - id: alpha2_ahcs-two
    description: open
    status: not-started
  - id: alpha5_ahcs-five
    description: open
    status: not-started
  - id: alpha6_ahcs-six
    description: open
    status: not-started
  - id: beta1_ahcs-seven
    description: open
    status: not-started
''';

(String, List<String>) repairSplit(String header, {List<Object?>? todos}) {
  final text = splitSeriesFile(header);
  final data = load(text);
  if (todos != null) data['todos'] = todos;
  return repairHeader(text, data);
}

/// The repaired block's entry lines, asked of the engine that defines them.
List<String> entryLines(String text) {
  final bodies = [
    for (final ln in text.split('\n'))
      if (ln.startsWith('#')) ln.replaceFirst(RegExp('^#+'), ''),
  ];
  return [for (final e in seriesEntries(bodies)) bodies[e.position].trim()];
}

String? findTomRoot() {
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

/// `LIVE_HEADER_KNOWN_NOTES`: empty, and that is the assertion.
const liveHeaderKnownNotes = <String>[];
final liveNoteSeries = RegExp(r'(?<=\bseries )[a-z][a-z0-9]*');

void main() {
  group('check_stale_in_progress (test_todo_claims_stale.py)', () {
    test('AIBBAS-TCL-1: an in-progress todo older than its file is named', () {
      expect(staleIds(old), ['t1']);
    });

    test('AIBBAS-TCL-2: one updated with the file is not', () {
      expect(staleIds({...old, 'updated': '2026-12-16'}), isEmpty);
    });

    test('AIBBAS-TCL-3: a todo a running process holds is not named', () {
      expect(
        staleIds({
          ...old,
          'processes': [running],
        }),
        isEmpty,
      );
    });

    test('AIBBAS-TCL-4: once the process completed the mark is the todo\'s '
        'again', () {
      expect(
        staleIds({
          ...old,
          'processes': [done],
        }),
        ['t1'],
      );
    });

    test('AIBBAS-TCL-5: a state-only process entry holds it', () {
      expect(
        staleIds({
          ...old,
          'processes': [
            {'process': 'flow', 'status': 'open'},
          ],
        }),
        isEmpty,
      );
    });

    test('AIBBAS-TCL-6: a todo in a -deleted sibling is on no board', () {
      expect(staleIds(old, '_ai/quests/q/todos-deleted.q.todo.yaml'), isEmpty);
    });

    test('AIBBAS-TCL-7: a todo in an -archived sibling is on no board', () {
      expect(staleIds(old, '_ai/quests/q/todos-archived.q.todo.yaml'), isEmpty);
    });
  });

  group('claims pass (test_todo_schema_guard.py)', () {
    test('AIBBAS-TCL-8: claims_correct_header_passes', () {
      expect(claimsOf(goodHeader), isEmpty);
    });

    test('AIBBAS-TCL-9: claims_count_mismatch', () {
      final findings = claimsOf(goodHeader.replaceAll('3 todos', '4 todos'));
      expect(kinds(findings), ['claim-count']);
      expect(findings.first.detail, contains('the file has 3'));
    });

    test('AIBBAS-TCL-10: claims_series_count_mismatch', () {
      final findings = claimsOf(
        goodHeader.replaceAll('two independent', 'three independent'),
      );
      expect(kinds(findings), ['claim-series-count']);
      expect(findings.first.detail, contains('enumerates 2'));
    });

    test('AIBBAS-TCL-11: claims_prose_is_not_a_series_entry', () {
      String seriesOf(String header) {
        final claims = parseHeader(claimsFile(header))!;
        expect(claims.readable, isTrue, reason: header);
        return '${claims.seriesCount} ${claims.seriesIds!.toList()..sort()}';
      }

      const stems = '(2, 2) [alpha1, alpha2, beta1]';
      expect(seriesOf(goodHeader), stems);
      expect(goodHeader, contains('# DECISION —'));

      final lowercase = goodHeader.replaceAll('# DECISION —', '# decision —');
      expect(seriesOf(lowercase), stems);

      final continued = goodHeader.replaceAll(
        '#                    a substrate defect, so the substrate fix',
        '#                    really — a substrate defect, so the fix',
      );
      expect(continued, isNot(goodHeader));
      expect(seriesOf(continued), stems);

      for (final header in [goodHeader, lowercase, continued]) {
        expect(claimsOf(header), isEmpty, reason: header);
      }
    });

    test('AIBBAS-TCL-12: claims_series_set_mismatch', () {
      final findings = claimsOf(
        goodHeader.replaceAll('  beta1          —', '  gamma1         —'),
      );
      expect(kinds(findings), ['claim-series-set']);
      expect(findings.first.detail, contains('open but unlisted beta1'));
      expect(findings.first.detail, contains('listed but nothing open gamma1'));
    });

    test('AIBBAS-TCL-13: claims_blocked_mismatch', () {
      var findings = claimsOf(
        goodHeader.replaceAll(
          'beta1 is the ONLY blocked id',
          'NOTHING IS BLOCKED',
        ),
      );
      expect(kinds(findings), ['claim-blocked']);
      expect(findings.first.detail, contains('actually blocked beta1'));

      findings = claimsOf(
        goodHeader.replaceAll(
          'beta1 is the ONLY blocked id',
          'alpha1 is the ONLY blocked id',
        ),
      );
      expect(kinds(findings), ['claim-blocked']);

      final byEdge = [
        todo('alpha1_ahcs-first', 'not-started'),
        todo('alpha2_ahcs-second', 'not-started'),
        {
          ...todo('beta1_ahcs-third', 'not-started'),
          'blocked_by': ['alpha1_ahcs-first'],
        },
      ];
      expect(claimsOf(goodHeader, todos: byEdge), isEmpty);
    });

    test('AIBBAS-TCL-14: claims_blocked_accepts_stem_or_full_id', () {
      expect(
        claimsOf(
          goodHeader.replaceAll(
            'beta1 is the ONLY',
            'beta1_ahcs-third is the ONLY',
          ),
        ),
        isEmpty,
      );
    });

    test('AIBBAS-TCL-15: claims_no_header_is_silent', () {
      expect(
        claimsOf('# just an ordinary comment, asserting nothing'),
        isEmpty,
      );
    });

    test('AIBBAS-TCL-16: claims_unreadable_anchor_is_a_finding', () {
      for (final header in [
        '# ACTIVE SET: a handful of todos in several independent series.\n'
            '#   alpha1..alpha2 — the first series.',
        '# ACTIVE SET: 3 todos in thirty independent series.\n'
            '#   alpha1..alpha2 — the first series.',
        '# ACTIVE SET: 3 todos in two independent series: the alpha pair and\n'
            '# beta1, written as a sentence rather than an enumeration.',
      ]) {
        expect(kinds(claimsOf(header)), ['no-checkable-claim'], reason: header);
      }
    });

    test('AIBBAS-TCL-17: claims_anchor_reads_and_writes_the_singular', () {
      final one = [todo('alpha1_ahcs-first', 'not-started', 'open')];
      final singular = goodHeader
          .replaceAll('3 todos in two independent', '1 todo in one independent')
          .replaceAll('#   alpha1..alpha2 —', '#   alpha1        —')
          .replaceAll(
            '#   beta1          — a decision the second wave produced.\n',
            '',
          )
          .replaceAll(
            '# beta1 is the ONLY blocked id.',
            '# Nothing is blocked.',
          );

      expect(claimsOf(singular, todos: one), isEmpty);

      var (text, _) = repair(
        singular.replaceAll('1 todo in', '4 todos in'),
        todos: one,
      );
      expect(text, contains('ACTIVE SET: 1 todo in'));
      expect(text, isNot(contains('1 todos')));

      final four = [
        for (var n = 1; n <= 4; n++) {...one.first, 'id': 'alpha${n}_ahcs-x'},
      ];
      (text, _) = repair(singular, todos: four);
      expect(text, contains('ACTIVE SET: 4 todos in'));
    });

    test('AIBBAS-TCL-18: claims_anchor_reads_and_writes_the_drained_set', () {
      final archived = [todo('gone1_ahcs-done', 'completed', 'finished')];

      expect(claimsOf(drainedHeader, todos: archived), isEmpty);

      final digits = drainedHeader.replaceAll(
        'in zero independent',
        'in 0 independent',
      );
      expect(claimsOf(digits, todos: archived), isEmpty);

      final stillOpen = [
        ...archived,
        todo('alpha1_ahcs-first', 'not-started', 'open'),
      ];
      expect(kinds(claimsOf(drainedHeader, todos: stillOpen))..sort(), [
        'claim-count',
        'claim-series-set',
      ]);

      expect(
        kinds(
          claimsOf(
            drainedHeader.replaceAll(
              'in zero independent',
              'in two independent',
            ),
            todos: archived,
          ),
        ),
        ['no-checkable-claim'],
      );

      final (text, notes) = repair(
        drainedHeader.replaceAll('ACTIVE SET: 0 todos', 'ACTIVE SET: 3 todos'),
        todos: archived,
      );
      expect(text, contains('ACTIVE SET: 0 todos in zero independent series'));
      expect(notes, isEmpty);
    });

    test('AIBBAS-TCL-19: claims_stale_in_progress', () {
      final fresh = {
        'id': 'prog1',
        'description': 'genuinely being worked on',
        'status': 'in-progress',
        'updated': '2026-08-03',
      };
      final stale = {
        ...fresh,
        'id': 'prog2',
        'description': 'claimed since July',
        'updated': '2026-07-01',
      };
      final undated = {
        'id': 'prog3',
        'description': 'old dialect, no updated field',
        'status': 'in-progress',
      };
      final findings = claimsOf(goodHeader, todos: [fresh, stale, undated]);
      expect(
        [
          for (final f in findings)
            if (f.kind == 'claim-stale-in-progress') (f.kind, f.todoId),
        ],
        [('claim-stale-in-progress', 'prog2')],
      );
    });

    test('AIBBAS-TCL-20: claims_parser_units', () {
      expect(expandIds('qrc1..qrc7'), [for (var n = 1; n <= 7; n++) 'qrc$n']);
      expect(expandIds('qr9, qr10'), ['qr9', 'qr10']);
      expect(expandIds('speccond1'), ['speccond1']);
      expect(expandIds('qrc1..csre4'), ['qrc1', 'csre4']);
      expect(expandIds('qrc7..qrc1'), ['qrc7', 'qrc1']);

      expect(
        headerLines(
          '# a file-level claim\n'
          'quest: demo\n'
          'todos:\n'
          '  # an annotation on the todo below, not a claim about the file\n'
          '  - id: x\n',
        ),
        [' a file-level claim'],
      );

      expect(baseId('qrc1_ahbt-nullable-slot'), 'qrc1');
      expect(baseId('speccond1'), 'speccond1');
    });

    test('AIBBAS-TCL-21: claims_phase_group_series_pass', () {
      final text = phaseGroupFile(phaseGroupHeader);
      final data = load(text);
      expect(
        checkClaimsCorpus({'t.todo.yaml': text}, {'t.todo.yaml': data}),
        isEmpty,
      );
      expect(parseHeader(text)!.seriesIds, {'03a', '06', '05d'});
      final (repaired, notes) = repairHeader(text, data);
      expect(repaired, text);
      expect(notes, isEmpty);
    });

    test('AIBBAS-TCL-22: claims_year_line_stays_prose', () {
      final text = phaseGroupFile(phaseGroupHeader);
      final bodies = [
        for (final ln in text.split('\n'))
          if (ln.startsWith('#')) ln.replaceFirst(RegExp('^#+'), ''),
      ];
      final entries = [
        for (final e in seriesEntries(bodies)) bodies[e.position].trim(),
      ];
      expect(entries, hasLength(2));
      expect(entries.any((e) => e.startsWith('2026')), isFalse);
      expect(seriesEntryMatches('   2026 — a year'), isFalse);
      expect(seriesEntryMatches('   1. a numbered item — x'), isFalse);
    });
  });

  group('claims repair (test_todo_schema_guard.py)', () {
    test('AIBBAS-TCL-23: claims_repair_round_trip', () {
      expect(driftedHeader, isNot(goodHeader));
      final (text, notes) = repair(driftedHeader);
      expect(notes, isEmpty);
      expect(text, claimsFile(goodHeader));
      expect(
        checkClaimsCorpus({'t.todo.yaml': text}, {'t.todo.yaml': load(text)}),
        isEmpty,
      );
    });

    test('AIBBAS-TCL-24: claims_fix_cannot_write_a_series_word_from_a_'
        'misparse', () {
      final drifted = goodHeader.replaceAll(
        'two independent',
        'three independent',
      );
      final (text, notes) = repair(drifted);
      expect(notes, isEmpty);
      expect(text, claimsFile(goodHeader));
      expect(parseHeader(text)!.seriesCount, (2, 2));
    });

    test('AIBBAS-TCL-25: claims_repair_is_idempotent_on_a_correct_header', () {
      final (text, notes) = repair(goodHeader);
      expect(text, claimsFile(goodHeader));
      expect(notes, isEmpty);
    });

    test('AIBBAS-TCL-26: claims_repair_reports_what_it_cannot_author', () {
      final vanished = goodHeader.replaceAll(
        '  beta1          —',
        '  gamma1         —',
      );
      var (text, notes) = repair(vanished);
      expect(text, claimsFile(vanished));
      expect(notes, hasLength(2));
      final joined = notes.join(' ');
      expect(joined, allOf(contains('beta'), contains('gamma')));

      final both = vanished.replaceAll('3 todos', '9 todos');
      (text, notes) = repair(both);
      expect(text, contains('ACTIVE SET: 3 todos'));
      expect(text, contains('  gamma1         —'));
      expect(notes, hasLength(2));
    });

    test('AIBBAS-TCL-27: claims_repair_leaves_the_blocked_sentence_when_its_'
        'FORM_changes', () {
      final unblocked = [
        todo('alpha1_ahcs-first', 'not-started'),
        todo('alpha2_ahcs-second', 'not-started'),
        todo('beta1_ahcs-third', 'not-started'),
      ];
      var (text, notes) = repair(goodHeader, todos: unblocked);
      expect(text, contains('beta1 is the ONLY blocked id'));
      expect(notes.any((n) => n.contains('form')), isTrue);

      final two = [
        for (final t in unblocked) {...t, 'status': 'blocked'},
      ];
      (text, notes) = repair(goodHeader, todos: two);
      expect(text, contains('beta1 is the ONLY blocked id'));
      expect(notes.any((n) => n.contains('form')), isTrue);
    });

    group('AIBBAS-TCL-28: claims_fix_is_explicit_never_automatic', () {
      late Directory tmp;
      setUp(() {
        tmp = Directory.systemTemp.createTempSync('aibb_tcl_');
        forgetCorpusCaches();
      });
      tearDown(() {
        forgetCorpusCaches();
        tmp.deleteSync(recursive: true);
      });

      test('AIBBAS-TCL-28: the rule reports the drift and never writes; the '
          'repair is a separate, pure call', () async {
        final root = tmp.path;
        final target = File(
          p.join(root, '_ai', 'quests', 'demo', 'todos.demo.todo.yaml'),
        )..parent.createSync(recursive: true);
        final drifted = claimsFile(driftedHeader);
        target.writeAsStringSync(drifted);

        final findings = await const AiClaimsRule().check(
          RuleContext(
            scope: const RuleScope(RuleRunClass.repository, '_ai'),
            parameters: const {},
            snapshot: ScopeSnapshot(
              tomRoot: root,
              scopePath: '_ai',
              files: const [],
            ),
          ),
        );
        expect(target.readAsStringSync(), drifted);
        expect([
          for (final f in findings) f.code,
        ], contains('ai.claims.claim-count'));
        expect(findings.first.file, demoPath);

        final (fixed, notes) = repairHeader(drifted, load(drifted));
        expect(fixed, claimsFile(goodHeader));
        expect(notes, isEmpty);
        expect(target.readAsStringSync(), drifted);
      });

      test('AIBBAS-TCL-39: the rule\'s fix writes the repaired header, the '
          'check after it is clean, and a declined claim is a note '
          '[2026-12-27]', () async {
        final root = tmp.path;
        final target = File(
          p.join(root, '_ai', 'quests', 'demo', 'todos.demo.todo.yaml'),
        )..parent.createSync(recursive: true);
        target.writeAsStringSync(claimsFile(driftedHeader));
        final big = File(
          p.join(root, '_ai', 'quests', 'big', 'todos.big.todo.yaml'),
        )..parent.createSync(recursive: true);
        final entries = [
          for (var n = 1; n <= 21; n++) '#   s${n}x$n — series $n.',
        ].join('\n');
        big.writeAsStringSync(
          'quest: big\n'
          '# ACTIVE SET: 21 todos in twenty independent series.\n$entries\n'
          'todos:\n'
          '${[for (var n = 1; n <= 21; n++) '  - id: s${n}x$n\n    description: o\n    status: not-started\n'].join()}',
        );
        final context = RuleContext(
          scope: const RuleScope(RuleRunClass.repository, '_ai'),
          parameters: const {},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: '_ai',
            files: const [],
          ),
        );
        const rule = AiClaimsRule();
        expect(rule.fixes, isTrue);
        final result = await rule.fix(context);
        expect(result.written, contains(demoPath));
        expect(target.readAsStringSync(), claimsFile(goodHeader));
        expect(result.notes, [
          contains(
            '_ai/quests/big/todos.big.todo.yaml: 21 series is past the '
            'numbers this header spells out, so the word was left as '
            "'twenty'",
          ),
        ]);
        final after = await rule.check(context);
        expect([
          for (final f in after)
            if (f.file == demoPath) f.code,
        ], isEmpty);
        // A second fix writes nothing more for the repaired file.
        final again = await rule.fix(context);
        expect(again.written, isNot(contains(demoPath)));
      });
    });

    test('AIBBAS-TCL-29: claims_repair_partitions_a_stem_named_by_two_'
        'entries', () {
      const header = '''
# ACTIVE SET: 5 todos in three independent series, each self-contained.
#   alpha1..alpha2 — what the first pass found.
#   alpha5         — what the second pass found, which is a different kind of
#                    finding and keeps its own entry for that reason.
#   beta1          — unrelated, and here to prove the parts stay separate.
#
# NOTHING IS BLOCKED.''';
      final (text, notes) = repairSplit(header);
      expect(notes, isEmpty);
      final body = entryLines(text);
      expect(body[0], startsWith('alpha1..alpha2 '));
      expect(body[1], startsWith('alpha5, alpha6 '));
      expect(body[2], startsWith('beta1 '));
      expect(
        checkClaimsCorpus({'t.todo.yaml': text}, {'t.todo.yaml': load(text)}),
        isEmpty,
      );
    });

    test('AIBBAS-TCL-30: claims_repair_attributes_a_number_below_every_range_'
        'to_the_first_entry', () {
      const header = '''
# ACTIVE SET: 5 todos in three independent series, each self-contained.
#   alpha2..alpha3 — the first grouping, which does not start at one.
#   alpha6         — the second.
#   beta1          — unrelated.
#
# NOTHING IS BLOCKED.''';
      final (text, notes) = repairSplit(
        header,
        todos: [
          todo('alpha1_ahcs-one', 'not-started', 'open'),
          todo('alpha2_ahcs-two', 'not-started', 'open'),
          todo('alpha3_ahcs-three', 'not-started', 'open'),
          todo('alpha6_ahcs-six', 'not-started', 'open'),
          todo('beta1_ahcs-b', 'not-started', 'open'),
        ],
      );
      expect(notes, isEmpty);
      final body = entryLines(text);
      expect(body[0], startsWith('alpha1..alpha3 '));
      expect(body[1], startsWith('alpha6 '));
    });

    test('AIBBAS-TCL-31: claims_repair_declines_an_overlap_without_'
        'abandoning_the_block', () {
      const header = '''
# ACTIVE SET: 5 todos in three independent series, each self-contained.
#   alpha1..alpha5 — the first grouping.
#   alpha2..alpha6 — a second grouping that overlaps it, which no rule can
#                    partition.
#   beta1, beta7   — unrelated, drifted, and computable.
#
# NOTHING IS BLOCKED.''';
      final (text, notes) = repairSplit(header);
      expect(notes, hasLength(1));
      expect(notes.single, allOf(contains('alpha'), contains('overlap')));
      final body = entryLines(text);
      expect(body[0], startsWith('alpha1..alpha5 '));
      expect(body[1], startsWith('alpha2..alpha6 '));
      expect(body[2], startsWith('beta1 '));
    });

    test('AIBBAS-TCL-32: claims_repair_no_ops_on_the_live_header (stands '
        'down when the live header is drifted)', () {
      final root = findTomRoot();
      if (root == null) return;
      final live = File(
        p.join(root, '_ai', 'quests', 'tom_specs', 'todos.tom_specs.todo.yaml'),
      );
      if (!live.existsSync()) return;
      final text = decodeTodoBytes(live.readAsBytesSync());
      final data = parseTodoYaml(text);
      const rel = '_ai/quests/tom_specs/todos.tom_specs.todo.yaml';
      if (checkClaimsCorpus({rel: text}, {rel: data}).isNotEmpty) {
        // ignore: avoid_print
        print('      (live header is drifted; round-trip not asserted)');
        return;
      }
      final (repaired, notes) = repairHeader(text, data);
      expect(repaired, text);
      final generic = [
        for (final n in notes) n.replaceAll(liveNoteSeries, '<series>'),
      ]..sort();
      expect(generic, [...liveHeaderKnownNotes]..sort());
    });
  });

  group('port decisions', () {
    test('AIBBAS-TCL-33: the repair keeps CRLF line endings byte for '
        'byte', () {
      final lf = claimsFile(driftedHeader);
      final crlf = lf.replaceAll('\n', '\r\n');
      final (text, notes) = repairHeader(crlf, load(lf));
      expect(notes, isEmpty);
      expect(text, claimsFile(goodHeader).replaceAll('\n', '\r\n'));
    });

    test('AIBBAS-TCL-34: the noun and series word keep the casing they were '
        'written in', () {
      final header = goodHeader.replaceAll('3 todos in two', '7 TODOS in Five');
      final (text, _) = repair(header);
      expect(text, contains('ACTIVE SET: 3 TODOS in Two independent'));
      final (one, _) = repair(
        header,
        todos: [todo('alpha1_ahcs-first', 'not-started')],
      );
      expect(one, contains('ACTIVE SET: 1 TODO in Two independent'));
    });

    test('AIBBAS-TCL-35: a series word past twenty is kept with a note when '
        'the count rises past the spelled-out numbers', () {
      final todos = [
        for (var n = 1; n <= 21; n++) todo('s${n}x$n', 'not-started'),
      ];
      final entries = [
        for (var n = 1; n <= 21; n++) '#   s${n}x$n — series $n.',
      ].join('\n');
      final header =
          '# ACTIVE SET: 21 todos in twenty independent series.\n$entries';
      final (_, notes) = repair(header, todos: todos);
      expect(notes, [
        '21 series is past the numbers this header spells out, so the word '
            "was left as 'twenty'",
      ]);
    });

    test('AIBBAS-TCL-36: a file that does not parse is not claim-checked; '
        'one with data but no text gets only the stale check', () {
      final corpus = AiCorpus.fromTexts('/root', {
        'a.todo.yaml': '${claimsFile(driftedHeader)}  - [unclosed\n',
      });
      expect(corpus.data, isEmpty);
      expect(checkClaims(corpus), isEmpty);

      final data = load(claimsFile(driftedHeader));
      expect(checkClaimsCorpus({}, {'b.todo.yaml': data}), isEmpty);
    });

    test('AIBBAS-TCL-37: findings are sorted by kind, path and todo id, '
        'stably', () {
      final text = claimsFile(driftedHeader);
      final data = load(text);
      final findings = checkClaimsCorpus(
        {'b.todo.yaml': text, 'a.todo.yaml': text},
        {'b.todo.yaml': data, 'a.todo.yaml': data},
      );
      expect(
        [for (final f in findings) '${f.kind} ${f.path}'],
        [
          'claim-blocked a.todo.yaml',
          'claim-blocked b.todo.yaml',
          'claim-count a.todo.yaml',
          'claim-count b.todo.yaml',
          'claim-series-count a.todo.yaml',
          'claim-series-count b.todo.yaml',
          'claim-series-set a.todo.yaml',
          'claim-series-set b.todo.yaml',
        ],
      );
      expect(claimsBlocking(findings), hasLength(findings.length));
      expect(summarizeClaims(findings), {
        'claim-blocked': 2,
        'claim-count': 2,
        'claim-series-count': 2,
        'claim-series-set': 2,
      });
    });

    test('AIBBAS-TCL-38: ai.claims is a non-cached repository rule of the ai '
        'repository, error severity, left out of staged runs', () {
      const rule = AiClaimsRule();
      expect(rule.id, 'ai.claims');
      expect(rule.runClass, RuleRunClass.repository);
      expect(rule.target.repositoryKinds, {'ai'});
      expect(rule.severity, CheckSeverity.error);
      expect(rule.staged, StagedUse.skip);
      expect(rule.inputs.deterministic, isFalse);
    });
  });
}
