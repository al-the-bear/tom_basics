/// What `tom_setup_workspace.sh` does beyond `:skill-setup-workspace` (the
/// port of its library `fleet_setup.py`): the skill's modes — `--show` (the
/// default: the setup and its findings), `--this-host` (this machine's
/// facts as the defaults the agent asks with), `--write <json>` (the setup
/// written, refused with its findings), `--root-url <url> [--branch <b>]`
/// (a repos.yaml with only its root row) and `--check` (exit 1 while the
/// setup is incomplete for this machine).
///
/// `:skill-setup-workspace` calls [skillSetupWorkspaceSkill] when its
/// command line is the skill's (the change its executor needs is in the
/// area's report).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart' show kReposManifestFile;

import '../ai/ai_support.dart';
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart';
import '../skill_fleet.dart';
import '../skill_repos.dart';
import 'misc_support.dart';

/// The skill's name in its messages.
const skillSetupWorkspaceName = 'tom_setup_workspace';

/// The modes of `tom_setup_workspace`.
enum SkillSetupMode { show, thisHost, write, rootUrl, check }

/// The skill's command line, read.
typedef SkillSetupRequest = ({
  SkillSetupMode mode,
  String? json,
  String? url,
  String branch,
});

/// `tom_setup_workspace.sh "$@"`: 0 done, 1 findings or refused, 2 usage
/// or outside a workspace.
int skillSetupWorkspaceSkill(
  SkillSetupRequest r, {
  required String start,
  required SkillLog log,
  Map<String, String>? environment,
  String? hostname,
  String? userName,
}) {
  final env = environment ?? Platform.environment;
  final root = skillTomRoot(start, env);
  if (root == null) {
    log.error(skillTomRootError(start));
    return 2;
  }
  final run = _SetupRun(root, log, hostname);
  return switch (r.mode) {
    SkillSetupMode.thisHost => run.thisHost(env, userName),
    SkillSetupMode.write => run.write(r.json),
    SkillSetupMode.rootUrl => run.rootUrl(r.url, r.branch),
    SkillSetupMode.show => run.show(check: false),
    SkillSetupMode.check => run.show(check: true),
  };
}

/// `tom_log ok`: `[ok] <msg>` on stdout (unless quiet does not apply: ok
/// is no info line).
void skillLogOk(SkillLog log, String message) => log.log('ok', message);

/// The owner of a root URL (`${u#git@*:}`, `${owner#https://*/}`,
/// `${owner%%/*}`).
String skillSetupOwner(String url) {
  var o = url.replaceFirst(RegExp(r'^git@.*?:'), '');
  o = o.replaceFirst(RegExp(r'^https://.*?/'), '');
  final slash = o.indexOf('/');
  return slash < 0 ? o : o.substring(0, slash);
}

class _SetupRun {
  _SetupRun(this.root, this.log, this.hostname);

  final String root;
  final SkillLog log;
  final String? hostname;

  String get _repos => p.join(root, kReposManifestFile);

  /// `root_url`: repos.py's root url, or null when there is no repos.yaml
  /// or it does not read.
  String? rootUrlOf() {
    if (!File(_repos).existsSync()) return null;
    try {
      return SkillReposQuery(
        manifestFile: _repos,
        root: root,
      ).run('root-url').firstOrNull;
    } on Object {
      return null;
    }
  }

  int thisHost(Map<String, String> env, String? userName) {
    final shell = Platform.isWindows ? 'gitbash' : 'bash';
    final user = userName ?? _user(env);
    log.out.write(
      'hostname\t${aiShortHostname()}\nuser\t$user\nroot\t$root\n'
      'shell\t$shell\nplatform\t${miscThisHostPlatform()}\n',
    );
    return 0;
  }

  static String _user(Map<String, String> env) {
    try {
      final r = Process.runSync('id', ['-un']);
      final name = '${r.stdout}'.trim();
      if (r.exitCode == 0 && name.isNotEmpty) return name;
    } on ProcessException {
      // `|| echo "${USER:-}"`
    }
    return env['USER'] ?? '';
  }

  int write(String? json) {
    if (json == null || json.isEmpty) {
      log.error('$skillSetupWorkspaceName: --write needs the JSON document');
      return 2;
    }
    if (log.dryRun) {
      log.info('DRY-RUN: would write $root/.tom/fleet.yaml');
      return 0;
    }
    final List<String> problems;
    final Map<String, Object?> data;
    try {
      data = fleetFromJson(json);
      problems = [
        for (final q in fleetFindings(root, data, hostname: hostname))
          if (!q.contains('matches no `hostnames`')) q,
      ];
    } on FormatException catch (e) {
      return _notWritten([e.message]);
    }
    if (problems.isNotEmpty) return _notWritten(problems);
    skillLogOk(
      log,
      '$skillSetupWorkspaceName: wrote ${fleetWrite(root, data)}',
    );
    return 0;
  }

  int _notWritten(List<String> lines) {
    log.error('$skillSetupWorkspaceName: not written:');
    for (final l in lines.expand((l) => l.split('\n'))) {
      log.err.writeln('  $l');
    }
    return 1;
  }

  int rootUrl(String? url, String branch) {
    if (url == null || url.isEmpty) {
      log.error('$skillSetupWorkspaceName: --root-url needs the URL');
      return 2;
    }
    if (File(_repos).existsSync()) {
      log.error(
        '$skillSetupWorkspaceName: $_repos exists (root url: '
        '${rootUrlOf() ?? '?'}); edit its root: row by hand',
      );
      return 1;
    }
    if (log.dryRun) {
      log.info('DRY-RUN: would write $_repos with root $url ($branch)');
      return 0;
    }
    File(_repos).writeAsStringSync(
      '# yaml-language-server: \$schema=.tom/json-schema/repos/repos.schema.json\n'
      '#\n'
      '# repos.yaml - every repository of this tree (tom_repos; '
      'repo_structure.md).\n'
      'version: 1\n'
      'root: {url: $url, branch: $branch}\n'
      'repos: []\n',
    );
    skillLogOk(
      log,
      '$skillSetupWorkspaceName: wrote $_repos (the root only; add the '
      'repositories with their entries)',
    );
    return 0;
  }

  int show({required bool check}) {
    var findings = false;
    log.step('$skillSetupWorkspaceName: $root');
    if (File(fleetSetupPath(root)).existsSync()) {
      if (!_fleet()) findings = true;
    } else {
      findings = true;
      log.error('  .tom/fleet.yaml: missing');
    }
    final u = rootUrlOf();
    if (u != null && u.isNotEmpty) {
      log.info('  repos.yaml: root $u (owner ${skillSetupOwner(u)})');
    } else {
      findings = true;
      log.error('  repos.yaml: missing, or no root url');
    }
    if (findings) {
      log.error('$skillSetupWorkspaceName: the setup is not complete');
      if (check) return 1;
    }
    return 0;
  }

  /// The setup's driver, hosts and findings; `false` on a finding.
  bool _fleet() {
    Map<String, Object?>? data;
    try {
      data = fleetLoad(root);
    } on FleetSetupMissing {
      data = null;
    }
    final driver = data?['driver'];
    log.info(
      '  .tom/fleet.yaml: driver '
      '${driver == null || driver == '' ? '?' : '$driver'}',
    );
    for (final row in data == null ? const <List<String>>[] : fleetRows(data)) {
      final f = miscReadTabs(row.join('\t'), 7);
      if (f[0].isEmpty) continue;
      log.info(
        '    ${f[0]}  ${f[1]}  ${f[2]}  ${f[3]}  ai=${f[4]} build=${f[5]} '
        '${f[6].isEmpty ? '' : 'platform=${f[6]}'}',
      );
    }
    final List<String> found;
    try {
      found = fleetFindings(root, data ?? fleetLoad(root), hostname: hostname);
    } on FleetSetupMissing catch (e) {
      log.error('  ${e.message}');
      return false;
    }
    if (found.isEmpty) {
      skillLogOk(
        log,
        '  this machine: ${fleetMachine(root, data: data, hostname: hostname)}',
      );
      return true;
    }
    for (final l in found) {
      log.error('  $l');
    }
    return false;
  }
}
