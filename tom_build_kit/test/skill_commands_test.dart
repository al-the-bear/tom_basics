/// `buildkit :skill-status`, `:skill-dirty-scan`, `:skill-reconcile-code`
/// against the fleet skills they take over (buildkit_ws_commands.md § 1.6).
///
/// Each test builds the skills' own fixture fleet
/// (`.claude/skills/_lib/fixtures/make_fixture_repos.sh`, two hosts sharing
/// bare remotes) in a temporary folder, never the live workspace. The
/// fixture's repos.yaml names its remotes by path; the schema wants `git@` or
/// `https://` URLs, so the test rewrites them to `git@fixture:<name>.git` and
/// maps that prefix onto the remotes with an `insteadOf` rule of its own git
/// configuration. Then:
///
/// - status and dirty scan: the command's rows are checked against the
///   rows this test expects on the fixture, and the fixture tests'
///   expectations on the JSON. While the skills still carry their shell
///   implementation (`_lib/status_probe.sh`, the shell scan
///   `_tom_dw_scan_tree_shell` of `_lib/dirty_scan_lib.sh`), the rows are also
///   compared with what it prints, run with `TOM_SKILL_SHELL=1` so the skill
///   takes its shell path and not the buildkit it would find;
/// - reconcile: the cases of `fleet_fx_reconcile_code_test.dart`, with its expectations.
///
/// Without the skills (a tom_build_kit cloned on its own) the tests are
/// skipped; without their shell implementations only the comparison with
/// them is.
///
/// Test IDs: BK-SKS-1..4, BK-SKD-1..5, BK-SKR-1..24.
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
import 'package:tom_build_kit/src/v2/skill/skill_dirty_scan.dart';
import 'package:tom_build_kit/src/v2/skill/skill_messages.dart';
import 'package:tom_build_kit/src/v2/skill/skill_reconcile_code.dart';
import 'package:tom_build_kit/src/v2/skill/skill_status.dart';
import 'helpers/fixture_paths.dart';

/// `.claude/skills` above this package, or null.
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

late Directory base;
late String remotes;
late String h1;
late String h2;
late String upPin;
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

String out(String dir, List<String> args) => '${git(dir, args).stdout}'.trim();
String head(String dir) => out(dir, ['rev-parse', 'HEAD']);
String originHead(String name, String branch) => out(base.path, [
  '--git-dir',
  p.join(remotes, '$name.git'),
  'rev-parse',
  'refs/heads/$branch',
]);

void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync('$text\n');

void commitFile(String repo, String file, String text, String msg) {
  write(p.join(repo, file), text);
  git(repo, ['add', '--', file]);
  git(repo, ['commit', '-q', '-m', msg]);
}

void pushFrom(String repo, String branch) =>
    git(repo, ['push', '-q', 'origin', 'HEAD:refs/heads/$branch']);

/// Builds the fixture fleet with its URLs rewritten.
void buildFleet() {
  base = Directory(
    Directory.systemTemp.createTempSync('bk_skill_').resolveSymbolicLinksSync(),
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
[merge "generated-newer-wins"]
\tdriver = true
[merge "pubspec-lock-last-changed"]
\tdriver = true
''');
  env = {
    'GIT_CONFIG_GLOBAL': config.path,
    'GIT_CONFIG_NOSYSTEM': '1',
    'TOM_FIXTURE_HERMETIC_GITCONFIG': config.path,
    // The origins as `git@fx<id>:<name>.git`, mapped onto the remotes by the
    // script with their native path (also on Windows, where Git Bash names
    // the temporary folder `/tmp`, which git.exe cannot read).
    'TOM_FIXTURE_GIT_URLS': '1',
  };
  final built = Process.runSync(fixtureBash, [
    fixturePath(p.join(skills!, '_lib', 'fixtures', 'make_fixture_repos.sh')),
    fixturePath(dest),
    '--hosts',
    '2',
  ], environment: env);
  if (built.exitCode != 0) throw StateError('fixture: ${built.stderr}');
  // The tests' own name for the remotes, added after the script: its
  // `git config url.<remotes>/.insteadOf` would replace a value set before.
  config.writeAsStringSync(
    '[url "${fixturePath(remotes)}/"]\n\tinsteadOf = git@fixture:\n',
    mode: FileMode.append,
  );
  h1 = p.join(dest, 'hosts', 'host1');
  h2 = p.join(dest, 'hosts', 'host2');
  final yaml = File(p.join(h1, 'repos.yaml'));
  yaml.writeAsStringSync(
    yaml.readAsStringSync().replaceAllMapped(
      RegExp(r'"?git@fx[0-9]+:([a-z0-9]+)\.git"?'),
      (m) => 'git@fixture:${m[1]}.git',
    ),
  );
  upPin = RegExp(
    r'path: up/up, .*pin: ([0-9a-f]{40})',
  ).firstMatch(yaml.readAsStringSync())![1]!;
  git(h1, ['commit', '-q', '-am', 'fixture urls']);
  pushFrom(h1, 'main');
  git(h2, ['pull', '-q', 'origin', 'main']);
}

Future<({int exit, String text, Map<String, dynamic>? json})> bk(
  String host,
  String command,
  List<String> args, {
  bool json = true,
}) async {
  final buffer = StringBuffer();
  final previous = Directory.current;
  Directory.current = host;
  try {
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        ...createBuildkitExecutors(),
        'skill-status': SkillStatusExecutor(out: buffer, gitEnvironment: env),
        'skill-dirty-scan': SkillDirtyScanExecutor(
          out: buffer,
          gitEnvironment: env,
        ),
        'skill-reconcile-code': SkillReconcileExecutor(
          out: buffer,
          gitEnvironment: env,
        ),
      },
      output: StringBuffer(),
    ).run(['-R', host, ':$command', if (json) '--json', ...args]);
    final text = '$buffer';
    Map<String, dynamic>? doc;
    if (json) {
      final start = text.indexOf('{');
      doc = start < 0
          ? null
          : jsonDecode(text.substring(start)) as Map<String, dynamic>;
    }
    return (exit: result.exitCode, text: text, json: doc);
  } finally {
    Directory.current = previous;
  }
}

List<Map<String, dynamic>> messages(Map<String, dynamic>? json, String code) =>
    [
      for (final m in (json!['messages'] as List).cast<Map<String, dynamic>>())
        if (m['code'] == code) m,
    ];

bool hasMessage(Map<String, dynamic>? json, String code, [String? repo]) =>
    messages(
      json,
      code,
    ).any((m) => repo == null || m['repository']?['path'] == repo);

Map<String, List<String>> doneOf(Map<String, dynamic>? json) {
  final o = <String, List<String>>{};
  for (final d in (json!['done'] as List).cast<Map>()) {
    o.putIfAbsent(d['repository'] as String, () => []).addAll([
      for (final a in d['actions'] as List) '$a',
    ]);
  }
  return o;
}

/// Whether the skills still carry the shell status probe.
bool get hasShellProbe =>
    File(p.join(skills!, '_lib', 'status_probe.sh')).existsSync();

/// Whether the skills still carry the shell dirty scan.
bool get hasShellScan {
  final lib = File(p.join(skills!, '_lib', 'dirty_scan_lib.sh'));
  return lib.existsSync() &&
      lib.readAsStringSync().contains('_tom_dw_scan_tree_shell()');
}

/// The skill's rows of a script run in [host], on its shell path
/// (`TOM_SKILL_SHELL=1`: not the buildkit the skill would find).
String skillRun(String host, List<String> command, {String? stdin}) {
  final r = Process.runSync(
    fixtureBash,
    [for (final c in command) fixturePath(c)],
    workingDirectory: host,
    environment: {...env, 'TOM_WS_ROOT': host, 'TOM_SKILL_SHELL': '1'},
  );
  return '${r.stdout}'.trim();
}

/// What `tom_fleet_status` sends to a host on its shell path: status_probe.sh
/// on stdin with the host's entries.
Future<String> skillProbe(String host) async {
  final entries = Process.runSync('python3', [
    p.join(skills!, '_lib', 'repos.py'),
    p.join(host, 'repos.yaml'),
    '--host',
    'host1',
  ], environment: env);
  final lines = [
    '.|root|main|-',
    for (final l in '${entries.stdout}'.trim().split('\n'))
      if (l.isNotEmpty)
        [
          for (final i in [1, 2, 3, 4]) l.split('\t')[i],
        ].join('|'),
  ];
  String q(String s) => "'${s.replaceAll("'", r"'\''")}'";
  final proc = await Process.start(
    fixtureBash,
    ['-s'],
    environment: {...env, 'TOM_SKILL_SHELL': '1'},
  );
  proc.stdin.write('TFS_ROOT=${q(fixturePath(host))}\nTFS_ENTRIES=${q(lines.join('\n'))}\n');
  proc.stdin.write(
    File(p.join(skills!, '_lib', 'status_probe.sh')).readAsStringSync(),
  );
  await proc.stdin.close();
  final o = await proc.stdout.transform(utf8.decoder).join();
  await proc.exitCode;
  return o.trim();
}

/// Status rows with what moves between two runs masked: a repository's last
/// sync time (`S`) and an old tree's size (`K`).
String maskStatus(String rows) => [
  for (final l in rows.trim().split('\n'))
    () {
      final f = l.split('\t');
      if (f[0] == 'REPO' && f[10] != '-') f[10] = 'S';
      if (f[0] == 'OLDTREE') f[2] = 'K';
      return f.join('\t');
    }(),
].join('\n');

/// The short SHA [repo] (relative to [host]) has checked out.
String shortHead(String host, String repo) =>
    out(p.join(host, repo), ['rev-parse', '--short=7', 'HEAD']);

/// A status row as `:skill-status --rows` writes it, the sync time masked.
String statusRow(
  String host,
  String repo,
  String kind,
  String state, {
  String behind = '0',
  String lagAt = '-',
  String ahead = '0',
  String aheadAt = '-',
  String dirty = '0',
}) => [
  'REPO',
  repo,
  kind,
  state,
  shortHead(host, repo),
  behind,
  lagAt,
  ahead,
  aheadAt,
  dirty,
  'S',
].join('\t');

/// Scan rows with the ages (seconds since a change: they move between two
/// runs) replaced by `A` where a file exists.
String maskAges(String rows) => [
  for (final l in rows.split('\n'))
    if (l.startsWith('DIRTY\t') || l.startsWith('GROUP\t'))
      () {
        final f = l.split('\t');
        if (f[5] != '-1') f[5] = 'A';
        return f.join('\t');
      }()
    else
      l,
].join('\n');

void main() {
  setUp(() {
    if (skills != null) buildFleet();
  });
  tearDown(() {
    if (skills != null) base.deleteSync(recursive: true);
  });

  group('skill-status', skip: _skip, () {
    test('BK-SKS-1: the rows equal status_probe.sh on a tree with a stale, a '
        'behind, an ahead, an off-pin, a missing clone, run branches and an '
        'old tree [2026-11-25]', () async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      void pushBackdated(String name, String branch, int secs, String f) {
        final w = p.join(base.path, 'push_$name');
        if (!Directory(w).existsSync()) {
          git(base.path, [
            'clone',
            '-q',
            '--branch',
            branch,
            p.join(remotes, '$name.git'),
            w,
          ]);
        }
        write(p.join(w, f), f);
        git(w, ['add', f]);
        final when = '@${now - secs} +0000';
        Process.runSync(
          'git',
          ['commit', '-q', '-m', f],
          workingDirectory: w,
          environment: {
            ...env,
            'GIT_AUTHOR_DATE': when,
            'GIT_COMMITTER_DATE': when,
          },
        );
        git(w, ['push', '-q', 'origin', branch]);
      }

      pushBackdated('lib', 'main', 60 * 86400, 'sixty_days_ago.txt');
      pushBackdated('app', 'main', 600, 'ten_minutes_ago.txt');
      File(
        p.join(h1, 'libs/lib/README.md'),
      ).writeAsStringSync('edit\n', mode: FileMode.append);
      File(
        p.join(h1, 'code/app/inner/README.md'),
      ).writeAsStringSync('wip\n', mode: FileMode.append);
      write(p.join(h1, 'forks/fork/local.txt'), 'local');
      git(p.join(h1, 'forks/fork'), ['add', 'local.txt']);
      git(p.join(h1, 'forks/fork'), ['commit', '-q', '-m', 'never pushed']);
      git(p.join(h1, 'up/up'), [
        'commit',
        '-q',
        '--allow-empty',
        '-m',
        'off the pin',
      ]);
      Directory(p.join(h1, 'bin/tom_binaries')).deleteSync(recursive: true);
      git(p.join(h1, 'code/app'), [
        'worktree',
        'add',
        '-q',
        p.join(h1, '.worktrees/run1/code/app'),
        '-b',
        'run1',
      ]);
      commitFile(
        p.join(h1, '.worktrees/run1/code/app'),
        'run.txt',
        'run',
        'run work',
      );
      git(p.join(h1, 'code/app/inner'), [
        'worktree',
        'add',
        '-q',
        p.join(h1, '.worktrees/run2/code/app/inner'),
        '-b',
        'run2',
      ]);
      write(p.join('${h1}_old', 'sub', 'file'), 'old');

      final rows = await bk(h1, 'skill-status', ['--rows'], json: false);
      expect(rows.exit, 0);
      final forkAt = out(p.join(h1, 'forks/fork'), [
        'log',
        '-1',
        '--format=%ct',
      ]);
      expect(
        maskStatus(rows.text),
        [
          statusRow(h1, '.', 'root', 'ok'),
          statusRow(h1, 'code/app/inner', 'code', 'ok', dirty: '1'),
          [
            'REPO',
            'bin/tom_binaries',
            'binaries',
            'missing',
          ].followedBy(List.filled(7, '-')).join('\t'),
          statusRow(
            h1,
            'code/app',
            'code',
            'ok',
            behind: '1',
            lagAt: '${now - 600}',
          ),
          // git worktree list names the worktree with forward slashes.
          'RUNBRANCH\tcode/app\trun1\t1\t'
              '${fixturePath(p.join(h1, '.worktrees/run1/code/app'))}',
          statusRow(
            h1,
            'forks/fork',
            'fork',
            'ok',
            ahead: '1',
            aheadAt: forkAt,
          ),
          statusRow(
            h1,
            'libs/lib',
            'code',
            'ok',
            behind: '1',
            lagAt: '${now - 60 * 86400}',
            dirty: '1',
          ),
          statusRow(h1, 'state/_ai', 'ai', 'ok'),
          statusRow(h1, 'up/up', 'upstream', 'offpin'),
          'OLDTREE\t${h1}_old\tK',
          'PROBED\t8',
        ].join('\n'),
      );
      if (hasShellProbe) {
        expect(
          rows.text.trim(),
          await skillProbe(h1),
          reason: 'the same rows as status_probe.sh',
        );
      }

      final r = await bk(h1, 'skill-status', []);
      expect(r.exit, 0, reason: r.text);
      final repos = {
        for (final x in (r.json!['status']['repositories'] as List).cast<Map>())
          x['path']: x,
      };
      expect(repos.keys.first, '.', reason: 'the root first');
      expect(repos['libs/lib']!['behind'], 1);
      expect(repos['libs/lib']!['lagAt'], now - 60 * 86400);
      expect(repos['libs/lib']!['dirty'], 1);
      expect(repos['code/app']!['behind'], 1);
      expect(repos['forks/fork']!['ahead'], 1);
      expect(repos['code/app/inner']!['behind'], 0);
      expect(repos['code/app/inner']!['dirty'], 1);
      expect(repos['up/up']!['state'], 'offpin');
      expect(repos['bin/tom_binaries']!['state'], 'missing');
      expect(repos['.']!['kind'], 'root');
      expect(repos['code/app']!['syncAt'], isA<int>());
      expect(r.json!['status']['probed'], 8);
      final runs = (r.json!['status']['runBranches'] as List).cast<Map>();
      expect(
        runs.single['branch'],
        'run1',
        reason: 'run2 has nothing of its own',
      );
      expect(runs.single['commits'], 1);
      expect(
        (r.json!['status']['oldTrees'] as List).single['sizeKiB'],
        isA<int>(),
      );
      expect(hasMessage(r.json, 'skill-off-pin', 'up/up'), isTrue);
      expect(hasMessage(r.json, 'skill-missing', 'bin/tom_binaries'), isTrue);
      expect(hasMessage(r.json, 'skill-run-branch', 'code/app'), isTrue);
      expect(hasMessage(r.json, 'skill-old-tree'), isTrue);
    });

    test('BK-SKS-2: a branch origin does not have is nobranch, as the probe '
        'says [2026-11-25]', () async {
      final yaml = File(p.join(h1, 'repos.yaml'));
      yaml.writeAsStringSync(
        yaml.readAsStringSync().replaceFirst(
          'path: libs/lib, url: git@fixture:lib.git, kind: code, branch: main',
          'path: libs/lib, url: git@fixture:lib.git, kind: code, branch: nosuch',
        ),
      );
      final rows = await bk(h1, 'skill-status', ['--rows'], json: false);
      expect(
        maskStatus(
          rows.text,
        ).split('\n').firstWhere((l) => l.startsWith('REPO\tlibs/lib\t')),
        [
          'REPO',
          'libs/lib',
          'code',
          'nobranch',
          shortHead(h1, 'libs/lib'),
          '-',
          '-',
          '-',
          '-',
          '0',
          'S',
        ].join('\t'),
      );
      if (hasShellProbe) {
        expect(rows.text.trim(), await skillProbe(h1));
      }
      final r = await bk(h1, 'skill-status', []);
      expect(hasMessage(r.json, 'skill-no-branch', 'libs/lib'), isTrue);
    });

    test('BK-SKS-3: -n fetches nothing [2026-11-25]', () async {
      commitFile(p.join(h2, 'libs/lib'), 'r.txt', 'r', 'host2');
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      final r = await bk(h1, 'skill-status', ['-n']);
      final lib = (r.json!['status']['repositories'] as List)
          .cast<Map>()
          .firstWhere((x) => x['path'] == 'libs/lib');
      expect(lib['behind'], 0, reason: 'origin/main not fetched');
      final f = await bk(h1, 'skill-status', []);
      expect(
        (f.json!['status']['repositories'] as List).cast<Map>().firstWhere(
          (x) => x['path'] == 'libs/lib',
        )['behind'],
        1,
      );
    });
  });

  group('skill-status, any bytes', skip: _skip, () {
    test(
      'BK-SKS-4: a commit message that is not UTF-8 (in the log and the '
      'reflog) still gives every repository its status row [2026-12-11]',
      () async {
        // `\r o \xb5`, as tom_dirty_work --apply once wrote: git's reflog keeps
        // the lone 0xB5, and a strict UTF-8 decode of git's output threw and
        // ended the run (exit 255) with no status at all.
        final lib = p.join(h1, 'libs/lib');
        File(p.join(lib, 'bytes.txt')).writeAsStringSync('bytes');
        git(lib, ['add', 'bytes.txt']);
        final message = File(p.join(base.path, 'message.bin'))
          ..writeAsBytesSync([0x0d, 0x6f, 0xb5, 0x0a]);
        git(lib, ['commit', '-q', '-F', message.path]);
        final r = await bk(h1, 'skill-status', ['-n']);
        expect(r.exit, 0, reason: 'skill-status must report, not crash');
        final row = (r.json!['status']['repositories'] as List)
            .cast<Map>()
            .firstWhere((x) => x['path'] == 'libs/lib');
        expect(row['ahead'], greaterThanOrEqualTo(1));
      },
    );
  });

  group('skill-dirty-scan', skip: _skip, () {
    void dirty() {
      File(p.join(h1, 'libs/lib/README.md')).writeAsStringSync('changed\n');
      write(p.join(h1, 'libs/lib/added.txt'), 'new');
      write(
        p.join(h1, 'code/app/lib/app.versioner.dart'),
        'const buildNumber = 9;',
      );
      write(p.join(h1, 'code/app/.env'), 'SECRET=1');
      File(
        p.join(h1, 'code/app/inner/README.md'),
      ).writeAsStringSync('inner edit\n');
      File(p.join(h1, 'up/up/README.md')).writeAsStringSync('upstream edit\n');
      write(p.join(h1, 'note.md'), 'root note');
      write(p.join(h1, 'state/_ai/x.md'), 'ai');
      write(p.join(h1, 'bin/tom_binaries/x.txt'), 'bin');
      git(p.join(h1, 'code/app'), [
        'worktree',
        'add',
        '-q',
        p.join(h1, '.worktrees/run1/code/app'),
        '-b',
        'run1',
      ]);
      File(
        p.join(h1, '.worktrees/run1/code/app/lib/app.versioner.dart'),
      ).writeAsStringSync('x\n');
      write(p.join(h1, '.worktrees/run1/code/app/run.txt'), 'r');
      Directory(p.join(h1, 'stray/repo')).createSync(recursive: true);
      git(p.join(h1, 'stray/repo'), ['init', '-q']);
      write(p.join(h1, 'stray/repo/f.txt'), 'f');
    }

    test('BK-SKD-1: the rows equal tom_dirty_work --scan: groups, '
        'fingerprints, run worktrees, unknown, SCANNED [2026-11-25]', () async {
      dirty();
      final rows = await bk(h1, 'skill-dirty-scan', ['--rows'], json: false);
      expect(rows.exit, 0);
      expect(
        maskAges(rows.text.trim()),
        [
          'DIRTY\thost1\tcode/app/inner\tmodified\t M\tA\tREADME.md',
          'GROUP\thost1\tcode/app/inner\tmodified\t1\tA\t46de882252cb',
          'DIRTY\thost1\tcode/app\tsecret\t??\tA\t.env',
          'GROUP\thost1\tcode/app\tsecret\t1\tA\t7fe9a51158c6',
          'DIRTY\thost1\tcode/app\tgenerated\t M\tA\tlib/app.versioner.dart',
          'GROUP\thost1\tcode/app\tgenerated\t1\tA\t53a6c6f8301f',
          'DIRTY\thost1\t.worktrees/run1/code/app\tgenerated\t M\tA\t'
              'lib/app.versioner.dart',
          'GROUP\thost1\t.worktrees/run1/code/app\tgenerated\t1\tA\t'
              '53a6c6f8301f',
          'DIRTY\thost1\t.worktrees/run1/code/app\tnew\t??\tA\trun.txt',
          'GROUP\thost1\t.worktrees/run1/code/app\tnew\t1\tA\te4e1d639fdd0',
          'DIRTY\thost1\tlibs/lib\tmodified\t M\tA\tREADME.md',
          'GROUP\thost1\tlibs/lib\tmodified\t1\tA\t46de882252cb',
          'DIRTY\thost1\tlibs/lib\tnew\t??\tA\tadded.txt',
          'GROUP\thost1\tlibs/lib\tnew\t1\tA\tbd24831b84f0',
          'DIRTY\thost1\tup/up\tmodified\t M\tA\tREADME.md',
          'GROUP\thost1\tup/up\tmodified\t1\tA\t46de882252cb',
          'DIRTY\thost1\thost1\tnew\t??\tA\tnote.md',
          'GROUP\thost1\thost1\tnew\t1\tA\te8b9023a595f',
          'UNKNOWN\thost1\tstray/repo',
          'SCANNED\t7',
        ].join('\n'),
        reason: 'groups, fingerprints, run worktree, unknown',
      );
      if (hasShellScan) {
        final skill = skillRun(h1, [
          p.join(skills!, 'tom_dirty_work', 'tom_dirty_work.sh'),
          '--scan',
        ]);
        expect(
          maskAges(rows.text.trim()),
          maskAges(skill),
          reason: 'the same rows as the shell scan (ages aside)',
        );
      }

      final r = await bk(h1, 'skill-dirty-scan', []);
      expect(r.exit, 0, reason: r.text);
      final scan = r.json!['scan'] as Map;
      expect(
        scan['scanned'],
        7,
        reason: '5 clones of code/fork/upstream + the run tree + the root',
      );
      Map<String, List<String>> files(String repo) => {
        for (final g
            in ((scan['repositories'] as List).cast<Map>().firstWhere(
                      (x) => x['path'] == repo,
                    )['groups']
                    as List)
                .cast<Map>())
          g['group'] as String: [
            for (final f in (g['files'] as List).cast<Map>())
              f['path'] as String,
          ],
      };
      expect(files('libs/lib'), {
        'modified': ['README.md'],
        'new': ['added.txt'],
      });
      expect(files('code/app'), {
        'secret': ['.env'],
        'generated': ['lib/app.versioner.dart'],
      });
      expect(files('code/app/inner'), {
        'modified': ['README.md'],
      });
      expect(files('up/up'), {
        'modified': ['README.md'],
      });
      expect(files('host1'), {
        'new': ['note.md'],
      }, reason: "the root's own file, none of its clones");
      expect(files('.worktrees/run1/code/app'), {
        'generated': ['lib/app.versioner.dart'],
        'new': ['run.txt'],
      });
      final paths = [
        for (final x in (scan['repositories'] as List).cast<Map>()) x['path'],
      ];
      expect(paths, isNot(contains('state/_ai')));
      expect(paths, isNot(contains('bin/tom_binaries')));
      expect(scan['unknown'], ['stray/repo']);
      expect(hasMessage(r.json, 'skill-uncommitted', 'libs/lib'), isTrue);
      expect(hasMessage(r.json, 'skill-unknown-seen'), isTrue);
    });

    test('BK-SKD-2: a fingerprint moves only with its own group '
        '[2026-11-25]', () async {
      dirty();
      String fp(Map<String, dynamic>? j, String group) =>
          (((j!['scan']['repositories'] as List).cast<Map>().firstWhere(
                        (x) => x['path'] == 'libs/lib',
                      )['groups']
                      as List)
                  .cast<Map>()
                  .firstWhere((g) => g['group'] == group))['fingerprint']
              as String;
      final a = (await bk(h1, 'skill-dirty-scan', [])).json;
      write(p.join(h1, 'libs/lib/added2.txt'), 'more');
      final b = (await bk(h1, 'skill-dirty-scan', [])).json;
      expect(fp(a, 'modified'), fp(b, 'modified'));
      expect(fp(a, 'new'), isNot(fp(b, 'new')));
    });

    test('BK-SKD-3: --baseline records what tom_dirty_work --baseline '
        'records [2026-11-25]', () async {
      dirty();
      final r = await bk(h1, 'skill-dirty-scan', [
        '--baseline',
        'ztmp/bk.tsv',
      ], json: false);
      expect(r.exit, 0, reason: r.text);
      Set<String> lines(String f) => File(
        p.join(h1, 'ztmp', f),
      ).readAsLinesSync().where((l) => l.isNotEmpty).toSet();
      expect(lines('bk.tsv'), {
        for (final (repo, file) in [
          ('code/app/inner', 'README.md'),
          ('code/app', 'lib/app.versioner.dart'),
          ('code/app', '.env'),
          ('.worktrees/run1/code/app', 'lib/app.versioner.dart'),
          ('.worktrees/run1/code/app', 'run.txt'),
          ('libs/lib', 'README.md'),
          ('libs/lib', 'added.txt'),
          ('up/up', 'README.md'),
          ('', 'note.md'),
        ])
          '${repo.isEmpty ? h1 : p.normalize(p.join(h1, repo))}\t$file',
      });
      if (hasShellScan) {
        skillRun(h1, [
          p.join(skills!, 'tom_dirty_work', 'tom_dirty_work.sh'),
          '--baseline',
          p.join(h1, 'ztmp', 'skill.tsv'),
        ]);
        expect(lines('bk.tsv'), lines('skill.tsv'));
      }
    });
  });

  group('skill-reconcile-code', skip: _skip, () {
    Future<({int exit, String text, Map<String, dynamic>? json})> recon(
      String host, [
      List<String> args = const [],
    ]) => bk(host, 'skill-reconcile-code', args);

    test('BK-SKR-1: converge: a local and a remote commit end up on origin '
        'and on both hosts [2026-11-25]', () async {
      commitFile(
        p.join(h2, 'libs/lib'),
        'remote.txt',
        'from host2',
        'host2 change',
      );
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      commitFile(
        p.join(h1, 'libs/lib'),
        'local.txt',
        'from host1',
        'host1 change',
      );
      var r = await recon(h1);
      expect(r.exit, 0, reason: r.text);
      final log = out(base.path, [
        '--git-dir',
        p.join(remotes, 'lib.git'),
        'log',
        '--format=%s',
        'main',
      ]);
      expect(log, allOf(contains('host1 change'), contains('host2 change')));
      expect(head(p.join(h1, 'libs/lib')), originHead('lib', 'main'));
      final done = doneOf(r.json);
      expect(
        done.keys,
        contains('libs/lib'),
        reason: 'the changed repository is named',
      );
      expect(
        done.keys,
        isNot(contains('code/app')),
        reason: 'the level ones are not',
      );
      expect(done['libs/lib'], [
        'took in 1 commit(s) from origin/main',
        'pushed 2 commit(s)',
      ]);
      r = await recon(h2);
      expect(r.exit, 0, reason: r.text);
      expect(head(p.join(h2, 'libs/lib')), originHead('lib', 'main'));
    });

    test('BK-SKR-2: ask: a lone run with uncommitted work exits 3 and '
        'changes nothing [2026-11-25]', () async {
      commitFile(
        p.join(h2, 'libs/lib'),
        'README.md',
        'remote readme',
        'host2 readme',
      );
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      final before = head(p.join(h1, 'libs/lib'));
      File(p.join(h1, 'libs/lib/README.md')).writeAsStringSync('local edit\n');
      final r = await recon(h1);
      expect(r.exit, 3, reason: r.text);
      final m = messages(r.json, 'skill-decision').single;
      expect(m['evidence']['libs/lib'], [startsWith('modified: 1 (')]);
      expect(
        (m['options'] as List).single['commandLine'],
        'buildkit :skill-reconcile-code --dirty=hold',
      );
      expect(head(p.join(h1, 'libs/lib')), before);
      expect(
        File(p.join(h1, 'libs/lib/README.md')).readAsStringSync(),
        'local edit\n',
      );
    });

    test('BK-SKR-3: hold: the repository the merge would overwrite is held, '
        'the others reconciled; exit 0 [2026-11-25]', () async {
      commitFile(
        p.join(h2, 'libs/lib'),
        'README.md',
        'remote readme',
        'host2 readme',
      );
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      commitFile(p.join(h2, 'code/app'), 'other.txt', 'x', 'host2 app');
      pushFrom(p.join(h2, 'code/app'), 'main');
      final before = head(p.join(h1, 'libs/lib'));
      File(p.join(h1, 'libs/lib/README.md')).writeAsStringSync('local edit\n');
      final r = await recon(h1, ['--dirty=hold']);
      expect(r.exit, 0, reason: r.text);
      expect(head(p.join(h1, 'libs/lib')), before);
      expect(
        messages(r.json, 'skill-held')
            .where((m) => m['repository']['path'] == 'libs/lib')
            .map((m) => m['finding']),
        contains(
          contains('the incoming 1 commit(s) would overwrite - not merged'),
        ),
      );
      expect(
        File(p.join(h1, 'libs/lib/README.md')).readAsStringSync(),
        'local edit\n',
      );
      expect(
        out(base.path, [
          '--git-dir',
          p.join(remotes, 'lib.git'),
          'log',
          '--format=%B',
          'main',
        ]),
        isNot(contains('local edit')),
      );
      expect(head(p.join(h1, 'code/app')), originHead('app', 'main'));
    });

    test('BK-SKR-4: staged: a file another session staged is not swept into '
        'a commit [2026-11-25]', () async {
      commitFile(
        p.join(h1, 'libs/lib'),
        'mine.txt',
        'mine',
        'host1 own commit',
      );
      write(p.join(h1, 'libs/lib/theirs.txt'), 'other session');
      git(p.join(h1, 'libs/lib'), ['add', 'theirs.txt']);
      final r = await recon(h1, ['--dirty=hold']);
      expect(r.exit, 0, reason: r.text);
      expect(head(p.join(h1, 'libs/lib')), originHead('lib', 'main'));
      expect(
        out(p.join(h1, 'libs/lib'), ['diff', '--cached', '--name-only']),
        'theirs.txt',
      );
      expect(
        Process.runSync('git', [
          '--git-dir',
          p.join(remotes, 'lib.git'),
          'cat-file',
          '-e',
          'main:theirs.txt',
        ], environment: env).exitCode,
        isNot(0),
      );
    });

    test('BK-SKR-5: own_since: a file written after the baseline is '
        'committed and pushed, one from before is not [2026-11-25]', () async {
      write(p.join(h1, 'libs/lib/before.txt'), 'before');
      final b = await bk(h1, 'skill-dirty-scan', [
        '--baseline',
        'ztmp/base.tsv',
      ], json: false);
      expect(b.exit, 0, reason: b.text);
      write(p.join(h1, 'libs/lib/built.txt'), 'built');
      final r = await recon(h1, ['--dirty=hold', '--own-since=ztmp/base.tsv']);
      expect(r.exit, 0, reason: r.text);
      bool onOrigin(String f) =>
          Process.runSync('git', [
            '--git-dir',
            p.join(remotes, 'lib.git'),
            'cat-file',
            '-e',
            'main:$f',
          ], environment: env).exitCode ==
          0;
      expect(onOrigin('built.txt'), isTrue);
      expect(onOrigin('before.txt'), isFalse);
      expect(
        out(p.join(h1, 'libs/lib'), ['status', '--porcelain', 'before.txt']),
        '?? before.txt',
      );
      expect(
        doneOf(r.json)['libs/lib'],
        contains(
          'committed 1 path(s) this run wrote (since the --own-since baseline)',
        ),
      );
    });

    test('BK-SKR-6: fork: fast-forwarded when behind; diverged is reported '
        '(exit 1) and not merged [2026-11-25]', () async {
      final fork1 = p.join(h1, 'forks/fork'), fork2 = p.join(h2, 'forks/fork');
      commitFile(fork2, 'patch2.txt', 'p2', 'host2 patch');
      pushFrom(fork2, forkBranch);
      var r = await recon(h1);
      expect(r.exit, 0, reason: r.text);
      expect(head(fork1), originHead('fork', forkBranch));
      commitFile(fork2, 'patch3.txt', 'p3', 'host2 patch 3');
      pushFrom(fork2, forkBranch);
      commitFile(fork1, 'local.txt', 'l', 'host1 diverging patch');
      final before = head(fork1);
      r = await recon(h1);
      expect(r.exit, 1, reason: r.text);
      expect(
        messages(r.json, 'skill-failed').single['finding'],
        startsWith('fork has diverged'),
      );
      expect(
        messages(r.json, 'skill-failed').single['repository']['path'],
        'forks/fork',
      );
      expect(head(fork1), before);
      expect(out(fork1, ['rev-list', '--merges', 'HEAD']), isEmpty);
    });

    test(
      'BK-SKR-7: an upstream off its pin is put back [2026-11-25]',
      () async {
        commitFile(p.join(h1, 'up/up'), 'x.txt', 'x', 'off-pin');
        final r = await recon(h1);
        expect(r.exit, 0, reason: r.text);
        expect(head(p.join(h1, 'up/up')), upPin);
        expect(doneOf(r.json)['up/up'], [
          'moved to its pin ${upPin.substring(0, 12)}',
        ]);
      },
    );

    test(
      'BK-SKR-8: a missing entry is cloned and reported [2026-11-25]',
      () async {
        Directory(p.join(h1, 'libs/lib')).deleteSync(recursive: true);
        final r = await recon(h1);
        expect(r.exit, 0, reason: r.text);
        expect(Directory(p.join(h1, 'libs/lib/.git')).existsSync(), isTrue);
        expect(doneOf(r.json)['libs/lib'], ['cloned (it was missing)']);
      },
    );

    test('BK-SKR-9: an unknown repository stops the run (exit 1) before '
        'anything is touched [2026-11-25]', () async {
      commitFile(p.join(h2, 'libs/lib'), 'remote.txt', 'r', 'host2 change');
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      final before = head(p.join(h1, 'libs/lib'));
      git(h1, ['init', '-q', p.join(h1, 'libs/stray')]);
      final r = await recon(h1);
      expect(r.exit, 1, reason: r.text);
      expect(messages(r.json, 'skill-unknown').single['evidence']['paths'], [
        'libs/stray',
      ]);
      expect(head(p.join(h1, 'libs/lib')), before);
    });

    test(
      'BK-SKR-10: -n takes nothing in and pushes nothing [2026-11-25]',
      () async {
        commitFile(p.join(h2, 'libs/lib'), 'remote.txt', 'r', 'host2 change');
        pushFrom(p.join(h2, 'libs/lib'), 'main');
        git(p.join(h1, 'libs/lib'), ['fetch', '-q']);
        commitFile(p.join(h1, 'code/app'), 'local.txt', 'l', 'host1 change');
        final lib = head(p.join(h1, 'libs/lib')),
            app = originHead('app', 'main');
        final r = await recon(h1, ['-n']);
        expect(r.exit, 0, reason: r.text);
        expect(head(p.join(h1, 'libs/lib')), lib);
        expect(originHead('app', 'main'), app);
        expect(doneOf(r.json)['libs/lib'], ['would take in 1 commit(s)']);
        expect(doneOf(r.json)['code/app'], ['would push 1 commit(s)']);
      },
    );

    test('BK-SKR-11: quiet: a level host changes nothing, exit 0 '
        '[2026-11-25]', () async {
      var r = await recon(h1);
      expect(r.exit, 0, reason: r.text);
      r = await recon(h1);
      expect(r.exit, 0);
      expect(r.json!['done'], isEmpty);
      expect(
        r.json!['reconcile']['repositories'],
        6,
        reason: '5 code/fork/upstream entries + the root',
      );
    });

    test('BK-SKR-12: unregistered merge drivers stop the run (exit 1) '
        '[2026-11-25]', () async {
      final config = File(env['GIT_CONFIG_GLOBAL']!);
      config.writeAsStringSync(
        config.readAsStringSync().replaceAll(
          '[merge "pubspec-lock-last-changed"]\n\tdriver = true\n',
          '',
        ),
      );
      final r = await recon(h1, ['--dirty=hold']);
      expect(r.exit, 1, reason: r.text);
      expect(messages(r.json, 'skill-driver').single['evidence']['drivers'], [
        'pubspec-lock-last-changed',
      ]);
    });

    test('BK-SKR-13: a conflicting merge is aborted and fails (exit 1); a '
        'usage error is exit 2 [2026-11-25]', () async {
      commitFile(p.join(h2, 'libs/lib'), 'README.md', 'theirs', 'host2 readme');
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      commitFile(p.join(h1, 'libs/lib'), 'README.md', 'ours', 'host1 readme');
      var r = await recon(h1);
      expect(r.exit, 1, reason: r.text);
      expect(
        messages(r.json, 'skill-failed').single['finding'],
        contains('conflicts (README.md) - aborted'),
      );
      expect(
        File(p.join(h1, 'libs/lib/.git/MERGE_HEAD')).existsSync(),
        isFalse,
      );
      r = await recon(h1, ['--dirty=maybe']);
      expect(r.exit, 2);
      r = await recon(h1, ['--own-since=ztmp/none.tsv']);
      expect(r.exit, 2);
    });

    test('BK-SKR-14: the help pages list every option and the exit codes; '
        'every message and skill-json are topics [2026-11-25]', () {
      for (final (cmd, opts) in [
        (skillreconcileCommand, skillreconcileOptions),
        (skillstatusCommand, skillstatusOptions),
        (skilldirtyscanCommand, skilldirtyscanOptions),
      ]) {
        final help = HelpGenerator.generateCommandHelp(cmd, tool: buildkitTool);
        for (final o in opts) {
          expect(
            help,
            contains('--${o.name}'),
            reason: '${cmd.name} --${o.name}',
          );
        }
        expect(help, contains('**Exit Codes**'));
      }
      final topics = buildkitTool.helpTopics.map((t) => t.name).toList();
      for (final d in skillAllMessages.definitions) {
        expect(topics.where((t) => t == d.code), hasLength(1), reason: d.code);
      }
      expect(topics, contains('skill-json'));
      expect(
        HelpGenerator.generateCommandHelp(
          skillreconcileCommand,
          tool: buildkitTool,
        ),
        contains('3'),
      );
    });
  });

  group(
    'the rules for pull and reconcile (repo_skills.md § 2.4)',
    skip: _skip,
    () {
      Future<({int exit, String text, Map<String, dynamic>? json})> recon(
        String host, [
        List<String> args = const [],
      ]) => bk(host, 'skill-reconcile-code', args);

      const stamp = 'lib/src/version.versioner.dart';

      /// A version stamp committed on host2, pushed, and pulled on host1.
      void trackedStamp() {
        commitFile(p.join(h2, 'libs/lib'), stamp, 'v1', 'stamp v1');
        pushFrom(p.join(h2, 'libs/lib'), 'main');
        git(p.join(h1, 'libs/lib'), ['pull', '-q', 'origin', 'main']);
      }

      String read(String host, String rel) =>
          File(p.join(host, rel)).readAsStringSync();

      test(
        'BK-SKR-15: --targets: the recorded commit is merged, not the newest '
        'origin/<branch>; a repository without a target, or with one not on '
        'origin, merges origin and is named; a push past the target is held '
        '[2026-12-26]',
        () async {
          final lib2 = p.join(h2, 'libs/lib');
          commitFile(lib2, 'a.txt', 'a', 'host2 A');
          pushFrom(lib2, 'main');
          final a = head(lib2);
          commitFile(lib2, 'b.txt', 'b', 'host2 B (after the target)');
          pushFrom(lib2, 'main');
          commitFile(p.join(h2, 'code/app'), 'c.txt', 'c', 'host2 C');
          pushFrom(p.join(h2, 'code/app'), 'main');
          commitFile(p.join(h1, 'libs/lib'), 'l.txt', 'l', 'host1 L');
          final targets = p.join(base.path, 'targets.tsv');
          write(
            targets,
            '# recorded on the driver\nlibs/lib\t$a\n'
            'forks/fork\t${'d' * 40}',
          );
          final r = await recon(h1, ['--targets', targets]);
          expect(r.exit, 0, reason: r.text);
          final lib1 = p.join(h1, 'libs/lib');
          expect(
            Process.runSync(
              'git',
              ['merge-base', '--is-ancestor', a, 'HEAD'],
              workingDirectory: lib1,
              environment: env,
            ).exitCode,
            0,
            reason: 'the target is merged',
          );
          expect(File(p.join(lib1, 'a.txt')).existsSync(), isTrue);
          expect(
            File(p.join(lib1, 'b.txt')).existsSync(),
            isFalse,
            reason: 'the commit after the target is not part of the round',
          );
          expect(
            messages(r.json, 'skill-held').map((m) => m['finding']),
            contains(contains('has commits after the target')),
          );
          expect(head(p.join(h1, 'code/app')), originHead('app', 'main'));
          final untargeted = {
            for (final u
                in (r.json!['reconcile']['untargeted'] as List).cast<Map>())
              u['repository']: u['why'],
          };
          expect(untargeted['code/app'], contains('not in the targets file'));
          expect(untargeted['forks/fork'], contains('is not on origin/'));
          expect(untargeted.containsKey('libs/lib'), isFalse);
          expect(hasMessage(r.json, 'skill-untargeted', 'code/app'), isTrue);
          // A targets file that is not one: refused.
          write(targets, 'libs/lib $a');
          final bad = await recon(h1, ['--targets', targets]);
          expect(bad.exit, 2, reason: bad.text);
        },
      );

      test('BK-SKR-16: --role peer puts a modified build artefact back to the '
          'committed file before merging; real changes stay; the driver leaves '
          'it; TOM_FR_ROLE=peer is the same [2026-12-26]', () async {
        trackedStamp();
        write(p.join(h1, 'libs/lib', stamp), 'v-built-here');
        File(p.join(h1, 'libs/lib/README.md')).writeAsStringSync('real edit\n');
        var r = await recon(h1, ['--dirty=hold']);
        expect(r.exit, 0, reason: r.text);
        expect(
          read(h1, 'libs/lib/$stamp'),
          'v-built-here\n',
          reason: 'the driver puts nothing back',
        );
        expect(r.json!['reconcile']['role'], 'driver');
        r = await recon(h1, ['--role', 'peer', '--dirty=hold']);
        expect(r.exit, 0, reason: r.text);
        expect(read(h1, 'libs/lib/$stamp'), 'v1\n');
        expect(read(h1, 'libs/lib/README.md'), 'real edit\n');
        expect(r.json!['reconcile']['role'], 'peer');
        expect(r.json!['reconcile']['restored'], [
          {
            'repository': 'libs/lib',
            'files': [stamp],
          },
        ]);
        expect(
          doneOf(r.json)['libs/lib'],
          contains(startsWith('put back 1 build artefact(s)')),
        );
        // A lone run on a peer is not stopped by a build artefact: it is put
        // back, nobody is asked.
        File(p.join(h1, 'libs/lib/README.md')).writeAsStringSync('# lib\n');
        git(p.join(h1, 'libs/lib'), ['checkout', '--', 'README.md']);
        write(p.join(h1, 'libs/lib', stamp), 'v-again');
        env['TOM_FR_ROLE'] = 'peer';
        try {
          r = await recon(h1);
        } finally {
          env.remove('TOM_FR_ROLE');
        }
        expect(r.exit, 0, reason: r.text);
        expect(read(h1, 'libs/lib/$stamp'), 'v1\n');
        final moon = await recon(h1, ['--role', 'moon']);
        expect(moon.exit, 2, reason: moon.text);
      });

      test(
        'BK-SKR-17: --role peer drops local commits on no remote that change '
        'only build artefacts (a backup ref keeps them); a mixed commit is '
        'merged and pushed [2026-12-26]',
        () async {
          final lib1 = p.join(h1, 'libs/lib');
          commitFile(
            lib1,
            'lib/x.b.dart',
            'bridges',
            'binaries build: what it wrote',
          );
          final dropped = head(lib1);
          commitFile(p.join(h2, 'libs/lib'), 'r.txt', 'r', 'host2 real');
          pushFrom(p.join(h2, 'libs/lib'), 'main');
          var r = await recon(h1, ['--role', 'peer']);
          expect(r.exit, 0, reason: r.text);
          expect(head(lib1), originHead('lib', 'main'));
          final d = (r.json!['reconcile']['dropped'] as List).single as Map;
          expect(d['repository'], 'libs/lib');
          expect(d['commits'], [dropped]);
          expect(d['backup'], startsWith('refs/tom/dropped/main/'));
          expect(out(lib1, ['rev-parse', d['backup'] as String]), dropped);
          expect(
            out(base.path, [
              '--git-dir',
              p.join(remotes, 'lib.git'),
              'log',
              '--format=%s',
              'main',
            ]),
            isNot(contains('binaries build')),
          );
          write(p.join(lib1, 'lib/x.b.dart'), 'bridges 2');
          write(p.join(lib1, 'mixed.txt'), 'real');
          git(lib1, ['add', 'lib/x.b.dart', 'mixed.txt']);
          git(lib1, ['commit', '-q', '-m', 'mixed']);
          r = await recon(h1, ['--role', 'peer']);
          expect(r.exit, 0, reason: r.text);
          expect(r.json!['reconcile']['dropped'], isEmpty);
          expect(head(lib1), originHead('lib', 'main'));
          expect(
            out(base.path, [
              '--git-dir',
              p.join(remotes, 'lib.git'),
              'log',
              '--format=%s',
              'main',
            ]),
            contains('mixed'),
          );
        },
      );

      test('BK-SKR-18: --role peer: in a merge the target\'s side wins for a '
          'build artefact both sides changed; the real change is kept and '
          'pushed [2026-12-26]', () async {
        trackedStamp();
        commitFile(p.join(h2, 'libs/lib'), stamp, 'v2-target', 'stamp v2');
        pushFrom(p.join(h2, 'libs/lib'), 'main');
        final lib1 = p.join(h1, 'libs/lib');
        write(p.join(lib1, stamp), 'v-peer');
        write(p.join(lib1, 'peer.txt'), 'peer');
        git(lib1, ['add', stamp, 'peer.txt']);
        git(lib1, ['commit', '-q', '-m', 'peer work']);
        final r = await recon(h1, ['--role', 'peer']);
        expect(r.exit, 0, reason: r.text);
        expect(read(h1, 'libs/lib/$stamp'), 'v2-target\n');
        expect(File(p.join(lib1, 'peer.txt')).existsSync(), isTrue);
        expect(head(lib1), originHead('lib', 'main'));
        expect(
          doneOf(r.json)['libs/lib'],
          contains(
            contains(
              "the target's side kept for 1 build artefact(s): "
              '$stamp',
            ),
          ),
        );
        expect(out(lib1, ['status', '--porcelain']), isEmpty);
      });

      test('BK-SKR-20: --role peer without local commits fast-forwards to its '
          'target, and to origin without one: HEAD is exactly that commit, no '
          'merge commit [2026-12-26]', () async {
        final lib2 = p.join(h2, 'libs/lib');
        commitFile(lib2, 'a.txt', 'a', 'host2 A');
        pushFrom(lib2, 'main');
        final a = head(lib2);
        commitFile(lib2, 'b.txt', 'b', 'host2 B (after the target)');
        pushFrom(lib2, 'main');
        final targets = p.join(base.path, 'targets.tsv');
        write(targets, 'libs/lib\t$a');
        var r = await recon(h1, ['--role', 'peer', '--targets', targets]);
        expect(r.exit, 0, reason: r.text);
        expect(head(p.join(h1, 'libs/lib')), a, reason: 'exactly the target');
        commitFile(p.join(h2, 'code/app'), 'c.txt', 'c', 'host2 C');
        pushFrom(p.join(h2, 'code/app'), 'main');
        r = await recon(h1, ['--role', 'peer']);
        expect(r.exit, 0, reason: r.text);
        expect(head(p.join(h1, 'code/app')), originHead('app', 'main'));
        expect(head(p.join(h1, 'libs/lib')), originHead('lib', 'main'));
      });

      test('BK-SKR-19: a conflict of real changes is aborted, nothing changed, '
          'and reported per file with ours, theirs and base, on the driver and '
          'on a peer [2026-12-26]', () async {
        commitFile(
          p.join(h2, 'libs/lib'),
          'README.md',
          'theirs',
          'host2 readme',
        );
        pushFrom(p.join(h2, 'libs/lib'), 'main');
        final lib1 = p.join(h1, 'libs/lib');
        commitFile(lib1, 'README.md', 'ours', 'host1 readme');
        final ours = head(lib1);
        final theirs = originHead('lib', 'main');
        git(lib1, ['fetch', '-q']);
        final mergeBase = out(lib1, ['merge-base', 'HEAD', 'origin/main']);
        for (final role in ['driver', 'peer']) {
          final r = await recon(h1, ['--role', role]);
          expect(r.exit, 1, reason: r.text);
          expect(r.json!['reconcile']['conflicts'], [
            {
              'repository': 'libs/lib',
              'file': 'README.md',
              'ours': ours,
              'theirs': theirs,
              'base': mergeBase,
            },
          ], reason: role);
          final m = messages(r.json, 'skill-failed').single;
          expect(m['evidence']['conflicts'], [
            'README.md  ours ${ours.substring(0, 12)}  theirs '
                '${theirs.substring(0, 12)}  base ${mergeBase.substring(0, 12)}',
          ]);
          expect(head(lib1), ours);
          expect(File(p.join(lib1, '.git/MERGE_HEAD')).existsSync(), isFalse);
          expect(out(lib1, ['status', '--porcelain']), isEmpty);
        }
      });

      test('BK-SKD-4: the scan lists local commits with real changes on no '
          'remote, the untracked files as "new"; on a peer a modified build '
          'artefact is no group but an ARTEFACT row [2026-12-26]', () async {
        trackedStamp();
        final lib1 = p.join(h1, 'libs/lib');
        commitFile(lib1, 'real.txt', 'r', 'host1 real work');
        final realSha = head(lib1);
        commitFile(lib1, 'lib/y.b.dart', 'g', 'host1 bridges only');
        write(p.join(lib1, stamp), 'v-built-here');
        File(p.join(lib1, 'README.md')).writeAsStringSync('real edit\n');
        write(p.join(lib1, 'untracked.txt'), 'u');
        var s = await bk(h1, 'skill-dirty-scan', []);
        expect(s.exit, 0, reason: s.text);
        Map<String, dynamic> repo(Map<String, dynamic>? json) =>
            ((json!['scan']['repositories'] as List)
                    .cast<Map<String, dynamic>>())
                .singleWhere((r) => r['path'] == 'libs/lib');
        var lib = repo(s.json);
        expect(s.json!['scan']['role'], 'driver');
        expect(lib['artefacts'], isEmpty);
        expect(lib['unpushed'], [
          {
            'sha': realSha,
            'subject': 'host1 real work',
            'files': ['real.txt'],
          },
        ], reason: 'the bridges-only commit is no real change');
        final groups = {
          for (final g in (lib['groups'] as List).cast<Map>())
            g['group']: [for (final f in g['files'] as List) f['path']],
        };
        expect(groups['generated'], [stamp]);
        expect(groups['modified'], ['README.md']);
        expect(groups['new'], ['untracked.txt']);
        expect(hasMessage(s.json, 'skill-unpushed', 'libs/lib'), isTrue);
        s = await bk(h1, 'skill-dirty-scan', ['--role', 'peer']);
        lib = repo(s.json);
        expect(lib['artefacts'], [
          {'xy': ' M', 'path': stamp},
        ]);
        expect([
          for (final g in (lib['groups'] as List).cast<Map>()) g['group'],
        ], isNot(contains('generated')));
        final rows = await bk(h1, 'skill-dirty-scan', [
          '--role',
          'peer',
          '--rows',
        ], json: false);
        final lines = rows.text.trim().split('\n');
        expect(lines, contains('ARTEFACT\thost1\tlibs/lib\t M\t$stamp'));
        expect(
          lines,
          contains('UNPUSHED\thost1\tlibs/lib\t$realSha\thost1 real work'),
        );
        expect(
          lines.where((l) => l.startsWith('DIRTY\t') && l.endsWith(stamp)),
          isEmpty,
        );
        final driverRows = await bk(h1, 'skill-dirty-scan', [
          '--rows',
        ], json: false);
        expect(driverRows.text, isNot(contains('ARTEFACT\t')));
        expect(driverRows.text, isNot(contains('UNPUSHED\t')));
      });
    },
  );

  // The cases of the shell fixtures (.claude/skills/_lib/fixtures) whose
  // verdict the :skill-* command itself decides and no test above checked
  // (al_the_bear 05a_wst1): fleet_fx_reconcile_code_test.dart `generated`,
  // fleet_fx_local_push_patch_branch_test.dart `reconcile`,
  // fleet_fx_symmetric_code_convergence_test.dart (the per-host reconcile),
  // fleet_fx_reconcile_git_config_test.dart `hostile`, fleet_fx_dirty_work_test.dart `unknown`.
  group('the fleet fixtures\' buildkit cases', skip: _skip, () {
    Future<({int exit, String text, Map<String, dynamic>? json})> recon(
      String host, [
      List<String> args = const [],
    ]) => bk(host, 'skill-reconcile-code', args);

    String log(String remote, String branch) => out(base.path, [
      '--git-dir',
      p.join(remotes, '$remote.git'),
      'log',
      '--format=%s',
      branch,
    ]);

    test('BK-SKR-21: generated newer wins: both hosts changed '
        'app.versioner.dart, the higher build number wins with the real '
        'generated-newer-wins driver and the merge is pushed [2026-12-29]', () async {
      final buildkit = buildkitBinary();
      if (buildkit == null) {
        markTestSkipped(
          'needs a buildkit binary for the generated-newer-wins driver '
          '(TOM_BUILDKIT or buildkit on PATH)',
        );
        return;
      }
      final attributes = p.join(
        skills!,
        '_lib',
        'merge_drivers',
        'tom_generated.gitattributes',
      );
      final config = File(env['GIT_CONFIG_GLOBAL']!);
      config.writeAsStringSync(
        '${config.readAsStringSync().replaceAll('[merge "generated-newer-wins"]\n\tdriver = true\n', '')}'
        '[merge "generated-newer-wins"]\n'
        '\tname = Generated build-artifact newer-build-wins merge\n'
        '\tdriver = "${fixturePath(buildkit)}" :merge-driver generated-newer-wins '
        '%O %A %B %L %P\n'
        '[core]\n'
        '\tattributesFile = ${fixturePath(attributes)}\n',
      );
      const file = 'lib/app.versioner.dart';
      commitFile(
        p.join(h2, 'code/app'),
        file,
        'const buildNumber = 5;',
        'host2 build 5',
      );
      pushFrom(p.join(h2, 'code/app'), 'main');
      commitFile(
        p.join(h1, 'code/app'),
        file,
        'const buildNumber = 3;',
        'host1 build 3',
      );
      final r = await recon(h1);
      expect(r.exit, 0, reason: r.text);
      expect(hasMessage(r.json, 'skill-failed'), isFalse, reason: r.text);
      expect(
        File(p.join(h1, 'code/app', file)).readAsStringSync(),
        contains('buildNumber = 5'),
      );
      expect(head(p.join(h1, 'code/app')), originHead('app', 'main'));
    });

    test('BK-SKR-22: a fork is reconciled on its patch branch: a level fork '
        'pushes nothing, an ahead one is pushed to origin/tom/1.0-patches; '
        'neither creates a main branch [2026-12-29]', () async {
      final fork1 = p.join(h1, 'forks/fork');
      bool hasMain() =>
          Process.runSync('git', [
            '--git-dir',
            p.join(remotes, 'fork.git'),
            'rev-parse',
            '--verify',
            '-q',
            'refs/heads/main',
          ], environment: env).exitCode ==
          0;
      final level = originHead('fork', forkBranch);
      var r = await recon(h1, ['--dirty=hold']);
      expect(r.exit, 0, reason: r.text);
      expect(originHead('fork', forkBranch), level);
      expect(hasMessage(r.json, 'skill-failed'), isFalse, reason: r.text);
      expect(hasMain(), isFalse);
      commitFile(fork1, 'patch.txt', 'p', 'host1 patch');
      r = await recon(h1, ['--dirty=hold']);
      expect(r.exit, 0, reason: r.text);
      expect(originHead('fork', forkBranch), head(fork1));
      expect(doneOf(r.json)['forks/fork'], contains('pushed 1 commit(s)'));
      expect(hasMain(), isFalse);
    });

    test('BK-SKR-23: the root and a clone inside another clone\'s folder '
        '(code/app/inner) take in and push like any entry; both hosts end '
        'level with origin [2026-12-29]', () async {
      commitFile(h2, 'notes_host2.txt', 'from host2', 'host2 root change');
      pushFrom(h2, 'main');
      final inner1 = p.join(h1, 'code/app/inner');
      commitFile(inner1, 'inner1.txt', 'from host1', 'host1 inner change');
      var r = await recon(h1);
      expect(r.exit, 0, reason: r.text);
      expect(head(h1), originHead('root', 'main'));
      expect(head(inner1), originHead('inner', 'main'));
      expect(log('root', 'main'), contains('host2 root change'));
      expect(log('inner', 'main'), contains('host1 inner change'));
      r = await recon(h2);
      expect(r.exit, 0, reason: r.text);
      expect(head(h2), originHead('root', 'main'));
      expect(head(p.join(h2, 'code/app/inner')), originHead('inner', 'main'));
    });

    test('BK-SKR-24: the user\'s merge.ff=only, pull.ff=only and '
        'pull.rebase=true change nothing: a diverged entry is merged (not '
        'rebased) and pushed [2026-12-29]', () async {
      final config = File(env['GIT_CONFIG_GLOBAL']!);
      config.writeAsStringSync(
        '${config.readAsStringSync()}'
        '[merge]\n\tff = only\n[pull]\n\tff = only\n\trebase = true\n',
      );
      commitFile(p.join(h2, 'libs/lib'), 'remote.txt', 'r', 'host2 change');
      pushFrom(p.join(h2, 'libs/lib'), 'main');
      final lib1 = p.join(h1, 'libs/lib');
      commitFile(lib1, 'local.txt', 'l', 'host1 change');
      final local = head(lib1);
      final r = await recon(h1);
      expect(r.exit, 0, reason: r.text);
      expect(
        log('lib', 'main'),
        allOf(contains('host1 change'), contains('host2 change')),
      );
      expect(head(lib1), originHead('lib', 'main'));
      expect(
        out(lib1, ['rev-list', '--merges', '-n', '1', 'HEAD']),
        isNotEmpty,
        reason: 'merged, not rebased',
      );
      expect(
        out(lib1, ['merge-base', '--is-ancestor', local, 'HEAD']),
        isEmpty,
        reason: 'the local commit is kept as it was',
      );
    });

    test(
      'BK-SKD-5: a clone under unmanaged: is no unknown repository and its '
      'files are in no group; a stray clone is UNKNOWN [2026-12-29]',
      () async {
        for (final rel in ['tools/scratch', 'stray/repo']) {
          final dir = p.join(h1, rel);
          Directory(dir).createSync(recursive: true);
          git(dir, ['init', '-q']);
          write(p.join(dir, 'file.txt'), 'x');
        }
        final r = await bk(h1, 'skill-dirty-scan', ['--rows'], json: false);
        expect(r.exit, 0, reason: r.text);
        final lines = r.text.trim().split('\n');
        expect(lines, contains('UNKNOWN\thost1\tstray/repo'));
        expect(
          lines.where((l) => l.contains('tools/scratch')),
          isEmpty,
          reason: 'listed under unmanaged:',
        );
        expect(
          lines.where((l) => l.startsWith('DIRTY\t') && l.contains('file.txt')),
          isEmpty,
        );
      },
    );
  });
}

/// The buildkit binary the real merge drivers call: `TOM_BUILDKIT`, else
/// `buildkit` on PATH; null when there is none.
String? buildkitBinary() {
  final given = Platform.environment['TOM_BUILDKIT'];
  if (given != null && given.isNotEmpty && File(given).existsSync()) {
    return given;
  }
  final r = Process.runSync(Platform.isWindows ? 'where' : 'which', [
    'buildkit',
  ]);
  if (r.exitCode != 0) return null;
  final first = '${r.stdout}'.trim().split(RegExp(r'\r?\n')).first.trim();
  return first.isEmpty ? null : first;
}
