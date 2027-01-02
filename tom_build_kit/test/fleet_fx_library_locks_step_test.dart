/// The fleet fixture `test_library_locks_step.sh`, ported (al_the_bear
/// 05a_wst1a2a): the library-locks step of the pulls
/// (`tom_library_locks_follow`, build_tom fleetlocks1) against a stub
/// buildkit - off, a buildkit too old, the run with its logged lines and a
/// FAIL as a warning, the dry run, dart from a login shell's PATH, no dart.
///
/// Test IDs: BK-FXK-14..19.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _stub = r'''#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then echo "BuildKit ${STUB_VERSION}+1 (stub)"; exit 0; fi
printf '%s | %s\n' "$PWD" "$*" >> "$STUB_CALLS"
command -v dart > "$STUB_CALLS.dart"
echo "upgraded  code/lib_a  (tom_y 1.0.0 -> 1.1.0)"
echo "unchanged code/lib_b  (x)"
[[ "${STUB_FAIL:-0}" == 1 ]] && echo "FAIL  code/lib_c: \`dart pub upgrade --unlock-transitive tom_y\` failed: version solving failed."
echo "3 tracked lock(s) left as committed (--libraries-only)"
echo "locks: 1 moved, 0 held"
exit "${STUB_FAIL:-0}"
''';

void main() {
  late Directory scratch;
  late HermeticGit git;
  late String root;
  late File calls;
  late String sdk;
  late String minimum;

  setUp(() async {
    if (fleetSkip != null) return;
    scratch = FleetScratch.create('library_locks_step');
    git = HermeticGit.create(scratch);
    root = p.join(scratch.path, 'root');
    writeRootMarker(root);
    calls = File(p.join(scratch.path, 'calls'))..writeAsStringSync('');
    final stub = File(p.join(scratch.path, 'buildkit'))
      ..writeAsStringSync(_stub);
    makeExecutable(stub.path);
    // A dart on PATH, as on a host the SDK is set up for.
    sdk = p.join(scratch.path, 'sdk');
    final dart = File(p.join(sdk, 'dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/usr/bin/env bash\nexit 0\n');
    makeExecutable(dart.path);
    final v = await runSkillLib(
      r'printf %s "$TOM_LIBRARY_LOCKS_BUILDKIT"',
      env: git.env(),
      lib: 'repos_lib.sh',
    );
    minimum = '${v.stdout}'.trim();
    expect(minimum, isNotEmpty, reason: 'TOM_LIBRARY_LOCKS_BUILDKIT');
  });

  Map<String, String> env(Map<String, String> extra) => git.env({
    'TOM_WS_ROOT': root,
    'TOM_BUILDKIT': p.join(scratch.path, 'buildkit'),
    'STUB_CALLS': calls.path,
    'PATH': '$sdk:${Platform.environment['PATH']}',
    'TOM_PULL_LIBRARY_LOCKS': '1',
    ...extra,
  });

  Future<(int, String)> step(Map<String, String> extra) async {
    final r = await runSkillLib(
      // The library sets TOM_DRY_RUN=0 when sourced: a dry run is asked for
      // after it, as a caller's option does.
      r'TOM_QUIET=0; _TOM_BK_BIN=""; [ "${FX_DRY_RUN:-0}" = 1 ] && TOM_DRY_RUN=1; '
      r'tom_library_locks_follow fixture 2>&1',
      env: env(extra),
      lib: 'repos_lib.sh',
      bash: '/bin/bash',
    );
    return (r.exitCode, '${r.stdout}${r.stderr}');
  }

  test(
    'BK-FXK-14: TOM_PULL_LIBRARY_LOCKS=0 - buildkit is not run '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final (rc, out) = await step({
        'STUB_VERSION': '9.9.9',
        'TOM_PULL_LIBRARY_LOCKS': '0',
      });
      expect(rc, 0);
      expect(calls.readAsStringSync(), isEmpty);
      expect(out, contains('not looked at'));
    },
  );

  test(
    'BK-FXK-15: a buildkit older than TOM_LIBRARY_LOCKS_BUILDKIT - not '
    'run, a warning naming tom_pull_binaries, the step passes '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final (rc, out) = await step({'STUB_VERSION': '1.115.5'});
      expect(rc, 0);
      expect(calls.readAsStringSync(), isEmpty);
      expect(out, contains('need buildkit $minimum'));
      expect(out, contains('tom_pull_binaries'));
    },
  );

  test(
    'BK-FXK-16: `:locks --upgrade --libraries-only` in the root, its '
    'lines logged; a FAIL is a warning, unchanged lines left out, the step '
    'passes [2027-01-02]',
    skip: fleetSkip,
    () async {
      final (rc, out) = await step({'STUB_VERSION': minimum, 'STUB_FAIL': '1'});
      expect(
        calls.readAsStringSync().trim(),
        '$root | :locks --upgrade --libraries-only',
      );
      expect(rc, 0);
      expect(out, contains('upgraded  code/lib_a'));
      expect(out, contains('left as committed'));
      expect(out, contains('locks: 1 moved'));
      expect(out, contains('[warn]   FAIL  code/lib_c'));
      expect(out, contains('could not move'));
      expect(out, isNot(contains('unchanged code/lib_b')));
    },
  );

  test(
    'BK-FXK-17: TOM_DRY_RUN=1 passes --dry-run on [2027-01-02]',
    skip: fleetSkip,
    () async {
      final (rc, _) = await step({'STUB_VERSION': minimum, 'FX_DRY_RUN': '1'});
      expect(rc, 0);
      expect(
        calls.readAsStringSync().trim(),
        '$root | :locks --upgrade --libraries-only --dry-run',
      );
    },
  );

  /// PATH without any folder that holds a dart.
  String noDartPath() => (Platform.environment['PATH'] ?? '')
      .split(':')
      .where((d) => d.isNotEmpty && !File(p.join(d, 'dart')).existsSync())
      .join(':');

  test(
    "BK-FXK-18: dart only on a login shell's PATH (a peer reached by ssh "
    'runs a non-login bash) - found there, and pub runs with it '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final home = Directory(p.join(scratch.path, 'home'))..createSync();
      final lsdk = p.join(scratch.path, 'login_sdk');
      final dart = File(p.join(lsdk, 'dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('#!/usr/bin/env bash\nexit 0\n');
      makeExecutable(dart.path);
      File(p.join(home.path, '.bash_profile'))
          .writeAsStringSync('export PATH="$lsdk:\$PATH"\n');
      final (rc, out) = await step({
        'STUB_VERSION': minimum,
        'HOME': home.path,
        'PATH': noDartPath(),
      });
      expect(rc, 0, reason: out);
      expect(
        calls.readAsStringSync().trim(),
        '$root | :locks --upgrade --libraries-only',
      );
      expect(File('${calls.path}.dart').readAsStringSync().trim(), dart.path);
    },
  );

  final home0 = Directory.systemTemp.createTempSync('bk_fxk_home_');
  final loginHasDart =
      Process.runSync(
        '/bin/bash',
        ['-lc', 'command -v dart'],
        environment: {
          'HOME': home0.path,
          'PATH': (Platform.environment['PATH'] ?? '')
              .split(':')
              .where(
                (d) => d.isNotEmpty && !File(p.join(d, 'dart')).existsSync(),
              )
              .join(':'),
        },
        includeParentEnvironment: false,
      ).exitCode ==
      0;
  home0.deleteSync(recursive: true);

  test(
    'BK-FXK-19: no dart anywhere - buildkit is not run, one warning '
    '[2027-01-02]',
    skip:
        fleetSkip ??
        (loginHasDart
            ? "this host's /etc/profile puts a dart on every login PATH"
            : null),
    () async {
      final home = Directory(p.join(scratch.path, 'home'))..createSync();
      File(p.join(home.path, '.bash_profile')).writeAsStringSync('');
      final (rc, out) = await step({
        'STUB_VERSION': minimum,
        'HOME': home.path,
        'PATH': noDartPath(),
      });
      expect(rc, 0);
      expect(calls.readAsStringSync(), isEmpty);
      expect(out, contains('no dart on PATH'));
    },
  );
}
