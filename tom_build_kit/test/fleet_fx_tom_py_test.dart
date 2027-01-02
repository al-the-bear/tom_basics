/// The fleet fixture `test_tom_py.sh`, ported (al_the_bear 05a_wst1a2):
/// `tom_py` picks an interpreter that can run the skills' Python (PyYAML and
/// jsonschema), whatever python3 comes first on PATH (cloneparity1: an agent
/// session with Homebrew first took a python3 without jsonschema, and
/// tom_clone's tom_repos check failed where a plain shell passed).
///
/// Test IDs: BK-FXL-13..14.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// The absolute places tom_py looks at besides PATH.
const _places = [
  '/usr/bin/python3',
  '/usr/local/bin/python3',
  '/opt/homebrew/bin/python3',
];

bool _capable(String python) =>
    File(python).existsSync() &&
    Process.runSync(python, ['-c', 'import yaml, jsonschema']).exitCode == 0;

/// A python3 of this machine with PyYAML and jsonschema, or null.
final String? _capablePython = () {
  final onPath = '${Process.runSync('which', ['-a', 'python3']).stdout}'
      .split('\n')
      .where((l) => l.trim().isNotEmpty);
  for (final c in [..._places, ...onPath]) {
    if (_capable(c)) return c;
  }
  return null;
}();

void main() {
  late Directory scratch;
  late HermeticGit git;

  setUp(() {
    scratch = FleetScratch.create('tom_py');
    git = HermeticGit.create(scratch);
  });

  /// A folder with `python3` and `python` stand-ins that run but import
  /// neither module (the capable interpreter with -S: no site-packages).
  String bare() {
    final dir = Directory(p.join(scratch.path, 'bare'))..createSync();
    for (final name in ['python3', 'python']) {
      final f = File(p.join(dir.path, name))
        ..writeAsStringSync('#!/bin/sh\nexec $_capablePython -S "\$@"\n');
      makeExecutable(f.path);
    }
    return dir.path;
  }

  /// What tom_py's interpreter does with [code] on [path].
  Future<ProcessResult> tomPy(String path, String code) {
    final env = git.env({'PATH': path})..remove('TOM_PYTHON');
    return runSkillLib(
      'tom_py -c "\$1"',
      args: [code],
      env: env,
      bash: '/bin/bash',
    );
  }

  final skip =
      fleetSkip ??
      (_capablePython == null
          ? 'no python3 with PyYAML and jsonschema on this machine'
          : null);

  test(
    'BK-FXL-13: a python3 without the modules first on PATH - tom_py '
    'takes a later interpreter that imports yaml and jsonschema '
    '[2027-01-02]',
    skip: skip,
    () async {
      final r = await tomPy(
        '${bare()}:${Platform.environment['PATH']}',
        'import yaml, jsonschema',
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
    },
  );

  final absCapable = _places.any(_capable);
  test(
    'BK-FXL-14: no interpreter has them - tom_py still takes the first '
    'that runs [2027-01-02]',
    skip:
        skip ??
        (absCapable
            ? 'an absolute place tom_py looks at holds a capable python3: the '
                  'case cannot be built here'
            : null),
    () async {
      // A PATH with the usual tools but no python of its own.
      final tools = Directory(p.join(scratch.path, 'tools'))..createSync();
      for (final d in ['/bin', '/usr/bin']) {
        for (final t in Directory(d).listSync()) {
          final name = p.basename(t.path);
          if (RegExp(r'^(python|pip|pydoc)').hasMatch(name)) continue;
          final link = Link(p.join(tools.path, name));
          if (!link.existsSync() && !File(link.path).existsSync()) {
            try {
              link.createSync(t.path);
            } on FileSystemException {
              // A name both folders hold: the first one stays.
            }
          }
        }
      }
      final path = '${bare()}:${tools.path}';
      expect((await tomPy(path, 'import yaml, jsonschema')).exitCode, isNot(0));
      final r = await tomPy(path, 'print(42)');
      expect('${r.stdout}'.trim(), '42');
    },
  );
}
