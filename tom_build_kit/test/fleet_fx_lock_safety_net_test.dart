/// The fleet fixture `test_lock_safety_net.sh`, ported (al_the_bear
/// 05a_wst1a2a): push, reconcile and the dirty scan commit a modified
/// application pubspec.lock that resolves as `Locks: refresh (<host>)`,
/// instead of holding it as uncommitted work (lockflow2, decision LCK-3
/// (a)); the dirty work's usual rules, rule 2: in forks and example packages
/// too (dirtyusual1).
///
/// The fleet (FixtureFleet, two hosts) carries in libs/lib two application
/// packages with tracked locks - appok (its `pub get --enforce-lockfile`
/// passes) and appbad (it fails) - and a stub `dart` on PATH decides that by
/// the package folder. The skills run from the real tree's `.claude/skills`;
/// the scan and the reconcile use the buildkit on PATH.
///
/// Test IDs: BK-FXK-20..26.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

final String? _skip = fleetSkip ?? skipWithout('buildkit');

void main() {
  late Directory scratch;
  late HermeticGit git;
  late FixtureFleet fleet;
  late String h;
  late String lib;
  late String stub;

  setUp(() async {
    if (_skip != null) return;
    scratch = FleetScratch.create('lock_safety_net');
    git = HermeticGit.create(scratch);
    fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
      shape: 'two_applications',
      extend: (t, tgit) {
        final l = p.join(t.host(1), 'libs', 'lib');
        for (final pkg in ['appok', 'appbad']) {
          File(p.join(l, pkg, 'pubspec.yaml'))
            ..createSync(recursive: true)
            ..writeAsStringSync('name: $pkg\n');
          File(p.join(l, pkg, 'bin', 'main.dart'))
            ..createSync(recursive: true)
            ..writeAsStringSync('void main() {}\n');
          File(p.join(l, pkg, 'lib', 'x.dart'))
            ..createSync(recursive: true)
            ..writeAsStringSync('// x\n');
          File(p.join(l, pkg, 'pubspec.lock'))
              .writeAsStringSync('packages: {}\n');
          File(p.join(l, pkg, '.gitignore'))
              .writeAsStringSync('!/pubspec.lock\n');
        }
        tgit.git(l, ['add', '-A']);
        tgit.git(l, ['add', '-f', 'appok/pubspec.lock', 'appbad/pubspec.lock']);
        tgit.git(l, ['commit', '-qm', 'two applications']);
        tgit.git(l, ['push', '-q', 'origin', 'HEAD']);
      },
    );
    h = fleet.host(1);
    lib = p.join(h, 'libs', 'lib');
    stub = p.join(scratch.path, 'stub');
    final dart = File(p.join(stub, 'dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '#!/bin/sh\n[ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ] || exit 9\n'
        'case "\$PWD" in */appbad) echo "lock does not match pubspec.yaml" >&2; '
        'exit 1;; esac\nexit 0\n',
      );
    makeExecutable(dart.path);
  });
  tearDownAll(FixtureShapes.dispose);

  var n = 0;

  /// Fresh content each time: appok's lock refreshed, appbad's stale, and a
  /// source file next to them edited.
  void dirtyBoth() {
    n++;
    File(p.join(lib, 'appok', 'pubspec.lock'))
        .writeAsStringSync('packages: {} # refreshed by an IDE, $n\n');
    File(p.join(lib, 'appbad', 'pubspec.lock'))
        .writeAsStringSync('packages: {} # stale\n');
    File(p.join(lib, 'appok', 'lib', 'x.dart'))
        .writeAsStringSync('// edited\n', mode: FileMode.append);
  }

  Map<String, String> env() => git.env({
    'PATH': '$stub:${Platform.environment['PATH']}',
    'TOM_WS_ROOT': h,
  });

  /// A skill of the real tree run in host1; stdout and stderr together.
  Future<(int, String)> run(
    String skill, [
    List<String> args = const [],
  ]) async {
    final r = await runSkillScript(
      p.join(fleetSkills!, skill, '$skill.sh'),
      args,
      env: env(),
      cwd: h,
    );
    return (r.exitCode, '${r.stdout}${r.stderr}');
  }

  String status(String repo, String path) {
    final out =
        '${git.git(repo, ['status', '--porcelain', '--', path]).stdout}';
    return out.length < 2 ? '' : out.substring(0, 2);
  }

  String log(String repo, String format) =>
      '${git.git(repo, ['log', '-1', '--format=$format']).stdout}'.trim();

  String head(String repo) =>
      '${git.git(repo, ['rev-parse', 'HEAD']).stdout}'.trim();

  test(
    'BK-FXK-20: tom_push_code commits the resolving lock as Locks: refresh '
    '(host1) with the package in the body, and pushes it; the failing lock '
    'and the source file stay, appbad named; the report names the lock '
    'commit [2027-01-02]',
    skip: _skip,
    () async {
      dirtyBoth();
      final (_, out) = await run('tom_push_code');
      expect(log(lib, '%s'), 'Locks: refresh (host1)');
      expect(log(lib, '%b'), contains('- appok'));
      final stat =
          '${git.git(lib, ['show', '--stat', '--format=', 'HEAD']).stdout}';
      expect(stat, contains('appok/pubspec.lock'));
      expect('|'.allMatches(stat).length, 1, reason: 'only the lock: $stat');
      expect(
        '${git.git(fleet.remote('lib'), ['log', '-1', '--format=%s', 'main']).stdout}'
            .trim(),
        'Locks: refresh (host1)',
      );
      expect(status(lib, 'appbad/pubspec.lock'), ' M');
      expect(out, contains('appbad/pubspec.lock does not resolve'));
      expect(status(lib, 'appok/lib/x.dart'), ' M');
      expect(out, contains('lock commits (Locks: refresh), per repository'));
      expect(out, matches(RegExp(r'libs/lib [0-9a-f]+ \(appok\)')));
    },
  );

  test(
    'BK-FXK-21: tom_dirty_work --scan commits the resolving lock and lists '
    'it in no row; the failing lock and the source file are rows; stdout '
    'holds only rows, the log goes to stderr [2027-01-02]',
    skip: _skip,
    () async {
      dirtyBoth();
      final r = await runSkillScript(
        p.join(fleetSkills!, 'tom_dirty_work', 'tom_dirty_work.sh'),
        ['--scan'],
        env: env(),
        cwd: h,
      );
      final rows = '${r.stdout}';
      expect(status(lib, 'appok/pubspec.lock'), '');
      expect(rows, isNot(contains('appok/pubspec.lock')));
      expect(rows, contains('appbad/pubspec.lock'));
      expect(rows, contains('appok/lib/x.dart'));
      for (final line in rows.split('\n').where((l) => l.isNotEmpty)) {
        expect(
          line.split('\t').first,
          matches(
            RegExp(r'^(DIRTY|GROUP|OWNER|IGNORED|STAMP|UNKNOWN|SCANNED)$'),
          ),
          reason: line,
        );
      }
      expect('${r.stderr}', contains('Locks: refresh (host1) committed'));
    },
  );

  test(
    'BK-FXK-22: tom_reconcile_code --dirty=hold commits the resolving lock '
    'and pushes it; the failing lock and the source file stay uncommitted; '
    'the report names the lock commit [2027-01-02]',
    skip: _skip,
    () async {
      dirtyBoth();
      final (rc, out) = await run('tom_reconcile_code', ['--dirty=hold']);
      expect(rc, 0, reason: out);
      expect(status(lib, 'appok/pubspec.lock'), '');
      expect(
        head(lib),
        '${git.git(fleet.remote('lib'), ['rev-parse', 'main']).stdout}'.trim(),
      );
      expect(status(lib, 'appbad/pubspec.lock'), ' M');
      expect(status(lib, 'appok/lib/x.dart'), ' M');
      expect(out, contains('lock commits (Locks: refresh)'));
    },
  );

  test(
    'BK-FXK-23: a lock whose pubspec.yaml has uncommitted changes is not '
    'committed - it goes with them, named [2027-01-02]',
    skip: _skip,
    () async {
      dirtyBoth();
      File(p.join(lib, 'appok', 'pubspec.yaml'))
          .writeAsStringSync('dependencies: {}\n', mode: FileMode.append);
      final before = head(lib);
      final (_, out) = await run('tom_push_code');
      expect(head(lib), before);
      expect(status(lib, 'appok/pubspec.lock'), ' M');
      expect(status(lib, 'appok/pubspec.yaml'), ' M');
      expect(
        out,
        contains('appok/pubspec.lock goes with its uncommitted pubspec.yaml'),
      );
    },
  );

  test(
    'BK-FXK-24: a repository in the middle of a merge - no lock of it is '
    'touched [2027-01-02]',
    skip: _skip,
    () async {
      File(p.join(lib, 'appok', 'pubspec.lock'))
          .writeAsStringSync('packages: {} # during a merge\n');
      final before = head(lib);
      File(p.join(lib, '.git', 'MERGE_HEAD')).writeAsStringSync('$before\n');
      await run('tom_push_code');
      expect(head(lib), before);
      expect(status(lib, 'appok/pubspec.lock'), ' M');
    },
  );

  test(
    'BK-FXK-25: --dry-run commits nothing and says what it would '
    '[2027-01-02]',
    skip: _skip,
    () async {
      dirtyBoth();
      final before = head(lib);
      final (_, out) = await run('tom_push_code', ['--dry-run']);
      expect(head(lib), before);
      expect(out, contains('would commit Locks: refresh (host1) in libs/lib'));
    },
  );

  test(
    "BK-FXK-26: rule 2 of the usual rules - an example package's tracked "
    "lock and a fork's tracked lock are committed as Locks: refresh (host1) "
    'too [2027-01-02]',
    skip: _skip,
    () async {
      final fork = p.join(h, 'forks', 'fork');
      for (final (repo, pkg) in [(lib, 'example/ex'), (fork, 'fpkg')]) {
        final d = p.join(repo, pkg);
        File(p.join(d, 'pubspec.yaml'))
          ..createSync(recursive: true)
          ..writeAsStringSync('name: ${p.basename(pkg)}\n');
        File(p.join(d, 'lib', 'x.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('// x\n');
        File(p.join(d, 'pubspec.lock')).writeAsStringSync('packages: {}\n');
        git.git(repo, ['add', pkg]);
        git.git(repo, ['add', '-f', '$pkg/pubspec.lock']);
        git.git(repo, ['commit', '-qm', 'a package']);
        git.git(repo, ['push', '-q', 'origin', 'HEAD']);
        File(p.join(d, 'pubspec.lock'))
            .writeAsStringSync('packages: {} # refreshed\n');
      }
      await run('tom_push_code');
      expect(status(lib, 'example/ex/pubspec.lock'), '');
      expect(log(lib, '%b'), contains('- example/ex'));
      expect(status(fork, 'fpkg/pubspec.lock'), '');
      expect(log(fork, '%s'), 'Locks: refresh (host1)');
    },
  );
}
