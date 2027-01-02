/// The fleet builder of the fleet fixture tests (`FixtureFleet`, the Dart
/// port of `make_fixture_repos.sh`; al_the_bear 05a_wst1a2a): the shape the
/// shell fixtures get, and a copy that works on its own paths - fetch and
/// push reach the copy's origins, nothing names the template.
///
/// Test IDs: BK-FXK-1..3.
@TestOn('vm')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  late Directory scratch;
  late HermeticGit git;

  setUp(() {
    if (fleetSkip != null) return;
    scratch = FleetScratch.create('fleet_builder');
    git = HermeticGit.create(scratch);
  });
  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXK-1: the shape of make_fixture_repos.sh - every entry cloned '
    'where repos.yaml says, only2 on host2 only, the fork on its series '
    'branch, up detached at its pin, the link, the machine id and '
    'fleet.yaml [2027-01-02]',
    skip: fleetSkip,
    () async {
      final f = await FixtureFleet.create(
        Directory(p.join(scratch.path, 'fleet')),
        git,
      );
      for (var n = 1; n <= 2; n++) {
        final h = f.host(n);
        for (final path in [
          'code/app',
          'code/app/inner',
          'libs/lib',
          'forks/fork',
          'state/_ai',
          'bin/tom_binaries',
          'up/up',
        ]) {
          expect(
            Directory(p.join(h, path, '.git')).existsSync(),
            isTrue,
            reason: 'host$n $path',
          );
        }
        expect(Directory(p.join(h, 'only2')).existsSync(), n == 2);
        expect(Directory(p.join(h, 'up', 'ondemand')).existsSync(), isFalse);
        expect(
          File(p.join(h, '.tom', 'machine_id')).readAsStringSync().trim(),
          'host$n',
        );
        expect(File(p.join(h, '.tom', 'tom_root.yaml')).existsSync(), isTrue);
        expect(
          Link(p.join(h, 'wsA', '_ai')).targetSync(),
          p.join('..', 'state', '_ai'),
        );
        final fleetYaml = File(p.join(h, '.tom', 'fleet.yaml'))
            .readAsStringSync();
        expect(fleetYaml, contains('driver: host1'));
        expect(fleetYaml, contains('root: "${f.host(1)}"'));
        expect(fleetYaml, contains('root: "${f.host(2)}"'));
        expect(
          '${git.git(p.join(h, 'forks', 'fork'), ['rev-parse', '--abbrev-ref', 'HEAD']).stdout}'
              .trim(),
          FixtureFleet.forkBranch,
        );
        expect(
          '${git.git(p.join(h, 'up', 'up'), ['rev-parse', 'HEAD']).stdout}'
              .trim(),
          f.upPin,
        );
        expect(
          File(p.join(h, 'code', 'app', 'lib', 'app.versioner.dart'))
              .existsSync(),
          isTrue,
        );
        expect(
          File(p.join(h, 'code', 'app', '.git', 'info', 'exclude'))
              .readAsStringSync(),
          contains('/inner/'),
        );
      }
      final repos = File(p.join(f.host(1), 'repos.yaml')).readAsStringSync();
      expect(repos, contains('url: "git@fxdart:app.git"'));
      expect(repos, contains('pin: ${f.upPin}'));
      expect(repos, contains('pin: ${f.ondemandPin}'));
      expect(f.manifest['FIXTURE_HOST_COUNT'], '2');
      expect(f.manifest['FIXTURE_FORK_BRANCH'], 'tom/1.0-patches');
    },
  );

  test(
    'BK-FXK-2: a copy works on its own origins - a push from host1 is '
    'fetched by host2, and the template is untouched [2027-01-02]',
    skip: fleetSkip,
    () async {
      final f = await FixtureFleet.create(
        Directory(p.join(scratch.path, 'fleet')),
        git,
      );
      final lib1 = p.join(f.host(1), 'libs', 'lib');
      File(p.join(lib1, 'README.md')).writeAsStringSync('changed\n');
      git.git(lib1, ['commit', '-qam', 'changed']);
      git.git(lib1, ['push', '-q', 'origin', 'main']);
      final head = '${git.git(lib1, ['rev-parse', 'HEAD']).stdout}'.trim();
      expect(
        '${git.git(f.remote('lib'), ['rev-parse', 'main']).stdout}'.trim(),
        head,
      );
      final lib2 = p.join(f.host(2), 'libs', 'lib');
      git.git(lib2, ['fetch', '-q', 'origin']);
      expect(
        '${git.git(lib2, ['rev-parse', 'origin/main']).stdout}'.trim(),
        head,
      );
      // A second copy of the same shape starts from the template: unchanged.
      final other = await FixtureFleet.create(
        Directory(p.join(scratch.path, 'other')),
        HermeticGit.create(
          Directory(p.join(scratch.path, 'other_git'))..createSync(),
        ),
      );
      expect(
        File(p.join(other.host(1), 'libs', 'lib', 'README.md'))
            .readAsStringSync(),
        'lib\n',
      );
    },
  );

  test(
    'BK-FXK-3: an extended shape - the callback runs once on the template '
    'and every copy starts from it [2027-01-02]',
    skip: fleetSkip,
    () async {
      var runs = 0;
      Future<FixtureFleet> make(String name) => FixtureFleet.create(
        Directory(p.join(scratch.path, name)),
        HermeticGit.create(
          Directory(p.join(scratch.path, '${name}_git'))..createSync(),
        ),
        hosts: 1,
        shape: 'extended',
        extend: (t, tgit) {
          runs++;
          final lib = p.join(t.host(1), 'libs', 'lib');
          File(p.join(lib, 'extra.txt')).writeAsStringSync('x\n');
          tgit.git(lib, ['add', 'extra.txt']);
          tgit.git(lib, ['commit', '-qm', 'extra']);
          tgit.git(lib, ['push', '-q', 'origin', 'main']);
        },
      );
      final a = await make('a');
      final b = await make('b');
      expect(runs, 1);
      for (final f in [a, b]) {
        expect(
          File(p.join(f.host(1), 'libs', 'lib', 'extra.txt')).existsSync(),
          isTrue,
        );
        expect(Directory(f.host(2)).existsSync(), isFalse);
      }
    },
  );
}
