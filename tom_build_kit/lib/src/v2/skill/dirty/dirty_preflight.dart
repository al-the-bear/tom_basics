/// The parts of `dirty_scan_lib.sh` the other skills call: the scan of this
/// host ([dwScanHost], `tom_dw_scan_tree`), the decision document from a
/// multi-host scan ([skillDirtyRenderDecisionDoc], `tom_dw_render_doc` /
/// `_fr_dirty_render`), the stop message ([skillDirtyAnnounce],
/// `tom_dw_announce` / `_fr_dirty_announce`) and the preflight of a skill
/// run on its own ([skillDirtyLocalPreflight], `tom_dw_local_preflight`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show BuildArtefacts, BuildArtefactsException;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart' show skillTomRoot;
import '../fleet_status/fleet_skill_support.dart';
import '../skill_fleet.dart';
import 'dirty_doc.dart';
import 'dirty_scan.dart';

/// The scan of this host, or why it could not be taken.
typedef DwHostScan = ({DwScan? scan, String? problem});

/// `tom_dw_scan_tree`: the classified scan of the root [root]; `problem`
/// (repos.yaml missing or not valid) when it could not be taken.
Future<DwHostScan> dwScanHost(
  String root, {
  DwClassifier classifier = const DwClassifier(),
  Map<String, String>? gitEnvironment,
  DateTime? now,
  bool readLeases = true,
}) async {
  try {
    final set = RepoSet.discover(root);
    if (set == null) {
      return (scan: null, problem: 'No repos.yaml at or above $root.');
    }
    final tomRoot =
        skillTomRoot(set.root, gitEnvironment ?? Platform.environment) ??
        set.root;
    final scan = await dwScanTree(
      set,
      classifier: classifier,
      env: gitEnvironment,
      now: now,
      usual: BuildArtefacts.load(tomRoot),
      tomRoot: tomRoot,
      readLeases: readLeases,
    );
    return (scan: scan, problem: null);
  } on ReposManifestException catch (e) {
    return (scan: null, problem: '$e');
  } on BuildArtefactsException catch (e) {
    return (scan: null, problem: 'the build-artefact list cannot be read: $e');
  } on FileSystemException catch (e) {
    return (
      scan: null,
      problem: 'repos.yaml cannot be read: ${e.message} (${e.path})',
    );
  }
}

/// The lines `tom_dw_scan_tree` logs when the scan did not finish.
void dwLogScanFailure(SkillLog log, String problem, {int exit = 2}) {
  log.error(
    'tom_dw_scan_tree: buildkit :skill-dirty-scan did not finish '
    '(exit $exit):',
  );
  for (final line in problem.split('\n')) {
    log.err.writeln('    $line');
  }
}

/// The scan TSV of one host: `<host>\t<row>` for every row of [rows]
/// (`awk -v h=<host> 'NF{print h "\t" $0}'`).
String dwScanTsv(String host, List<String> rows) => [
  for (final r in rows)
    if (r.trim().isNotEmpty) '$host\t$r',
].map((l) => '$l\n').join();

/// The scan TSV's name in `<root>/ztmp/`: `tom_dirty_work_<YYYYMMDD_HHMMSS>.tsv`
/// (the name `tom_dirty_work --apply` expects beside its document).
String dwScanTsvPath(String root, DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp =
      '${now.year.toString().padLeft(4, '0')}${two(now.month)}${two(now.day)}'
      '_${two(now.hour)}${two(now.minute)}${two(now.second)}';
  return p.join(root, 'ztmp', 'tom_dirty_work_$stamp.tsv');
}

/// Renders the decision document from a multi-host scan — the fleet run's
/// `_fr_dirty_render` and the lone run's `tom_dw_render_doc`.
///
/// [tsv] is a file of `<host>\t<scan row>` lines from every host (the rows
/// of `tom_dirty_work --scan` / `buildkit :skill-dirty-work --scan`, with or
/// without the kind columns; [dwScanTsv] makes one host's). The document is
/// written next to it, same name with `.md` instead of `.tsv`, and its path
/// is answered. [skill] is the skill that stopped (named in the text and in
/// the "re-run ... with --dirty=hold" line); [notScanned] lists the hosts
/// that returned no scan as `host=reason` (a bare `host` reads "not
/// scanned"); [tool] is the skill whose `--apply` carries the answers out;
/// [now] dates the document (default now, local time). Throws
/// [FileSystemException] when the scan cannot be read or the document not
/// written.
String skillDirtyRenderDecisionDoc({
  required String tsv,
  required String skill,
  List<String> notScanned = const [],
  String tool = 'tom_dirty_work',
  DateTime? now,
}) {
  final doc = tsv.endsWith('.tsv')
      ? '${tsv.substring(0, tsv.length - 4)}.md'
      : '$tsv.md';
  dwRenderFile(
    scanFile: tsv,
    outFile: doc,
    skill: skill,
    tool: tool,
    notScanned: notScanned,
    now: now,
  );
  return doc;
}

/// The stop message (`tom_dw_announce`; with [fleet] `_fr_dirty_announce`):
/// four or five `[warn]` lines on [log]'s stderr, then the contract line
/// `TOM_DIRTY_DECISION_DOC=<doc>` on its stdout. The agent running the
/// skill shows that file with tomAi_askInMdBrowser, then runs
/// `tom_dirty_work --apply <doc>`. A lone run of `tom_dirty_work` itself
/// (not [fleet]) leaves out the "re-run with --dirty=hold" lines.
void skillDirtyAnnounce(
  SkillLog log, {
  required String doc,
  required int files,
  required int groups,
  required String hosts,
  required String skill,
  bool fleet = false,
}) {
  log
    ..warn(
      '$skill: DECISION NEEDED — $files uncommitted file(s) in $groups '
      'group(s) on: $hosts',
    )
    ..warn(
      '  This skill does not commit work it did not make. Decide per group in:',
    )
    ..warn('    $doc');
  if (!fleet && skill == 'tom_dirty_work') {
    log.warn("  then: tom_dirty_work --apply '$doc'");
  } else {
    log
      ..warn(
        "  then: tom_dirty_work --apply '$doc'   and re-run $skill with "
        '--dirty=hold',
      )
      ..warn(
        '  (--dirty=hold: leave everything uncommitted where it is and go on).',
      );
  }
  log.echo('TOM_DIRTY_DECISION_DOC=$doc');
}

/// The preflight of a skill run on its own (`tom_dw_local_preflight`):
/// scans this host and, when there is uncommitted work and [mode]
/// is `ask`, writes the decision document and announces it. [mode] `usual`
/// (the usual rules, the root's `repo_skills.md` § 2.5): when every group is
/// a running todo's work the proposal table is logged and the run goes on
/// (0); a group no rule covers brings the document, as under `ask`.
///
/// Answers:
/// - `0`: nothing to decide; [mode] `hold`; a fleet run ([fleetRun], default
///   `TOM_FR_FLEET_RUN=1` in [environment]: the orchestrator asked already,
///   across every host); [dryRun] (only reported: one `[warn] ... DRY-RUN —
///   would stop ...` line); no root found. An unknown nested repository
///   alone is reported (one `[warn]` line), not a stop.
/// - `3`: the decision document was written to
///   `<root>/ztmp/tom_dirty_work_<YYYYMMDD_HHMMSS>.md` (its scan TSV beside
///   it) and announced; the last stdout line is
///   `TOM_DIRTY_DECISION_DOC=<path>`. The caller exits 3.
/// - `1`: the scan could not be taken (an `[err]` line ending
///   `the scan for uncommitted work could not be taken - nothing done`), or
///   the document could not be written.
///
/// [root] defaults to `ws_root` ([environment]'s `TOM_WS_ROOT`, else the
/// folder at or above [workingDirectory] holding `.tom/tom_root.yaml`);
/// [host] to `current_machine` of that root ([hostname] the name it is
/// matched with). [out] / [err] replace stdout / stderr, [quiet] drops the
/// `[info]` lines. [classifier] (the kinds' table and the freshness check),
/// [gitEnvironment] (what git runs with) and [now] are for tests.
Future<int> skillDirtyLocalPreflight({
  required String skill,
  required String mode,
  String? root,
  String? host,
  bool dryRun = false,
  bool quiet = false,
  bool? fleetRun,
  StringSink? out,
  StringSink? err,
  Map<String, String>? environment,
  String? workingDirectory,
  String? hostname,
  DwClassifier classifier = const DwClassifier(),
  Map<String, String>? gitEnvironment,
  DateTime? now,
  bool readLeases = true,
}) async {
  final env = environment ?? Platform.environment;
  final log = SkillLog(out: out, err: err, dryRun: dryRun, quiet: quiet);
  if (fleetRun ?? env['TOM_FR_FLEET_RUN'] == '1') return 0;
  if (mode == 'hold') return 0;
  final ws = root ?? fleetWsRoot(environment: env, cwd: workingDirectory);
  if (ws == null) return 0;
  final me = host ?? _machine(ws, hostname);
  final at = now ?? DateTime.now();
  final found = await dwScanHost(
    ws,
    classifier: classifier,
    gitEnvironment: gitEnvironment,
    now: at,
    readLeases: readLeases,
  );
  if (found.scan == null) {
    dwLogScanFailure(log, found.problem!);
    log.error(
      '$skill: the scan for uncommitted work could not be taken - '
      'nothing done',
    );
    return 1;
  }
  final scan = found.scan!;
  if (scan.unknown.isNotEmpty) {
    log.warn(
      '$skill: unknown nested repositories (no entry of repos.yaml; not '
      'touched): ${scan.unknown.map((u) => '$u ').join()}',
    );
  }
  if (scan.files == 0) return 0;
  if (dryRun) {
    log.warn(
      '$skill: DRY-RUN — would stop for a decision on ${scan.files} '
      'uncommitted file(s) in ${scan.groups} group(s)',
    );
    return 0;
  }
  if (mode == 'usual') {
    final table = dwCovered(dwReadScan(dwScanTsv(me, scan.rows())));
    if (table.covered) {
      log.info(
        "$skill: --dirty=usual - every uncommitted group is a running todo's "
        'work, left where it is:',
      );
      for (final l in table.lines) {
        log.err.writeln('    $l');
      }
      return 0;
    }
    log.warn(
      '$skill: --dirty=usual - a group no usual rule covers, the decision is '
      'yours:',
    );
    for (final l in table.lines.where((l) => l.startsWith('NOT COVERED'))) {
      log.err.writeln('    $l');
    }
  }
  final tsv = dwScanTsvPath(ws, at);
  try {
    Directory(p.dirname(tsv)).createSync(recursive: true);
    File(tsv).writeAsStringSync(dwScanTsv(me, scan.rows()));
    final doc = skillDirtyRenderDecisionDoc(tsv: tsv, skill: skill, now: at);
    skillDirtyAnnounce(
      log,
      doc: doc,
      files: scan.files,
      groups: scan.groups,
      hosts: me,
      skill: skill,
    );
    return 3;
  } on FileSystemException catch (e) {
    log.error('$skill: ${e.message} (${e.path})');
    return 1;
  }
}

/// `current_machine` of [root]: '' when the setup does not name this host
/// (the script's empty `$(current_machine)`).
String _machine(String root, String? hostname) {
  try {
    return fleetMachine(root, hostname: hostname);
  } on FleetSetupMissing {
    return '';
  }
}

/// The dirty-work preflight as the hook the code and reconcile skills take
/// (`SkillDirtyPreflight`): [skillDirtyLocalPreflight] on [root] as [host],
/// with [log]'s streams, dry run and quiet flag.
Future<int> Function(String skill, String mode) skillDirtyPreflightHook({
  required String root,
  required String host,
  required SkillLog log,
  Map<String, String>? environment,
  String? hostname,
}) =>
    (skill, mode) => skillDirtyLocalPreflight(
      skill: skill,
      mode: mode,
      root: root,
      host: host,
      dryRun: log.dryRun,
      quiet: log.quiet,
      out: log.out,
      err: log.err,
      environment: environment,
      hostname: hostname,
      gitEnvironment: environment,
    );
