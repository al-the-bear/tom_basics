/// The fixture of the `:skill-dirty-work` tests (build_tom 04_wst2, area
/// `dirty`): a one-host fleet built by the skills' `make_fixture_repos.sh`
/// in a temporary folder, with its own git configuration, and buildkit run
/// in-process on it.
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit_base/src/v2/executors/locks_executor.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_apply.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_fleet.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_scan.dart';
import 'package:tom_build_kit/src/v2/skill/dirty/dirty_work_executor.dart';
import 'package:tom_build_kit/src/v2/skill/skill_dirty_scan.dart';
import 'fixture_paths.dart';

/// `.claude/skills` above this package, or null.
final String? dwSkills = () {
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

/// Why the fixture cases are skipped, or null.
final String? dwSkip = dwSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : null;

/// Whether python3 can run `dirty_work.py` (the parity cases).
final bool dwPython = () {
  try {
    return Process.runSync('python3', ['-c', 'import argparse']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

/// One fixture fleet with one host.
class DwFixture {
  DwFixture._(this.base, this.host, this.env);

  /// The temporary folder (deleted by [dispose]).
  final Directory base;

  /// The host's Tom root.
  final String host;

  /// The hermetic git environment.
  final Map<String, String> env;

  /// Builds a fixture fleet (one host), its URLs rewritten to `git@fixture:`.
  static DwFixture build() {
    final base = Directory(
      Directory.systemTemp.createTempSync('bk_dwk_').resolveSymbolicLinksSync(),
    );
    final dest = p.join(base.path, 'fleet');
    final remotes = p.join(dest, 'remotes');
    final config = File(p.join(base.path, 'gitconfig'))
      ..writeAsStringSync('''
[user]
\tname = fixture
\temail = fixture@local
[init]
\tdefaultBranch = main
[protocol "file"]
\tallow = always
''');
    final env = {
      'GIT_CONFIG_GLOBAL': config.path,
      'GIT_CONFIG_NOSYSTEM': '1',
      'TOM_FIXTURE_HERMETIC_GITCONFIG': config.path,
      // The origins as `git@fx<id>:<name>.git`, mapped onto the remotes by
      // the script with their native path (also on Windows, where Git Bash
      // names the temporary folder `/tmp`, which git.exe cannot read).
      'TOM_FIXTURE_GIT_URLS': '1',
    };
    final built = Process.runSync(fixtureBash, [
      fixturePath(p.join(dwSkills!, '_lib', 'fixtures', 'make_fixture_repos.sh')),
      fixturePath(dest),
      '--hosts',
      '1',
    ], environment: env);
    if (built.exitCode != 0) throw StateError('fixture: ${built.stderr}');
    // The tests' own name for the remotes, added after the script: its
    // `git config url.<remotes>/.insteadOf` would replace a value set before.
    config.writeAsStringSync(
      '[url "${fixturePath(remotes)}/"]\n\tinsteadOf = git@fixture:\n',
      mode: FileMode.append,
    );
    final host = p.join(dest, 'hosts', 'host1');
    final yaml = File(p.join(host, 'repos.yaml'));
    yaml.writeAsStringSync(
      yaml.readAsStringSync().replaceAllMapped(
        RegExp(r'"?git@fx[0-9]+:([a-z0-9]+)\.git"?'),
        (m) => 'git@fixture:${m[1]}.git',
      ),
    );
    final f = DwFixture._(base, host, env);
    f.git(host, ['commit', '-q', '-am', 'fixture urls']);
    f.fleet([('host1', 'nobody@192.0.2.1', host)]);
    return f;
  }

  /// Writes `.tom/fleet.yaml`: [hosts] as (id, ssh, root), driver host1.
  void fleet(List<(String, String, String)> hosts) {
    final b = StringBuffer('version: 1\ndriver: host1\nhosts:\n');
    for (final (id, ssh, root) in hosts) {
      b
        ..writeln('  - id: $id')
        ..writeln('    hostnames: ["fixture-$id"]')
        ..writeln('    ssh: $ssh')
        ..writeln('    root: "${fixturePath(root)}"')
        ..writeln('    shell: bash')
        ..writeln('    ai: true');
    }
    File(p.join(host, '.tom', 'fleet.yaml')).writeAsStringSync('$b');
  }

  /// Removes the fixture.
  void dispose() => base.deleteSync(recursive: true);

  /// Runs git in [dir]; throws on failure.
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

  /// git's trimmed stdout.
  String out(String dir, List<String> args) =>
      '${git(dir, args).stdout}'.trim();

  /// [text] written to [rel] under the host.
  void write(String rel, String text) => File(p.join(host, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// [text] appended to [rel] under the host.
  void append(String rel, String text) =>
      File(p.join(host, rel)).writeAsStringSync(text, mode: FileMode.append);

  /// Runs `buildkit -R <host> :skill-dirty-work <args>` in-process.
  Future<({int exit, String out, String err})> bk(
    List<String> args, {
    DwClassifier classifier = const DwClassifier(),
    DwRemoteRun? remote,
    DwReachable? reachable,
    Map<String, String> extraEnv = const {},
    LocksProcessRunner? locksRunner,
  }) async {
    final o = StringBuffer();
    final e = StringBuffer();
    final previous = Directory.current;
    Directory.current = host;
    try {
      final result = await ToolRunner(
        tool: buildkitTool,
        executors: {
          ...createBuildkitExecutors(),
          dirtyWorkCommandName: SkillDirtyWorkExecutor(
            out: o,
            err: e,
            environment: {...env, ...extraEnv, 'TOM_WS_ROOT': host},
            workingDirectory: host,
            hostname: 'nowhere',
            classifier: classifier,
            gitEnvironment: env,
            remote: remote ?? _noRemote,
            reachable: reachable ?? (_) async => true,
            locksRunner: locksRunner ?? (_, _) async => (0, ''),
          ),
        },
        output: StringBuffer(),
      ).run(['-R', host, ':$dirtyWorkCommandName', ...args]);
      return (exit: result.exitCode, out: '$o', err: '$e');
    } finally {
      Directory.current = previous;
    }
  }

  /// `buildkit :skill-dirty-scan --rows` in-process.
  Future<String> dirtyScanRows() async {
    final o = StringBuffer();
    final previous = Directory.current;
    Directory.current = host;
    try {
      await ToolRunner(
        tool: buildkitTool,
        executors: {
          ...createBuildkitExecutors(),
          'skill-dirty-scan': SkillDirtyScanExecutor(
            out: o,
            gitEnvironment: env,
          ),
        },
        output: StringBuffer(),
      ).run(['-R', host, ':skill-dirty-scan', '--rows']);
      return '$o';
    } finally {
      Directory.current = previous;
    }
  }
}

Future<({int exit, String out})> _noRemote(
  DwFleetHost host,
  List<String> args,
) async => throw StateError('no remote host in this test: ${host.id}');

/// The rows of a scan whose first field is [kind].
List<List<String>> dwRows(String scan, String kind) => [
  for (final l in scan.split('\n'))
    if (l.startsWith('$kind\t')) l.split('\t'),
];

/// `<group> <path>` of the DIRTY rows of [repo], sorted.
List<String> dwDirty(String scan, String repo) => [
  for (final r in dwRows(scan, 'DIRTY'))
    if (r[2] == repo) '${r[3]} ${r[6]}',
]..sort();

/// The field [field] (1-based, as awk) of the GROUP row of [repo] [group].
String? dwGroupField(String scan, String repo, String group, int field) {
  for (final r in dwRows(scan, 'GROUP')) {
    if (r[2] == repo && r[3] == group) return r[field - 1];
  }
  return null;
}

/// Writes [text] after the Answer line of the question about [group] in
/// [repo] (the fixture test's `answer`); false when there is none.
bool dwAnswer(String doc, String repo, String group, String text) {
  final lines = File(doc).readAsStringSync().split('\n');
  String? want;
  for (final line in lines) {
    final m = RegExp(r'<!-- dw: (.*?) -->').firstMatch(line);
    if (m == null) continue;
    final meta = {
      for (final kv in m[1]!.split(' '))
        if (kv.contains('='))
          kv.substring(0, kv.indexOf('=')): kv.substring(kv.indexOf('=') + 1),
    };
    if (meta['group'] == group && m[1]!.contains(repo)) want = meta['id'];
  }
  if (want == null) return false;
  String? cur;
  for (var i = 0; i < lines.length; i++) {
    final m = RegExp(r'^> \*\*❓ (DWR?-\d+) ').firstMatch(lines[i]);
    if (m != null) cur = m[1];
    if (lines[i].startsWith('> **Answer:**') && cur == want) {
      lines[i] = '> **Answer:** $text';
    }
  }
  File(doc).writeAsStringSync(lines.join('\n'));
  return true;
}

/// The `TOM_DIRTY_DECISION_DOC=` path in [out], or null.
String? dwDocOf(String out) {
  for (final l in out.split('\n')) {
    if (l.startsWith('TOM_DIRTY_DECISION_DOC=')) {
      return l.substring('TOM_DIRTY_DECISION_DOC='.length);
    }
  }
  return null;
}
