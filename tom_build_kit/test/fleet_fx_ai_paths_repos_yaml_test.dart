/// The fleet fixture `test_ai_paths_repos_yaml.sh`, ported (al_the_bear
/// 05a_wst1a2b): where `_ai` and tom_binaries are, with and without a
/// repos.yaml at the root. `each_ai_path` / `each_ai_clone` /
/// `each_ai_link` / `each_ai_repo` and `tom_binaries_path` (ai_lib.sh) read
/// the root's repos.yaml and nothing else: no fallback onto this fleet's
/// folder layout or repo_structure.md (al_the_bear skillsgeneric2).
///
/// The fixture holds the fleet's old places (`tom_agent_container/_ai` and
/// `tom_binaries`), so the cases without an answer show that nothing falls
/// back onto them. The cases share the fixture in the shell file's order:
/// A (no repos.yaml), B (present), D (without PyYAML), E (no such entry),
/// C (broken).
///
/// Test IDs: BK-FXR-47..59.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  final skip = pythonSkip;
  late Directory scratch;
  late HermeticGit git;
  late String ws;

  /// Runs [fn] of tom_lib.sh in the fixture root.
  Future<ProcessResult> ask(String fn) =>
      runSkillLib(fn, env: git.env({'TOM_WS_ROOT': ws}));

  /// [fn]'s stdout and whether it failed.
  Future<(String, bool)> answer(String fn) async {
    final r = await ask(fn);
    return ('${r.stdout}'.trimRight(), r.exitCode != 0);
  }

  File reposYaml() => File(p.join(ws, 'repos.yaml'));

  setUpAll(() {
    if (skip != null) return;
    scratch = FleetScratch.create('ai_paths_repos_yaml');
    git = HermeticGit.create(scratch);
    ws = p.join(scratch.path, 'ws');
    final container = p.join(
      ws,
      'inhouse',
      'second_wind',
      'enterprise_flutter',
      'tom_agent_container',
    );
    for (final d in [
      p.join(ws, '.tom'),
      p.join(container, 'tom_binaries'),
      p.join(container, '_ai'),
      p.join(ws, 'state'),
      p.join(ws, 'bin'),
      p.join(ws, 'wsA'),
    ]) {
      Directory(d).createSync(recursive: true);
    }
    writeRootMarker(ws);
    File(p.join(ws, '.tom', 'machine_id')).writeAsStringSync('testhost\n');
    writeFleetYaml(ws, 'testhost', [
      (
        id: 'testhost',
        ssh: null,
        root: ws,
        shell: 'bash',
        ai: true,
        build: null,
        platform: null,
      ),
    ]);
    // The clone and the link of B (A's places need not exist: the
    // enumerators print candidates; only each_ai_repo looks for a .git).
    git.git(scratch.path, ['init', '-q', p.join(ws, 'state', '_ai')]);
    Link(p.join(ws, 'wsA', '_ai')).createSync('../state/_ai');
  });

  // ---- A. no repos.yaml: an error naming it, no fallback
  test(
    'BK-FXR-47: no repos.yaml - each_ai_clone, each_ai_link, each_ai_path '
    'and tom_binaries_path print nothing and fail, although the old '
    'places exist [2027-01-02]',
    skip: skip,
    () async {
      for (final fn in [
        'each_ai_clone',
        'each_ai_link',
        'each_ai_path',
        'tom_binaries_path',
      ]) {
        final (out, failed) = await answer(fn);
        expect(out, isEmpty, reason: '$fn prints nothing');
        expect(failed, isTrue, reason: '$fn fails');
      }
    },
  );

  test(
    'BK-FXR-48: no repos.yaml - each_ai_path names repos.yaml and the '
    'kind: ai entry [2027-01-02]',
    skip: skip,
    () async => expect(
      '${(await ask('each_ai_path')).stderr}',
      contains('no repos.yaml at the root'),
    ),
  );

  test(
    'BK-FXR-49: no repos.yaml - tom_binaries_path names repos.yaml and the '
    'kind: binaries entry [2027-01-02]',
    skip: skip,
    () async => expect(
      '${(await ask('tom_binaries_path')).stderr}',
      contains('is its `kind: binaries` entry'),
    ),
  );

  // ---- B. repos.yaml present: it is read, for this machine
  group('B. repos.yaml present', () {
    setUpAll(() {
      if (skip != null) return;
      reposYaml().writeAsStringSync('''
# fixture: other places than repo_structure.md names
version: 1
root: {url: git@example.invalid:fixture/root.git, branch: main}
repos:
  - {path: code/a, url: git@example.invalid:fixture/a.git, kind: code, branch: main}
  - {path: elsewhere/tom_binaries, url: git@example.invalid:fixture/bin.git, kind: binaries, branch: main, hosts: [otherhost]}
  - {path: bin/tom_binaries, url: git@example.invalid:fixture/bin.git, kind: binaries, branch: main, notes: "a note, with a comma"}
  - {path: state/_ai, url: git@example.invalid:fixture/state.git, kind: ai, branch: main}
links:
  - {path: wsA/_ai, target: ../state/_ai}
unmanaged:
''');
    });

    test(
      'BK-FXR-50: each_ai_clone: its kind: ai entry [2027-01-02]',
      skip: skip,
      () async => expect(
        (await answer('each_ai_clone')).$1,
        p.join(ws, 'state', '_ai'),
      ),
    );

    test(
      'BK-FXR-51: each_ai_link: its links: [2027-01-02]',
      skip: skip,
      () async => expect(
        (await answer('each_ai_link')).$1,
        '${p.join(ws, 'wsA', '_ai')}\t../state/_ai',
      ),
    );

    test(
      'BK-FXR-52: each_ai_path: the clone and the link [2027-01-02]',
      skip: skip,
      () async => expect(
        (await answer('each_ai_path')).$1,
        '${p.join(ws, 'state', '_ai')}\n${p.join(ws, 'wsA', '_ai')}',
      ),
    );

    test(
      'BK-FXR-53: each_ai_repo: the clone once, the link onto it not again '
      '[2027-01-02]',
      skip: skip,
      () async =>
          expect((await answer('each_ai_repo')).$1, p.join(ws, 'state', '_ai')),
    );

    test(
      'BK-FXR-54: tom_ai_path: the clone [2027-01-02]',
      skip: skip,
      () async =>
          expect((await answer('tom_ai_path')).$1, p.join(ws, 'state', '_ai')),
    );

    test(
      'BK-FXR-55: tom_binaries_path: the entry for this machine (an entry '
      'whose hosts: do not name it is left out) [2027-01-02]',
      skip: skip,
      () async => expect(
        (await answer('tom_binaries_path')).$1,
        p.join(ws, 'bin', 'tom_binaries'),
      ),
    );

    // ---- D. without PyYAML
    test(
      'BK-FXR-56: without PyYAML repos.py\'s own reader gives the same rows '
      '(ai-rows, binaries) [2027-01-02]',
      skip: skip,
      () {
        String noYaml(String query) =>
            '${Process.runSync(skillPython!, withoutPyYaml(p.join(fleetLib, 'repos.py'), [reposYaml().path, '--host', 'testhost', query])).stdout}'
                .replaceAll('\r', '')
                .trimRight();
        expect(noYaml('ai-rows'), 'state/_ai\t\nwsA/_ai\t../state/_ai');
        expect(noYaml('binaries'), 'bin/tom_binaries');
      },
    );
  });

  // ---- E. a repos.yaml without the entries
  group('E. no such entry', () {
    setUpAll(() {
      if (skip != null) return;
      reposYaml().writeAsStringSync('''
version: 1
root: {url: git@example.invalid:fixture/root.git, branch: main}
repos:
  - {path: code/a, url: git@example.invalid:fixture/a.git, kind: code, branch: main}
''');
    });

    test(
      'BK-FXR-57: each_ai_path prints nothing, fails and names the missing '
      'kind: ai entry [2027-01-02]',
      skip: skip,
      () async {
        final (out, failed) = await answer('each_ai_path');
        expect(out, isEmpty);
        expect(failed, isTrue);
        expect(
          '${(await ask('each_ai_path')).stderr}',
          contains('has no `kind: ai` entry for this machine'),
        );
      },
    );

    test(
      'BK-FXR-58: tom_binaries_path prints nothing and names the missing '
      'kind: binaries entry [2027-01-02]',
      skip: skip,
      () async {
        expect((await answer('tom_binaries_path')).$1, isEmpty);
        expect(
          '${(await ask('tom_binaries_path')).stderr}',
          contains('has no `kind: binaries` entry for this machine'),
        );
      },
    );
  });

  // ---- C. a repos.yaml that cannot be read
  test(
    'BK-FXR-59: a repos.yaml that cannot be read - each_ai_path and '
    'tom_binaries_path print nothing and fail, no repo_structure.md '
    'fallback [2027-01-02]',
    skip: skip,
    () async {
      reposYaml().writeAsStringSync('repos: [this is: not, {valid\n');
      for (final fn in ['each_ai_path', 'tom_binaries_path']) {
        final (out, failed) = await answer(fn);
        expect(out, isEmpty, reason: '$fn prints nothing');
        expect(failed, isTrue, reason: '$fn fails');
      }
    },
  );
}
