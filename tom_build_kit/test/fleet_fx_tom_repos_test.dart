/// The fleet fixture `test_tom_repos.sh`, ported (al_the_bear 05a_wst1a2b):
/// `tom_repos --check` / `--apply` against repos.yaml (al_the_bear
/// 01b_wslayout-16).
///
/// The fixture (no network): a root repository holding `a/` (an independent
/// clone, kind binaries - before the cutover every code entry is a gitlink,
/// independent clones are binaries, ai, upstream), `a/up/` (an upstream
/// inside `a`, pinned to its HEAD), the link `a/_ai -> ../shared`, `g/` (a
/// gitlink of the root, kind code), repos.yaml and the real root's schema.
/// The parents ignore their independent children by hand, as before the
/// cutover.
///
/// The cases share one fixture in order, as the shell file did: each puts
/// back what it changed; from BK-FXR-12 on the tree is after the cutover.
///
/// Test IDs: BK-FXR-1..17.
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
  late String r;
  late String pin;
  late String keep;

  String helper() => p.join(fleetLib, 'tom_repos.py');

  Future<(int, String)> run(List<String> args) async {
    final res = await Process.run(
      skillPython!,
      [helper(), ...args, '--root', r, '--host', 'host1'],
      environment: git.env(),
      includeParentEnvironment: false,
    );
    return (res.exitCode, '${res.stdout}${res.stderr}');
  }

  void expectRun((int, String) got, int want, [String? pattern]) {
    expect(got.$1, want, reason: got.$2);
    if (pattern != null) {
      expect(RegExp(pattern).hasMatch(got.$2), isTrue, reason: got.$2);
    }
  }

  void mkRepo(String dir, String url) {
    Directory(dir).createSync(recursive: true);
    git.git(dir, ['init', '-q', '-b', 'main']);
    git.git(dir, ['remote', 'add', 'origin', url]);
    File(p.join(dir, 'README')).writeAsStringSync('${p.basename(dir)}\n');
    git.git(dir, ['add', 'README']);
    git.git(dir, ['commit', '-q', '-m', 'init']);
  }

  File file(String rel) => File(p.join(r, rel));
  String ignores() =>
      file('.gitignore').readAsStringSync() +
      file('a/.gitignore').readAsStringSync();

  setUpAll(() {
    if (skip != null) return;
    scratch = FleetScratch.create('tom_repos');
    git = HermeticGit.create(scratch);
    r = p.join(scratch.path, 'root');
    Directory(p.join(r, '.tom', 'json-schema', 'repos'))
        .createSync(recursive: true);
    Directory(p.join(r, 'shared')).createSync();
    File(
      p.join(fleetRoot, '.tom', 'json-schema', 'repos', 'repos.schema.json'),
    ).copySync(p.join(r, '.tom', 'json-schema', 'repos', 'repos.schema.json'));
    git.git(r, ['init', '-q', '-b', 'main']);
    git.git(r, ['remote', 'add', 'origin', 'git@fixture:root.git']);
    writeFleetYaml(r, 'host1', [
      (
        id: 'host1',
        ssh: null,
        root: r,
        shell: 'bash',
        ai: true,
        build: null,
        platform: null,
      ),
    ]);
    mkRepo(p.join(r, 'a'), 'git@fixture:a.git');
    mkRepo(p.join(r, 'a', 'up'), 'https://example.com/up.git');
    mkRepo(p.join(r, 'g'), 'git@fixture:g.git');
    pin = '${git.git(p.join(r, 'a', 'up'), ['rev-parse', 'HEAD']).stdout}'
        .trim();
    Link(p.join(r, 'a', '_ai')).createSync('../shared');
    file('a/.gitignore').writeAsStringSync('/up/\n/_ai\n');
    file(
      '.gitignore',
    ).writeAsStringSync('/a/\n/shared/\n# hand-written line kept by --apply\n');
    file('.gitmodules').writeAsStringSync(
      '[submodule "g"]\n\tpath = g\n\turl = git@fixture:g.git\n',
    );
    final g = '${git.git(p.join(r, 'g'), ['rev-parse', 'HEAD']).stdout}'.trim();
    git.git(r, ['update-index', '--add', '--cacheinfo', '160000,$g,g']);
    keep =
        '''
# yaml-language-server: \$schema=.tom/json-schema/repos/repos.schema.json
version: 1
root: {url: git@fixture:root.git, branch: main, description: "The fixture root."}
repos:
  - {path: a, url: git@fixture:a.git, kind: binaries, branch: main, description: "Fixture binaries, with an upstream inside."}
  - {path: g, url: git@fixture:g.git, kind: code, branch: main, description: "Fixture code, a gitlink of the root."}
  - {path: a/up, url: https://example.com/up.git, kind: upstream, pin: $pin, description: "A pinned fixture upstream."}
links:
  - {path: a/_ai, target: ../shared}
''';
    file('repos.yaml').writeAsStringSync(keep);
  });

  test(
    'BK-FXR-1: reduced-clean - with the root\'s .gitmodules: mode reduced, '
    'exit 0, the gitlink g not reported unknown [2027-01-02]',
    skip: skip,
    () async {
      final got = await run(['--check']);
      expectRun(got, 0, 'mode reduced');
      expect(RegExp(r'unknown.* g:').hasMatch(got.$2), isFalse);
    },
  );

  test(
    'BK-FXR-2: url - a\'s origin differs from repos.yaml: finding url '
    '[2027-01-02]',
    skip: skip,
    () async {
      final a = p.join(r, 'a');
      git.git(a, ['remote', 'set-url', 'origin', 'git@fixture:other.git']);
      expectRun(await run(['--check']), 1, 'FINDING url .*a:');
      git.git(a, ['remote', 'set-url', 'origin', 'git@fixture:a.git']);
    },
  );

  test(
    'BK-FXR-3: branch - a on another branch: finding branch [2027-01-02]',
    skip: skip,
    () async {
      final a = p.join(r, 'a');
      git.git(a, ['checkout', '-q', '-b', 'feature']);
      expectRun(await run(['--check']), 1, 'FINDING branch .*a: on feature');
      git.git(a, ['checkout', '-q', 'main']);
    },
  );

  test(
    'BK-FXR-4: pin - up\'s HEAD moved past the pin: finding pin '
    '[2027-01-02]',
    skip: skip,
    () async {
      final up = p.join(r, 'a', 'up');
      File(p.join(up, 'README'))
          .writeAsStringSync('more\n', mode: FileMode.append);
      git.git(up, ['commit', '-q', '-am', 'more']);
      expectRun(await run(['--check']), 1, 'FINDING pin .*a/up:');
      git.git(up, ['reset', '-q', '--hard', pin]);
    },
  );

  test(
    'BK-FXR-5: link - a/_ai missing: finding link [2027-01-02]',
    skip: skip,
    () async {
      final link = Link(p.join(r, 'a', '_ai'))..deleteSync();
      expectRun(await run(['--check']), 1, 'FINDING link .*a/_ai');
      link.createSync('../shared');
    },
  );

  test(
    'BK-FXR-6: link-dangling - a/_ai\'s target gone (as a Windows file '
    'symlink to a folder looks to native programs): finding link '
    '[2027-01-02]',
    skip: skip,
    () async {
      final shared = Directory(p.join(r, 'shared'));
      final away = shared.renameSync(p.join(r, 'shared.away'));
      expectRun(
        await run(['--check']),
        1,
        'FINDING link .*a/_ai: does not resolve',
      );
      away.renameSync(shared.path);
    },
  );

  test(
    'BK-FXR-7: unknown - a stray repository a/stray: finding unknown '
    '[2027-01-02]',
    skip: skip,
    () async {
      final stray = Directory(p.join(r, 'a', 'stray'))..createSync();
      git.git(stray.path, ['init', '-q']);
      expectRun(await run(['--check']), 1, 'FINDING unknown .*a/stray');
      stray.deleteSync(recursive: true);
    },
  );

  test(
    'BK-FXR-8: gitmodules - g\'s .gitmodules url differs from repos.yaml: '
    'finding gitmodules [2027-01-02]',
    skip: skip,
    () async {
      final gm = file('.gitmodules');
      final was = gm.readAsStringSync();
      gm.writeAsStringSync(
        '[submodule "g"]\n\tpath = g\n\turl = git@fixture:elsewhere.git\n',
      );
      expectRun(
        await run(['--check']),
        1,
        'FINDING gitmodules .*g: .gitmodules url',
      );
      gm.writeAsStringSync(was);
    },
  );

  test(
    'BK-FXR-9: ignore - a no longer ignores up (reduced mode checks the '
    'hand-written ignore lines with git check-ignore) [2027-01-02]',
    skip: skip,
    () async {
      file('a/.gitignore').writeAsStringSync('/_ai\n');
      expectRun(
        await run(['--check']),
        1,
        'FINDING ignore .*a: does not ignore up',
      );
      file('a/.gitignore').writeAsStringSync('/up/\n/_ai\n');
    },
  );

  test(
    'BK-FXR-10: description - an entry without one is a finding (the '
    'schema keeps it optional), the root without one the same, an empty '
    'one fails the schema [2027-01-02]',
    skip: skip,
    () async {
      final yaml = file('repos.yaml');
      yaml.writeAsStringSync(
        keep.replaceFirst(
          ', description: "Fixture code, a gitlink of the root."',
          '',
        ),
      );
      var got = await run(['--check']);
      expectRun(got, 1, 'FINDING description .*g: entry without description');
      expect(
        got.$2,
        isNot(contains('FINDING schema')),
        reason: 'a missing description failed the schema',
      );
      yaml.writeAsStringSync(
        keep.replaceFirst(', description: "The fixture root."', ''),
      );
      expectRun(
        await run(['--check']),
        1,
        'FINDING description .*root: no description',
      );
      yaml.writeAsStringSync(
        keep.replaceFirst(
          'description: "Fixture code, a gitlink of the root."',
          'description: ""',
        ),
      );
      got = await run(['--check']);
      expectRun(got, 1, 'FINDING schema .*description');
      yaml.writeAsStringSync(keep);
    },
  );

  test(
    'BK-FXR-11: clean again; apply-refused - --apply in reduced mode '
    'writes nothing, exit 1 [2027-01-02]',
    skip: skip,
    () async {
      expectRun(await run(['--check']), 0, 'clean');
      final before = ignores();
      expectRun(await run(['--apply']), 1, 'reduced mode');
      expect(ignores(), before, reason: '.gitignore changed');
    },
  );

  test(
    'BK-FXR-12: full-no-block - after the cutover (no .gitmodules, g an '
    'independent clone) the missing generated blocks are findings '
    '[2027-01-02]',
    skip: skip,
    () async {
      // The shell fixture's `git rm -q --cached g` failed unseen (staged
      // content differing from HEAD and the file): the gitlink goes for real.
      git.git(r, ['rm', '-q', '-f', '--cached', 'g']);
      file('.gitmodules').deleteSync();
      final got = await run(['--check']);
      expectRun(got, 1, 'FINDING block .*no generated block');
      expect(got.$2, contains('mode full'));
    },
  );

  test(
    'BK-FXR-13: apply - --apply writes the blocks, keeps the lines outside '
    'them, and --check is clean [2027-01-02]',
    skip: skip,
    () async {
      expectRun(await run(['--apply']), 0, 'changed');
      final root = file('.gitignore').readAsLinesSync();
      expect(root, contains('# hand-written line kept by --apply'));
      expect(root, contains('/g/'));
      expect(file('a/.gitignore').readAsLinesSync(), contains('/up/'));
      expectRun(await run(['--check']), 0, 'clean');
    },
  );

  test(
    'BK-FXR-14: idempotent - a second --apply changes nothing '
    '[2027-01-02]',
    skip: skip,
    () async {
      final snap = ignores();
      expectRun(await run(['--apply']), 0, ' 0 .gitignore');
      expect(ignores(), snap);
    },
  );

  test(
    'BK-FXR-15: stale-block - an edited block is a finding; --apply '
    'repairs it [2027-01-02]',
    skip: skip,
    () async {
      final a = file('a/.gitignore');
      a.writeAsStringSync(
        a.readAsStringSync().replaceAll(
          RegExp(r'^/up/$', multiLine: true),
          '/upp/',
        ),
      );
      expectRun(
        await run(['--check']),
        1,
        'FINDING block .*a/.gitignore: generated block differs',
      );
      await run(['--apply']);
      expectRun(await run(['--check']), 0, 'clean');
    },
  );

  test(
    'BK-FXR-16: the repo-based quests of an _ai entry (a clone, a worktree '
    'of .quest-repos/) are no unknown repositories; a stray elsewhere in '
    'the entry still is (02_aifmt-1) [2027-01-02]',
    skip: skip,
    () async {
      final ai2 = p.join(r, 'ai2');
      mkRepo(ai2, 'git@fixture:ai2.git');
      final lines = file('repos.yaml')
          .readAsLinesSync()
          .where(
            (l) => l != 'links:' && !l.startsWith('  - {path: a/_ai, target'),
          )
          .toList();
      file('repos.yaml').writeAsStringSync(
        '${lines.join('\n')}\n'
        '  - {path: ai2, url: git@fixture:ai2.git, kind: ai, branch: main, '
        'description: "A fixture _ai."}\n'
        'links:\n  - {path: a/_ai, target: ../shared}\n',
      );
      File(p.join(ai2, '.gitignore'))
          .writeAsStringSync('/quests/qx/\n/quests/qy/\n/.quest-repos/\n');
      mkRepo(p.join(ai2, 'quests', 'qx'), 'git@fixture:qx.git');
      git.git(scratch.path, [
        'clone',
        '-q',
        '--bare',
        p.join(ai2, 'quests', 'qx'),
        p.join(ai2, '.quest-repos', 'multi.git'),
      ]);
      git.git(p.join(ai2, '.quest-repos', 'multi.git'), [
        'worktree',
        'add',
        '-q',
        '-b',
        'quest/qy',
        p.join(ai2, 'quests', 'qy'),
      ]);
      await run(['--apply']);
      expectRun(await run(['--check']), 0, 'clean');
      mkRepo(p.join(ai2, 'stray2'), 'git@fixture:stray2.git');
      final got = await run(['--check']);
      expectRun(got, 1, 'FINDING unknown .*ai2/stray2');
      expect(RegExp('unknown.*quests/').hasMatch(got.$2), isFalse);
      Directory(p.join(ai2, 'stray2')).deleteSync(recursive: true);
    },
  );

  test(
    'BK-FXR-17: release-worktree - a release branch\'s worktree beside its '
    'clone (a@release-1.0.0, as tomAi_createBranch makes it) is no unknown '
    'repository (13c_cex1) [2027-01-02]',
    skip: skip,
    () async {
      git.git(p.join(r, 'a'), [
        'worktree',
        'add',
        '-q',
        '-b',
        'release/1.0.0',
        p.join(r, 'a@release-1.0.0'),
      ]);
      File(p.join(r, '.git', 'info', 'exclude'))
          .writeAsStringSync('/a@release-1.0.0/\n', mode: FileMode.append);
      final got = await run(['--check']);
      expectRun(got, 0, 'clean');
      expect(RegExp('unknown.*a@release').hasMatch(got.$2), isFalse);
    },
  );
}
