// No test and no tool of this package runs `dart run <file>`
// (lib/src/v2/dart_script_command.dart, test/helpers/dart_script.dart):
// `dart run` reads an `@` in the path as `package@version`, so the call fails
// in a worktree whose folder holds `@` (`tom_basics@api_migration`, a release
// worktree `<clone>@release-1.2.0`).
//
// - BK-DSC-1 dartScriptCommand runs a Dart file as `dart <file>` and keeps
//   `dart run` for a package executable;
// - BK-DSC-2 the tests start buildkit through dartScriptArgs;
// - BK-DSC-3 no source file passes a script path to `dart run`.
// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/src/v2/dart_script_command.dart';

import 'helpers/dart_script.dart';

/// A `dart run` call given a script: `'run',` followed by a `.dart` string,
/// a path built with `p.join(... '.dart')`, or a variable that names a
/// script (`_buildkit`, `buildkitScript`, `binPath`, `...Script`).
final _dartRunOfScript = RegExp(
  r"""'run',\s*(?:'[^']*\.dart'|p\.join\([^)]*\.dart'\)|_?buildkit\w*\b|binPath\b|\w*[Ss]cript\b)""",
);

void main() {
  test('BK-DSC-1 a Dart file runs as dart <file>, a package executable with '
      'dart run [2026-12-30]', () {
    expect(
      dartScriptCommand('/w/basics@api_migration/bin/buildkit.dart', [
        ':versioner',
      ]),
      ['dart', '/w/basics@api_migration/bin/buildkit.dart', ':versioner'],
    );
    expect(dartScriptCommand('tool:serve', ['-p']), [
      'dart',
      'run',
      'tool:serve',
      '-p',
    ]);
    expect(dartScriptCommand(null), ['dart', 'run']);
  });

  test('BK-DSC-2 the tests start buildkit by its path [2026-12-30]', () {
    expect(p.basename(buildkitScript), 'buildkit.dart');
    expect(p.isAbsolute(buildkitScript), isTrue);
    expect(dartScriptArgs(buildkitScript, ['-R', 'x']), [
      buildkitScript,
      '-R',
      'x',
    ]);
  });

  test('BK-DSC-3 no test or tool passes a script to dart run [2026-12-30]', () {
    final offenders = <String>[];
    for (final dir in ['lib', 'bin', 'test']) {
      for (final file in Directory(dir).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        // This file holds the forms it looks for, as BK-DSC-4's samples.
        if (p.basename(file.path) == 'script_paths_test.dart') continue;
        final text = file.readAsStringSync();
        for (final m in _dartRunOfScript.allMatches(text)) {
          final line = '\n'.allMatches(text.substring(0, m.start)).length + 1;
          offenders.add(
            '${file.path}:$line: ${m[0]!.replaceAll(RegExp(r'\s+'), ' ')}',
          );
        }
      }
    }
    offenders.sort();
    expect(
      offenders,
      isEmpty,
      reason:
          '${offenders.length} call(s) run a Dart file with `dart run`; use '
          'dartScriptArgs (tests) or dartScriptCommand (tools):\n'
          '${offenders.join('\n')}',
    );
  });

  test('BK-DSC-4 the guard catches the forms it is meant to [2026-12-30]', () {
    for (final bad in [
      "['run', _buildkit, '-R']",
      "['run', buildkitScript]",
      "'run',\n      binPath,",
      "['run', 'bin/app.dart']",
      "['run', p.join(root, 'bin', 'buildkit.dart')]",
    ]) {
      expect(_dartRunOfScript.hasMatch(bad), isTrue, reason: bad);
    }
    for (final fine in [
      "['run', 'build_runner', command]",
      "'flutter', 'run', '-d'",
      "['docker', 'run', '--rm']",
    ]) {
      expect(_dartRunOfScript.hasMatch(fine), isFalse, reason: fine);
    }
  });
}
