/// `:licenses`, ported from `_bin/test_check_licenses.py`: offline
/// throughout — repositories, visibilities and licence texts are handed in
/// as data, so nothing walks git or asks GitHub. The live tree cannot show
/// the check failing: a tree with no GPL file and no missing licence looks
/// the same as a check that classifies nothing.
///
/// Test IDs: BK-LIC-1..24.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/licenses.dart';

const bsd3 =
    '''Copyright (c) 2026, Peter Nicolai Alexis Kyaw. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:
3. Neither the name of the copyright holder nor the names of its contributors
   may be used to endorse or promote products derived from this software.''';
const bsd2 = '''Copyright (c) 2026. All rights reserved.
Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:
1. Redistributions of source code must retain the above copyright notice.''';
const mit = '''MIT License
Permission is hereby granted, free of charge, to any person obtaining a copy''';
const apache = '''                                 Apache License
                           Version 2.0, January 2004''';
const gpl3 = '''                    GNU GENERAL PUBLIC LICENSE
                       Version 3, 29 June 2007''';
const lgpl = '                   GNU LESSER GENERAL PUBLIC LICENSE';
const agpl = '                    GNU AFFERO GENERAL PUBLIC LICENSE';
const mpl = 'Mozilla Public License Version 2.0';
const proprietary =
    'Copyright (c) 2024-2026 Peter Nicolai Alexis Kyaw. All rights reserved.';

LicenseRepo repo(String path, String visibility) =>
    LicenseRepo(path: path, slug: 'al-the-bear/$path', visibility: visibility);

LicensePackage pkg(
  String repo,
  String dir,
  String? kind, {
  String? field,
  String licensePath = 'LICENSE',
}) => LicensePackage(
  repo: repo,
  dir: dir,
  name: dir.isEmpty ? repo : dir,
  manifest: 'pubspec.yaml',
  spdxField: field,
  licensePath: kind == null ? null : licensePath,
  licenseKind: kind,
);

List<String> kinds(
  List<LicenseRepo> repos,
  List<LicensePackage> packages, [
  List<LicenseFile> files = const [],
]) => [for (final f in licenseFindings(repos, packages, files)) f.kind]..sort();

void main() {
  group('classify', () {
    test('BK-LIC-1: each licence text is told by its words [2026-12-27]', () {
      const cases = {
        bsd3: 'BSD-3-Clause',
        bsd2: 'BSD-2-Clause',
        mit: 'MIT',
        apache: 'Apache-2.0',
        gpl3: 'GPL',
        lgpl: 'LGPL',
        agpl: 'AGPL',
        mpl: 'MPL-2.0',
        proprietary: 'Proprietary',
        'Some licence nobody knows': 'unknown',
      };
      cases.forEach((text, kind) {
        expect(classifyLicense(text), kind, reason: kind);
      });
    });

    test('BK-LIC-2: the MPL is not copyleft for naming the GNU licences '
        '[2026-12-27]', () {
      const text =
          'Mozilla Public License Version 2.0\n==\n1.12. "Secondary License" '
          'means either the GNU General Public License, Version 2.0, the GNU '
          'Lesser General Public License, Version 2.1, the GNU Affero General '
          'Public License, Version 3.0, or any later versions of those '
          'licenses.';
      expect(classifyLicense(text), 'MPL-2.0');
    });

    test('BK-LIC-3: BSD is not proprietary for its copyright line '
        '[2026-12-27]', () {
      expect(classifyLicense(bsd3), 'BSD-3-Clause');
    });

    test('BK-LIC-4: GPL, LGPL and AGPL are copyleft, the others not '
        '[2026-12-27]', () {
      for (final k in ['GPL', 'LGPL', 'AGPL']) {
        expect(isCopyleft(k), isTrue, reason: k);
      }
      for (final k in ['MIT', 'BSD-3-Clause', 'Apache-2.0', 'MPL-2.0']) {
        expect(isCopyleft(k), isFalse, reason: k);
      }
    });

    test('BK-LIC-5: SPDX fields [2026-12-27]', () {
      expect(classifySpdx('BSD-3-Clause'), 'BSD-3-Clause');
      expect(classifySpdx('MIT'), 'MIT');
      expect(classifySpdx('GPL-3.0-or-later'), 'GPL');
      expect(classifySpdx('LGPL-2.1'), 'LGPL');
      expect(classifySpdx('UNLICENSED'), 'Proprietary');
      expect(classifySpdx('SEE LICENSE IN LICENSE'), isNull);
    });

    test('BK-LIC-6: a file pointing elsewhere names no licence '
        '[2026-12-27]', () {
      expect(
        classifyLicense(
          '# License\n\nSee each folder/package for its specific license.\n',
        ),
        'pointer',
      );
    });
  });

  group('names and paths', () {
    test('BK-LIC-7: licence files; source files named after licences are '
        'not [2026-12-27]', () {
      for (final n in [
        'LICENSE',
        'LICENSE.md',
        'LICENCE.txt',
        'COPYING',
        'LICENSE-MIT',
        'license',
      ]) {
        expect(isLicenseFile(n), isTrue, reason: n);
      }
      for (final n in [
        'license_classifier.dart',
        'licence_rules_test.dart',
        'license_test.dart',
        'LicenseView.ts',
        'licenses.md',
      ]) {
        expect(isLicenseFile(n), isFalse, reason: n);
      }
    });

    test('BK-LIC-8: the nearest licence file covers a package '
        '[2026-12-27]', () {
      const files = {
        '': 'LICENSE',
        'group': 'group/LICENSE',
        'group/pkg_own': 'group/pkg_own/LICENSE',
      };
      expect(nearestLicense('group/pkg_own', files), 'group/pkg_own/LICENSE');
      expect(nearestLicense('group/pkg_a', files), 'group/LICENSE');
      expect(nearestLicense('other/pkg', files), 'LICENSE');
      expect(nearestLicense('x/y', const {}), isNull);
    });

    test('BK-LIC-9: shipped manifests; test, example and fixture folders are '
        'not [2026-12-27]', () {
      expect(isPackageManifest('tom_basics/pubspec.yaml'), isTrue);
      expect(isPackageManifest('pubspec.yaml'), isTrue);
      expect(isPackageManifest('ext/package.json'), isTrue);
      expect(isPackageManifest('ext/package-lock.json'), isFalse);
      for (final path in [
        'pkg/test/fixtures/a/pubspec.yaml',
        'pkg/example/pubspec.yaml',
        'pkg/node_modules/x/package.json',
        'pkg/testdata/pubspec.yaml',
        'pkg/test_fixtures/b/pubspec.yaml',
      ]) {
        expect(isPackageManifest(path), isFalse, reason: path);
      }
    });

    test('BK-LIC-10: GitHub slugs from origin URLs [2026-12-27]', () {
      expect(
        githubSlug('git@github.com:al-the-bear/tom_basics.git'),
        'al-the-bear/tom_basics',
      );
      expect(githubSlug('https://github.com/al-the-bear/x'), 'al-the-bear/x');
      expect(githubSlug('https://gitlab.com/a/b.git'), isNull);
      expect(githubSlug(null), isNull);
    });
  });

  group('findings', () {
    test('BK-LIC-11: a clean tree [2026-12-27]', () {
      expect(kinds([repo('a', 'public')], [pkg('a', 'p', 'MIT')]), isEmpty);
    });

    test('BK-LIC-12: a GPL file anywhere [2026-12-27]', () {
      expect(
        kinds(
          [repo('a', 'private')],
          [],
          [const LicenseFile('a', 'vendor/x/COPYING', 'GPL')],
        ),
        ['GPL'],
      );
    });

    test('BK-LIC-13: a GPL package [2026-12-27]', () {
      expect(kinds([repo('a', 'private')], [pkg('a', 'p', 'LGPL')]), ['GPL']);
    });

    test('BK-LIC-14: GPL in a manifest field, and its mismatch '
        '[2026-12-27]', () {
      expect(
        kinds([repo('a', 'private')], [pkg('a', 'p', 'MIT', field: 'GPL-3.0')]),
        ['GPL', 'MISMATCH'],
      );
    });

    test('BK-LIC-15: missing in a public repository [2026-12-27]', () {
      expect(kinds([repo('a', 'public')], [pkg('a', 'p', null)]), ['MISSING']);
    });

    test('BK-LIC-16: missing in a private repository is no finding '
        '[2026-12-27]', () {
      expect(kinds([repo('a', 'private')], [pkg('a', 'p', null)]), isEmpty);
    });

    test('BK-LIC-17: missing with an unknown visibility is not measured '
        '[2026-12-27]', () {
      expect(kinds([repo('a', 'unknown')], [pkg('a', 'p', null)]), [
        'NOT_MEASURED',
      ]);
    });

    test('BK-LIC-18: a public repository without any licence; one with '
        'package licences needs no root licence [2026-12-27]', () {
      expect(kinds([repo('a', 'public')], []), ['MISSING']);
      expect(
        kinds(
          [repo('a', 'public')],
          [pkg('a', 'p', 'MIT', licensePath: 'p/LICENSE')],
        ),
        isEmpty,
      );
    });

    test('BK-LIC-19: a manifest field mismatch; an unknown licence text '
        '[2026-12-27]', () {
      expect(
        kinds(
          [repo('a', 'public')],
          [pkg('a', 'p', 'BSD-3-Clause', field: 'MIT')],
        ),
        ['MISMATCH'],
      );
      expect(kinds([repo('a', 'public')], [pkg('a', 'p', 'unknown')]), [
        'UNKNOWN',
      ]);
    });
  });

  group('forks and vendored code: only copyleft concerns us', () {
    test('BK-LIC-20: a vendored mismatch is no finding [2026-12-27]', () {
      expect(
        kinds(
          [repo('a', 'public')],
          [pkg('a', 'x/vendor/lib', 'Apache-2.0', field: 'ISC')],
        ),
        isEmpty,
      );
    });

    test('BK-LIC-21: an xternal repository missing a licence; a GitHub fork '
        'with an unknown licence: no finding [2026-12-27]', () {
      expect(
        kinds(
          [repo('tom_ai/xternal/f', 'public')],
          [pkg('tom_ai/xternal/f', 'p', null)],
        ),
        isEmpty,
      );
      const forked = LicenseRepo(
        path: 'f',
        slug: 'al-the-bear/f',
        visibility: 'public',
        fork: true,
      );
      expect(kinds([forked], [pkg('f', 'p', 'unknown')]), isEmpty);
      expect(kinds([forked], []), isEmpty);
    });

    test('BK-LIC-22: copyleft in foreign code is still a finding '
        '[2026-12-27]', () {
      expect(kinds([repo('a', 'public')], [pkg('a', 'third_party/q', 'GPL')]), [
        'GPL',
      ]);
      expect(
        kinds(
          [repo('a', 'public')],
          [pkg('a', 'vendor/q', 'MIT', field: 'AGPL-3.0')],
        ),
        ['GPL'],
      );
    });

    test('BK-LIC-23: our own code is still checked [2026-12-27]', () {
      expect(kinds([repo('a', 'public')], [pkg('a', 'vendors_guide', null)]), [
        'MISSING',
      ]);
    });
  });

  test('BK-LIC-24: the overview has the tables and the findings '
      '[2026-12-27]', () {
    final repos = [repo('a', 'public')];
    final packages = [pkg('a', 'p', 'MIT'), pkg('a', 'q', null)];
    final md = renderLicenses(
      repos,
      packages,
      const [],
      licenseFindings(repos, packages, const []),
      '2026-12-27',
    );
    expect(md, contains('| `p` |'));
    expect(md, contains('MISSING'));
    expect(md, contains('## Packages by licence'));
    expect(md, contains('Generated on 2026-12-27 by `buildkit :licenses'));
  });

  test('BK-LIC-25: a package name is written as code, so a template name '
      'such as __PROJECT_NAME__ is not read as emphasis [2026-12-29]', () {
    final repos = [repo('a', 'private')];
    final md = renderLicenses(
      repos,
      [pkg('a', '__PROJECT_NAME__', null)],
      const [],
      const [],
      '2026-12-29',
    );
    expect(md, contains('| `__PROJECT_NAME__` |'));
    expect(md, isNot(contains('| __PROJECT_NAME__ |')));
  });
}
