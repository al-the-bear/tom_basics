/// The decision document for uncommitted work: the port of
/// `.claude/skills/_lib/dirty_work.py` (todo reconcilework1). A skill that
/// meets uncommitted work it did not make stops and hands the user ONE
/// document covering every host; this library writes it ([dwRender]), reads
/// the answers back ([dwPlan]) and appends what `--apply` did ([dwRecord]).
///
/// The questions use the review syntax the extension's question tools read
/// (tomAi_mdQuestions / tomAi_mdSetAnswer): `> **❓ ID — topic:** text`,
/// options `> - (a) ...` with the recommended one bold, `*Recommendation:*`
/// and `> **Answer:**`. Each block is followed by an HTML comment with the
/// machine keys (host, root, repo, group, fingerprint, recommendation,
/// message) so the answers are matched by id, never by position.
///
/// What is new against the Python renderer (DP-part-hygiene-2): scan rows
/// that carry the kind columns (dirty_scan.dart) name each generated file's
/// kind, writing step and freshness in its group's table, and a generated
/// group every file of which the freshness check confirms is offered
/// "commit as generated": option (a) with a message naming the writing
/// steps. Rows without those columns render byte for byte as
/// `dirty_work.py render` does.
library;

import 'dart:convert';
import 'dart:io';

/// Younger than a day: a session is probably still at it.
const dwFresh = 86400;

/// A week untouched: commit it so it is not lost.
const dwStale = 7 * 86400;

/// File rows shown per group before "... and N more".
const dwMaxRows = 40;

/// The groups in the order the document lists them.
const dwGroupOrder = ['secret', 'generated', 'modified', 'new'];

/// The groups' titles.
const dwGroupTitle = {
  'secret': 'Secret-like files',
  'generated': 'Generated files',
  'modified': 'Changed files',
  'new': 'New files',
};

const _optionText = {
  'a': 'commit them - write the commit message after `(a)`',
  'b':
      'stash them - kept as a named stash (`tom_dirty_work: ...`) for '
      '/tom_stash_triage',
  'c': 'leave them uncommitted where they are - skills go around them',
};

const _action = {'a': 'commit', 'b': 'stash', 'c': 'leave'};

const _word = {
  'commit': 'a',
  'stash': 'b',
  'leave': 'c',
  'per group': 'd',
  'decide per group': 'd',
};

/// Python's `round()`: halves to the even neighbour.
int _pyRound(double x) {
  final f = x.floorToDouble();
  final d = x - f;
  final i = f.toInt();
  if (d > 0.5) return i + 1;
  if (d < 0.5) return i;
  return i.isEven ? i : i + 1;
}

/// `human_age`: how long ago, for people.
String dwHumanAge(int sec) {
  if (sec < 0) return 'no date (deleted)';
  if (sec < 90) return 'just now';
  if (sec < 5400) return '${_pyRound(sec / 60)} min';
  if (sec < 2 * 86400) return '${_pyRound(sec / 3600)} h';
  return '${_pyRound(sec / 86400)} days';
}

/// `short_repo`: the last segment of a repository path.
String dwShortRepo(String repo) {
  final trimmed = repo.replaceFirst(RegExp(r'/+$'), '');
  final last = trimmed.split('/').last;
  return last.isEmpty ? repo : last;
}

/// A recommendation: the letter, why, and the suggested commit message.
typedef DwRecommendation = ({String letter, String why, String message});

/// `recommend`: the recommendation for a group of [group] whose youngest
/// file is [newest] seconds old. [asGeneratedMessage] (a generated group
/// the freshness check confirms) recommends committing it as generated.
DwRecommendation dwRecommend(
  String group,
  int newest,
  String host,
  String repo, {
  String? asGeneratedMessage,
  String? owner,
}) {
  if (owner != null && group != 'secret') {
    return (
      letter: 'c',
      why:
          "left for $owner - a running todo's work, its todo commits it (the "
          'usual rules, rule 4)',
      message: '',
    );
  }
  if (group == 'secret') {
    return (
      letter: 'c',
      why:
          'secret-like path (.env, *.pem, credentials.*): never committed - '
          'move it out of the tree or gitignore it',
      message: '',
    );
  }
  if (newest < 0) {
    return (
      letter: 'c',
      why:
          'only deletions, which carry no change date - leave them unless you '
          'know whose they are',
      message: '',
    );
  }
  final age = dwHumanAge(newest);
  if (newest < dwFresh) {
    return (
      letter: 'c',
      why: 'changed $age ago: a session is probably still working on it',
      message: '',
    );
  }
  if (group == 'generated' && asGeneratedMessage != null) {
    return (
      letter: 'a',
      why:
          'the freshness check confirms every file is what its generator '
          'writes from the current inputs (last changed $age ago): commit '
          'them as generated (`$asGeneratedMessage`)',
      message: asGeneratedMessage,
    );
  }
  if (group == 'generated') {
    return (
      letter: 'b',
      why:
          'generated output, last changed $age ago; the next build writes it '
          'again',
      message: '',
    );
  }
  if (newest >= dwStale) {
    final msg =
        'chore(${dwShortRepo(repo)}): commit $group work left uncommitted on '
        '$host';
    return (
      letter: 'a',
      why:
          'nobody has touched it for $age: commit it so it is not lost '
          '(suggested message: `$msg`)',
      message: msg,
    );
  }
  return (
    letter: 'c',
    why:
        'changed $age ago: leave it for its session to commit, or commit it '
        'yourself with a message',
    message: '',
  );
}

/// The message "commit as generated" commits with: it names the writing
/// [steps] (in the order given, each once).
String dwGeneratedMessage(String repo, String host, List<String> steps) {
  final unique = <String>[];
  for (final s in steps) {
    if (!unique.contains(s)) unique.add(s);
  }
  return 'chore(${dwShortRepo(repo)}): commit generated files on $host '
      '(written by ${unique.join(', ')})';
}

String _b64(String s) => base64.encode(utf8.encode(s));

String _unb64(String s) => s.isEmpty ? '' : utf8.decode(base64.decode(s));

// --------------------------------------------------------------- the scan

/// One `DIRTY` row as the document reads it.
class DwRowFile {
  /// The status [xy], [age] and [path]; [kind], [step] and [fresh] when the
  /// row carries the kind columns.
  const DwRowFile(
    this.xy,
    this.age,
    this.path, {
    this.kind,
    this.step,
    this.fresh,
  });
  final String xy;
  final int age;
  final String path;
  final String? kind;
  final String? step;
  final String? fresh;

  /// Whether the row names a kind.
  bool get kinded => kind != null && kind != '-';
}

/// One group of one repository as the document reads it.
class DwRowGroup {
  final files = <DwRowFile>[];
  int count = 0;
  int newest = -1;
  String fp = '';

  /// From the `GROUP` row's eighth field: `yes` / `no` (generated groups of
  /// a classified scan), null without it.
  String? asGenerated;
}

/// One repository of one host as the document reads it.
class DwRowRepo {
  /// The repository [repo] under the root labelled [root].
  DwRowRepo(this.root, this.repo);
  final String root;
  final String repo;
  final groups = <String, DwRowGroup>{};
}

/// A conflict of real changes in one repository (the rules for pull and
/// reconcile, repo_skills.md § 2.4, rule 5): `CONFLICT` rows of a reconcile
/// or a pull.
class DwRowConflict {
  /// The merge of [theirs] into [ours] (merge base [base]) conflicted.
  DwRowConflict(this.ours, this.theirs, this.base);
  final String ours;
  final String theirs;
  final String base;
  final files = <String>[];
}

/// The local commits with real changes on no remote of one repository
/// (rule 6): `UNPUSHED` rows of a peer's scan or a lone pull's.
class DwRowUnpushed {
  /// The repository [repo] under the root labelled [root].
  DwRowUnpushed(this.root, this.repo);
  final String root;
  final String repo;

  /// `(sha, subject)`, newest first.
  final commits = <(String, String)>[];
}

/// One host of the scan as the document reads it.
class DwRowHost {
  /// The `SCANNED` count, null when the host's scan has none.
  String? scanned;
  final repos = <String, DwRowRepo>{};
  final unknown = <String>[];

  /// Keyed by repository.
  final conflicts = <String, DwRowConflict>{};

  /// Keyed by `root NUL repo`.
  final unpushed = <String, DwRowUnpushed>{};

  /// `ARTEFACT` rows: modified build artefacts on a peer (rule 4), counted.
  int artefacts = 0;

  /// `OWNER` rows (the usual rules, rule 4): `root NUL repo NUL group` ->
  /// the running todos the group is left for.
  final owners = <String, String>{};

  /// `IGNORED` rows (rule 1, the `.gitignore` line not added): `(root,
  /// repo, folder, count)`.
  final ignored = <(String, String, String, String)>[];

  /// `STAMP` rows (rule 3): `(root, repo, path)`.
  final stamps = <(String, String, String)>[];

  /// The owner of [group] of [root] / [repo], or null.
  String? ownerOf(String root, String repo, String group) =>
      owners['$root\u0000$repo\u0000$group'];
}

/// `read_scan`: the hosts of a scan TSV (`<host>\t<scan line>` rows), in
/// the order they first appear.
Map<String, DwRowHost> dwReadScan(String tsv) {
  final hosts = <String, DwRowHost>{};
  for (final raw in tsv.split('\n')) {
    if (raw.isEmpty) continue;
    final parts = raw.split('\t');
    final kind = parts.length > 1 ? parts[1] : '';
    final h = hosts.putIfAbsent(parts[0], DwRowHost.new);
    DwRowGroup groupOf(String root, String repo, String group) => h.repos
        .putIfAbsent('$root\u0000$repo', () => DwRowRepo(root, repo))
        .groups
        .putIfAbsent(group, DwRowGroup.new);
    if (kind == 'SCANNED') {
      h.scanned = parts.length > 2 ? parts[2] : '?';
    } else if (kind == 'UNKNOWN' && parts.length >= 4) {
      h.unknown.add(parts[3]);
    } else if (kind == 'DIRTY' && parts.length >= 8) {
      String? at(int i) => parts.length > i ? parts[i] : null;
      groupOf(parts[2], parts[3], parts[4]).files.add(
        DwRowFile(
          parts[5],
          int.parse(parts[6]),
          parts[7],
          kind: at(8),
          step: at(9),
          fresh: at(10),
        ),
      );
    } else if (kind == 'CONFLICT' && parts.length >= 7) {
      final c = h.conflicts.putIfAbsent(
        parts[2],
        () => DwRowConflict(parts[4], parts[5], parts[6]),
      );
      if (!c.files.contains(parts[3])) c.files.add(parts[3]);
    } else if (kind == 'UNPUSHED' && parts.length >= 5) {
      h.unpushed
          .putIfAbsent(
            '${parts[2]}\u0000${parts[3]}',
            () => DwRowUnpushed(parts[2], parts[3]),
          )
          .commits
          .add((parts[4], parts.length > 5 ? parts[5] : ''));
    } else if (kind == 'ARTEFACT') {
      h.artefacts++;
    } else if (kind == 'OWNER' && parts.length >= 6) {
      h.owners['${parts[2]}\u0000${parts[3]}\u0000${parts[4]}'] = parts[5];
    } else if (kind == 'IGNORED' && parts.length >= 6) {
      h.ignored.add((parts[2], parts[3], parts[4], parts[5]));
    } else if (kind == 'STAMP' && parts.length >= 5) {
      h.stamps.add((parts[2], parts[3], parts[4]));
    } else if (kind == 'GROUP' && parts.length >= 8) {
      final g = groupOf(parts[2], parts[3], parts[4]);
      g.count = int.parse(parts[5]);
      g.newest = int.parse(parts[6]);
      g.fp = parts[7];
      if (parts.length > 8) g.asGenerated = parts[8];
    }
  }
  return hosts;
}

// ------------------------------------------------------------------ render

String _two(int v) => v.toString().padLeft(2, '0');

String _stamp(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)} '
    '${_two(t.hour)}:${_two(t.minute)}';

/// A host that was not scanned and why (`--not-scanned host=reason`).
typedef DwNotScanned = ({String host, String why});

/// `--not-scanned host=reason` as a pair; the reason defaults to `not
/// scanned`.
DwNotScanned dwNotScanned(String arg) {
  final i = arg.indexOf('=');
  final host = i < 0 ? arg : arg.substring(0, i);
  final why = i < 0 ? '' : arg.substring(i + 1);
  return (host: host, why: why.isEmpty ? 'not scanned' : why);
}

/// `render`: the decision document of [hosts] (from [dwReadScan]) as text.
/// [scanName] is the scan file's name (the "all in" of a long group),
/// [skill] the skill that stopped, [tool] the skill whose `--apply` carries
/// the answers out, [now] the document's date (local time).
String dwRender(
  Map<String, DwRowHost> hosts, {
  required String scanName,
  required String skill,
  String tool = 'tom_dirty_work',
  List<DwNotScanned> notScanned = const [],
  required DateTime now,
}) {
  final out = <String>[];
  _header(out, hosts, skill, tool, notScanned, now);
  var qn = 0;
  var rn = 0;
  var cn = 0;
  var un = 0;
  for (final MapEntry(key: host, value: hv) in hosts.entries) {
    if (hv.repos.isEmpty && hv.conflicts.isEmpty && hv.unpushed.isEmpty) {
      continue;
    }
    out
      ..add('## $host')
      ..add('');
    for (final MapEntry(key: repo, value: c) in hv.conflicts.entries) {
      _conflict(out, host, repo, c, ++cn);
    }
    for (final u in hv.unpushed.values) {
      _unpushed(out, host, u, ++un);
    }
    for (final r in hv.repos.values) {
      final (q, rr) = _repo(out, host, r, scanName, qn, rn, hosts);
      qn = q;
      rn = rr;
    }
  }
  if (qn == 0 && cn == 0 && un == 0) {
    out
      ..add('Nothing is uncommitted on the scanned hosts.')
      ..add('');
  }
  return out.join('\n');
}

String _c12(String s) => s.length > 12 ? s.substring(0, 12) : s;

/// A conflict's question (`DWC-n`, rule 5).
void _conflict(
  List<String> out,
  String host,
  String repo,
  DwRowConflict c,
  int n,
) {
  final cid = 'DWC-$n';
  out
    ..add(
      '### `$repo` - a conflict of real changes in ${c.files.length} file(s)',
    )
    ..add('')
    ..add(
      'Merging `${_c12(c.theirs)}` (the incoming side) into this host\'s '
      '`${_c12(c.ours)}` (merge base `${_c12(c.base.isEmpty ? '-' : c.base)}`) '
      'conflicted; the merge was aborted, nothing changed.',
    )
    ..add('');
  for (final f in c.files.take(dwMaxRows)) {
    out.add('- `${f.replaceAll('|', r'\|')}`');
  }
  if (c.files.length > dwMaxRows) {
    out.add('- ... and ${c.files.length - dwMaxRows} more');
  }
  out
    ..add('')
    ..add(
      '> **❓ $cid — $host · $repo · conflict:** Which side do the '
      'conflicting changes take?',
    )
    ..add(
      '> - (a) the incoming side - the merge is done again, and the version '
      'merged in wins for every conflicting change (on a peer: the run\'s '
      'target, the committed state of the host the run was started on; on '
      'that host itself: origin)',
    )
    ..add(
      '> - (b) this host\'s side - the merge is done again, and this host\'s '
      'version wins for every conflicting change',
    )
    ..add(
      '> - **(c)** both kept for a merge by hand - the merge is left in '
      'progress with the conflict markers, to be resolved and committed in '
      'that repository',
    )
    ..add('>')
    ..add(
      '> *Recommendation:* (c) - both sides hold real changes; only someone '
      'who knows them can merge them without losing one.',
    )
    ..add('>')
    ..add('> **Answer:**')
    ..add('')
    // A conflict row names no root label: `-`, resolved by the path.
    ..add(
      '<!-- dw: id=$cid kind=conflict host=$host root=- repo=$repo '
      'group=conflict fp=${c.ours}:${c.theirs} rec=c msg= -->',
    )
    ..add('');
}

/// An unpushed repository's question (`DWU-n`, rule 6).
void _unpushed(List<String> out, String host, DwRowUnpushed u, int n) {
  final uid = 'DWU-$n';
  final label = u.repo == u.root ? u.repo : '${u.root} › ${u.repo}';
  out
    ..add(
      '### `$label` - ${u.commits.length} local commit(s) with real changes '
      'on no remote',
    )
    ..add('');
  for (final (sha, subject) in u.commits.take(dwMaxRows)) {
    out.add('- `${_c12(sha)}` ${subject.replaceAll('|', r'\|')}');
  }
  if (u.commits.length > dwMaxRows) {
    out.add('- ... and ${u.commits.length - dwMaxRows} more');
  }
  out
    ..add('')
    ..add(
      '> **❓ $uid — $host · ${u.repo} · unpushed commits:** Push these '
      '${u.commits.length} commit(s)?',
    )
    ..add('> - (a) push them')
    ..add(
      '> - **(b)** leave them unpushed - the pull goes around them; a '
      'repository whose incoming changes would touch them is left out and '
      'named',
    )
    ..add('>')
    ..add(
      '> *Recommendation:* (b) - commits of a session on this host are its to '
      'publish; push them here only if you know they are finished.',
    )
    ..add('>')
    ..add('> **Answer:**')
    ..add('')
    ..add(
      '<!-- dw: id=$uid kind=unpushed host=$host root=${u.root} '
      'repo=${u.repo} group=unpushed fp=${u.commits.first.$1} rec=b msg= -->',
    )
    ..add('');
}

void _header(
  List<String> out,
  Map<String, DwRowHost> hosts,
  String skill,
  String tool,
  List<DwNotScanned> notScanned,
  DateTime now,
) {
  var totalFiles = 0;
  var totalGroups = 0;
  for (final h in hosts.values) {
    for (final r in h.repos.values) {
      totalGroups += r.groups.length;
      for (final g in r.groups.values) {
        totalFiles += g.count;
      }
    }
  }
  final dirtyHosts = [
    for (final e in hosts.entries)
      if (e.value.repos.isNotEmpty) e.key,
  ];
  var totalConflicts = 0;
  var totalUnpushed = 0;
  for (final h in hosts.values) {
    totalConflicts += h.conflicts.length;
    for (final u in h.unpushed.values) {
      totalUnpushed += u.commits.length;
    }
  }
  out
    ..add('# Uncommitted work on the fleet - ${_stamp(now)}')
    ..add('');
  final rows = dwProposalRows(hosts);
  if (rows.isNotEmpty) {
    final uncovered = rows.where((r) => !r.covered).length;
    out
      ..add(
        '**The proposal** (the usual rules, `repo_skills.md` § 2.5): one row '
        'per group; ${uncovered == 0 ? 'every row is covered by the rules' : '**$uncovered row(s) NOT COVERED by the rules** - they are why you see this document'}.',
      )
      ..add('')
      ..addAll(dwTableLines(rows))
      ..add('')
      ..add(
        '> **❓ DW-0 — proceed as proposed:** Carry out the proposal of every '
        'row of the table?',
      )
      ..add(
        '> - **(a)** yes - every group, conflict and unpushed repository takes '
        'the proposal of its row; a question you answer below keeps your '
        'answer',
      )
      ..add(
        '> - (b) no - I decide per group below; what I leave unanswered stays '
        'where it is',
      )
      ..add('>')
      ..add(
        '> *Recommendation:* (a) - read the rows marked NOT COVERED; the '
        "others are the usual rules' answers.",
      )
      ..add('>')
      ..add('> **Answer:**')
      ..add('')
      ..add('<!-- dw: id=DW-0 kind=proceed rec=a -->')
      ..add('');
  }
  out
    ..add(
      '`$skill` stopped: it does not commit work it did not make. '
      '**$totalFiles file(s) in $totalGroups group(s)** are uncommitted on '
      '${dirtyHosts.isEmpty ? 'no host' : dirtyHosts.join(', ')}. Decide per '
      'group (or per repo); the files are untouched until `$tool --apply` '
      'carries out your answers.',
    )
    ..add('');
  if (totalConflicts > 0 || totalUnpushed > 0) {
    out
      ..add(
        'Besides: **$totalConflicts repositor'
        '${totalConflicts == 1 ? 'y' : 'ies'} with a conflict of real '
        'changes** (the merge was aborted, nothing changed: you decide which '
        'side) and **$totalUnpushed local commit(s) with real changes on no '
        'remote** (pushed only if you say so) - the rules for pull and '
        'reconcile, `repo_skills.md` § 2.4.',
      )
      ..add('');
  }
  final artefacts = [
    for (final e in hosts.entries)
      if (e.value.artefacts > 0) '${e.key} (${e.value.artefacts})',
  ];
  if (artefacts.isNotEmpty) {
    out.add(
      '- **Build artefacts put back on the peers** (not asked about, rule '
      '4): ${artefacts.join(', ')}',
    );
  }
  final ignored = [
    for (final e in hosts.entries)
      for (final (_, repo, folder, n) in e.value.ignored)
        '${e.key}: `$repo` $folder ($n file(s))',
  ];
  if (ignored.isNotEmpty) {
    out.add(
      "- **Never tracked, its .gitignore line not added** (the usual rules, "
      "rule 1; not asked about - add the line, or see the skill's log for "
      'why it was left): ${ignored.join('; ')}',
    );
  }
  final stamps = [
    for (final e in hosts.entries)
      for (final (_, repo, path) in e.value.stamps) '${e.key}: `$repo` $path',
  ];
  if (stamps.isNotEmpty) {
    out.add(
      '- **A stamp-only change** (the usual rules, rule 3; no change, not '
      'asked about): ${stamps.join('; ')}',
    );
  }
  final scanned = [
    for (final e in hosts.entries)
      if (e.value.scanned != null) '${e.key} (${e.value.scanned} repos)',
  ];
  out.add('- **Scanned:** ${scanned.isEmpty ? 'none' : scanned.join(', ')}');
  final unknown = [
    for (final e in hosts.entries)
      for (final u in e.value.unknown) '${e.key}: `$u`',
  ];
  if (unknown.isNotEmpty) {
    out.add(
      '- **Unknown nested repositories** (a clone under the root that is no '
      'entry of `repos.yaml`; its work is NOT in this document, and no skill '
      'commits or reconciles it - add it to `repos.yaml`, list it under '
      '`unmanaged:`, or remove it): ${unknown.join('; ')}',
    );
  }
  if (notScanned.isNotEmpty) {
    out.add(
      '- **Not scanned:** '
      '${notScanned.map((n) => '${n.host} (${n.why})').join(', ')} - their '
      'uncommitted work is not in this document.',
    );
  }
  out
    ..add(
      '- **How to answer:** write the letter after **Answer:**. For a commit, '
      'the message follows the letter: `(a) fix(d4rt): bridge for Uri`. A '
      'repo with several groups also has a repo question; its answer covers '
      'every group of that repo you leave unanswered.',
    )
    ..add(
      '- **The buttons:** *Apply my answers* leaves unanswered groups alone; '
      '*Apply, recommendations for the rest* gives every unanswered group its '
      'recommendation. A group that changes before it is applied is refused, '
      'not guessed at.',
    )
    ..add(
      '- **Afterwards:** commits are local; re-run `$skill` with '
      '`--dirty=hold` to publish them (groups you left stay where they are).',
    )
    ..add('');
}

/// One row of the proposal table (the usual rules, `repo_skills.md` §
/// 2.5): a group, a conflict or an unpushed repository.
typedef DwProposalRow = ({
  bool covered,
  String host,
  String label,
  String what,
  String age,
  String owner,
  String letter,
  String text,
});

/// `proposal_rows`: one row per conflict, unpushed repository and group of
/// [hosts], in the document's order; a group left for a running todo is
/// covered (rule 4), every other row is not.
List<DwProposalRow> dwProposalRows(Map<String, DwRowHost> hosts) {
  final rows = <DwProposalRow>[];
  for (final MapEntry(key: host, value: hv) in hosts.entries) {
    for (final MapEntry(key: repo, value: c) in hv.conflicts.entries) {
      rows.add((
        covered: false,
        host: host,
        label: repo,
        what: 'a conflict of real changes in ${c.files.length} file(s)',
        age: '-',
        owner: '-',
        letter: 'c',
        text: '(c) both kept for a merge by hand',
      ));
    }
    for (final u in hv.unpushed.values) {
      rows.add((
        covered: false,
        host: host,
        label: u.repo == u.root ? u.repo : '${u.root} › ${u.repo}',
        what: '${u.commits.length} local commit(s) on no remote',
        age: '-',
        owner: '-',
        letter: 'b',
        text: '(b) leave them unpushed',
      ));
    }
    for (final r in hv.repos.values) {
      final label = r.repo == r.root ? r.repo : '${r.root} › ${r.repo}';
      for (final name in dwGroupOrder) {
        final g = r.groups[name];
        if (g == null) continue;
        final owner = hv.ownerOf(r.root, r.repo, name);
        final asGenerated = _asGeneratedMessage(name, g, host, r.repo);
        final rec = dwRecommend(
          name,
          g.newest,
          host,
          r.repo,
          asGeneratedMessage: asGenerated,
          owner: owner,
        );
        final files = [...g.files]
          ..sort((a, b) {
            final ka = a.age >= 0 ? a.age : 1000000000000;
            final kb = b.age >= 0 ? b.age : 1000000000000;
            return ka != kb ? ka.compareTo(kb) : a.path.compareTo(b.path);
          });
        final first = files.isEmpty ? '' : '`${_cell(files.first.path)}`';
        final more = g.count > 1 ? ', +${g.count - 1} more' : '';
        final msg = rec.message;
        final text = owner != null
            ? '(c) leave for $owner'
            : switch (rec.letter) {
                'a' => '(a) commit${msg.isEmpty ? '' : ': `$msg`'}',
                'b' => '(b) stash',
                _ => '(c) leave',
              };
        rows.add((
          covered: owner != null,
          host: host,
          label: label,
          what:
              '${g.count} ${(dwGroupTitle[name] ?? name).toLowerCase()}: '
              '$first$more',
          age: g.newest >= 0 ? dwHumanAge(g.newest) : '-',
          owner: owner ?? '-',
          letter: rec.letter,
          text: text,
        ));
      }
    }
  }
  return rows;
}

/// `table_lines`: the proposal table, a row no rule covers marked.
List<String> dwTableLines(List<DwProposalRow> rows) => [
  '| Rule | Host | Repository | What | Age | Owner | Proposal |',
  '| --- | --- | --- | --- | --- | --- | --- |',
  for (final r in rows)
    '| ${r.covered ? "4 - a running todo's work" : '**⚠️ NOT COVERED - decide**'} '
        '| ${r.host} | `${_cell(r.label)}` | ${r.what} | ${r.age} | '
        '${_cell(r.owner)} | ${r.text} |',
];

/// `covered`: the proposal table as text lines, and whether the usual rules
/// cover every row (`--dirty=usual` goes on without a document then).
({List<String> lines, bool covered}) dwCovered(Map<String, DwRowHost> hosts) {
  final rows = dwProposalRows(hosts);
  return (
    lines: [
      for (final r in rows)
        '${r.covered ? 'covered  ' : 'NOT COVERED'}  ${r.host}  ${r.label}  '
            '${r.what}  (${r.age})  -> ${r.text}',
    ],
    covered: rows.every((r) => r.covered),
  );
}

/// One group block before it is written.
typedef _Block = ({
  String qid,
  String name,
  DwRowGroup g,
  DwRecommendation rec,
  String? asGenerated,
});

(int, int) _repo(
  List<String> out,
  String host,
  DwRowRepo r,
  String scanName,
  int qn,
  int rn,
  Map<String, DwRowHost> hosts,
) {
  final nfiles = r.groups.values.fold(0, (n, g) => n + g.count);
  final label = r.repo == r.root ? r.repo : '${r.root} › ${r.repo}';
  out
    ..add('### `$label` - $nfiles file(s) in ${r.groups.length} group(s)')
    ..add('');
  final ordered = [
    for (final g in dwGroupOrder)
      if (r.groups.containsKey(g)) g,
  ];
  final ids = <String>[];
  final blocks = <_Block>[];
  for (final name in ordered) {
    final g = r.groups[name]!;
    qn += 1;
    final qid = 'DW-$qn';
    ids.add(qid);
    final asGenerated = _asGeneratedMessage(name, g, host, r.repo);
    blocks.add((
      qid: qid,
      name: name,
      g: g,
      rec: dwRecommend(
        name,
        g.newest,
        host,
        r.repo,
        asGeneratedMessage: asGenerated,
        owner: hosts[host]?.ownerOf(r.root, r.repo, name),
      ),
      asGenerated: asGenerated,
    ));
  }
  if (ordered.length > 1) {
    rn += 1;
    _repoQuestion(out, 'DWR-$rn', host, r, ordered.length, ids);
  }
  for (final b in blocks) {
    _groupBlock(out, host, r, b, scanName);
  }
  return (qn, rn);
}

/// The message of "commit as generated" for a generated group the
/// freshness check confirms throughout, or null.
String? _asGeneratedMessage(
  String name,
  DwRowGroup g,
  String host,
  String repo,
) {
  if (name != 'generated' || g.asGenerated != 'yes' || g.files.isEmpty) {
    return null;
  }
  if (g.files.any((f) => f.fresh != 'confirmed' || f.step == null)) {
    return null;
  }
  final files = [...g.files]..sort((a, b) => a.path.compareTo(b.path));
  return dwGeneratedMessage(repo, host, [for (final f in files) f.step!]);
}

void _repoQuestion(
  List<String> out,
  String rid,
  String host,
  DwRowRepo r,
  int n,
  List<String> ids,
) {
  out
    ..add(
      '> **❓ $rid — $host · ${r.repo} (all $n groups):** One decision for '
      'every group of this repo you leave unanswered below?',
    )
    ..add(
      '> - (a) commit each group, all with the message after `(a)` '
      '(secret-like files excepted)',
    )
    ..add('> - (b) stash every group')
    ..add('> - (c) leave every group uncommitted')
    ..add('> - **(d)** decide per group below')
    ..add('>')
    ..add('> *Recommendation:* (d) - the groups differ in age and kind.')
    ..add('>')
    ..add('> **Answer:**')
    ..add('')
    ..add(
      '<!-- dw: id=$rid kind=repo host=$host root=${r.root} repo=${r.repo} '
      'groups=${ids.join(',')} rec=d -->',
    )
    ..add('');
}

void _groupBlock(
  List<String> out,
  String host,
  DwRowRepo r,
  _Block b,
  String scanName,
) {
  final g = b.g;
  final title = dwGroupTitle[b.name] ?? b.name;
  out
    ..add(
      '#### $title - ${g.count} file(s), newest '
      '${dwHumanAge(g.newest)}${g.newest < 0 ? '' : ' ago'}',
    )
    ..add('');
  _table(out, g, scanName);
  _notes(out, b.name, g);
  final letters = b.name == 'secret' ? ['b', 'c'] : ['a', 'b', 'c'];
  out.add(
    '> **❓ ${b.qid} — $host · ${r.repo} · ${title.toLowerCase()}:** What '
    'happens to these ${g.count} ${g.count == 1 ? 'file' : 'files'}?',
  );
  final asGenerated = b.asGenerated;
  for (final l in letters) {
    final tag = l == b.rec.letter ? '**($l)**' : '($l)';
    final text = l == 'a' && asGenerated != null
        ? 'commit them as generated - one commit by path with the message '
              '`$asGenerated` (another message may follow `(a)`)'
        : _optionText[l]!;
    out.add('> - $tag $text');
  }
  out
    ..add('>')
    ..add('> *Recommendation:* (${b.rec.letter}) - ${b.rec.why}')
    ..add('>')
    ..add('> **Answer:**')
    ..add('')
    ..add(
      '<!-- dw: id=${b.qid} kind=group host=$host root=${r.root} '
      'repo=${r.repo} group=${b.name} fp=${g.fp} rec=${b.rec.letter} '
      'msg=${_b64(b.rec.message.isEmpty ? asGenerated ?? '' : b.rec.message)} -->',
    )
    ..add('');
}

String _cell(String p) => p.replaceAll('|', r'\|');

const _freshText = {
  'confirmed': 'confirmed',
  'unchecked': 'no check',
  'stale': 'fails the check',
};

void _table(List<String> out, DwRowGroup g, String scanName) {
  final kinded = g.files.any((f) => f.kinded);
  out
    ..add(
      kinded
          ? '| Status | Changed | Path | Kind | Written by | Freshness |'
          : '| Status | Changed | Path |',
    )
    ..add(
      kinded ? '| --- | --- | --- | --- | --- | --- |' : '| --- | --- | --- |',
    );
  final files = [...g.files]
    ..sort((a, b) {
      final ka = a.age >= 0 ? a.age : 1000000000000;
      final kb = b.age >= 0 ? b.age : 1000000000000;
      return ka != kb ? ka.compareTo(kb) : a.path.compareTo(b.path);
    });
  for (final f in files.take(dwMaxRows)) {
    final base =
        '| `${f.xy.replaceAll(' ', '·')}` | ${dwHumanAge(f.age)} | '
        '`${_cell(f.path)}` |';
    if (!kinded) {
      out.add(base);
    } else if (f.kinded) {
      out.add(
        '$base `${f.kind}` | `${_cell(f.step ?? '-')}` | '
        '${_freshText[f.fresh] ?? f.fresh ?? '-'} |',
      );
    } else {
      out.add('$base - | - | - |');
    }
  }
  if (files.length > dwMaxRows) {
    out.add(
      kinded
          ? '| | | ... and ${files.length - dwMaxRows} more (all in '
                '`$scanName`) | | | |'
          : '| | | ... and ${files.length - dwMaxRows} more (all in '
                '`$scanName`) |',
    );
  }
  out.add('');
}

/// Why a generated group is not offered "commit as generated", and why a
/// generated file is listed with the changed files.
void _notes(List<String> out, String name, DwRowGroup g) {
  if (name == 'generated' && g.asGenerated == 'no') {
    final kinds = <String>[];
    for (final f in g.files) {
      if (f.fresh != 'confirmed' && f.kinded && !kinds.contains(f.kind)) {
        kinds.add(f.kind!);
      }
    }
    out
      ..add(
        '*Commit as generated* is not offered: no freshness check confirms '
        '${kinds.map((k) => '`$k`').join(', ')} (a kind without a check).',
      )
      ..add('');
  }
  if (name != 'generated' && g.files.any((f) => f.fresh == 'stale')) {
    out
      ..add(
        '*A generated file that fails its freshness check is listed here, '
        'not with the generated files: a hand edit is never committed as '
        'generated.*',
      )
      ..add('');
  }
}

/// `render --scan <tsv> --out <md>`: reads [scanFile], writes the document
/// to [outFile].
void dwRenderFile({
  required String scanFile,
  required String outFile,
  required String skill,
  String tool = 'tom_dirty_work',
  List<String> notScanned = const [],
  DateTime? now,
}) {
  final text = dwRender(
    dwReadScan(File(scanFile).readAsStringSync()),
    scanName: scanFile.split('/').last,
    skill: skill,
    tool: tool,
    notScanned: [for (final n in notScanned) dwNotScanned(n)],
    now: now ?? DateTime.now(),
  );
  File(outFile).writeAsStringSync(text);
}

// -------------------------------------------------------------------- plan

final _metaRe = RegExp(r'<!-- dw: (.*?) -->');
final _headRe = RegExp(r'^> \*\*❓ (DW[RCU]?-\d+) ');
final _answerRe = RegExp(r'^> \*\*Answer(?: \([^)]*\))?:\*\*\s?(.*)$');
final _letterRe = RegExp(
  r'^\(?\s*\*{0,2}\(?([a-dA-D])\)?\*{0,2}\s*\)?(?:[\s:.\-—–]+|$)(.*)$',
  dotAll: true,
);

Map<String, String> _parseMeta(String s) => {
  for (final tok in s.split(RegExp(r'\s+')).where((t) => t.isNotEmpty))
    tok.split('=').first: tok.contains('=')
        ? tok.substring(tok.indexOf('=') + 1)
        : '',
};

/// `read_answers`: question id → raw answer text (`''` when unanswered). An
/// answer runs from its `> **Answer:**` line over the following quoted
/// lines, up to a blank `>` line, a proposed answer, or the end of the block.
Map<String, String> dwReadAnswers(List<String> lines) {
  final answers = <String, String>{};
  String? cur;
  var collecting = false;
  for (final line in lines) {
    final m = _headRe.firstMatch(line);
    if (m != null) {
      cur = m[1]!;
      collecting = false;
      answers.putIfAbsent(cur, () => '');
      continue;
    }
    if (cur == null) continue;
    if (!line.startsWith('>')) {
      cur = null;
      collecting = false;
      continue;
    }
    final a = _answerRe.firstMatch(line);
    if (a != null) {
      answers[cur] = a[1]!.trim();
      collecting = true;
      continue;
    }
    if (collecting) {
      final body = line.substring(1).trim();
      if (body.isEmpty || body.startsWith('**Proposed answer')) {
        collecting = false;
        continue;
      }
      answers[cur] = '${answers[cur]} $body'.trim();
    }
  }
  return answers;
}

/// An answer that is not one.
class DwAnswerError implements Exception {
  /// The message, as `parse_answer` raises it.
  const DwAnswerError(this.message);
  final String message;
  @override
  String toString() => message;
}

String _strip(String s, String chars) {
  var a = 0, b = s.length;
  while (a < b && chars.contains(s[a])) {
    a++;
  }
  while (b > a && chars.contains(s[b - 1])) {
    b--;
  }
  return s.substring(a, b);
}

/// Python's `str.strip()` (whitespace).
String _pyStrip(String s) => s.trim();

/// `parse_answer`: (letter or null, message); [DwAnswerError] for text
/// that is not an answer.
(String?, String) dwParseAnswer(String text) {
  final t = _pyStrip(text);
  if (t.isEmpty) return (null, '');
  final low = t.toLowerCase();
  for (final MapEntry(key: word, value: letter) in _word.entries) {
    if (low == word || low.startsWith('$word ') || low.startsWith('$word:')) {
      return (letter, _strip(t.substring(word.length), ' :-—–'));
    }
  }
  final m = _letterRe.firstMatch(t);
  if (m == null) {
    throw DwAnswerError(
      "cannot read ${_pyRepr(t)}: start with (a), (b), (c) or (d)",
    );
  }
  return (m[1]!.toLowerCase(), _pyStrip(_strip(_pyStrip(m[2]!), '`')));
}

String _pyRepr(String s) => s.contains("'") && !s.contains('"')
    ? '"$s"'
    : "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

/// One action of the plan.
class DwPlanRow {
  /// What `--apply` does with one group.
  const DwPlanRow({
    required this.host,
    required this.root,
    required this.repo,
    required this.group,
    required this.fingerprint,
    required this.action,
    required this.message,
    required this.qid,
  });
  final String host;
  final String root;
  final String repo;
  final String group;
  final String fingerprint;

  /// `commit`, `stash` or `leave`; for a conflict `conflict-theirs`,
  /// `conflict-ours` or `conflict-both`; for unpushed commits `push`.
  final String action;

  /// The commit message (empty: the default message of `--apply-group`).
  final String message;
  final String qid;

  /// The message as `--apply-group` takes it (base64, empty for none).
  String get message64 => message.isEmpty ? '' : _b64(message);

  /// The plan's line: `host root repo group fp action msg64 qid`.
  String toTsv() =>
      [host, root, repo, group, fingerprint, action, message64, qid].join('\t');
}

/// The plan, or the errors that keep it from being applied at all.
typedef DwPlan = ({List<DwPlanRow> rows, List<String> errors});

/// `plan`: one action per group of the document [text]; unanswered groups
/// are left ([unanswered] `leave`) or get their recommendation
/// (`recommended`). With errors, no row is meant to be applied.
DwPlan dwPlan(String text, {String unanswered = 'leave'}) {
  final answers = dwReadAnswers(text.split('\n'));
  final metas = [for (final m in _metaRe.allMatches(text)) _parseMeta(m[1]!)];
  // DW-0 (the proposal table): (a) gives every unanswered question its
  // proposal, as `recommended` does.
  for (final m in metas) {
    if (m['kind'] != 'proceed') continue;
    final id = m['id'] ?? 'DW-0';
    final String? letter;
    try {
      letter = dwParseAnswer(answers[id] ?? '').$1;
    } on DwAnswerError catch (e) {
      return (rows: const <DwPlanRow>[], errors: ['$id: $e']);
    }
    if (letter != null && !'ab'.contains(letter)) {
      return (
        rows: const <DwPlanRow>[],
        errors: ['$id: ($letter) is not an option'],
      );
    }
    if (letter == 'a') unanswered = 'recommended';
  }
  final groups = [
    for (final m in metas)
      if (m['kind'] == 'group') m,
  ];
  final repos = {
    for (final m in metas)
      if (m['kind'] == 'repo') m['id']!: m,
  };
  final repoOf = <String, String>{};
  final errors = <String>[];
  final repoAnswer = <String, (String?, String)>{};
  for (final MapEntry(key: rid, value: rm) in repos.entries) {
    final (String?, String) parsed;
    try {
      parsed = dwParseAnswer(answers[rid] ?? '');
    } on DwAnswerError catch (e) {
      errors.add('$rid: $e');
      continue;
    }
    if (parsed.$1 != null && !'abcd'.contains(parsed.$1!)) {
      errors.add('$rid: (${parsed.$1}) is not an option');
      continue;
    }
    repoAnswer[rid] = parsed;
    for (final gid in (rm['groups'] ?? '').split(',')) {
      repoOf[gid] = rid;
    }
  }
  final rows = <DwPlanRow>[];
  for (final g in groups) {
    final row = _planGroup(g, answers, repoOf, repoAnswer, unanswered, errors);
    if (row != null) rows.add(row);
  }
  // The questions of the rules for pull and reconcile (repo_skills.md § 2.4):
  // a conflict (DWC) and unpushed commits (DWU).
  for (final g in metas) {
    final kind = g['kind'];
    if (kind != 'conflict' && kind != 'unpushed') continue;
    final qid = g['id'] ?? '';
    final allowed = kind == 'conflict' ? 'abc' : 'ab';
    String? letter;
    try {
      letter = dwParseAnswer(answers[qid] ?? '').$1;
    } on DwAnswerError catch (e) {
      errors.add('$qid: $e');
      continue;
    }
    if (letter != null && !allowed.contains(letter)) {
      errors.add('$qid: ($letter) is not an option');
      continue;
    }
    if (letter == null && unanswered == 'recommended') {
      letter = g['rec'] ?? (kind == 'conflict' ? 'c' : 'b');
    }
    final action = kind == 'conflict'
        ? const {
                'a': 'conflict-theirs',
                'b': 'conflict-ours',
                'c': 'conflict-both',
              }[letter] ??
              'leave'
        : const {'a': 'push', 'b': 'leave'}[letter] ?? 'leave';
    rows.add(
      DwPlanRow(
        host: g['host'] ?? '',
        root: g['root'] ?? '',
        repo: g['repo'] ?? '',
        group: g['group'] ?? kind!,
        fingerprint: g['fp'] ?? '',
        action: action,
        message: '',
        qid: qid,
      ),
    );
  }
  return (rows: errors.isEmpty ? rows : const [], errors: errors);
}

DwPlanRow? _planGroup(
  Map<String, String> g,
  Map<String, String> answers,
  Map<String, String> repoOf,
  Map<String, (String?, String)> repoAnswer,
  String unanswered,
  List<String> errors,
) {
  final qid = g['id'] ?? '';
  final secret = g['group'] == 'secret';
  final allowed = secret ? 'bc' : 'abc';
  String? letter;
  String msg;
  try {
    (letter, msg) = dwParseAnswer(answers[qid] ?? '');
  } on DwAnswerError catch (e) {
    errors.add('$qid: $e');
    return null;
  }
  if (letter != null && !allowed.contains(letter)) {
    errors.add(
      '$qid: ($letter) is not an option for ${g['group']} files'
      '${secret ? ' - secret-like paths are never committed' : ''}',
    );
    return null;
  }
  if (letter == null) {
    final (rl, rmsg) = repoAnswer[repoOf[qid] ?? ''] ?? (null, '');
    if (rl != null && rl != 'd') {
      letter = rl;
      msg = rmsg;
      if (letter == 'a' && secret) letter = 'c';
    }
  }
  letter ??= unanswered == 'recommended' ? (g['rec'] ?? 'c') : 'c';
  final action = _action[letter]!;
  if (action == 'commit' && msg.isEmpty) msg = _unb64(g['msg'] ?? '');
  return DwPlanRow(
    host: g['host'] ?? '',
    root: g['root'] ?? '',
    repo: g['repo'] ?? '',
    group: g['group'] ?? '',
    fingerprint: g['fp'] ?? '',
    action: action,
    message: action == 'commit' ? msg : '',
    qid: qid,
  );
}

// ------------------------------------------------------------------ record

/// `record`: appends what `--apply` did ([rows]: question, host, repo,
/// group, action, result, detail) to the document at [doc].
void dwRecord(String doc, List<List<String>> rows, {DateTime? now}) {
  final out = [
    '',
    '## Applied - ${_stamp(now ?? DateTime.now())}',
    '',
    '| Question | Host | Repo | Group | Action | Result | Detail |',
    '| --- | --- | --- | --- | --- | --- | --- |',
  ];
  for (final r in rows) {
    final cells = [...r, ...List.filled(7, '')].take(7);
    out.add('| ${cells.map(_cell).join(' | ')} |');
  }
  out.add('');
  File(doc).writeAsStringSync(out.join('\n'), mode: FileMode.append);
}

/// The rows of a results TSV (`record --results`).
List<List<String>> dwReadResults(String tsv) => [
  for (final raw in tsv.split('\n'))
    if (raw.isNotEmpty) raw.split('\t'),
];
