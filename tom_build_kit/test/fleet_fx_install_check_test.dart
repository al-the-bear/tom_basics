/// The fleet fixture `test_install_check.sh`, ported (al_the_bear
/// 05a_wst1a2): every tom_* skill runs through its `~/.tom/bin` link, and
/// `install.sh --check` proves it by running each one (qr1). It works on a
/// copy of the skills folder; it installs nothing and writes no global git
/// configuration (it links by hand instead of running install.sh's install
/// mode).
///
/// Test IDs: BK-FXL-19..20.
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
  late Directory scratch;
  late HermeticGit git;
  late String skills;
  late String bin;

  setUp(() async {
    if (fleetSkip != null) return;
    scratch = FleetScratch.create('install_check');
    git = HermeticGit.create(scratch);
    skills = p.join(scratch.path, 'skills');
    bin = p.join(scratch.path, 'bin');
    Directory(bin).createSync();
    await FixtureShapes.copy('install_check_skills', Directory(skills), (
      t,
    ) async {
      await copyTree(Directory(fleetLib), Directory(p.join(t.path, '_lib')));
      File(p.join(fleetSkills!, 'install.sh'))
          .copySync(p.join(t.path, 'install.sh'));
      for (final d in Directory(
        fleetSkills!,
      ).listSync().whereType<Directory>()) {
        final name = p.basename(d.path);
        if (!name.startsWith('tom_')) continue;
        await copyTree(d, Directory(p.join(t.path, name)));
      }
    });
  });
  tearDownAll(FixtureShapes.dispose);

  /// Links every `tom_<name>/tom_<name>.sh` into [bin] as `tom_<name>`, as
  /// install.sh does (a folder without its `<name>.sh` has no command).
  List<String> linkAll() {
    for (final l in Directory(bin).listSync()) {
      l.deleteSync();
    }
    final names = <String>[];
    for (final d in Directory(skills).listSync().whereType<Directory>()) {
      final name = p.basename(d.path);
      final entry = File(p.join(d.path, '$name.sh'));
      if (!name.startsWith('tom_') || !entry.existsSync()) continue;
      Link(p.join(bin, name)).createSync(entry.path);
      names.add(name);
    }
    return names..sort();
  }

  Future<ProcessResult> check() => Process.run(
    'bash',
    [p.join(skills, 'install.sh'), '--check'],
    environment: git.env({'TOM_BIN_DIR': bin}),
    includeParentEnvironment: false,
  );

  test(
    'BK-FXL-19: every skill answers --help through its link, and '
    'install.sh --check passes on the working links [2027-01-02]',
    skip: fleetSkip,
    () async {
      final names = linkAll();
      expect(names.length, greaterThanOrEqualTo(21));
      final failing = <String>[];
      for (final name in names) {
        final r = await Process.run(
          p.join(bin, name),
          ['--help'],
          workingDirectory: scratch.path,
          environment: git.env(),
          includeParentEnvironment: false,
        );
        if (r.exitCode != 0 || '${r.stdout}${r.stderr}'.trim().isEmpty) {
          failing.add(
            '$name (exit ${r.exitCode}): '
            '${'${r.stderr}${r.stdout}'.split('\n').first}',
          );
        }
      }
      expect(failing, isEmpty);
      final c = await check();
      expect(c.exitCode, 0, reason: '${c.stdout}${c.stderr}');
    },
  );

  test(
    'BK-FXL-20: a skill that resolves its library from the link fails '
    'the check, named, and only it; removed again, the check passes '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final entry = File(p.join(skills, 'tom_zbroken', 'tom_zbroken.sh'))
        ..createSync(recursive: true)
        ..writeAsStringSync(r'''
#!/usr/bin/env bash
# tom_zbroken — the pattern qr1 removed: $HERE is the link's folder.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/../_lib/tom_lib.sh" || exit 1
tom_help_if_asked "$@"
''');
      makeExecutable(entry.path);
      linkAll();
      final broken = await check();
      final out = '${broken.stdout}${broken.stderr}';
      expect(broken.exitCode, isNot(0));
      expect(out, matches(RegExp(r'tom_zbroken[\s\S]*does not run')));
      expect('does not run'.allMatches(out).length, 1, reason: out);
      Directory(p.join(skills, 'tom_zbroken')).deleteSync(recursive: true);
      linkAll();
      final fixed = await check();
      expect(fixed.exitCode, 0, reason: '${fixed.stdout}${fixed.stderr}');
    },
  );
}
