import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// repos.yaml version 2: `kind: workspace` entries whose folders hold their
/// own `repos.yaml`, composed by [ReposManifest.read] into one view of the
/// workspaces cloned here; [RepoSet] works on that view. The same cases as the
/// fleet fixture test tom_build_kit `test/fleet_fx_repos_workspaces_test.dart`
/// runs on the skills' repos.py (al_the_bear wsrepos1).
/// Every tree is built in a temporary folder, never the live workspace.
///
/// Test IDs: BLDBAS-RWS-1..13.

const _sha = '0123456789abcdef0123456789abcdef01234567';
const _u = 'git@example.org:o';

const _rootFile =
    '''
version: 2
root: {url: "$_u/root.git", branch: main}
repos:
  - {path: tools, url: "$_u/tools.git", kind: code, branch: main}
  - {path: wa, url: "$_u/wa.git", kind: workspace, branch: main}
  - {path: wb, url: "$_u/wb.git", kind: workspace, branch: main}
  - {path: wc, url: "$_u/wc.git", kind: workspace, branch: main}
  - {path: wc/below, url: "$_u/below.git", kind: code, branch: main}
links:
  - {path: wa_link, target: wa}
''';

const _waFile =
    '''
version: 2
workspace: {description: "workspace a"}
repos:
  - {path: pkg/one, url: "$_u/one.git", kind: code, branch: main}
  - {path: inner, url: "$_u/inner.git", kind: workspace, branch: main}
links:
  - {path: _ai, target: ../shared}
unmanaged:
  - {path: scratch, notes: "a tool's own clone"}
''';

const _innerFile =
    '''
version: 2
workspace: {description: "nested in wa"}
repos:
  - {path: deep, url: "$_u/deep.git", kind: code, branch: dev}
''';

const _wbFile =
    '''
version: 2
workspace: {description: "workspace b"}
repos:
  - {path: up, url: "$_u/up.git", kind: upstream, pin: $_sha, hosts: [host2]}
''';

void main() {
  late Directory tmp;
  late String root;

  void write(String rel, String text) {
    final f = File(p.join(root, p.joinAll(rel.split('/'))));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  void gitInit(String rel) {
    final dir = p.join(root, p.joinAll(rel.split('/')));
    Directory(dir).createSync(recursive: true);
    final r = Process.runSync('git', ['init', '-q', dir]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('repos_ws_');
    root = p.join(tmp.path, 'root');
    for (final rel in ['', 'wa', 'wa/inner', 'wb']) {
      gitInit(rel);
    }
    write('repos.yaml', _rootFile);
    write('wa/repos.yaml', _waFile);
    write('wa/inner/repos.yaml', _innerFile);
    write('wb/repos.yaml', _wbFile);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  ReposManifest read() => ReposManifest.read(p.join(root, 'repos.yaml'));

  test('BLDBAS-RWS-1: the composed paths, each with its workspace', () {
    final m = read();
    final byPath = {for (final e in m.entries) e.path: e};
    expect(byPath.keys.toSet(), {
      'tools',
      'wa',
      'wb',
      'wc',
      'wa/pkg/one',
      'wa/inner',
      'wa/inner/deep',
      'wb/up',
    });
    expect(byPath['wa/inner/deep']!.workspace, 'wa/inner');
    expect(byPath['wa/inner/deep']!.branch, 'dev');
    expect(byPath['wa/pkg/one']!.workspace, 'wa');
    expect(byPath['tools']!.workspace, '');
    expect(byPath['wb/up']!.hosts, ['host2']);
    expect(byPath['wa']!.kind, RepoKind.workspace);
  });

  test(
    'BLDBAS-RWS-2: an absent workspace: its own entry, absent; nothing below it',
    () {
      final m = read();
      final wc = m.entries.singleWhere((e) => e.path == 'wc');
      expect(wc.present, isFalse);
      expect(m.entries.where((e) => e.path.startsWith('wc/')), isEmpty);
      expect(m.presentEntries.map((e) => e.path), isNot(contains('wc')));
      expect(
        m.entries.where((e) => e.path != 'wc').every((e) => e.present),
        isTrue,
      );
    },
  );

  test('BLDBAS-RWS-3: links and unmanaged prefixed with their workspace', () {
    final m = read();
    expect(
      {for (final l in m.links) l.path: l.target},
      {'wa_link': 'wa', 'wa/_ai': '../shared'},
    );
    expect(m.unmanaged, ['wa/scratch']);
  });

  test('BLDBAS-RWS-4: a version 1 root file is read as before', () {
    write('repos.yaml', '''
version: 1
root: {url: "$_u/root.git", branch: main}
repos:
  - {path: a, url: "$_u/a.git", kind: code, branch: main}
''');
    expect(read().entries.map((e) => e.path), ['a']);
  });

  test('BLDBAS-RWS-5: an entry listed in two files is refused', () {
    write(
      'repos.yaml',
      _rootFile.replaceFirst(
        'repos:\n',
        'repos:\n  - {path: wa/pkg/one, url: "$_u/one.git", kind: code, branch: main}\n',
      ),
    );
    expect(
      read,
      throwsA(
        isA<ReposManifestException>().having(
          (x) => x.problems.join('\n'),
          'problems',
          contains('wa/pkg/one: listed in two files'),
        ),
      ),
    );
  });

  test(
    'BLDBAS-RWS-6: a workspace file with root:, or of version 1, is refused',
    () {
      write(
        'wb/repos.yaml',
        '$_wbFile\nroot: {url: "$_u/wb.git", branch: main}\n',
      );
      expect(
        read,
        throwsA(
          isA<ReposManifestException>().having(
            (x) => x.problems.join('\n'),
            'problems',
            contains('wb/repos.yaml: root:'),
          ),
        ),
      );
      write('wb/repos.yaml', _wbFile.replaceFirst('version: 2', 'version: 1'));
      expect(
        read,
        throwsA(
          isA<ReposManifestException>().having(
            (x) => x.problems.join('\n'),
            'problems',
            contains('wb/repos.yaml: version:'),
          ),
        ),
      );
    },
  );

  test('BLDBAS-RWS-7: a workspace entry with hosts is refused', () {
    expect(
      () => ReposManifest.parse('''
version: 2
root: {url: "$_u/root.git", branch: main}
repos:
  - {path: wa, url: "$_u/wa.git", kind: workspace, branch: main, hosts: [mbp]}
'''),
      throwsA(
        isA<ReposManifestException>().having(
          (x) => x.problems.join('\n'),
          'problems',
          contains('presence decides'),
        ),
      ),
    );
  });

  test(
    'BLDBAS-RWS-8: a root file with workspace: is refused, a workspace file parses alone',
    () {
      expect(
        () => ReposManifest.parse('$_rootFile\nworkspace: {description: x}\n'),
        throwsA(isA<ReposManifestException>()),
      );
      final w = ReposManifest.parse(_waFile, workspaceFile: true);
      expect(w.isWorkspaceFile, isTrue);
      expect(w.workspaceDescription, 'workspace a');
      expect(w.entries.map((e) => e.path), ['pkg/one', 'inner']);
    },
  );

  test(
    'BLDBAS-RWS-9: RepoSet: workspaces are members, an absent one is no missing clone',
    () {
      final set = RepoSet.load(root: root, host: 'host1');
      final byRel = {for (final m in set.members) m.relPath: m};
      expect(byRel['wa']!.kind, RepoKind.workspace);
      expect(byRel['wa']!.inGitSet, isTrue);
      expect(byRel['wa/inner']!.repoClass, RepoClass.entry);
      expect(byRel['wa/pkg/one']!.repoClass, RepoClass.missing);
      expect(byRel['wa/inner/deep']!.repoClass, RepoClass.missing);
      expect(byRel.containsKey('wc'), isFalse);
      expect(byRel.containsKey('wc/below'), isFalse);
      expect(byRel.containsKey('wb/up'), isFalse, reason: 'host2 only');
    },
  );

  test('BLDBAS-RWS-10: the root is found from inside a workspace: its own '
      'repos.yaml is passed over; a workspace without its root has none '
      '[2026-12-16]', () {
    expect(findReposRoot(p.join(root, 'wa', 'inner')), root);
    expect(findReposRoot(p.join(root, 'wa')), root);
    final set = RepoSet.discover(p.join(root, 'wa', 'inner'), host: 'host1');
    expect(set, isNotNull);
    expect(set!.root, root);
    expect(upstreamPaths(p.join(root, 'wb')), {p.join(root, 'wb', 'up')});
    final lone = Directory(p.join(tmp.path, 'lone'))..createSync();
    File(p.join(lone.path, 'repos.yaml')).writeAsStringSync(_waFile);
    expect(findReposRoot(lone.path), isNull);
  });

  test('BLDBAS-RWS-11: collectProblems: an entry listed in two files is a '
      'problem, the first file keeps it, the view is composed [2026-12-21]', () {
    write(
      'repos.yaml',
      _rootFile.replaceFirst(
        'repos:\n',
        'repos:\n  - {path: wa/pkg/one, url: "$_u/one.git", kind: code, branch: main}\n',
      ),
    );
    final m = ReposManifest.read(
      p.join(root, 'repos.yaml'),
      collectProblems: true,
    );
    expect(m.problems, [contains('wa/pkg/one: listed in two files')]);
    final one = m.entries.where((e) => e.path == 'wa/pkg/one').toList();
    expect(one, hasLength(1));
    expect(one.single.workspace, '');
    expect(m.entries.map((e) => e.path), contains('wa/inner/deep'));
    expect(read, throwsA(isA<ReposManifestException>()));
  });

  test('BLDBAS-RWS-12: a workspace\'s own repos.yaml is read as the top of a '
      'tree of its own [2026-12-21]', () {
    final m = ReposManifest.read(p.join(root, 'wa', 'repos.yaml'));
    expect(m.isWorkspaceFile, isTrue);
    expect(m.workspaceDescription, 'workspace a');
    expect(m.entries.map((e) => e.path).toSet(), {
      'pkg/one',
      'inner',
      'inner/deep',
    });
    expect(m.unmanaged, ['scratch']);
  });

  test('BLDBAS-RWS-13: RepoSet.load takes a manifest already read; covers '
      'leaves out unmanaged clones and skipped folders [2026-12-21]', () {
    final m = read();
    final set = RepoSet.load(root: root, host: 'host1', manifest: m);
    expect(identical(set.manifest, m), isTrue);
    expect(RepoSet.covers(root, m, p.join(root, 'wa', 'pkg')), isTrue);
    expect(
      RepoSet.covers(root, m, p.join(root, 'wa', 'scratch', 'x')),
      isFalse,
    );
    expect(RepoSet.covers(root, m, p.join(root, 'ztmp', 'x')), isFalse);
    expect(RepoSet.covers(root, m, p.join(tmp.path, 'elsewhere')), isFalse);
  });
}
