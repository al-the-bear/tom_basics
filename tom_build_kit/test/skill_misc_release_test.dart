/// `buildkit :skill-release` (build_tom 04_wst2), the port of `tom_release`:
/// the cases of `test_release.sh` (dry, release, deleted, same, dirty,
/// unpushed, fleetname, workspace, config) in order on one one-host
/// fixture fleet with a bare release remote, the GitHub visibility from a
/// file (`TOM_RELEASE_VISIBILITY`) and a stand-in gitleaks on PATH (it
/// reports every `*.pem` holding a private key as `private-key`); then the
/// command's output compared with the script's for the dry runs. Pure
/// parts (the matcher, the gitleaks filter, the order, the config) get
/// unit cases.
///
/// Test IDs: BK-MSK-50..66.
@TestOn('vm')
@Timeout(Duration(minutes: 6))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/misc/misc_commands.dart';
import 'package:tom_build_kit/src/v2/skill/misc/misc_support.dart';

import 'helpers/skill_misc_fixture.dart';

late CodeFleet f;
late String h;
late String u;
late String remote;
late String rel;
late String dry;
late String vis;
late String stub;
late Map<String, String> env;

String gitOut(String dir, List<String> args) => f.out(dir, args);

void commitPush(String repo, String msg) {
  f.git(repo, ['add', '-A']);
  f.git(repo, ['commit', '-qm', msg]);
  f.git(repo, ['push', '-q', 'origin', 'HEAD:main']);
}

const gitleaksStub = r'''#!/bin/bash
# A stand-in gitleaks: `dir <tree> --report-path <file> ...`; every *.pem
# holding a private key is a `private-key` finding.
tree="$2"; report=""
while [ $# -gt 0 ]; do [ "$1" = --report-path ] && report="$2"; shift; done
first=1; printf '[' > "$report"
while IFS= read -r f; do
  grep -q 'PRIVATE KEY' "$f" || continue
  [ $first -eq 1 ] || printf ',' >> "$report"; first=0
  printf '{"RuleID":"private-key","File":"%s","StartLine":1,"Match":"-----BEGIN PRIVATE KEY-----"}' "$f" >> "$report"
done < <(find "$tree" -name '*.pem' -type f | sort)
printf ']' >> "$report"
''';

Future<MiscRun> run(
  List<String> args, {
  Map<String, String> extra = const {},
}) => runMisc(
  {...env, ...extra},
  [
    ':skill-release',
    '--no-pull',
    '--release-dir',
    rel,
    '--release-url',
    remote,
    ...args,
  ],
  root: h,
  cwd: h,
);

MiscRun script(List<String> args, {Map<String, String> extra = const {}}) =>
    runMiscScript(
      {...env, ...extra},
      'tom_release',
      ['--no-pull', '--release-dir', rel, '--release-url', remote, ...args],
      cwd: h,
    );

void buildRelease() {
  f = CodeFleet.build(hosts: 1, prefix: 'bk_msk_rel_');
  h = f.h(1);
  u = f.urlBase;
  write(
    p.join(h, '.tom/fleet.yaml'),
    '# A fixture fleet (fixture_setup.sh).\nversion: 1\ndriver: host1\nhosts:\n'
    '  - id: host1\n    hostnames: ["fixture-host1"]\n    root: "$h"\n    shell: bash\n    ai: true\n'
    '  - id: linux1\n    hostnames: ["fixture-linux1"]\n    ssh: user2@10.20.30.1\n    root: "/srv/fleet/myroot"\n    shell: bash\n    ai: true\n'
    '  - id: linux2\n    hostnames: ["fixture-linux2"]\n    ssh: user2@10.20.30.9\n    root: "/srv/fleet/myroot"\n    shell: bash\n    ai: true\n'
    '  - id: win1\n    hostnames: ["fixture-win1"]\n    ssh: user3@10.20.30.6\n    root: "/c/work/myroot"\n    shell: gitbash\n    ai: true\n',
  );
  vis = p.join(f.base, 'visibility.tsv');
  File(vis).writeAsStringSync(
    [
      for (final n in ['root', 'app', 'lib', 'fork', 'state', 'bin'])
        '$u$n.git\tpublic',
      '${u}inner.git\tprivate',
      '',
    ].join('\n'),
  );
  remote = p.join(f.base, 'release.git');
  f.git(f.base, ['init', '-q', '--bare', '-b', 'main', remote]);
  rel = p.join(f.base, 'al_the_bear_release');
  dry = p.join(f.base, 'dry');
  stub = p.join(f.base, 'stub');
  miscStub(stub, 'gitleaks', gitleaksStub);
  env = {
    ...f.env,
    'TOM_WS_ROOT': h,
    'TOM_RELEASE_VISIBILITY': vis,
    'PATH': '$stub:${f.env['PATH']}',
  };
  final lib = '$h/libs/lib';
  write('$lib/.gitignore', 'secret.local\n');
  write('$lib/gone.txt', 'to be deleted\n');
  commitPush(lib, 'lib: ignore secret.local, gone.txt');
  write('$lib/secret.local', 'local only\n');
  Link('$h/code/app/_ai').createSync('../../state/_ai');
  write('$h/code/app/CLAUDE.md', '# app\n');
  File(
    '$h/code/app/.git/info/exclude',
  ).writeAsStringSync('/_ai\n/CLAUDE.md\n', mode: FileMode.append);
}

bool exists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

List<String> tree(String ref) =>
    gitOut(remote, ['ls-tree', '-r', '--name-only', ref]).split('\n');

void main() {
  group('the pure parts', () {
    test('BK-MSK-50: the matcher: literal, folder, glob; [1] literal first '
        '[2026-12-24]', () {
      expect(skillReleaseMatches('notes/a.md', 'notes/'), isTrue);
      expect(skillReleaseMatches('notesx/a.md', 'notes/'), isFalse);
      expect(
        skillReleaseMatches('keys/[1]-hosts.sql', 'keys/[1]-hosts.sql'),
        isTrue,
      );
      expect(skillReleaseMatches('keys/a.pem', 'keys/*.pem'), isTrue);
      expect(skillReleaseMatches('a/b/c.pem', '*.pem'), isTrue);
      expect(skillReleaseMatch(['hosts.md\t', '\trule'], ['hosts.md', 'x']), [
        'hosts.md',
      ]);
    });

    test('BK-MSK-51: the gitleaks filter: --allow, a path allow with or '
        'without a rule, .git, an unreadable report [2026-12-24]', () {
      const report =
          '[{"RuleID":"private-key","File":"/t/keys/k.pem","StartLine":1,"Match":"KEY"},'
          '{"RuleID":"generic-api-key","File":"/t/a.txt","StartLine":3,"Match":"EXAMPLE_TOKEN"},'
          '{"RuleID":"x","File":"/t/.git/config","StartLine":1,"Match":"y"}]';
      expect(skillReleaseLeaks(report, '/t/', '', const []), [
        'private-key keys/k.pem:1',
        'generic-api-key a.txt:3',
      ]);
      expect(skillReleaseLeaks(report, '/t/', 'EXAMPLE', const []), [
        'private-key keys/k.pem:1',
      ]);
      expect(
        skillReleaseLeaks(report, '/t/', '', const ['keys/*.pem\tprivate-key']),
        ['generic-api-key a.txt:3'],
      );
      expect(
        skillReleaseLeaks(report, '/t/', '', const ['keys/*.pem\tother']),
        hasLength(2),
      );
      expect(skillReleaseLeaks(null, '/t/', '', const []), [
        'gitleaks wrote no readable report',
      ]);
    });

    test('BK-MSK-52: shallowest first, then by path; the local minute with '
        'its offset [2026-12-24]', () {
      SkillReleaseRepo r(String sub) =>
          (abs: '/$sub', sub: sub, rel: sub, branch: 'main', url: '');
      expect(
        skillReleaseSorted([
          r('b/c'),
          r('z'),
          r('.'),
          r('a'),
        ]).map((x) => x.sub),
        ['.', 'a', 'z', 'b/c'],
      );
      expect(
        miscLocalMinute(DateTime(2026, 12, 24, 9, 5)),
        matches(RegExp(r'^2026-12-24T09:05[+-]\d\d:\d\d$')),
      );
      expect(miscReadTabs('a\t\tb\tc\td', 3), ['a', 'b', 'c\td']);
      expect(miscReadTabs('a\tb', 3), ['a', 'b', '']);
    });
  });

  group('test_release.sh', () {
    setUpAll(() {
      if (codeSkip == null) buildRelease();
    });
    tearDownAll(() {
      if (codeSkip == null) f.dispose();
    });

    test('BK-MSK-53: dry: a plain folder with the three public trees and '
        'RELEASE.yaml, nothing private, ignored or pushed; again replaces '
        'it; a foreign folder is refused [2026-12-24]', () async {
      final libHead = gitOut('$h/libs/lib', ['rev-parse', 'HEAD']);
      final r = await run(['root', '--dry-run', '--out', dry]);
      expect(r.exit, 0, reason: miscAll(r));
      expect(Directory(dry).existsSync(), isTrue);
      expect(exists('$dry/.git'), isFalse);
      expect(File('$dry/.tom_release_dryrun').existsSync(), isTrue);
      expect(File('$dry/repos.yaml').existsSync(), isTrue);
      expect(Directory('$dry/code/app').listSync(), isNotEmpty);
      expect(File('$dry/libs/lib/gone.txt').existsSync(), isTrue);
      expect(File('$dry/libs/lib/.gitignore').existsSync(), isTrue);
      for (final d in [
        'code/app/inner',
        'forks/fork',
        'state/_ai',
        'bin/tom_binaries',
        'up/up',
        'libs/lib/secret.local',
      ]) {
        expect(exists('$dry/$d'), isFalse, reason: d);
      }
      final yaml = File('$dry/RELEASE.yaml').readAsStringSync();
      expect(yaml, contains('\nversion: v1\n'));
      expect(yaml, matches(RegExp('path: "libs/lib".*commit: $libHead')));
      expect(
        yaml,
        contains('path: "code/app/inner", why: "private on GitHub"'),
      );
      expect(yaml, contains('path: "forks/fork", why: "kind fork"'));
      expect(gitOut(remote, ['for-each-ref']), isEmpty);
      expect(exists(rel), isFalse);
      expect((await run(['root', '--dry-run', '--out', dry])).exit, 0);
      write(p.join(f.base, 'notmine', 'file'), 'keep\n');
      final foreign = await run([
        'root',
        '--dry-run',
        '--out',
        p.join(f.base, 'notmine'),
      ]);
      expect(foreign.exit, 2);
      expect(File(p.join(f.base, 'notmine', 'file')).existsSync(), isTrue);
    }, skip: codeSkip);

    test('BK-MSK-54: release: commit `release v1 <timestamp>`, tag v1, the '
        "children's files in it, nothing ignored, private or forked "
        '[2026-12-24]', () async {
      final r = await run(['root']);
      expect(r.exit, 0, reason: miscAll(r));
      expect(
        gitOut(remote, ['log', '-1', '--format=%s', 'main']),
        matches(RegExp(r'^release v1 \d{4}-\d\d-\d\dT')),
      );
      expect(
        gitOut(remote, ['rev-parse', 'v1^{commit}']),
        gitOut(remote, ['rev-parse', 'main']),
      );
      final files = tree('main');
      expect(files, contains('libs/lib/gone.txt'));
      expect(files.any((x) => x.startsWith('code/app/')), isTrue);
      expect(
        files.any(
          (x) =>
              x.contains('secret.local') ||
              x.startsWith('code/app/inner/') ||
              x.startsWith('forks/'),
        ),
        isFalse,
      );
    }, skip: codeSkip);

    test('BK-MSK-55: deleted: gone from v2, whose parent is v1; same: no v3 '
        '[2026-12-24]', () async {
      final lib = '$h/libs/lib';
      f.git(lib, ['rm', '-q', 'gone.txt']);
      f.git(lib, ['commit', '-qm', 'lib: gone.txt deleted']);
      f.git(lib, ['push', '-q', 'origin', 'HEAD:main']);
      final r = await run(['root']);
      expect(r.exit, 0, reason: miscAll(r));
      expect(tree('v2'), isNot(contains('libs/lib/gone.txt')));
      expect(
        gitOut(remote, ['rev-parse', 'v2^1']),
        gitOut(remote, ['rev-parse', 'v1^{commit}']),
      );
      expect(gitOut(remote, ['rev-list', '--count', 'v2']), '2');
      final same = await run(['root']);
      expect(same.exit, 0);
      expect(same.out, contains('nothing changed since the last release'));
      expect(gitOut(remote, ['rev-parse', '-q', '--verify', 'v3']), isEmpty);
    }, skip: codeSkip);

    test('BK-MSK-56: dirty: refused (exit 1), nothing pushed; a dry run '
        'names it, builds the folder from the committed trees, exits 1; '
        'unpushed: refused [2026-12-24]', () async {
      final before = gitOut(remote, ['rev-parse', 'main']);
      write('$h/libs/lib/wip.txt', 'work in progress\n');
      final r = await run(['root']);
      expect(r.exit, 1);
      expect(r.err, contains('libs/lib: uncommitted changes'));
      expect(gitOut(remote, ['rev-parse', 'main']), before);
      final d = await run(['root', '--dry-run', '--out', dry]);
      expect(d.exit, 1);
      expect(d.err, contains('a real run would refuse'));
      expect(File('$dry/RELEASE.yaml').existsSync(), isTrue);
      expect(exists('$dry/libs/lib/wip.txt'), isFalse);
      File('$h/libs/lib/wip.txt').deleteSync();
      write('$h/libs/lib/local.txt', 'local commit\n');
      f.git('$h/libs/lib', ['add', 'local.txt']);
      f.git('$h/libs/lib', ['commit', '-qm', 'lib: not pushed']);
      final up = await run(['root']);
      expect(up.exit, 1);
      expect(up.err, contains('libs/lib: 1 commit(s) not pushed'));
      expect(gitOut(remote, ['rev-parse', 'main']), before);
      f.git('$h/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
    }, skip: codeSkip);

    test(
      'BK-MSK-57: fleetname: a host name refuses (exit 1), nothing pushed, '
      'the release clone clean; --private skips the check [2026-12-24]',
      () async {
        final before = gitOut(remote, ['rev-parse', 'main']);
        write('$h/libs/lib/hosts.md', 'ssh user2@10.20.30.1 runs on linux1\n');
        commitPush('$h/libs/lib', 'lib: a note naming a host');
        final r = await run(['root']);
        expect(r.exit, 1, reason: miscAll(r));
        expect(r.err, contains('fleet-private names'));
        expect(r.err, contains('libs/lib/hosts.md'));
        expect(gitOut(remote, ['rev-parse', 'main']), before);
        expect(f.status(rel), isEmpty);
        final priv = await run([
          'root',
          '--private',
          '--dry-run',
          '--out',
          dry,
        ]);
        expect(priv.exit, 0, reason: miscAll(priv));
        f.git('$h/libs/lib', ['rm', '-q', 'hosts.md']);
        f.git('$h/libs/lib', ['commit', '-qm', 'lib: note removed']);
        f.git('$h/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      },
      skip: codeSkip,
    );

    test("BK-MSK-58: workspace: 'app' found by name, its tree at the top, "
        'its private inner left out; an unknown name exits 2 listing the '
        'workspace folders [2026-12-24]', () async {
      final out = p.join(f.base, 'dry_app');
      final r = await run(['app', '--dry-run', '--out', out]);
      expect(r.exit, 0, reason: miscAll(r));
      final first = gitOut('$h/code/app', ['ls-files']).split('\n').first;
      expect(File('$out/$first').existsSync(), isTrue);
      expect(exists('$out/inner'), isFalse);
      final yaml = File('$out/RELEASE.yaml').readAsStringSync();
      expect(
        yaml,
        contains('path: "code/app/inner", why: "private on GitHub"'),
      );
      expect(yaml, isNot(contains('libs/lib')));
      final unknown = await run(['nosuch', '--dry-run']);
      expect(unknown.exit, 2);
      expect(unknown.err, contains("no workspace folder named 'nosuch'"));
      expect(unknown.err, contains('    root '));
      expect(unknown.err, contains('    app '));
    }, skip: codeSkip);

    test('BK-MSK-59: config: own_repository takes the private workspace '
        'repository in (not without), notes/ excluded and counted, allowed '
        'fleet names and test key pass; a new file with a fleet name and an '
        'allow for another rule still refuse [2026-12-24]', () async {
      final a = '$h/code/app';
      final vis2 = p.join(f.base, 'visibility_app_private.tsv');
      File(vis2).writeAsStringSync(
        File(vis).readAsStringSync().replaceFirst(
          '${u}app.git\tpublic',
          '${u}app.git\tprivate',
        ),
      );
      final x = {'TOM_RELEASE_VISIBILITY': vis2};
      write('$a/notes/private.md', 'personal\n');
      write('$a/hosts.md', 'built on linux1\n');
      write('$a/keys/[1]-hosts.sql', 'on linux2\n');
      write(
        '$a/keys/test_key.pem',
        '-----BEGIN PRIVATE KEY-----\nMIIfixture\n-----END PRIVATE KEY-----\n',
      );
      commitPush(a, 'app: notes, hosts.md, a test key');
      File(
        '$a/.git/info/exclude',
      ).writeAsStringSync('/.tom/\n', mode: FileMode.append);
      write('$a/.tom/release.yaml', '''
own_repository: true
exclude:
  - notes/
allow:
  fleet_names:
    - hosts.md
    - "keys/[1]-hosts.sql"
  gitleaks:
    - {path: "keys/*.pem", rule: private-key, reason: a test key}
''');
      final conf = p.join(f.base, 'dry_conf');
      Future<MiscRun> app() =>
          run(['app', '--dry-run', '--out', conf], extra: x);
      final r = await app();
      expect(r.exit, 0, reason: miscAll(r));
      final yaml = File('$conf/RELEASE.yaml').readAsStringSync();
      expect(yaml, contains('path: ".", url: "${u}app.git"'));
      expect(File('$conf/hosts.md').existsSync(), isTrue);
      expect(exists('$conf/notes'), isFalse);
      expect(yaml, contains('files_excluded: 1'));
      expect(r.out, contains('fleet names: 2 file(s) allowed'));
      expect(File('$conf/keys/test_key.pem').existsSync(), isTrue);
      final confFile = File('$a/.tom/release.yaml');
      final text = confFile.readAsStringSync();
      confFile.writeAsStringSync(
        text.replaceFirst('own_repository: true\n', ''),
      );
      expect((await app()).exit, 1);
      confFile.writeAsStringSync(
        '${confFile.readAsStringSync()}own_repository: true\n',
      );
      write('$a/more_hosts.md', 'also on win1\n');
      commitPush(a, 'app: another note naming a host');
      final again = await app();
      expect(again.exit, 1);
      expect(again.err, contains('more_hosts.md'));
      expect(
        again.err,
        isNot(matches(RegExp(r'^\[err\] +hosts.md', multiLine: true))),
      );
      f.git(a, ['rm', '-q', 'more_hosts.md']);
      f.git(a, ['commit', '-qm', 'app: note removed']);
      f.git(a, ['push', '-q', 'origin', 'HEAD:main']);
      confFile.writeAsStringSync(
        confFile.readAsStringSync().replaceFirst(
          'rule: private-key',
          'rule: generic-api-key',
        ),
      );
      final rule = await app();
      expect(rule.exit, 1);
      expect(rule.err, contains('private-key keys/test_key.pem'));
      confFile.writeAsStringSync(
        confFile.readAsStringSync().replaceFirst(
          'rule: generic-api-key',
          'rule: private-key',
        ),
      );
    }, skip: codeSkip);

    test("BK-MSK-60: parity: the dry runs (root, app with its configuration, "
        "an unknown name) print the script's lines and write the same "
        'RELEASE.yaml [2026-12-24]', () async {
      final x = {
        'TOM_RELEASE_VISIBILITY': p.join(f.base, 'visibility_app_private.tsv'),
      };
      // The script counts the new files with `grep -vc 'a\\|b'`: GNU grep
      // reads the alternation and leaves the dry-run marker out, the BSD
      // grep of macOS does not and counts it. The port leaves it out on
      // every platform, so the count is not compared.
      String norm(String s, String out) => s
          .replaceAll(out, '<OUT>')
          .replaceAll(RegExp(r'; \d+ new file\(s\)'), '; <N> new file(s)')
          .replaceAll(
            RegExp(r'\d{4}-\d\d-\d\dT\d\d:\d\d[+-]\d\d:\d\d'),
            '<TS>',
          );
      for (final (ws, extra) in [('root', <String, String>{}), ('app', x)]) {
        final so = p.join(f.base, 'par_s_$ws');
        final co = p.join(f.base, 'par_c_$ws');
        final s = script([ws, '--dry-run', '--out', so], extra: extra);
        final c = await run([ws, '--dry-run', '--out', co], extra: extra);
        expect('${c.exit}', '${s.exit}', reason: '$ws\n${miscAll(s)}');
        expect(norm(c.out, co), norm(s.out, so), reason: ws);
        expect(norm(c.err, co), norm(s.err, so), reason: ws);
        expect(
          norm(File('$co/RELEASE.yaml').readAsStringSync(), co),
          norm(File('$so/RELEASE.yaml').readAsStringSync(), so),
        );
      }
      final s = script(['nosuch', '--dry-run']);
      final c = await run(['nosuch', '--dry-run']);
      expect('${c.exit}${c.err}', '${s.exit}${s.err}');
    }, skip: codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML'));

    test('BK-MSK-61: the preamble: no workspace named, two named, a missing '
        'gitleaks [2026-12-24]', () async {
      final none = await run([]);
      expect(none.exit, 2);
      expect(none.err, contains('name the workspace'));
      final two = await run(['a', 'b']);
      expect(two.exit, 2);
      expect(two.err, contains('tom_release: one workspace only (a, b)'));
      final noLeaks = await run(
        ['root', '--dry-run'],
        extra: {'PATH': '/usr/bin:/bin'},
      );
      expect(noLeaks.exit, 2);
      expect(
        noLeaks.err,
        contains('gitleaks not found (brew install gitleaks)'),
      );
    }, skip: codeSkip);
  });
}
