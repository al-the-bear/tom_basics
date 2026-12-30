/// `dart.compiles`: every library under a Dart package's chosen folders
/// compiles — no **error** from `dart analyze` over them.
///
/// **Why a rule of its own beside `dart.analyze`.** A suite whose imports
/// stop compiling fails to *load*, not to pass: none of its assertions run,
/// nothing turns red, and the passing count just shrinks. A package whose
/// suites share demo or widget code under `lib/` can lose several suites to
/// one broken file and read as a smaller suite. This rule is the observer
/// that survives the package not compiling: it runs `dart analyze` in a
/// separate process over [DartCompilesRule.paths] (default `lib` and `test`)
/// and fails on an error only. Warnings and lints cannot stop a file
/// loading; a guard failing on them would fail for reasons unrelated to the
/// property it protects.
///
/// **It checks its own reading.** `dart analyze` states the same fact twice:
/// as diagnostics (`--format=machine`, on stdout) and as an exit code chosen
/// by the highest severity, `3` meaning errors. The two are held against
/// each other (`misread`): the first version of the guard read the
/// diagnostics off stderr, where the analyzer writes nothing, and so passed
/// against a package with a deliberate compile error in it. A path holding
/// no Dart file is reported (`empty-path`): the analyzer exits 0 on it in
/// silence, indistinguishable from a clean package.
///
/// Opt-in (`enabled`): `dart.analyze` already reports every error of a
/// package, so this rule is switched on where a package's suites import
/// shared code and its own guard is wanted (as tom_core's Flutter suites).
///
/// The port of tom_core's `tool/package_compile_guard.dart`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'dart_analyze_rule.dart' show parseMachineLine;
import 'rule_process.dart';

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The `dart` the rule runs for a package of [natures]: [setting] when
/// given; for a Flutter package the Flutter SDK's own `dart` under
/// `FLUTTER_ROOT` (from [environment]) when it exists; else `dart` on PATH.
String compilesDartExecutable(
  List<String> natures, {
  String? setting,
  Map<String, String>? environment,
}) {
  if (setting != null && setting.isNotEmpty) return setting;
  if (natures.contains('flutter')) {
    final root = (environment ?? Platform.environment)['FLUTTER_ROOT'] ?? '';
    if (root.isNotEmpty) {
      final dart = File(
        p.join(
          root,
          'bin',
          'cache',
          'dart-sdk',
          'bin',
          Platform.isWindows ? 'dart.exe' : 'dart',
        ),
      );
      if (dart.existsSync()) return dart.path;
    }
  }
  return 'dart';
}

/// `dart.compiles`.
class DartCompilesRule extends CheckRule {
  const DartCompilesRule();

  /// The folders analysed unless `paths` says otherwise.
  static const paths = ['lib', 'test'];

  @override
  String get id => 'dart.compiles';

  @override
  int get version => 1;

  @override
  String get title => 'Every library of the package compiles';

  @override
  String get rationale =>
      'A suite whose imports stop compiling fails to load, not to pass: its '
      'assertions never run and the passing count just shrinks. Only a '
      'separate process observes it (tom_core\'s '
      'tool/package_compile_guard.dart)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The libraries resolve against the package's dependencies (path
  /// dependencies in other packages among them), which no glob of the
  /// package covers: the verdict is never cached, as the in-suite guard ran
  /// on every test run.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      '**.dart',
      'pubspec.yaml',
      'pubspec.lock',
      'analysis_options.yaml',
      '.dart_tool/package_config.json',
    ],
    tools: ['dart'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'enabled',
      defaultValue: false,
      levels: _levels,
      description:
          'Run the rule (opt-in: `dart.analyze` reports every error already; '
          'switch it on for a package whose suites import shared code).',
    ),
    RuleParameter(
      'paths',
      defaultValue: paths,
      levels: _levels,
      description:
          'The folders (or files) analysed, relative to the package: each '
          'must exist and hold a Dart file.',
    ),
    RuleParameter(
      'dart',
      defaultValue: null,
      levels: _levels,
      description:
          'The `dart` executable. Default: the Flutter SDK\'s own `dart` '
          '(under FLUTTER_ROOT) for a Flutter package, else `dart` on PATH.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final scope = context.scope.path;
    final s = context.snapshot;
    final dir = s.absolute(scope);
    if (!File(p.join(dir, 'pubspec.yaml')).existsSync()) return const [];
    final setting = context.parameters['paths'];
    final wanted = setting is List
        ? [for (final x in setting) '$x']
        : setting is String
        ? [setting]
        : paths;
    final configured = context.parameters['dart'];
    final dart = compilesDartExecutable(
      context.scope.natures,
      setting: configured is String ? configured : null,
    );
    final repeat = 'cd $scope && $dart analyze ${wanted.join(' ')}';
    String rel(String path) => scope.isEmpty ? path : '$scope/$path';

    if (!dartPackageResolved(dir)) {
      return [
        RuleFinding(
          'dart.compiles.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): it cannot be analysed',
          file: rel('pubspec.yaml'),
          repeat: 'cd $scope && dart pub get',
        ),
      ];
    }

    final findings = <RuleFinding>[];
    final present = <String>[];
    for (final path in wanted) {
      final abs = p.join(dir, path);
      final type = FileSystemEntity.typeSync(abs);
      if (type == FileSystemEntityType.notFound) {
        findings.add(
          RuleFinding(
            'dart.compiles.missing-path',
            '`$path` does not exist, so it was never checked for compile '
                'errors',
            file: rel('pubspec.yaml'),
            evidence: path,
            repeat: repeat,
          ),
        );
        continue;
      }
      present.add(path);
      if (!_holdsDart(abs, type)) {
        findings.add(
          RuleFinding(
            'dart.compiles.empty-path',
            '`$path` holds no Dart file, so analysing it proves nothing',
            file: rel(path),
            evidence: path,
            repeat: repeat,
          ),
        );
      }
    }
    if (present.isEmpty) return findings;

    final run = await runTool(dart, [
      'analyze',
      '--format=machine',
      ...present,
    ], workingDirectory: dir);
    if (run.missing) {
      return [
        ...findings,
        RuleFinding(
          'dart.compiles.no-tool',
          'no Dart SDK could be reached at `$dart`, so the package was never '
              'checked for compile errors: ${run.stderr}',
          file: rel('pubspec.yaml'),
          repeat: repeat,
        ),
      ];
    }
    // 0 when clean, 1-3 by the highest severity found; anything above is the
    // analyzer failing to run (64: a usage error), never "clean".
    if (run.exitCode > 3 || run.exitCode < 0) {
      return [
        ...findings,
        RuleFinding(
          'dart.compiles.failed',
          '`$dart analyze` exited ${run.exitCode}, so nothing was checked: '
              '${tail('${run.stdout}\n${run.stderr}')}',
          file: rel('pubspec.yaml'),
          repeat: repeat,
        ),
      ];
    }
    // Machine format goes to stdout, one diagnostic per line; stderr is not
    // read (the guard's historical fault read it, and found nothing).
    var parsed = 0;
    var errors = 0;
    for (final line in run.stdout.split('\n')) {
      final d = parseMachineLine(line);
      if (d == null) continue;
      parsed++;
      if (d.severity != 'ERROR') continue;
      errors++;
      findings.add(
        RuleFinding(
          'dart.compiles.error',
          '${d.code.toLowerCase()}: ${d.message}',
          file: rootRelative(s.tomRoot, dir, d.file),
          line: d.line,
          column: d.column,
          evidence: d.code.toLowerCase(),
          repeat: repeat,
        ),
      );
    }
    if ((errors > 0) != (run.exitCode == 3)) {
      findings.add(
        RuleFinding(
          'dart.compiles.misread',
          'the analyzer exited ${run.exitCode} but $parsed diagnostic(s) '
              'were parsed from its output, of which '
              '${errors > 0 ? 'some' : 'none'} were errors: the two disagree, '
              'so the output is not being read as intended',
          file: rel('pubspec.yaml'),
          repeat: repeat,
        ),
      );
    }
    return findings;
  }

  /// Whether [abs] (of [type]) is a Dart file or a folder holding one.
  static bool _holdsDart(String abs, FileSystemEntityType type) {
    if (type == FileSystemEntityType.file) return abs.endsWith('.dart');
    if (type != FileSystemEntityType.directory) return false;
    try {
      return Directory(abs)
          .listSync(recursive: true)
          .whereType<File>()
          .any((f) => f.path.endsWith('.dart'));
    } on FileSystemException {
      return false;
    }
  }
}
