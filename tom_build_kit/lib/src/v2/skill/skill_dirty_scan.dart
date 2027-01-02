/// `buildkit :skill-dirty-scan`: the scan behind `tom_dirty_work`
/// (buildkit_ws_commands.md § 1.6; `tom_dw_scan_tree` of
/// `.claude/skills/_lib/dirty_scan_lib.sh`): per repository the code, fork
/// and upstream entries (deepest first, each followed by its run worktrees
/// under `.worktrees/`), then the root — every uncommitted path in its group
/// (secret / generated / modified / new) with the group's fingerprint, and the
/// repositories that are no entry. `_ai` and `tom_binaries` are not scanned.
/// Read-only; the decision document stays in the skill.
///
/// The rules for pull and reconcile (the root's `repo_skills.md` § 2.4):
/// the local commits on no remote that change real files are listed (rule
/// 6), the untracked files that are not ignored are the group `new` (rule
/// 8); with `--role peer` (or `TOM_FR_ROLE=peer`) a modified build artefact
/// is left out of the groups, as the reconcile puts it back (rule 4).
///
/// `--rows` prints the rows of `tom_dirty_work --scan` byte for byte;
/// `--json` the run report with a `scan` section (`buildkit help
/// skill-json`); `--baseline` (a file) records every path uncommitted now
/// (`tom_dirty_work --baseline`), for `:skill-reconcile-code --own-since`.
/// Exit 0.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show BuildArtefacts, BuildArtefactsException;

import 'code/skill_artefacts.dart';
import 'code/skill_repo_steps.dart' show skillTomRoot;
import 'dirty/dirty_usual.dart';
import 'skill_common.dart';
import 'skill_messages.dart';

/// `:skill-dirty-scan` (see the library comment).
class SkillDirtyScanExecutor extends CommandExecutor {
  SkillDirtyScanExecutor({this.out, this.now, this.gitEnvironment});

  final StringSink? out;
  final DateTime? now;
  final Map<String, String>? gitEnvironment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            ':skill-dirty-scan runs over the whole tree, without the traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final opts = args.optionsFor('skill-dirty-scan');
    final json = opts['json'] == true;
    final baseline = opts['baseline'] as String?;
    final started = now ?? DateTime.now();
    final env = gitEnvironment ?? Platform.environment;
    final role = skillRoleOf(opts['role'] as String?, env);
    if (role == null) {
      sink.writeln(
        "Error: --role must be driver or peer (got '${opts['role'] ?? env['TOM_FR_ROLE']}').",
      );
      return ToolResult.failure(
        '--role: ${opts['role'] ?? env['TOM_FR_ROLE']}',
        exitCode: ReportExitCode.refused,
      );
    }
    final given = [
      if (baseline != null) ...['--baseline', baseline],
      if (role == SkillRole.peer) '--role=peer',
    ];
    final found = await skillDiscover(
      args: args,
      command: ':skill-dirty-scan',
      given: given,
      json: json,
      sink: sink,
      started: started,
    );
    if (found.refused != null) return found.refused!;
    final set = found.set!;

    if (baseline != null) {
      final file = p.isAbsolute(baseline)
          ? baseline
          : p.join(set.root, baseline);
      if (args.dryRun) {
        sink.writeln('Would write the baseline to $file.');
        return const ToolResult.success();
      }
      final n = await skillWriteBaseline(set, file, env: gitEnvironment);
      sink.writeln('Baseline: $n uncommitted path(s) recorded in $file.');
      return const ToolResult.success();
    }

    final tomRoot = skillTomRoot(set.root, env);
    final BuildArtefacts kinds;
    try {
      kinds = BuildArtefacts.load(tomRoot ?? set.root);
    } on BuildArtefactsException catch (e) {
      sink.writeln('Error: the build-artefact list cannot be read: $e');
      return ToolResult.failure(
        'build artefacts: $e',
        exitCode: ReportExitCode.refused,
      );
    }
    final scan = await skillScanTree(
      set,
      env: gitEnvironment,
      now: started,
      role: role,
      artefacts: kinds,
      tomRoot: tomRoot,
    );
    if (opts['repair'] == true) {
      // Rule 1's repair (the usual rules): the driver commits the missing
      // .gitignore lines; a peer takes the driver's committed state.
      if (role == SkillRole.peer) return const ToolResult.success();
      for (final r in scan.repos) {
        if (r.ignored.isEmpty || upstreamOf(set, r.abs)) continue;
        final names = {
          for (final f in r.ignored.keys)
            f.substring(0, f.length - 1).split('/').last,
        };
        final line = await skillRepairNeverTracked(
          r.abs,
          r.abs == set.root ? '.' : r.disp,
          names,
          dryRun: args.dryRun,
          env: gitEnvironment,
        );
        if (line != null) sink.writeln(line);
      }
      return const ToolResult.success();
    }
    scan.owners.addAll(
      await skillOwnersOf(
        [
          for (final r in scan.repos)
            (
              abs: r.abs,
              disp: r.disp,
              groups: {
                for (final g in r.groups)
                  g.group: [for (final f in g.files) f.path],
              },
            ),
        ],
        await skillLoadClaims(
          tomRoot: tomRoot ?? set.root,
          dirty: [
            for (final r in scan.repos)
              if (r.groups.isNotEmpty) r.abs,
          ],
          env: gitEnvironment,
          readLeases: opts['no-leases'] != true,
        ),
        env: gitEnvironment,
      ),
    );
    final names = RepoNames([
      for (final r in scan.repos) r.abs == set.root ? '' : r.disp,
    ]);
    final report = RunReport(
      tool: 'buildkit',
      command: ':skill-dirty-scan',
      root: set.root,
      host: set.host,
      started: started,
      given: given,
      names: names,
    );
    report.lookedAt.addAll([
      for (final r in scan.repos) r.abs == set.root ? '' : r.disp,
    ]);
    for (final r in scan.repos) {
      if (r.unpushed.isNotEmpty) {
        report.add(
          skillUnpushed.raise(
            repository: r.abs == set.root ? '' : r.disp,
            finding:
                '${r.unpushed.length} local commit(s) with real changes on '
                'no remote.',
            evidence: [
              ReportEvidence('commits', [
                for (final u in r.unpushed)
                  '${u.sha.substring(0, 12)} ${u.subject}',
              ]),
            ],
            state: 'Left where they are.',
          ),
        );
      }
      if (r.groups.isEmpty) continue;
      report.add(
        skillUncommitted.raise(
          repository: r.abs == set.root ? '' : r.disp,
          finding:
              '${r.files} uncommitted file(s) in ${r.groups.length} group(s).',
          evidence: [
            for (final g in r.groups)
              ReportEvidence(g.group, [
                for (final f in g.files) '${f.xy} ${f.path}',
              ], label: '${g.group} (${g.fingerprint}):'),
          ],
          state: 'Left where it is.',
        ),
      );
    }
    if (scan.unknown.isNotEmpty) {
      report.add(
        skillUnknownSeen.raise(
          finding:
              '${scan.unknown.length} repositor${scan.unknown.length == 1 ? 'y' : 'ies'} '
              'under the root that repos.yaml does not list:',
          evidence: [ReportEvidence('paths', scan.unknown)],
          state: 'Not scanned.',
        ),
      );
    }
    if (opts['rows'] == true) {
      sink.writeln(scan.rows().join('\n'));
    } else if (json) {
      sink.writeln(skillJson(report, 'scan', scan.toJson()));
    } else {
      sink.writeln(report.renderText(verbose: args.verbose));
    }
    return const ToolResult.success();
  }
}

/// Whether [abs] is an upstream entry of [set] (pinned: nothing is ever
/// committed there).
bool upstreamOf(RepoSet set, String abs) =>
    skillEntries(set, kinds: {'upstream'}).any((e) => e.abs == abs);
