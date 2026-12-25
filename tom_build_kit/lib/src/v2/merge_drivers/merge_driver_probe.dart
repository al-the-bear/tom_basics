/// The registration and the behaviour probe of the `_ai` merge drivers (the
/// port of `tom_register_ai_merge_drivers` / `tom_check_ai_merge_drivers` of
/// al_the_bear's `merge_drivers_lib.sh` and of `probe_ai_merge_drivers.py`):
/// git runs `"<buildkit>" :merge-driver <driver> %O %A %B %L %P`, registered
/// in the global git config; the probe runs each registered driver on a small
/// three-way merge, through the command line git runs, and requires both
/// sides kept and LF line endings.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'merge_drivers.dart';
import 'merge_history_json.dart' show jsJsonStringify;

/// The git configuration line of [driver], run through [buildkit].
String mergeDriverCommandLine(String buildkit, String driver) =>
    '"${buildkit.replaceAll(r'\', '/')}" :merge-driver $driver %O %A %B %L %P';

/// Register [drivers] in the global git config (`merge.<d>.name`,
/// `merge.<d>.driver`); the first git error, or null.
String? registerMergeDrivers(
  String buildkit,
  List<String> drivers, {
  Map<String, String>? environment,
}) {
  for (final d in drivers) {
    for (final (key, value) in [
      ('merge.$d.name', aiMergeDriverTitles[d]!),
      ('merge.$d.driver', mergeDriverCommandLine(buildkit, d)),
    ]) {
      final r = Process.runSync('git', [
        'config',
        '--global',
        key,
        value,
      ], environment: environment);
      if (r.exitCode != 0) {
        return 'git config --global $key: ${r.stderr}'.trim();
      }
    }
  }
  return null;
}

/// The buildkit git should run: [given], else this process when it is
/// buildkit, else `buildkit` on the PATH; null when there is none.
String? resolveBuildkit({String? given, Map<String, String>? environment}) {
  if (given != null && given.isNotEmpty) return given;
  final self = Platform.resolvedExecutable;
  if (p.basenameWithoutExtension(self).startsWith('buildkit')) return self;
  final which = Process.runSync(Platform.isWindows ? 'where' : 'which', [
    'buildkit',
  ], environment: environment);
  final found = '${which.stdout}'.split(RegExp(r'\r?\n')).first.trim();
  return which.exitCode == 0 && found.isNotEmpty ? found : null;
}

String _block(String c, String m, String body) =>
    '<!-- tom:block created="$c" modified="$m" -->\n$body\n<!-- /tom:block -->\n';

String _trail(List<(String, String)> entries) =>
    '<!-- tom-ai live-trail -->\n${entries.map((e) => '\n## \u{1F680} PROMPT ${e.$1} x\n\n${e.$2}\n').join()}';

String _hjson(List<(String, String)> turns) =>
    '${jsJsonStringify({
      'savedAt': '2026-10-27T10:00:00.000Z',
      'messages': {
        'compactedSummary': '',
        'rawTurns': [
          for (final (t, c) in turns) {'role': 'user', 'content': c, 'timestamp': t},
        ],
      },
    })}\n';

String _hmd(List<(String, String)> turns) {
  final b = StringBuffer(
    '# Session history — `probe`\n\n_Saved at 2026-10-27T10:00:00.000Z._\n\n'
    '## Compacted summary — 0 chars\n\n\n## Raw turns — ${turns.length} messages\n\n',
  );
  for (var i = 0; i < turns.length; i++) {
    final (t, c) = turns[i];
    b.write('### [${i + 1}] user — $t — ${c.length} chars\n\n$c\n\n');
  }
  return '$b';
}

const _t0 = '2026-10-27T10:00:00.000Z';
const _t1 = '2026-10-27T11:00:00.000Z';
const _t2 = '2026-10-27T12:00:00.000Z';

/// The probe's merges (file name, ancestor, ours, theirs): each side adds one
/// entry the other lacks (probe_ai_merge_drivers.py's FIXTURES).
final Map<String, (String, String, String, String)> mergeDriverProbeFixtures = {
  'ai-yaml-smart': (
    'todos.probe.todo.yaml',
    'todos:\n  - {id: base, updated: x}\n',
    'todos:\n  - {id: base, updated: x}\n  - {id: oursentry, updated: y}\n',
    'todos:\n  - {id: base, updated: x}\n  - {id: theirsentry, updated: z}\n',
  ),
  'ai-block-history': (
    'compacted_history.md',
    _block('2026-10-01', '2026-10-01', 'base'),
    _block('2026-10-01', '2026-10-01', 'base') +
        _block('2026-10-02', '2026-10-02', 'oursentry'),
    _block('2026-10-01', '2026-10-01', 'base') +
        _block('2026-10-03', '2026-10-03', 'theirsentry'),
  ),
  'ai-trail': (
    'live-trail.md',
    _trail([('20261027_100000', 'base')]),
    _trail([('20261027_100000', 'base'), ('20261027_110000', 'oursentry')]),
    _trail([('20261027_100000', 'base'), ('20261027_120000', 'theirsentry')]),
  ),
  'ai-history-json': (
    'history.json',
    _hjson([(_t0, 'base')]),
    _hjson([(_t0, 'base'), (_t1, 'oursentry')]),
    _hjson([(_t0, 'base'), (_t2, 'theirsentry')]),
  ),
  'ai-history-md': (
    'history.md',
    _hmd([(_t0, 'base')]),
    _hmd([(_t0, 'base'), (_t1, 'oursentry')]),
    _hmd([(_t0, 'base'), (_t2, 'theirsentry')]),
  ),
  'ai-md-sections': (
    'overview.probe.md',
    '# Probe\n\n## Base\n\nbase\n',
    '# Probe\n\n## Base\n\nbase\n\n## Ours\n\noursentry\n',
    '# Probe\n\n## Base\n\nbase\n\n## Theirs\n\ntheirsentry\n',
  ),
};

/// The registered command line of [driver] in the global git config, or null.
String? registeredMergeDriver(
  String driver, {
  Map<String, String>? environment,
}) {
  final r = Process.runSync('git', [
    'config',
    '--global',
    '--get',
    'merge.$driver.driver',
  ], environment: environment);
  final line = '${r.stdout}'.trim();
  return line.isEmpty ? null : line;
}

/// One driver probed through [command] (the line git runs): (ok, reason).
Future<(bool, String)> probeMergeDriver(
  String driver,
  String command, {
  Map<String, String>? environment,
}) async {
  final (name, anc, ours, theirs) = mergeDriverProbeFixtures[driver]!;
  final work = Directory.systemTemp.createTempSync('probe_ai_merge_');
  try {
    final paths = <String, String>{};
    for (final (key, text) in [('O', anc), ('A', ours), ('B', theirs)]) {
      final f = p.join(work.path, '${key}_$name');
      File(f).writeAsStringSync(text);
      paths[key] = f;
    }
    String quote(String path) => '"${path.replaceAll(r'\', '/')}"';
    final line = command
        .replaceAll('%O', quote(paths['O']!))
        .replaceAll('%A', quote(paths['A']!))
        .replaceAll('%B', quote(paths['B']!))
        .replaceAll('%L', '7')
        .replaceAll('%P', name);
    final run = await Process.run(
      Platform.isWindows ? 'cmd' : 'sh',
      Platform.isWindows ? ['/c', line] : ['-c', line],
      environment: environment,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (run.exitCode != 0) {
      final err = '${run.stderr}'.trim().split('\n');
      final last = err.last.trim();
      return (false, 'exit ${run.exitCode}${last.isEmpty ? '' : ': $last'}');
    }
    final merged = File(paths['A']!).readAsStringSync();
    final missing = [
      for (final w in ['oursentry', 'theirsentry', 'base'])
        if (!merged.contains(w)) w,
    ];
    if (missing.isNotEmpty) {
      return (false, 'the merge lost ${missing.join(', ')}');
    }
    if (merged.contains('\r')) {
      return (false, 'the merge wrote CRLF line endings');
    }
    return (true, 'kept both sides, LF line endings');
  } finally {
    work.deleteSync(recursive: true);
  }
}
