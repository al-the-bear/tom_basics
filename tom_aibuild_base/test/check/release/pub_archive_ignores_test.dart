/// The archive-ignore parser (lib/src/check/release/pub_archive_ignores.dart),
/// behind the rule `release.archive-ignores`: PAI2 holds it to pub's wording
/// (moved from tom_specs_clitool, tom_specs checksplit5).
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  group('PAI2: parsing pub output', () {
    test('reads the listed paths and stops at the next item', () {
      const output = '''
Validating package...
Package has 1 warning.
* 2 checked-in files are ignored by a `.gitignore`.
  Files that are checked in while gitignored:
  doc/api/api_summary_a.md
  doc/api/api_summary_b.md

* Another warning.
''';
      expect(parseCheckedInIgnored(output), [
        'doc/api/api_summary_a.md',
        'doc/api/api_summary_b.md',
      ]);
    });

    test('reads the singular form', () {
      const output = '''
* 1 checked-in file is ignored by a `.gitignore`.
  Files that are checked in while gitignored:
  doc/api/api_summary_a.md
''';
      expect(parseCheckedInIgnored(output), ['doc/api/api_summary_a.md']);
    });

    test('reads the form with an explanation and blank lines before the '
        'list (pub of Dart 3.14) [2026-12-31]', () {
      const output = '''
Package validation found the following potential issue:
* 1 checked-in file is ignored by a `.gitignore`.
  Previous versions of Pub would include those in the published package.
  
  Consider adjusting your `.gitignore` files to not ignore those files, and if you do not wish to
  publish these files use `.pubignore`. See also dart.dev/go/pubignore
  
  Files that are checked in while gitignored:
  
  doc/api/api_summary_c.md
  
  
The server may enforce additional checks.
''';
      expect(parseCheckedInIgnored(output), ['doc/api/api_summary_c.md']);
    });

    test('a clean run names nothing', () {
      expect(parseCheckedInIgnored('Package has 0 warnings.\n'), isEmpty);
    });
  });
}
