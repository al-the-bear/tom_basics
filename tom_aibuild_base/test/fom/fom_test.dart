/// The FOM loaded from a workspace model on the fixture tree
/// (test/model/fixture.dart): the fleet setup and the build-artefact kinds
/// read into the generated FOM classes, this host's id, the repositories a
/// host has, and how far a clone is from its upstream.
///
/// Test IDs: AIBBAS-FOM-1..8.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/fom.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import '../model/fixture.dart';

void main() {
  late ModelFixture f;

  Future<Fom> load() async =>
      Fom.load(await WorkspaceModel.discover(f.abs('tools'), host: 'h1'));

  setUp(() => f = ModelFixture.create());
  tearDown(() => f.delete());

  void git(String rel, List<String> args) {
    final r = Process.runSync('git', [
      '-C',
      f.abs(rel),
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      '-c',
      'commit.gpgsign=false',
      ...args,
    ]);
    if (r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
  }

  test('AIBBAS-FOM-1: the fleet setup is read into the generated FleetFile; '
      'one Fom per model', () async {
    final fom = await load();
    final fleet = fom.fleet!;
    expect(fleet.record, isNotNull);
    expect(fleet.record!.driver, 'h1');
    expect(fleet.driver, 'h1');
    expect(fleet.privateNames, ['secret-host']);
    expect(fleet.hosts.map((h) => h.id), ['h1', 'h2']);
    final h1 = fleet.host('h1')!;
    expect(
      [h1.ssh, h1.root, h1.shell, h1.ai, h1.build, h1.platform],
      ['me@10.0.0.1', '/r', 'bash', true, true, 'darwin-arm64'],
    );
    expect(fleet.host('h2')!.build, isFalse);
    expect(identical(Fom.load(fom.model), fom), isTrue);
    expect(fom.problems, isEmpty);
  });

  test('AIBBAS-FOM-2: a fleet setup the generated reader refuses is a '
      'problem naming the field; none at all is null', () async {
    f.write('.tom/fleet.yaml', 'version: 1\nhosts:\n  - {id: h1, root: /r}\n');
    var fom = await load();
    expect(fom.fleet, isNull);
    expect(fom.problems.single.path, '.tom/fleet.yaml');
    expect(fom.problems.single.message, contains('required at "/driver"'));
    File(f.abs('.tom/fleet.yaml')).deleteSync();
    fom = await load();
    expect(fom.fleet, isNull);
    expect(fom.problems, isEmpty);
  });

  test('AIBBAS-FOM-3: the build-artefact kinds: the root\'s file read into '
      'the generated BuildArtefactsFile, else the built-in list', () async {
    var fom = await load();
    expect(fom.buildArtefacts.source, isNull);
    expect(
      fom.buildArtefacts.kinds.length,
      BuildArtefacts.builtIn.kinds.length,
    );
    f.write(
      '.tom/build_artefacts.yaml',
      'kinds:\n  - {id: stamp, patterns: ["*.stamp.dart"]}\n'
          '  - {id: lock, title: Locks, patterns: [pubspec.lock], where: peer}\n',
    );
    fom = await load();
    final a = fom.buildArtefacts;
    expect(a.source, isNotNull);
    expect(
      [for (final k in a.kinds) '${k.id} ${k.title} ${k.where.name}'],
      ['stamp stamp always', 'lock Locks peer'],
    );
    expect(a.kindOf('lib/x.stamp.dart')?.id, 'stamp');
    expect(a.kindOf('pubspec.lock'), isNull);
    expect(a.kindOf('pubspec.lock', peer: true)?.id, 'lock');
  });

  test('AIBBAS-FOM-4: a build-artefact list that does not read falls back to '
      'the built-in list, with the problem', () async {
    f.write('.tom/build_artefacts.yaml', 'kinds:\n  - {patterns: [x]}\n');
    final fom = await load();
    expect(identical(fom.buildArtefacts, BuildArtefacts.builtIn), isTrue);
    expect(fom.problems.single.path, '.tom/build_artefacts.yaml');
    expect(fom.problems.single.message, contains('/kinds/0/id'));
  });

  test('AIBBAS-FOM-5: this host\'s id: .tom/machine_id first, else the first '
      'host whose hostnames match', () async {
    final fom = await load();
    expect(fom.hostId(hostname: 'h1-laptop'), 'h1');
    expect(fom.hostId(hostname: 'H1X'), 'h1');
    expect(fom.hostId(hostname: 'nobody'), isNull);
    f.write('.tom/machine_id', 'h2\n');
    expect(fom.hostId(hostname: 'h1-laptop'), 'h2');
  });

  test('AIBBAS-FOM-6: the repositories a host has: entries without hosts:, '
      'those naming it, nothing below a workspace it does not have', () async {
    f.write(
      'repos.yaml',
      '$rootReposFile  - {path: od, url: "git@x:o/od.git", kind: code, '
          'branch: main, hosts: []}\n',
    );
    final fom = await load();
    final h1 = [for (final e in fom.repositoriesOf('h1')) e.path];
    expect(h1, containsAll(['_ai', 'tools', 'wa', 'wa/pkg/one', 'gone']));
    expect(h1, isNot(contains('other')));
    expect(h1, isNot(contains('od')));
    expect([
      for (final e in fom.repositoriesOf('elsewhere')) e.path,
    ], contains('other'));
  });

  test('AIBBAS-FOM-7: how far a clone is from its upstream, from the local '
      'refs', () async {
    // tools gets an upstream: a bare clone of itself, one commit apart each
    // way.
    git('tools', ['commit', '-q', '--allow-empty', '-m', 'base']);
    final bare = p.join(f.root, '..', 'tools_upstream.git');
    expect(
      Process.runSync('git', [
        'clone',
        '-q',
        '--bare',
        f.abs('tools'),
        bare,
      ]).exitCode,
      0,
    );
    git('tools', ['remote', 'add', 'origin', bare]);
    git('tools', ['fetch', '-q', 'origin']);
    final branch =
        '${Process.runSync('git', ['-C', f.abs('tools'), 'branch', '--show-current']).stdout}'
            .trim();
    git('tools', ['branch', '-q', '--set-upstream-to', 'origin/$branch']);
    var fom = await load();
    var lag = fom.lagOf('tools');
    expect(
      [lag.branch, lag.upstream, lag.ahead, lag.behind, lag.even],
      [branch, 'origin/$branch', 0, 0, true],
    );
    git('tools', ['commit', '-q', '--allow-empty', '-m', 'local']);
    // Another clone pushes two commits to the upstream.
    final other = p.join(f.root, '..', 'tools_other');
    Process.runSync('git', ['clone', '-q', bare, other]);
    for (final m in ['u1', 'u2']) {
      Process.runSync('git', [
        '-C',
        other,
        '-c',
        'user.name=t',
        '-c',
        'user.email=t@t',
        '-c',
        'commit.gpgsign=false',
        'commit',
        '-q',
        '--allow-empty',
        '-m',
        m,
      ]);
    }
    Process.runSync('git', ['-C', other, 'push', '-q']);
    git('tools', ['fetch', '-q', 'origin']);
    fom = await load();
    lag = fom.lagOf('tools');
    expect([lag.ahead, lag.behind, lag.even, lag.problem], [1, 2, false, null]);
    expect(fom.lagsOf('h1').keys, containsAll(['tools', '_ai', 'wa']));
  });

  test(
    'AIBBAS-FOM-8: no clone and no upstream are said, never thrown',
    () async {
      final fom = await load();
      expect(fom.lagOf('gone').problem, 'not cloned on this host');
      expect(fom.lagOf('stray').problem, anyOf('no upstream', 'detached head'));
      expect(fom.lagOf('stray').even, isFalse);
      expect(fom.lagsOf('h1').containsKey('gone'), isFalse);
    },
  );
}
