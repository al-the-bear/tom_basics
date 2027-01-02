/// The fleet fixture `test_todo_schema_hook.sh`, ported (al_the_bear
/// 05a_wst1a2): `tom_enable_todo_schema_hook` against the failure it was
/// written for - a clone whose `core.hooksPath` points at hooks or a guard
/// that are not there, so git silently runs nothing - and the `_ai`
/// pre-commit shim itself (the missing guard, the missing buildkit, the
/// parity matrix of the Python guard and buildkit).
///
/// Test IDs: BK-FXL-1..7.
@TestOn('vm')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_fixture.dart';

void main() {
  late Directory scratch;
  late HermeticGit git;

  setUp(() {
    scratch = FleetScratch.create('todo_schema_hook');
    git = HermeticGit.create(scratch);
  });
  tearDownAll(FixtureShapes.dispose);

  /// A clone with the parts named: `hooks` (`.githooks/pre-commit`), `guard`
  /// (`schemas/todo_schema_guard.py`), `enabled` (`core.hooksPath`).
  Future<String> repo(String name, Set<String> parts) async {
    final shape = (parts.toList()..sort()).join('+');
    final dest = Directory(p.join(scratch.path, name));
    await FixtureShapes.copy('todo_schema_hook_$shape', dest, (t) {
      git.git(t.path, ['init', '-q']);
      if (parts.contains('hooks')) {
        File(p.join(t.path, '.githooks', 'pre-commit'))
          ..createSync(recursive: true)
          ..writeAsStringSync('#!/bin/sh\nexit 1\n');
        makeExecutable(p.join(t.path, '.githooks', 'pre-commit'));
      }
      if (parts.contains('guard')) {
        File(p.join(t.path, 'schemas', 'todo_schema_guard.py'))
          ..createSync(recursive: true)
          ..writeAsStringSync('# stand-in for the real guard\n');
      }
      if (parts.contains('enabled')) {
        git.git(t.path, ['config', 'core.hooksPath', '.githooks']);
      }
    });
    return dest.path;
  }

  Future<ProcessResult> enable(String dir) => runSkillLib(
    'tom_enable_todo_schema_hook "\$1"',
    args: [fixturePath(dir)],
    env: git.env(),
  );

  String hooksPath(String dir) =>
      '${git.git(dir, ['config', '--local', '--get', 'core.hooksPath'], check: false).stdout}'
          .trim();

  test(
    'BK-FXL-1: a complete clone gets core.hooksPath=.githooks [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('complete', {'hooks', 'guard'});
      expect((await enable(r)).exitCode, 0);
      expect(hooksPath(r), '.githooks');
    },
  );

  test(
    'BK-FXL-2: an enabled clone is enabled again, idempotent [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('already', {'hooks', 'guard', 'enabled'});
      expect((await enable(r)).exitCode, 0);
      expect(hooksPath(r), '.githooks');
    },
  );

  test(
    'BK-FXL-3: without .githooks/ the hook is inert (1) and the missing '
    'pre-commit is named [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('no_hooks', {'guard'});
      final res = await enable(r);
      expect(res.exitCode, 1);
      expect('${res.stdout}${res.stderr}', contains('pre-commit'));
    },
  );

  test(
    'BK-FXL-4: without schemas/ the hook is inert (1) and the missing '
    'guard is named - the silent case [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('no_guard', {'hooks', 'enabled'});
      final res = await enable(r);
      expect(res.exitCode, 1);
      expect('${res.stdout}${res.stderr}', contains('todo_schema_guard.py'));
    },
  );

  // The shim: the real `_ai/.githooks/pre-commit` of the tree.
  String shim() => p.join(fleetRoot, '_ai', '.githooks', 'pre-commit');
  String? shimSkip() =>
      fleetSkip ??
      (File(shim()).existsSync() ? null : 'no _ai/.githooks/pre-commit here');

  /// A stand-in buildkit that accepts (and answers --version).
  String acceptBuildkit() {
    final f = File(p.join(scratch.path, 'accept_buildkit'))
      ..writeAsStringSync(
        '#!/bin/sh\n[ "\$1" = "--version" ] && { echo "BuildKit stand-in"; '
        'exit 0; }\nexit 0\n',
      );
    makeExecutable(f.path);
    return f.path;
  }

  Future<String> withShim(String name, Set<String> parts) async {
    final r = await repo(name, parts);
    final hook = File(p.join(r, '.githooks', 'pre-commit'))
      ..parent.createSync(recursive: true);
    File(shim()).copySync(hook.path);
    makeExecutable(hook.path);
    return r;
  }

  Future<ProcessResult> runShim(String repo, Map<String, String> env) =>
      Process.run(
        fixtureBash,
        ['./.githooks/pre-commit'],
        workingDirectory: repo,
        environment: env,
        includeParentEnvironment: false,
      );

  test(
    'BK-FXL-5: the shim without a guard fails open (0) and says so '
    '[2027-01-02]',
    skip: shimSkip(),
    () async {
      final r = await withShim('shim_no_guard', {});
      final res = await runShim(
        r,
        git.env({'TOM_AI_HOOK_BUILDKIT': acceptBuildkit()}),
      );
      expect(res.exitCode, 0);
      expect('${res.stdout}${res.stderr}', contains('todo-schema'));
    },
  );

  test(
    'BK-FXL-6: the shim without a buildkit is refused (1) and names '
    ':ws-install and the PATH; a TOM_BUILDKIT that is no executable is '
    'refused too [2027-01-02]',
    skip: shimSkip(),
    () async {
      final r = await withShim('shim_no_buildkit', {'guard'});
      final base = git.env()
        ..remove('TOM_BUILDKIT')
        ..remove('TOM_AI_HOOK_BUILDKIT');
      final none = await runShim(r, {...base, 'PATH': '/usr/bin:/bin'});
      expect(none.exitCode, 1);
      final text = '${none.stdout}${none.stderr}';
      expect(text, contains(':ws-install'));
      expect(text, contains('PATH'));
      final missing = await runShim(r, {
        ...base,
        'TOM_BUILDKIT': '/nonexistent/buildkit',
      });
      expect(missing.exitCode, 1);
    },
  );

  test(
    'BK-FXL-7: the parity matrix - refused when either refuses; each '
    'difference logged with both outputs and the staged paths, nothing '
    'when both accept [2027-01-02]',
    skip: shimSkip(),
    () async {
      final r = await withShim('shim_parity', {'guard'});
      File(p.join(r, 'schemas', 'todo_schema_guard.py')).writeAsStringSync(
        'import os, sys\nprint("stub guard says", os.environ.get("STUB_PY_RC", '
        '"0"))\nsys.exit(int(os.environ.get("STUB_PY_RC", "0")))\n',
      );
      final bk = File(p.join(scratch.path, 'stub_buildkit'))
        ..writeAsStringSync(
          '#!/bin/sh\n[ "\$1" = "--version" ] && { echo "BuildKit stub"; '
          'exit 0; }\necho "stub buildkit says \${STUB_BK_RC:-0} for \$*"\n'
          'exit "\${STUB_BK_RC:-0}"\n',
        );
      makeExecutable(bk.path);
      File(p.join(r, 'staged.txt')).writeAsStringSync('x\n');
      git.git(r, ['add', 'staged.txt']);
      final host = '${Process.runSync('hostname', []).stdout}'
          .trim()
          .split('.')
          .first
          .toLowerCase();
      final log = File(
        p.join(
          r,
          'quests',
          'al_the_bear',
          'history',
          host,
          'ai_hook_parity.md',
        ),
      );
      Future<int> parity(int py, int bkRc) async => (await runShim(
        r,
        git.env({
          'STUB_PY_RC': '$py',
          'STUB_BK_RC': '$bkRc',
          'TOM_AI_HOOK_BUILDKIT': bk.path,
          'TOM_TODO_SCHEMA_PYTHON': 'python3',
        }),
      )).exitCode;
      expect(await parity(0, 0), 0);
      expect(log.existsSync(), isFalse, reason: 'both accept: nothing logged');
      expect(await parity(0, 1), 1, reason: 'buildkit refuses');
      expect(await parity(3, 0), 1, reason: 'the Python guard refuses');
      expect(await parity(1, 1), 1, reason: 'both refuse');
      final text = log.readAsStringSync();
      expect(RegExp(r'^## ', multiLine: true).allMatches(text).length, 3);
      expect(text, contains('buildkit refused, the Python guard accepted'));
      expect(text, contains('the Python guard refused, buildkit accepted'));
      expect(text, contains('both refused (compare the findings)'));
      expect(
        text,
        contains('stub buildkit says 1 for :check --scope _ai --staged'),
      );
      expect(text, contains('stub guard says 3'));
      expect(text, contains('staged.txt'));
    },
  );
}
