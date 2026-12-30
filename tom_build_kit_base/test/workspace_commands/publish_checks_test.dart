/// The pure parts of `:publish`: the dry-run verdict with the package's
/// accepted warnings (ported from `_bin/publishing/test_dry_run_check.py`),
/// the version limit's wait (`rate_limit_wait.py --self-test`) and the
/// dependents check's helpers (`dependents_check.py --self-test`).
///
/// Test IDs: BK-PUB-1..22.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/dependents.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/dry_run_check.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/pub_dev_api.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/rate_limit.dart';

// pub's own dry-run output, trimmed to the part the check reads.
const pin = '''Package validation found the following potential issue:
* Your dependency on "dart_style" should allow more than one version. For example:

  dependencies:
    dart_style: ^3.1.13

  Constraints that are too tight will make it difficult for people to use your package
  along with other packages that also depend on "dart_style".
The server may enforce additional checks.

Package has 1 warning.
''';

const pinAndOther = '''Package validation found the following potential issues:
* Your dependency on "dart_style" should allow more than one version. For example:

  dependencies:
    dart_style: ^3.1.13
* Your CHANGELOG.md doesn't mention version 0.38.0.
The server may enforce additional checks.

Package has 2 warnings.
''';

const cleanWithHints = '''Package validation found the following 2 hints:
* Non-dev dependencies are overridden in pubspec_overrides.yaml.
* Non-dev dependencies are overridden in pubspec_overrides.yaml.
The server may enforce additional checks.

Package has 0 warnings and 2 hints.
''';

const error = '''Package validation found the following error:
* Your pubspec.yaml includes a "publish_to" field.
Sorry, your package is missing a requirement and can't be published yet.

Package has 1 error.
''';

const acceptPin = [
  AcceptedWarning(
    'Your dependency on "dart_style" should allow more than one version',
    'exact pin on purpose',
  ),
];

void main() {
  group('dry run', () {
    test('BK-PUB-1: the accepted warning alone is clean [2026-12-27]', () {
      final (clean, lines) = checkDryRun(pin, acceptPin);
      expect(clean, isTrue, reason: '$lines');
      expect(lines.first, startsWith('accepted: '));
    });

    test('BK-PUB-2: the same warning without an acceptance stops it '
        '[2026-12-27]', () {
      final (clean, lines) = checkDryRun(pin, const []);
      expect(clean, isFalse);
      expect(lines.first, contains('warning: Your dependency on "dart_style"'));
    });

    test('BK-PUB-3: any other warning still stops it [2026-12-27]', () {
      final (clean, lines) = checkDryRun(pinAndOther, acceptPin);
      expect(clean, isFalse);
      expect(
        lines,
        contains("warning: Your CHANGELOG.md doesn't mention version 0.38.0."),
      );
    });

    test('BK-PUB-4: hints never stop it [2026-12-27]', () {
      final (clean, lines) = checkDryRun(cleanWithHints, const []);
      expect(clean, isTrue, reason: '$lines');
      expect(lines, isEmpty);
    });

    test('BK-PUB-5: an error stops it whatever is accepted [2026-12-27]', () {
      final (clean, lines) = checkDryRun(error, const [
        AcceptedWarning('publish_to', 'x'),
      ]);
      expect(clean, isFalse);
      expect(
        lines,
        contains('error: Your pubspec.yaml includes a "publish_to" field.'),
      );
    });

    test('BK-PUB-6: a missing summary is not clean [2026-12-27]', () {
      final (clean, lines) = checkDryRun(
        'Resolving dependencies...\n',
        const [],
      );
      expect(clean, isFalse);
      expect(lines.first, contains('no summary line'));
    });

    test('BK-PUB-7: a count that disagrees with the items is not clean '
        '[2026-12-27]', () {
      final (clean, lines) = checkDryRun(
        pin.replaceAll('1 warning', '2 warnings'),
        acceptPin,
      );
      expect(clean, isFalse);
      expect(lines.first, contains('pub reports 2 warning(s), 1 read'));
    });

    test('BK-PUB-8: a stale acceptance is reported and does not stop it '
        '[2026-12-27]', () {
      final (clean, lines) = checkDryRun(cleanWithHints, acceptPin);
      expect(clean, isTrue);
      expect(lines.first, startsWith('stale acceptance'));
    });
  });

  group('accepted warnings in buildkit.yaml', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('bk_pub_acc_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String text) =>
        File(p.join(tmp.path, 'buildkit.yaml')).writeAsStringSync(text);

    test('BK-PUB-9: an entry without a reason is refused [2026-12-27]', () {
      write('publish:\n  accepted-warnings:\n    - contains: something\n');
      expect(
        () => acceptedWarningsOf(tmp.path),
        throwsA(isA<AcceptedWarningsException>()),
      );
    });

    test('BK-PUB-10: the entries are read from the package\'s buildkit.yaml; '
        'none without the file or the section [2026-12-27]', () {
      expect(acceptedWarningsOf(tmp.path), isEmpty);
      write('project_id: X\n');
      expect(acceptedWarningsOf(tmp.path), isEmpty);
      write('''
publish:
  accepted-warnings:
    - contains: 'Your dependency on "dart_style" should allow more than one version'
      reason: pinned to the SDK's formatter
''');
      final accepted = acceptedWarningsOf(tmp.path);
      expect(accepted.single.reason, "pinned to the SDK's formatter");
      expect(checkDryRun(pin, accepted).$1, isTrue);
    });
  });

  group('the version limit', () {
    final now = DateTime.utc(2026, 11, 14, 3);
    final times = [
      for (var i = 0; i < 12; i++) now.subtract(Duration(hours: 22 - i)),
    ];

    test('BK-PUB-11: twelve in the last day, the oldest 22 h ago: two hours '
        'and a minute [2026-12-27]', () {
      expect(
        versionLimitWait(times, now),
        const Duration(hours: 2, minutes: 1),
      );
    });

    test('BK-PUB-12: eleven are not the version limit; after a refused '
        'upload the retry is five minutes [2026-12-27]', () {
      expect(versionLimitWait(times.skip(1), now), Duration.zero);
      expect(rateLimitRetryWait(times.skip(1), now), rateLimitFallback);
      expect(
        rateLimitRetryWait(times, now),
        const Duration(hours: 2, minutes: 1),
      );
    });

    test('BK-PUB-13: older versions do not count [2026-12-27]', () {
      expect(
        versionLimitWait([
          ...times,
          now.subtract(const Duration(days: 3)),
        ], now),
        const Duration(hours: 2, minutes: 1),
      );
    });
  });

  group('the dependents check\'s helpers', () {
    test('BK-PUB-14: the newest per line, retracted versions and '
        'pre-releases out [2026-12-27]', () {
      final versions = [
        for (final v in ['1.3.0', '1.4.0', '1.5.0', '1.5.1', '1.5.2'])
          PublishedVersion(version: v),
        const PublishedVersion(version: '1.6.0-dev.1'),
        const PublishedVersion(version: '1.7.0', retracted: true),
        const PublishedVersion(version: '0.2.9'),
      ];
      expect(newestPerLine(versions), ['1.5.2', '1.4.0', '1.3.0', '0.2.9']);
    });

    test('BK-PUB-15: 0.x lines by their minor [2026-12-27]', () {
      expect(
        [
          for (final v in ['0.2.77', '0.62.4', '2.0.0+3']) releaseLine(v),
        ],
        [(0, 2), (0, 62), (2, 0)],
      );
    });

    test('BK-PUB-16: a pub-cache error is normalised; the same error at '
        'another column compares equal; other lines are ignored '
        '[2026-12-27]', () {
      const line =
          '/Users/x/.pub-cache/hosted/pub.dev/tom_core_server-1.7.0/lib/src/'
          'tomserver/authentication/jwt_signing.dart:137:31: Error: Member '
          "not found: 'hmacKey'.";
      expect(
        normaliseCompileError(line),
        'tom_core_server-1.7.0/lib/src/tomserver/authentication/'
        "jwt_signing.dart: Member not found: 'hmacKey'.",
      );
      expect(
        normaliseCompileError(line.replaceFirst(':137:31:', ':140:2:')),
        normaliseCompileError(line),
      );
      expect(normaliseCompileError('Compiling bin/main.dart ...'), isNull);
    });

    test('BK-PUB-17: a file missing in the staged copy and in the published '
        'version compares equal, as <pkg>/lib/... [2026-12-27]', () {
      const dcli =
          '/Users/x/.pub-cache/hosted/pub.dev/tom_d4rt_dcli-1.3.0/lib/src/'
          'bridges/b.dart:19:8: Error: Error when reading ';
      expect(
        normaliseCompileError(
          "$dcli'../../../publish_stage/tom_vscode_scripting_api/lib/src/"
          "ai_prompt_api.dart': No such file or directory",
        ),
        normaliseCompileError(
          "$dcli'../../.pub-cache/hosted/pub.dev/tom_vscode_scripting_api-"
          "9.1.0/lib/src/ai_prompt_api.dart': No such file or directory",
        ),
      );
      expect(
        normaliseCompileError(
          "$dcli'/x/publish_stage/tom_vscode_scripting_api/lib/src/a.dart': "
          'No such file or directory',
        ),
        'tom_d4rt_dcli-1.3.0/lib/src/bridges/b.dart: Error when reading '
        "'tom_vscode_scripting_api/lib/src/a.dart': No such file or "
        'directory',
      );
    });

    test('BK-PUB-18: a Dart probe leaves out parts, web-only and Flutter '
        'libraries; a Flutter probe keeps dart:ui [2026-12-27]', () {
      final d = Directory.systemTemp.createTempSync('bk_pub_libs_');
      addTearDown(() => d.deleteSync(recursive: true));
      Directory(p.join(d.path, 'lib')).createSync();
      final files = {
        'a.dart': 'library;\n',
        'part.dart': "part of 'a.dart';\n",
        'web.dart': "import 'dart:html';\n",
        'ui.dart': "import 'dart:ui';\n",
        'b.txt': '',
      };
      files.forEach(
        (f, body) => File(p.join(d.path, 'lib', f)).writeAsStringSync(body),
      );
      expect(publicLibraries(d.path, flutter: false), ['a.dart']);
      expect(publicLibraries(d.path, flutter: true), ['a.dart', 'ui.dart']);
    });

    test('BK-PUB-19: constraints allow versions as pub reads them '
        '[2026-12-27]', () {
      final cases = <(Object?, String, bool)>[
        ('^1.6.1', '1.6.3', true),
        ('^1.6.1', '2.0.0', false),
        ('^1.4.0', '1.6.3', true),
        ('^0.2.19', '0.2.77', true),
        ('^0.2.19', '0.3.0', false),
        ('^0.0.3', '0.0.4', false),
        ('>=3.0.0', '3.5.0', true),
        ('>=1.0.0 <2.0.0', '2.0.0', false),
        ('1.2.3', '1.2.3', true),
        ('any', '9.9.9', true),
        (null, '1.0.0', true),
        ('^1.6.1', '2.0.0-dev.1', false),
        ({'version': '^1.0.0', 'hosted': 'x'}, '1.5.0', true),
      ];
      for (final (c, v, want) in cases) {
        expect(constraintAllows(c, v), want, reason: 'allows($c, $v)');
      }
    });

    test('BK-PUB-20: a pre-release sorts before its release [2026-12-27]', () {
      expect(compareVersions('1.0.0-dev.1', '1.0.0'), -1);
      expect(compareVersions('1.0.10', '1.0.9'), 1);
      expect(compareVersions('2.0.0+3', '2.0.0'), 0);
    });

    test('BK-PUB-21: admission: a resolved package whose constraint refuses '
        'the candidate is named; a graph without it is unused [2026-12-27]', () {
      final probe = Directory.systemTemp.createTempSync('bk_pub_probe_');
      addTearDown(() => probe.deleteSync(recursive: true));
      void pkg(String name, String deps) =>
          File(p.join(probe.path, 'pkgs', name, 'pubspec.yaml'))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('name: $name\ndependencies:\n$deps');
      pkg('consumer', '  cand: ^1.2.0\n');
      pkg('other', '  path: ^1.9.0\n');
      pkg('cand', '');
      void config(
        List<String> names,
      ) => File(p.join(probe.path, '.dart_tool', 'package_config.json'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '{"configVersion": 2, "packages": [${[for (final n in names) '{"name": "$n", "rootUri": "../pkgs/$n/"}'].join(', ')}]}',
        );
      File(p.join(probe.path, 'pubspec.lock'))
          .writeAsStringSync('packages:\n  consumer:\n    version: "1.4.0"\n');
      config(['consumer', 'other', 'cand']);
      expect(admittedBy(probe.path, 'cand', '1.3.0'), isNull);
      expect(
        admittedBy(probe.path, 'cand', '2.0.0'),
        'consumer 1.4.0 takes cand ^1.2.0',
      );
      config(['other', 'cand']);
      expect(admittedBy(probe.path, 'cand', '1.3.0'), 'unused');
    });

    test('BK-PUB-22: compile errors are read once each, sorted '
        '[2026-12-27]', () {
      const out =
          'x\n/a/hosted/pub.dev/p-1.0.0/lib/b.dart:1:2: Error: B.\n'
          '/a/hosted/pub.dev/p-1.0.0/lib/a.dart:3:4: Error: A.\n'
          '/a/hosted/pub.dev/p-1.0.0/lib/b.dart:9:9: Error: B.\n';
      expect(compileErrors(out), [
        'p-1.0.0/lib/a.dart: A.',
        'p-1.0.0/lib/b.dart: B.',
      ]);
    });
  });
}
