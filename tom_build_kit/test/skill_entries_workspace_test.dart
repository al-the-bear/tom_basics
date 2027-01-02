// BK-SKE: the entries the `:skill-*` commands walk (skillEntries) on a
// repos.yaml version 2 tree: a workspace is walked like code, an absent one
// not at all; the code reconcile walks the entries a merged workspace list
// added in the same run. The trees are built in the system temp folder,
// never the live workspace.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/skill/skill_common.dart';
import 'package:tom_build_kit/src/v2/skill/skill_reconcile_code.dart';
import 'package:tom_build_kit/src/v2/skill/skill_status.dart';
import 'helpers/fixture_paths.dart';

void main() {
  late Directory tmp;
  late String root;

  void gitInit(String rel) {
    final dir = rel.isEmpty ? root : p.join(root, rel);
    Directory(dir).createSync(recursive: true);
    final r = Process.runSync('git', ['init', '-q', dir]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_ske_');
    root = p.join(tmp.path, 'root');
    gitInit('');
    gitInit('wa');
    File(p.join(root, 'repos.yaml')).writeAsStringSync('''
version: 2
root: {url: git@example.org:o/root.git, branch: main}
repos:
  - {path: tools, url: git@example.org:o/tools.git, kind: code, branch: main}
  - {path: wa, url: git@example.org:o/wa.git, kind: workspace, branch: main}
  - {path: wc, url: git@example.org:o/wc.git, kind: workspace, branch: main}
  - {path: bin, url: git@example.org:o/bin.git, kind: binaries, branch: main}
''');
    File(p.join(root, 'wa', 'repos.yaml')).writeAsStringSync('''
version: 2
workspace: {description: "workspace a"}
repos:
  - {path: one, url: git@example.org:o/one.git, kind: code, branch: main}
  - {path: f, url: git@example.org:o/f.git, kind: fork, branch: tom/1}
''');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('BK-SKE-1: code takes the workspaces, an absent workspace is never '
      'walked, the order is repos.py\'s [2026-12-16]', () {
    final set = RepoSet.load(root: root, host: 'h1');
    final code = skillEntries(set, kinds: {'code', 'fork', 'upstream'});
    expect(
      [for (final e in code) '${e.rel}:${e.kind}'],
      ['wa/f:fork', 'wa/one:code', 'tools:code', 'wa:workspace'],
    );
    expect(
      [for (final e in skillEntries(set)) e.rel],
      ['wa/f', 'wa/one', 'bin', 'tools', 'wa'],
      reason: 'every kind, still without the absent wc',
    );
    expect(
      [
        for (final e in skillEntries(set, kinds: {'binaries'})) e.rel,
      ],
      ['bin'],
    );
  });

  test('BK-SKE-2: :skill-reconcile-code walks what a merged workspace list '
      'added in the same run; an absent workspace is never cloned '
      '[2026-12-16]', () async {
    final f = _WsFleet(p.join(tmp.path, 'fleet'));
    final base = f.base;
    final env = f.env;
    void git(String dir, List<String> args) => f.git(dir, args);
    void remote(String name, Map<String, String> files) =>
        f.remote(name, files);

    remote('root', {
      'repos.yaml': '''
version: 2
root: {url: git@fixture:root.git, branch: main}
repos:
  - {path: ws, url: git@fixture:ws.git, kind: workspace, branch: main}
  - {path: gone, url: git@fixture:gone.git, kind: workspace, branch: main}
''',
      '.gitignore': '/ws/\n/gone/\n',
    });
    remote('ws', {
      'repos.yaml': '''
version: 2
workspace: {description: "a workspace"}
repos:
  - {path: a, url: git@fixture:a.git, kind: code, branch: main}
''',
    });
    remote('a', {'a.txt': 'a\n'});
    remote('b', {'b.txt': 'b\n'});
    remote('gone', {'g.txt': 'g\n'});

    final tree = p.join(base, 'tree');
    git(base, ['clone', '-q', 'git@fixture:root.git', tree]);
    git(tree, ['clone', '-q', 'git@fixture:ws.git', 'ws']);
    git(p.join(tree, 'ws'), ['clone', '-q', 'git@fixture:a.git', 'a']);
    File(p.join(tree, 'ws', '.gitignore')).writeAsStringSync('/a/\n/b/\n');
    git(p.join(tree, 'ws'), ['add', '.gitignore']);
    git(p.join(tree, 'ws'), ['commit', '-qm', 'ignore']);
    git(p.join(tree, 'ws'), ['push', '-q', 'origin', 'main']);

    // Elsewhere the workspace's list gains the entry b.
    final other = p.join(base, 'other_ws');
    git(base, ['clone', '-q', 'git@fixture:ws.git', other]);
    final list = File(p.join(other, 'repos.yaml'));
    list.writeAsStringSync(
      '${list.readAsStringSync()}'
      '  - {path: b, url: git@fixture:b.git, kind: code, branch: main}\n',
    );
    git(other, ['commit', '-qam', 'b']);
    git(other, ['push', '-q', 'origin', 'main']);

    final run = SkillReconcileRun(
      set: RepoSet.load(root: tree, host: 'h1'),
      hold: true,
      gitEnvironment: env,
    );
    await run.run();
    expect(run.failed, isEmpty, reason: '${run.failed}');
    expect(
      File(p.join(tree, 'ws', 'b', 'b.txt')).existsSync(),
      isTrue,
      reason:
          'b, added by the merge of the workspace list, cloned in the '
          'same run',
    );
    expect(run.report.lookedAt, containsAll(['ws/a', 'ws', '', 'ws/b']));
    expect(
      Directory(p.join(tree, 'gone')).existsSync(),
      isFalse,
      reason: 'an absent workspace is never cloned',
    );
    expect(run.report.lookedAt, isNot(contains('gone')));
  });

  // The workspace cases of the fleet fixture test
  // fleet_fx_workspaces_fleet_test.dart that the :skill-* commands decide (al_the_bear 05a_wst1).
  test('BK-SKE-3: :skill-reconcile-code pushes a commit in an entry of a '
      'workspace\'s own list [2026-12-29]', () async {
    final f = _WsFleet(p.join(tmp.path, 'fleet'));
    f.remote('root', {
      'repos.yaml': '''
version: 2
root: {url: git@fixture:root.git, branch: main}
repos:
  - {path: wsx, url: git@fixture:wsx.git, kind: workspace, branch: main}
''',
      '.gitignore': '/wsx/\n',
    });
    f.remote('wsx', {
      'repos.yaml': '''
version: 2
workspace: {description: "a workspace"}
repos:
  - {path: lib, url: git@fixture:wslib.git, kind: code, branch: main}
''',
      '.gitignore': '/lib/\n',
    });
    f.remote('wslib', {'lib.txt': 'lib\n'});
    final tree = p.join(f.base, 'tree');
    f.git(f.base, ['clone', '-q', 'git@fixture:root.git', tree]);
    f.git(tree, ['clone', '-q', 'git@fixture:wsx.git', 'wsx']);
    f.git(p.join(tree, 'wsx'), ['clone', '-q', 'git@fixture:wslib.git', 'lib']);
    final lib = p.join(tree, 'wsx', 'lib');
    File(p.join(lib, 'recon1.txt')).writeAsStringSync('host1\n');
    f.git(lib, ['add', 'recon1.txt']);
    f.git(lib, ['commit', '-qm', 'host1 reconcile change']);

    final run = SkillReconcileRun(
      set: RepoSet.load(root: tree, host: 'h1'),
      hold: true,
      gitEnvironment: f.env,
    );
    await run.run();
    expect(run.failed, isEmpty, reason: '${run.failed}');
    expect(f.log('wslib', 'main'), contains('host1 reconcile change'));
    expect(run.report.lookedAt, contains('wsx/lib'));
  });

  test('BK-SKE-4: :skill-status has a workspace row for a present workspace '
      'and none for an absent one [2026-12-29]', () async {
    final run = SkillStatusRun(
      set: RepoSet.load(root: root, host: 'h1'),
      dryRun: true,
    );
    await run.run();
    final rows = [for (final r in run.repos) r.row()];
    expect(
      rows.where((r) => r.startsWith('REPO\twa\tworkspace\t')),
      hasLength(1),
      reason: rows.join('\n'),
    );
    expect(
      rows.where(
        (r) => r.split('\t')[1] == 'wc' || r.split('\t')[1].startsWith('wc/'),
      ),
      isEmpty,
      reason: 'wc is absent on this host',
    );
    expect([
      for (final r in run.repos) r.toJson()['path'],
    ], allOf(contains('wa'), isNot(contains('wc'))));
  });
}

/// A fleet of bare remotes named `git@fixture:<name>.git` (an `insteadOf`
/// rule of its own git configuration), with the merge drivers stubbed.
class _WsFleet {
  _WsFleet(this.base) : remotes = p.join(base, 'remotes') {
    final config = File(p.join(base, 'gitconfig'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
[user]
\tname = fixture
\temail = fixture@local
[init]
\tdefaultBranch = main
[protocol "file"]
\tallow = always
[url "${fixturePath(remotes)}/"]
\tinsteadOf = git@fixture:
[merge "generated-newer-wins"]
\tdriver = true
[merge "pubspec-lock-last-changed"]
\tdriver = true
''');
    env = {'GIT_CONFIG_GLOBAL': config.path, 'GIT_CONFIG_NOSYSTEM': '1'};
  }

  final String base;
  final String remotes;
  late final Map<String, String> env;

  String git(String dir, List<String> args) {
    final r = Process.runSync(
      'git',
      args,
      workingDirectory: dir,
      environment: env,
    );
    expect(r.exitCode, 0, reason: 'git $args in $dir: ${r.stderr}');
    return '${r.stdout}'.trim();
  }

  /// A bare remote with one commit of [files].
  void remote(String name, Map<String, String> files) {
    final work = p.join(base, 'work', name);
    Directory(work).createSync(recursive: true);
    git(work, ['init', '-q', '-b', 'main']);
    files.forEach((f, t) => File(p.join(work, f)).writeAsStringSync(t));
    git(work, ['add', '-A']);
    git(work, ['commit', '-qm', 'init']);
    git(base, ['clone', '-q', '--bare', work, p.join(remotes, '$name.git')]);
  }

  /// The commit subjects of [branch] on the remote [name].
  String log(String name, String branch) => git(base, [
    '--git-dir',
    p.join(remotes, '$name.git'),
    'log',
    '--format=%s',
    branch,
  ]);
}
