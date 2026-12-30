/// `docs.readme-status`: a README's `## Status` section states the version
/// its `pubspec.yaml` declares, and states no test count.
///
/// The two rules point opposite ways on purpose:
///
/// - The version is kept and enforced (`version`): it is the one number in
///   the block a reader acts on — it says which release the document
///   describes — and a file read checks it. It is read in either spelling,
///   a `- **Version:** 1.2.3` bullet or prose `Version **1.2.3**`, and
///   compared exactly (`1.1.1` is not `1.1.16`).
/// - A test count is forbidden (`test-count`): a number of two digits or
///   more qualified as `tests`, `test cases` or `suites` is a claim nothing
///   checks, and every added test is a README edit nobody makes. The block
///   describes the suite and states no size.
///
/// The section runs from its heading (`## Status`, not on the first line)
/// to the next `## ` heading or the end. A README without one is not
/// judged, unless `required` says every README carries one (`missing`).
///
/// The port of tom_core's `check_readme_status.py`.
library;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The version a Status block states, in either spelling.
final _claimedVersion = RegExp(
  r'\*\*Version:\*\*\s*([0-9]+(?:\.[0-9]+)+)'
  r'|Version\s+\*\*([0-9]+(?:\.[0-9]+)+)\*\*',
);

/// A test count: a number of two digits or more qualified as tests or
/// suites.
final _count = RegExp(r'\b[0-9][0-9,]+\s+(?:test cases|tests?|suites?)\b');

/// The version a pubspec declares (quotes taken off).
final _pubspecVersion = RegExp(
  r'''^version:\s*['"]?([^\s'"]+)''',
  multiLine: true,
);

/// The `## <heading>` section of [text]: its body's offset and text; null
/// when [text] has none. The heading must follow a newline (as on any line
/// but the first); the body runs to the next `## ` heading or the end.
({int offset, String body})? statusSection(String text, String heading) {
  final m = RegExp(
    '\\n## ${RegExp.escape(heading)}\\n([\\s\\S]*?)(?=\\n## |\$)',
  ).firstMatch(text);
  if (m == null) return null;
  return (offset: m.start + heading.length + 5, body: m.group(1)!);
}

/// One fault of a Status block: its kind (`version`, `test-count`), the
/// offset in the block, what it states, and the pubspec's version for a
/// `version` fault.
typedef StatusFault = ({
  String kind,
  int offset,
  String stated,
  String? declared,
});

/// The faults of a Status [block] against the pubspec's [declared] version
/// (null: no version is held); [counts] whether a test count is one.
List<StatusFault> statusFaults(
  String block,
  String? declared, {
  bool counts = true,
}) => [
  if (declared != null)
    for (final m in _claimedVersion.allMatches(block))
      if ((m.group(1) ?? m.group(2)!) != declared)
        (
          kind: 'version',
          offset: m.start,
          stated: m.group(1) ?? m.group(2)!,
          declared: declared,
        ),
  if (counts)
    for (final m in _count.allMatches(block))
      (
        kind: 'test-count',
        offset: m.start,
        stated: m.group(0)!.trim(),
        declared: null,
      ),
];

/// `docs.readme-status`.
class ReadmeStatusRule extends CheckRule {
  const ReadmeStatusRule();

  @override
  String get id => 'docs.readme-status';

  @override
  int get version => 1;

  @override
  String get title =>
      'A README\'s Status block states its pubspec\'s version and no test '
      'count';

  @override
  String get rationale =>
      'a stated version is what a reader acts on, and a file read checks '
      'it; a stated test count is a claim nothing checks and drifts with '
      'every added test (tom_core\'s check_readme_status.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(globs: ['pubspec.yaml', '**.md']);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'enabled',
      defaultValue: false,
      levels: _levels,
      description:
          'Run the rule (opt-in: it is on for the packages whose '
          'repositories hold it).',
    ),
    RuleParameter(
      'readme',
      defaultValue: 'README.md',
      levels: _levels,
      description: 'The README judged, relative to the package.',
    ),
    RuleParameter(
      'heading',
      defaultValue: 'Status',
      levels: _levels,
      description: 'The level-2 heading of the section judged.',
    ),
    RuleParameter(
      'testCount',
      defaultValue: true,
      levels: _levels,
      description: 'Whether a stated test count is a finding.',
    ),
    RuleParameter(
      'required',
      defaultValue: false,
      levels: _levels,
      description:
          'Whether the README must carry the section (a missing README or '
          'section is then a finding).',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final s = context.snapshot;
    final params = context.parameters;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final readme = '$prefix${params['readme'] ?? 'README.md'}';
    final heading = '${params['heading'] ?? 'Status'}';
    final required = params['required'] == true;
    final text = s.text(readme);
    final section = text == null ? null : statusSection(text, heading);
    if (text == null || section == null) {
      return [
        if (required)
          RuleFinding(
            '$id.missing',
            text == null
                ? 'the package has no $readme'
                : 'the README has no `## $heading` section',
            file: readme,
            evidence: heading,
          ),
      ];
    }
    final pubspec = s.text('${prefix}pubspec.yaml');
    final declared = pubspec == null
        ? null
        : _pubspecVersion.firstMatch(pubspec)?.group(1);
    int lineAt(int offset) =>
        '\n'.allMatches(text.substring(0, offset)).length + 1;
    return [
      for (final f in statusFaults(
        section.body,
        declared,
        counts: params['testCount'] != false,
      ))
        RuleFinding(
          '$id.${f.kind}',
          f.kind == 'version'
              ? 'says version ${f.stated}; pubspec.yaml says ${f.declared}'
              : 'states a test count (${f.stated}): describe the suite '
                    'instead; nothing checks a number here',
          file: readme,
          line: lineAt(section.offset + f.offset),
          evidence: f.stated,
        ),
    ];
  }
}
