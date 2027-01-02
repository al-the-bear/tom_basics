/// The `_ai` merge drivers before a merge in `_ai`: the parts of
/// `.claude/skills/_lib/merge_drivers_lib.sh` the AI skills call —
/// `tom_register_ai_merge_drivers`, `tom_check_ai_merge_drivers` and
/// `tom_refresh_merge_attributes`.
///
/// The drivers are buildkit's (build_tom 04_wst3, 04_wst21): registered in
/// the global git configuration as
/// `"<buildkit>" :merge-driver <driver> %O %A %B %L %P` (the running
/// buildkit, else the one on the PATH) and probed by behaviour through the
/// line git runs, in Dart (`merge_driver_probe.dart`). The skills' bash
/// library registers the same lines, so a host keeps one set whichever tool
/// runs.
library;

import '../../merge_drivers/merge_driver_probe.dart';
import '../../merge_drivers/merge_drivers.dart' show aiMergeDriverTitles;
import '../../ws/ws_common.dart';
import '../code/skill_git.dart';
import '../code/skill_log.dart';
import 'ai_paths.dart';

/// `TOM_AI_MERGE_DRIVERS`: `<driver>` → the `merge.<driver>.name` git shows.
const aiMergeDrivers = aiMergeDriverTitles;

/// The `_ai` merge drivers of one run.
class AiMergeDrivers {
  AiMergeDrivers(
    this.paths, {
    required this.skillsLib,
    this.environment,
    this.buildkit,
  });

  /// Where the run works (its git and log).
  final AiPaths paths;

  /// The skills' library (`_tom_lib_dir`).
  final String skillsLib;

  /// The environment git and the drivers run with.
  final Map<String, String>? environment;

  /// The buildkit git runs the drivers through; default the running
  /// buildkit, else the one on the PATH.
  final String? buildkit;

  /// The drivers [register] registered last (the probe's list).
  final registered = <String>[];

  SkillGit get git => paths.git;
  SkillLog get log => paths.log;

  /// `tom_register_ai_merge_drivers`: the six drivers in the global git
  /// configuration, run through buildkit; `false` when there is no buildkit
  /// or git config fails.
  Future<bool> register() async {
    registered.clear();
    final bk = resolveBuildkit(given: buildkit, environment: environment);
    if (bk == null) {
      log.error(
        'no buildkit to run the _ai merge drivers (none on the PATH): put '
        'the binaries layer on the PATH (buildkit :ws-install).',
      );
      return false;
    }
    final drivers = aiMergeDrivers.keys.toList();
    final problem = registerMergeDrivers(bk, drivers, environment: environment);
    if (problem != null) {
      log.error(problem);
      return false;
    }
    registered.addAll(drivers);
    return true;
  }

  /// `tom_check_ai_merge_drivers`: register, then probe every registered
  /// driver by behaviour through the line git runs; `false` (a hard stop: do
  /// not merge) when either fails.
  Future<bool> check() async {
    if (!await register()) {
      log.error('could not register the _ai merge drivers from this checkout.');
      return false;
    }
    final failures = <String>[];
    for (final d in registered) {
      final line = registeredMergeDriver(d, environment: environment);
      if (line == null) {
        failures.add('FAIL $d: not registered in global git config');
        continue;
      }
      final (ok, reason) = await probeMergeDriver(
        d,
        line,
        environment: environment,
      );
      if (!ok) failures.add('FAIL $d: $reason');
    }
    if (failures.isEmpty) return true;
    log.error('the _ai merge drivers failed their probe on this machine:');
    for (final line in failures) {
      log.error('    $line');
    }
    log.error(
      '  A failing ai-yaml-smart drops one side of every *.todo.yaml; do not merge.',
    );
    log.error(
      '  The drivers run through buildkit (buildkit :merge-drivers --check).',
    );
    return false;
  }

  /// `tom_refresh_merge_attributes <repo> <ref>`: fast-forwards [repo]'s
  /// `.gitattributes` to [ref]'s and commits it before [ref] is merged, so a
  /// driver binding the merge delivers governs that merge. A no-op when
  /// there is nothing to adopt, the file is locally modified, or both sides
  /// changed it; a failure is restored and the merge proceeds.
  Future<void> refreshMergeAttributes(String repo, String ref) async {
    const ga = '.gitattributes';
    final g = git.at(repo);
    Future<String> obj(String spec) =>
        g.out(['rev-parse', '--verify', '--quiet', spec]);
    final inc = await obj('$ref:$ga');
    if (inc.isEmpty) return;
    final head = await obj('HEAD:$ga');
    if (inc == head) return;
    if ((await g.out(['status', '--porcelain', '--', ga])).isNotEmpty) {
      log.info(
        '  .gitattributes locally modified in $repo — leaving merge-driver '
        'refresh to the merge',
      );
      return;
    }
    final mb = await g.out(['merge-base', 'HEAD', ref]);
    if (mb.isNotEmpty) {
      final base = await obj('$mb:$ga');
      if (base.isNotEmpty && head != base) {
        log.info(
          '  .gitattributes diverged on both sides in $repo — leaving to merge',
        );
        return;
      }
    }
    log.info(
      '  refreshing .gitattributes merge-driver rules from $ref in $repo',
    );
    if (!await git.tomRun(repo, ['checkout', ref, '--', ga])) {
      log.warn(
        '  .gitattributes refresh checkout failed in $repo — continuing',
      );
      await _restore(g, ga);
      return;
    }
    if (!await git.tomRun(repo, [
      'commit',
      '-m',
      'chore(_ai): refresh .gitattributes merge drivers from $ref (pre-merge guard)',
      '--',
      ga,
    ])) {
      log.warn(
        '  .gitattributes refresh commit failed in $repo — restoring and continuing',
      );
      await _restore(g, ga);
    }
  }

  static Future<void> _restore(WsGit g, String ga) async {
    await g.run(['reset', '-q', 'HEAD', '--', ga]);
    await g.run(['checkout', '--', ga]);
  }
}
