/// `buildkit :ws-install` (build_tom 04_wst4): a new host's tree set up from
/// the root's repository, on the fixture fleet of `make_fixture_repos.sh`
/// (independent clones, a workspace, a fork, an upstream at its pin, an
/// on-demand entry, `tom_binaries`, the `_ai` clone and its link): the
/// prerequisites that refuse before anything is written, a fresh install, a
/// re-run that repairs and never pulls, the dry run, the PATH block.
///
/// Test IDs: BK-WSI-1..7.
@TestOn('vm')
@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/ws/ws_install.dart';
import 'package:tom_build_kit/src/v2/ws/ws_install_command.dart';

import 'helpers/skill_code_fixture.dart';

typedef Run = ({int exit, String out, String err});

/// The platform the runs claim (its folder is made in the binaries clone).
const platform = 'darwin-arm64';

/// The fixture: a fleet whose root also has hooks and one skill entry point,
/// the tom_binaries clone the command "runs from", and a home of its own.
class Install {
  Install._(this.f, this.binaries, this.home);

  final CodeFleet f;
  final String binaries;
  final String home;

  Map<String, String> get env => {...f.env, 'HOME': home, 'TOM_BIN_DIR': ''};

  static Install build() {
    final f = CodeFleet.build(prefix: 'bk_wsi_');
    final h1 = f.h(1);
    final hook = File(p.join(h1, '.githooks', 'pre-commit'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\nexit 0\n');
    Process.runSync('chmod', ['+x', hook.path]);
    final skill = File(p.join(h1, '.claude', 'skills', 'tom_x', 'tom_x.sh'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\necho x\n');
    Process.runSync('chmod', ['+x', skill.path]);
    f.git(h1, ['add', '-f', '.githooks', '.claude', '.tom/fleet.yaml']);
    f.git(h1, ['commit', '-qm', 'hooks, a skill, the fleet setup']);
    f.git(h1, ['push', '-q', 'origin', 'HEAD:main']);
    final binaries = p.join(f.base, 'my_tom_binaries');
    f.git(f.base, ['clone', '-q', p.join(f.remotes, 'bin.git'), binaries]);
    Directory(p.join(binaries, 'tom', platform)).createSync(recursive: true);
    final home = Directory(p.join(f.base, 'home'))..createSync();
    return Install._(f, binaries, home.path);
  }

  String get url => '${f.urlBase}root.git';

  Future<Run> run(
    List<String> args, {
    String plat = platform,
    Map<String, String>? environment,
  }) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final e = {...env, ...?environment};
    e['TOM_BIN_DIR'] = p.join(home, '.tom', 'bin');
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        'ws-install': WsInstallExecutor(
          out: out,
          err: err,
          environment: e,
          platform: plat,
          buildkit: '/opt/fixture/buildkit',
          skillsLib: p.join(codeSkills!, '_lib'),
        ),
      },
      output: StringBuffer(),
    ).run(args);
    return (exit: result.exitCode, out: '$out', err: '$err');
  }

  Future<Run> install(String target, [List<String> extra = const []]) => run([
    ':ws-install',
    url,
    target,
    '--host',
    'host1',
    '--binaries',
    binaries,
    ...extra,
  ]);

  String? globalGit(String key) {
    final r = Process.runSync('git', [
      'config',
      '--global',
      '--get',
      key,
    ], environment: env);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
  }
}

bool exists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

void main() {
  late Install fx;
  setUp(() => fx = Install.build());
  tearDown(() => fx.f.dispose());

  test(
    'BK-WSI-1: the prerequisites refuse before anything is written: a '
    'target with content, an unreadable URL, no platform folder, a platform '
    'the fleet has no binaries for, git without an e-mail [2026-12-24]',
    () async {
      final taken = Directory(p.join(fx.f.base, 'taken'))..createSync();
      File(p.join(taken.path, 'x')).writeAsStringSync('x');
      var r = await fx.install(taken.path);
      expect(r.exit, 2, reason: r.out + r.err);
      expect(r.err, contains('exists and is not empty'));
      expect(Directory(taken.path).listSync(), hasLength(1));

      final t = p.join(fx.f.base, 'fresh');
      r = await fx.run([
        ':ws-install',
        '${fx.f.urlBase}nope.git',
        t,
        '--host',
        'host1',
        '--binaries',
        fx.binaries,
      ]);
      expect(r.exit, 2);
      expect(r.err, contains('cannot be read'));
      expect(exists(t), isFalse);

      r = await fx.run([
        ':ws-install',
        fx.url,
        t,
        '--binaries',
        fx.binaries,
      ], plat: 'linux-x64');
      expect(r.exit, 2);
      expect(r.err, contains('no platform folder linux-x64'));

      r = await fx.run([
        ':ws-install',
        fx.url,
        t,
        '--binaries',
        fx.binaries,
      ], plat: 'darwin-x64');
      expect(r.exit, 2);
      expect(r.err, contains('has no binaries in the fleet'));

      final cfg = File(p.join(fx.f.base, 'noemail.gitconfig'))
        ..writeAsStringSync(
          File(fx.env['GIT_CONFIG_GLOBAL']!).readAsStringSync().replaceAll(
            RegExp(r'^\s*email\s*=.*$', multiLine: true),
            '',
          ),
        );
      r = await fx.run(
        [':ws-install', fx.url, t, '--binaries', fx.binaries],
        environment: {'GIT_CONFIG_GLOBAL': cfg.path},
      );
      expect(r.exit, 2);
      expect(r.err, contains('git has no user.email'));
      expect(exists(t), isFalse);
    },
  );

  test('BK-WSI-2: a fresh install: the root, the workspace, every entry, '
      'tom_binaries a link to the clone it runs from, _ai and its link, '
      'hooks, merge drivers, entry points, the PATH block, the report '
      '[2026-12-24]', () async {
    final t = p.join(fx.f.base, 'tree');
    final r = await fx.install(t);
    expect(r.exit, 0, reason: r.out + r.err);
    final f = fx.f;
    expect(File(p.join(t, '.tom', 'machine_id')).readAsStringSync(), 'host1\n');
    expect(f.branchOf(p.join(t, 'libs', 'lib')), 'main');
    expect(f.branchOf(p.join(t, 'forks', 'fork')), codeForkBranch);
    expect(f.head(p.join(t, 'up', 'up')), f.manifest['FIXTURE_UP_PIN']);
    expect(exists(p.join(t, 'up', 'ondemand')), isFalse);
    for (final d in ['code/app/inner', 'state/_ai']) {
      expect(exists(p.join(t, d, '.git')), isTrue, reason: d);
    }
    final bin = p.join(t, 'bin', 'tom_binaries');
    expect(FileSystemEntity.isLinkSync(bin), isTrue);
    expect(Link(bin).targetSync(), fx.binaries);
    expect(FileSystemEntity.isLinkSync(p.join(t, 'wsA', '_ai')), isTrue);
    expect(Link(p.join(fx.home, 'tac')).targetSync(), p.join(t, 'bin'));
    expect(f.out(t, ['config', 'core.hooksPath']), '.githooks');
    expect(
      fx.globalGit('merge.ai-yaml-smart.driver'),
      '"/opt/fixture/buildkit" :merge-driver ai-yaml-smart %O %A %B %L %P',
    );
    expect(fx.globalGit('merge.generated-newer-wins.driver'), isNotNull);
    final entry = Link(p.join(fx.home, '.tom', 'bin', 'tom_x'));
    expect(
      entry.targetSync(),
      p.join(t, '.claude', 'skills', 'tom_x', 'tom_x.sh'),
    );
    for (final shellFile in ['.zshenv', '.bashrc']) {
      final text = File(p.join(fx.home, shellFile)).readAsStringSync();
      expect(text, startsWith(wsInstallBlockBegin), reason: shellFile);
      expect(
        text,
        contains('export TOM_BINARY_PATH="${p.join(fx.binaries, 'tom')}"'),
      );
    }
    final all = r.out + r.err;
    expect(all, contains('entries for host1:'));
    expect(all, isNot(contains('): not cloned')));
    expect(all, contains('done  tom_binaries link'));
    expect(all, contains('tom_repos'));
  });

  test('BK-WSI-3: --only sets up only the entries named, an on-demand one '
      'included [2026-12-24]', () async {
    final t = p.join(fx.f.base, 'tree_only');
    final r = await fx.install(t, ['--only', 'up/ondemand']);
    expect(r.exit, 0, reason: r.out + r.err);
    expect(
      fx.f.head(p.join(t, 'up', 'ondemand')),
      fx.f.manifest['FIXTURE_ONDEMAND_PIN'],
    );
  });

  test('BK-WSI-4: a re-run repairs and never pulls: a missing clone is '
      'cloned, a present one keeps its commit, the PATH block is written once '
      '[2026-12-24]', () async {
    final t = p.join(fx.f.base, 'tree');
    expect((await fx.install(t)).exit, 0);
    final f = fx.f;
    final app = p.join(t, 'code', 'app');
    final before = f.head(app);
    // Origin moves on; the tree must not take it in.
    final work = p.join(f.base, 'app_work');
    f.git(f.base, ['clone', '-q', p.join(f.remotes, 'app.git'), work]);
    f.commitFile(work, 'new.txt', 'new', 'origin moves on');
    f.git(work, ['push', '-q', 'origin', 'HEAD:main']);
    Directory(p.join(t, 'libs', 'lib')).deleteSync(recursive: true);
    final r = await fx.install(t);
    expect(r.exit, 0, reason: r.out + r.err);
    expect(exists(p.join(t, 'libs', 'lib', '.git')), isTrue);
    expect(f.head(app), before);
    expect(r.out + r.err, contains('already cloned: left as it is'));
    final zshenv = File(p.join(fx.home, '.zshenv')).readAsStringSync();
    expect(wsInstallBlockBegin.allMatches(zshenv), hasLength(1));
  });

  test('BK-WSI-5: the dry run writes nothing [2026-12-24]', () async {
    final t = p.join(fx.f.base, 'tree_dry');
    final r = await fx.run([
      '-n',
      ':ws-install',
      fx.url,
      t,
      '--host',
      'host1',
      '--binaries',
      fx.binaries,
    ]);
    expect(r.exit, 0, reason: r.out + r.err);
    expect(r.out, contains('DRY-RUN'));
    expect(exists(t), isFalse);
    expect(exists(p.join(fx.home, '.zshenv')), isFalse);
  });

  test('BK-WSI-6: usage: url and target, nothing else positional '
      '[2026-12-24]', () async {
    expect((await fx.run([':ws-install', fx.url])).exit, 2);
    expect((await fx.run([':ws-install', 'a', 'b', 'c'])).exit, 2);
  });

  test('BK-WSI-7: the PATH block goes to the top, replaces an earlier one '
      'and keeps every other line [2026-12-24]', () {
    final file = File(p.join(fx.home, 'rc'))
      ..writeAsStringSync('export A=1\n\n# mine\n');
    wsInstallWriteBlock(file, wsInstallPathBlock('/b/tom', platform));
    final once = file.readAsStringSync();
    expect(
      once,
      startsWith('$wsInstallBlockBegin\nexport TOM_BINARY_PATH="/b/tom"\n'),
    );
    expect(once, endsWith('$wsInstallBlockEnd\nexport A=1\n\n# mine\n'));
    wsInstallWriteBlock(file, wsInstallPathBlock('/c/tom', platform));
    final twice = file.readAsStringSync();
    expect(twice, contains('/c/tom'));
    expect(twice, isNot(contains('/b/tom')));
    expect(wsInstallBlockBegin.allMatches(twice), hasLength(1));
    expect(twice, endsWith('export A=1\n\n# mine\n'));
  });
}
