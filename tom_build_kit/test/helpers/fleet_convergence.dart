/// The diverged three-host fleet of the convergence fixture (the shell
/// fixture test_symmetric_code_convergence.sh's setup), shared by its port
/// and the git-config fixture's hostile case, which runs the same case with
/// a hostile user configuration included.
library;


import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fleet_fixture.dart';
import 'fleet_hosts.dart';

/// Why a convergence case is skipped here, or null: the reconcile runs
/// buildkit's `:skill-reconcile-code` from PATH.
final String? convergenceSkip = skipWithout('buildkit');

/// The repositories a [ConvergenceFleet.diverge] diverges, with their
/// remotes.
const convergenceRepos = {
  '.': 'root',
  'libs/lib': 'lib',
  'code/app': 'app',
  'code/app/inner': 'inner',
};

/// A three-host [SkillHosts] fleet in a scratch folder of its own.
class ConvergenceFleet {
  ConvergenceFleet._(this.git, this.hosts);

  final HermeticGit git;
  final SkillHosts hosts;

  /// A fleet in a scratch folder named after [name]; [include] a user
  /// configuration the test's git configuration includes.
  static Future<ConvergenceFleet> create(String name, {String? include}) async {
    final scratch = FleetScratch.create(name);
    final git = HermeticGit.create(scratch, include: include);
    final hosts = await SkillHosts.create(scratch, git);
    return ConvergenceFleet._(git, hosts);
  }

  /// The unpushed commits of the converge case: libs/lib on host1 and host3
  /// (the same repository), code/app on host2, code/app/inner on host3, the
  /// root on host2.
  void diverge() {
    final h = hosts;
    git
      ..commitFile(
        p.join(h.host(1), 'libs', 'lib'),
        'from_host1.txt',
        'host1',
        'lib: host1',
      )
      ..commitFile(
        p.join(h.host(3), 'libs', 'lib'),
        'from_host3.txt',
        'host3',
        'lib: host3',
      )
      ..commitFile(
        p.join(h.host(2), 'code', 'app'),
        'from_host2.txt',
        'host2',
        'app: host2',
      )
      ..commitFile(
        p.join(h.host(3), 'code', 'app', 'inner'),
        'from_host3.txt',
        'host3',
        'inner: host3',
      )
      ..commitFile(h.host(2), 'notes_host2.txt', 'host2', 'root: host2');
  }

  /// [skill] (the fleet code reconcile) started on [driver], `--no-vpn-check`
  /// first.
  Future<(int, String)> full(
    String driver, {
    List<String> args = const [],
    String skill = 'tom_full_reconcile_code',
  }) => hosts.run(driver, skill, ['--no-vpn-check', ...args]);

  /// Every diverged repository's head on every host.
  List<String?> snapshot() => [
    for (var n = 1; n <= 3; n++)
      for (final rel in convergenceRepos.keys) hosts.head(n, rel),
  ];

  /// Whether the diverged repositories are level on every host and origin.
  bool allLevel() =>
      convergenceRepos.entries.every((e) => hosts.level(e.key, e.value));
}

/// The converge case's checks on a run of [f]'s fleet reconcile.
void expectConverged(ConvergenceFleet f, (int, String) run) {
  final (rc, out) = run;
  final lines = out.split('\n');
  int count(String pattern) =>
      lines.where((l) => RegExp(pattern).hasMatch(l)).length;
  expect(rc, 0, reason: out);
  expect(out, contains('round 2 / 2'), reason: 'two rounds');
  expect(count(r'\[r[12]\] host[123]: ok'), 6, reason: out);
  expect(
    count('test-tree guard on host[123]: ok'),
    3,
    reason: 'the guard ran on every host',
  );
  expect(
    f.allLevel(),
    isTrue,
    reason: 'every diverged repository is level on the hosts and origin',
  );
  final h = f.hosts;
  expect(h.hasSubject('lib', 'lib: host1'), isTrue);
  expect(h.hasSubject('lib', 'lib: host3'), isTrue);
  expect(h.hasSubject('app', 'app: host2'), isTrue);
  expect(h.hasSubject('inner', 'inner: host3'), isTrue);
  expect(h.hasSubject('root', 'root: host2'), isTrue);
  expect(out, contains('covered     : 3'));
  expect(out, contains('driver: host1'));
  expect(out, contains('CONVERGED'));
}
