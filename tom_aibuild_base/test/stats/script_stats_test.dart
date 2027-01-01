/// The run statistics of the scripts buildkit runs
/// (`testlog/results/script-stats.json`; build_tom tomchecks_p01_9).
///
/// Test IDs: AIBBAS-STS-1..6.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('aibbas_sts_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('AIBBAS-STS-1: a first run writes the file with runs, lastRun, '
      'lastDuration and averageDuration [2027-01-01]', () {
    final at = DateTime.utc(2027, 1, 1, 12);
    final e = ScriptStats.record(
      tmp.path,
      'tools/a.py',
      const Duration(milliseconds: 3100),
      at: at,
    );
    expect(e.runs, 1);
    final json =
        jsonDecode(File(ScriptStats.fileOf(tmp.path)).readAsStringSync())
            as Map;
    expect(json['formatVersion'], 1);
    expect(json['scripts'], {
      'tools/a.py': {
        'runs': 1,
        'lastRun': '2027-01-01T12:00:00.000Z',
        'lastDuration': 3100,
        'averageDuration': 3100,
      },
    });
    expect(
      ScriptStats.fileOf(tmp.path),
      p.join(tmp.path, 'testlog', 'results', 'script-stats.json'),
    );
  });

  test('AIBBAS-STS-2: further runs count, keep the mean and the last run; '
      'another script has its own entry [2027-01-01]', () {
    final t0 = DateTime.utc(2027, 1, 1, 12);
    ScriptStats.record(tmp.path, 's', const Duration(seconds: 1), at: t0);
    ScriptStats.record(
      tmp.path,
      's',
      const Duration(seconds: 3),
      at: t0.add(const Duration(hours: 1)),
    );
    ScriptStats.record(tmp.path, 'other', const Duration(seconds: 9), at: t0);
    final e = ScriptStats.record(
      tmp.path,
      's',
      const Duration(seconds: 5),
      at: t0.add(const Duration(hours: 2)),
    );
    expect(e.runs, 3);
    expect(e.lastDuration, const Duration(seconds: 5));
    expect(e.averageDuration, const Duration(seconds: 3));
    expect(e.lastRun, t0.add(const Duration(hours: 2)));
    final all = ScriptStats.load(tmp.path).scripts;
    expect(all.keys.toSet(), {'s', 'other'});
    expect(all['other']!.runs, 1);
  });

  test('AIBBAS-STS-3: a run through buildkit :script carries code wrapped; '
      'a later run without a code drops it [2027-01-01]', () {
    final e = ScriptStats.record(
      tmp.path,
      'x.sh',
      const Duration(milliseconds: 10),
      code: ScriptStat.wrapped,
    );
    expect(e.code, 'wrapped');
    expect(ScriptStats.load(tmp.path).scripts['x.sh']!.code, 'wrapped');
    expect(ScriptStats.record(tmp.path, 'x.sh', Duration.zero).code, isNull);
  });

  test(
    'AIBBAS-STS-4: a missing or unreadable file is empty; an entry that is '
    'none is left out and the next record rewrites the file [2027-01-01]',
    () {
      expect(ScriptStats.load(tmp.path).scripts, isEmpty);
      final f = File(ScriptStats.fileOf(tmp.path))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('{not json');
      expect(ScriptStats.load(tmp.path).scripts, isEmpty);
      f.writeAsStringSync(
        jsonEncode({
          'formatVersion': 1,
          'scripts': {
            'bad': {'runs': 'x'},
            'good': {
              'runs': 2,
              'lastRun': '2027-01-01T00:00:00Z',
              'lastDuration': 5,
              'averageDuration': 4,
            },
          },
        }),
      );
      expect(ScriptStats.load(tmp.path).scripts.keys, ['good']);
      ScriptStats.record(tmp.path, 'good', const Duration(milliseconds: 7));
      expect(ScriptStats.load(tmp.path).scripts['good']!.runs, 3);
      expect(
        tmp.listSync(recursive: true).where((e) => e.path.endsWith('.tmp')),
        isEmpty,
      );
    },
  );

  test(
    'AIBBAS-STS-6: ScriptRuns counts nothing until enabled; a script '
    'counted twice in a process is one run with the durations added; flush '
    'makes an absolute path relative and empties the counter [2027-01-01]',
    () {
      ScriptRuns.count('rule:x', const Duration(seconds: 1));
      expect(ScriptRuns.take(), isEmpty);
      ScriptRuns.enabled = true;
      addTearDown(() {
        ScriptRuns.enabled = false;
        ScriptRuns.take();
      });
      ScriptRuns.count('rule:x', const Duration(seconds: 1));
      ScriptRuns.count('rule:x', const Duration(seconds: 2));
      ScriptRuns.count(p.join(tmp.path, 'tools', 's.d4rt'), Duration.zero);
      final at = DateTime.utc(2027, 1, 1, 9);
      expect(ScriptRuns.flush(tmp.path, at: at).toSet(), {
        'rule:x',
        'tools/s.d4rt',
      });
      expect(ScriptRuns.take(), isEmpty);
      final x = ScriptStats.load(tmp.path).scripts['rule:x']!;
      expect(x.runs, 1);
      expect(x.lastDuration, const Duration(seconds: 3));
      expect(x.lastRun, at);
      expect(ScriptRuns.flush(tmp.path), isEmpty, reason: 'nothing counted');
    },
  );

  test('AIBBAS-STS-5: the script id and the interpreter from the shebang or '
      'the extension [2027-01-01]', () {
    expect(scriptIdOf('/w', '/w/tools/a.py'), 'tools/a.py');
    expect(scriptIdOf('/w', '/elsewhere/b.sh'), '/elsewhere/b.sh');
    expect(scriptInterpreter('a.py'), ['python3']);
    expect(scriptInterpreter('a.py', windows: true), ['python']);
    expect(scriptInterpreter('a.sh'), ['bash']);
    expect(scriptInterpreter('a.dart'), ['dart', 'run']);
    expect(scriptInterpreter('a.mjs'), ['node']);
    expect(scriptInterpreter('a.txt'), isNull);
    expect(
      scriptInterpreter('run', head: '#!/usr/bin/env python3\nprint(1)\n'),
      ['python3'],
    );
    expect(
      scriptInterpreter('run', head: '#!/usr/bin/env -S node --no-warnings\n'),
      ['node', '--no-warnings'],
    );
    expect(scriptInterpreter('x.py', head: '#!/bin/bash -e\n'), [
      '/bin/bash',
      '-e',
    ]);
    expect(
      scriptInterpreter('x', head: '#!/usr/bin/python3\n', windows: true),
      ['python'],
    );
    expect(scriptInterpreter('x.sh', head: 'echo hi\n'), ['bash']);
  });
}
