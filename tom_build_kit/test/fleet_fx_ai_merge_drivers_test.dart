/// The fleet fixture `test_ai_merge_drivers.sh`, ported (al_the_bear
/// 05a_wst1a2): the six `_ai` merge drivers the skills register keep both
/// sides of a real `git merge`, with LF line endings, on this platform. The
/// built drivers are given explicitly: `TOM_BINARIES_DIR` names the real
/// tree's tom_binaries (its repos.yaml's `kind: binaries` entry), whose
/// `merge_drivers/ai_merge_drivers.cjs` is the bundle.
///
/// Test IDs: BK-FXL-21..25.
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

/// The real tree's tom_binaries, or null.
final String? _binaries = () {
  if (fleetSkills == null) return null;
  final r = Process.runSync(fixtureBash, [
    '-c',
    '. "\$1/tom_lib.sh" && cd "\$2" && tom_binaries_path',
    '_',
    fixturePath(fleetLib),
    fixturePath(fleetRoot),
  ]);
  final path = '${r.stdout}'.trim();
  return r.exitCode == 0 && path.isNotEmpty ? path : null;
}();

String get _bundle =>
    p.join(_binaries!, 'merge_drivers', 'ai_merge_drivers.cjs');

final String? _skip =
    fleetSkip ??
    (_binaries == null
        ? 'no tom_binaries in this tree (its repos.yaml has no kind: binaries '
              'entry)'
        : !File(_bundle).existsSync()
        ? 'no built merge-driver bundle at $_bundle'
        : skipWithout('node'));

/// PATH without the folders that hold a buildkit: a host whose buildkit
/// predates the drivers.
String _pathWithoutBuildkit() => [
  for (final d in (Platform.environment['PATH'] ?? '').split(
    Platform.isWindows ? ';' : ':',
  ))
    if (!File(p.join(d, 'buildkit')).existsSync() &&
        !File(p.join(d, 'buildkit.exe')).existsSync())
      d,
].join(Platform.isWindows ? ';' : ':');

/// Whether the buildkit on PATH has the `_ai` merge drivers.
final bool _buildkitHasDrivers = () {
  try {
    return Process.runSync('buildkit', [
          '-n',
          ':merge-drivers',
          '--register',
          '--drivers',
          'ai-yaml-smart',
        ]).exitCode ==
        0;
  } on ProcessException {
    return false;
  }
}();

const _generator = r'''
import json, sys
which, out_dir = sys.argv[1], sys.argv[2]
entries = ['base'] + ([] if which == 'base' else [which])
ts = {'base': ('20261027_100000', '2026-10-27T10:00:00.000Z', '2026-10-01'),
      'oursentry': ('20261027_110000', '2026-10-27T11:00:00.000Z', '2026-10-02'),
      'theirsentry': ('20261027_120000', '2026-10-27T12:00:00.000Z', '2026-10-03')}
def w(name, text):
    with open(out_dir + '/' + name, 'w', encoding='utf-8', newline='') as fh:
        fh.write(text)
w('todos.probe.todo.yaml', 'todos:\n' + ''.join('  - {id: %s, updated: %s}\n' % (e, ts[e][1]) for e in entries))
w('live-trail.md', '<!-- tom-ai live-trail -->\n' + ''.join('\n## \U0001F680 PROMPT %s x\n\n%s\n' % (ts[e][0], e) for e in entries))
w('compacted_history.md', ''.join('<!-- tom:block created="%s" modified="%s" -->\n%s\n<!-- /tom:block -->\n' % (ts[e][2], ts[e][2], e) for e in entries))
w('history.json', json.dumps({'savedAt': ts[entries[-1]][1], 'messages': {'compactedSummary': '',
  'rawTurns': [{'role': 'user', 'content': e, 'timestamp': ts[e][1]} for e in entries]}}, indent=2) + '\n')
md = '# Session history — `probe`\n\n_Saved at %s._\n\n## Compacted summary — 0 chars\n\n\n## Raw turns — %d messages\n\n' % (ts[entries[-1]][1], len(entries))
md += ''.join('### [%d] user — %s — %d chars\n\n%s\n\n' % (i, ts[e][1], len(e), e) for i, e in enumerate(entries, 1))
w('history.md', md)
w('overview.probe.md', '# Probe\n' + ''.join('\n## %s\n\n%s\n' % (e.capitalize(), e) for e in entries))
''';

const _files = [
  'todos.probe.todo.yaml',
  'live-trail.md',
  'compacted_history.md',
  'history.json',
  'history.md',
  'overview.probe.md',
];

void main() {
  late Directory scratch;
  late HermeticGit git;

  setUp(() {
    if (_skip != null) return;
    scratch = FleetScratch.create('ai_merge_drivers');
    git = HermeticGit.create(scratch);
    // The scratch config mirrors the hosts: no CRLF conversion.
    git.git(scratch.path, ['config', '--global', 'core.autocrlf', 'false']);
  });

  Map<String, String> env({bool buildkit = true}) => git.env({
    'TOM_BINARIES_DIR': fixturePath(_binaries!),
    if (!buildkit) 'PATH': _pathWithoutBuildkit(),
  });

  String driver(String name) =>
      '${git.git(scratch.path, ['config', '--global', '--get', 'merge.$name.driver'], check: false).stdout}'
          .trim();

  bool absolute(String drv) =>
      drv.startsWith('"/') || RegExp(r'^"[A-Za-z]:/').hasMatch(drv);

  test(
    'BK-FXL-21: without a buildkit that has the drivers, every driver runs '
    'the built bundle of tom_binaries with Node by its absolute path, and '
    'the check passes [2027-01-02]',
    skip: _skip,
    () async {
      final reg = await runSkillLib(
        'tom_register_ai_merge_drivers',
        env: env(buildkit: false),
      );
      expect(reg.exitCode, 0, reason: '${reg.stdout}${reg.stderr}');
      final drv = driver('ai-yaml-smart');
      expect(
        drv,
        endsWith(
          'merge_drivers/ai_merge_drivers.cjs" ai-yaml-smart %O %A %B %L %P',
        ),
      );
      expect(absolute(drv), isTrue, reason: drv);
      final check = await runSkillLib(
        'tom_check_ai_merge_drivers',
        env: env(buildkit: false),
      );
      expect(check.exitCode, 0, reason: '${check.stdout}${check.stderr}');
    },
  );

  test(
    'BK-FXL-22: with a buildkit that has the drivers, every driver is '
    "buildkit's by its absolute path, and the check passes [2027-01-02]",
    skip:
        _skip ??
        (_buildkitHasDrivers
            ? null
            : 'no buildkit with the _ai merge drivers on PATH'),
    () async {
      final reg = await runSkillLib(
        'tom_register_ai_merge_drivers',
        env: env(),
      );
      expect(reg.exitCode, 0, reason: '${reg.stdout}${reg.stderr}');
      final drv = driver('ai-yaml-smart');
      expect(drv, endsWith('" :merge-driver ai-yaml-smart %O %A %B %L %P'));
      expect(absolute(drv), isTrue, reason: drv);
      final check = await runSkillLib('tom_check_ai_merge_drivers', env: env());
      expect(check.exitCode, 0, reason: '${check.stdout}${check.stderr}');
    },
  );

  test(
    'BK-FXL-23: a real git merge through the registered drivers keeps '
    'both sides of a todo file, a live trail, a compacted history, a '
    'history.json, a history.md and an overview, committed with LF '
    '[2027-01-02]',
    skip: _skip,
    () async {
      final reg = await runSkillLib(
        'tom_register_ai_merge_drivers',
        env: env(),
      );
      expect(reg.exitCode, 0, reason: '${reg.stdout}${reg.stderr}');
      final repo = Directory(p.join(scratch.path, 'repo'))..createSync();
      git.git(repo.path, ['init', '-q']);
      File(p.join(repo.path, '.gitattributes')).writeAsStringSync('''
todos*.todo.yaml       merge=ai-yaml-smart
live-trail.md          merge=ai-trail
compacted_history.md   merge=ai-block-history
history.json           merge=ai-history-json
history.md             merge=ai-history-md
overview.*.md          merge=ai-md-sections
''');
      final gen = File(p.join(scratch.path, 'gen.py'))
        ..writeAsStringSync(_generator);
      Future<void> generate(String which) async {
        final py = await runSkillLib(
          r'$(_tom_merge_driver_python) "$1" "$2" "$3"',
          args: [fixturePath(gen.path), which, fixturePath(repo.path)],
          env: env(),
        );
        expect(py.exitCode, 0, reason: '${py.stderr}');
      }

      await generate('base');
      git.git(repo.path, ['add', '-A']);
      git.git(repo.path, ['commit', '-qm', 'base']);
      git.git(repo.path, ['checkout', '-qb', 'theirs']);
      await generate('theirsentry');
      git.git(repo.path, ['commit', '-qam', 'theirs']);
      git.git(repo.path, ['checkout', '-q', 'main']);
      await generate('oursentry');
      git.git(repo.path, ['commit', '-qam', 'ours']);
      final merge = git.git(repo.path, [
        'merge',
        '-q',
        '--no-edit',
        'theirs',
      ], check: false);
      expect(
        merge.exitCode,
        0,
        reason: '${git.git(repo.path, ['status', '--short']).stdout}',
      );
      for (final f in _files) {
        // What the merge committed is what travels to the other hosts.
        final blob =
            '${git.git(repo.path, ['cat-file', '-p', 'HEAD:$f']).stdout}';
        expect(blob, contains('oursentry'), reason: '$f keeps ours');
        expect(blob, contains('theirsentry'), reason: '$f keeps theirs');
        expect(blob.contains('\r'), isFalse, reason: '$f has LF line endings');
      }
    },
  );

  test(
    'BK-FXL-24: a bundle from before ai-md-sections - the check passes '
    'with a warning, that driver is not registered, the others run the '
    'older build [2027-01-02]',
    skip: _skip,
    () async {
      final older = File(p.join(scratch.path, 'older.cjs'))
        ..writeAsStringSync('''
// A build of the drivers from before ai-md-sections, for the check.
const real = require(${_jsString(fixturePath(_bundle))});
module.exports = { ...real, AI_MERGE_DRIVER_NAMES: real.AI_MERGE_DRIVER_NAMES.filter((n) => n !== 'ai-md-sections') };
if (require.main === module) {
  if (process.argv[2] === 'ai-md-sections') { process.exit(1); }
  process.exitCode = real.aiMergeDriverCliMain(process.argv.slice(2));
}
''');
      final r = await runSkillLib(
        'older="\$1"; tom_ai_merge_drivers_bundle() { echo "\$older"; }; '
        'tom_check_ai_merge_drivers',
        args: [fixturePath(older.path)],
        env: env(buildkit: false),
      );
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, 0, reason: out);
      expect(out, contains("predates 'ai-md-sections'"));
      expect(driver('ai-md-sections'), isEmpty);
      expect(driver('ai-yaml-smart'), contains('older.cjs'));
    },
  );

  test(
    'BK-FXL-25: the probe fails a driver that drops the other side, and '
    'names it [2027-01-02]',
    skip: _skip,
    () async {
      final keepOurs = File(p.join(scratch.path, 'stale', 'keep_ours.py'))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          'import sys\nsys.exit(0)   # "merged": keeps ours, drops theirs\n',
        );
      final r = await runSkillLib(
        r'tom_register_ai_merge_drivers >/dev/null || exit 96; '
        r'py="$(_tom_merge_driver_python)"; '
        r'git config --global merge.ai-yaml-smart.driver "$py \"$1\" %O %A %B %L %P" && '
        r'$py "$(_tom_native_path "$2")"',
        args: [
          fixturePath(keepOurs.path),
          fixturePath(
            p.join(fleetLib, 'merge_drivers', 'probe_ai_merge_drivers.py'),
          ),
        ],
        env: env(),
      );
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, isNot(0), reason: out);
      expect(out, contains('FAIL ai-yaml-smart'));
    },
  );
}

String _jsString(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";
