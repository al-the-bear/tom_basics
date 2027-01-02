/// `:skill-repos`, `:skill-workspaces` and `:skill-setup-workspace` (build_tom
/// 04_wst1): the ports of the fleet skills' `repos.py`, `tom_repos.py`,
/// `tom_workspaces.py` and `fleet_setup.py`. The cases of their fixture
/// tests (`fleet_fx_repos_manifest_test.dart`, `fleet_fx_tom_repos_test.dart`,
/// `fleet_fx_tom_repos_split_test.dart`, `fleet_fx_tom_workspaces_test.dart`,
/// `fleet_fx_repos_workspaces_test.dart`) run on the fixture fleet of
/// `make_fixture_repos.sh`, and each command's output is compared with its
/// script's on the same tree, byte for byte, where Python can run them.
///
/// Test IDs: BK-SKF-1..15.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/skill/skill_fleet.dart';
import 'package:tom_build_kit/src/v2/skill/skill_fleet_executors.dart';

final String? skills = () {
  var dir = Directory.current.absolute.path;
  while (true) {
    final candidate = p.join(dir, '.claude', 'skills');
    if (File(
      p.join(candidate, '_lib', 'fixtures', 'make_fixture_repos.sh'),
    ).existsSync()) {
      return candidate;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}();

final _skip = skills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : null;

/// Whether the scripts can run (python3 with PyYAML and jsonschema): the
/// parity cases need them.
final bool _python = () {
  try {
    return Process.runSync('python3', [
          '-c',
          'import yaml, jsonschema',
        ]).exitCode ==
        0;
  } on ProcessException {
    return false;
  }
}();

late Directory base;
late String remotes;
late String h1;
late String h2;
late Map<String, String> env;
const forkBranch = 'tom/1.0-patches';

ProcessResult git(String dir, List<String> args) {
  final r = Process.runSync(
    'git',
    args,
    workingDirectory: dir,
    environment: env,
  );
  if (r.exitCode != 0) throw StateError('git $args in $dir: ${r.stderr}');
  return r;
}

void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

void buildFleet() {
  base = Directory(
    Directory.systemTemp.createTempSync('bk_skf_').resolveSymbolicLinksSync(),
  );
  final dest = p.join(base.path, 'fleet');
  remotes = p.join(dest, 'remotes');
  final config = File(p.join(base.path, 'gitconfig'))
    ..writeAsStringSync('''
[user]
\tname = fixture
\temail = fixture@local
[init]
\tdefaultBranch = main
[protocol "file"]
\tallow = always
[url "${base.path}/"]
\tinsteadOf = git@fixture:
''');
  env = {
    ...Platform.environment,
    'GIT_CONFIG_GLOBAL': config.path,
    'GIT_CONFIG_NOSYSTEM': '1',
    'TOM_FIXTURE_HERMETIC_GITCONFIG': config.path,
  }..remove('TOM_REPOS_HOST');
  final built = Process.runSync('bash', [
    p.join(skills!, '_lib', 'fixtures', 'make_fixture_repos.sh'),
    dest,
    '--hosts',
    '2',
  ], environment: env);
  if (built.exitCode != 0) throw StateError('fixture: ${built.stderr}');
  h1 = p.join(dest, 'hosts', 'host1');
  h2 = p.join(dest, 'hosts', 'host2');
  // The schema takes git@ and https:// URLs only (repos.py takes any
  // string): the fixture's local paths become git@fixture: URLs.
  for (final host in [h1, h2]) {
    final yaml = File(p.join(host, 'repos.yaml'));
    yaml.writeAsStringSync(
      yaml.readAsStringSync().replaceAllMapped(
        RegExp('"?${RegExp.escape(base.path)}/([^",}]+)"?'),
        (m) => 'git@fixture:${m[1]}',
      ),
    );
  }
}

/// The URL of the bare repository at [rel] (under the base folder).
String fx(String rel) => 'git@fixture:$rel';

/// Runs buildkit in-process; the commands' stdout and stderr, the exit code.
Future<({int exit, String out, String err})> bk(
  String root,
  List<String> args, {
  String? hostname,
}) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final previous = Directory.current;
  Directory.current = root;
  try {
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        ...createBuildkitExecutors(),
        'skill-repos': SkillReposExecutor(out: out, err: err),
        'skill-workspaces': SkillWorkspacesExecutor(out: out, err: err),
        'skill-setup-workspace': SkillSetupWorkspaceExecutor(
          out: out,
          err: err,
          hostname: hostname,
        ),
      },
      output: StringBuffer(),
    ).run(args);
    return (exit: result.exitCode, out: '$out', err: '$err');
  } finally {
    Directory.current = previous;
  }
}

/// Runs a script of the skills' library: stdout, the exit code.
({int exit, String out, String err}) py(
  String script,
  List<String> args, {
  String? cwd,
}) {
  final r = Process.runSync(
    'python3',
    [p.join(skills!, '_lib', script), ...args],
    workingDirectory: cwd,
    environment: env,
  );
  return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
}

List<String> rels(String rows) => [
  for (final l in const LineSplitter().convert(rows))
    if (l.isNotEmpty) l.split('\t')[1],
];

void main() {
  setUpAll(() {
    if (_skip == null) buildFleet();
  });
  tearDownAll(() {
    if (_skip == null) base.deleteSync(recursive: true);
  });

  group('the setup (fleet_setup.py)', () {
    test('BK-SKF-1: machine by .tom/machine_id or the hostname patterns, '
        'the host rows, the driver, the private names [2026-12-24]', () async {
      final data = fleetLoad(h1);
      expect(fleetIds(data), ['host1', 'host2']);
      expect(fleetMachine(h1, data: data), 'host1', reason: 'machine_id');
      final rows = await bk(h1, [
        '-R',
        h1,
        ':skill-setup-workspace',
        '--query',
        'hosts',
      ]);
      expect(rows.exit, 0);
      expect(const LineSplitter().convert(rows.out).length, 2);
      expect(rows.out.split('\n').first.split('\t').first, 'host1');
      final driver = await bk(h1, [
        '-R',
        h1,
        ':skill-setup-workspace',
        '--query',
        'driver',
      ]);
      expect(driver.out.trim(), 'host1');
      expect(fleetPrivateRe(data), contains(r'\bhost1\b'));
      expect(fleetGlobMatches('alexiss-macbook-pro', '*macbook*'), isTrue);
      expect(fleetGlobMatches('buildbox7', 'build[a-z]ox?'), isTrue);
      expect(fleetGlobMatches('other', '*macbook*'), isFalse);
      if (_python) {
        for (final q in ['machine', 'hosts', 'driver', 'private-re', 'check']) {
          final dart = await bk(h1, [
            '-R',
            h1,
            ':skill-setup-workspace',
            '--query',
            q,
          ]);
          final script = py('fleet_setup.py', [q, h1]);
          expect(dart.out, script.out, reason: q);
          expect(dart.exit, script.exit, reason: q);
        }
      }
    }, skip: _skip);

    test('BK-SKF-2: check names ids listed twice, a driver that is no host, a '
        'missing ssh destination, a host matching no hostnames; exit 3 '
        '[2026-12-24]', () async {
      final root = p.join(base.path, 'setup_bad');
      write(p.join(root, 'buildkit_master.yaml'), '');
      write(p.join(root, '.tom', 'fleet.yaml'), '''
version: 1
driver: nobody
hosts:
  - {id: one, hostnames: ['zz-one*'], root: /x}
  - {id: one, hostnames: ['zz-two*'], root: /y, ssh: a@b}
''');
      final r = await bk(root, [
        '-R',
        root,
        ':skill-setup-workspace',
        '--query',
        'check',
      ], hostname: 'elsewhere');
      expect(r.exit, 3);
      expect(r.out, contains('host id `one` is listed more than once'));
      expect(
        r.out,
        contains('driver `nobody` is none of the hosts (one, one)'),
      );
      expect(r.out, contains('host `one` has no `ssh` destination'));
      expect(r.out, contains('matches no `hostnames`'));
      final nothing = p.join(base.path, 'nothing');
      write(p.join(nothing, 'buildkit_master.yaml'), '');
      final missing = await bk(nothing, [
        '-R',
        nothing,
        ':skill-setup-workspace',
        '--query',
        'machine',
      ]);
      expect(missing.exit, 3);
      expect(missing.err, contains(fleetSetupHint));
    }, skip: _skip);

    test('BK-SKF-3: write puts the setup into .tom/fleet.yaml after the '
        'check, a host not matching here allowed; it reads back the same, '
        'also for the script [2026-12-24]', () async {
      final root = p.join(base.path, 'setup_write');
      write(p.join(root, 'buildkit_master.yaml'), '');
      write(p.join(root, '.tom', 'tom_root.yaml'), 'version: 1\n');
      final setup = {
        'version': 1,
        'driver': 'mbp',
        'hosts': [
          {
            'id': 'mbp',
            'hostnames': ['*macbook*', 'mbp'],
            'ssh': 'me@10.0.0.4',
            'root': '/Users/me/Code/root',
            'ai': true,
            'build': true,
            'platform': 'darwin-arm64',
          },
          {
            'id': 'box',
            'hostnames': ['box*'],
            'ssh': 'me@10.0.0.5',
            'root': '/home/me/root',
            'shell': 'bash',
          },
        ],
      };
      final r = await bk(root, [
        '-R',
        root,
        ':skill-setup-workspace',
        '--write',
        jsonEncode(setup),
      ], hostname: 'elsewhere');
      expect(r.exit, 0, reason: r.err);
      // The skill's form (tom_setup_workspace.sh --write, build_tom 04_wst2).
      expect(
        r.out,
        contains('tom_setup_workspace: wrote ${fleetSetupPath(root)}'),
      );
      expect(fleetLoad(root), setup);
      if (_python) {
        final back = Process.runSync('python3', [
          '-c',
          'import json,sys,yaml; d=yaml.safe_load(open(sys.argv[1])); '
              'print(json.dumps(d, sort_keys=True))',
          fleetSetupPath(root),
        ]);
        expect(jsonDecode('${back.stdout}'), setup);
      }
      final bad = await bk(root, [
        '-R',
        root,
        ':skill-setup-workspace',
        '--write',
        '{"version": 1, "driver": "x", "hosts": []}',
      ]);
      expect(bad.exit, 1, reason: 'the script: not written, exit 1');
      expect(bad.err, contains('not written'));
    }, skip: _skip);
  });

  group('the queries (repos.py, repos_lib.sh)', () {
    Future<String> q(String root, List<String> args) async {
      final r = await bk(root, ['-R', root, ':skill-repos', ...args]);
      expect(r.exit, 0, reason: r.err);
      return r.out;
    }

    test('BK-SKF-4: entries deepest first, the six fields, --kind, hosts, '
        'on-demand entries, --all-hosts (test_repos_manifest A) '
        '[2026-12-24]', () async {
      expect(rels(await q(h1, ['--query', 'entries', '--host', 'host1'])), [
        'code/app/inner',
        'bin/tom_binaries',
        'code/app',
        'forks/fork',
        'libs/lib',
        'state/_ai',
        'up/up',
      ]);
      final app = (await q(h1, [
        '--query',
        'entries',
        '--host',
        'host1',
      ])).split('\n').firstWhere((l) => l.contains('\tcode/app\t'));
      final f = app.split('\t');
      expect(
        [f[0], f[1], f[2], f[3], f[4]],
        [p.join(h1, 'code/app'), 'code/app', 'code', 'main', '-'],
      );
      final up = (await q(h1, [
        '--query',
        'entries',
        '--host',
        'host1',
        '--kind',
        'upstream',
      ])).trim().split('\t');
      expect(up[2], 'upstream');
      expect(up[3], '-');
      expect(up[4], hasLength(40));
      expect(
        rels(
          await q(h1, [
            '--query',
            'entries',
            '--host',
            'host1',
            '--kind',
            'code,fork',
          ]),
        ),
        ['code/app/inner', 'code/app', 'forks/fork', 'libs/lib'],
      );
      expect(
        rels(await q(h2, ['--query', 'entries', '--host', 'host2'])),
        contains('only2'),
      );
      expect(
        rels(await q(h1, ['--query', 'entries', '--host', 'host1'])),
        isNot(contains('only2')),
      );
      final both = [
        ...rels(await q(h1, ['--query', 'entries', '--host', 'host1'])),
        ...rels(await q(h2, ['--query', 'entries', '--host', 'host2'])),
      ];
      expect(both, isNot(contains('up/ondemand')));
      expect(
        rels(await q(h1, ['--query', 'entries', '--all-hosts'])),
        hasLength(9),
      );
      final bad = await bk(h1, [
        '-R',
        h1,
        ':skill-repos',
        '--query',
        'entries',
        '--kind',
        'nonsense',
      ]);
      expect(bad.exit, 2);
    }, skip: _skip);

    test('BK-SKF-5: links, the branch of an entry, unknown clones '
        '(test_repos_manifest B, C) [2026-12-24]', () async {
      expect(
        (await q(h1, ['--query', 'links'])).trim(),
        '${p.join(h1, 'wsA/_ai')}\twsA/_ai\t../state/_ai',
      );
      expect((await q(h1, ['--branch-of', 'forks/fork'])).trim(), forkBranch);
      expect(
        (await q(h1, ['--branch-of', p.join(h1, 'code/app/inner')])).trim(),
        'main',
      );
      expect(
        (await bk(h1, ['-R', h1, ':skill-repos', '--branch-of', 'up/up'])).exit,
        1,
      );
      expect(
        (await bk(h1, [
          '-R',
          h1,
          ':skill-repos',
          '--branch-of',
          'no/entry',
        ])).exit,
        1,
      );
      expect((await q(h1, ['--query', 'unknown'])).trim(), '');
      for (final d in [
        'stray/x',
        'ztmp_run/r',
        'libs/lib/node_modules/pkg',
        'libs/lib/.dart_tool/tool',
        'code/app/build/macos/checkout',
      ]) {
        git(h1, ['init', '-q', p.join(h1, d)]);
      }
      git(p.join(h1, 'libs/lib'), [
        'worktree',
        'add',
        '-q',
        p.join(h1, 'plain_worktree'),
        '-b',
        'run2',
      ]);
      git(h1, [
        'clone',
        '-q',
        p.join(remotes, 'only2.git'),
        p.join(h1, 'only2'),
      ]);
      try {
        expect((await q(h1, ['--query', 'unknown'])).trim(), 'stray/x');
        if (_python) {
          expect(
            await q(h1, ['--query', 'unknown']),
            py('repos.py', [p.join(h1, 'repos.yaml'), 'unknown']).out,
          );
        }
      } finally {
        for (final d in ['stray', 'ztmp_run', 'only2']) {
          Directory(p.join(h1, d)).deleteSync(recursive: true);
        }
        git(p.join(h1, 'libs/lib'), [
          'worktree',
          'remove',
          '--force',
          p.join(h1, 'plain_worktree'),
        ]);
        for (final d in [
          'libs/lib/node_modules',
          'libs/lib/.dart_tool/tool',
          'code/app/build',
        ]) {
          Directory(p.join(h1, d)).deleteSync(recursive: true);
        }
      }
    }, skip: _skip);

    test('BK-SKF-6: every query with its options answers what repos.py '
        'answers, byte for byte [2026-12-24]', () async {
      final yaml = p.join(h1, 'repos.yaml');
      final cases = <List<String>>[
        for (final query in [
          'entries',
          'links',
          'workspaces',
          'ai-rows',
          'ai-plain',
          'ai-url',
          'binaries',
          'binaries-url',
          'root-branch',
          'root-url',
          'validate',
        ])
          [query],
        ['entries', '--host', 'host1'],
        ['entries', '--host', 'host2', '--with-workspace'],
        ['entries', '--all-hosts', '--all-workspaces'],
        ['entries', '--kind', 'code'],
        ['ai-rows', '--host', 'host1'],
        ['binaries', '--host', 'host2'],
      ];
      for (final c in cases) {
        final query = c.first;
        final rest = c.sublist(1);
        final dart = await bk(h1, [
          '-R',
          h1,
          ':skill-repos',
          '--query',
          query,
          ...rest,
        ]);
        if (!_python) continue;
        final script = py('repos.py', [yaml, ...rest, query]);
        expect(dart.out, script.out, reason: c.join(' '));
        expect(dart.exit, script.exit, reason: c.join(' '));
      }
    }, skip: _python ? _skip : 'python3 with PyYAML and jsonschema is needed');

    test('BK-SKF-7: an invalid repos.yaml is exit 3 with every problem named '
        'and nothing printed (test_repos_manifest H) [2026-12-24]', () async {
      final root = p.join(base.path, 'bad_manifest');
      write(p.join(root, 'buildkit_master.yaml'), '');
      write(p.join(root, 'repos.yaml'), '''
version: 1
root: {url: git@x:root.git, branch: main}
repos:
  - {path: a, url: git@x:u.git, kind: code, branch: main}
  - {path: a, url: git@x:u.git, kind: code, branch: main}
  - {path: ../b, url: git@x:u.git, kind: code, branch: main}
  - {path: c, url: git@x:u.git, kind: upstream, pin: abc}
  - {path: d, url: git@x:u.git, kind: code}
  - {path: e, url: git@x:u.git, kind: nonsense, branch: main}
links:
  - {path: f}
''');
      final r = await bk(root, [
        '-R',
        root,
        ':skill-repos',
        '--query',
        'entries',
      ]);
      expect(r.exit, 3);
      expect(r.out, isEmpty);
      for (final want in [
        'a: listed twice',
        '`path` is not valid (`../b`)',
        '`pin` is not valid (`abc`)',
        '`branch` missing',
        'unknown kind `nonsense`',
        '`target` missing',
      ]) {
        expect(r.err, contains(want), reason: want);
      }
    }, skip: _skip);
  });

  group('tom_repos (--check, --apply, --split)', () {
    late String root;

    /// fleet_fx_tom_repos_test.dart's tree: a root and the code clone `a` from a local
    /// remote, an upstream inside it, a link, the fleet setup.
    setUp(() {
      final id = 'tr_${DateTime.now().microsecondsSinceEpoch}';
      root = p.join(base.path, id);
      final remote = p.join(base.path, '${id}_remotes');
      for (final name in ['root', 'a', 'up']) {
        final bare = p.join(remote, '$name.git');
        git(base.path, ['init', '-q', '--bare', bare]);
        final work = p.join(remote, '${name}_work');
        git(base.path, ['clone', '-q', bare, work]);
        write(p.join(work, 'README.md'), '$name\n');
        git(work, ['add', '-A']);
        git(work, ['commit', '-q', '-m', 'init']);
        git(work, ['push', '-q', 'origin', 'HEAD:main']);
      }
      String url(String name) => fx('${id}_remotes/$name.git');
      git(base.path, ['clone', '-q', url('root'), root]);
      git(base.path, ['clone', '-q', url('a'), p.join(root, 'a')]);
      git(base.path, ['clone', '-q', url('up'), p.join(root, 'a', 'up')]);
      final pin =
          '${git(p.join(root, 'a', 'up'), ['rev-parse', 'HEAD']).stdout}'
              .trim();
      git(p.join(root, 'a', 'up'), ['checkout', '-q', '--detach', pin]);
      Directory(p.join(root, 'state', '_ai')).createSync(recursive: true);
      Link(p.join(root, 'a', '_ai')).createSync('../state/_ai');
      write(p.join(root, 'buildkit_master.yaml'), '');
      write(p.join(root, '.tom', 'machine_id'), 'h1\n');
      write(p.join(root, '.tom', 'fleet.yaml'), '''
version: 1
driver: h1
hosts:
  - {id: h1, hostnames: ['zz-none'], root: /x}
''');
      Directory(
        p.join(root, '.tom', 'json-schema', 'repos'),
      ).createSync(recursive: true);
      File(
        p.join(
          skills!,
          '..',
          '..',
          '.tom',
          'json-schema',
          'repos',
          'repos.schema.json',
        ),
      ).copySync(
        p.join(root, '.tom', 'json-schema', 'repos', 'repos.schema.json'),
      );
      write(p.join(root, 'repos.yaml'), '''
version: 2
root: {url: ${url('root')}, branch: main, description: "the root"}
repos:
  - {path: a, url: ${url('a')}, kind: code, branch: main, description: "a"}
  - {path: a/up, url: ${url('up')}, kind: upstream, pin: $pin, description: "up"}
links:
  - {path: a/_ai, target: ../state/_ai}
''');
      // The root ignores what the test leaves around it.
      write(
        p.join(root, '.git', 'info', 'exclude'),
        '/.tom/\n/state/\n/buildkit_master.yaml\n/repos.yaml\n',
      );
    });

    Future<({int exit, String out, String err})> run(List<String> args) =>
        bk(root, ['-R', root, ':skill-repos', ...args]);

    void parity(({int exit, String out, String err}) dart, List<String> args) {
      if (!_python) return;
      final script = py('tom_repos.py', ['--root', root, ...args]);
      expect(dart.out, script.out, reason: 'tom_repos.py ${args.join(' ')}');
      expect(dart.exit, script.exit, reason: 'tom_repos.py ${args.join(' ')}');
    }

    test('BK-SKF-8: no generated block, --apply writes them, then clean; a '
        'second --apply changes nothing (test_tom_repos full mode) '
        '[2026-12-24]', () async {
      var r = await run(['--check']);
      expect(r.exit, 1);
      expect(
        r.out,
        contains('FINDING block      ./.gitignore: no generated block'),
      );
      parity(r, ['--check']);
      r = await run(['--apply']);
      expect(r.exit, 0);
      expect(r.out, contains('wrote  ./.gitignore (1 line(s))'));
      expect(r.out, contains('wrote  a/.gitignore (2 line(s))'));
      r = await run(['--check']);
      expect(r.out, endsWith('tom_repos: clean\n'), reason: r.out);
      expect(r.exit, 0);
      parity(r, ['--check']);
      r = await run(['--apply']);
      expect(r.out, contains(' 0 .gitignore file(s) changed'));
    }, skip: _skip);

    test('BK-SKF-16: without -R the skill checks the Tom root above the '
        'folder started in, not the nearest repos.yaml; --root names '
        'another (tom_repos.sh) [2026-12-24]', () async {
      write(p.join(root, '.tom', 'tom_root.yaml'), 'version: 1\n');
      final inner = p.join(root, 'a');
      write(p.join(inner, 'repos.yaml'), 'version: 2\nrepos: []\n');
      write(p.join(inner, '.git', 'info', 'exclude'), '/repos.yaml\n');
      final fromInner = await bk(inner, [':skill-repos', '--check']);
      final atRoot = await run(['--check']);
      expect(fromInner.out, atRoot.out);
      expect(fromInner.exit, atRoot.exit);
      parity(fromInner, ['--check']);
      final named = await bk(inner, [
        ':skill-repos',
        '--check',
        '--root',
        root,
      ]);
      expect(named.out, atRoot.out);
    }, skip: _skip);

    test('BK-SKF-9: url, branch, pin, link, a dangling link, unknown, '
        'descriptions, a stale block: each a finding of its kind, as '
        'tom_repos.py reports it (test_tom_repos) [2026-12-24]', () async {
      await run(['--apply']);
      final aRepo = p.join(root, 'a');
      git(aRepo, ['remote', 'set-url', 'origin', 'git@example:else.git']);
      git(aRepo, ['checkout', '-q', '-b', 'feature']);
      final up = p.join(root, 'a', 'up');
      git(up, ['checkout', '-q', 'main']);
      write(p.join(up, 'more.txt'), 'more\n');
      git(up, ['add', 'more.txt']);
      git(up, ['commit', '-q', '-m', 'past the pin']);
      final link = Link(p.join(root, 'a', '_ai'))..deleteSync();
      link.createSync('../elsewhere');
      git(root, ['init', '-q', p.join(root, 'a', 'stray')]);
      final gi = File(p.join(aRepo, '.gitignore'));
      gi.writeAsStringSync(gi.readAsStringSync().replaceFirst('/up/', '/upp/'));
      final r = await run(['--check']);
      expect(r.exit, 1);
      for (final want in [
        RegExp(r"FINDING url        a: origin is 'git@example:else.git'"),
        RegExp('FINDING branch     a: on feature, repos.yaml says main'),
        RegExp('FINDING pin        a/up: HEAD '),
        RegExp('FINDING link       a/_ai: points at ../elsewhere'),
        RegExp('FINDING unknown    a/stray: a repository that is no entry'),
        RegExp('FINDING block      a/.gitignore: generated block differs'),
      ]) {
        expect(r.out, contains(want), reason: want.pattern);
      }
      parity(r, ['--check']);
      // A dangling link, and the descriptions.
      link
        ..deleteSync()
        ..createSync('../state/_gone');
      final yaml = File(p.join(root, 'repos.yaml'));
      yaml.writeAsStringSync(
        yaml
            .readAsStringSync()
            .replaceFirst(', description: "the root"', '')
            .replaceFirst(', description: "up"', '')
            .replaceFirst('target: ../state/_ai', 'target: ../state/_gone'),
      );
      final d = await run(['--check']);
      expect(d.out, contains('FINDING link       a/_ai: does not resolve'));
      expect(d.out, contains('FINDING description root: no description'));
      expect(
        d.out,
        contains('FINDING description a/up: entry without description'),
      );
      parity(d, ['--check']);
    }, skip: _skip);

    test('BK-SKF-10: --split moves the rows below a workspace into its own '
        'file, a dry run first; as tom_repos.py does (test_tom_repos_split) '
        '[2026-12-24]', () async {
      write(p.join(root, 'repos.yaml'), '''
# the root
version: 1
root: {url: git@example:root.git, branch: main, description: "r"}
repos:
  # Workspaces (1)
  - {path: ws, url: git@example:ws.git, kind: workspace, branch: main, description: "the ws"}
  # Code (3)
  - {path: ws/one, url: git@example:one.git, kind: code, branch: main, description: "1"}
  - {path: ws/two, url: git@example:two.git, kind: code, branch: main, description: "2"}
  - {path: top, url: git@example:top.git, kind: code, branch: main, description: "t"}
links:
  - {path: ws/_ai, target: ../_ai}
''');
      git(root, ['init', '-q', p.join(root, 'ws')]);
      final dry = await run(['--split']);
      expect(dry.exit, 0);
      expect(dry.out, contains('=== ws/repos.yaml'));
      expect(dry.out, contains('  - {path: one, url: git@example:one.git'));
      expect(dry.out, contains('  # Code (2)'));
      expect(
        dry.out,
        contains('3 row(s) moved into 1 workspace file(s) (dry run'),
      );
      parity(dry, ['--split']);
      final applied = await run(['--split', '--apply']);
      expect(applied.exit, 0);
      expect(
        File(p.join(root, 'ws', 'repos.yaml')).readAsStringSync(),
        contains('workspace: {description: "the ws"}'),
      );
      expect(
        File(p.join(root, 'repos.yaml')).readAsStringSync(),
        contains('version: 2'),
      );
      expect(
        File(p.join(root, 'repos.yaml')).readAsStringSync(),
        isNot(contains('ws/one')),
      );
      final again = await run(['--split', '--apply']);
      expect(again.out, contains('nothing to split'));
    }, skip: _skip);
  });

  group('tom_workspaces', () {
    late String root;
    late String remote;

    /// fleet_fx_tom_workspaces_test.dart's tree: a root whose repos.yaml lists a
    /// workspace cloned here (with its own repos.yaml and one repository)
    /// and one that is not.
    setUp(() {
      final id = 'tw_${DateTime.now().microsecondsSinceEpoch}';
      root = p.join(base.path, id);
      remote = p.join(base.path, '${id}_remotes');
      String url(String name) => fx('${id}_remotes/$name.git');
      for (final name in ['root', 'ws1', 'inner', 'ws2']) {
        final bare = p.join(remote, '$name.git');
        git(base.path, ['init', '-q', '--bare', bare]);
        final work = p.join(remote, '${name}_work');
        git(base.path, ['clone', '-q', bare, work]);
        write(
          p.join(work, name == 'ws1' ? 'repos.yaml' : 'README.md'),
          name == 'ws1'
              ? 'version: 2\nworkspace: {description: "ws1"}\nrepos:\n'
                    '  - {path: inner, url: ${url('inner')}, kind: code, branch: main, description: "i"}\n'
              : '$name\n',
        );
        git(work, ['add', '-A']);
        git(work, ['commit', '-q', '-m', 'init']);
        git(work, ['push', '-q', 'origin', 'HEAD:main']);
      }
      git(base.path, ['clone', '-q', url('root'), root]);
      write(p.join(root, 'repos.yaml'), '''
version: 2
root: {url: ${url('root')}, branch: main, description: "r"}
repos:
  - {path: group/ws1, url: ${url('ws1')}, kind: workspace, branch: main, description: "1"}
  - {path: ws2, url: ${url('ws2')}, kind: workspace, branch: main, description: "2"}
''');
      write(p.join(root, 'buildkit_master.yaml'), '');
      // The skill needs its Tom root and a fleet naming this host
      // (tom_parse_flags / tom_require_fleet_setup), as the script does.
      write(p.join(root, '.tom', 'tom_root.yaml'), 'version: 1\n');
      write(p.join(root, '.tom', 'machine_id'), 'h1\n');
      write(
        p.join(root, '.tom', 'fleet.yaml'),
        'version: 1\ndriver: h1\nhosts:\n'
        '  - {id: h1, hostnames: [fixture-h1], root: $root}\n',
      );
      write(p.join(root, '.gitignore'), '/group/ws1/\n/.tom/\n');
      git(root, ['add', 'repos.yaml', 'buildkit_master.yaml', '.gitignore']);
      git(root, ['commit', '-q', '-m', 'repos']);
      git(base.path, ['clone', '-q', url('ws1'), p.join(root, 'group', 'ws1')]);
      git(base.path, [
        'clone',
        '-q',
        url('inner'),
        p.join(root, 'group', 'ws1', 'inner'),
      ]);
      write(
        p.join(root, 'group', 'ws1', '.git', 'info', 'exclude'),
        '/inner/\n',
      );
      Directory(
        p.join(root, '.tom', 'json-schema', 'repos'),
      ).createSync(recursive: true);
      File(
        p.join(
          skills!,
          '..',
          '..',
          '.tom',
          'json-schema',
          'repos',
          'repos.schema.json',
        ),
      ).copySync(
        p.join(root, '.tom', 'json-schema', 'repos', 'repos.schema.json'),
      );
    });

    Future<({int exit, String out, String err})> run(List<String> args) =>
        bk(root, ['-R', root, ':skill-workspaces', ...args]);

    test('BK-SKF-11: the list: present with its branch, sync and '
        'repositories, absent with how to add it; JSON; as the script '
        '[2026-12-24]', () async {
      final r = await run(['--list']);
      expect(r.exit, 0, reason: r.err);
      expect(
        r.out,
        contains(
          'group/ws1  present  branch main  clean  level  1/1 repositories present',
        ),
      );
      expect(
        r.out,
        contains('ws2  absent  (branch main; tom_workspaces --add ws2)'),
      );
      final j = await run(['--list', '--json']);
      final doc = jsonDecode(j.out) as Map<String, dynamic>;
      expect((doc['workspaces'] as List).length, 2);
      if (_python) {
        expect(r.out, py('tom_workspaces.py', ['--root', root, '--list']).out);
        expect(
          jsonDecode(j.out),
          jsonDecode(
            py('tom_workspaces.py', ['--root', root, '--list', '--json']).out,
          ),
        );
      }
    }, skip: _skip);

    test('BK-SKF-12: resolve by path or unique name; an unknown name names '
        'the known ones [2026-12-24]', () async {
      expect((await run(['--resolve', 'ws1'])).out.trim(), 'group/ws1');
      expect((await run(['--resolve', 'group/ws1/'])).out.trim(), 'group/ws1');
      final none = await run(['--resolve', 'nope']);
      expect(none.exit, 1);
      expect(none.err, contains('known: group/ws1, ws2'));
    }, skip: _skip);

    test('BK-SKF-13: register writes the row into the parent repos.yaml, the '
        'parent ignore block, and commits both there; a dry run writes '
        'nothing; a listed path is refused [2026-12-24]', () async {
      final url = 'git@example:ws3.git';
      final dry = await run([
        '-n',
        '--register',
        'group/ws1/ws3',
        '--url',
        url,
      ]);
      expect(dry.exit, 0, reason: dry.err);
      expect(dry.out, contains('would write into group/ws1/repos.yaml'));
      expect(
        File(p.join(root, 'group', 'ws1', 'repos.yaml')).readAsStringSync(),
        isNot(contains('ws3')),
      );
      final r = await run([
        '--register',
        'group/ws1/ws3',
        '--url',
        url,
        '--description',
        'three',
      ]);
      expect(r.exit, 0, reason: r.err);
      expect(
        r.out,
        contains('registered group/ws1/ws3 in group/ws1/repos.yaml'),
      );
      final text = File(
        p.join(root, 'group', 'ws1', 'repos.yaml'),
      ).readAsStringSync();
      expect(
        text,
        contains(
          '  - {path: ws3, url: $url, kind: workspace, branch: main, description: "three"}',
        ),
      );
      expect(
        File(p.join(root, 'group', 'ws1', '.gitignore')).readAsStringSync(),
        contains('/ws3/'),
      );
      expect(
        '${git(p.join(root, 'group', 'ws1'), ['log', '-1', '--format=%s']).stdout}'
            .trim(),
        'repos.yaml: register the workspace ws3 (tom_workspaces --register)',
      );
      final twice = await run(['--register', 'group/ws1/ws3', '--url', url]);
      expect(twice.exit, 1);
      expect(twice.err, contains('is listed already'));
      final inAbsent = await run(['--register', 'ws2/x', '--url', url]);
      expect(inAbsent.exit, 1);
      expect(inAbsent.err, contains('which is not on this host'));
    }, skip: _skip);

    test(
      'BK-SKF-14: remove refuses work that is not pushed and deletes '
      'nothing; clean and pushed, the name confirms it [2026-12-24]',
      () async {
        final inner = p.join(root, 'group', 'ws1', 'inner');
        write(p.join(inner, 'work.txt'), 'x\n');
        final refused = await run(['--remove', 'ws1', '--yes-delete', 'ws1']);
        expect(refused.exit, 1);
        expect(refused.err, contains('REFUSED - nothing was deleted'));
        expect(refused.err, contains('group/ws1/inner: 1 untracked file(s)'));
        File(p.join(inner, 'work.txt')).deleteSync();
        final wrong = await run(['--remove', 'ws1', '--yes-delete', 'other']);
        expect(wrong.exit, 1);
        expect(Directory(p.join(root, 'group', 'ws1')).existsSync(), isTrue);
        final dry = await run(['-n', '--remove', 'ws1']);
        expect(dry.out, contains('dry run - every check passed'));
        final done = await run(['--remove', 'ws1', '--yes-delete', 'ws1']);
        expect(done.exit, 0, reason: done.err);
        expect(Directory(p.join(root, 'group', 'ws1')).existsSync(), isFalse);
        final absent = await run(['--remove', 'ws2']);
        expect(
          absent.out,
          contains('ws2 is not on this host - nothing to remove'),
        );
      },
      skip: _skip,
    );
  });

  group('the command line', () {
    test('BK-SKF-15: several :skill-* commands on one line run in order; the '
        'help lists them under Fleet skills [2026-12-24]', () async {
      final r = await bk(h1, [
        '-R',
        h1,
        ':skill-repos',
        '--query',
        'root-branch',
        ':skill-setup-workspace',
        '--query',
        'driver',
      ]);
      expect(r.exit, 0, reason: r.err);
      expect(r.out, 'main\nhost1\n');
      final help = HelpGenerator.generateToolHelp(buildkitTool);
      final fleet = help.indexOf('**Fleet skills**');
      expect(fleet, greaterThan(0));
      for (final c in [
        'skill-reconcile-code',
        'skill-status',
        'skill-dirty-scan',
        'skill-build-binaries',
        'skill-push-binaries',
        'skill-repos',
        'skill-workspaces',
        'skill-setup-workspace',
      ]) {
        expect(help.indexOf(':$c'), greaterThan(fleet), reason: c);
      }
    }, skip: _skip);
  });
}
