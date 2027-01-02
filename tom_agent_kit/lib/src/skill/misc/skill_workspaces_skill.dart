/// What `tom_workspaces.sh` does beyond `:skill-workspaces` (the port of
/// its library `tom_workspaces.py`): the skill's command line (`--list`,
/// `--register <path> <url>`, no option the usage and exit 2), this host
/// handed to the list, the preamble (the test-tree guard, the root, the
/// fleet setup before `--add`), and `--add` itself — the workspace cloned,
/// then its own entries for this host round by round (a nested workspace
/// and its entries in the next round), then its links.
///
/// `:skill-workspaces` calls [skillWorkspacesSkill] when its command line is
/// the skill's (the change its executor needs is in the area's report).
library;

import 'dart:io';

import '../ai/ai_paths.dart';
import '../code/skill_git.dart';
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart';
import '../skill_fleet.dart';
import '../skill_workspaces.dart';
import 'misc_support.dart';

/// The skill's name in its messages.
const skillWorkspacesName = 'tom_workspaces';

/// The usage `tom_workspaces.sh` prints for `--help` and without arguments
/// (its header).
const skillWorkspacesUsage = '''
tom_workspaces — the workspaces of this Tom root on this machine (repos.yaml version 2,
`kind: workspace`: a folder with its own repos.yaml). Presence decides: the skills cover
a workspace only where it is cloned; this skill takes one onto a machine or off it.

Usage: tom_workspaces.sh --list [--json]
       tom_workspaces.sh --add <workspace> [--dry-run]
       tom_workspaces.sh --register <path> <url> [--description <text>] [--branch <b>] [--dry-run]
       tom_workspaces.sh --remove <workspace> [--yes-delete <name>] [--dry-run]

  --list      every workspace entry (nested ones too): present / absent, branch, clean,
              ahead / behind (as of the last fetch), repositories present. --json for
              the extension.
  --add       clone the workspace, then its own entries for this host (its links such as
              `_ai` too), recursively - a nested workspace and its entries in the next
              round - as tom_repo_present_or_clone does.
  --register  a new `kind: workspace` entry in the parent repos.yaml (the root's, or the
              present workspace holding the path), schema-checked, with the parent's
              ignore block; committed by path in that repository, not pushed.
  --remove    delete the workspace's folder from this machine - only when every
              repository in it is clean, has no untracked files, nothing unpushed on
              any branch, no stash and no operation in progress (each failure named,
              nothing deleted), after the warning and the workspace's name typed;
              without a terminal only `--yes-delete <name>` deletes.

<workspace> is the entry's root-relative path or its name (last segment). Exit: 0 done,
1 refused or failed (named), 2 usage. Started by a person only: never by a hook, a
watcher or a schedule. The logic of --list/--register/--remove is ../_lib/tom_workspaces.py.''';

/// The usage tom_workspaces.py prints for a command line it does not take.
const skillWorkspacesPyUsage = '''
Usage: tom_workspaces.py --root DIR --list [--json] [--host ID]
       tom_workspaces.py --root DIR --register <path> <url> [--description TEXT] [--branch B]
       tom_workspaces.py --root DIR --remove <workspace> [--yes-delete <name>]
       tom_workspaces.py --root DIR --resolve <workspace>     (the entry's root-relative path)''';

/// The skill's command line, read: one action and its values.
typedef SkillWorkspacesRequest = ({
  bool list,
  bool json,
  String? add,
  String? register,
  String? url,
  String? remove,
  String? yesDelete,
  String? resolve,
  String? description,
  String? branch,
  String? host,
  List<String> extra,
});

/// Whether [r] names no action at all (the script prints its usage, exit 2).
bool skillWorkspacesNoAction(SkillWorkspacesRequest r) =>
    !r.list &&
    !r.json &&
    r.add == null &&
    r.register == null &&
    r.remove == null &&
    r.resolve == null &&
    r.extra.isEmpty;

/// `tom_workspaces.sh "$@"`: 0 done, 1 refused or failed, 2 usage or no
/// root.
Future<int> skillWorkspacesSkill(
  SkillWorkspacesRequest r, {
  required String start,
  required SkillLog log,
  Map<String, String>? environment,
  String? hostname,
  String? Function()? readLine,
  bool? interactive,
}) async {
  final env = environment ?? Platform.environment;
  if (skillWorkspacesNoAction(r)) {
    log.echo(skillWorkspacesUsage);
    return 2;
  }
  final root = skillTomRoot(start, env);
  final refusal = skillTestTreeRefusal(root, env, who: skillWorkspacesName);
  if (refusal != null) {
    refusal.forEach(log.error);
    return 2;
  }
  if (root == null) {
    log.error(skillTomRootError(start));
    return 2;
  }
  String? host;
  try {
    host = fleetMachine(root, hostname: hostname);
  } on FleetSetupMissing {
    host = null;
  }
  if (r.add != null) {
    return SkillWorkspacesAdd(
      root: root,
      log: log,
      environment: env,
      hostname: hostname,
    ).run(r.add!, extra: r.extra);
  }
  return _helper(r, root, host, log, readLine, interactive);
}

/// `tom_py tom_workspaces.py --root ROOT --host HOSTID "$@"`.
int _helper(
  SkillWorkspacesRequest r,
  String root,
  String? host,
  SkillLog log,
  String? Function()? readLine,
  bool? interactive,
) {
  final ws = SkillWorkspaces(root, out: log.out, err: log.err);
  final actions = [
    if (r.list) 'list',
    if (r.register != null) 'register',
    if (r.remove != null) 'remove',
    if (r.resolve != null) 'resolve',
  ];
  final url = r.url;
  final extraOk =
      r.extra.isEmpty ||
      (r.register != null && url == null && r.extra.length == 1);
  if (actions.length != 1 || !extraOk) {
    log.err.writeln(skillWorkspacesPyUsage);
    return 2;
  }
  try {
    switch (actions.single) {
      case 'list':
        return ws.list(json: r.json, host: r.host ?? host ?? '');
      case 'resolve':
        log.out.writeln(ws.resolve(ws.view(), r.resolve!).path);
        return 0;
      case 'register':
        final u = url ?? r.extra.firstOrNull;
        if (u == null) {
          log.err.writeln(skillWorkspacesPyUsage);
          return 2;
        }
        return ws.register(
          r.register!,
          u,
          description: r.description,
          branch: r.branch ?? 'main',
          dryRun: log.dryRun,
        );
      default:
        return ws.remove(
          r.remove!,
          yesDelete: r.yesDelete,
          dryRun: log.dryRun,
          readLine: readLine,
          interactive: interactive,
        );
    }
  } on SkillWorkspacesRefused catch (e) {
    log.err.writeln(e.message);
    return e.exitCode;
  }
}

/// `tom_workspaces.sh --add <workspace>`.
class SkillWorkspacesAdd {
  SkillWorkspacesAdd({
    required this.root,
    required this.log,
    required this.environment,
    this.hostname,
  });

  final String root;
  final SkillLog log;
  final Map<String, String> environment;
  final String? hostname;

  final _failed = <String>[];

  void _fail(String what) {
    _failed.add(what);
    log.error('  $what');
  }

  /// The `--add` branch: 0 done, 1 failed, 2 usage or no setup.
  Future<int> run(String name, {List<String> extra = const []}) async {
    if (name.isEmpty || name.startsWith('--')) {
      log.error(
        '$skillWorkspacesName: --add needs the workspace (its path or name)',
      );
      return 2;
    }
    final String host;
    try {
      host = fleetMachine(root, hostname: hostname);
    } on FleetSetupMissing catch (e) {
      log.error(e.message);
      return 2;
    }
    if (extra.isNotEmpty) {
      log.error(
        '$skillWorkspacesName: unknown argument(s): ${extra.join(' ')}',
      );
      return 2;
    }
    final String ws;
    try {
      final w = SkillWorkspaces(root, out: log.out, err: log.err);
      ws = w.resolve(w.view(), name).path;
    } on SkillWorkspacesRefused catch (e) {
      log.err.writeln(e.message);
      return 1;
    }
    if (ws.isEmpty) return 1;
    final git = SkillGit(log, environment: environment, root: root);
    final steps = SkillRepoSteps(
      root: root,
      host: host,
      git: git,
      environment: environment,
    );
    return _add(steps, ws, AiPaths(root: root, host: host, git: git));
  }

  Future<int> _add(SkillRepoSteps steps, String ws, AiPaths paths) async {
    log.step('$skillWorkspacesName --add $ws${log.dryRun ? ' (dry run)' : ''}');
    if (!await steps.workspaceClone(ws)) {
      log.stepDone(
        skillWorkspacesName,
        1,
        'the workspace $ws could not be cloned',
      );
      return 1;
    }
    for (var round = 1; round <= 5; round++) {
      final added = await _round(steps, ws);
      if (!added || log.dryRun) break;
    }
    await _links(steps, paths, ws);
    steps.logWorkspaces(skillWorkspacesName);
    if (_failed.isNotEmpty) {
      log.stepDone(
        skillWorkspacesName,
        1,
        '${_failed.length} failure(s) - named above',
      );
      return 1;
    }
    log.stepDone(
      skillWorkspacesName,
      0,
      '$ws is on this host with its repositories; the skills cover it from '
      'now on',
    );
    return 0;
  }

  /// One round: the nested workspaces, then the entries below [ws] that are
  /// not cloned, top-down; whether one was added.
  Future<bool> _round(SkillRepoSteps steps, String ws) async {
    var added = false;
    for (final w in steps.workspacePresence()) {
      if (w.present || !w.rel.startsWith('$ws/')) continue;
      if (await steps.workspaceClone(w.rel)) {
        added = true;
      } else {
        _fail('${w.rel}: the nested workspace could not be cloned');
      }
    }
    List<SkillRepoRow> rows;
    try {
      rows = steps.eachRepo().reversed.toList();
    } on SkillReposUnreadable {
      rows = const [];
    }
    for (final r in rows) {
      if (r.abs.isEmpty || !r.rel.startsWith('$ws/') || r.cloned) continue;
      if (await steps.repoPresentOrClone(r.rel)) {
        if (r.cloned) added = true;
      } else {
        _fail('${r.rel}: could not be cloned');
      }
    }
    return added;
  }

  Future<void> _links(SkillRepoSteps steps, AiPaths paths, String ws) async {
    final List<String> rows;
    try {
      rows = steps.query('links');
    } on SkillReposUnreadable {
      return;
    }
    for (final row in rows) {
      final f = miscReadTabs(row, 3);
      if (f[0].isEmpty || !f[1].startsWith('$ws/')) continue;
      if (await paths.ensureAiLink(f[0], f[2])) {
        log.info('  link: ${f[1]} -> ${f[2]}');
      } else {
        _fail('${f[1]}: the link to ${f[2]} could not be created');
      }
    }
  }
}
