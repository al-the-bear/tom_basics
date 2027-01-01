/// The fork rules `forks.pins` and `forks.names` over the fork entries of a
/// workspace's `repos.yaml`: check_fork_pins.py's and check_fork_names.py's
/// tests ported to the registry as data.
///
/// Test IDs: AIBBAS-FRK-1..12.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart'
    show ReposManifest, RepoKind;

const _repos = '''
version: 2
workspace: {description: "ws"}
repos:
  - {path: pkg, url: git@github.com:al-the-bear/pkg.git, kind: code, branch: main, description: x}
  - {path: xternal/tom_xterm, url: git@github.com:al-the-bear/tom_xterm.git, kind: fork, branch: tom/4.0.0-no-equatable, description: x, upstream: https://github.com/TerminalStudio/xterm.dart, license: MIT, package: xterm, consumers: ["pkg/view/pubspec.yaml@tom/4.0.0-no-equatable"]}
  - {path: xternal/tom_pluto_grid, url: git@github.com:al-the-bear/tom_pluto_grid.git, kind: fork, branch: tom/8.1.0-row-heights, hosts: [], description: x, package: pluto_grid, consumers: ["pkg/sheet/pubspec.yaml@tom/8.1.0-row-heights"]}
  - {path: xternal/tom_kpasslib, url: git@github.com:al-the-bear/tom_kpasslib.git, kind: fork, branch: tom/1.1.2-patches, description: x, consumers: ["pkg/store/pubspec.yaml"]}
''';

String _gitDep(String name, String repo, String ref) =>
    '''
name: x
dependencies:
  $name:
    git:
      url: https://github.com/al-the-bear/$repo.git
      ref: $ref
''';

/// The fork entries of a workspace's `repos.yaml` [text], as the model
/// reads them.
List<ForkEntry> forksOf(String text) => [
  for (final e in ReposManifest.parse(text, workspaceFile: true).entries)
    if (e.kind == RepoKind.fork) ForkEntry.fromEntry(e),
];

void main() {
  late Map<String, String> pubspecs;
  setUp(() {
    pubspecs = {
      'pkg/view/pubspec.yaml': _gitDep(
        'xterm',
        'tom_xterm',
        'tom/4.0.0-no-equatable',
      ),
      'pkg/sheet/pubspec.yaml': _gitDep(
        'pluto_grid',
        'tom_pluto_grid',
        'tom/8.1.0-row-heights',
      ),
      'pkg/store/pubspec.yaml':
          'name: store\ndependencies:\n  tom_kpasslib: ^1.1.2+tom.4\n',
    };
  });

  List<String> findings() => [
    for (final (code, _, file, subject) in forkPinFindings(
      forksOf(_repos),
      pubspecs,
    ))
      '$code $file $subject',
  ];

  test('AIBBAS-FRK-1: the fork entries read with their registry keys; '
      'GitHub urls in both spellings [2026-12-23]', () {
    final forks = forksOf(_repos);
    expect(
      [for (final f in forks) f.packageName],
      ['xterm', 'pluto_grid', 'tom_kpasslib'],
    );
    expect(
      forks.first.upstream,
      'https://github.com/TerminalStudio/xterm.dart',
    );
    expect(forks.first.license, 'MIT');
    expect(githubRepository('https://github.com/a/b.git'), 'a/b');
    expect(githubRepository('git@github.com:a/b.dart'), 'a/b.dart');
    expect(githubRepository('https://gitlab.com/a/b'), isNull);
  });

  test('AIBBAS-FRK-2: agreement is no finding [2026-12-23]', () {
    expect(findings(), isEmpty);
  });

  test('AIBBAS-FRK-3: the pin moved and the entry did not; a retired branch '
      'name in the entry [2026-12-23]', () {
    pubspecs['pkg/view/pubspec.yaml'] = _gitDep(
      'xterm',
      'tom_xterm',
      'tom/4.1.0-next',
    );
    expect(findings(), ['ref-mismatch pkg/view/pubspec.yaml tom/4.1.0-next']);
  });

  test('AIBBAS-FRK-4: a consumer that is gone, one that does not pin the '
      'fork, one that does not take the package [2026-12-23]', () {
    pubspecs.remove('pkg/sheet/pubspec.yaml');
    pubspecs['pkg/view/pubspec.yaml'] = 'name: view\n';
    pubspecs['pkg/store/pubspec.yaml'] = 'name: store\n';
    expect(findings(), [
      'not-pinned pkg/view/pubspec.yaml al-the-bear/tom_xterm',
      'missing-consumer null pkg/sheet/pubspec.yaml',
      'not-consumed pkg/store/pubspec.yaml tom_kpasslib',
    ]);
  });

  test('AIBBAS-FRK-5: a pin, a path dependency and a version dependency no '
      'entry lists; a git dependency on an unrecorded fork [2026-12-23]', () {
    pubspecs['pkg/other/pubspec.yaml'] = _gitDep(
      'pluto_grid',
      'tom_pluto_grid',
      'tom/8.1.0-row-heights',
    );
    pubspecs['pkg/local/pubspec.yaml'] =
        'name: local\ndependencies:\n  xterm:\n    path: ../../xternal/tom_xterm\n';
    pubspecs['pkg/hosted/pubspec.yaml'] =
        'name: hosted\ndev_dependencies:\n  tom_kpasslib: any\n';
    pubspecs['pkg/new/pubspec.yaml'] = _gitDep('grid', 'tom_new_grid', 'main');
    expect(findings(), [
      'unrecorded pkg/other/pubspec.yaml xternal/tom_pluto_grid',
      'unrecorded pkg/local/pubspec.yaml xternal/tom_xterm',
      'unrecorded pkg/hosted/pubspec.yaml xternal/tom_kpasslib',
      'unknown-fork pkg/new/pubspec.yaml al-the-bear/tom_new_grid',
    ]);
  });

  test('AIBBAS-FRK-6: a consumer recorded at a ref the fork does not follow '
      '[2026-12-23]', () {
    final repos = _repos.replaceFirst(
      'pkg/sheet/pubspec.yaml@tom/8.1.0-row-heights',
      'pkg/sheet/pubspec.yaml@tom/8.0.0-old',
    );
    pubspecs['pkg/sheet/pubspec.yaml'] = _gitDep(
      'pluto_grid',
      'tom_pluto_grid',
      'tom/8.0.0-old',
    );
    expect(
      [for (final f in forkPinFindings(forksOf(repos), pubspecs)) f.$1],
      ['branch-mismatch'],
    );
  });

  test('AIBBAS-FRK-11: only our own forks are pins — another owner\'s git '
      'dependency is skipped, in a consumer and in an unlisted pubspec; a '
      'pin with no ref [2026-12-29]', () {
    const upstream = '''
  upstream_thing:
    git:
      url: https://github.com/someone-else/thing.git
      ref: main
  xterm_upstream:
    git:
      url: https://github.com/TerminalStudio/xterm.dart.git
      ref: master
''';
    pubspecs['pkg/view/pubspec.yaml'] =
        '${pubspecs['pkg/view/pubspec.yaml']}'
        '$upstream';
    pubspecs['pkg/elsewhere/pubspec.yaml'] =
        'name: e\ndependencies:\n$upstream';
    expect(findings(), isEmpty);
    pubspecs['pkg/view/pubspec.yaml'] = pubspecs['pkg/view/pubspec.yaml']!
        .replaceFirst('      ref: tom/4.0.0-no-equatable\n', '');
    expect(
      [
        for (final (code, message, file, subject) in forkPinFindings(
          forksOf(_repos),
          pubspecs,
        ))
          '$code $file $subject ${message.contains('records '
          '`tom/4.0.0-no-equatable`')}',
      ],
      ['ref-mismatch pkg/view/pubspec.yaml null true'],
    );
  });

  group('the rules on a workspace', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_frk_');
      root = tmp.resolveSymbolicLinksSync();
      File(p.join(root, 'repos.yaml')).writeAsStringSync(_repos);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    RuleContext ctx(CheckRule rule) => RuleContext(
      scope: RuleScope(
        RuleRunClass.workspace,
        '',
        entries: ReposManifest.parse(_repos, workspaceFile: true).entries,
      ),
      parameters: const {},
      snapshot: ScopeSnapshot(
        tomRoot: root,
        scopePath: '',
        files: listScopeFiles(root, root),
      ),
    );

    test('AIBBAS-FRK-7: forks.pins reads the tracked pubspecs of the '
        'workspace and its repositories [2026-12-23]', () async {
      Process.runSync('git', ['init', '-q', root]);
      for (final e in pubspecs.entries) {
        File(p.join(root, e.key))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(e.value);
      }
      File(
        p.join(root, 'pkg/view/pubspec.yaml'),
      ).writeAsStringSync('name: v\n');
      Process.runSync('git', ['-C', root, 'add', '-A']);
      final found = await const ForkPinsRule().check(ctx(const ForkPinsRule()));
      expect(
        [for (final f in found) '${f.code} ${f.file}'],
        ['forks.pins.not-pinned pkg/view/pubspec.yaml'],
      );
    });

    test('AIBBAS-FRK-8: forks.names: a name answering with another is a '
        'rename, one answering with itself is silent, one resolving to '
        'nothing is reported [2026-12-23]', () async {
      final answers = {
        'al-the-bear/tom_xterm': 'al-the-bear/tom_xterm',
        'al-the-bear/tom_pluto_grid': 'al-the-bear/tom_pluto_grid2',
        'al-the-bear/tom_kpasslib': null,
      };
      Future<String?> resolve(String r) async => answers[r];
      final rule = ForkNamesRule(resolve: resolve);
      final found = await rule.check(ctx(rule));
      expect(
        [for (final f in found) '${f.code} ${f.evidence}'],
        [
          'forks.names.renamed al-the-bear/tom_pluto_grid',
          'forks.names.missing al-the-bear/tom_kpasslib',
        ],
      );
    });

    test('AIBBAS-FRK-9: no answer from GitHub cannot run, never passes '
        '[2026-12-23]', () async {
      Future<String?> resolve(String r) async =>
          throw const RuleCannotRun('GitHub cannot be reached');
      final rule = ForkNamesRule(resolve: resolve);
      expect(() => rule.check(ctx(rule)), throwsA(isA<RuleCannotRun>()));
    });

    test('AIBBAS-FRK-12: a repos.yaml without a fork is a read-nothing '
        'finding [2027-01-02]', () async {
      const plain = '''
version: 2
workspace: {description: "ws"}
repos:
  - {path: pkg, url: git@github.com:al-the-bear/pkg.git, kind: code, branch: main, description: x}
''';
      final rule = ForkNamesRule(resolve: (r) async => r);
      final found = await rule.check(
        RuleContext(
          scope: RuleScope(
            RuleRunClass.workspace,
            '',
            entries: ReposManifest.parse(plain, workspaceFile: true).entries,
          ),
          parameters: const {},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: '',
            files: listScopeFiles(root, root),
          ),
        ),
      );
      expect(
        [for (final f in found) '${f.code} ${f.file}'],
        ['forks.names.read-nothing repos.yaml'],
      );
    });
  });

  test('AIBBAS-FRK-10: the rules read the forks the scope\'s own repos.yaml '
      'lists, rebased to its folder [2026-12-24]', () {
    final view = [
      for (final e in ReposManifest.parse(_repos, workspaceFile: true).entries)
        e,
    ];
    final scope = RuleScope(RuleRunClass.workspace, '', entries: view);
    final repos = scopeRepos(scope);
    expect(
      [for (final f in repos.forks) f.path],
      ['xternal/tom_xterm', 'xternal/tom_pluto_grid', 'xternal/tom_kpasslib'],
    );
    expect(repos.repositories, contains('pkg'));
    // A workspace scope elsewhere sees none of these entries.
    expect(
      scopeRepos(
        RuleScope(RuleRunClass.workspace, 'other', entries: view),
      ).forks,
      isEmpty,
    );
  });
}
