/// `pubspec.boilerplate` — tom_core's check_pubspec_boilerplate.py: a
/// pubspec still carrying `flutter create` / `dart create` output. The
/// historical fault (tom_flutter_ui_test's pubspec before its repair: the
/// placeholder description and eleven tutorial blocks) beside its repaired
/// twin, every generator placeholder and sentinel (both the application and
/// the package variants), the description's plain, quoted and block-scalar
/// forms, a missing description and the parameters.
///
/// Test IDs: AIBBAS-PBP-1..7.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/pubspec_boilerplate_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// tom_flutter_ui_test/pubspec.yaml before tom_core 9d491dad repaired it:
/// a fresh `flutter create -t app` pubspec plus twelve lines.
const _historical = r"""
name: tom_flutter_ui_test
description: "A new Flutter project."
# The following line prevents the package from being accidentally published to
# pub.dev using `flutter pub publish`. This is preferred for private packages.
publish_to: 'none' # Remove this line if you wish to publish to pub.dev

# The following defines the version and build number for your application.
# A version number is three numbers separated by dots, like 1.2.43
# followed by an optional build number separated by a +.
# Both the version and the builder number may be overridden in flutter
# build by specifying --build-name and --build-number, respectively.
# In Android, build-name is used as versionName while build-number used as versionCode.
# Read more about Android versioning at https://developer.android.com/studio/publish/versioning
# In iOS, build-name is used as CFBundleShortVersionString while build-number is used as CFBundleVersion.
# Read more about iOS versioning at
# https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html
# In Windows, build-name is used as the major, minor, and patch parts
# of the product and file versions while build-number is used as the build suffix.
version: 1.0.0+1

environment:
  sdk: ^3.11.0

# Dependencies specify other packages that your package needs in order to work.
# To automatically upgrade your package dependencies to the latest versions
# consider running `flutter pub upgrade --major-versions`. Alternatively,
# dependencies can be manually updated by changing the version numbers below to
# the latest version available on pub.dev. To see which dependencies have newer
# versions available, run `flutter pub outdated`.
dependencies:
  flutter:
    sdk: flutter
  flutter_localizations:
    sdk: flutter

  # The following adds the Cupertino Icons font to your application.
  # Use with the CupertinoIcons class for iOS style icons.
  cupertino_icons: ^1.0.8

  # Shared preferences for persisting locale settings
  shared_preferences: ^2.2.2

  # Local package dependency
  tom_flutter_ui:
    path: ../tom_flutter_ui
  tom_core_kernel:
    path: ../tom_core_kernel

dev_dependencies:
  flutter_test:
    sdk: flutter

  # The "flutter_lints" package below contains a set of recommended lints to
  # encourage good coding practices. The lint set provided by the package is
  # activated in the `analysis_options.yaml` file located at the root of your
  # package. See that file for information about deactivating specific lint
  # rules and activating additional ones.
  flutter_lints: ^6.0.0

# For information on the generic Dart part of this file, see the
# following page: https://dart.dev/tools/pub/pubspec

# The following section is specific to Flutter packages.
flutter:

  # The following line ensures that the Material Icons font is
  # included with your application, so that you can use the icons in
  # the material Icons class.
  uses-material-design: true

  # To add assets to your application, add an assets section, like this:
  # assets:
  #   - images/a_dot_burr.jpeg
  #   - images/a_dot_ham.jpeg

  # An image asset can refer to one or more resolution-specific "variants", see
  # https://flutter.dev/to/resolution-aware-images

  # For details regarding adding assets from package dependencies, see
  # https://flutter.dev/to/asset-from-package

  # To add custom fonts to your application, add a fonts section here,
  # in this "flutter" section. Each entry in this list should have a
  # "family" key with the font family name, and a "fonts" key with a
  # list giving the asset and other descriptors for the font. For
  # example:
  # fonts:
  #   - family: Schyler
  #     fonts:
  #       - asset: fonts/Schyler-Regular.ttf
  #       - asset: fonts/Schyler-Italic.ttf
  #         style: italic
  #   - family: Trajan Pro
  #     fonts:
  #       - asset: fonts/TrajanPro.ttf
  #       - asset: fonts/TrajanPro_Bold.ttf
  #         weight: 700
  #
  # For details regarding fonts from package dependencies,
  # see https://flutter.dev/to/font-from-package
""";

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_pbp_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = PubspecBoilerplateRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          'enabled': true,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.line}'];
  }

  test('AIBBAS-PBP-1: the historical fault: tom_flutter_ui_test\'s pubspec '
      'reports its placeholder description and each of its eleven tutorial '
      'blocks at its opening line [2026-12-28]', () async {
    write('tom_flutter_ui_test/pubspec.yaml', _historical.substring(1));
    expect(await run('tom_flutter_ui_test'), [
      'pubspec.boilerplate.placeholder-description 2',
      for (final line in [3, 7, 25, 36, 53, 60, 63, 66, 71, 76, 82])
        'pubspec.boilerplate.commentary $line',
    ]);
  });

  test('AIBBAS-PBP-2: the repaired twin is clean: a hand-written description '
      'and hand-written comments are never matched [2026-12-28]', () async {
    write('tom_flutter_ui_test/pubspec.yaml', """
name: tom_flutter_ui_test
description: >-
  Demo application and end-to-end exercise harness for the Tom form framework:
  interactive demo screens and worked examples.
publish_to: 'none'

version: 1.0.0+1

dependencies:
  # Cupertino icon font — required by every Cupertino widget the demos
  # exercise. The following adds a font the demos need.
  cupertino_icons: ^1.0.8
""");
    expect(await run('tom_flutter_ui_test'), isEmpty);
  });

  test('AIBBAS-PBP-3: every generator placeholder is reported, in the plain, '
      'double-quoted and single-quoted forms [2026-12-28]', () async {
    var n = 0;
    for (final d in generatorDescriptions) {
      for (final form in [
        'description: $d',
        'description: "$d"',
        "description: '$d'",
      ]) {
        write('p$n/pubspec.yaml', 'name: p$n\n$form\n');
        expect(await run('p$n'), [
          'pubspec.boilerplate.placeholder-description 2',
        ], reason: form);
        n++;
      }
    }
  });

  test('AIBBAS-PBP-4: a placeholder in a block scalar is folded and found; a '
      'description merely starting like one is not [2026-12-28]', () async {
    write('a/pubspec.yaml', '''
name: a
description: >-
  A new
  Flutter project.
version: 1.0.0
''');
    expect(await run('a'), ['pubspec.boilerplate.placeholder-description 2']);
    write('b/pubspec.yaml', '''
name: b
description: |
  A sample command-line application.

environment:
  sdk: ^3.0.0
''');
    expect(await run('b'), ['pubspec.boilerplate.placeholder-description 2']);
    write('c/pubspec.yaml', '''
name: c
description:
  A starting point for Dart libraries or applications.
''');
    expect(await run('c'), ['pubspec.boilerplate.placeholder-description 2']);
    write('d/pubspec.yaml', '''
name: d
description: A new Flutter project. It renders the board of the demo.
''');
    expect(await run('d'), isEmpty);
  });

  test('AIBBAS-PBP-5: a missing or empty description is reported; '
      '`requireDescription: false` allows it [2026-12-28]', () async {
    write('a/pubspec.yaml', 'name: a\nversion: 1.0.0\n');
    expect(await run('a'), ['pubspec.boilerplate.no-description 1']);
    write('b/pubspec.yaml', 'name: b\ndescription: ""\nversion: 1.0.0\n');
    expect(await run('b'), ['pubspec.boilerplate.no-description 2']);
    expect(await run('a', {'requireDescription': false}), isEmpty);
  });

  test('AIBBAS-PBP-6: every generator sentinel is reported wherever it is '
      'indented, the package variants included [2026-12-28]', () async {
    write(
      'a/pubspec.yaml',
      [
        'name: a',
        'description: The a package.',
        for (final (i, s) in generatorCommentary.indexed)
          '${' ' * (i % 3 * 2)}$s and more',
      ].join('\n'),
    );
    expect(await run('a'), [
      for (var i = 0; i < generatorCommentary.length; i++)
        'pubspec.boilerplate.commentary ${i + 3}',
    ]);
  });

  test('AIBBAS-PBP-7: the parameters replace the lists: a project\'s own '
      'placeholder and sentinel are reported, the defaults then are not '
      '[2026-12-28]', () async {
    write('a/pubspec.yaml', '''
name: a
description: TODO describe me.
# Generated by our template; edit below.
# The following adds the Cupertino Icons font to your application.
''');
    expect(await run('a'), ['pubspec.boilerplate.commentary 4']);
    expect(
      await run('a', {
        'placeholders': ['TODO describe me.'],
        'commentary': ['# Generated by our template'],
      }),
      [
        'pubspec.boilerplate.placeholder-description 2',
        'pubspec.boilerplate.commentary 3',
      ],
    );
  });

  test('AIBBAS-PBP-8: the rule is opt-in: `enabled` (default false) switches '
      'it on [2026-12-28]', () async {
    write(
      'pkg/pubspec.yaml',
      'name: pkg\ndescription: A real package.\n'
          '# The following section is specific to Flutter packages.\n',
    );
    expect(await run('pkg', {'enabled': false}), isEmpty);
    expect(await run('pkg'), hasLength(1));
  });
}
