/// The `_ai` merge drivers before a merge in `_ai`: the parts of
/// `.claude/skills/_lib/merge_drivers_lib.sh` the AI skills call —
/// `tom_node_path`, `tom_ai_merge_drivers_bundle`,
/// `tom_register_ai_merge_drivers`, `tom_check_ai_merge_drivers` and
/// `tom_refresh_merge_attributes`.
///
/// The drivers themselves are not ported here (build_tom 04_wst3): they
/// stay the Node bundle `<tom_binaries>/merge_drivers/ai_merge_drivers.cjs`,
/// registered in the global git configuration with this host's Node, and
/// probed by behaviour with the skills' Python probe
/// `merge_drivers/probe_ai_merge_drivers.py`, exactly as the scripts do.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../ws/ws_common.dart';
import '../code/skill_git.dart';
import '../code/skill_log.dart';
import 'ai_paths.dart';
import 'ai_support.dart';

/// `TOM_AI_MERGE_DRIVERS`: `<driver>` → the `merge.<driver>.name` git shows.
const aiMergeDrivers = {
  'ai-yaml-smart': 'AI state YAML smart merge',
  'ai-block-history': 'AI compacted_history.md block merge',
  'ai-trail': 'AI trail block/timestamp merge',
  'ai-history-json': 'AI history.json timestamp merge',
  'ai-history-md': 'AI history.md timestamp merge',
  'ai-md-sections': 'AI Markdown merge by ## section',
};

/// `TOM_AI_MERGE_DRIVERS_NEWER`: drivers some hosts' bundle may predate
/// (warned and left unregistered there).
const aiMergeDriversNewer = ['ai-md-sections'];

/// The bundle's driver names, asked of the bundle itself.
const _namesScript =
    'try { console.log(require(process.argv[1]).AI_MERGE_DRIVER_NAMES.join(" ")); } '
    'catch (e) { process.exit(1); }';

/// The `_ai` merge drivers of one run.
class AiMergeDrivers {
  AiMergeDrivers(this.paths, {required this.skillsLib, this.environment});

  /// Where `tom_binaries` is (its bundle).
  final AiPaths paths;

  /// The skills' library (`_tom_lib_dir`): the probe's folder.
  final String skillsLib;

  /// The environment Node, Python and git run with.
  final Map<String, String>? environment;

  /// The drivers [register] registered last (the probe's list).
  final registered = <String>[];

  SkillGit get git => paths.git;
  SkillLog get log => paths.log;

  Map<String, String> get _env => environment ?? Platform.environment;

  /// `tom_node_path`: this host's Node, absolute (nvm's default when `PATH`
  /// has none); null when there is none.
  String? nodePath() {
    var node = aiWhich('node', _env);
    if (node == null) {
      final nvm = _env['NVM_DIR'] ?? p.join(_env['HOME'] ?? '', '.nvm');
      if (File(p.join(nvm, 'nvm.sh')).existsSync()) {
        node = _nvmDefault(nvm);
      }
    }
    if (node == null || node.isEmpty) return null;
    if (!node.endsWith('.exe') && File('$node.exe').existsSync()) {
      node = '$node.exe';
    }
    return aiNativePath(node);
  }

  String? _nvmDefault(String nvm) {
    try {
      final r = Process.runSync('bash', [
        '-c',
        '. "\$1/nvm.sh" >/dev/null 2>&1 && nvm which default',
        '_',
        nvm,
      ], environment: _env);
      final last = '${r.stdout}'.trim().split('\n').last.trim();
      return last.isNotEmpty && File(last).existsSync() ? last : null;
    } on ProcessException {
      return null;
    }
  }

  /// `tom_ai_merge_drivers_bundle`: the built drivers in tom_binaries; null
  /// after tom_binaries_path's error line.
  String? bundle() {
    final bin = paths.binariesPath();
    return bin == null ? null : '$bin/merge_drivers/ai_merge_drivers.cjs';
  }

  /// `tom_register_ai_merge_drivers`: the six drivers in the global git
  /// configuration, run by this host's Node from tom_binaries; `false` for
  /// no Node, no bundle, or a bundle lacking a driver that is not newer.
  Future<bool> register() async {
    final node = nodePath();
    if (node == null) {
      log.error(
        'no Node on this host: the _ai merge drivers need it (install Node, '
        'https://nodejs.org).',
      );
      return false;
    }
    final found = bundle();
    if (found == null) return false;
    if (!File(found).existsSync()) {
      log.error('the built _ai merge drivers are missing: $found');
      log.error(
        "  pull the binaries layer first: /tom_pull_binaries (or git -C "
        "'${p.dirname(p.dirname(found))}' pull).",
      );
      return false;
    }
    final native = aiNativePath(found);
    final have = await _bundleNames(node, native);
    registered.clear();
    final g = git.at(paths.root);
    for (final e in aiMergeDrivers.entries) {
      final name = e.key;
      if (have != null && !have.contains(name)) {
        if (aiMergeDriversNewer.contains(name)) {
          log.warn(
            "this host's build of the _ai merge drivers predates '$name': not "
            'registered, its files are text-merged until /tom_pull_binaries '
            'brings the new build.',
          );
          await g.run(['config', '--global', '--unset', 'merge.$name.driver']);
          continue;
        }
        log.error(
          "the built _ai merge drivers ($native) lack '$name': pull the "
          'binaries layer (/tom_pull_binaries).',
        );
        return false;
      }
      registered.add(name);
      if (!await g.ok(['config', '--global', 'merge.$name.name', e.value]) ||
          !await g.ok([
            'config',
            '--global',
            'merge.$name.driver',
            '"$node" "$native" $name %O %A %B %L %P',
          ])) {
        return false;
      }
    }
    return true;
  }

  /// The names the bundle exports, or null (an older build: every driver
  /// registered).
  Future<Set<String>?> _bundleNames(String node, String bundle) async {
    try {
      final r = await Process.run(node, [
        '-e',
        _namesScript,
        bundle,
      ], environment: environment);
      final names = '${r.stdout}'.trim();
      if (r.exitCode != 0 || names.isEmpty) return null;
      return names.split(RegExp(r'\s+')).toSet();
    } on ProcessException {
      return null;
    }
  }

  /// `tom_check_ai_merge_drivers`: register, then probe every registered
  /// driver by behaviour; `false` (a hard stop: do not merge) when either
  /// fails.
  Future<bool> check() async {
    if (!await register()) {
      log.error('could not register the _ai merge drivers from this checkout.');
      return false;
    }
    final probe = aiNativePath(
      p.join(skillsLib, 'merge_drivers', 'probe_ai_merge_drivers.py'),
    );
    final py = Platform.isWindows ? const ['py', '-3'] : const ['python3'];
    ProcessResult r;
    try {
      r = await Process.run(py.first, [
        ...py.skip(1),
        probe,
        '--drivers',
        registered.join(','),
      ], environment: environment);
    } on ProcessException catch (e) {
      r = ProcessResult(0, 127, '', '${py.first}: ${e.message}');
    }
    if (r.exitCode == 0) return true;
    log.error('the _ai merge drivers failed their probe on this machine:');
    for (final line in '${r.stdout}${r.stderr}'.split('\n')) {
      if (line.trim().isNotEmpty) log.error('    ${line.replaceAll('\r', '')}');
    }
    log.error(
      '  A failing ai-yaml-smart drops one side of every *.todo.yaml; do not merge.',
    );
    log.error(
      '  The drivers run on Node from tom_binaries/merge_drivers/; the probe '
      'needs Python 3 (py -3 on Windows).',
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
