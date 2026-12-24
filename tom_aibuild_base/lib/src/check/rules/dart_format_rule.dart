/// `dart.format`: the Dart files a change touches are formatted
/// (DP-part-inventory-7 (c)): only the files changed against HEAD, never a
/// whole package — the workspace is largely unformatted, and formatting
/// everything would make diffs unreadable. A publishing step may reformat a
/// package; this rule never writes.
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../rule.dart';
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
    final dir = snapshot.absolute(context.scope.path);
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
    if (files.isEmpty) return const [];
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
        return [RuleFinding('dart.format.no-tool', 'dart: ${run.stderr}')];
      }
      var changed = 0;
      for (final line in run.stdout.split('\n')) {
        if (!line.startsWith('Changed ')) continue;
        changed++;
        final rel = rootRelative(
          snapshot.tomRoot,
          dir,
          line.substring(8).trim(),
        );
        findings.add(
          RuleFinding(
            'dart.format.unformatted',
            'a changed Dart file is not formatted',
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
            'dart.format.failed',
            'dart format failed (exit ${run.exitCode}): '
                '${tail('${run.stdout}\n${run.stderr}')}',
          ),
        );
      }
    }
    return findings;
  }
}
