/// The fixtures of the `:skill-stash-triage` tests (build_tom 04_wst2): the
/// repositories with real stashes of `_lib/fixtures/test_stash_triage.sh`,
/// built in a temporary folder with their own git configuration, the fixture
/// fleet of `make_fixture_repos.sh`, and runners for the command (in process)
/// and for the skill script (for the parity cases).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/skill/stash/stash_triage_executor.dart';

/// The fleet skills' folder (`.claude/skills`) above this package, or null.
final String? stashSkills = () {
  var dir = Directory.current.absolute.path;
  while (true) {
    final candidate = p.join(dir, '.claude', 'skills');
    if (File(
      p.join(candidate, 'tom_stash_triage', 'tom_stash_triage.sh'),
    ).existsSync()) {
      return candidate;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}();

/// Whether the skill script can run here (python3 with PyYAML, which its
/// library's fleet setup and repos.py read with).
final bool stashScriptRuns = () {
  if (stashSkills == null) return false;
  try {
    return Process.runSync('python3', ['-c', 'import yaml']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

/// A sandbox: a temporary folder with its own git configuration, the root
/// of the `--repo` cases (`.tom/machine_id` host1 and a fleet setup).
class StashSandbox {
  StashSandbox() {
    base = Directory.systemTemp
        .createTempSync('bk_stt_')
        .resolveSymbolicLinksSync();
    final config = File(p.join(base, 'gitconfig'))
      ..writeAsStringSync('''
[user]
\tname = fixture
\temail = fixture@local
[init]
\tdefaultBranch = main
[protocol "file"]
\tallow = always
''');
    env = {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': config.path,
      'GIT_CONFIG_NOSYSTEM': '1',
      'TOM_FIXTURE_HERMETIC_GITCONFIG': config.path,
      'TST_DART': Platform.resolvedExecutable,
      // One date for every commit and stash: two sandboxes built alike hold
      // the same shas, so the command's report and the script's compare.
      'GIT_AUTHOR_DATE': '2026-12-24T10:00:00+0100',
      'GIT_COMMITTER_DATE': '2026-12-24T10:00:00+0100',
    }..remove('TOM_REPOS_HOST');
    root = p.join(base, 'sandbox');
    writeFleet(root, 'host1');
  }

  late final String base;
  late final String root;
  late final Map<String, String> env;

  /// Removes everything.
  void delete() => Directory(base).deleteSync(recursive: true);

  /// Writes `.tom/machine_id` and `.tom/fleet.yaml` naming [host] under
  /// [dir] (`fixture_fleet_yaml`).
  static void writeFleet(String dir, String host) {
    write(p.join(dir, '.tom', 'machine_id'), '$host\n');
    write(p.join(dir, '.tom', 'fleet.yaml'), '''
# A fixture fleet (fixture_setup.sh).
version: 1
driver: $host
hosts:
  - id: $host
    hostnames: ["fixture-$host"]
    root: "$dir"
    shell: bash
    ai: true
''');
  }

  /// `git <args>` in [dir]; throws when it fails.
  ProcessResult git(String dir, List<String> args) {
    final r = Process.runSync(
      'git',
      args,
      workingDirectory: dir,
      environment: env,
    );
    if (r.exitCode != 0) {
      throw StateError('git $args in $dir: ${r.stderr}');
    }
    return r;
  }

  /// A new repository at [dir] with [files] committed as `base`.
  String repo(String dir, Map<String, String> files) {
    Directory(dir).createSync(recursive: true);
    git(dir, ['init', '-q']);
    files.forEach((name, text) => write(p.join(dir, name), text));
    git(dir, ['add', '.']);
    git(dir, ['commit', '-q', '-m', 'base']);
    return dir;
  }

  /// Writes [text] to [file] and stashes [paths] with [message] (`-u` with
  /// [untracked]).
  void stash(
    String dir,
    String message, {
    Map<String, String> files = const {},
    List<String> paths = const [],
    bool untracked = false,
  }) {
    files.forEach((name, text) => write(p.join(dir, name), text));
    git(dir, [
      'stash',
      'push',
      '-q',
      if (untracked) '-u',
      '-m',
      message,
      if (paths.isNotEmpty) ...['--', ...paths],
    ]);
  }

  /// Writes [files] and commits them all with [message].
  void commit(String dir, String message, Map<String, String> files) {
    files.forEach((name, text) => write(p.join(dir, name), text));
    git(dir, ['add', '-A']);
    git(dir, ['commit', '-q', '-m', message]);
  }

  /// The sha of the stash whose subject holds [message], or null.
  String? shaOf(String dir, String message) {
    final list = '${git(dir, ['stash', 'list', '--format=%H %gs']).stdout}';
    for (final line in list.split('\n')) {
      if (line.contains(message)) return line.split(' ').first;
    }
    return null;
  }

  /// The subjects of [dir]'s stashes.
  List<String> subjects(String dir) => [
    for (final l
        in '${git(dir, ['stash', 'list', '--format=%gs']).stdout}'.split('\n'))
      if (l.isNotEmpty) l,
  ];

  /// The repository of cases 1-4 of the fixture test: `already-upstream`,
  /// `applies-cleanly`, `conflicts` and `untracked-only`, newest last.
  String caseRepo() {
    final dir = repo(p.join(root, 'repo'), {
      'tracked.txt': 'base\n',
      'other.txt': 'other\n',
    });
    stash(
      dir,
      'already-upstream',
      files: {'tracked.txt': 'base\nlanded\n'},
      paths: ['tracked.txt'],
    );
    commit(dir, 'landed by another route', {'tracked.txt': 'base\nlanded\n'});
    stash(
      dir,
      'applies-cleanly',
      files: {'other.txt': 'other\nunique local work\n'},
      paths: ['other.txt'],
    );
    commit(dir, 'third', {'third.txt': 'third\n'});
    stash(
      dir,
      'conflicts',
      files: {'third.txt': 'third\nstashed variant\n'},
      paths: ['third.txt'],
    );
    commit(dir, 'divergent change', {
      'third.txt': 'third\nTOTALLY DIFFERENT\n',
    });
    stash(
      dir,
      'untracked-only',
      files: {'untracked_only.txt': 'brand new\n'},
      untracked: true,
    );
    return dir;
  }

  /// The repository of case 5: `drop-me` (already landed), then `keep-me`.
  String dropRepo() {
    final dir = repo(p.join(root, 'repo2'), {'a.txt': 'a\n', 'b.txt': 'b\n'});
    stash(dir, 'drop-me', files: {'a.txt': 'a\nlanded\n'}, paths: ['a.txt']);
    commit(dir, 'landed by another route', {'a.txt': 'a\nlanded\n'});
    stash(dir, 'keep-me', files: {'b.txt': 'b\nunique\n'}, paths: ['b.txt']);
    return dir;
  }

  /// The repository of the content axis: `trail`, `generated`,
  /// `whitespace`, `substantive`, `dartformat`, `formattoken`.
  String contentRepo() {
    final dir = repo(p.join(root, 'repo4'), {
      'quests/demo/live-trail.md': 'a\n',
      'quests/demo/history/history.json': 'b\n',
      'lib/thing.versioner.dart': 'v1\n',
      'pubspec.lock': 'x\n',
      'lib/real.dart': 'void f() {\n  return;\n}\n',
      'lib/fmt.dart': 'void g(int a, int b) {\n  h(a, b);\n}\n',
    });
    stash(
      dir,
      'trail',
      files: {
        'quests/demo/live-trail.md': 'a2\n',
        'quests/demo/history/history.json': 'b2\n',
      },
      paths: ['quests'],
    );
    stash(
      dir,
      'generated',
      files: {'lib/thing.versioner.dart': 'v2\n', 'pubspec.lock': 'y\n'},
      paths: ['lib/thing.versioner.dart', 'pubspec.lock'],
    );
    stash(
      dir,
      'whitespace',
      files: {'lib/real.dart': 'void f() {\n    return;\n}\n'},
      paths: ['lib/real.dart'],
    );
    stash(
      dir,
      'substantive',
      files: {'lib/real.dart': 'void f() {\n  return 1;\n}\n'},
      paths: ['lib/real.dart'],
    );
    stash(
      dir,
      'dartformat',
      files: {'lib/fmt.dart': 'void g(int a,int b){h(a,b,);}\n'},
      paths: ['lib/fmt.dart'],
    );
    stash(
      dir,
      'formattoken',
      files: {'lib/fmt.dart': 'void g(int a,int b){h(b,a,);}\n'},
      paths: ['lib/fmt.dart'],
    );
    return dir;
  }

  /// The fixture fleet of `make_fixture_repos.sh` (one host) under the
  /// sandbox; answers host1's root.
  String fleet() {
    final dest = p.join(base, 'fleet');
    final built = Process.runSync('bash', [
      p.join(stashSkills!, '_lib', 'fixtures', 'make_fixture_repos.sh'),
      dest,
      '--hosts',
      '1',
    ], environment: env);
    if (built.exitCode != 0) throw StateError('fixture: ${built.stderr}');
    final h = p.join(dest, 'hosts', 'host1');
    // The schema takes git@ and https:// URLs only: the fixture's local
    // paths become git@fixture: URLs (the walk reads no URL).
    final yaml = File(p.join(h, 'repos.yaml'));
    yaml.writeAsStringSync(
      yaml.readAsStringSync().replaceAllMapped(
        RegExp('"?${RegExp.escape(base)}/([^",}]+)"?'),
        (m) => 'git@fixture:${m[1]}',
      ),
    );
    // Committed: a stash of the root takes the tree back to its HEAD.
    git(h, ['commit', '-q', '-am', 'git@fixture: URLs']);
    return h;
  }

  /// Runs `buildkit :skill-stash-triage <args>` in process with
  /// `TOM_WS_ROOT` [wsRoot].
  Future<({int exit, String out, String err})> bk(
    String wsRoot,
    List<String> args,
  ) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        ...createBuildkitExecutors(),
        'skill-stash-triage': SkillStashTriageExecutor(
          out: out,
          err: err,
          environment: {...env, 'TOM_WS_ROOT': wsRoot},
          workingDirectory: wsRoot,
        ),
      },
      output: StringBuffer(),
    ).run([':skill-stash-triage', ...args]);
    return (exit: result.exitCode, out: '$out', err: '$err');
  }

  /// Runs the skill script with `TOM_WS_ROOT` [wsRoot].
  ({int exit, String out, String err}) script(
    String wsRoot,
    List<String> args,
  ) {
    final r = Process.runSync(
      'bash',
      [
        p.join(stashSkills!, 'tom_stash_triage', 'tom_stash_triage.sh'),
        ...args,
      ],
      workingDirectory: wsRoot,
      environment: {...env, 'TOM_WS_ROOT': wsRoot},
    );
    return (exit: r.exitCode, out: '${r.stdout}', err: '${r.stderr}');
  }
}

/// Writes [text] to [path], creating its folder.
void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);
