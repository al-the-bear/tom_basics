/// The decisions of `:skill-stash-triage` (build_tom 04_wst2), without git:
/// the class rule, the drop rule, the two axes' veto independence, the
/// content judgement by file names, the format-only candidates, the patch
/// names and labels, and the row layout of `tom_stash_triage.sh` — the cases
/// `_lib/fixtures/test_stash_triage.sh` pins.
///
/// Test IDs: BK-STT-1..9.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/stash/stash_triage_decisions.dart';

void main() {
  group('the class axis (_tst_classify, _tst_droppable)', () {
    test('BK-STT-1: already-upstream needs reverse to apply AND forward to '
        'fail; both-apply is applies-cleanly [2026-12-24]', () {
      String c(bool f, bool r) =>
          stashClassify(empty: false, forward: f, reverse: r);
      expect(c(false, true), 'already-upstream');
      expect(c(true, false), 'applies-cleanly');
      expect(c(true, true), 'applies-cleanly', reason: 'an untaken site');
      expect(c(false, false), 'conflicts');
      expect(stashClassify(empty: true, forward: true, reverse: true), 'empty');
    });

    test('BK-STT-2: only already-upstream and empty are droppable '
        '[2026-12-24]', () {
      expect(stashDroppable('already-upstream'), isTrue);
      expect(stashDroppable('empty'), isTrue);
      expect(stashDroppable('applies-cleanly'), isFalse);
      expect(stashDroppable('conflicts'), isFalse);
    });
  });

  group('the content axis (_tst_substance, _tst_disposable)', () {
    test('BK-STT-3: either axis alone suffices; substantive conflicts and '
        'unknown never pass [2026-12-24]', () {
      expect(stashDisposable('conflicts', 'trail-only'), isTrue);
      expect(stashDisposable('conflicts', 'format-only'), isTrue);
      expect(stashDisposable('conflicts', 'generated-only'), isTrue);
      expect(stashDisposable('conflicts', 'whitespace-only'), isTrue);
      expect(stashDisposable('already-upstream', 'substantive'), isTrue);
      expect(stashDisposable('conflicts', 'substantive'), isFalse);
      expect(stashDisposable('conflicts', 'unknown'), isFalse);
      expect(stashDisposable('applies-cleanly', 'unknown'), isFalse);
    });

    test('BK-STT-4: by file names: none is unknown, trail, generated, both '
        'mixed is generated, anything else needs the patch [2026-12-24]', () {
      expect(stashSubstanceByName(const []), 'unknown');
      expect(stashSubstanceByName(const ['']), 'unknown');
      expect(
        stashSubstanceByName(const [
          'quests/demo/live-trail.md',
          'quests/demo/history/history.json',
        ]),
        'trail-only',
      );
      expect(stashSubstanceByName(const ['trail/x.md']), 'trail-only');
      expect(
        stashSubstanceByName(const [
          'lib/thing.versioner.dart',
          'pubspec.lock',
        ]),
        'generated-only',
      );
      expect(
        stashSubstanceByName(const ['quests/a/live-trail.md', 'lib/a.g.dart']),
        'generated-only',
      );
      expect(stashSubstanceByName(const ['lib/real.dart']), isNull);
      expect(
        stashSubstanceByName(const ['lib/a.g.dart', 'lib/real.dart']),
        isNull,
      );
    });

    test('BK-STT-5: format-only is measured only when every file is a .dart '
        'file modified on both sides [2026-12-24]', () {
      expect(stashFormatCandidate('M\tlib/fmt.dart'), isTrue);
      expect(stashFormatCandidate('M\tlib/a.dart\nM\tlib/b.dart'), isTrue);
      expect(stashFormatCandidate('A\tlib/new.dart'), isFalse);
      expect(stashFormatCandidate('M\tlib/a.dart\nM\tREADME.md'), isFalse);
      expect(stashFormatCandidate('D\tlib/a.dart'), isFalse);
      expect(stashFormatCandidate(''), isFalse);
    });
  });

  group('names and rows', () {
    test('BK-STT-6: a patch name says where it came from (_tst_patch_name) '
        '[2026-12-24]', () {
      expect(
        stashPatchName('host1', 'tom_ai/core', 3, '2026-09-18 10:11:12 +0200'),
        'host1__tom_ai_core__202609181011120200__stash3',
      );
      expect(
        stashPatchName('h', '.../a b/c*', 0, ''),
        'h__..._a_b_c__nodate__stash0',
      );
    });

    test('BK-STT-7: a label is the path below the root, `.` for the root, '
        'the folder name outside, the last two segments when long '
        '[2026-12-24]', () {
      expect(stashLabel('/r/libs/lib', '/r'), 'libs/lib');
      expect(stashLabel('/r', '/r'), '.');
      expect(stashLabel('/elsewhere/repo', '/r'), 'repo');
      expect(
        stashLabel('/r/inhouse/second_wind/enterprise/tom_ai/core', '/r'),
        '.../tom_ai/core',
      );
      expect(stashLabel('/r/${'x' * 31}', '/r'), 'x' * 31);
    });

    test('BK-STT-8: rows as the printf of the skill; a stash-list row split '
        'at its first two tabs [2026-12-24]', () {
      expect(
        stashRow(
          'libs/lib',
          'abcdef',
          '2026-12-24',
          'conflicts',
          'unknown',
          '1',
        ),
        '  ${'libs/lib'.padRight(38)} abcdef 2026-12-24  '
        '${'conflicts'.padRight(17)} ${'unknown'.padRight(15)} 1',
      );
      expect(stashSubRow('x'), '${' ' * 45}x');
      final s = stashSplitRow('sha1\t2026-12-24 10:00:00 +0100\tOn main: a\tb');
      expect(s.sha, 'sha1');
      expect(s.date, '2026-12-24 10:00:00 +0100');
      expect(s.subject, 'On main: a\tb');
      expect(stashSubjectOnBranch('WIP on quest/a: x', 'quest/a'), isTrue);
      expect(stashSubjectOnBranch('On quest/a: x', 'quest/a'), isTrue);
      expect(stashSubjectOnBranch('On quest/b: x', 'quest/a'), isFalse);
      expect(stashCut('abcdefgh', 6), 'abcdef');
    });

    test('BK-STT-9: the tally counts classes and what carries nothing '
        '[2026-12-24]', () {
      final t = StashTally()
        ..count('already-upstream', 'substantive')
        ..count('applies-cleanly', 'substantive')
        ..count('conflicts', 'trail-only')
        ..count('empty', 'unknown')
        ..count('conflicts', 'unknown');
      expect(t.total, 5);
      expect(t.upstream, 1);
      expect(t.clean, 1);
      expect(t.conflicts, 2);
      expect(t.empty, 1);
      expect(t.disposable, 3);
      expect(t.held, 2);
    });
  });
}
