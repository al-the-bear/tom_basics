/// The closure of an `index-md` citation corpus
/// (`lib/src/check/citations/citation_coverage.dart`): a file of the
/// inspected packages that cites the set and that no corpus list reaches is
/// reported, so a package documented today is gated today.
///
/// The live corpora are held by `docs.section-refs` runs with their
/// `closure` configured.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  group('findCitationCoverageGaps', () {
    test('an ungated citing package is reported — README, doc/ and lib', () {
      // Anti-vacuity, and the only honest way to get it: every real package is
      // now inside a scan set, so the walker is shown a package that is not.
      // A live-tree assertion of "no gaps" passes just as loudly when the
      // walker looks at nothing.
      final tmp = Directory.systemTemp.createTempSync('scan_set_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final pkg = Directory(p.join(tmp.path, 'tom_ai', 'ai_build', 'tom_fake'))
        ..createSync(recursive: true);
      File(
        p.join(pkg.path, 'README.md'),
      ).writeAsStringSync('See `som_multiplatform_spec_model.md` §12.');
      Directory(p.join(pkg.path, 'doc')).createSync();
      File(
        p.join(pkg.path, 'doc', 'guide.md'),
      ).writeAsStringSync('Per `tom_specs_model_rules.md` §5.2.');
      Directory(p.join(pkg.path, 'lib')).createSync();
      File(
        p.join(pkg.path, 'lib', 'fake.dart'),
      ).writeAsStringSync('/// Per `codespecs_mapping.md` §4.1.\nclass A {}');

      final gaps = findCitationCoverageGaps(
        root: tmp.path,
        packageRoots: const ['tom_ai/ai_build/tom_fake'],
        readmes: const [],
        docRoots: const [],
        sourceRoots: const [],
      );

      expect(gaps.map((g) => g.kind).toSet(), {
        'README',
        'doc folder',
        'source tree',
      }, reason: 'all three set kinds must be checked, not just the first');
    });

    test('every source directory is walked, not only lib/', () {
      // The hole this suite used to have: the walk read three kinds while the
      // library's own doc comment stated the rule as *citing, not kind*. A
      // citing `bin/`, `test/` or `tool/` was exactly the case the stated rule
      // covered and the implementation did not.
      final tmp = Directory.systemTemp.createTempSync('scan_set_dirs_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final pkg = Directory(p.join(tmp.path, 'tom_ai', 'ai_build', 'tom_dirs'))
        ..createSync(recursive: true);

      for (final dir in ['bin', 'test', 'tool', 'example']) {
        Directory(p.join(pkg.path, dir)).createSync();
        File(p.join(pkg.path, dir, 'a.dart')).writeAsStringSync(
          '/// Per `codespecs_mapping.md` §4.1.\nvoid main() {}',
        );
      }

      final gaps = findCitationCoverageGaps(
        root: tmp.path,
        packageRoots: const ['tom_ai/ai_build/tom_dirs'],
        readmes: const [],
        docRoots: const [],
        sourceRoots: const [],
      );

      expect(
        gaps.map((g) => g.path).toSet(),
        {
          'tom_ai/ai_build/tom_dirs/bin',
          'tom_ai/ai_build/tom_dirs/test',
          'tom_ai/ai_build/tom_dirs/tool',
          'tom_ai/ai_build/tom_dirs/example',
        },
        reason:
            'each source directory is its own gap: they are separate '
            'entries of the corpus\'s sources, so the repair is per '
            'directory',
      );
    });

    test('a citing tool/ script is reported even though it is not Dart', () {
      // `tool/` is shell, Python and YAML, and in all three the `#` comment is
      // the documentation. A walk that looked for `.dart` alone would report a
      // shell script that cites as needing no gate.
      final tmp = Directory.systemTemp.createTempSync('scan_set_sh_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final pkg = Directory(p.join(tmp.path, 'tom_ai', 'ai_build', 'tom_sh'))
        ..createSync(recursive: true);
      Directory(p.join(pkg.path, 'tool')).createSync();
      File(p.join(pkg.path, 'tool', 'run.sh')).writeAsStringSync(
        '#!/usr/bin/env bash\n# Per `codespecs_mapping.md` §4.1.\nexit 0\n',
      );

      expect(
        findCitationCoverageGaps(
          root: tmp.path,
          packageRoots: const ['tom_ai/ai_build/tom_sh'],
          readmes: const [],
          docRoots: const [],
          sourceRoots: const [],
        ).map((g) => g.path).toList(),
        ['tom_ai/ai_build/tom_sh/tool'],
      );
    });

    test(
      'a § outside a comment does not make a directory a scan-set member',
      () {
        // The gate reads comments, so the coverage walk must too. A `§` in a
        // string literal is not a citation anyone follows, and reporting the
        // directory would send someone to add a root that then finds nothing.
        final tmp = Directory.systemTemp.createTempSync('scan_set_str_');
        addTearDown(() => tmp.deleteSync(recursive: true));
        final pkg = Directory(p.join(tmp.path, 'tom_ai', 'ai_build', 'tom_str'))
          ..createSync(recursive: true);
        Directory(p.join(pkg.path, 'test')).createSync();
        File(p.join(pkg.path, 'test', 'a_test.dart')).writeAsStringSync(
          "void main() {\n  const fixture = '/// Per `x.md` §4.1.';\n"
          '  print(fixture);\n}\n',
        );

        expect(
          findCitationCoverageGaps(
            root: tmp.path,
            packageRoots: const ['tom_ai/ai_build/tom_str'],
            readmes: const [],
            docRoots: const [],
            sourceRoots: const [],
          ),
          isEmpty,
        );
      },
    );

    test('a package that cites nothing needs no scan set', () {
      // The membership rule is *citing*, not *kind*: listing a package with no
      // citations would only add files to scan.
      final tmp = Directory.systemTemp.createTempSync('scan_set_quiet_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final pkg = Directory(p.join(tmp.path, 'tom_ai', 'ai_build', 'tom_quiet'))
        ..createSync(recursive: true);
      File(p.join(pkg.path, 'README.md')).writeAsStringSync('No citations.');
      Directory(p.join(pkg.path, 'lib')).createSync();
      File(
        p.join(pkg.path, 'lib', 'quiet.dart'),
      ).writeAsStringSync('/// Plain prose.\nclass A {}');

      expect(
        findCitationCoverageGaps(
          root: tmp.path,
          packageRoots: const ['tom_ai/ai_build/tom_quiet'],
          readmes: const [],
          docRoots: const [],
          sourceRoots: const [],
        ),
        isEmpty,
      );
    });

    test('a file the corpus reaches is no gap [2026-12-31]', () {
      final tmp = Directory.systemTemp.createTempSync('scan_set_held_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final pkg = Directory(p.join(tmp.path, 'pkg'))..createSync();
      File(p.join(pkg.path, 'README.md')).writeAsStringSync('See `a.md` §1.');
      Directory(p.join(pkg.path, 'doc')).createSync();
      File(
        p.join(pkg.path, 'doc', 'guide.md'),
      ).writeAsStringSync('Per `a.md` §2.');
      Directory(p.join(pkg.path, 'lib')).createSync();
      File(
        p.join(pkg.path, 'lib', 'a.dart'),
      ).writeAsStringSync('/// Per `a.md` §3.\nclass A {}');

      expect(
        findCitationCoverageGaps(
          root: tmp.path,
          packageRoots: const ['pkg'],
          readmes: const ['pkg/README.md'],
          docRoots: const ['pkg/doc'],
          sourceRoots: const ['pkg/lib'],
        ),
        isEmpty,
      );
    });
  });
}
