/// `dart.format`: the Dart files a change touches are formatted
/// (DP-part-inventory-7 (c)): only the files changed against HEAD, never a
/// whole package — the workspace is largely unformatted, and formatting
/// everything would make diffs unreadable. A publishing step may reformat a
/// package; this rule never writes.
///
/// `dart.format-package`: every Dart file of a package that has been
/// formatted once is formatted (opt-in, per package): the package's whole
/// source directories, so a file nobody touched cannot drift back. Neither
/// rule writes.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;
import '../rule.dart';
import '../snapshot.dart' show listScopeFiles;
import 'rule_process.dart';

/// The generated Dart files the rule leaves alone by default: their
/// generator decides their layout (the generated kinds of the dirty-work
/// scan).
const defaultFormatExcludes = [
  '**.g.dart',
  '**.b.dart',
  '**.freezed.dart',
  '**.mocks.dart',
  '**.gr.dart',
  '**.reflection.dart',
  '**.versioner.dart',
];

/// Every changed Dart file of a package that `dart format` would change.
class DartFormatRule extends CheckRule {
  const DartFormatRule();

  @override
  String get id => 'dart.format';

  @override
  int get version => 1;

  @override
  String get title => 'The Dart files a change touches are formatted';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-7 (c): format only the files a '
      'change touches, everywhere; never reformat whole packages (a '
      'publishing step may)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target =>
      const RuleTarget(natures: dartNatures, fileGlobs: ['**.dart']);

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.dart'], tools: ['dart'], changedOnly: true);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: defaultFormatExcludes,
      description:
          'Globs (relative to the project) of changed Dart files not '
          'checked: generated code.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final snapshot = context.snapshot;
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ?? defaultFormatExcludes)
        Glob('$g', context: p.posix),
    ];
    final prefix = '${context.scope.path}/';
    final files = [
      for (final f in snapshot.changedMatching('**.dart'))
        if (!excludes.any((g) => g.matches(f.substring(prefix.length)))) f,
    ];
    return formatFindings(context, files, prefix: 'dart.format');
  }
}

/// The findings of `dart format --output=none --set-exit-if-changed` over
/// [files] (relative to the Tom root): each file it would change is
/// `<prefix>.unformatted`, a run that fails without naming a file
/// `<prefix>.failed`, a missing `dart` `<prefix>.no-tool`.
Future<List<RuleFinding>> formatFindings(
  RuleContext context,
  List<String> files, {
  required String prefix,
  String unformattedMessage = 'a changed Dart file is not formatted',
}) async {
  if (files.isEmpty) return const [];
  final snapshot = context.snapshot;
  final dir = snapshot.absolute(context.scope.path);
  final findings = <RuleFinding>[];
  // Chunks keep a long change within the command line's length.
  for (var i = 0; i < files.length; i += 200) {
    final chunk = files.sublist(
      i,
      i + 200 > files.length ? files.length : i + 200,
    );
    final run = await runTool('dart', [
      'format',
      '--output=none',
      '--set-exit-if-changed',
      for (final f in chunk) snapshot.absolute(f),
    ], workingDirectory: dir);
    if (run.missing) {
      return [RuleFinding('$prefix.no-tool', 'dart: ${run.stderr}')];
    }
    var changed = 0;
    for (final line in run.stdout.split('\n')) {
      if (!line.startsWith('Changed ')) continue;
      changed++;
      final rel = rootRelative(snapshot.tomRoot, dir, line.substring(8).trim());
      findings.add(
        RuleFinding(
          '$prefix.unformatted',
          unformattedMessage,
          file: rel,
          evidence: p.posix.basename(rel),
          repeat: 'dart format $rel',
        ),
      );
    }
    // 1: files changed (reported above); anything else with no file
    // named: the formatter failed (a file that does not parse).
    if (run.exitCode != 0 && changed == 0) {
      findings.add(
        RuleFinding(
          '$prefix.failed',
          'dart format failed (exit ${run.exitCode}): '
              '${tail('${run.stdout}\n${run.stderr}')}',
        ),
      );
    }
  }
  return findings;
}

/// The source directories `dart.format-package` checks by default.
const defaultFormatDirectories = ['lib', 'bin', 'tool', 'test', 'example'];

const _packageLevels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// Every Dart file of a package's source directories that `dart format`
/// would change: opt-in per package, for a package formatted once whose
/// diffs the formatter is meant to own from then on.
class DartFormatPackageRule extends CheckRule {
  const DartFormatPackageRule();

  @override
  String get id => 'dart.format-package';

  @override
  int get version => 2;

  @override
  String get title => 'Every Dart file of a formatted package is formatted';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-7 (c) leaves whole packages to '
      'the packages that take them on: a package switched on here was '
      'formatted once, and the formatter owns its diffs from then on, so a '
      'file nobody touched cannot drift back unseen';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  // Any project: the rule is opt-in, and a project that holds Dart scripts
  // without being a Dart package (a harness's `tool/`) is switched on as
  // well as a package is.
  @override
  RuleTarget get target => const RuleTarget(fileGlobs: ['**.dart']);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['**.dart'],
    tools: ['dart'],
    pathParameters: ['directories'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'enabled',
      defaultValue: false,
      levels: _packageLevels,
      description:
          'Run the rule (opt-in: switch a package on once it is formatted).',
    ),
    RuleParameter(
      'directories',
      defaultValue: defaultFormatDirectories,
      levels: _packageLevels,
      description:
          'The source directories checked, relative to the project; one the '
          'project lacks is skipped. A directory outside it (`../harness/tool`) '
          'holds scripts the package runs that no project owns.',
    ),
    RuleParameter(
      'exclude',
      defaultValue: defaultFormatExcludes,
      levels: _packageLevels,
      description:
          'Globs (relative to the project, or to a directory outside it) of '
          'Dart files not checked: generated code whose generator does not '
          'format it.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final snapshot = context.snapshot;
    final scope = context.scope.path;
    final dir = snapshot.absolute(scope);
    final prefix = scope.isEmpty ? '' : '$scope/';
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ?? defaultFormatExcludes)
        Glob('$g', context: p.posix),
    ];
    final directories = [
      for (final d
          in (context.parameters['directories'] as List?) ??
              defaultFormatDirectories)
        '$d',
    ];
    bool excluded(String rel) => excludes.any((g) => g.matches(rel));
    final files = [
      for (final f in snapshot.glob('**.dart'))
        if (directories.any((d) => f.startsWith('$prefix$d/')) &&
            !excluded(f.substring(prefix.length)))
          f,
      // A directory outside the project (`../harness/tool`): Dart scripts
      // the package runs as its programs, in a folder that is no project of
      // its own. Listed from disk, as the scope's own files are.
      for (final d in directories.where((d) => d.startsWith('../')))
        for (final f in listScopeFiles(
          snapshot.tomRoot,
          p.normalize(p.join(dir, d)),
        ))
          // Its excludes match the path below that directory.
          if (f.endsWith('.dart') &&
              !excluded(
                p.posix.relative(
                  f,
                  from: p.posix.normalize(p.posix.join(scope, d)),
                ),
              ))
            f,
    ];
    // The formatter takes a package's language version from its package
    // configuration: without one it would format to another style.
    if (files.isNotEmpty &&
        File(p.join(dir, 'pubspec.yaml')).existsSync() &&
        !dartPackageResolved(dir)) {
      return [
        RuleFinding(
          'dart.format-package.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): its language version is '
              'unknown',
          file: '${prefix}pubspec.yaml',
          repeat: 'cd $scope && dart pub get',
        ),
      ];
    }
    return formatFindings(
      context,
      files,
      prefix: 'dart.format-package',
      unformattedMessage: 'a Dart file of the package is not formatted',
    );
  }
}
