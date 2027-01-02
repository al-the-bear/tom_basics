/// The decisions behind `buildkit :skill-stash-triage`, without git: the port
/// of the pure parts of `.claude/skills/_lib/stash_triage_lib.sh` (the two
/// axes, the drop rule, the patch names) and the row layout of
/// `tom_stash_triage.sh`.
///
/// A stash gets two independent judgements. CLASS (does it still apply?):
/// `already-upstream` (the patch reverse-applies and does not forward-apply:
/// nothing would be lost), `applies-cleanly` (work this tree does not have),
/// `conflicts` (neither direction applies) and `empty` (no diff at all).
/// CONTENT (what is in it?): `trail-only`, `generated-only`,
/// `whitespace-only`, `format-only`, `substantive`, or `unknown` when the
/// stash names no files (what an untracked-only stash looks like). A stash is
/// disposable when either axis alone says it carries nothing; `unknown` never
/// does.
library;

/// The class of a stash whose patch is empty.
const stashClassEmpty = 'empty';

/// The class of a stash whose change is already in the tree.
const stashClassUpstream = 'already-upstream';

/// The class of a stash carrying work the tree does not have.
const stashClassClean = 'applies-cleanly';

/// The class of a stash that applies in neither direction.
const stashClassConflicts = 'conflicts';

/// The machine-local `_ai` churn (`TST_TRAIL_RE`).
final stashTrailPattern = RegExp(
  r'live-trail\.md|/history/|\.anthropic\.|\.copilot\.|^trail/|'
  r'extension_config|tool_timings|session-todo',
);

/// The files a tool writes (`TST_GENERATED_RE`).
final stashGeneratedPattern = RegExp(
  r'\.versioner\.dart|\.reflection\.dart|tom_build_state\.json|'
  r'pubspec\.lock|\.g\.dart|\.freezed\.dart|/build/|testlog/|\.b\.dart',
);

/// The class of a stash (`_tst_classify`) from whether its patch is empty and
/// whether it applies [forward] and in [reverse]. Both directions are asked
/// before anything is decided; `already-upstream` needs reverse to apply AND
/// forward to fail.
String stashClassify({
  required bool empty,
  required bool forward,
  required bool reverse,
}) {
  if (empty) return stashClassEmpty;
  if (reverse && !forward) return stashClassUpstream;
  if (forward) return stashClassClean;
  return stashClassConflicts;
}

/// Whether dropping a stash of [stashClass] destroys nothing
/// (`_tst_droppable`): only `already-upstream` and `empty`.
bool stashDroppable(String stashClass) =>
    stashClass == stashClassUpstream || stashClass == stashClassEmpty;

/// Whether dropping a stash destroys nothing (`_tst_disposable`): its class
/// is droppable, or its content is of a kind nobody authored. Neither axis
/// overrides the other's refusal; `unknown` never passes.
bool stashDisposable(String stashClass, String substance) {
  if (stashDroppable(stashClass)) return true;
  return const {
    'trail-only',
    'generated-only',
    'whitespace-only',
    'format-only',
  }.contains(substance);
}

/// The content judgement a stash's file names alone settle (the first steps
/// of `_tst_substance`): `unknown` for no file, `trail-only`,
/// `generated-only` (generated, or trail and generated mixed), else null —
/// the patch has to be read.
String? stashSubstanceByName(List<String> files) {
  final named = [
    for (final f in files)
      if (f.isNotEmpty) f,
  ];
  if (named.isEmpty) return 'unknown';
  if (named.every(stashTrailPattern.hasMatch)) return 'trail-only';
  if (named.every(stashGeneratedPattern.hasMatch)) return 'generated-only';
  if (named.every(
    (f) => stashTrailPattern.hasMatch(f) || stashGeneratedPattern.hasMatch(f),
  )) {
    return 'generated-only';
  }
  return null;
}

/// Whether a `git stash show --name-status` listing qualifies for the
/// format-only measurement: every line a `.dart` file modified on both sides
/// (`M`), and at least one line.
bool stashFormatCandidate(String nameStatus) {
  if (nameStatus.isEmpty) return false;
  final line = RegExp(r'^M\t.*\.dart$');
  return nameStatus.split('\n').every(line.hasMatch);
}

/// The file stem of an exported patch (`_tst_patch_name`):
/// `<host>__<label>__<date digits or nodate>__stash<index>`.
String stashPatchName(String host, String label, int index, String date) {
  final safeLabel = label
      .replaceAll(RegExp('[/ ]'), '_')
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '');
  final safeDate = date.replaceAll(RegExp('[^0-9]'), '');
  return '${host}__${safeLabel}__${safeDate.isEmpty ? 'nodate' : safeDate}'
      '__stash$index';
}

/// The label a repository is listed under: its path below [ws] (`.` for the
/// root itself, the folder name for one outside it), shortened to its last
/// two segments when longer than 30 characters.
String stashLabel(String repo, String ws) {
  var label = repo.startsWith('$ws/') ? repo.substring(ws.length + 1) : repo;
  if (label == repo) label = _basename(repo);
  if (repo == ws) label = '.';
  if (label.length > 30) {
    final parts = label.split('/');
    if (parts.length >= 2) {
      label = '.../${parts[parts.length - 2]}/${parts.last}';
    }
  }
  return label;
}

/// `basename` of a path: its last segment, trailing slashes ignored.
String _basename(String path) {
  var s = path;
  while (s.length > 1 && s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  final i = s.lastIndexOf('/');
  return i < 0 || s == '/' ? s : s.substring(i + 1);
}

/// The first [n] characters of [s].
String stashCut(String s, int n) {
  final runes = s.runes.toList();
  return runes.length <= n ? s : String.fromCharCodes(runes.take(n));
}

/// The header line of the report (after its leading empty line).
String stashHeaderRow() =>
    stashRow('REPO', 'STASH', 'DATE', 'CLASS', 'CONTENT', 'FILES');

/// One row of the report, as `printf '  %-38s %-6s %-11s %-17s %-15s %s'`.
String stashRow(
  String label,
  String sha,
  String date,
  String stashClass,
  String substance,
  String files,
) =>
    '  ${label.padRight(38)} ${sha.padRight(6)} ${date.padRight(11)} '
    '${stashClass.padRight(17)} ${substance.padRight(15)} $files';

/// A line under a row, as `printf '  %-42s %s' "" <text>`.
String stashSubRow(String text) => '  ${''.padRight(42)} $text';

/// The stash-list row `<sha>\t<date>\t<subject>` split as the skill splits
/// it: the sha before the first tab, the date before the second, the rest the
/// subject.
({String sha, String date, String subject}) stashSplitRow(String row) {
  final t1 = row.indexOf('\t');
  final sha = t1 < 0 ? row : row.substring(0, t1);
  final rest = t1 < 0 ? row : row.substring(t1 + 1);
  final t2 = rest.indexOf('\t');
  return (
    sha: sha,
    date: t2 < 0 ? rest : rest.substring(0, t2),
    subject: t2 < 0 ? rest : rest.substring(t2 + 1),
  );
}

/// Whether a stash made with [subject] belongs to the worktree on [branch]
/// (`WIP on <branch>:` or `On <branch>:`).
bool stashSubjectOnBranch(String subject, String branch) =>
    subject.startsWith('WIP on $branch:') || subject.startsWith('On $branch:');

/// The counts of one run.
class StashTally {
  int total = 0;
  int upstream = 0;
  int clean = 0;
  int conflicts = 0;
  int empty = 0;
  int disposable = 0;
  int dropped = 0;
  int errors = 0;

  /// The stashes that hold content.
  int get held => total - disposable;

  /// Counts one judged stash.
  void count(String stashClass, String substance) {
    total++;
    if (stashDisposable(stashClass, substance)) disposable++;
    switch (stashClass) {
      case stashClassUpstream:
        upstream++;
      case stashClassClean:
        clean++;
      case stashClassConflicts:
        conflicts++;
      case stashClassEmpty:
        empty++;
    }
  }
}
