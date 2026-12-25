/// What `buildkit :skill-fleet-status` asks each host (build_tom 04_wst2):
/// the probe rows (REPO, RUNBRANCH, OLDTREE, PROBED, and VIA, NOROOT,
/// NOSKILL, PROBEFAILED) of the host's own repos.yaml, plus a REPO row per
/// repo-based quest of `_ai` the host has checked out.
///
/// A peer gets the probe as a script on stdin, as the skill sent it: the
/// assignments, [fleetProbeQuestsScript] (status_probe_quests.sh) and
/// [fleetProbeBuildkitScript] (status_probe_buildkit.sh, which runs that
/// host's `buildkit :skill-status --rows`). Nothing but the peer's buildkit
/// has to be on it. The host the run is on is probed in-process
/// ([fleetLocalProbe]): its buildkit is this one, so `:skill-status` is
/// [SkillStatusRun] itself, and the quests are read by [fleetQuestRows].
///
/// [fleetAiQuests] is the port of `each_ai_quest --all` with
/// `ai_quests.py rows` (the repo-based quests of an `_ai`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../ws/ws_common.dart';
import '../ai/ai_quests.dart' show AiQuest, aiQuestRegistry;
import '../skill_common.dart';
import '../skill_repos.dart';
import '../skill_status.dart';

/// The quest part of the probe a peer is sent (status_probe_quests.sh,
/// verbatim in behaviour): one REPO row of kind `quest` per checkout of
/// `TFS_QUESTS` present under `TFS_ROOT`, every field set (`-` for a value
/// git cannot give). Read-only, except `git fetch`.
const fleetProbeQuestsScript = r'''
# status_probe_quests.sh (buildkit :skill-fleet-status): the repo-based quests of _ai.
if [ -n "${TFS_QUESTS:-}" ] && [ -n "${TFS_ROOT:-}" ] && cd "$TFS_ROOT" 2>/dev/null; then
  _tfq_seen="|"
  while IFS='|' read -r _tfq_rel _tfq_branch _tfq_bare; do
    [ -n "$_tfq_rel" ] && [ -e "$_tfq_rel/.git" ] || continue
    if [ "$_tfq_bare" = "-" ]; then
      git -C "$_tfq_rel" fetch -q origin 2>/dev/null &
    else
      case "$_tfq_seen" in *"|$_tfq_bare|"*) continue ;; esac
      _tfq_seen="$_tfq_seen$_tfq_bare|"
      git --git-dir="$_tfq_bare" fetch -q origin 2>/dev/null &
    fi
  done <<EOF_TFQ
$TFS_QUESTS
EOF_TFQ
  wait
  while IFS='|' read -r _tfq_rel _tfq_branch _tfq_bare; do
    [ -n "$_tfq_rel" ] && [ -e "$_tfq_rel/.git" ] || continue
    _tfq_head="$(git -C "$_tfq_rel" log -1 --pretty=%h 2>/dev/null)"
    _tfq_dirty="$(git -C "$_tfq_rel" status --porcelain 2>/dev/null | grep -c .)"
    _tfq_sync="$(git -C "$_tfq_rel" reflog --date=unix --format=%gd:%gs HEAD 2>/dev/null | grep -E ':(pull|merge|rebase|clone|reset)' | head -1 | sed -n 's/^HEAD@{\([0-9]*\)}.*/\1/p')"
    if ! git -C "$_tfq_rel" rev-parse -q --verify "refs/remotes/origin/$_tfq_branch" >/dev/null 2>&1; then
      printf 'REPO\t%s\tquest\tnobranch\t%s\t-\t-\t-\t-\t%s\t%s\n' "$_tfq_rel" "${_tfq_head:--}" "${_tfq_dirty:-0}" "${_tfq_sync:--}"
      continue
    fi
    printf 'REPO\t%s\tquest\tok\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_tfq_rel" "${_tfq_head:--}" \
      "$(git -C "$_tfq_rel" rev-list --count "HEAD..origin/$_tfq_branch" 2>/dev/null || echo -)" \
      "$(git -C "$_tfq_rel" log --reverse --pretty=%ct "HEAD..origin/$_tfq_branch" 2>/dev/null | head -1 | grep . || echo -)" \
      "$(git -C "$_tfq_rel" rev-list --count "origin/$_tfq_branch..HEAD" 2>/dev/null || echo -)" \
      "$(git -C "$_tfq_rel" log --reverse --pretty=%ct "origin/$_tfq_branch..HEAD" 2>/dev/null | head -1 | grep . || echo -)" \
      "${_tfq_dirty:-0}" "${_tfq_sync:--}"
  done <<EOF_TFQ
$TFS_QUESTS
EOF_TFQ
  cd / 2>/dev/null
fi
''';

/// The buildkit part of the probe a peer is sent (status_probe_buildkit.sh,
/// verbatim in behaviour): `VIA buildkit` and the rows of that host's
/// `buildkit :skill-status --rows`; `NOROOT` without a tree at `TFS_ROOT`;
/// `NOSKILL <what was found>` when its buildkit has no :skill-status;
/// `PROBEFAILED <exit> <message>` when buildkit refused the tree.
const fleetProbeBuildkitScript = r'''
# status_probe_buildkit.sh (buildkit :skill-fleet-status): buildkit :skill-status --rows.
if [ -z "${TFS_ROOT:-}" ] || ! cd "$TFS_ROOT" 2>/dev/null; then
  printf 'NOROOT\n'
  exit 0
fi
_tfs_found="no buildkit on this host"
for _tfs_bk in "${TFS_BK:-}" "$(command -v buildkit 2>/dev/null)"; do
  [ -n "$_tfs_bk" ] && [ -x "$_tfs_bk" ] || continue
  if "$_tfs_bk" help skill-json </dev/null >/dev/null 2>&1; then
    printf 'VIA\tbuildkit\n'
    _tfs_out="$(TOM_REPOS_HOST="${TFS_HOST:-}" "$_tfs_bk" :skill-status --rows </dev/null 2>&1)"; _tfs_rc=$?
    if [ "$_tfs_rc" -eq 0 ]; then
      printf '%s\n' "$_tfs_out"
    else
      printf 'PROBEFAILED\t%s\t%s\n' "$_tfs_rc" "$(printf '%s\n' "$_tfs_out" | grep -A1 -m1 '\[[a-z]*-[a-z-]*\]' | tr '\n' ' ' | sed 's/  */ /g')"
    fi
    exit 0
  fi
  _tfs_found="$_tfs_bk ($("$_tfs_bk" --version </dev/null 2>/dev/null | head -1 | cut -d' ' -f1-2 | tr -d '\r'))"
  break
done
printf 'NOSKILL\t%s\n' "$_tfs_found"
exit 0
''';

/// [value] quoted for bash (single quotes; what `printf %q` gives bash to
/// read back).
String fleetShellQuote(String value) => "'${value.replaceAll("'", r"'\''")}'";

/// The probe script a peer is sent on stdin: the assignments (`TFS_ROOT`,
/// `TFS_QUESTS`, `TFS_HOST`, `TFS_BK`, `TFS_OLD_DU_SECONDS` when set), then
/// [fleetProbeQuestsScript] and [fleetProbeBuildkitScript].
String fleetProbeScript({
  required String root,
  required String quests,
  required String host,
  required String buildkit,
  String? oldTreeSeconds,
}) {
  final b = StringBuffer()
    ..writeln('TFS_ROOT=${fleetShellQuote(root)}')
    ..writeln('TFS_QUESTS=${fleetShellQuote(quests)}')
    ..writeln('TFS_HOST=${fleetShellQuote(host)}')
    ..writeln('TFS_BK=${fleetShellQuote(buildkit)}');
  if (oldTreeSeconds != null && oldTreeSeconds.isNotEmpty) {
    b
      ..writeln('TFS_OLD_DU_SECONDS=${fleetShellQuote(oldTreeSeconds)}')
      ..writeln('export TFS_OLD_DU_SECONDS');
  }
  b
    ..write(fleetProbeQuestsScript)
    ..write(fleetProbeBuildkitScript);
  return '$b';
}

/// One repo-based quest of an `_ai` (a row of `ai_quests.py rows`).
typedef FleetAiQuest = AiQuest;

/// The valid repo-based quests of the `_ai` at [ai], sorted by id
/// (`ai_quests.py registry`, the ai area's port); problems are left out, as
/// `each_ai_quest` leaves ai_quests.py's stderr.
List<FleetAiQuest> fleetAiQuestRegistry(String ai) =>
    aiQuestRegistry(ai).quests;

/// The `_ai` clone of the root [root] for [host]: the first `kind: ai`
/// agent-state entry of repos.yaml that is no link (`each_ai_clone | head
/// -1`), absolute; null when there is none or it is not cloned.
String? fleetAiClone(String root, String host) {
  final manifest = p.join(root, kReposManifestFile);
  if (!File(manifest).existsSync()) return null;
  try {
    final rows = SkillReposQuery(
      manifestFile: manifest,
      root: root,
      host: host,
    ).run('ai-rows');
    for (final row in rows) {
      final f = row.split('\t');
      if (f.length > 1 && f[1].isNotEmpty) continue;
      final ai = p.join(root, f[0]);
      return FileSystemEntity.typeSync(p.join(ai, '.git')) ==
              FileSystemEntityType.notFound
          ? null
          : ai;
    }
  } on Object {
    return null;
  }
  return null;
}

/// `TFS_QUESTS`: `<rel>|<branch>|<bare rel or ->` per repo-based quest of
/// the root's `_ai` (`_tfs_quests`; `<rel>` relative to [root]), one per
/// line; empty when there is none.
String fleetAiQuests(String root, String host) {
  final ai = fleetAiClone(root, host);
  if (ai == null) return '';
  String rel(String abs) =>
      abs.startsWith('$root/') ? abs.substring(root.length + 1) : abs;
  return [
    for (final q in fleetAiQuestRegistry(ai))
      '${rel('$ai/${q.path}')}|${q.branch}|'
          '${q.bare == '-' ? '-' : rel('$ai/${q.bare}')}',
  ].join('\n');
}

/// The quest rows of the probe (status_probe_quests.sh) for the root
/// [root], run here: one REPO row of kind `quest` per checkout of [quests]
/// present, after one fetch per bare clone and per single-quest clone.
Future<List<String>> fleetQuestRows(
  String root,
  String quests, {
  Map<String, String>? environment,
}) async {
  if (quests.isEmpty || !Directory(root).existsSync()) return const [];
  final rows = [
    for (final line in quests.split('\n'))
      if (line.isNotEmpty) line.split('|'),
  ];
  bool present(List<String> r) =>
      r[0].isNotEmpty &&
      FileSystemEntity.typeSync(p.join(root, r[0], '.git')) !=
          FileSystemEntityType.notFound;
  final seen = <String>{};
  final fetches = <Future<void>>[];
  for (final r in rows.where(present)) {
    final bare = r.length > 2 ? r[2] : '';
    if (bare == '-') {
      fetches.add(
        WsGit(p.join(root, r[0]), environment).run(['fetch', '-q', 'origin']),
      );
    } else if (seen.add(bare)) {
      fetches.add(
        WsGit(
          root,
          environment,
        ).run(['--git-dir=$bare', 'fetch', '-q', 'origin']),
      );
    }
  }
  await Future.wait(fetches);
  final out = <String>[];
  for (final r in rows.where(present)) {
    out.add(await _questRow(root, r[0], r.length > 1 ? r[1] : '', environment));
  }
  return out;
}

Future<String> _questRow(
  String root,
  String rel,
  String branch,
  Map<String, String>? env,
) async {
  final g = WsGit(p.join(root, rel), env);
  String dash(String v) => v.isEmpty ? '-' : v;
  final head = dash(await g.out(['log', '-1', '--pretty=%h']));
  final dirty = (await g.out([
    'status',
    '--porcelain',
  ])).split('\n').where((l) => l.isNotEmpty).length;
  var sync = '-';
  final reflog = await g.out([
    'reflog',
    '--date=unix',
    '--format=%gd:%gs',
    'HEAD',
  ]);
  for (final line in reflog.split('\n')) {
    if (!RegExp(r':(pull|merge|rebase|clone|reset)').hasMatch(line)) continue;
    sync = dash(RegExp(r'^HEAD@\{([0-9]*)\}').firstMatch(line)?.group(1) ?? '');
    break;
  }
  final remote = 'origin/$branch';
  if (!await g.ok(['rev-parse', '-q', '--verify', 'refs/remotes/$remote'])) {
    return [
      'REPO', rel, 'quest', 'nobranch', head, '-', '-', '-', '-', '$dirty', //
      sync,
    ].join('\t');
  }
  Future<String> count(String range) async {
    final r = await g.run(['rev-list', '--count', range]);
    return r.exitCode == 0 ? dash('${r.stdout}'.trim()) : '-';
  }

  Future<String> oldest(String range) async {
    final first = (await g.out([
      'log',
      '--reverse',
      '--pretty=%ct',
      range,
    ])).split('\n').first;
    return dash(first);
  }

  return [
    'REPO',
    rel,
    'quest',
    'ok',
    head,
    await count('HEAD..$remote'),
    await oldest('HEAD..$remote'),
    await count('$remote..HEAD'),
    await oldest('$remote..HEAD'),
    '$dirty',
    sync,
  ].join('\t');
}

/// The probe of the host the run is on, in-process: the quest rows, then
/// `VIA buildkit` and the rows of [SkillStatusRun] for [root] as [host]
/// (what status_probe_buildkit.sh prints from `buildkit :skill-status
/// --rows`); `NOROOT` without a tree at [root]; `PROBEFAILED`, the exit
/// code and the refusal's head line and first line, when repos.yaml is
/// refused.
Future<String> fleetLocalProbe({
  required String root,
  required String host,
  required String quests,
  Map<String, String>? environment,
  int oldTreeSeconds = 45,
  DateTime? now,
}) async {
  final out = StringBuffer();
  for (final r in await fleetQuestRows(
    root,
    quests,
    environment: environment,
  )) {
    out.writeln(r);
  }
  if (root.isEmpty || !Directory(root).existsSync()) {
    out.writeln('NOROOT');
    return '$out';
  }
  out.writeln('VIA\tbuildkit');
  final refusal = StringBuffer();
  final found = await skillDiscover(
    args: CliArgs(root: root),
    command: ':skill-status',
    given: const [],
    json: false,
    sink: refusal,
    started: now ?? DateTime.now(),
  );
  if (found.refused != null) {
    out.writeln(
      'PROBEFAILED\t${found.refused!.exitCode}\t${_refusalHead('$refusal')}',
    );
    return '$out';
  }
  var set = found.set!;
  if (set.host != host) {
    set = RepoSet.load(
      root: set.root,
      manifestPath: set.manifestPath,
      host: host,
    );
  }
  final run = SkillStatusRun(
    set: set,
    now: now,
    gitEnvironment: environment,
    oldTreeSeconds: oldTreeSeconds,
  );
  await run.run();
  out.writeln(run.rows().join('\n'));
  return '$out';
}

/// The refusal's head line (`... [ws-manifest]`) and the line after it,
/// joined with one space each (`grep -A1 -m1 '\[[a-z]*-[a-z-]*\]' | tr '\n'
/// ' ' | sed 's/  */ /g'`).
String _refusalHead(String text) {
  final lines = text.split('\n');
  final i = lines.indexWhere((l) => RegExp(r'\[[a-z]*-[a-z-]*\]').hasMatch(l));
  if (i < 0) return '';
  final taken = lines.sublist(i, i + 2 > lines.length ? lines.length : i + 2);
  return '${taken.join(' ')} '.replaceAll(RegExp(' +'), ' ');
}
