/// The fleet fixture `test_skill_json.sh`, ported (al_the_bear 05a_wst1a2d):
/// a run of buildkit's `:skill-reconcile-code` is called done only after its
/// JSON report was read and agrees with how the command ended (al_the_bear
/// todo skillcmds1, decision WSC-18 (a)).
///
/// - A: `_lib/skill_json.py` on its own - the report that agrees, and the
///   reports it must refuse.
/// - B: tom_reconcile_code with a stand-in buildkit (`TOM_BUILDKIT`) on a
///   one-host [FixtureFleet]: agree, disagree, garbage, and an old buildkit
///   without the `:skill-*` commands (refused; there is no shell walk any
///   more, skillcmds2).
///
/// Test IDs: BK-FXS-54..67.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _changed = [
  {'repository': 'libs/lib', 'what': 'took in 1 commit(s) from origin/main'},
];
const _held = [
  {'repository': 'code/app', 'why': '1 uncommitted path(s), left in place'},
];
const _heldMessages = [
  {
    'code': 'skill-held',
    'level': 'warning',
    'repository': {'name': 'app', 'path': 'code/app'},
    'branch': null,
    'finding': '1 uncommitted path(s), left in place',
    'evidence': {
      'files': ['wip.txt'],
    },
    'state': 'Left in place, never committed.',
    'options': <Object>[],
  },
];
const _errorMessages = [
  {
    'code': 'skill-unknown',
    'level': 'error',
    'repository': null,
    'branch': null,
    'finding': '1 repository under the root that repos.yaml does not list',
    'evidence': {
      'paths': ['stray'],
    },
    'state': 'Nothing was changed.',
    'options': <Object>[],
  },
];

/// A `:skill-reconcile-code` report (the shell file's `report`).
Map<String, Object?> _report(
  int exitCode, {
  List<Map<String, Object?>> changed = const [],
  List<Map<String, Object?>> held = const [],
  List<Map<String, Object?>> failed = const [],
  List<Object> messages = const [],
  List<Object>? done,
}) => {
  'command': 'buildkit :skill-reconcile-code',
  'root': '/x',
  'host': 'host1',
  'started': '2026-11-25T00:00:00',
  'options': <Object>[],
  'exitCode': exitCode,
  'summary': {
    'repositories': 6,
    'changed': changed.length,
    'needsYou': 0,
    'warnings': 0,
    'refused': 0,
  },
  'messages': messages,
  'done':
      done ??
      [
        for (final c in changed)
          {
            'repository': c['repository'],
            'actions': [c['what']],
            'files': <Object>[],
          },
      ],
  'unchanged': <Object>[],
  'reconcile': {
    'repositories': 6,
    'changed': changed,
    'held': held,
    'failed': failed,
  },
};

void main() {
  late Directory scratch;

  setUp(() {
    if (pythonSkip != null) return;
    scratch = FleetScratch.create('skill_json');
  });

  String write(String name, Object doc) {
    final f = File(p.join(scratch.path, name));
    f.writeAsStringSync(doc is String ? doc : jsonEncode(doc));
    return f.path;
  }

  /// The checker's verdict on [file] for a command that ended with [rc].
  (int, String) verdict(String file, int rc) {
    final r = Process.runSync(skillPython!, [
      p.join(fleetLib, 'skill_json.py'),
      'reconcile',
      file,
      '$rc',
    ]);
    return (r.exitCode, '${r.stdout}${r.stderr}');
  }

  String okReport() => write(
    'ok.json',
    _report(0, changed: _changed, held: _held, messages: _heldMessages),
  );

  group('A. skill_json.py', () {
    test(
      'BK-FXS-54: a report that agrees: exit 0, the rows for the skill '
      '(REPOS, CHANGED, HELD, MSG, EVID), no BAD [2027-01-02]',
      skip: pythonSkip,
      () {
        final (rc, out) = verdict(okReport(), 0);
        expect(rc, 0, reason: out);
        for (final row in [
          'REPOS\t6',
          'CHANGED\tlibs/lib\ttook in 1 commit',
          'HELD\tcode/app\t1 uncommitted',
          'MSG\twarning\tskill-held\tcode/app',
          'EVID\tskill-held\tfiles\twip.txt',
        ]) {
          expect(
            out.split('\n').any((l) => l.startsWith(row)),
            isTrue,
            reason: '$row in $out',
          );
        }
        expect(out.split('\n').any((l) => l.startsWith('BAD')), isFalse);
      },
    );

    void refused(String file, int rc, Pattern bad) {
      final (got, out) = verdict(file, rc);
      expect(got, 1, reason: out);
      expect(out, contains(bad));
    }

    test(
      'BK-FXS-55: another exit code than the report\'s: refused '
      '[2027-01-02]',
      skip: pythonSkip,
      () => refused(
        okReport(),
        1,
        'BAD\tthe report says exit 0, the command ended with 1',
      ),
    );

    test(
      'BK-FXS-56: exit 0 with a failed repository: refused [2027-01-02]',
      skip: pythonSkip,
      () => refused(
        write(
          'f0.json',
          _report(
            0,
            failed: [
              {
                'repository': 'forks/fork',
                'why':
                    'fork has diverged from origin/tom/1.0-patches - not '
                    'merged',
              },
            ],
          ),
        ),
        0,
        'BAD\texit 0, but 1 repository',
      ),
    );

    test(
      'BK-FXS-57: exit 0 with an error message: refused [2027-01-02]',
      skip: pythonSkip,
      () => refused(
        write('e0.json', _report(0, messages: _errorMessages)),
        0,
        'BAD\texit 0, but the report carries the error skill-unknown',
      ),
    );

    test(
      'BK-FXS-58: exit 1 with its error: agrees, with its evidence '
      '[2027-01-02]',
      skip: pythonSkip,
      () {
        final (rc, out) = verdict(
          write('e1.json', _report(1, messages: _errorMessages)),
          1,
        );
        expect(rc, 0, reason: out);
        expect(out, contains('EVID\tskill-unknown\tpaths\tstray'));
      },
    );

    test(
      'BK-FXS-59: exit 1 naming no failed repository and no error: refused '
      '[2027-01-02]',
      skip: pythonSkip,
      () => refused(
        write('n1.json', _report(1)),
        1,
        'BAD\texit 1, but the report names no failed repository',
      ),
    );

    test(
      'BK-FXS-60: exit 3 without skill-decision: refused [2027-01-02]',
      skip: pythonSkip,
      () => refused(
        write('d3.json', _report(3)),
        3,
        RegExp('no .skill-decision. message'),
      ),
    );

    test(
      'BK-FXS-61: a done entry reconcile.changed lacks: refused '
      '[2027-01-02]',
      skip: pythonSkip,
      () => refused(
        write(
          'dn.json',
          _report(
            0,
            done: [
              {
                'repository': 'code/app',
                'actions': ['pushed 1 commit(s)'],
                'files': <Object>[],
              },
            ],
          ),
        ),
        0,
        RegExp('BAD\t.done. names code/app'),
      ),
    );

    test(
      'BK-FXS-62: no reconcile section: refused [2027-01-02]',
      skip: pythonSkip,
      () {
        final doc = _report(
          0,
          changed: _changed,
          held: _held,
          messages: _heldMessages,
        )..remove('reconcile');
        refused(
          write('nosec.json', doc),
          0,
          RegExp('has no .reconcile. section'),
        );
      },
    );

    test(
      'BK-FXS-63: no JSON at all: refused [2027-01-02]',
      skip: pythonSkip,
      () => refused(
        write('garbage.json', 'buildkit crashed\n'),
        0,
        'BAD\tthe report is not one JSON document',
      ),
    );
  });

  group('B. tom_reconcile_code with a stand-in buildkit', () {
    late HermeticGit git;
    late String h1;

    setUp(() async {
      if (pythonSkip != null) return;
      git = HermeticGit.create(scratch);
      final fleet = await FixtureFleet.create(
        Directory(p.join(scratch.path, 'fx')),
        git,
        hosts: 1,
      );
      h1 = fleet.host(1);
    });
    tearDownAll(FixtureShapes.dispose);

    /// A stand-in buildkit [name]: `help` exits [help], `:skill-reconcile-code`
    /// prints [stdoutFrom] and exits [exit].
    String stub(String name, int help, int exit, String stdoutFrom) {
      final f = File(p.join(scratch.path, 'bk_$name'))
        ..writeAsStringSync('''
#!/usr/bin/env bash
case "\$1" in
  help) exit $help ;;
  --version) echo "BuildKit 0.0.0+stub"; exit 0 ;;
  :skill-reconcile-code) cat '$stdoutFrom'; exit $exit ;;
  *) echo "stub: \$*" >&2; exit 2 ;;
esac
''');
      makeExecutable(f.path);
      return f.path;
    }

    Future<(int, String)> run(String bk) => runSkillIn(
      h1,
      'tom_reconcile_code',
      ['--dirty=hold'],
      env: git.env({'TOM_BUILDKIT': bk}),
    );

    test(
      'BK-FXS-64: agree - exit 0, the change and the held repository listed; '
      'TOM_SKILL_JSON= names a file holding the report [2027-01-02]',
      skip: pythonSkip,
      () async {
        final (rc, out) = await run(stub('agree', 0, 0, okReport()));
        expect(rc, 0, reason: out);
        expect(out, contains('libs/lib: took in 1 commit'));
        expect(out, contains('code/app: held'));
        expect(out, contains('6 repositories; 1 change(s), 1 held, 0 failed'));
        final json = RegExp(
          r'^TOM_SKILL_JSON=(.*)$',
          multiLine: true,
        ).allMatches(out).last.group(1)!;
        expect(jsonDecode(File(json).readAsStringSync())['exitCode'], 0);
      },
    );

    test(
      'BK-FXS-65: disagree - the command ends with 1, its report says 0: '
      'exit 1, not confirmed [2027-01-02]',
      skip: pythonSkip,
      () async {
        final (rc, out) = await run(stub('disagree', 0, 1, okReport()));
        expect(rc, 1, reason: out);
        expect(out, contains('does not agree'));
        expect(
          out,
          contains('the report says exit 0, the command ended with 1'),
        );
      },
    );

    test(
      'BK-FXS-66: garbage - no JSON on stdout: exit 1, not confirmed '
      '[2027-01-02]',
      skip: pythonSkip,
      () async {
        final garbage = write('garbage.json', 'buildkit crashed\n');
        final (rc, out) = await run(stub('garbage', 0, 0, garbage));
        expect(rc, 1, reason: out);
        expect(out, contains('does not agree'));
        expect(out, contains('not one JSON document'));
      },
    );

    test(
      'BK-FXS-67: old - a buildkit without the :skill-* commands: refused '
      '(exit 2) with one message naming the buildkit found and '
      'tom_pull_binaries; nothing changed [2027-01-02]',
      skip: pythonSkip,
      () async {
        final garbage = write('garbage.json', 'buildkit crashed\n');
        final before = git.head(p.join(h1, 'libs', 'lib'));
        final bk = stub('old', 1, 9, garbage);
        final (rc, out) = await run(bk);
        expect(rc, 2, reason: out);
        expect(
          out,
          contains(
            "tom_reconcile_code: this host's buildkit has no "
            ':skill-reconcile-code - found: $bk (BuildKit 0.0.0+stub)',
          ),
        );
        expect(out, contains('run tom_pull_binaries on this host'));
        expect(out, isNot(contains('TOM_SKILL_JSON=')));
        expect(git.head(p.join(h1, 'libs', 'lib')), before);
      },
    );
  });
}
