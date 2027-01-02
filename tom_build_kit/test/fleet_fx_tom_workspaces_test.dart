/// The fleet fixture `test_tom_workspaces.sh`, ported (al_the_bear
/// 05a_wst1a2b): the skill tom_workspaces (al_the_bear wsrepos4) - list,
/// add, register and remove the workspaces of a root (repos.yaml version 2),
/// through its script.
///
/// The fixture: a two-host [FixtureFleet] (host1 used), plus a workspace
/// `wsx` - its own remote, its repos.yaml listing `lib` (code), the nested
/// workspace `inner` (its list: `deep`) and the link `_ai -> ../state/_ai`.
/// The root lists wsx; host1 does not have it. The cases share the fleet in
/// the shell file's order.
///
/// Test IDs: BK-FXR-96..113.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_fixture.dart';

void main() {
  final skip = pythonSkip;
  late Directory scratch;
  late HermeticGit git;
  late FixtureFleet fleet;
  late String h;
  late String u;

  String skill() => p.join(fleetSkills!, 'tom_workspaces', 'tom_workspaces.sh');

  /// The skill run in host1 with [args]: exit code and its whole output; a
  /// line of [input] on its stdin, else a closed stdin (no terminal).
  Future<(int, String)> tw(
    List<String> args, {
    String? input,
    Map<String, String> extra = const {},
  }) async {
    final proc = await Process.start(
      fixtureBash,
      [skill(), ...args],
      environment: git.env({'TOM_WS_ROOT': h, ...extra}),
      includeParentEnvironment: false,
      workingDirectory: h,
    );
    if (input != null) proc.stdin.write(input);
    await proc.stdin.close();
    final out = proc.stdout.transform(utf8.decoder).join();
    final err = proc.stderr.transform(utf8.decoder).join();
    final rc = await proc.exitCode;
    return (rc, '${await out}${await err}');
  }

  bool hasLine(String out, String pattern) =>
      RegExp(pattern, multiLine: true).hasMatch(out);

  void commitFile(String dir, String name, String content, String msg) {
    File(p.join(dir, name)).writeAsStringSync('$content\n');
    git.git(dir, ['add', '--', name]);
    git.git(dir, ['commit', '-q', '-m', msg]);
  }

  /// A bare remote [name] with one commit of [files].
  void remote(String name, Map<String, String> files) {
    final w = p.join(scratch.path, 'work', name);
    Directory(w).createSync(recursive: true);
    git.git(w, ['init', '-q', '-b', 'main']);
    files.forEach((f, c) => File(p.join(w, f)).writeAsStringSync('$c\n'));
    git.git(w, ['add', '-A']);
    git.git(w, ['commit', '-q', '-m', 'init $name']);
    git.git(w, ['clone', '-q', '--bare', w, fleet.remote(name)]);
  }

  setUpAll(() async {
    if (skip != null) return;
    scratch = FleetScratch.create('tom_workspaces');
    git = HermeticGit.create(scratch);
    fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    h = fleet.host(1);
    u = FixtureFleet.urlBase;
    File(p.join(fleetRoot, '.tom', 'json-schema', 'repos', 'repos.schema.json'))
        .copySync(
          (File(
            p.join(h, '.tom', 'json-schema', 'repos', 'repos.schema.json'),
          )..createSync(recursive: true)).path,
        );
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
          'version: 2\nworkspace: {description: "a fixture workspace"}\n'
          'repos:\n'
          '  - {path: lib, url: "${u}wslib.git", kind: code, branch: main}\n'
          '  - {path: inner, url: "${u}wsinner.git", kind: workspace, '
          'branch: main}\n'
          'links:\n  - {path: _ai, target: ../state/_ai}',
      '.gitignore': '/lib/\n/inner/\n/_ai\n/sub/',
    });
    final yaml = File(p.join(h, 'repos.yaml'));
    yaml.writeAsStringSync(
      yaml
          .readAsStringSync()
          .replaceFirst(RegExp(r'^version: 1$', multiLine: true), 'version: 2')
          .replaceFirst(
            RegExp(r'^repos:\n', multiLine: true),
            'repos:\n  - {path: wsx, url: "${u}wsx.git", kind: workspace, '
            'branch: main, description: "Workspace x."}\n',
          ),
    );
    File(p.join(h, '.gitignore')).writeAsStringSync(
      '/wsx/\n/newws/\n/.tom/json-schema/\n',
      mode: FileMode.append,
    );
    git.git(h, ['add', 'repos.yaml', '.gitignore']);
    git.git(h, ['commit', '-q', '-m', 'wsx is a workspace']);
    git.git(h, ['push', '-q', 'origin', 'HEAD']);
  });
  tearDownAll(FixtureShapes.dispose);

  // ---- list
  test(
    'BK-FXR-96: list - --list exits 0 and names wsx absent; --json says '
    'present false [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--list']);
      expect(rc, 0, reason: out);
      expect(hasLine(out, r'^wsx  absent'), isTrue, reason: out);
      final (_, json) = await tw(['--list', '--json']);
      final ws = (jsonDecode(json)['workspaces'] as List).firstWhere(
        (w) => w['path'] == 'wsx',
      );
      expect(ws['present'], isFalse);
    },
  );

  // ---- add
  test(
    'BK-FXR-97: add - --add wsx clones wsx, lib, the nested workspace inner '
    'and its deep, and makes the link [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--add', 'wsx']);
      expect(rc, 0, reason: out);
      for (final e in [
        'wsx/.git',
        'wsx/lib/lib.txt',
        'wsx/inner/.git',
        'wsx/inner/deep/deep.txt',
      ]) {
        expect(
          FileSystemEntity.typeSync(p.join(h, e)),
          isNot(FileSystemEntityType.notFound),
          reason: e,
        );
      }
      expect(FileSystemEntity.isLinkSync(p.join(h, 'wsx', '_ai')), isTrue);
    },
  );

  test(
    'BK-FXR-98: add - --list then says wsx present, clean, 3/3 '
    'repositories, the nested workspace indented [2027-01-02]',
    skip: skip,
    () async {
      final (_, out) = await tw(['--list']);
      expect(
        hasLine(
          out,
          r'^wsx  present  branch main  clean  level  3/3 repositories present',
        ),
        isTrue,
        reason: out,
      );
      expect(hasLine(out, r'^  wsx/inner  present'), isTrue, reason: out);
    },
  );

  // ---- register
  test(
    'BK-FXR-99: register - a kind: workspace row in the root\'s repos.yaml, '
    'valid, committed by path with the ignore block [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw([
        '--register',
        'newws',
        '${u}newws.git',
        '--description',
        'A new workspace.',
      ]);
      expect(rc, 0, reason: out);
      expect(
        File(p.join(h, 'repos.yaml')).readAsStringSync(),
        contains(
          '{path: newws, url: ${u}newws.git, kind: workspace, branch: main, '
          'description: "A new workspace."}',
        ),
      );
      expect(
        Process.runSync(skillPython!, [
          p.join(fleetLib, 'repos.py'),
          p.join(h, 'repos.yaml'),
          '--root',
          h,
          'validate',
        ]).exitCode,
        0,
      );
      expect(
        '${git.git(h, ['log', '-1', '--format=%s']).stdout}',
        contains('register the workspace newws'),
      );
      expect(
        '${git.git(h, ['show', '--stat', 'HEAD']).stdout}',
        contains('repos.yaml'),
      );
      expect(
        '${git.git(h, ['status', '--porcelain', '--', 'repos.yaml']).stdout}',
        isEmpty,
      );
    },
  );

  test(
    'BK-FXR-100: register - --list names the new workspace absent '
    '[2027-01-02]',
    skip: skip,
    () async =>
        expect(hasLine((await tw(['--list'])).$2, r'^newws  absent'), isTrue),
  );

  test(
    'BK-FXR-101: register - a path inside wsx goes into wsx/repos.yaml, '
    'relative to it, committed there [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--register', 'wsx/sub', '${u}sub.git']);
      expect(rc, 0, reason: out);
      expect(
        File(p.join(h, 'wsx', 'repos.yaml')).readAsStringSync(),
        contains(
          '{path: sub, url: ${u}sub.git, kind: workspace, branch: main}',
        ),
      );
      expect(
        '${git.git(p.join(h, 'wsx'), ['log', '-1', '--format=%s']).stdout}',
        contains('register the workspace sub'),
      );
    },
  );

  test(
    'BK-FXR-102: register - --dry-run prints the row and writes nothing '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw([
        '--register',
        'other',
        '${u}other.git',
        '--dry-run',
      ]);
      expect(rc, 0, reason: out);
      expect(out, contains('would write'));
      expect(
        File(p.join(h, 'repos.yaml')).readAsStringSync(),
        isNot(contains('path: other')),
      );
    },
  );

  test(
    'BK-FXR-103: register - a path listed already is refused [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--register', 'wsx/lib', '${u}x.git']);
      expect(rc, 1, reason: out);
      expect(out, contains('listed already'));
      // The registration is pushed, so remove's checks pass.
      git.git(p.join(h, 'wsx'), ['push', '-q', 'origin', 'main']);
    },
  );

  // ---- remove-checks
  Future<void> refuses(String pattern) async {
    final (rc, out) = await tw(['--remove', 'wsx', '--yes-delete', 'wsx']);
    expect(rc, 1, reason: out);
    expect(out, contains(pattern));
    expect(out, contains('nothing was deleted'));
    expect(Directory(p.join(h, 'wsx', 'lib', '.git')).existsSync(), isTrue);
  }

  test(
    'BK-FXR-104: remove-checks - an uncommitted change in a nested clone is '
    'named, nothing deleted [2027-01-02]',
    skip: skip,
    () async {
      final lib = p.join(h, 'wsx', 'lib');
      File(p.join(lib, 'lib.txt'))
          .writeAsStringSync('changed\n', mode: FileMode.append);
      await refuses('wsx/lib: 1 uncommitted change');
      git.git(lib, ['checkout', '-q', '--', 'lib.txt']);
    },
  );

  test(
    'BK-FXR-105: remove-checks - an unpushed commit is named [2027-01-02]',
    skip: skip,
    () async {
      final deep = p.join(h, 'wsx', 'inner', 'deep');
      commitFile(deep, 'local.txt', 'x', 'not pushed');
      await refuses('wsx/inner/deep: 1 commit(s) on no remote');
      git.git(deep, ['reset', '-q', '--hard', 'HEAD~1']);
    },
  );

  test(
    'BK-FXR-106: remove-checks - a stash is named [2027-01-02]',
    skip: skip,
    () async {
      final wsx = p.join(h, 'wsx');
      File(p.join(wsx, 'repos.yaml'))
          .writeAsStringSync('tmp\n', mode: FileMode.append);
      git.git(wsx, ['stash', '-q']);
      await refuses('wsx: 1 stash(es)');
      git.git(wsx, ['stash', 'drop', '-q']);
    },
  );

  test(
    'BK-FXR-107: remove-checks - an unlisted clone found on disk is '
    'checked too [2027-01-02]',
    skip: skip,
    () async {
      final stray = p.join(h, 'wsx', 'inner', 'stray');
      Directory(stray).createSync();
      git.git(stray, ['init', '-q', '-b', 'main']);
      commitFile(stray, 's.txt', 's', 'stray');
      File(p.join(h, 'wsx', 'inner', '.git', 'info', 'exclude'))
          .writeAsStringSync('/stray/\n', mode: FileMode.append);
      await refuses('wsx/inner/stray: 1 commit(s) on no remote');
      Directory(stray).deleteSync(recursive: true);
    },
  );

  test(
    'BK-FXR-108: remove-checks - --dry-run: the checks pass, the warning is '
    'printed, nothing deleted [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--remove', 'wsx', '--dry-run']);
      expect(rc, 0, reason: out);
      expect(out, contains('This DELETES the folder'));
      expect(out, contains('nothing was deleted'));
      expect(Directory(p.join(h, 'wsx', '.git')).existsSync(), isTrue);
    },
  );

  // ---- remove-cancel
  test(
    'BK-FXR-109: remove-cancel - the warning names the folder, the clones '
    'and how to come back; a wrong name cancels [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(
        ['--remove', 'wsx'],
        input: 'wrong\n',
        extra: {'TOM_WORKSPACES_PROMPT_STDIN': '1'},
      );
      expect(
        out,
        contains(
          'This DELETES the folder ${p.join(h, 'wsx')} and every repository '
          'in it (4 clones: ., inner, inner/deep, lib) from this machine. '
          'Everything is pushed; it can be cloned again with tom_workspaces '
          '--add wsx. Type the workspace name to delete it, anything else '
          'cancels.',
        ),
      );
      expect(rc, 1, reason: out);
      expect(out, contains('cancelled'));
      expect(Directory(p.join(h, 'wsx', '.git')).existsSync(), isTrue);
    },
  );

  test(
    'BK-FXR-110: remove-cancel - without a terminal and without '
    '--yes-delete it refuses [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--remove', 'wsx']);
      expect(rc, 1, reason: out);
      expect(out, contains('no terminal'));
      expect(Directory(p.join(h, 'wsx', '.git')).existsSync(), isTrue);
    },
  );

  test(
    'BK-FXR-111: remove-cancel - --yes-delete with another name cancels '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(['--remove', 'wsx', '--yes-delete', 'wsxx']);
      expect(rc, 1, reason: out);
      expect(Directory(p.join(h, 'wsx', '.git')).existsSync(), isTrue);
    },
  );

  // ---- remove
  test(
    'BK-FXR-112: remove - the right name typed deletes the folder; the run '
    'says the skills skip it; the parent stays clean; the composed view no '
    'longer walks it [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await tw(
        ['--remove', 'wsx'],
        input: 'wsx\n',
        extra: {'TOM_WORKSPACES_PROMPT_STDIN': '1'},
      );
      expect(rc, 0, reason: out);
      expect(Directory(p.join(h, 'wsx')).existsSync(), isFalse);
      expect(out, contains('skip wsx on this host'));
      expect(
        '${git.git(h, ['status', '--porcelain', '--', 'wsx']).stdout}',
        isEmpty,
      );
      final view = Process.runSync(skillPython!, [
        p.join(fleetLib, 'repos.py'),
        p.join(h, 'repos.yaml'),
        '--root',
        h,
        '--all-hosts',
        'entries',
      ]);
      expect(
        '${view.stdout}'
            .split('\n')
            .where((l) => l.isNotEmpty)
            .map((l) => l.split('\t')[1])
            .where((rel) => rel.startsWith('wsx')),
        isEmpty,
      );
    },
  );

  test(
    'BK-FXR-113: remove - --yes-delete <name> deletes too [2027-01-02]',
    skip: skip,
    () async {
      await tw(['--add', 'wsx']);
      final (rc, out) = await tw(['--remove', 'wsx', '--yes-delete', 'wsx']);
      expect(rc, 0, reason: out);
      expect(Directory(p.join(h, 'wsx')).existsSync(), isFalse);
    },
  );
}
