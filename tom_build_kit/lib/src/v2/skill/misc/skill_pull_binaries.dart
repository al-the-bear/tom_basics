/// `tom_pull_binaries` (`.claude/skills/tom_pull_binaries/tom_pull_binaries.sh`):
/// L2 (`tom_binaries`, the `kind: binaries` entry for this host) synced with
/// "latest wins" — fetched, then reset hard to its origin's default branch.
/// Refused when the clone's history is unrelated to origin's (origin was
/// recreated) and when it holds commits origin lacks (a build whose push
/// failed: pushed with `tom_push_binaries`, never reset away). Afterwards
/// only that commit is kept on disk ([binariesTrim]: a full clone becomes a
/// depth-1 one, the old objects are pruned). A missing clone is skipped.
library;

import 'dart:io';

import '../ai/ai_paths.dart';
import '../code/skill_git.dart';
import '../code/skill_log.dart';

/// The skill's name in its messages.
const skillPullBinariesName = 'tom_pull_binaries';

/// One run of `tom_pull_binaries` on the root [root] as host [host].
class SkillPullBinaries {
  SkillPullBinaries({required this.root, required this.host, required this.git})
    : paths = AiPaths(root: root, host: host, git: git);

  final String root;
  final String host;
  final SkillGit git;

  /// Where `tom_binaries` is (`tom_binaries_path`) and the unrelated-history
  /// refusal (`tom_binaries_refuse_unrelated`).
  final AiPaths paths;

  SkillLog get log => git.log;

  /// The skill after its preamble: 0 at origin or not cloned, 1 failed.
  Future<int> run() async {
    final repo = paths.binariesPath();
    if (repo == null) return 1;
    final rc = await pullOne(repo) ? 0 : 1;
    if (rc != 0) {
      log.stepDone(skillPullBinariesName, 1, 'see above');
    } else if (!_isDir('$repo/.git')) {
      log.stepDone(skillPullBinariesName, 0, 'skipped (not cloned)');
    } else {
      log.stepDone(skillPullBinariesName, 0, 'at origin');
    }
    return rc;
  }

  static bool _isDir(String path) => Directory(path).existsSync();

  /// `pull_one <clone>`: `true` pulled or not cloned, `false` failed.
  Future<bool> pullOne(String binaries) async {
    final name = binaries.split('/').last;
    if (!_isDir('$binaries/.git')) {
      log.info('tom_pull_binaries: no clone at $binaries — skipping');
      return true;
    }
    final g = git.at(binaries);
    final head = await g.run([
      'symbolic-ref',
      '--short',
      'refs/remotes/origin/HEAD',
    ]);
    var branch = head.exitCode == 0
        ? '${head.stdout}'.trim().replaceFirst(RegExp('^origin/'), '')
        : '';
    if (branch.isEmpty) branch = 'main';
    log.info('tom_pull_binaries: $binaries (origin/$branch)');
    if (!await git.tomRun(binaries, ['fetch', 'origin', branch])) {
      log.error('tom_pull_binaries: $name: fetch failed');
      return false;
    }
    if (!log.dryRun) {
      if (await paths.binariesRefuseUnrelated(
        skillPullBinariesName,
        binaries,
        'origin/$branch',
      )) {
        return false;
      }
      if (!await _noUnpushed(binaries, name, branch)) return false;
    }
    if (!await git.tomRun(binaries, ['reset', '--hard', 'origin/$branch'])) {
      log.error('tom_pull_binaries: $name: reset --hard failed');
      return false;
    }
    await paths.binariesTrimLogged(skillPullBinariesName, binaries, branch);
    final short = await g.run(['rev-parse', '--short', 'HEAD']);
    log.info(
      'tom_pull_binaries: $name at '
      '${short.exitCode == 0 ? '${short.stdout}'.trim() : '?'}',
    );
    return true;
  }

  /// A build committed here but not on origin is named, never reset away.
  Future<bool> _noUnpushed(String binaries, String name, String branch) async {
    final r = await git.at(binaries).run([
      'log',
      '--oneline',
      'origin/$branch..HEAD',
    ]);
    final unpushed = [
      for (final l in '${r.stdout}'.split('\n'))
        if (l.isNotEmpty) l,
    ];
    if (unpushed.isEmpty) return true;
    log.error(
      'tom_pull_binaries: $name holds ${unpushed.length} commit(s) not on '
      'origin - not reset:',
    );
    for (final l in unpushed.take(5)) {
      log.err.writeln('    $l');
    }
    log.error(
      "  push them with tom_push_binaries (or drop them: git -C '$binaries' "
      'reset --hard origin/$branch)',
    );
    return false;
  }
}
