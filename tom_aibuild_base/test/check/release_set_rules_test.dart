/// The release-set rules `release.closure`, `release.drift` and
/// `release.archive-ignores` on planted faults, run as `buildkit :check` runs
/// them (a repository scope, the manifest its setting): a member depending
/// on the excluded plane, a crossing not approved, a member changed since its
/// version commit and not acknowledged, a tracked file a `.gitignore` drops
/// from the archive; and the clean cases beside each (tom_specs checksplit5).
///
/// Test IDs: AIBBAS-RSR-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_rsr_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String git(List<String> args, {String? dir}) {
    final r = Process.runSync('git', args, workingDirectory: dir ?? root);
    if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
    return '${r.stdout}'.trim();
  }

  /// A workspace with the repository `repo` holding the members `a` and `b`
  /// (a depends on b) and the manifest `repo/release_set.yaml`.
  void workspace({String aDeps = '  b:\n    path: ../b\n', String extra = ''}) {
    write(
      'repo/a/pubspec.yaml',
      'name: a\nversion: 1.0.0\ndependencies:\n$aDeps',
    );
    write('repo/a/lib/a.dart', 'void a() {}\n');
    write('repo/b/pubspec.yaml', 'name: b\nversion: 2.0.0\n');
    write('repo/b/lib/b.dart', 'void b() {}\n');
    write('repo/release_set.yaml', '''
release_set:
  a: repo/a
  b: repo/b
source_only: []
allow:
  tom_published:
    reason: published to pub.dev
forbid:
  - tom_brain*
workspace_prefixes:
  - tom_
$extra''');
  }

  Future<List<String>> run(CheckRule rule, {String? manifest}) async {
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.repository, 'repo'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          'manifest': ?manifest,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'repo',
          files: listScopeFiles(root, p.join(root, 'repo')),
        ),
      ),
    );
    return [for (final f in findings) f.code];
  }

  group('release.closure', () {
    test('AIBBAS-RSR-1: a closed set passes; without a manifest the rule does '
        'nothing [2026-12-31]', () async {
      workspace(aDeps: '  b:\n    path: ../b\n  tom_published: ^1.0.0\n');
      expect(
        await run(const ReleaseClosureRule(), manifest: 'release_set.yaml'),
        isEmpty,
      );
      expect(await run(const ReleaseClosureRule()), isEmpty);
    });

    test('AIBBAS-RSR-2: a member depending on the excluded plane is '
        'forbidden [2026-12-31]', () async {
      workspace(aDeps: '  tom_brain_memory: ^1.0.0\n');
      expect(
        await run(const ReleaseClosureRule(), manifest: 'release_set.yaml'),
        ['release.closure.forbidden'],
      );
    });

    test('AIBBAS-RSR-3: a workspace crossing not approved is reported '
        '[2026-12-31]', () async {
      workspace(aDeps: '  tom_unapproved: ^1.0.0\n');
      expect(
        await run(const ReleaseClosureRule(), manifest: 'release_set.yaml'),
        ['release.closure.unapproved-workspace'],
      );
    });

    test('AIBBAS-RSR-4: a manifest that does not read is one finding '
        '[2026-12-31]', () async {
      workspace();
      expect(await run(const ReleaseClosureRule(), manifest: 'absent.yaml'), [
        'release.closure.manifest',
      ]);
    });

    test('AIBBAS-RSR-10: the members\' directories are relative to the '
        'workspace folder holding the repository (its buildkit_master.yaml), '
        'not the Tom root [2026-12-31]', () async {
      write('ws/buildkit_master.yaml', 'name: ws\n');
      write(
        'ws/repo/a/pubspec.yaml',
        'name: a\nversion: 1.0.0\ndependencies:\n  tom_brain_memory: ^1.0.0\n',
      );
      write('ws/repo/release_set.yaml', '''
release_set:
  a: repo/a
source_only: []
allow: {}
forbid:
  - tom_brain*
workspace_prefixes:
  - tom_
''');
      final findings = await const ReleaseClosureRule().check(
        RuleContext(
          scope: const RuleScope(RuleRunClass.repository, 'ws/repo'),
          parameters: {'manifest': 'release_set.yaml'},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: 'ws/repo',
            files: listScopeFiles(root, p.join(root, 'ws/repo')),
          ),
        ),
      );
      expect([for (final f in findings) f.code], ['release.closure.forbidden']);
    });
  });

  group('release.drift', () {
    setUp(() {
      workspace();
      git(['init', '-q', '-b', 'main']);
      git(['config', 'user.email', 't@t']);
      git(['config', 'user.name', 't']);
      git(['add', '.']);
      git(['commit', '-q', '-m', 'versions']);
    });

    test('AIBBAS-RSR-5: every member at the commit that set its version '
        'passes [2026-12-31]', () async {
      expect(
        await run(const ReleaseDriftRule(), manifest: 'release_set.yaml'),
        isEmpty,
      );
    });

    test(
      'AIBBAS-RSR-6: a member changed since its version commit and not '
      'acknowledged is reported; acknowledged it passes [2026-12-31]',
      () async {
        write('repo/b/lib/b.dart', 'void b() => print(1);\n');
        git(['commit', '-qam', 'change b']);
        expect(
          await run(const ReleaseDriftRule(), manifest: 'release_set.yaml'),
          ['release.drift.unacknowledged'],
        );
        File(p.join(root, 'repo/release_set.yaml')).writeAsStringSync(
          'unpublished_drift:\n  b: published with the next release\n',
          mode: FileMode.append,
        );
        git(['commit', '-qam', 'acknowledge']);
        expect(
          await run(const ReleaseDriftRule(), manifest: 'release_set.yaml'),
          isEmpty,
        );
      },
    );

    test('AIBBAS-RSR-7: an acknowledgement naming no member is reported '
        '[2026-12-31]', () async {
      File(p.join(root, 'repo/release_set.yaml')).writeAsStringSync(
        'unpublished_drift:\n  gone: a package no longer released\n',
        mode: FileMode.append,
      );
      git(['commit', '-qam', 'stale']);
      expect(
        await run(const ReleaseDriftRule(), manifest: 'release_set.yaml'),
        ['release.drift.unknown-acknowledgement'],
      );
    });
  });

  group('release.archive-ignores', () {
    setUp(() {
      // One member, publishable, with no dependencies: the dry run needs no
      // network.
      write('repo/release_set.yaml', '''
release_set:
  a: repo/a
source_only: []
allow: {}
forbid: []
workspace_prefixes: []
''');
      write(
        'repo/a/pubspec.yaml',
        'name: a\nversion: 1.0.0\ndescription: A fixture package for the '
            'archive-ignore rule.\nrepository: https://example.com/a\n'
            'environment:\n  sdk: ^3.0.0\n',
      );
      write('repo/a/lib/a.dart', '/// A.\nvoid a() {}\n');
      write('repo/a/README.md', '# a\n');
      write('repo/a/CHANGELOG.md', '## 1.0.0\n\n- First.\n');
      write('repo/a/LICENSE', 'BSD\n');
      git(['init', '-q', '-b', 'main']);
      git(['config', 'user.email', 't@t']);
      git(['config', 'user.name', 't']);
    });

    test('AIBBAS-RSR-8: a member whose tracked files all ship passes '
        '[2026-12-31]', () async {
      git(['add', '.']);
      git(['commit', '-q', '-m', 'a']);
      expect(
        await run(
          const ReleaseArchiveIgnoresRule(),
          manifest: 'release_set.yaml',
        ),
        isEmpty,
      );
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('AIBBAS-RSR-9: a tracked file a .gitignore drops from the archive '
        'is reported [2026-12-31]', () async {
      write('repo/a/doc/api/api_summary_a.md', '# a\n');
      git(['add', '.']);
      git(['commit', '-q', '-m', 'a']);
      write('repo/a/.gitignore', 'doc/api/\n');
      git(['add', 'repo/a/.gitignore']);
      git(['commit', '-q', '-m', 'ignore']);
      final findings = await const ReleaseArchiveIgnoresRule().check(
        RuleContext(
          scope: const RuleScope(RuleRunClass.repository, 'repo'),
          parameters: {'manifest': 'release_set.yaml', 'dart': 'dart'},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: 'repo',
            files: listScopeFiles(root, p.join(root, 'repo')),
          ),
        ),
      );
      expect(
        [for (final f in findings) (f.code, f.file)],
        [
          (
            'release.archive-ignores.dropped',
            'repo/a/doc/api/api_summary_a.md',
          ),
        ],
      );
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
