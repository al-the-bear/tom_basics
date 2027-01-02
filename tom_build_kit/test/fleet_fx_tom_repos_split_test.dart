/// The fleet fixture `test_tom_repos_split.sh`, ported (al_the_bear
/// 05a_wst1a2b): `tom_repos --split` and the workspace findings of
/// `--check` (al_the_bear wsrepos2; repos.yaml version 2, decisions WS-1 (b)
/// presence decides, WS-2 (a) each workspace has its own repos.yaml).
///
/// The fixture (no network): a root repository (full mode, no .gitmodules)
/// whose version 1 repos.yaml lists everything, three of its entries
/// `kind: workspace`: `wa/` (cloned, holding the code entries `wa/one` and
/// `wa/inner/deep`, the fork `wa/x/f`, the link `wa/_ai` and the unmanaged
/// `wa/scratch`), `wa/inner` (a nested workspace, cloned) and `wc/` (NOT
/// cloned, with the upstream `wc/up` for host2 only); `tools` a code entry
/// of the root, `_ai` a `kind: ai` entry of the root.
///
/// The cases share one fixture in order, as the shell file did.
///
/// Test IDs: BK-FXR-18..28.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _rootBefore = r'''
# yaml-language-server: $schema=.tom/json-schema/repos/repos.schema.json
#
# The fixture root.
version: 1
root: {url: git@fixture:root.git, branch: main, description: "The fixture root."}
repos:
  # code (5)
  - {path: tools, url: git@fixture:tools.git, kind: code, branch: main, description: "Root code."}
  - {path: wa, url: git@fixture:wa.git, kind: workspace, branch: main, description: "Workspace a."}
  - {path: wa/one, url: git@fixture:one.git, kind: code, branch: main, description: "Code in wa."}
  - {path: wa/inner, url: git@fixture:inner.git, kind: workspace, branch: main, description: "Nested in wa."}
  - {path: wa/inner/deep, url: git@fixture:deep.git, kind: code, branch: main, description: "Code in wa/inner."}
  # forks (1)
  - {path: wa/x/f, url: git@fixture:f.git, kind: fork, branch: main, description: "A fork in wa."}
  # state
  - {path: _ai, url: git@fixture:_ai.git, kind: ai, branch: main, description: "The state."}
  # absent workspace
  - {path: wc, url: git@fixture:wc.git, kind: workspace, branch: main, description: "Workspace c."}
  - {path: wc/up, url: https://example.com/up.git, kind: upstream, pin: 0123456789abcdef0123456789abcdef01234567, hosts: [host2], description: "An upstream in wc."}
links:
  - {path: wa/_ai, target: ../shared}
unmanaged:
  # tool clones
  - {path: wa/scratch, notes: "a tool's own clone"}
''';

const _rootAfter = r'''
# yaml-language-server: $schema=.tom/json-schema/repos/repos.schema.json
#
# The fixture root.
version: 2
root: {url: git@fixture:root.git, branch: main, description: "The fixture root."}
repos:
  # code (2)
  - {path: tools, url: git@fixture:tools.git, kind: code, branch: main, description: "Root code."}
  - {path: wa, url: git@fixture:wa.git, kind: workspace, branch: main, description: "Workspace a."}
  # state
  - {path: _ai, url: git@fixture:_ai.git, kind: ai, branch: main, description: "The state."}
  # absent workspace
  - {path: wc, url: git@fixture:wc.git, kind: workspace, branch: main, description: "Workspace c."}
''';

const _waAfter = r'''
# yaml-language-server: $schema=../.tom/json-schema/repos/repos.schema.json
#
# repos.yaml of the workspace wa (version 2): the repositories, links and
# unmanaged clones below this folder, paths relative to it. The root's repos.yaml lists
# this workspace; tom_repos composes the files (.claude/skills/_lib/repos.py).
version: 2
workspace: {description: "Workspace a."}
repos:
  # code (2)
  - {path: one, url: git@fixture:one.git, kind: code, branch: main, description: "Code in wa."}
  - {path: inner, url: git@fixture:inner.git, kind: workspace, branch: main, description: "Nested in wa."}
  # forks (1)
  - {path: x/f, url: git@fixture:f.git, kind: fork, branch: main, description: "A fork in wa."}
links:
  - {path: _ai, target: ../shared}
unmanaged:
  # tool clones
  - {path: scratch, notes: "a tool's own clone"}
''';

void main() {
  final skip = pythonSkip;
  late Directory scratch;
  late HermeticGit git;
  late String r;
  late String beforeView;

  Future<(int, String)> run(List<String> args, {String? cwd}) async {
    final res = await Process.run(
      skillPython!,
      [
        p.join(fleetLib, 'tom_repos.py'),
        ...args,
        if (cwd == null) ...['--root', r],
        '--host',
        'host1',
      ],
      environment: git.env(),
      includeParentEnvironment: false,
      workingDirectory: cwd,
    );
    return (res.exitCode, '${res.stdout}${res.stderr}');
  }

  void expectRun((int, String) got, int want, String text) {
    expect(got.$1, want, reason: got.$2);
    expect(got.$2, contains(text));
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

  /// repos.py's whole view: every host, every workspace, columns 2-6.
  String view() {
    final res = Process.runSync(
      skillPython!,
      [
        p.join(fleetLib, 'repos.py'),
        p.join(r, 'repos.yaml'),
        '--root',
        r,
        '--all-hosts',
        '--all-workspaces',
        'entries',
      ],
      environment: git.env(),
      includeParentEnvironment: false,
    );
    final rows =
        '${res.stdout}'
            .split('\n')
            .where((l) => l.isNotEmpty)
            .map((l) => l.split('\t').skip(1).take(5).join('\t'))
            .toList()
          ..sort();
    return rows.join('\n');
  }

  List<String> rowsOf(String rel) =>
      file(rel).readAsLinesSync().where((l) => l.startsWith('  - ')).toList();

  setUpAll(() {
    if (skip != null) return;
    scratch = FleetScratch.create('tom_repos_split');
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
    for (final rel in [
      'tools',
      '_ai',
      'wa',
      'wa/one',
      'wa/inner',
      'wa/inner/deep',
      'wa/x/f',
      'wa/scratch',
    ]) {
      mkRepo(p.join(r, rel), 'git@fixture:${p.basename(rel)}.git');
    }
    Link(p.join(r, 'wa', '_ai')).createSync('../shared');
    file('repos.yaml').writeAsStringSync(_rootBefore);
  });

  test(
    'BK-FXR-18: before-split - each row inside a workspace is a placement '
    'finding naming its file; the absent wc is a note and nothing below '
    'it is checked [2027-01-02]',
    skip: skip,
    () async {
      final got = await run(['--check']);
      expectRun(
        got,
        1,
        'FINDING placement  wa/inner/deep: listed in repos.yaml, belongs into '
        'wa/inner/repos.yaml',
      );
      expect(
        got.$2,
        contains(
          'FINDING placement  wa/_ai: listed in repos.yaml, belongs into '
          'wa/repos.yaml',
        ),
      );
      expect(got.$2, contains('NOTE    wc: workspace not on this host'));
      expect(
        RegExp('missing .*wc').hasMatch(got.$2),
        isFalse,
        reason: 'the absent workspace or its upstream reported missing',
      );
    },
  );

  test(
    'BK-FXR-19: dry-run - --split prints the files and writes nothing '
    '[2027-01-02]',
    skip: skip,
    () async {
      expectRun(await run(['--split']), 0, '=== wa/inner/repos.yaml');
      expect(file('repos.yaml').readAsStringSync(), _rootBefore);
      expect(file('wa/repos.yaml').existsSync(), isFalse);
    },
  );

  test(
    'BK-FXR-20: apply-refused - --split --apply refuses while a workspace '
    'it would write into is not cloned; writes nothing [2027-01-02]',
    skip: skip,
    () async {
      expectRun(
        await run(['--split', '--apply']),
        1,
        'not cloned here, so its file cannot be written: wc',
      );
      expect(file('repos.yaml').readAsStringSync(), _rootBefore);
    },
  );

  test(
    'BK-FXR-21: apply - with wc cloned the files are written (rows as '
    'written, paths relative, group comments with their counts, links and '
    'unmanaged moved, the deepest workspace wins, hosts kept); the root '
    'becomes version 2 [2027-01-02]',
    skip: skip,
    () async {
      mkRepo(p.join(r, 'wc'), 'git@fixture:wc.git');
      beforeView = view();
      expectRun(
        await run(['--split', '--apply']),
        0,
        '7 row(s) moved into 3 workspace file(s)',
      );
      expect(file('repos.yaml').readAsStringSync(), _rootAfter);
      expect(file('wa/repos.yaml').readAsStringSync(), _waAfter);
      expect(rowsOf('wa/inner/repos.yaml'), [
        '  - {path: deep, url: git@fixture:deep.git, kind: code, branch: main, '
            'description: "Code in wa/inner."}',
      ]);
      expect(rowsOf('wc/repos.yaml'), [
        '  - {path: up, url: https://example.com/up.git, kind: upstream, pin: '
            '0123456789abcdef0123456789abcdef01234567, hosts: [host2], '
            'description: "An upstream in wc."}',
      ]);
    },
  );

  test(
    'BK-FXR-22: same-view - repos.py lists the same repositories as '
    'before the split [2027-01-02]',
    skip: skip,
    () => expect(view(), beforeView),
  );

  test(
    'BK-FXR-23: after-split-clean - tom_repos --apply then --check: clean '
    '[2027-01-02]',
    skip: skip,
    () async {
      await run(['--apply']);
      expectRun(await run(['--check']), 0, 'tom_repos: clean');
    },
  );

  test(
    'BK-FXR-24: absent-note - wc removed again: --check clean, wc not on '
    'this host [2027-01-02]',
    skip: skip,
    () async {
      final wc = Directory(p.join(r, 'wc'));
      final away = wc.renameSync(p.join(scratch.path, 'wc.away'));
      final got = await run(['--check']);
      expectRun(got, 0, 'tom_repos: clean');
      expect(got.$2, contains('NOTE    wc: workspace not on this host'));
      away.renameSync(wc.path);
    },
  );

  test(
    'BK-FXR-25: nothing-to-split - a second --split moves nothing '
    '[2027-01-02]',
    skip: skip,
    () async => expectRun(await run(['--split']), 0, 'nothing to split'),
  );

  test(
    'BK-FXR-26: find-root - started inside a workspace, the root\'s '
    'repos.yaml is found, the workspace\'s own passed over [2027-01-02]',
    skip: skip,
    () async => expectRun(
      await run(['--check'], cwd: p.join(r, 'wa', 'inner')),
      0,
      '$r, host host1, mode full',
    ),
  );

  test(
    'BK-FXR-27: two-files - an entry in the root\'s file and a '
    'workspace\'s: duplicate [2027-01-02]',
    skip: skip,
    () async {
      final yaml = file('repos.yaml');
      final after = yaml.readAsStringSync();
      yaml.writeAsStringSync(
        '$after  - {path: wa/one, url: git@fixture:one.git, kind: code, '
        'branch: main, description: "Twice."}\n',
      );
      expectRun(
        await run(['--check']),
        1,
        'FINDING duplicate  wa/one: listed in two files (wa/repos.yaml and '
        'repos.yaml)',
      );
      yaml.writeAsStringSync(after);
    },
  );

  test(
    'BK-FXR-28: exists - --split refuses a workspace that has a repos.yaml '
    'already [2027-01-02]',
    skip: skip,
    () async {
      final yaml = file('repos.yaml');
      final after = yaml.readAsStringSync();
      yaml.writeAsStringSync(
        '$after  - {path: wa/two, url: git@fixture:two.git, kind: code, '
        'branch: main, description: "New in the root file."}\n',
      );
      expectRun(
        await run(['--split']),
        1,
        'has a repos.yaml already (merge by hand): wa/repos.yaml',
      );
      yaml.writeAsStringSync(after);
    },
  );
}
