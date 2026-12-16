import 'dart:async';

import 'package:test/test.dart';
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';

/// Busy-waits [micros] so a phase has a measurable self time.
void _spin(int micros) {
  final w = Stopwatch()..start();
  while (w.elapsedMicroseconds < micros) {}
}

void main() {
  group('PhaseTimings', () {
    test(
      'PT-1: self times of nested phases add up to their elapsed times',
      () async {
        final t = PhaseTimings();
        await t.run(() async {
          await timedPhase('outer', () async {
            _spin(2000);
            timedPhaseSync('inner', () => _spin(3000));
            await timedPhase('inner', () async => _spin(1000));
          });
        });
        final outer = t.phases['outer']!, inner = t.phases['inner']!;
        expect(inner.calls, 2);
        expect(outer.calls, 1);
        expect(
          outer.selfMicros + inner.selfMicros,
          outer.inclusiveMicros,
          reason: 'the outer phase holds both inner ones',
        );
        expect(outer.selfMicros, greaterThanOrEqualTo(2000));
        expect(inner.selfMicros, greaterThanOrEqualTo(4000));
        expect(t.totalMicros, greaterThanOrEqualTo(outer.inclusiveMicros));
      },
    );

    test('PT-2: a re-entered phase counts its inclusive time once', () async {
      final t = PhaseTimings();
      await t.run(() async {
        await timedPhase('resolve', () async {
          _spin(1000);
          await timedPhase('resolve', () async => _spin(1000));
        });
      });
      final s = t.phases['resolve']!;
      expect(s.calls, 2);
      expect(s.inclusiveMicros, s.selfMicros, reason: 'counted once');
    });

    test('PT-3: interleaved futures find their own parent', () async {
      final t = PhaseTimings();
      await t.run(() async {
        final gate = Completer<void>();
        final a = timedPhase('a', () async {
          await gate.future;
          timedPhaseSync('a-child', () => _spin(500));
        });
        final b = timedPhase('b', () async {
          gate.complete();
          timedPhaseSync('b-child', () => _spin(500));
        });
        await Future.wait([a, b]);
      });
      expect(
        t.phases['a']!.inclusiveMicros - t.phases['a']!.selfMicros,
        t.phases['a-child']!.inclusiveMicros,
      );
      expect(
        t.phases['b']!.inclusiveMicros - t.phases['b']!.selfMicros,
        t.phases['b-child']!.inclusiveMicros,
      );
    });

    test(
      'PT-4: the hooks call straight through when timings are off',
      () async {
        expect(PhaseTimings.current, isNull);
        expect(await timedPhase('x', () async => 7), 7);
        expect(timedPhaseSync('x', () => 8), 8);
        timedCount('lookup', 'k');
        // No zone was entered: the body runs in the caller's zone.
        final zone = Zone.current;
        expect(timedPhaseSync('x', () => Zone.current), same(zone));
      },
    );

    test('PT-5: counted lookups record calls and distinct keys', () async {
      final t = PhaseTimings();
      await t.run(() async {
        timedCount('lookup', 'a');
        timedCount('lookup', 'b');
        timedCount('lookup', 'a');
      });
      expect(t.counts['lookup']!.calls, 3);
      expect(t.counts['lookup']!.keys, {'a', 'b'});
    });

    test(
      'PT-6: a nested phase recorded after the fact counts in its parent',
      () async {
        final t = PhaseTimings();
        await t.run(() async {
          timedPhaseSync('stage', () => t.recordNestedPhase('deps', 0));
        });
        expect(t.phases['deps']!.calls, 1);
        expect(t.phases['stage']!.calls, 1);
      },
    );

    test('PT-7: the report lists phases in the given order, then the others, '
        'and the unattributed rest', () async {
      final t = PhaseTimings();
      await t.run(() async {
        timedPhaseSync('later', () {});
        timedPhaseSync('extra', () {});
        timedPhaseSync('first', () {});
      });
      final lines = t
          .report(title: 'tool timings', order: ['first', 'later', 'never'])
          .split('\n');
      expect(lines[0], '');
      expect(lines[1], startsWith('tool timings, total '));
      expect(lines[3].split(RegExp(r'\s{2,}')), [
        'Phase',
        'Calls',
        'Self s',
        'Self %',
        'Inclusive s',
      ]);
      expect(lines[4], matches(RegExp(r'^-+(  -+){4}$')));
      expect(
        [
          for (final l in lines.skip(5))
            if (l.isNotEmpty) l.split(' ').first,
        ],
        ['first', 'later', 'extra', 'unattributed'],
      );
    });

    test('PT-8: formatTable pads columns and aligns the right ones', () {
      expect(
        PhaseTimings.formatTable(
          ['Name', 'N'],
          [
            ['a', '10'],
            ['long', '2'],
          ],
          rightAligned: {1},
        ),
        'Name   N\n----  --\na     10\nlong   2',
      );
      expect(PhaseTimings.formatSeconds(1250000), '1.25');
      expect(PhaseTimings.formatPercent(1, 8), '12.5 %');
      expect(PhaseTimings.formatPercent(1, 0), '');
    });
  });
}
