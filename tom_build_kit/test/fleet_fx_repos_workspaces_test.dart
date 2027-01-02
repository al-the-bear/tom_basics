/// The fleet fixture `test_repos_workspaces.sh`, ported (al_the_bear
/// 05a_wst1a2b): repos.py composes one view from the root's repos.yaml and
/// the repos.yaml of every workspace cloned here (al_the_bear wsrepos1;
/// decisions WS-1 (b) presence alone decides, WS-2 (a) each workspace has
/// its own repos.yaml).
///
/// The fixture (no network, no clone of anything): a root (version 2) with
/// `tools/` (a code entry), `wa/` (a workspace, cloned: its file lists
/// `pkg/one`, the nested workspace `inner/` - cloned, its file lists
/// `deep/` -, the link `_ai -> ../shared` and the unmanaged `scratch/`),
/// `wb/` (cloned: its file lists the upstream `up/` for host2 only), `wc/`
/// (NOT cloned) and `wc/below` (an entry of the root's file inside the
/// absent workspace). The cases share the fixture; a case that changes a
/// file puts it back.
///
/// Test IDs: BK-FXR-29..46.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _u = 'git@example.org:o';

void main() {
  final skip = pythonSkip;
  late Directory scratch;
  late String r;

  String reposPy() => p.join(fleetLib, 'repos.py');

  String out(ProcessResult res) =>
      '${res.stdout}${res.stderr}'.replaceAll('\r', '').trimRight();

  /// `repos.py <root>/repos.yaml --root <root> <args>`, its output.
  String rp(List<String> args) => out(
    Process.runSync(skillPython!, [
      reposPy(),
      p.join(r, 'repos.yaml'),
      '--root',
      r,
      ...args,
    ]),
  );

  List<String> col(String rows, List<int> cols) => [
    for (final l in rows.split('\n'))
      if (l.isNotEmpty) [for (final c in cols) l.split('\t')[c - 1]].join('\t'),
  ];

  File file(String rel) => File(p.join(r, rel));

  setUpAll(() {
    if (skip != null) return;
    scratch = FleetScratch.create('repos_ws');
    final git = HermeticGit.create(scratch);
    r = p.join(scratch.path, 'root');
    Directory(r).createSync();
    git.git(r, ['init', '-q']);
    for (final ws in ['wa', 'wa/inner', 'wb']) {
      Directory(p.join(r, ws)).createSync(recursive: true);
      git.git(p.join(r, ws), ['init', '-q']);
    }
    file('repos.yaml').writeAsStringSync('''
version: 2
root: {url: "$_u/root.git", branch: main, description: "the root"}
repos:
  - {path: tools, url: "$_u/tools.git", kind: code, branch: main}
  - {path: wa, url: "$_u/wa.git", kind: workspace, branch: main, description: "workspace a"}
  - {path: wb, url: "$_u/wb.git", kind: workspace, branch: main}
  - {path: wc, url: "$_u/wc.git", kind: workspace, branch: main}
  - {path: wc/below, url: "$_u/below.git", kind: code, branch: main}
links:
  - {path: wa_link, target: wa}
''');
    file('wa/repos.yaml').writeAsStringSync('''
version: 2
workspace: {description: "workspace a"}
repos:
  - {path: pkg/one, url: "$_u/one.git", kind: code, branch: main}
  - {path: inner, url: "$_u/inner.git", kind: workspace, branch: main}
links:
  - {path: _ai, target: ../shared}
unmanaged:
  - {path: scratch, notes: "a tool's own clone"}
''');
    file('wa/inner/repos.yaml').writeAsStringSync('''
version: 2
workspace: {description: "nested in wa"}
repos:
  - {path: deep, url: "$_u/deep.git", kind: code, branch: dev}
''');
    file('wb/repos.yaml').writeAsStringSync('''
version: 2
workspace: {description: "workspace b"}
repos:
  - {path: up, url: "$_u/up.git", kind: upstream, pin: 0123456789abcdef0123456789abcdef01234567, hosts: [host2]}
''');
  });

  // ---- A. entries: composed, deepest first, absent workspace skipped
  test(
    'BK-FXR-29: every host: the composed paths, deepest first, then by '
    'path [2027-01-02]',
    skip: skip,
    () {
      final want =
          [
            'wa/inner/deep',
            'wa/pkg/one',
            'wa/inner',
            'tools',
            'wa',
            'wb',
            'wb/up',
          ]..sort((a, b) {
            final d = '/'.allMatches(b).length - '/'.allMatches(a).length;
            return d != 0 ? d : a.compareTo(b);
          });
      expect(col(rp(['--all-hosts', 'entries']), [2]), want);
    },
  );

  test(
    'BK-FXR-30: a row of a nested workspace: its kind, branch and url '
    '[2027-01-02]',
    skip: skip,
    () => expect(
      rp(['--all-hosts', 'entries'])
          .split('\n')
          .where((l) => l.contains('wa/inner/deep')),
      [
        '${p.join(r, 'wa', 'inner', 'deep')}\twa/inner/deep\tcode\tdev\t-\t'
            '$_u/deep.git',
      ],
    ),
  );

  test(
    'BK-FXR-31: a workspace entry is listed with kind workspace '
    '[2027-01-02]',
    skip: skip,
    () => expect(
      rp(['--all-hosts', 'entries'])
          .split('\n')
          .where((l) => l.split('\t')[1] == 'wa'),
      ['${p.join(r, 'wa')}\twa\tworkspace\tmain\t-\t$_u/wa.git'],
    ),
  );

  test(
    'BK-FXR-32: --host keeps the hosts: of an entry inside a workspace - '
    'host1 leaves wb/up out, host2 lists it [2027-01-02]',
    skip: skip,
    () {
      expect(
        col(rp(['--host', 'host1', 'entries']), [2]),
        isNot(contains('wb/up')),
      );
      expect(col(rp(['--host', 'host2', 'entries']), [2]), contains('wb/up'));
    },
  );

  test(
    'BK-FXR-33: the absent workspace and the entry below it are not listed '
    '[2027-01-02]',
    skip: skip,
    () => expect(
      col(rp(['--all-hosts', 'entries']), [2]).where((l) => l.startsWith('wc')),
      isEmpty,
    ),
  );

  test(
    'BK-FXR-34: --kind workspace: the present workspaces [2027-01-02]',
    skip: skip,
    () => expect(col(rp(['--kind', 'workspace', 'entries']), [2]), [
      'wa/inner',
      'wa',
      'wb',
    ]),
  );

  test(
    'BK-FXR-35: --kind code takes the workspaces too (walked like code; '
    'the row says workspace) [2027-01-02]',
    skip: skip,
    () => expect(col(rp(['--kind', 'code', 'entries']), [2, 3]), [
      'wa/inner/deep\tcode',
      'wa/pkg/one\tcode',
      'wa/inner\tworkspace',
      'tools\tcode',
      'wa\tworkspace',
      'wb\tworkspace',
    ]),
  );

  // ---- B. --all-workspaces and the query workspaces
  test(
    'BK-FXR-36: --all-workspaces adds the absent workspace\'s own entry, '
    'nothing below it [2027-01-02]',
    skip: skip,
    () => expect(
      col(rp(['--all-hosts', '--all-workspaces', 'entries']), [
        2,
      ]).where((l) => l.startsWith('wc')),
      ['wc'],
    ),
  );

  test(
    'BK-FXR-37: workspaces names every workspace with its presence and '
    'parent [2027-01-02]',
    skip: skip,
    () => expect(rp(['workspaces']).split('\n'), [
      '${p.join(r, 'wa', 'inner')}\twa/inner\tpresent\tmain\t$_u/inner.git\twa',
      '${p.join(r, 'wa')}\twa\tpresent\tmain\t$_u/wa.git\t.',
      '${p.join(r, 'wb')}\twb\tpresent\tmain\t$_u/wb.git\t.',
      '${p.join(r, 'wc')}\twc\tabsent\tmain\t$_u/wc.git\t.',
    ]),
  );

  // ---- C. --with-workspace
  test(
    'BK-FXR-38: --with-workspace: a 7th column names the file each entry '
    'comes from (. the root) [2027-01-02]',
    skip: skip,
    () {
      final rows = [
        for (final l in rp([
          '--host',
          'host1',
          '--with-workspace',
          'entries',
        ]).split('\n'))
          if (l.split('\t').length == 7)
            '${l.split('\t')[1]}\t${l.split('\t')[6]}',
      ].where((l) => !l.startsWith('wb'));
      expect(rows, [
        'wa/inner/deep\twa/inner',
        'wa/pkg/one\twa',
        'wa/inner\twa',
        'tools\t.',
        'wa\t.',
      ]);
    },
  );

  // ---- D. links and unmanaged
  test(
    'BK-FXR-39: links: the root\'s and the workspace\'s, prefixed with the '
    'workspace\'s path [2027-01-02]',
    skip: skip,
    () {
      final rows = rp(['--links']).split('\n')
        ..sort((a, b) => a.split('\t')[1].compareTo(b.split('\t')[1]));
      expect(rows, [
        '${p.join(r, 'wa', '_ai')}\twa/_ai\t../shared',
        '${p.join(r, 'wa_link')}\twa_link\twa',
      ]);
    },
  );

  // ---- E. unknown
  test(
    'BK-FXR-40: unknown: a stray clone in a workspace is named; its '
    'unmanaged clone and the workspaces are not [2027-01-02]',
    skip: skip,
    () {
      final git = HermeticGit.create(scratch);
      for (final d in ['wa/stray', 'wa/scratch']) {
        Directory(p.join(r, d)).createSync();
        git.git(p.join(r, d), ['init', '-q']);
      }
      expect(rp(['unknown']), 'wa/stray');
      for (final d in ['wa/stray', 'wa/scratch']) {
        Directory(p.join(r, d)).deleteSync(recursive: true);
      }
    },
  );

  // ---- F. a version 1 root file
  test(
    'BK-FXR-41: a version 1 root file (no workspaces) is read as before '
    '[2027-01-02]',
    skip: skip,
    () {
      final v1 = File(p.join(scratch.path, 'v1', 'repos.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
version: 1
root: {url: "$_u/root.git", branch: main}
repos:
  - {path: a, url: "$_u/a.git", kind: code, branch: main}
  - {path: a/b, url: "$_u/b.git", kind: fork, branch: tom/main}
''');
      final res = Process.runSync(skillPython!, [
        reposPy(),
        v1.path,
        'entries',
      ]);
      expect(col('${res.stdout}'.replaceAll('\r', ''), [2]), ['a/b', 'a']);
    },
  );

  // ---- G. refused
  void refused(String pattern) {
    final res = Process.runSync(skillPython!, [
      reposPy(),
      p.join(r, 'repos.yaml'),
      'entries',
    ]);
    expect(res.exitCode, 3, reason: '${res.stderr}');
    expect('${res.stderr}', contains(pattern));
  }

  test(
    'BK-FXR-42: refused (3): an entry listed in the root\'s file and in a '
    'workspace\'s [2027-01-02]',
    skip: skip,
    () {
      final keep = file('repos.yaml').readAsStringSync();
      file('repos.yaml').writeAsStringSync(
        keep.replaceFirst(
          RegExp(r'^repos:\n', multiLine: true),
          'repos:\n  - {path: wa/pkg/one, url: "$_u/one.git", kind: code, '
          'branch: main}\n',
        ),
      );
      addTearDown(() => file('repos.yaml').writeAsStringSync(keep));
      refused('listed in two files');
    },
  );

  test(
    'BK-FXR-43: refused (3): a workspace file with root: [2027-01-02]',
    skip: skip,
    () {
      final keep = file('wb/repos.yaml').readAsStringSync();
      file(
        'wb/repos.yaml',
      ).writeAsStringSync('${keep}root: {url: "$_u/wb.git", branch: main}\n');
      addTearDown(() => file('wb/repos.yaml').writeAsStringSync(keep));
      refused('wb/repos.yaml');
    },
  );

  test(
    'BK-FXR-44: refused (3): a workspace file of version 1 [2027-01-02]',
    skip: skip,
    () {
      final keep = file('wb/repos.yaml').readAsStringSync();
      file('wb/repos.yaml').writeAsStringSync(
        keep.replaceFirst(
          RegExp(r'^version: 2', multiLine: true),
          'version: 1',
        ),
      );
      addTearDown(() => file('wb/repos.yaml').writeAsStringSync(keep));
      refused('wb/repos.yaml: version');
    },
  );

  test(
    'BK-FXR-45: refused (3): a workspace entry with hosts: (presence '
    'decides); restored, the composed view reads again [2027-01-02]',
    skip: skip,
    () {
      final keep = file('repos.yaml').readAsStringSync();
      file('repos.yaml').writeAsStringSync(
        keep.replaceAll(
          RegExp(r'kind: workspace, branch: main}$', multiLine: true),
          'kind: workspace, branch: main, hosts: [host1]}',
        ),
      );
      refused('presence decides');
      file('repos.yaml').writeAsStringSync(keep);
      expect(rp(['--all-hosts', 'entries']).split('\n'), hasLength(7));
    },
  );

  // ---- H. without PyYAML
  test(
    'BK-FXR-46: without PyYAML: the same composed rows (entries and '
    'workspaces) [2027-01-02]',
    skip: skip,
    () {
      String noYaml(List<String> args) => out(
        Process.runSync(
          skillPython!,
          withoutPyYaml(reposPy(), [
            p.join(r, 'repos.yaml'),
            '--root',
            r,
            ...args,
          ]),
        ),
      );
      expect(
        noYaml(['--all-hosts', 'entries']),
        rp(['--all-hosts', 'entries']),
      );
      expect(noYaml(['workspaces']), rp(['workspaces']));
    },
  );
}
