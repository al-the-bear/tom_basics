/// `buildkit :skill-push-binaries`: tom_binaries committed and pushed as
/// `tom_push_binaries` does (`.claude/skills/tom_push_binaries`):
///
/// 1. `git add -A`; nothing staged and nothing unpushed: nothing to do.
/// 2. One commit, `chore: refresh binaries (<platforms>) at <iso time>` (the
///    platforms of the staged paths, never the host: tom_binaries is public).
/// 3. Fetch; a clone whose history shares no commit with origin's is refused
///    (origin was recreated; rebasing would publish the old history).
/// 4. Rebase onto what the other platforms pushed; a path both sides changed
///    (the same platform built elsewhere too) is taken from this build.
/// 5. Push, never forced; when origin moved meanwhile, fetch, rebase and push
///    again, three rounds at most.
/// 6. Keep only the pushed commit on disk ([binariesTrim], al_the_bear
///    diskcare3); the fetches of step 3 stay unlimited, so the rebase finds
///    the common ancestor even in a depth-1 clone.
///
/// Without `--json` the command is the skill itself ([SkillPushBinaries]:
/// the script's log lines and exit codes); with `--json` it writes the run
/// report of [SkillPushBinariesRun].
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../skill/ai/ai_paths.dart';
import '../skill/code/skill_git.dart';
import '../skill/code/skill_log.dart';
import '../ws/ws_common.dart';
import 'package:tom_build_kit_base/commands.dart';

/// One push of tom_binaries.
class SkillPushBinariesRun {
  SkillPushBinariesRun({
    required this.binaries,
    this.dryRun = false,
    DateTime? now,
    this.gitEnvironment,
  }) : now = now ?? DateTime.now();

  final String binaries;
  final bool dryRun;
  final DateTime now;
  final Map<String, String>? gitEnvironment;
  late final RunReport report;

  /// `pushed`, `would push` (dry run), `no-op`, `not cloned` or `failed`.
  String outcome = 'failed';

  WsGit get _g => WsGit(binaries, gitEnvironment);

  String get _iso {
    final t = now.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:'
        '${two(t.minute)}:${two(t.second)}Z';
  }

  Future<RunReport> run() async {
    report = RunReport(
      tool: 'buildkit',
      command: ':skill-push-binaries',
      root: binaries,
      host: Platform.localHostname,
      started: now,
      given: const [],
      names: RepoNames(const ['']),
    );
    if (!Directory(p.join(binaries, '.git')).existsSync()) {
      // As tom_push_binaries: a host without the clone has nothing to push.
      outcome = 'not cloned';
      return report;
    }
    report.lookedAt.add('');
    final g = _g;
    var branch = (await g.out([
      'symbolic-ref',
      '--short',
      'refs/remotes/origin/HEAD',
    ])).replaceFirst('origin/', '');
    if (branch.isEmpty) branch = 'main';

    // 1. Stage; nothing to do?
    if (dryRun) {
      final status = await g.out(['status', '--porcelain']);
      final unpushed = await g.out(['rev-list', '@{u}..']);
      if (status.isEmpty && unpushed.isEmpty) {
        outcome = 'no-op';
        return report;
      }
      report.changed(
        ReportDone('', [
          if (status.isNotEmpty)
            'would commit ${status.split('\n').length} path(s)',
          'would fetch, rebase onto origin/$branch and push',
        ]),
      );
      outcome = 'would push';
      return report;
    }
    await g.run(['add', '-A']);
    final staged = await g.out(['diff', '--cached', '--name-only']);
    if (staged.isEmpty) {
      if ((await g.out(['rev-list', '@{u}..'])).isEmpty) {
        outcome = 'no-op';
        return report;
      }
    } else {
      // 2. One commit, named by the platforms.
      final platforms = <String>{
        for (final f in staged.split('\n'))
          if (f.split('/').length > 2 &&
              (f.startsWith('tom/') || f.startsWith('sqlite_vec/')))
            f.split('/')[1],
      }.toList()..sort();
      final msg =
          'chore: refresh binaries (${platforms.isEmpty ? 'other files' : platforms.join(',')}) at $_iso';
      final c = await g.run(['commit', '-q', '-m', msg]);
      if (c.exitCode != 0) {
        return _fail('The commit failed: ${WsGit.text(c)}');
      }
      report.changed(
        ReportDone('', [
          'committed ${staged.split('\n').length} path(s): $msg',
        ], files: staged.split('\n')),
      );
    }

    // 3.-5. Fetch, rebase, push; three rounds.
    for (var round = 1; round <= 3; round++) {
      final f = await g.run(['fetch', '-q', 'origin', branch]);
      if (f.exitCode != 0) return _fail('git fetch failed: ${WsGit.text(f)}');
      final remote = 'origin/$branch';
      if (await g.hasRef('HEAD') &&
          !await g.ok(['merge-base', 'HEAD', remote])) {
        outcome = 'failed';
        report.add(
          binUnrelated.raise(
            finding:
                "HEAD shares no commit with $remote (origin's history was "
                'replaced).',
            evidence: [
              ReportEvidence('commands', [
                "rm -rf '$binaries' && git -C '${p.dirname(binaries)}' clone "
                    '${await g.originUrl()}',
              ], label: 'Fresh clone:'),
            ],
            state: 'Nothing was pushed; the build is committed here.',
          ),
        );
        return report;
      }
      final behind =
          int.tryParse(await g.out(['rev-list', '--count', 'HEAD..$remote'])) ??
          0;
      if (behind > 0 && !await _rebase(g, remote)) {
        return _fail(
          'The rebase onto $remote could not be completed; aborted.',
        );
      }
      final push = await g.run(['push', '-q', 'origin', branch]);
      if (push.exitCode == 0) {
        outcome = 'pushed';
        final kept = await binariesTrim(g, branch);
        report.changed(
          ReportDone('', [
            'pushed to origin/$branch'
                '${behind > 0 ? ' (rebased onto $behind commit(s) of other platforms)' : ''}',
            kept == null
                ? 'only the pushed commit kept on disk'
                : 'history kept: $kept',
          ]),
        );
        return report;
      }
    }
    return _fail(
      'The push was still rejected after 3 rounds of fetch and rebase.',
    );
  }

  /// Rebases onto [remote]; a path both sides changed is taken from this
  /// build ("theirs" during a rebase is the commit replayed).
  Future<bool> _rebase(WsGit g, String remote) async {
    if (await g.ok(['rebase', '-q', remote])) return true;
    for (var guard = 0; guard < 50; guard++) {
      if (!await _rebasing(g)) break;
      final conflicts = (await g.out([
        'diff',
        '--name-only',
        '--diff-filter=U',
      ])).split('\n').where((f) => f.isNotEmpty);
      for (final f in conflicts) {
        if (await g.ok(['cat-file', '-e', ':3:$f'])) {
          await g.run(['checkout', '-q', '--theirs', '--', f]);
          await g.run(['add', '--', f]);
        } else {
          await g.run(['rm', '-q', '--cached', '--', f]);
          final file = File(p.join(binaries, f));
          if (file.existsSync()) file.deleteSync();
        }
      }
      final cont = await Process.run(
        'git',
        ['rebase', '--continue'],
        workingDirectory: binaries,
        environment: {...?gitEnvironment, 'GIT_EDITOR': 'true'},
      );
      if (cont.exitCode == 0 && !await _rebasing(g)) return true;
    }
    if (await _rebasing(g)) {
      await g.run(['rebase', '--abort']);
      return false;
    }
    return true;
  }

  Future<bool> _rebasing(WsGit g) async =>
      (await wsOperationInProgress(g)) == 'a rebase';

  RunReport _fail(String why) {
    outcome = 'failed';
    report.add(
      binPushFailed.raise(
        finding: why,
        state: 'Nothing was forced; what is committed stays here.',
      ),
    );
    return report;
  }
}

/// The skill's name in its log lines.
const skillPushBinariesName = 'tom_push_binaries';

/// Waits [seconds] (the script's `sleep`); tests may pass their own.
typedef SkillPushSleep = Future<void> Function(double seconds);

Future<void> _sleep(double seconds) => seconds <= 0
    ? Future<void>.value()
    : Future<void>.delayed(Duration(milliseconds: (seconds * 1000).round()));

/// `tom_push_binaries.sh` line for line (`:skill-push-binaries` without
/// `--json`): the same log lines on the same streams, the same exit codes.
///
/// * `commit_one`: `git add -A`; a clean tree without unpushed commits is a
///   no-op; else one commit
///   `chore: refresh binaries (<platforms>) at <iso date>` (the platforms of the staged paths under `tom/` and
///   `sqlite_vec/`, never the host).
/// * `rebase_onto_origin`: fetch; a history unrelated to origin's is
///   refused (`tom_binaries_refuse_unrelated`); behind origin, the build is
///   rebased onto it — a rebase git refuses before it starts is tried again
///   `TOM_BIN_REBASE_TRIES` times (default 6), `TOM_BIN_REBASE_WAIT`
///   seconds apart (default 10); a path both sides changed is taken from
///   this build; the rebase counts only when HEAD contains origin.
/// * `push_one`: push, never forced; origin moved meanwhile: fetch, rebase
///   and push again, three rounds; once pushed, only that commit stays on
///   disk (`tom_binaries_trim`, [binariesTrim]).
class SkillPushBinaries {
  SkillPushBinaries({
    required this.binaries,
    required this.git,
    Map<String, String>? environment,
    this._now,
    SkillPushSleep? sleep,
  }) : env = environment ?? Platform.environment,
       _sleepFor = sleep ?? _sleep;

  /// The clone (`tom_binaries_path`, or `--binaries`).
  final String binaries;

  /// Git with the run's log.
  final SkillGit git;

  /// The environment `TOM_BIN_REBASE_TRIES` / `TOM_BIN_REBASE_WAIT` are
  /// read from.
  final Map<String, String> env;

  final DateTime? _now;
  final SkillPushSleep _sleepFor;

  SkillLog get log => git.log;

  /// `PUSHED`: pushes made (0 or 1).
  int pushed = 0;

  String _branch = 'main';
  bool _nothingToPush = false;
  String _rebaseOut = '';

  String get _name => p.basename(binaries);

  bool get _cloned => Directory(p.join(binaries, '.git')).existsSync();

  /// The script after `tom_binaries_path`: 0 pushed, no-op or not cloned,
  /// 1 failed — with its `tom_step_done` line.
  Future<int> run() async {
    final rc = await pushOne() ? 0 : 1;
    if (rc != 0) {
      log.stepDone(skillPushBinariesName, 1, 'see above');
    } else if (!_cloned) {
      log.stepDone(skillPushBinariesName, 0, 'skipped (not cloned)');
    } else if (pushed == 0) {
      log.stepDone(skillPushBinariesName, 0, 'no-op');
    } else {
      log.stepDone(skillPushBinariesName, 0, 'pushed');
    }
    return rc;
  }

  /// `push_one`: `true` pushed, no-op or not cloned; `false` failed.
  Future<bool> pushOne() async {
    if (!_cloned) {
      log.info('$skillPushBinariesName: no clone at $binaries — skipping');
      return true;
    }
    final head = await _capture([
      'symbolic-ref',
      '--short',
      'refs/remotes/origin/HEAD',
    ], passErr: false);
    final branch = _stripped(head).replaceFirst(RegExp('^origin/'), '');
    _branch = branch.isEmpty ? 'main' : branch;
    if (!await commitOne()) return false;
    if (_nothingToPush) return true;
    for (var attempt = 1; ; attempt++) {
      if (!await rebaseOntoOrigin()) return false;
      if (await git.tomRun(binaries, ['push', 'origin', _branch])) {
        log.info('$skillPushBinariesName: $_name: pushed');
        pushed++;
        // tom_binaries_trim: only the pushed commit stays on disk.
        if (git.dryRun) {
          log.info(
            "DRY-RUN: $skillPushBinariesName: would keep only origin/$_branch's "
            'newest commit in $binaries',
          );
        } else {
          final kept = await binariesTrim(git.at(binaries), _branch);
          if (kept != null) log.warn('$skillPushBinariesName: $_name: $kept');
        }
        return true;
      }
      if (attempt >= 3) {
        log.error(
          '$skillPushBinariesName: $_name: push still rejected after '
          '$attempt fetch+rebase rounds - nothing forced; re-run later',
        );
        return false;
      }
      log.warn(
        '$skillPushBinariesName: origin moved meanwhile - fetch + rebase '
        'again (round ${attempt + 1})',
      );
    }
  }

  /// `commit_one`: `true` committed or nothing to commit (then
  /// [_nothingToPush] says whether unpushed commits remain), `false` failed.
  Future<bool> commitOne() async {
    _nothingToPush = false;
    if (!await git.tomRun(binaries, ['add', '-A'])) {
      log.error('$skillPushBinariesName: add failed in $binaries');
      return false;
    }
    if (_stripped(await _capture(['status', '--porcelain'])).isEmpty) {
      final unpushed = await _capture(['rev-list', '@{u}..'], passErr: false);
      if (_stripped(unpushed).isEmpty) {
        log.info(
          '$skillPushBinariesName: $_name: clean + no unpushed commits — '
          'no-op',
        );
        _nothingToPush = true;
        return true;
      }
      log.info(
        '$skillPushBinariesName: $_name: clean working tree, but unpushed '
        'commits exist',
      );
      return true;
    }
    final staged = await _capture(['diff', '--cached', '--name-only']);
    final platforms = skillPushBinariesPlatforms(staged);
    final msg =
        'chore: refresh binaries (${platforms.isEmpty ? 'other files' : platforms}) '
        'at ${skillIsoDate(_now)}';
    if (!await git.tomRun(binaries, ['commit', '-m', msg])) {
      log.error('$skillPushBinariesName: commit failed in $binaries');
      return false;
    }
    return true;
  }

  /// `rebase_onto_origin`: `true` when this build sits on origin (or the
  /// dry run), `false` after the lines saying why.
  Future<bool> rebaseOntoOrigin() async {
    if (!await git.tomRun(binaries, ['fetch', '-q', 'origin', _branch])) {
      return false;
    }
    if (log.dryRun) return true;
    final remote = 'origin/$_branch';
    if (await AiPaths(
      root: p.dirname(binaries),
      host: '',
      git: git,
    ).binariesRefuseUnrelated(skillPushBinariesName, binaries, remote)) {
      log.error(
        '  nothing pushed; rebuild this platform\'s binaries in the fresh '
        'clone and push from there',
      );
      return false;
    }
    final count = await _capture([
      'rev-list',
      '--count',
      'HEAD..$remote',
    ], passErr: false);
    final behind = int.tryParse(_stripped(count).trim()) ?? 0;
    if (behind == 0) return true;
    log.info(
      '$skillPushBinariesName: $behind commit(s) on origin (other platforms) '
      '- rebasing this build onto them',
    );
    _rebaseOut = '';
    if (!await _startRebase(remote)) return false;
    await _resolveConflicts();
    if (_rebasing) {
      await _capture(['rebase', '--abort'], passErr: false);
      log.error(
        '$skillPushBinariesName: rebase onto origin could not be completed - '
        'aborted, nothing pushed',
      );
      return false;
    }
    final contains = await git.log.passThrough('git', [
      '-C',
      binaries,
      'merge-base',
      '--is-ancestor',
      remote,
      'HEAD',
    ], environment: git.environment);
    if (contains != 0) {
      log.error(
        '$skillPushBinariesName: after the rebase HEAD still lacks $remote - '
        'nothing pushed. git said:',
      );
      _indented(_rebaseOut.isEmpty ? '(nothing)' : _rebaseOut);
      return false;
    }
    return true;
  }

  /// The rebase, tried again while git refuses it before it starts:
  /// `false` after the lines saying why once the tries are used up.
  Future<bool> _startRebase(String remote) async {
    final rawTries = env['TOM_BIN_REBASE_TRIES'] ?? '';
    final rawWait = env['TOM_BIN_REBASE_WAIT'] ?? '';
    final max = rawTries.isEmpty ? 6 : int.tryParse(rawTries.trim()) ?? 0;
    final wait = rawWait.isEmpty ? '10' : rawWait;
    for (var tries = 0; ;) {
      await _capture(['update-index', '-q', '--refresh'], passErr: false);
      final r = await _combined(['rebase', '-q', remote]);
      _rebaseOut = r.out;
      if (r.exitCode == 0 || _rebasing) return true;
      tries++;
      if (tries >= max) {
        await _cannotStart(remote, tries);
        return false;
      }
      log.warn(
        '$skillPushBinariesName: the rebase could not start '
        '(${_firstLineOf(_rebaseOut)}) - try ${tries + 1}/$max in ${wait}s',
      );
      await _sleepFor(double.tryParse(wait.trim()) ?? 0);
    }
  }

  Future<void> _cannotStart(String remote, int tries) async {
    log.error(
      '$skillPushBinariesName: the rebase onto $remote could not start '
      '($tries tries) - nothing pushed. git said:',
    );
    _indented(_rebaseOut);
    final status = _stripped(
      await _capture(['status', '--porcelain'], passErr: false),
    );
    if (status.isEmpty) return;
    log.error(
      '  what git sees as changed (a file another program holds open, on '
      'Windows):',
    );
    _indented(status.split('\n').take(10).join('\n'));
  }

  /// The conflicts of a rebase in progress: this build wins each path
  /// ("theirs" during a rebase is the commit replayed); 50 rounds at most.
  Future<void> _resolveConflicts() async {
    for (var guard = 1; _rebasing && guard <= 50; guard++) {
      final conflicts = await _capture([
        'diff',
        '--name-only',
        '--diff-filter=U',
      ]);
      for (final f in conflicts.split('\n')) {
        if (f.isEmpty) continue;
        await _takeThisBuild(f);
        log.warn(
          '  same platform built elsewhere too - this build wins for: $f',
        );
      }
      final cont = await Process.run(
        'git',
        ['-C', binaries, 'rebase', '--continue'],
        environment: {...?git.environment, 'GIT_EDITOR': 'true'},
      );
      if (cont.exitCode == 0) return;
    }
  }

  Future<void> _takeThisBuild(String f) async {
    if (await _ok(['cat-file', '-e', ':3:$f'])) {
      final out = await git.log.passThrough('git', [
        '-C',
        binaries,
        'checkout',
        '-q',
        '--theirs',
        '--',
        f,
      ], environment: git.environment);
      if (out == 0) {
        await git.log.passThrough('git', [
          '-C',
          binaries,
          'add',
          '--',
          f,
        ], environment: git.environment);
      }
    } else {
      await _capture(['rm', '-q', '--cached', '--', f], passErr: false);
      final file = File(p.join(binaries, f));
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// `[[ -d .git/rebase-merge || -d .git/rebase-apply ]]`.
  bool get _rebasing =>
      Directory(p.join(binaries, '.git', 'rebase-merge')).existsSync() ||
      Directory(p.join(binaries, '.git', 'rebase-apply')).existsSync();

  /// `printf '%s\n' "$text" | sed 's/^/    /' >&2`.
  void _indented(String text) {
    for (final line in text.split('\n')) {
      log.err.writeln('    $line');
    }
  }

  /// `git -C <clone> <args>`'s stdout; its stderr passed on unless the
  /// script sends it to /dev/null ([passErr] false).
  Future<String> _capture(List<String> args, {bool passErr = true}) async {
    final r = await git.at(binaries).run(args);
    final err = '${r.stderr}';
    if (passErr && err.isNotEmpty) {
      log.err.write(err.endsWith('\n') ? err : '$err\n');
    }
    return '${r.stdout}';
  }

  Future<bool> _ok(List<String> args) async =>
      (await git.at(binaries).run(args)).exitCode == 0;

  /// `out="$(git -C <clone> <args> 2>&1)"`: both streams in the order git
  /// wrote them, trailing newlines stripped.
  Future<({int exitCode, String out})> _combined(List<String> args) async {
    final buffer = <int>[];
    final process = await Process.start(
      'git',
      args,
      workingDirectory: binaries,
      environment: git.environment,
    );
    await Future.wait([
      process.stdout.forEach(buffer.addAll),
      process.stderr.forEach(buffer.addAll),
    ]);
    final code = await process.exitCode;
    final text = const Utf8Decoder(allowMalformed: true).convert(buffer);
    return (exitCode: code, out: _stripped(text));
  }

  /// `$(...)`: trailing newlines removed.
  static String _stripped(String s) => s.replaceFirst(RegExp(r'\n+$'), '');

  /// `head -1` of [s].
  static String _firstLineOf(String s) => s.split('\n').first;
}

/// The platforms of a commit (`git diff --cached --name-only | awk -F/
/// '$1=="tom"||$1=="sqlite_vec"{print $2}' | sort -u | paste -sd, -`):
/// the second path segment of every staged path under `tom/` or
/// `sqlite_vec/`, sorted, once each, comma-joined; '' for none.
String skillPushBinariesPlatforms(String stagedNames) {
  final found = <String>{
    for (final f in stagedNames.split('\n'))
      if (f.isNotEmpty)
        if (f.split('/') case [final first, ...final rest]
            when first == 'tom' || first == 'sqlite_vec')
          rest.isEmpty ? '' : rest.first,
  };
  final list = found.toList()..sort();
  return list.join(',');
}
