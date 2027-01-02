/// The fleet fixture `test_workspaces_fleet.sh`, ported (al_the_bear
/// 05a_wst1a2b): the fleet skills cover only the workspaces present on a
/// host (al_the_bear wsrepos3; repos.yaml version 2, decision WS-1 (b)
/// presence decides). The skills run through their scripts; the reconcile
/// and the status use the buildkit on PATH (`:skill-reconcile-code`,
/// `:skill-status`).
///
/// The fixture: a two-host [FixtureFleet], plus a workspace `wsx` (its own
/// remote, its own repos.yaml listing `lib`, a code repository below it)
/// that the root's repos.yaml lists as `kind: workspace`; host1 has `wsx`
/// and `wsx/lib` cloned, host2 has neither. Another session's clone of wsx
/// changes its list. The cases share the fleet in the shell file's order.
///
/// Test IDs: BK-FXR-114..125.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_fixture.dart';

void main() {
  final skip = skipWithout('buildkit') ?? pythonSkip;
  late Directory scratch;
  late HermeticGit git;
  late FixtureFleet fleet;
  late String h1;
  late String h2;
  late String u;
  late String otherWsx;

  String script(String skill) => p.join(fleetSkills!, skill, '$skill.sh');

  /// A skill's script run in [host] (`TOM_WS_ROOT` it): exit code and its
  /// whole output; stdin closed.
  Future<(int, String)> inHost(
    String host,
    String skill, [
    List<String> args = const [],
  ]) async {
    final proc = await Process.start(
      fixtureBash,
      [script(skill), ...args],
      environment: git.env({'TOM_WS_ROOT': host}),
      includeParentEnvironment: false,
      workingDirectory: host,
    );
    await proc.stdin.close();
    final out = proc.stdout.transform(utf8.decoder).join();
    final err = proc.stderr.transform(utf8.decoder).join();
    final rc = await proc.exitCode;
    return (rc, '${await out}${await err}');
  }

  bool has(String out, String pattern) =>
      RegExp(pattern, multiLine: true).hasMatch(out);

  void commitFile(String dir, String name, String content, String msg) {
    File(p.join(dir, name)).writeAsStringSync('$content\n');
    git.git(dir, ['add', '--', name]);
    git.git(dir, ['commit', '-q', '-m', msg]);
  }

  /// A bare remote [name] with one commit of [file].
  void bare(String name, String file, String content) {
    final w = p.join(scratch.path, 'work', name);
    Directory(w).createSync(recursive: true);
    git.git(w, ['init', '-q', '-b', 'main']);
    commitFile(w, file, content, 'init $name');
    git.git(w, ['clone', '-q', '--bare', w, fleet.remote(name)]);
  }

  String originLog(String name) =>
      '${git.git(fleet.remote(name), ['log', '--format=%s', 'main']).stdout}';

  /// Another session adds [path] (remote [name]) to wsx's list.
  void addToList(String path, String name) {
    File(p.join(otherWsx, 'repos.yaml')).writeAsStringSync(
      '  - {path: $path, url: "$u$name.git", kind: code, branch: main}\n',
      mode: FileMode.append,
    );
    git.git(otherWsx, ['commit', '-q', '-am', 'list $path']);
    git.git(otherWsx, ['push', '-q', 'origin', 'main']);
  }

  bool exists(String path) =>
      FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

  setUpAll(() async {
    if (skip != null) return;
    scratch = FleetScratch.create('workspaces_fleet');
    git = HermeticGit.create(scratch);
    fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    h1 = fleet.host(1);
    h2 = fleet.host(2);
    u = FixtureFleet.urlBase;
    bare('wslib', 'lib.txt', 'lib');
    bare('wslib2', 'lib2.txt', 'lib2');
    bare('wslib3', 'lib3.txt', 'lib3');
    final w = p.join(scratch.path, 'work', 'wsx');
    Directory(w).createSync(recursive: true);
    git.git(w, ['init', '-q', '-b', 'main']);
    File(p.join(w, 'repos.yaml')).writeAsStringSync(
      'version: 2\nworkspace: {description: "a fixture workspace"}\nrepos:\n'
      '  - {path: lib, url: "${u}wslib.git", kind: code, branch: main}\n',
    );
    File(p.join(w, '.gitignore')).writeAsStringSync('/lib/\n/lib2/\n/lib3/\n');
    git.git(w, ['add', '-A']);
    git.git(w, ['commit', '-q', '-m', 'init wsx']);
    git.git(w, ['clone', '-q', '--bare', w, fleet.remote('wsx')]);

    final yaml = File(p.join(h1, 'repos.yaml'));
    yaml.writeAsStringSync(
      yaml
          .readAsStringSync()
          .replaceFirst(RegExp(r'^version: 1$', multiLine: true), 'version: 2')
          .replaceFirst(
            RegExp(r'^repos:\n', multiLine: true),
            'repos:\n  - {path: wsx, url: "${u}wsx.git", kind: workspace, '
            'branch: main}\n',
          ),
    );
    File(p.join(h1, '.gitignore'))
        .writeAsStringSync('/wsx/\n', mode: FileMode.append);
    git.git(h1, ['add', 'repos.yaml', '.gitignore']);
    git.git(h1, ['commit', '-q', '-m', 'wsx is a workspace']);
    git.git(h1, ['push', '-q', 'origin', 'HEAD']);
    git.git(h2, ['pull', '-q', '--ff-only', 'origin', 'main']);
    git.git(scratch.path, ['clone', '-q', '${u}wsx.git', p.join(h1, 'wsx')]);
    git.git(scratch.path, [
      'clone',
      '-q',
      '${u}wslib.git',
      p.join(h1, 'wsx', 'lib'),
    ]);
    otherWsx = p.join(scratch.path, 'other_wsx');
    git.git(scratch.path, ['clone', '-q', '${u}wsx.git', otherWsx]);
  });
  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXR-114: pull-absent - tom_pull_code on host2 exits 0, the '
    'workspace is not cloned, the log names it as not on host2 '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await inHost(h2, 'tom_pull_code');
      expect(rc, 0, reason: out);
      expect(exists(p.join(h2, 'wsx')), isFalse);
      expect(out, contains('not on host2: wsx'));
    },
  );

  test(
    'BK-FXR-115: guard - tom_repo_present_or_clone of an absent workspace '
    'and of an entry below it: 0, nothing cloned, said why [2027-01-02]',
    skip: skip,
    () async {
      final r = await runSkillLib(
        'tom_repo_present_or_clone wsx && tom_repo_present_or_clone wsx/lib',
        lib: 'repos_lib.sh',
        env: git.env({'TOM_WS_ROOT': h2}),
        cwd: h2,
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(exists(p.join(h2, 'wsx')), isFalse);
      expect(
        '${r.stdout}${r.stderr}',
        contains('not on this host - not cloned'),
      );
    },
  );

  test(
    'BK-FXR-116: pull-reread - wsx\'s list gains lib2 elsewhere: '
    'tom_pull_code on host1 pulls wsx and clones lib2 in the same run, '
    'the log names the round and wsx as on host1 [2027-01-02]',
    skip: skip,
    () async {
      addToList('lib2', 'wslib2');
      final (rc, out) = await inHost(h1, 'tom_pull_code');
      expect(rc, 0, reason: out);
      expect(File(p.join(h1, 'wsx', 'lib2', 'lib2.txt')).existsSync(), isTrue);
      expect(out, contains('entries a pulled repos.yaml added'));
      expect(out, contains('workspaces on host1: wsx'));
    },
  );

  test(
    'BK-FXR-117: push - a commit in wsx/lib on host1: tom_push_code pushes '
    'it [2027-01-02]',
    skip: skip,
    () async {
      commitFile(
        p.join(h1, 'wsx', 'lib'),
        'pushed.txt',
        'from host1',
        'host1 work in the workspace',
      );
      final (_, out) = await inHost(h1, 'tom_push_code');
      expect(
        originLog('wslib'),
        contains('host1 work in the workspace'),
        reason: out,
      );
    },
  );

  test(
    'BK-FXR-118: push - on host2 the push names the workspace as not there '
    'and touches nothing of it [2027-01-02]',
    skip: skip,
    () async {
      final (_, out) = await inHost(h2, 'tom_push_code');
      expect(out, contains('not on host2: wsx'));
      expect(exists(p.join(h2, 'wsx')), isFalse);
    },
  );

  test(
    'BK-FXR-119: reconcile - host1\'s reconcile exits 0, its workspace work '
    'is on origin, and the entry the merged workspace list added (lib3) is '
    'cloned in the same run (buildkit\'s re-read) [2027-01-02]',
    skip: skip,
    () async {
      commitFile(
        p.join(h1, 'wsx', 'lib'),
        'recon1.txt',
        'host1',
        'host1 reconcile change',
      );
      commitFile(
        p.join(h2, 'libs', 'lib'),
        'recon2.txt',
        'host2',
        'host2 reconcile change',
      );
      addToList('lib3', 'wslib3');
      final (rc, out) = await inHost(h1, 'tom_reconcile_code', [
        '--dirty=hold',
      ]);
      expect(rc, 0, reason: out);
      expect(originLog('wslib'), contains('host1 reconcile change'));
      expect(File(p.join(h1, 'wsx', 'lib3', 'lib3.txt')).existsSync(), isTrue);
    },
  );

  test(
    'BK-FXR-120: reconcile - host2\'s reconcile exits 0 without the '
    'workspace, and its work is on origin [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await inHost(h2, 'tom_reconcile_code', [
        '--dirty=hold',
      ]);
      expect(rc, 0, reason: out);
      expect(exists(p.join(h2, 'wsx')), isFalse);
      expect(originLog('lib'), contains('host2 reconcile change'));
    },
  );

  test(
    'BK-FXR-121: reconcile - host1 converges: its libs/lib has host2\'s '
    'change [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await inHost(h1, 'tom_reconcile_code', [
        '--dirty=hold',
      ]);
      expect(rc, 0, reason: out);
      expect(
        '${git.git(p.join(h1, 'libs', 'lib'), ['log', '--format=%s']).stdout}',
        contains('host2 reconcile change'),
      );
    },
  );

  test(
    'BK-FXR-122: fleet-report - the fleet\'s convergence check compares wsx '
    'on host1 only (no drift) and says not on host2; the run report names '
    'each host\'s workspaces [2027-01-02]',
    skip: skip,
    () async {
      // host1 is local, host2 is reached through an ssh stub that runs the
      // remote command in place.
      const snippet = r'''
cd "$2" || exit 9
export TOM_WS_ROOT="$2"
source "$1/fleet_run_lib.sh"
ssh() { local last; for last in "$@"; do :; done; bash -c "$last"; }
FR_IDS=(host1 host2); FR_SSHS=(- fixture@host2); FR_ROOTS=("$2" "$3"); FR_SHELLS=(bash bash); FR_ORDER=(0 1)
_fr_workspace_convergence; echo "drift=$?"
_fr_ledger_result host1 ok; _fr_ledger_net host1 local
_fr_ledger_result host2 ok; _fr_ledger_net host2 online
_fr_render_run_report "fixture"
''';
      final r = await Process.run(
        fixtureBash,
        ['-c', snippet, '_', fixturePath(fleetLib), h1, h2],
        environment: git.env({'TOM_WS_ROOT': h1}),
        includeParentEnvironment: false,
        workingDirectory: h1,
      );
      final out = '${r.stdout}${r.stderr}';
      expect(out, contains('drift=0'));
      expect(
        has(out, r'wsx: host1=[0-9a-f]*   \(not on host2\)'),
        isTrue,
        reason: out,
      );
      expect(has(out, r'^  host1 +wsx$'), isTrue, reason: out);
      expect(
        has(out, r'^  host2 +\(none\)   not on host2: wsx'),
        isTrue,
        reason: out,
      );
    },
  );

  test(
    'BK-FXR-123: status - tom_fleet_status names host1\'s workspaces '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (_, out) = await inHost(h1, 'tom_fleet_status', [
        '--hosts',
        'host1',
      ]);
      expect(has(out, r'^    host1  wsx$'), isTrue, reason: out);
    },
  );

  test(
    'BK-FXR-124: status - tom_fleet_status names wsx as not on host2 '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (_, out) = await inHost(h2, 'tom_fleet_status', [
        '--hosts',
        'host2',
      ]);
      expect(
        has(out, r'^    host2  \(none\)   not on host2: wsx'),
        isTrue,
        reason: out,
      );
    },
  );

  test(
    'BK-FXR-125: clone - tom_clone of a new tree clones the workspace and '
    'the entries of its own list, and the log names the workspaces '
    '[2027-01-02]',
    skip: skip,
    () async {
      final tree = p.join(scratch.path, 'newtree');
      final r = await Process.run(
        fixtureBash,
        [script('tom_clone'), tree, '--url', '${u}root.git', '--host', 'host1'],
        environment: git.env({'TOM_REPOS_HOST': 'host1'}),
        includeParentEnvironment: false,
        workingDirectory: scratch.path,
      );
      final out = '${r.stdout}${r.stderr}';
      expect(exists(p.join(tree, 'wsx', '.git')), isTrue, reason: out);
      expect(exists(p.join(tree, 'wsx', 'lib', '.git')), isTrue);
      expect(exists(p.join(tree, 'wsx', 'lib3', '.git')), isTrue);
      expect(out, contains('workspaces on host1: wsx'));
    },
  );
}
