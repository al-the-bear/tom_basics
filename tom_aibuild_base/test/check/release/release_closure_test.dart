/// The release-set dependency closure (lib/src/check/release/
/// release_closure.dart), the walker behind the rule `release.closure`:
/// RCL2–RCL7 hold its verdicts and the manifest's loading against synthetic
/// fixtures (moved from tom_specs_clitool, tom_specs checksplit5).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  group('RCL2–RCL6: fixture verdicts', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('release_closure_'));
    tearDown(() => root.deleteSync(recursive: true));

    void writePackage(
      String dir,
      String name,
      String deps, {
      String devDeps = '',
      String? overridesFile,
    }) {
      final pkgDir = Directory(p.join(root.path, dir))
        ..createSync(recursive: true);
      File(p.join(pkgDir.path, 'pubspec.yaml')).writeAsStringSync('''
name: $name
environment:
  sdk: ^3.0.0
dependencies:
$deps
dev_dependencies:
$devDeps
''');
      if (overridesFile != null) {
        File(
          p.join(pkgDir.path, 'pubspec_overrides.yaml'),
        ).writeAsStringSync(overridesFile);
      }
    }

    ReleaseManifest manifest({
      Map<String, String> releaseSet = const {},
      Map<String, ReleaseAllowEntry> allow = const {},
      List<String> forbid = const [
        'tom_brain_*',
        'tom_assistant*',
        'tom_d4rt',
        'tom_spec_engine',
      ],
    }) => ReleaseManifest(
      releaseSet: releaseSet,
      sourceOnly: const [],
      allow: allow,
      forbid: forbid,
      workspacePrefixes: const ['tom_'],
    );

    test('RCL2: a forbidden dependency fails naming the edge', () {
      writePackage('pkg_a', 'tom_pkg_a', '  tom_brain_shared: ^1.0.0\n');
      final report = checkReleaseClosure(
        manifest: manifest(releaseSet: {'tom_pkg_a': 'pkg_a'}),
        workspaceRoot: root.path,
      );
      expect(report.isClosed, isFalse);
      final v = report.violations.single;
      expect(v.kind, ClosureViolationKind.forbidden);
      expect(v.describe(), contains('tom_pkg_a -> tom_brain_shared'));
    });

    test('RCL2: a forbidden dev dependency fails too', () {
      writePackage(
        'pkg_a',
        'tom_pkg_a',
        '  path: ^1.9.0\n',
        devDeps: '  tom_assistant_core: ^1.0.0\n',
      );
      final report = checkReleaseClosure(
        manifest: manifest(releaseSet: {'tom_pkg_a': 'pkg_a'}),
        workspaceRoot: root.path,
      );
      final v = report.violations.single;
      expect(v.kind, ClosureViolationKind.forbidden);
      expect(v.edgeKind, ClosureEdgeKind.devDependency);
      expect(v.describe(), contains('tom_pkg_a -> tom_assistant_core'));
    });

    test('RCL2: a forbidden pubspec_overrides entry fails too', () {
      writePackage(
        'pkg_a',
        'tom_pkg_a',
        '  path: ^1.9.0\n',
        overridesFile:
            'dependency_overrides:\n'
            '  tom_d4rt:\n    path: ../elsewhere\n',
      );
      final report = checkReleaseClosure(
        manifest: manifest(releaseSet: {'tom_pkg_a': 'pkg_a'}),
        workspaceRoot: root.path,
      );
      final v = report.violations.single;
      expect(v.kind, ClosureViolationKind.forbidden);
      expect(v.edgeKind, ClosureEdgeKind.override);
    });

    test(
      'RCL3: an unapproved workspace dependency fails; third-party passes',
      () {
        writePackage(
          'pkg_a',
          'tom_pkg_a',
          '  tom_mystery: ^1.0.0\n  args: ^2.6.0\n',
        );
        final report = checkReleaseClosure(
          manifest: manifest(releaseSet: {'tom_pkg_a': 'pkg_a'}),
          workspaceRoot: root.path,
        );
        final v = report.violations.single;
        expect(v.kind, ClosureViolationKind.unapprovedWorkspace);
        expect(v.describe(), contains('tom_pkg_a -> tom_mystery'));
      },
    );

    test('RCL4: the walk continues through an approved crossing and catches '
        'what sits behind it', () {
      writePackage('pkg_a', 'tom_pkg_a', '  tom_published: ^1.0.0\n');
      writePackage(
        'published',
        'tom_published',
        '  tom_brain_memory: ^1.0.0\n',
      );
      final report = checkReleaseClosure(
        manifest: manifest(
          releaseSet: {'tom_pkg_a': 'pkg_a'},
          allow: {
            'tom_published': const ReleaseAllowEntry(
              name: 'tom_published',
              path: 'published',
              reason: 'published to pub.dev',
            ),
          },
        ),
        workspaceRoot: root.path,
      );
      final v = report.violations.single;
      expect(v.kind, ClosureViolationKind.forbidden);
      expect(
        v.describe(),
        contains('tom_published -> tom_brain_memory'),
        reason:
            'approving the crossing must not approve what sits behind '
            'it',
      );
      expect(report.approvedCrossings, 1);
    });

    test('RCL4: a clean approved crossing passes', () {
      writePackage('pkg_a', 'tom_pkg_a', '  tom_published: ^1.0.0\n');
      writePackage('published', 'tom_published', '  yaml: ^3.1.2\n');
      final report = checkReleaseClosure(
        manifest: manifest(
          releaseSet: {'tom_pkg_a': 'pkg_a'},
          allow: {
            'tom_published': const ReleaseAllowEntry(
              name: 'tom_published',
              path: 'published',
              reason: 'published to pub.dev',
            ),
          },
        ),
        workspaceRoot: root.path,
      );
      expect(report.violations, isEmpty);
    });

    test(
      'RCL5: an allow entry matching a forbid pattern is a manifest error',
      () {
        writePackage('pkg_a', 'tom_pkg_a', '  {}\n');
        final report = checkReleaseClosure(
          manifest: manifest(
            releaseSet: {'tom_pkg_a': 'pkg_a'},
            allow: {
              'tom_brain_memory': const ReleaseAllowEntry(
                name: 'tom_brain_memory',
                reason: 'nice try',
              ),
            },
          ),
          workspaceRoot: root.path,
        );
        expect(
          report.violations.map((v) => v.kind),
          contains(ClosureViolationKind.manifest),
        );
        expect(
          report.violations.map((v) => v.describe()).join('\n'),
          contains('tom_brain_memory'),
        );
      },
    );

    test('RCL6: a path dependency pointing at a stray copy fails', () {
      writePackage(
        'pkg_a',
        'tom_pkg_a',
        '  tom_pkg_b:\n    path: ../stray/pkg_b\n',
      );
      writePackage('pkg_b', 'tom_pkg_b', '  {}\n');
      writePackage('stray/pkg_b', 'tom_pkg_b', '  {}\n');
      final report = checkReleaseClosure(
        manifest: manifest(
          releaseSet: {'tom_pkg_a': 'pkg_a', 'tom_pkg_b': 'pkg_b'},
        ),
        workspaceRoot: root.path,
      );
      expect(
        report.violations.map((v) => v.kind),
        contains(ClosureViolationKind.pathMismatch),
      );
    });

    test(
      'RCL6: a pubspec whose name disagrees with the manifest key fails',
      () {
        writePackage('pkg_a', 'tom_pkg_renamed', '  {}\n');
        final report = checkReleaseClosure(
          manifest: manifest(releaseSet: {'tom_pkg_a': 'pkg_a'}),
          workspaceRoot: root.path,
        );
        final v = report.violations.single;
        expect(v.kind, ClosureViolationKind.manifest);
        expect(v.describe(), contains('tom_pkg_renamed'));
      },
    );

    test('RCL6: a missing source_only directory fails', () {
      writePackage('pkg_a', 'tom_pkg_a', '  {}\n');
      final report = checkReleaseClosure(
        manifest: ReleaseManifest(
          releaseSet: const {'tom_pkg_a': 'pkg_a'},
          sourceOnly: const ['gone_dir'],
          allow: const {},
          forbid: const [],
          workspacePrefixes: const ['tom_'],
        ),
        workspaceRoot: root.path,
      );
      final v = report.violations.single;
      expect(v.kind, ClosureViolationKind.manifest);
      expect(v.describe(), contains('gone_dir'));
    });
    test('RCL6: an allowed crossing whose directory is absent says it is '
        'not in this checkout; one present without a pubspec says so', () {
      writePackage(
        'pkg_a',
        'tom_pkg_a',
        '  tom_absent: ^1.0.0\n  tom_empty: ^1.0.0\n',
      );
      Directory(p.join(root.path, 'empty')).createSync();
      final report = checkReleaseClosure(
        manifest: manifest(
          releaseSet: {'tom_pkg_a': 'pkg_a'},
          allow: {
            for (final (name, dir) in [
              ('tom_absent', 'absent'),
              ('tom_empty', 'empty'),
            ])
              name: ReleaseAllowEntry(
                name: name,
                path: dir,
                reason: 'published to pub.dev',
              ),
          },
        ),
        workspaceRoot: root.path,
      );
      final byTarget = {
        for (final v in report.violations) v.from: v.describe(),
      };
      expect(byTarget['tom_absent'], contains('not in this checkout'));
      expect(byTarget['tom_empty'], contains('holds no pubspec.yaml'));
    });
  });

  group('RCL7: manifest loading', () {
    test('an allow entry without a reason refuses to load', () {
      final dir = Directory.systemTemp.createTempSync('release_manifest_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'release_set.yaml'))
        ..writeAsStringSync('''
release_set:
  tom_pkg_a: pkg_a
allow:
  tom_published:
    path: published
''');
      expect(
        () => ReleaseManifest.load(file.path),
        throwsA(isA<FormatException>()),
      );
    });

    test('a manifest that does not exist refuses to load, naming it', () {
      final missing = p.join(
        Directory.systemTemp.path,
        'no_such_release_set.yaml',
      );
      expect(
        () => ReleaseManifest.load(missing),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('not found'),
          ),
        ),
      );
    });
  });
}
