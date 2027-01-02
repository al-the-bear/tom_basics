/// `buildkit :skill-clone` (build_tom 04_wst2), the port of `tom_clone`: the
/// clone cases of `fleet_fx_new_entry_cloned_test.dart` (clone, clone_only,
/// clone_refuse, clone_quests, clone_nested_bin, clone_plain_ai,
/// clone_wssetup) on the fixture fleet of `make_fixture_repos.sh`, the dry
/// run and the usage errors, and the command's output compared with the
/// script's for two clones of the same root. (The pull cases of the
/// fixture are the area `code`'s, BK-CSK.)
///
/// Test IDs: BK-MSK-30..41.
@TestOn('vm')
@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/skill_repos.dart';

import 'helpers/skill_misc_fixture.dart';

/// The real tree's tom_binaries (the `_ai` merge-driver bundle, wssetup).
final String? realBin = () {
  if (codeSkills == null) return null;
  final real = p.dirname(p.dirname(codeSkills!));
  try {
    final rows = SkillReposQuery(
      manifestFile: p.join(real, 'repos.yaml'),
      root: real,
      kinds: const ['binaries'],
      allHosts: true,
    ).run('entries');
    return rows.isEmpty ? null : rows.first.split('\t').first;
  } on Object {
    return null;
  }
}();

String? get bundle {
  final b = realBin == null
      ? null
      : p.join(realBin!, 'merge_drivers', 'ai_merge_drivers.cjs');
  return b != null && File(b).existsSync() ? b : null;
}

/// `track_setup`: host1's fleet setup committed into the root.
void trackSetup(CodeFleet f) {
  final h1 = f.h(1);
  if (f
      .out(h1, ['status', '--porcelain', '--ignored', '.tom/fleet.yaml'])
      .startsWith('!!')) {
    f.git(h1, ['add', '-f', '.tom/fleet.yaml']);
    f.git(h1, ['commit', '-qm', 'the fleet setup']);
    f.git(h1, ['push', '-q', 'origin', 'HEAD:main']);
  }
}

/// `bin_add <src> <path>`: a file committed into the fixture's tom_binaries.
void binAdd(CodeFleet f, String src, String path) {
  final s = p.join(f.base, 'bin_work');
  if (!Directory(s).existsSync()) {
    f.git(f.base, ['clone', '-q', p.join(f.remotes, 'bin.git'), s]);
  }
  final dest = File(p.join(s, path))..parent.createSync(recursive: true);
  File(src).copySync(dest.path);
  Process.runSync('chmod', ['+x', dest.path]);
  f.git(s, ['add', '-f', '--', path]);
  f.git(s, ['commit', '-qm', 'add $path']);
  f.git(s, ['push', '-q', 'origin', 'HEAD:main']);
}

/// A fleet ready to be cloned from: its setup tracked, the bundle in.
CodeFleet cloneFleet() {
  final f = CodeFleet.build(prefix: 'bk_msk_clone_');
  if (bundle != null) {
    binAdd(f, bundle!, 'merge_drivers/ai_merge_drivers.cjs');
  }
  // The real root tracks repos.yaml's schema; tom_repos.py reads it there.
  const schema = '.tom/json-schema/repos/repos.schema.json';
  final real = File(p.join(p.dirname(p.dirname(codeSkills!)), schema));
  if (real.existsSync()) {
    final dest = File(p.join(f.h(1), schema))
      ..parent.createSync(recursive: true);
    real.copySync(dest.path);
    f.git(f.h(1), ['add', '-f', schema]);
    f.git(f.h(1), ['commit', '-qm', 'the repos.yaml schema']);
    f.git(f.h(1), ['push', '-q', 'origin', 'HEAD:main']);
  }
  trackSetup(f);
  return f;
}

Future<MiscRun> clone(
  CodeFleet f,
  String target,
  List<String> extra, {
  ({String platform, String exe})? platform,
  bool platformGiven = false,
}) => runMisc(
  f.env,
  [':skill-clone', target, '--url', '${f.urlBase}root.git', ...extra],
  platform: platform,
  platformGiven: platformGiven,
);

MiscRun cloneScript(CodeFleet f, String target, List<String> extra) =>
    runMiscScript(
      {...f.env, 'TOM_WS_ROOT': ''},
      'tom_clone',
      [target, '--url', '${f.urlBase}root.git', ...extra],
      cwd: f.base,
    );

/// `clone_checks`.
void cloneChecks(CodeFleet f, String t, MiscRun r) {
  expect(r.exit, 0, reason: miscAll(r));
  expect(f.branchOf('$t/libs/lib'), 'main');
  expect(f.branchOf('$t/forks/fork'), codeForkBranch);
  for (final d in ['bin/tom_binaries', 'state/_ai', 'code/app/inner']) {
    expect(miscExists('$t/$d/.git'), isTrue, reason: d);
  }
  expect(f.head('$t/up/up'), f.manifest['FIXTURE_UP_PIN']);
  expect(miscExists('$t/up/ondemand'), isFalse);
  expect(FileSystemEntity.isLinkSync('$t/wsA/_ai'), isTrue);
  expect(Link('$t/wsA/_ai').targetSync(), '../state/_ai');
  expect(
    f.out('$t/libs/lib', ['config', 'remote.origin.url']),
    '${f.urlBase}lib.git',
  );
  final all = miscAll(r);
  expect(all, contains('tom_repos'));
  expect(all, isNot(contains('FINDING missing')));
  expect(all, contains('entries for host1 cloned'));
  expect(all, isNot(contains('): not cloned')));
}

bool miscExists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

void main() {
  group('one fleet', () {
    late CodeFleet f;
    setUpAll(() {
      if (codeSkip == null) f = cloneFleet();
    });
    tearDownAll(() {
      if (codeSkip == null) f.dispose();
    });

    test(
      'BK-MSK-30: clone: every entry for the host on its branch / pin, '
      'the on-demand upstream not, _ai and its link, origins as repos.yaml, '
      'the fallback named, machine_id written and ignored [2026-12-24]',
      () async {
        final t = p.join(f.base, 'newmachine1', 'myroot');
        final r = await clone(f, t, ['--host', 'host1']);
        cloneChecks(f, t, r);
        expect(r.err, contains('no wssetup for this platform'));
        expect(File('$t/.tom/machine_id').readAsStringSync(), 'host1\n');
        expect(f.git(t, ['check-ignore', '-q', '.tom/machine_id']).exitCode, 0);
        expect(f.status(t), isEmpty);
      },
      skip: codeSkip ?? (bundle == null ? 'no _ai merge-driver bundle' : null),
    );

    test(
      'BK-MSK-31: clone_only: --only up/ondemand clones it at its pin '
      '[2026-12-24]',
      () async {
        final t = p.join(f.base, 'newmachine1b', 'myroot');
        final r = await clone(f, t, [
          '--host',
          'host1',
          '--only',
          'up/ondemand',
        ]);
        expect(r.exit, 0, reason: miscAll(r));
        expect(f.head('$t/up/ondemand'), f.manifest['FIXTURE_ONDEMAND_PIN']);
      },
      skip: codeSkip ?? (bundle == null ? 'no _ai merge-driver bundle' : null),
    );

    test('BK-MSK-32: clone_refuse: a non-empty target is refused (exit 2) '
        'and left as it was [2026-12-24]', () async {
      final t = p.join(f.base, 'taken', 'myroot');
      write(p.join(t, 'file.txt'), 'keep\n');
      final r = await clone(f, t, ['--host', 'host1']);
      expect(r.exit, 2);
      expect(Directory(t).listSync().map((e) => p.basename(e.path)), [
        'file.txt',
      ]);
      expect(r.err, contains('exists and is not an empty folder'));
    }, skip: codeSkip);

    test('BK-MSK-33: --dry-run names what would run and clones nothing; the '
        'usage errors exit 2 [2026-12-24]', () async {
      final t = p.join(f.base, 'dry', 'myroot');
      final r = await clone(f, t, [
        '--host',
        'host1',
        '--only',
        'a',
        '--only',
        'b',
        '--dry-run',
      ]);
      expect(r.exit, 0);
      expect(
        r.out,
        contains(
          'DRY-RUN: git clone ${f.urlBase}root.git $t, then wssetup --tree $t '
          '--host host1 --only a b, the _ai clone, the links, the merge '
          'drivers, the hooks',
        ),
      );
      expect(miscExists(t), isFalse);
      final noUrl = await runMisc(f.env, [':skill-clone', t]);
      expect(noUrl.exit, 2);
      expect(noUrl.err, contains('usage: tom_clone <target-dir> --url'));
      final two = await runMisc(f.env, [
        ':skill-clone',
        t,
        '$t.2',
        '--url',
        'x',
      ]);
      expect(two.exit, 2);
      expect(two.err, contains('tom_clone: one target only'));
    }, skip: codeSkip);

    test('BK-MSK-34: a target in a …_wsnew folder without its '
        'GIT_CONFIG_GLOBAL is refused [2026-12-24]', () async {
      final t = p.join(f.base, 'x_wsnew', 'myroot');
      final r = await clone(f, t, ['--host', 'host1']);
      expect(r.exit, 2);
      expect(r.err, contains('is in a test folder'));
    }, skip: codeSkip);

    test('BK-MSK-35: without --host, a machine the setup does not name '
        'stops after the root clone (exit 2) [2026-12-24]', () async {
      final t = p.join(f.base, 'unnamed', 'myroot');
      final r = await clone(f, t, []);
      expect(r.exit, 2, reason: miscAll(r));
      expect(r.err, contains('this machine cannot be named'));
      expect(miscExists('$t/repos.yaml'), isTrue);
    }, skip: codeSkip);

    test(
      "BK-MSK-36: parity: the command's lines are the script's for two "
      'clones of the same root [2026-12-24]',
      () async {
        final ts = p.join(f.base, 'par_s', 'myroot');
        final tc = p.join(f.base, 'par_c', 'myroot');
        final s = cloneScript(f, ts, ['--host', 'host1']);
        final c = await clone(f, tc, ['--host', 'host1']);
        String norm(String text, String t) => text.replaceAll(t, '<T>');
        expect('${c.exit}', '${s.exit}');
        expect(norm(c.out, tc), norm(s.out, ts));
        expect(norm(c.err, tc), norm(s.err, ts));
        final rs = cloneScript(f, ts, ['--host', 'host1']);
        final rc = await clone(f, tc, ['--host', 'host1']);
        expect(
          '${rc.exit}${norm(rc.err, tc)}',
          '${rs.exit}${norm(rs.err, ts)}',
        );
      },
      skip:
          codeSkip ??
          (bundle == null
              ? 'no _ai merge-driver bundle'
              : codeScriptsRun
              ? null
              : 'python3 with PyYAML'),
    );
  });

  test('BK-MSK-37: clone_quests: --workspace pick sets up the picked '
      'single-quest clone and multi-quest worktree, not the third; without '
      '--workspace all three [2026-12-24]', () async {
    final f = cloneFleet();
    addTearDown(f.dispose);
    final q = p.join(f.base, 'qseed');
    f.git(f.base, ['init', '-q', '-b', 'main', '$q/qs']);
    write('$q/qs/overview.qs.md', '# qs\n');
    f.git('$q/qs', ['add', '-A']);
    f.git('$q/qs', ['commit', '-qm', 'qs']);
    f.git(f.base, ['clone', '-q', '--bare', '$q/qs', '${f.remotes}/qs.git']);
    f.git(f.base, ['init', '-q', '-b', 'main', '$q/multi']);
    write('$q/multi/README.md', '# quests\n');
    f.git('$q/multi', ['add', '-A']);
    f.git('$q/multi', ['commit', '-qm', 'readme']);
    for (final id in ['qa', 'qb']) {
      f.git('$q/multi', ['checkout', '-q', '--orphan', 'quest/$id']);
      f.git('$q/multi', ['rm', '-q', '-rf', '.']);
      write('$q/multi/overview.$id.md', '# $id\n');
      f.git('$q/multi', ['add', '-A']);
      f.git('$q/multi', ['commit', '-qm', id]);
    }
    f.git(f.base, [
      'clone',
      '-q',
      '--bare',
      '$q/multi',
      '${f.remotes}/multi.git',
    ]);
    f.git(f.base, ['clone', '-q', '${f.remotes}/state.git', '$q/state']);
    write(
      '$q/state/quest_repos/qs.quest.yaml',
      'type: repo\nurl: ${f.remotes}/qs.git\nbranch: main\n',
    );
    for (final id in ['qa', 'qb']) {
      write(
        '$q/state/quest_repos/$id.quest.yaml',
        'type: multi\nrepo:\n  name: multi\n  url: ${f.remotes}/multi.git\n',
      );
    }
    write('$q/state/workspaces/pick.yaml', 'quests:\n  - qs\n  - qb\n');
    File('$q/state/.gitignore').writeAsStringSync(
      '/.quest-repos/\n/quests/qs/\n/quests/qa/\n/quests/qb/\n',
      mode: FileMode.append,
    );
    f.git('$q/state', ['add', '-A']);
    f.git('$q/state', ['commit', '-qm', 'quest descriptors']);
    f.git('$q/state', ['push', '-q', 'origin', 'HEAD:main']);
    final t = p.join(f.base, 'nmq', 'myroot');
    final r = await clone(f, t, ['--host', 'host1', '--workspace', 'pick']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(f.branchOf('$t/state/_ai/quests/qs'), 'main');
    expect(f.branchOf('$t/state/_ai/quests/qb'), 'quest/qb');
    expect(
      Directory('$t/state/_ai/.quest-repos/multi.git').existsSync(),
      isTrue,
    );
    expect(miscExists('$t/state/_ai/quests/qa'), isFalse);
    expect(f.status('$t/state/_ai'), isEmpty);
    expect(miscAll(r), isNot(contains('FINDING unknown')));
    final t2 = p.join(f.base, 'nmr', 'myroot');
    final r2 = await clone(f, t2, ['--host', 'host1']);
    expect(r2.exit, 0, reason: miscAll(r2));
    for (final id in ['qa', 'qb', 'qs']) {
      expect(miscExists('$t2/state/_ai/quests/$id/.git'), isTrue, reason: id);
    }
  }, skip: codeSkip ?? (bundle == null ? 'no _ai merge-driver bundle' : null));

  test('BK-MSK-38: clone_nested_bin: tom_binaries inside code/app: the '
      'enclosing entry first, both cloned [2026-12-24]', () async {
    final f = cloneFleet();
    addTearDown(f.dispose);
    f.editYaml(
      f.h(1),
      (t) => t.replaceFirst(
        'path: bin/tom_binaries,',
        'path: code/app/tom_binaries,',
      ),
      'repos.yaml: tom_binaries inside code/app',
    );
    final t = p.join(f.base, 'nmb', 'myroot');
    final r = await clone(f, t, ['--host', 'host1']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(
      f.out('$t/code/app', ['config', 'remote.origin.url']),
      '${f.urlBase}app.git',
    );
    expect(
      f.out('$t/code/app/tom_binaries', ['config', 'remote.origin.url']),
      '${f.urlBase}bin.git',
    );
  }, skip: codeSkip ?? (bundle == null ? 'no _ai merge-driver bundle' : null));

  test('BK-MSK-39: clone_plain_ai: a second kind: ai entry is cloned beside '
      '_ai, _ai stays the agent state [2026-12-24]', () async {
    final f = cloneFleet();
    addTearDown(f.dispose);
    f.bare('brain');
    final yaml = File(p.join(f.h(1), 'repos.yaml'));
    yaml.writeAsStringSync(
      yaml.readAsStringSync().replaceFirst(
        '\nlinks:',
        '\n  - {path: brainstate/brain, url: "${f.urlBase}brain.git", kind: ai, branch: main}\nlinks:',
      ),
    );
    File(
      p.join(f.h(1), '.gitignore'),
    ).writeAsStringSync('/brainstate/\n', mode: FileMode.append);
    f.git(f.h(1), ['add', 'repos.yaml', '.gitignore']);
    f.git(f.h(1), ['commit', '-qm', 'repos.yaml: brainstate/brain']);
    f.git(f.h(1), ['push', '-q', 'origin', 'HEAD:main']);
    final t = p.join(f.base, 'nmp', 'myroot');
    final r = await clone(f, t, ['--host', 'host1']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(f.branchOf('$t/brainstate/brain'), 'main');
    expect(
      f.out('$t/brainstate/brain', ['config', 'remote.origin.url']),
      '${f.urlBase}brain.git',
    );
    expect(Directory('$t/state/_ai/.git').existsSync(), isTrue);
    expect(FileSystemEntity.isLinkSync('$t/wsA/_ai'), isTrue);
  }, skip: codeSkip ?? (bundle == null ? 'no _ai merge-driver bundle' : null));

  test(
    'BK-MSK-40: clone_wssetup: with the real wssetup committed into the '
    "fixture's tom_binaries it is run and the tree is the same "
    '[2026-12-24]',
    () async {
      final plat = (platform: 'darwin-arm64', exe: 'wssetup');
      final ws = p.join(realBin!, 'tom', plat.platform, plat.exe);
      final f = cloneFleet();
      addTearDown(f.dispose);
      binAdd(f, ws, 'tom/${plat.platform}/${plat.exe}');
      final t = p.join(f.base, 'nmw', 'myroot');
      final r = await clone(f, t, ['--host', 'host1']);
      cloneChecks(f, t, r);
      expect(r.out, contains('tom/${plat.platform}/${plat.exe} --tree='));
      expect(miscAll(r), isNot(contains('no wssetup for this platform')));
    },
    skip:
        codeSkip ??
        (bundle == null ||
                !(Platform.isMacOS && Platform.version.contains('arm64')) ||
                !File(
                  p.join(realBin!, 'tom', 'darwin-arm64', 'wssetup'),
                ).existsSync()
            ? 'no wssetup for this platform in the real tree'
            : null),
  );

  test('BK-MSK-41: no wssetup platform: the fallback names "unknown" '
      '[2026-12-24]', () async {
    final f = cloneFleet();
    addTearDown(f.dispose);
    final t = p.join(f.base, 'nmu', 'myroot');
    final r = await clone(
      f,
      t,
      ['--host', 'host1'],
      platform: null,
      platformGiven: true,
    );
    expect(r.err, contains('no wssetup for this platform (unknown)'));
  }, skip: codeSkip ?? (bundle == null ? 'no _ai merge-driver bundle' : null));
}
