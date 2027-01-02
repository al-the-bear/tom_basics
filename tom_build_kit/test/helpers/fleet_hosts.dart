/// A fleet of stand-in hosts the fleet skills reach over a stand-in ssh: the
/// setup the convergence, git-config and worktree fixtures share (their
/// shell files each carried a copy).
///
/// - [writeStandInSsh]: an `ssh` for a `bin` folder put first on PATH. A
///   destination `hostN@fixture` runs the command in that host's tree (the
///   folder `$FIXTURE_SSH_HOSTS/hostN`) with `TOM_WS_ROOT` set to it, as the
///   skills find the root after `cd`; nothing leaves this machine.
/// - [SkillHosts]: a [FixtureFleet] whose hosts carry the skills
///   (`.claude/skills`, a link to the real ones) and a registry naming each
///   other behind the stand-in ssh.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'fixture_paths.dart';
import 'fleet_fixture.dart';

/// Writes the stand-in `ssh` into [bin] (created):
/// `ssh [-n] [-o opt]... <dest> [<command...>]`; without a command it reads
/// the script from stdin.
void writeStandInSsh(Directory bin) {
  bin.createSync(recursive: true);
  final ssh = File(p.join(bin.path, 'ssh'))
    ..writeAsStringSync(r'''
#!/usr/bin/env bash
while [ $# -gt 0 ]; do case "$1" in -o) shift 2 ;; -*) shift ;; *) break ;; esac; done
dest="$1"; shift; host="${dest%@fixture}"
[ -n "${FIXTURE_SSH_HOSTS:-}" ] && [ -d "$FIXTURE_SSH_HOSTS/$host" ] || { echo "ssh: $dest: unknown host" >&2; exit 255; }
cd "$FIXTURE_SSH_HOSTS/$host" || exit 255
if [ $# -eq 0 ]; then TOM_WS_ROOT="$FIXTURE_SSH_HOSTS/$host" exec bash -s; fi
TOM_WS_ROOT="$FIXTURE_SSH_HOSTS/$host" exec bash -c "$*"
''');
  makeExecutable(ssh.path);
}

/// A [FixtureFleet] of skill-carrying hosts behind the stand-in ssh.
class SkillHosts {
  SkillHosts._(this.fleet, this.git, this.bin, this.hostsDir);

  /// The fleet (its origins, its pins).
  final FixtureFleet fleet;

  /// The test's git configuration.
  final HermeticGit git;

  /// The folder holding the stand-in ssh (first on PATH).
  final String bin;

  /// The folder the stand-in ssh resolves `hostN@fixture` in (the hosts'
  /// trees; [moveTrees] changes it).
  String hostsDir;

  int get count => fleet.hostCount;

  /// Host [n]'s tree.
  String host(int n) => p.join(hostsDir, 'host$n');

  /// A fleet of [hosts] hosts in [dest]; [row] gives host n's registry
  /// columns after its id (default: `hostN@fixture`, its root, bash, ai).
  static Future<SkillHosts> create(
    Directory dest,
    HermeticGit git, {
    int hosts = 3,
    FleetHostRow Function(int n, String root)? row,
  }) async {
    final fleet = await FixtureFleet.create(
      Directory(p.join(dest.path, 'fleet')),
      git,
      hosts: hosts,
    );
    final bin = p.join(dest.path, 'bin');
    writeStandInSsh(Directory(bin));
    final h = SkillHosts._(fleet, git, bin, fleet.hostsDir);
    for (var n = 1; n <= hosts; n++) {
      final root = h.host(n);
      Directory(p.join(root, '.claude')).createSync();
      Link(p.join(root, '.claude', 'skills')).createSync(fleetSkills!);
      File(p.join(root, '.git', 'info', 'exclude'))
          .writeAsStringSync('/.claude/\n', mode: FileMode.append);
    }
    h.writeRegistry(fleet.hostsDir, row: row);
    return h;
  }

  /// Writes `.tom/fleet.yaml` (driver host1) on every host of [hostsDir],
  /// the registry naming each host's root under [parent].
  void writeRegistry(
    String parent, {
    FleetHostRow Function(int n, String root)? row,
  }) {
    final rows = [
      for (var m = 1; m <= count; m++)
        row?.call(m, p.join(parent, 'host$m')) ??
            (
              id: 'host$m',
              ssh: 'host$m@fixture',
              root: p.join(parent, 'host$m'),
              shell: 'bash',
              ai: true,
              build: null,
              platform: null,
            ),
    ];
    for (var n = 1; n <= count; n++) {
      writeFleetYaml(host(n), 'host1', rows);
    }
  }

  /// Moves the trees to [to]; the stand-in ssh resolves hosts there.
  void moveTrees(String to) {
    Directory(hostsDir).renameSync(to);
    hostsDir = to;
  }

  /// The environment a fleet run starts with: the stand-in ssh first on
  /// PATH, its hosts folder ([sshHosts], default [hostsDir]).
  Map<String, String> env([
    Map<String, String> extra = const {},
    String? sshHosts,
  ]) {
    final base = git.env();
    return {
      ...base,
      'PATH': '${fixturePath(bin)}:${base['PATH']}',
      'FIXTURE_SSH_HOSTS': fixturePath(sshHosts ?? hostsDir),
      ...extra,
    };
  }

  /// A skill run from [root] (a host's tree or a registry-only root).
  Future<(int, String)> run(
    String root,
    String skill,
    List<String> args, {
    Map<String, String> extra = const {},
    String? sshHosts,
  }) => runSkillIn(root, skill, args, env: env(extra, sshHosts));

  /// The head of [rel] in host [n] (null when it is no clone).
  String? head(int n, String rel) {
    final r = git.git(p.join(host(n), rel), [
      'rev-parse',
      'HEAD',
    ], check: false);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
  }

  /// origin `main` of the remote [name].
  String origin(String name, [String branch = 'main']) =>
      '${git.git(fleet.remote(name), ['rev-parse', 'refs/heads/$branch']).stdout}'
          .trim();

  /// Whether every host's [rel] is at origin's `main` of [remote].
  bool level(String rel, String remote) {
    final o = origin(remote);
    return [for (var n = 1; n <= count; n++) head(n, rel)].every((h) => h == o);
  }

  /// Whether origin `main` of [remote] has a commit with subject [subject].
  bool hasSubject(String remote, String subject) =>
      git.subjects(fleet.remote(remote), 'main').contains(subject);
}
