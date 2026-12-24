/// `tom_dirty_work --apply-group` and `--apply`: one group carried out on
/// this host after its fingerprint check, and the answers of a decision
/// document carried out on every host it names.
library;

import 'dart:convert';
import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../code/skill_git.dart';
import '../code/skill_log.dart';
import '../../ws/ws_common.dart';
import '../skill_common.dart';
import 'dirty_doc.dart';
import 'dirty_scan.dart';

/// What `--apply-group` answers: its exit code and its `APPLIED` line.
typedef DwApplied = ({int exit, String line});

DwApplied _applied(int exit, String result, String detail) =>
    (exit: exit, line: 'APPLIED\t$result\t$detail');

/// One group to carry out on this host.
class DwGroupAction {
  /// The group [group] of the repository [disp] under the root labelled
  /// [label], expected at [fingerprint]; [action] `commit` or `stash`;
  /// [message64] the commit message in base64 (empty: the default).
  const DwGroupAction({
    required this.label,
    required this.disp,
    required this.group,
    required this.fingerprint,
    required this.action,
    this.message64 = '',
  });
  final String label;
  final String disp;
  final String group;
  final String fingerprint;
  final String action;
  final String message64;
}

/// `--apply-group` (`<root> <repo> <group> <fingerprint> <commit|stash>`,
/// then an optional `<message-base64>`) on the set [set]: exit 0 done, 1 failed (the
/// repository is not on this host, git failed), 2 an unknown action, 4
/// refused (the group is empty or changed since the scan, or a secret-like
/// group asked to be committed). [host] names this host in the messages,
/// [at] is the date written into them.
Future<DwApplied> dwApplyGroup(
  RepoSet set,
  DwGroupAction a, {
  required String host,
  required SkillLog log,
  DwClassifier classifier = const DwClassifier(),
  Map<String, String>? env,
  DateTime? at,
}) async {
  final abs = await dwResolveRepo(set, a.label, a.disp, env: env);
  if (abs == null) {
    return _applied(
      1,
      'failed',
      '${a.label}/${a.disp} ${a.group}: repo not on this host',
    );
  }
  final content = await skillContentPorcelain(WsGit(abs, env));
  final groups = await dwClassify(set.root, abs, content, classifier);
  final files = groups[a.group] ?? const <DwFile>[];
  if (files.isEmpty) {
    return _applied(
      4,
      'refused',
      '${a.disp} ${a.group}: nothing uncommitted in this group any more',
    );
  }
  final have = await skillFingerprint(WsGit(abs, env), dwGroupText(files));
  if (have != a.fingerprint) {
    return _applied(
      4,
      'refused',
      '${a.disp} ${a.group}: changed since the scan (fingerprint '
          '${a.fingerprint}, now $have) — scan again',
    );
  }
  final porcelain = [for (final f in files) f.line];
  final iso = skillIsoDate(at);
  return switch (a.action) {
    'commit' => _commit(set, a, abs, porcelain, host, iso, log, env),
    'stash' => _stash(a, abs, porcelain, host, iso, log, env),
    _ => Future.value(
      _applied(2, 'failed', '${a.disp} ${a.group}: unknown action ${a.action}'),
    ),
  };
}

String _decode64(String s) {
  if (s.isEmpty) return '';
  try {
    return utf8.decode(base64.decode(s), allowMalformed: true);
  } on FormatException {
    return '';
  }
}

Future<DwApplied> _commit(
  RepoSet set,
  DwGroupAction a,
  String abs,
  List<String> porcelain,
  String host,
  String iso,
  SkillLog log,
  Map<String, String>? env,
) async {
  if (a.group == 'secret') {
    return _applied(
      4,
      'refused',
      '${a.disp} ${a.group}: secret-like paths are never committed',
    );
  }
  var msg = _decode64(a.message64);
  if (msg.isEmpty) {
    msg =
        'chore: commit uncommitted ${a.group} files in ${a.disp} on $host '
        '(decided via tom_dirty_work, $iso)';
  }
  final git = SkillGit(log, environment: env, root: set.root);
  if (await git.commitPaths(abs, msg, porcelain)) {
    final sha = await WsGit(abs, env).out(['rev-parse', '--short', 'HEAD']);
    return _applied(
      0,
      'ok',
      '${a.disp} ${a.group}: committed ${porcelain.length} path(s) as $sha',
    );
  }
  return _applied(1, 'failed', '${a.disp} ${a.group}: commit failed');
}

Future<DwApplied> _stash(
  DwGroupAction a,
  String abs,
  List<String> porcelain,
  String host,
  String iso,
  SkillLog log,
  Map<String, String>? env,
) async {
  final paths = skillPorcelainAllPaths(porcelain);
  final n = porcelain.length;
  final smsg = 'tom_dirty_work: ${a.group} in ${a.disp} on $host at $iso';
  if (log.dryRun) {
    return _applied(
      0,
      'ok',
      '${a.disp} ${a.group}: DRY-RUN would stash $n path(s)',
    );
  }
  final r = await WsGit(abs, env).run([
    'stash',
    'push',
    '--include-untracked',
    '-q',
    '-m',
    smsg,
    '--',
    ...paths,
  ]);
  if (r.exitCode == 0) {
    return _applied(
      0,
      'ok',
      '${a.disp} ${a.group}: stashed $n path(s) as "$smsg"',
    );
  }
  final text = '${r.stderr}';
  if (text.trim().isNotEmpty) {
    log.err.write(text.endsWith('\n') ? text : '$text\n');
  }
  return _applied(1, 'failed', '${a.disp} ${a.group}: stash failed');
}

/// One host of the fleet setup as `--apply` reaches it.
typedef DwFleetHost = ({String id, String ssh, String root, String shell});

/// Runs `tom_dirty_work <args>` on another host; its exit code and its
/// output (stdout and stderr together, `2>&1`).
typedef DwRemoteRun =
    Future<({int exit, String out})> Function(
      DwFleetHost host,
      List<String> args,
    );

/// Runs `--apply-group` on this host, in-process; its exit code and its
/// output.
typedef DwLocalApply =
    Future<({int exit, String out})> Function(DwGroupAction action);

/// The result of one row of the plan: question id, host, repository,
/// group, action, result, detail.
typedef DwResult = List<String>;

/// The last `APPLIED` line of [out]: (result, detail), or null.
(String, String)? dwAppliedOf(String out) {
  String? last;
  for (final l in out.split('\n')) {
    if (l.startsWith('APPLIED')) last = l;
  }
  if (last == null) return null;
  final f = last.split('\t');
  final res = f.length > 1 ? f[1] : '';
  if (res.isEmpty) return null;
  return (res, f.length > 2 ? f.sublist(2).join('\t') : '');
}

String _lastLine(String out) {
  final lines = out.split('\n');
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines.isEmpty ? '' : lines.last;
}

/// Carries out the [plan] (`--apply`'s loop): `leave` is recorded; every
/// other action runs on its host — this host ([me]) in-process through
/// [local], another one of [hosts] through [remote]. Answers the results
/// rows and the exit code (1 when one was refused or failed), logging each
/// action on [log].
Future<({List<DwResult> results, int exit, int acted})> dwApplyPlan(
  List<DwPlanRow> plan, {
  required String me,
  required List<DwFleetHost> hosts,
  required DwLocalApply local,
  required DwRemoteRun remote,
  required SkillLog log,
  String Function(String root)? remoteRoot,
}) async {
  final results = <DwResult>[];
  var rcAll = 0;
  var acted = 0;
  for (final row in plan) {
    if (row.host.isEmpty) continue;
    if (row.action == 'leave') {
      results.add([
        row.qid,
        row.host,
        row.repo,
        row.group,
        'leave',
        'ok',
        'left in the working tree',
      ]);
      continue;
    }
    acted += 1;
    final dest = hosts.where((h) => h.id == row.host).firstOrNull;
    if (row.host != me && dest == null) {
      results.add([
        row.qid,
        row.host,
        row.repo,
        row.group,
        row.action,
        'failed',
        'host not in the fleet registry',
      ]);
      rcAll = 1;
      continue;
    }
    log.info('  ${row.host}: ${row.action} ${row.group} in ${row.repo}');
    final action = DwGroupAction(
      label: row.root,
      disp: row.repo,
      group: row.group,
      fingerprint: row.fingerprint,
      action: row.action,
      message64: row.message64,
    );
    final ran = row.host == me
        ? await local(action)
        : await remote((
            id: dest!.id,
            ssh: dest.ssh,
            root: remoteRoot == null ? dest.root : remoteRoot(dest.root),
            shell: dest.shell,
          ), dwApplyGroupArgs(action, dryRun: log.dryRun));
    var applied = dwAppliedOf(ran.out);
    applied ??= (
      'failed',
      'no result from the host (exit ${ran.exit}): ${_lastLine(ran.out)}',
    );
    if (applied.$1 != 'ok') rcAll = 1;
    results.add([
      row.qid,
      row.host,
      row.repo,
      row.group,
      row.action,
      applied.$1,
      applied.$2,
    ]);
    log.info('    → ${applied.$1}: ${applied.$2}');
  }
  return (results: results, exit: rcAll, acted: acted);
}

/// The arguments of `tom_dirty_work --apply-group` for [a] on another host.
List<String> dwApplyGroupArgs(DwGroupAction a, {bool dryRun = false}) => [
  if (dryRun) '--dry-run',
  '--apply-group',
  a.label,
  a.disp,
  a.group,
  a.fingerprint,
  a.action,
  a.message64,
];

/// The default [DwRemoteRun]: `_fr_run_on_host` for a peer — `ssh` with the
/// fleet's options to the host's destination, `cd` into its root and the
/// skill run there with `TOM_FR_FLEET_RUN=1` (inside the Git-Bash launcher
/// on a `gitbash` host). Each argument is single-quoted.
Future<({int exit, String out})> dwSshRun(
  DwFleetHost host,
  List<String> args,
) async {
  String q(String s) => "'${s.replaceAll("'", r"'\''")}'";
  final script = '${host.root}/.claude/skills/tom_dirty_work/tom_dirty_work.sh';
  final inner =
      "cd '${host.root}' && TOM_FR_FLEET_RUN=1 bash '$script' "
      '${args.map(q).join(' ')}';
  final remote = host.shell == 'gitbash'
      ? '& "C:\\Program Files\\Git\\bin\\bash.exe" -lc "$inner"'
      : inner;
  try {
    final r = await Process.run(
      'ssh',
      [
        '-n',
        '-o',
        'BatchMode=yes',
        '-o',
        'ConnectTimeout=10',
        '-o',
        'StrictHostKeyChecking=accept-new',
        '-o',
        'ServerAliveInterval=30',
        '-o',
        'ServerAliveCountMax=4',
        host.ssh,
        remote,
      ],
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
      stderrEncoding: const Utf8Codec(allowMalformed: true),
    );
    return (exit: r.exitCode, out: '${r.stdout}${r.stderr}');
  } on ProcessException catch (e) {
    return (exit: 127, out: 'ssh: ${e.message}\n');
  }
}
