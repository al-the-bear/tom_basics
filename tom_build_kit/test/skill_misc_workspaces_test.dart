/// What `tom_workspaces.sh` and `tom_setup_workspace.sh` do beyond
/// `:skill-workspaces` and `:skill-setup-workspace` (build_tom 04_wst2):
/// [skillWorkspacesSkill] — the cases of `fleet_fx_tom_workspaces_test.dart` on the
/// skill's command line (list, add, register with a positional url,
/// remove) — and [skillSetupWorkspaceSkill] (show, check, this-host,
/// write, root-url); each compared with its script on the same tree. The
/// readers of a parsed command line ([skillWorkspacesRequestOf],
/// [skillSetupRequestOf]) get unit cases. (`fleet_fx_repos_workspaces_test.dart` is
/// repos.py's composition, ported with `:skill-repos` as BK-SKF.)
///
/// Test IDs: BK-MSK-70..84.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/misc/misc_commands.dart';

import 'helpers/skill_misc_fixture.dart';

late CodeFleet f;
late String h;
late String h2;
late String u;

SkillWorkspacesRequest req({
  bool list = false,
  bool json = false,
  String? add,
  String? register,
  String? remove,
  String? yesDelete,
  String? description,
  List<String> extra = const [],
}) => (
  list: list,
  json: json,
  add: add,
  register: register,
  url: null,
  remove: remove,
  yesDelete: yesDelete,
  resolve: null,
  description: description,
  branch: null,
  host: null,
  extra: extra,
);

Future<MiscRun> tw(
  SkillWorkspacesRequest r, {
  String? root,
  bool dryRun = false,
  String? Function()? readLine,
  bool? interactive,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final at = root ?? h;
  final code = await skillWorkspacesSkill(
    r,
    start: at,
    log: SkillLog(out: out, err: err, dryRun: dryRun),
    environment: {...f.env, 'TOM_WS_ROOT': at},
    readLine: readLine,
    interactive: interactive,
  );
  return (exit: code, out: '$out', err: '$err');
}

MiscRun twScript(List<String> args, {String? root}) => runMiscScript(
  {...f.env, 'TOM_WS_ROOT': root ?? h},
  'tom_workspaces',
  args,
  cwd: root ?? h,
);

/// `remote <name> <file>=<content>...`.
void remote(String name, Map<String, String> files) {
  final w = p.join(f.base, 'work', name);
  f.git(f.base, ['init', '-q', '-b', 'main', w]);
  files.forEach((k, v) => write(p.join(w, k), '$v\n'));
  f.git(w, ['add', '-A']);
  f.git(w, ['commit', '-qm', 'init $name']);
  f.git(f.base, ['clone', '-q', '--bare', w, p.join(f.remotes, '$name.git')]);
}

void buildWorkspaces() {
  f = CodeFleet.build(prefix: 'bk_msk_ws_');
  h = f.h(1);
  h2 = f.h(2);
  u = f.urlBase;
  final real = p.dirname(p.dirname(codeSkills!));
  for (final host in [h, h2]) {
    final schema = File(
      p.join(host, '.tom/json-schema/repos/repos.schema.json'),
    )..parent.createSync(recursive: true);
    File(
      p.join(real, '.tom/json-schema/repos/repos.schema.json'),
    ).copySync(schema.path);
  }
  remote('wslib', {'lib.txt': 'lib'});
  remote('wsdeep', {'deep.txt': 'deep'});
  remote('wsinner', {
    'repos.yaml':
        'version: 2\nworkspace: {description: "nested in wsx"}\nrepos:\n'
        '  - {path: deep, url: "${u}wsdeep.git", kind: code, branch: main}',
    '.gitignore': '/deep/',
  });
  remote('wsx', {
    'repos.yaml':
        'version: 2\nworkspace: {description: "a fixture workspace"}\nrepos:\n'
        '  - {path: lib, url: "${u}wslib.git", kind: code, branch: main}\n'
        '  - {path: inner, url: "${u}wsinner.git", kind: workspace, branch: main}\n'
        'links:\n  - {path: _ai, target: ../state/_ai}',
    '.gitignore': '/lib/\n/inner/\n/_ai\n/sub/',
  });
  final yaml = File(p.join(h, 'repos.yaml'));
  final text = yaml
      .readAsStringSync()
      .replaceFirst(RegExp(r'^version: 1$', multiLine: true), 'version: 2')
      .replaceFirst(
        'repos:\n',
        'repos:\n  - {path: wsx, url: "${u}wsx.git", kind: workspace, branch: main, description: "Workspace x."}\n',
      );
  yaml.writeAsStringSync(text);
  File(p.join(h, '.gitignore')).writeAsStringSync(
    '/wsx/\n/newws/\n/.tom/json-schema/\n',
    mode: FileMode.append,
  );
  f.git(h, ['add', 'repos.yaml', '.gitignore']);
  f.git(h, ['commit', '-qm', 'wsx is a workspace']);
  f.git(h, ['push', '-q', 'origin', 'HEAD']);
  f.git(h2, ['pull', '-q', '--ff-only', 'origin', 'main']);
}

String norm(String s, String root) => s.replaceAll(root, '<ROOT>');

void main() {
  group('the readers', () {
    test('BK-MSK-70: a skill line is recognised: --list, --add, a '
        'positional, nothing; --query is the library [2026-12-24]', () {
      CliArgs cli(Map<String, Object> o, [List<String> pos = const []]) =>
          CliArgs(
            commandArgs: {
              'skill-workspaces': PerCommandArgs(
                commandName: 'skill-workspaces',
                options: o,
                positionalArgs: pos,
              ),
              'skill-setup-workspace': PerCommandArgs(
                commandName: 'skill-setup-workspace',
                options: o,
              ),
            },
          );
      expect(
        skillWorkspacesIsSkillLine(skillWorkspacesRequestOf(cli({}))),
        isTrue,
      );
      expect(
        skillWorkspacesIsSkillLine(
          skillWorkspacesRequestOf(cli({'list': true})),
        ),
        isTrue,
      );
      expect(
        skillWorkspacesIsSkillLine(
          skillWorkspacesRequestOf(cli({'json': true})),
        ),
        isFalse,
      );
      final reg = skillWorkspacesRequestOf(
        cli({'register': 'newws'}, ['git@x:newws.git']),
      );
      expect(reg.register, 'newws');
      expect(reg.extra, ['git@x:newws.git']);
      expect(skillWorkspacesIsSkillLine(reg), isTrue);
      expect(skillWorkspacesRequestOf(cli({'add': 'wsx'})).add, 'wsx');
      expect(skillWorkspacesRequestOf(cli({'add': true})).add, '');
      expect(skillSetupRequestOf(cli({'query': 'hosts'})), isNull);
      expect(skillSetupRequestOf(cli({}))!.mode, SkillSetupMode.show);
      expect(
        skillSetupRequestOf(cli({'root-url': 'git@x:r.git', 'branch': 'dev'})),
        (
          mode: SkillSetupMode.rootUrl,
          json: null,
          url: 'git@x:r.git',
          branch: 'dev',
        ),
      );
      expect(
        skillSetupRequestOf(cli({'write': '{}'}))!.mode,
        SkillSetupMode.write,
      );
      expect(
        skillSetupRequestOf(cli({'check': true}))!.mode,
        SkillSetupMode.check,
      );
      expect(
        skillSetupRequestOf(cli({'this-host': true}))!.mode,
        SkillSetupMode.thisHost,
      );
      expect(
        skillSetupOwner('git@github.com:al-the-bear/root.git'),
        'al-the-bear',
      );
      expect(skillSetupOwner('https://github.com/me/root.git'), 'me');
    });
  });

  group('fleet_fx_tom_workspaces_test.dart', () {
    setUpAll(() {
      if (codeSkip == null) buildWorkspaces();
    });
    tearDownAll(() {
      if (codeSkip == null) f.dispose();
    });

    test('BK-MSK-71: no action: the usage, exit 2; list names wsx absent; '
        '--json says present false [2026-12-24]', () async {
      final none = await tw(req());
      expect(none.exit, 2);
      expect(none.out, contains('Usage: tom_workspaces.sh --list [--json]'));
      final r = await tw(req(list: true));
      expect(r.exit, 0, reason: miscAll(r));
      expect(r.out, matches(RegExp(r'^wsx  absent', multiLine: true)));
      final j = await tw(req(list: true, json: true));
      final d = jsonDecode(j.out) as Map<String, Object?>;
      final w = (d['workspaces'] as List)
          .cast<Map<String, Object?>>()
          .firstWhere((x) => x['path'] == 'wsx');
      expect(w['present'], isFalse);
    }, skip: codeSkip);

    test(
      'BK-MSK-72: --list is the script\'s, byte for byte [2026-12-24]',
      () async {
        for (final json in [false, true]) {
          final s = twScript(['--list', if (json) '--json']);
          final c = await tw(req(list: true, json: json));
          expect('${c.exit}${c.out}', '${s.exit}${s.out}');
        }
      },
      skip: codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML'),
    );

    test('BK-MSK-73: --add clones wsx, lib, the nested inner and its deep, '
        'the link; --list then says present, clean, 3/3 [2026-12-24]', () async {
      final r = await tw(req(add: 'wsx'));
      expect(r.exit, 0, reason: miscAll(r));
      expect(Directory('$h/wsx/.git').existsSync(), isTrue);
      expect(File('$h/wsx/lib/lib.txt').existsSync(), isTrue);
      expect(Directory('$h/wsx/inner/.git').existsSync(), isTrue);
      expect(File('$h/wsx/inner/deep/deep.txt').existsSync(), isTrue);
      expect(FileSystemEntity.isLinkSync('$h/wsx/_ai'), isTrue);
      final l = await tw(req(list: true));
      expect(
        l.out,
        matches(
          RegExp(
            r'^wsx  present  branch main  clean  level  3/3 repositories present',
            multiLine: true,
          ),
        ),
      );
      expect(l.out, matches(RegExp(r'^  wsx/inner  present', multiLine: true)));
    }, skip: codeSkip);

    test("BK-MSK-74: --add prints the script's lines (the script on host2, "
        'the port on a fresh host1 copy) [2026-12-24]', () async {
      final s = twScript(['--add', 'wsx'], root: h2);
      final copy = p.join(f.base, 'copy');
      Directory(copy).createSync();
      Process.runSync('cp', ['-R', h2, copy]);
      final c2 = p.join(copy, 'host2');
      Directory(p.join(c2, 'wsx')).deleteSync(recursive: true);
      final c = await tw(req(add: 'wsx'), root: c2);
      expect(c.exit, s.exit, reason: miscAll(s));
      expect(norm(c.out, c2), norm(s.out, h2));
      expect(norm(c.err, c2), norm(s.err, h2));
    }, skip: codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML'));

    test('BK-MSK-75: --add refusals: no name, an unknown argument, an '
        'unknown workspace [2026-12-24]', () async {
      final noName = await tw(req(add: ''));
      expect(noName.exit, 2);
      expect(noName.err, contains('--add needs the workspace'));
      final extra = await tw(req(add: 'wsx', extra: ['zz']));
      expect(extra.exit, 2);
      expect(extra.err, contains('unknown argument(s): zz'));
      final unknown = await tw(req(add: 'nosuch'));
      expect(unknown.exit, 1);
      expect(unknown.err, contains("'nosuch' is no workspace entry"));
    }, skip: codeSkip);

    test('BK-MSK-76: register with the url as a positional; inside wsx into '
        'its own file; --dry-run writes nothing; a listed path refused '
        '[2026-12-24]', () async {
      final r = await tw(
        req(
          register: 'newws',
          extra: ['${u}newws.git'],
          description: 'A new workspace.',
        ),
      );
      expect(r.exit, 0, reason: miscAll(r));
      expect(
        File('$h/repos.yaml').readAsStringSync(),
        contains(
          '{path: newws, url: ${u}newws.git, kind: workspace, branch: main, description: "A new workspace."}',
        ),
      );
      expect(
        f.out(h, ['log', '-1', '--format=%s']),
        contains('register the workspace newws'),
      );
      final sub = await tw(req(register: 'wsx/sub', extra: ['${u}sub.git']));
      expect(sub.exit, 0, reason: miscAll(sub));
      expect(
        File('$h/wsx/repos.yaml').readAsStringSync(),
        contains(
          '{path: sub, url: ${u}sub.git, kind: workspace, branch: main}',
        ),
      );
      final dry = await tw(
        req(register: 'other', extra: ['${u}other.git']),
        dryRun: true,
      );
      expect(dry.exit, 0);
      expect(dry.out, contains('would write'));
      expect(
        File('$h/repos.yaml').readAsStringSync(),
        isNot(contains('path: other')),
      );
      final twice = await tw(req(register: 'wsx/lib', extra: ['${u}x.git']));
      expect(twice.exit, 1);
      expect(miscAll(twice), contains('listed already'));
      final usage = await tw(req(register: 'zzz'));
      expect(usage.exit, 2);
      expect(usage.err, contains('Usage: tom_workspaces.py'));
      f.git('$h/wsx', ['push', '-q', 'origin', 'main']);
    }, skip: codeSkip);

    test('BK-MSK-77: remove: an uncommitted change refuses; a wrong typed '
        'name cancels; no terminal refuses; the right name deletes '
        '[2026-12-24]', () async {
      write('$h/wsx/lib/lib.txt', 'lib\nchanged\n');
      final dirty = await tw(req(remove: 'wsx', yesDelete: 'wsx'));
      expect(dirty.exit, 1);
      expect(miscAll(dirty), contains('wsx/lib: 1 uncommitted change'));
      expect(Directory('$h/wsx/lib/.git').existsSync(), isTrue);
      f.git('$h/wsx/lib', ['checkout', '-q', '--', 'lib.txt']);
      final wrong = await tw(
        req(remove: 'wsx'),
        readLine: () => 'wrong',
        interactive: true,
      );
      expect(wrong.exit, 1);
      expect(miscAll(wrong), contains('cancelled'));
      final noTty = await tw(req(remove: 'wsx'), interactive: false);
      expect(noTty.exit, 1);
      expect(miscAll(noTty), contains('no terminal'));
      final ok = await tw(
        req(remove: 'wsx'),
        readLine: () => 'wsx',
        interactive: true,
      );
      expect(ok.exit, 0, reason: miscAll(ok));
      expect(Directory('$h/wsx').existsSync(), isFalse);
      expect(miscAll(ok), contains('skip wsx on this host'));
    }, skip: codeSkip);
  });

  group('tom_setup_workspace.sh', () {
    late Directory box;
    late Map<String, String> env;
    late String root;

    MiscRun setup(SkillSetupRequest r, {String? at, bool dryRun = false}) {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = skillSetupWorkspaceSkill(
        r,
        start: at ?? root,
        log: SkillLog(out: out, err: err, dryRun: dryRun),
        environment: {...env, 'TOM_WS_ROOT': at ?? root},
        hostname: 'fixture-host1',
      );
      return (exit: code, out: '$out', err: '$err');
    }

    MiscRun script(List<String> args, {String? at}) => runMiscScript(
      {...env, 'TOM_WS_ROOT': at ?? root},
      'tom_setup_workspace',
      args,
      cwd: at ?? root,
    );

    SkillSetupRequest mode(
      SkillSetupMode m, {
      String? json,
      String? url,
      String branch = 'main',
    }) => (mode: m, json: json, url: url, branch: branch);

    setUp(() {
      if (codeSkip != null) return;
      box = Directory(
        Directory.systemTemp
            .createTempSync('bk_msk_setup_')
            .resolveSymbolicLinksSync(),
      );
      env = Map.of(Platform.environment)..remove('TOM_REPOS_HOST');
      root = p.join(box.path, 'root');
      write(p.join(root, '.tom/tom_root.yaml'), 'version: 1\n');
      write(p.join(root, '.tom/machine_id'), 'host1\n');
      write(
        p.join(root, '.tom/fleet.yaml'),
        'version: 1\ndriver: host1\nhosts:\n'
        '  - id: host1\n    hostnames: ["fixture-host1"]\n    ssh: me@10.0.0.1\n    root: "$root"\n    shell: bash\n    ai: true\n'
        '  - id: linux1\n    hostnames: ["fixture-linux1"]\n    ssh: me@10.0.0.2\n    root: "/srv/r"\n    shell: bash\n    ai: false\n    build: true\n    platform: linux-x64\n',
      );
      write(
        p.join(root, 'repos.yaml'),
        'version: 1\nroot: {url: "git@github.com:al-the-bear/root.git", branch: main}\nrepos: []\n',
      );
    });
    tearDown(() {
      if (codeSkip == null) box.deleteSync(recursive: true);
    });

    test('BK-MSK-78: show and check: the driver, the hosts, this machine, '
        'the root url and its owner; exit 0 [2026-12-24]', () {
      final r = setup(mode(SkillSetupMode.show));
      expect(r.exit, 0, reason: miscAll(r));
      expect(r.out, contains('[step] tom_setup_workspace: $root'));
      expect(r.out, contains('[info]   .tom/fleet.yaml: driver host1'));
      expect(
        r.out,
        contains('    host1  me@10.0.0.1  $root  bash  ai=true build=false \n'),
      );
      expect(
        r.out,
        contains(
          'linux1  me@10.0.0.2  /srv/r  bash  ai=false build=true platform=linux-x64',
        ),
      );
      expect(r.out, contains('[ok]   this machine: host1'));
      expect(
        r.out,
        contains(
          '[info]   repos.yaml: root git@github.com:al-the-bear/root.git (owner al-the-bear)',
        ),
      );
      expect(setup(mode(SkillSetupMode.check)).exit, 0);
    }, skip: codeSkip);

    test('BK-MSK-79: a missing setup: show exits 0, check exits 1, both name '
        'what is missing [2026-12-24]', () {
      File(p.join(root, '.tom/fleet.yaml')).deleteSync();
      File(p.join(root, 'repos.yaml')).deleteSync();
      final s = setup(mode(SkillSetupMode.show));
      expect(s.exit, 0);
      expect(s.err, contains('[err]    .tom/fleet.yaml: missing'));
      expect(s.err, contains('repos.yaml: missing, or no root url'));
      expect(s.err, contains('tom_setup_workspace: the setup is not complete'));
      expect(setup(mode(SkillSetupMode.check)).exit, 1);
    }, skip: codeSkip);

    test('BK-MSK-80: root-url: refused while repos.yaml exists (exit 1), '
        'written into a root without one, the dry run writes nothing '
        '[2026-12-24]', () {
      final refused = setup(mode(SkillSetupMode.rootUrl, url: 'git@x:o/r.git'));
      expect(refused.exit, 1);
      expect(
        refused.err,
        contains(
          '(root url: git@github.com:al-the-bear/root.git); edit its root: row by hand',
        ),
      );
      File(p.join(root, 'repos.yaml')).deleteSync();
      final dry = setup(
        mode(SkillSetupMode.rootUrl, url: 'git@x:o/r.git', branch: 'dev'),
        dryRun: true,
      );
      expect(
        dry.out,
        contains(
          'DRY-RUN: would write $root/repos.yaml with root git@x:o/r.git (dev)',
        ),
      );
      expect(File(p.join(root, 'repos.yaml')).existsSync(), isFalse);
      final w = setup(
        mode(SkillSetupMode.rootUrl, url: 'git@x:o/r.git', branch: 'dev'),
      );
      expect(w.exit, 0);
      expect(
        File(p.join(root, 'repos.yaml')).readAsStringSync(),
        contains('root: {url: git@x:o/r.git, branch: dev}\nrepos: []\n'),
      );
      expect(setup(mode(SkillSetupMode.rootUrl)).exit, 2);
    }, skip: codeSkip);

    test('BK-MSK-81: write: refused with its findings (exit 1), written '
        'when valid, the dry run writes nothing, no JSON exit 2 '
        '[2026-12-24]', () {
      expect(setup(mode(SkillSetupMode.write)).exit, 2);
      final bad = setup(
        mode(
          SkillSetupMode.write,
          json: '{"version": 1, "driver": "x", "hosts": []}',
        ),
      );
      expect(bad.exit, 1);
      expect(bad.err, contains('[err]  tom_setup_workspace: not written:'));
      final notJson = setup(mode(SkillSetupMode.write, json: '{nope'));
      expect(notJson.exit, 1);
      final good =
          '{"version": 1, "driver": "host1", "hosts": [{"id": "host1", '
          '"hostnames": ["fixture-host1"], "root": "$root", "shell": "bash", "ai": true}]}';
      final dry = setup(mode(SkillSetupMode.write, json: good), dryRun: true);
      expect(dry.out, contains('DRY-RUN: would write $root/.tom/fleet.yaml'));
      final w = setup(mode(SkillSetupMode.write, json: good));
      expect(w.exit, 0, reason: miscAll(w));
      expect(w.out, contains('[ok] tom_setup_workspace: wrote '));
      expect(
        File(p.join(root, '.tom/fleet.yaml')).readAsStringSync(),
        isNot(contains('linux1')),
      );
    }, skip: codeSkip);

    test('BK-MSK-82: this-host: hostname, user, root, shell, platform, '
        'tab-separated [2026-12-24]', () {
      final r = setup(mode(SkillSetupMode.thisHost));
      expect(r.exit, 0);
      final keys = [
        for (final l in r.out.trim().split('\n')) l.split('\t').first,
      ];
      expect(keys, ['hostname', 'user', 'root', 'shell', 'platform']);
      expect(r.out, contains('root\t$root\n'));
    }, skip: codeSkip);

    test("BK-MSK-83: parity: show, check, this-host and the root-url refusal "
        "are the script's [2026-12-24]", () {
      // The script matches this machine's real host name; the machine_id
      // names it for both.
      for (final (args, m) in [
        (<String>[], mode(SkillSetupMode.show)),
        (['--check'], mode(SkillSetupMode.check)),
        (['--this-host'], mode(SkillSetupMode.thisHost)),
        (
          ['--root-url', 'git@x:o/r.git'],
          mode(SkillSetupMode.rootUrl, url: 'git@x:o/r.git'),
        ),
      ]) {
        final s = script(args);
        final c = setup(m);
        expect('${c.exit}', '${s.exit}', reason: '$args ${miscAll(s)}');
        expect(c.out, s.out, reason: '$args');
        expect(c.err, s.err, reason: '$args');
      }
      File(p.join(root, '.tom/fleet.yaml')).deleteSync();
      final s = script(['--check']);
      final c = setup(mode(SkillSetupMode.check));
      expect('${c.exit}${c.out}${c.err}', '${s.exit}${s.out}${s.err}');
    }, skip: codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML'));

    test('BK-MSK-84: outside a workspace: exit 2 with ws_root\'s line '
        '[2026-12-24]', () {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = skillSetupWorkspaceSkill(
        mode(SkillSetupMode.show),
        start: box.path,
        log: SkillLog(out: out, err: err),
        environment: env..remove('TOM_WS_ROOT'),
      );
      expect(code, 2);
      expect('$err', contains('not inside a Tom workspace'));
    }, skip: codeSkip);
  });
}
