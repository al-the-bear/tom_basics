/// What `.claude/skills/tom_reconcile_code/tom_reconcile_code.sh` does
/// around `buildkit :skill-reconcile-code --json`, as helpers independent
/// of `skill_reconcile_code.dart`, so the command can take over the script
/// whole:
///
/// * [skillReconcileCodePrelude]: the merge drivers registered when
///   missing (the command only refuses, `skill-driver`), the lock safety
///   net, and under the dry run the dirty-work preflight's message;
/// * [skillJsonReconcile]: the agreement check of `_lib/skill_json.py
///   reconcile` — the JSON report against the command's exit code;
/// * [skillReconcileCodeEpilogue]: the script's rendering of the report and
///   its exit code (the summary, the lock commits, the held and failed
///   repositories; a report that does not agree ends with 1; exit 3 hands
///   over to the dirty-work preflight's decision document).
library;

import 'dart:convert';

import 'skill_code_push.dart';
import 'skill_log.dart';
import 'skill_repo_steps.dart';

/// The name of `tom_reconcile_code` in its messages.
const skillReconcileCodeName = 'tom_reconcile_code';

/// The result of [skillJsonReconcile]: the rows `skill_json.py` prints and
/// the checks that failed.
class SkillJsonCheck {
  SkillJsonCheck(this.rows, this.bad);

  /// The TAB-separated rows (REPOS, CHANGED, HELD, FAILED, MSG, EVID, OPT,
  /// BAD), as the script prints them.
  final List<String> rows;

  /// What does not agree; empty when the report agrees.
  final List<String> bad;

  /// `skill_json.py`'s exit code: 0 agrees, 1 does not.
  int get exitCode => bad.isEmpty ? 0 : 1;
}

/// Python's `str()` of a JSON value, as an f-string writes it.
String _pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  final String s => s,
  final num n => '$n',
  _ => jsonEncode(v),
};

/// `one_line`: the value's words joined by one space, `-` when empty.
String _oneLine(Object? v) {
  final words = (v == null ? '' : _pyStr(v))
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty);
  return words.isEmpty ? '-' : words.join(' ');
}

String _row(List<Object?> cells) => cells.map(_oneLine).join('\t');

/// `skill_json.py reconcile <file> <exit code>` on the report's [text]:
/// readable, of `buildkit :skill-reconcile-code`, its `exitCode` the
/// command's [rc], with the `reconcile` lists; exit 0 without a failed
/// repository or an error message; exit 1 naming one of them; exit 3 with
/// `skill-decision` and no change; every `done` repository in
/// `reconcile.changed`.
SkillJsonCheck skillJsonReconcile(String text, int rc) {
  Object? doc;
  try {
    doc = jsonDecode(text);
  } on FormatException catch (e) {
    final why = 'the report is not one JSON document (${e.message})';
    return SkillJsonCheck(
      [
        _row(['BAD', why]),
      ],
      [why],
    );
  }
  if (doc is! Map<String, Object?>) {
    const why = 'the report is not a JSON object';
    return SkillJsonCheck(
      [
        _row(['BAD', why]),
      ],
      [why],
    );
  }
  final bad = <String>[];
  if (doc['command'] != 'buildkit :skill-reconcile-code') {
    bad.add(
      'the report is of `${_pyStr(doc['command'])}`, not of buildkit :skill-reconcile-code',
    );
  }
  if (doc['exitCode'] != rc) {
    bad.add(
      'the report says exit ${_pyStr(doc['exitCode'])}, the command ended with $rc',
    );
  }
  var sec = doc['reconcile'];
  if (sec is! Map<String, Object?>) {
    bad.add('the report has no `reconcile` section');
    sec = <String, Object?>{};
  }
  final lists = <String, List<Map<String, Object?>>>{};
  for (final key in const ['changed', 'held', 'failed']) {
    final value = sec[key];
    if (value is! List) bad.add('`reconcile.$key` is not a list');
    lists[key] = [
      if (value is List)
        for (final x in value)
          if (x is Map<String, Object?>) x,
    ];
  }
  final messages = [
    if (doc['messages'] is List)
      for (final m in doc['messages']! as List)
        if (m is Map<String, Object?>) m,
  ];
  final errors = [
    for (final m in messages)
      if (m['level'] == 'error' || m['level'] == 'refusal') m,
  ];
  final codes = {for (final m in messages) m['code']};
  final done = doc['done'] is List ? doc['done']! as List : const [];
  if (rc == 0) {
    if (lists['failed']!.isNotEmpty) {
      bad.add(
        'exit 0, but ${lists['failed']!.length} repository(ies) are listed as failed',
      );
    }
    if (errors.isNotEmpty) {
      final names = [for (final m in errors) _pyStr(m['code'])]..sort();
      bad.add('exit 0, but the report carries the error ${names.join(', ')}');
    }
  } else if (rc == 1) {
    if (lists['failed']!.isEmpty && errors.isEmpty) {
      bad.add('exit 1, but the report names no failed repository and no error');
    }
  } else if (rc == 3) {
    if (!codes.contains('skill-decision')) {
      bad.add('exit 3, but the report has no `skill-decision` message');
    }
    if (lists['changed']!.isNotEmpty || done.isNotEmpty) {
      bad.add('exit 3 (a decision is needed), but the report lists changes');
    }
  }
  final changedRepos = {for (final x in lists['changed']!) x['repository']};
  for (final d in done) {
    if (d is Map && !changedRepos.contains(d['repository'])) {
      bad.add(
        '`done` names ${_pyStr(d['repository'])}, `reconcile.changed` does not',
      );
    }
  }
  final rows = <String>[
    _row([
      'REPOS',
      sec.containsKey('repositories') ? sec['repositories'] : '-',
    ]),
    for (final x in lists['changed']!)
      _row(['CHANGED', x['repository'], x['what']]),
    for (final x in lists['held']!) _row(['HELD', x['repository'], x['why']]),
    for (final x in lists['failed']!)
      _row(['FAILED', x['repository'], x['why']]),
    for (final m in messages) ..._messageRows(m),
    for (final b in bad) _row(['BAD', b]),
  ];
  return SkillJsonCheck(rows, bad);
}

List<String> _messageRows(Map<String, Object?> m) {
  final repo = m['repository'];
  final code = m['code'];
  final evidence = m['evidence'] is Map ? m['evidence']! as Map : const {};
  return [
    _row([
      'MSG',
      m['level'],
      code,
      repo is Map ? repo['path'] : repo,
      m['finding'],
      m['state'],
    ]),
    for (final e in evidence.entries)
      for (final line in e.value is List ? e.value as List : [e.value])
        _row(['EVID', code, e.key, line]),
    if (m['options'] is List)
      for (final o in m['options']! as List)
        if (o is Map) _row(['OPT', code, o['commandLine'], o['explanation']]),
  ];
}

/// The script's steps before `buildkit :skill-reconcile-code`, after the
/// test-tree guard: a missing merge driver registered (warned; exit 1 when
/// it cannot be), the lock safety net (not on a peer: [lockSafetyNet]
/// false; the driver alone refreshes and commits locks, the rules for pull
/// and reconcile, PR-3), and under the dry run the dirty-work preflight in
/// [dirty] mode. Null to go on, else the exit code.
Future<int?> skillReconcileCodePrelude(
  SkillRepoSteps steps, {
  String dirty = 'ask',
  SkillDirtyPreflight preflight = skillNoDirtyPreflight,
  bool lockSafetyNet = true,
}) async {
  final log = steps.log;
  const skill = skillReconcileCodeName;
  if (!await steps.mergeDriversRegistered()) {
    log.warn(
      "$skill: merge drivers 'generated-newer-wins' / 'pubspec-lock-last-changed' "
      'not registered - registering.',
    );
    if (log.dryRun) {
      log.info('DRY-RUN: tom_register_generated_merge_driver');
    } else if (!await steps.registerGeneratedMergeDriver()) {
      log.error(
        '$skill: could not register the merge drivers - generated-file '
        'conflicts would surface; run .claude/skills/install.sh',
      );
      return 1;
    }
  }
  if (lockSafetyNet) await steps.commitResolvingLocks(skill);
  if (log.dryRun) {
    await preflight(skill, dirty);
  } else if (dirty == 'usual') {
    // The usual rules (the root's repo_skills.md § 2.5): this host's groups
    // are checked first; a group no rule covers stops with the document.
    final pf = await preflight(skill, 'usual');
    if (pf == 3) {
      log.stepDone(
        skill,
        3,
        'decision needed on uncommitted work no usual rule covers',
      );
      return 3;
    }
    if (pf != 0) return 1;
  }
  return null;
}

/// The script's reading of the report [json] of a command that ended with
/// [rc] (its rows checked by [skillJsonReconcile]), written to [log]: the
/// changes, held and failed repositories and messages, then
/// `TOM_SKILL_JSON=<jsonFile>` when [jsonFile] is given, the verdict and
/// the exit code — 1 when the report does not agree, 3 a decision
/// ([preflight] writes its document), 2 refused, 1 failed, else 0.
Future<int> skillReconcileCodeEpilogue(
  SkillRepoSteps steps,
  String json,
  int rc, {
  String? jsonFile,
  List<String> buildkitErr = const [],
  SkillDirtyPreflight preflight = skillNoDirtyPreflight,
}) async {
  final log = steps.log;
  const skill = skillReconcileCodeName;
  final check = skillJsonReconcile(json, rc);
  final r = _readRows(log, check.rows);
  for (final l in buildkitErr) {
    log.err.writeln('    buildkit: $l');
  }
  if (jsonFile != null) log.echo('TOM_SKILL_JSON=$jsonFile');
  if (check.exitCode != 0 || r.bad.isNotEmpty) {
    log.error(
      "$skill: buildkit's report does not agree with how the command ended "
      '(exit $rc) - this run is NOT confirmed:',
    );
    for (final b in r.bad) {
      log.error('    $b');
    }
    if (r.bad.isEmpty) {
      log.error('    the report could not be read (${jsonFile ?? '-'})');
    }
    log.stepDone(
      skill,
      1,
      'the report of buildkit :skill-reconcile-code is not consistent',
    );
    return 1;
  }
  if (rc == 3) {
    final dw = await preflight(skill, 'ask');
    if (dw != 3) {
      log.warn(
        '$skill: buildkit stopped for uncommitted work, the scan after it found none - run again',
      );
    }
    log.stepDone(
      skill,
      3,
      'decision needed on uncommitted work - nothing changed',
    );
    return 3;
  }
  if (rc == 2) {
    log.stepDone(skill, 2, 'buildkit refused the run (see above)');
    return 2;
  }
  log.step(
    '$skill: ${r.repos} repositories; ${r.changed} change(s), '
    '${r.held.length} held, ${r.failed.length} failed',
  );
  steps.lockCommitsReport(skill);
  if (r.changed == 0) log.info('  nothing to take in or push');
  if (r.held.isNotEmpty) {
    log.warn('  held (uncommitted work left in place, never committed):');
    for (final h in r.held) {
      log.warn('    $h');
    }
  }
  if (rc != 0) {
    for (final f in r.failed) {
      log.error('    FAILED $f');
    }
    log.stepDone(
      skill,
      1,
      r.failed.isNotEmpty
          ? '${r.failed.length} repository(ies) failed'
          : 'buildkit stopped the run (see above)',
    );
    return 1;
  }
  log.stepDone(skill, 0, '${r.changed} change(s)');
  return 0;
}

/// The script's `while read tag a b c d e` over the rows.
({
  int repos,
  int changed,
  List<String> held,
  List<String> failed,
  List<String> bad,
})
_readRows(SkillLog log, List<String> rows) {
  var repos = 0;
  var changed = 0;
  final held = <String>[];
  final failed = <String>[];
  final bad = <String>[];
  for (final line in rows) {
    final f = line.split('\t');
    String at(int i) => i < f.length ? f[i] : '';
    switch (at(0)) {
      case 'REPOS':
        repos = int.tryParse(at(1)) ?? repos;
      case 'CHANGED':
        changed++;
        log.info('  ${at(1)}: ${at(2)}');
      case 'HELD':
        held.add('${at(1)}: ${at(2)}');
        log.warn('  ${at(1)}: held - ${at(2)}');
      case 'FAILED':
        failed.add('${at(1)}: ${at(2)}');
        log.error('  ${at(1)}: ${at(2)}');
      case 'MSG':
        if (at(2) == 'skill-held') break;
        final where = at(3) != '-' ? ' ${at(3)}:' : '';
        final text = '  [${at(2)}]$where ${at(4)}';
        at(1) == 'warning' ? log.warn(text) : log.error(text);
        if (at(5) != '-') log.info('      ${at(5)}');
      case 'EVID':
        if (at(1) != 'skill-held') log.info('      ${at(2)}: ${at(3)}');
      case 'OPT':
        log.info('      option: ${at(2)}');
      case 'BAD':
        bad.add(at(1));
    }
  }
  return (repos: repos, changed: changed, held: held, failed: failed, bad: bad);
}
