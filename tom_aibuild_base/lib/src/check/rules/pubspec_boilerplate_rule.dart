/// `pubspec.boilerplate`: a pubspec still carrying what `flutter create` or
/// `dart create` wrote.
///
/// - `no-description`: the pubspec has no `description` (or an empty one):
///   the package does not say what it is.
/// - `placeholder-description`: the description is a generator placeholder
///   (`A new Flutter project.`, `A sample command-line application.`, ...).
///   A pubspec's description is the one place a tool reads the package's
///   own summary.
/// - `commentary`: a line opens one of the generator's tutorial blocks
///   (versioning, `pub upgrade`, `flutter_lints`, how one would declare
///   assets and fonts). None of it documents the package it sits in.
///
/// Both lists are exact matches against verbatim generator output, so a
/// hand-written description or comment is never a false positive. The
/// description is read in its plain, quoted and block-scalar forms, folded
/// to one line.
///
/// The port of tom_core's `check_pubspec_boilerplate.py`.
library;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The `description:` values the generators write.
const generatorDescriptions = [
  'A new Flutter project.',
  'A new Flutter plugin project.',
  'A new Flutter package project.',
  'A new Dart project.',
  'A sample command-line application.',
  'A starting point for Dart libraries or applications.',
];

/// The first lines of the generators' tutorial comment blocks; the
/// `flutter create -t package` variants say "package" where the app
/// template says "application".
const generatorCommentary = [
  '# The following defines the version and build number for your '
      'application.',
  '# To automatically upgrade your package dependencies to the latest '
      'versions',
  '# The "flutter_lints" package below contains a set of recommended lints '
      'to',
  '# To add assets to your application, add an assets section, like this:',
  '# To add custom fonts to your application, add a fonts section here,',
  '# The following line prevents the package from being accidentally '
      'published to',
  '# The following adds the Cupertino Icons font to your application.',
  '# For information on the generic Dart part of this file, see the',
  '# The following line ensures that the Material Icons font is',
  '# An image asset can refer to one or more resolution-specific '
      '"variants", see',
  '# To add assets to your package, add an assets section, like this:',
  '# To add custom fonts to your package, add a fonts section here,',
  '# For details regarding assets in packages, see',
  '# The following section is specific to Flutter packages.',
];

final _description = RegExp(r'^description:(.*)$', multiLine: true);

const _blockIndicators = {'>', '>-', '>+', '|', '|-', '|+', ''};

/// The `description` of a pubspec [text], folded to one line, with its
/// 1-based line; null when the pubspec has no `description` key. The plain,
/// quoted and block-scalar (`>-`, `|`, ...) forms are read; a value on the
/// following lines runs to the next top-level key.
({String value, int line})? pubspecDescription(String text) {
  final m = _description.firstMatch(text);
  if (m == null) return null;
  final lines = text.split('\n');
  final start = '\n'.allMatches(text.substring(0, m.start)).length;
  var head = m.group(1)!.trim();
  if (_blockIndicators.contains(head)) {
    final collected = <String>[];
    for (final line in lines.skip(start + 1)) {
      if (line.trim().isNotEmpty && !_isSpace(line[0])) break;
      collected.add(line.trim());
    }
    head = collected.where((x) => x.isNotEmpty).join(' ');
  }
  final unquoted = _stripQuotes(head.trim());
  return (
    value: unquoted.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).join(' '),
    line: start + 1,
  );
}

bool _isSpace(String c) => c.trim().isEmpty;

/// [s] without any `"` and `'` at either end.
String _stripQuotes(String s) {
  var a = 0;
  var b = s.length;
  while (a < b && (s[a] == '"' || s[a] == "'")) {
    a++;
  }
  while (b > a && (s[b - 1] == '"' || s[b - 1] == "'")) {
    b--;
  }
  return s.substring(a, b);
}

/// `pubspec.boilerplate`.
class PubspecBoilerplateRule extends CheckRule {
  const PubspecBoilerplateRule();

  @override
  String get id => 'pubspec.boilerplate';

  @override
  int get version => 1;

  @override
  String get title =>
      'The pubspec carries no `flutter create` / `dart create` boilerplate';

  @override
  String get rationale =>
      'the generators write a placeholder description and some sixty lines '
      'of tutorial comments into every new package; none of it says what '
      'the package is (tom_core\'s check_pubspec_boilerplate.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(globs: ['pubspec.yaml']);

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
      'requireDescription',
      defaultValue: true,
      levels: _levels,
      description: 'Whether a pubspec without a description is a finding.',
    ),
    RuleParameter(
      'placeholders',
      defaultValue: generatorDescriptions,
      levels: _levels,
      description:
          'Descriptions that are generator placeholders (exact, after '
          'folding to one line).',
    ),
    RuleParameter(
      'commentary',
      defaultValue: generatorCommentary,
      levels: _levels,
      description:
          'Lines (exact prefixes of a trimmed line) that open a generator '
          'tutorial block.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final params = context.parameters;
    final file = context.scope.path.isEmpty
        ? 'pubspec.yaml'
        : '${context.scope.path}/pubspec.yaml';
    final text = context.snapshot.text(file);
    if (text == null) return const [];
    final placeholders = stringList(
      params['placeholders'],
      generatorDescriptions,
    ).toSet();
    final commentary = stringList(params['commentary'], generatorCommentary);
    final out = <RuleFinding>[];

    final description = pubspecDescription(text);
    if (description == null || description.value.isEmpty) {
      if (params['requireDescription'] != false) {
        out.add(
          RuleFinding(
            '$id.no-description',
            'no description: the package does not say what it is',
            file: file,
            line: description?.line ?? 1,
          ),
        );
      }
    } else if (placeholders.contains(description.value)) {
      out.add(
        RuleFinding(
          '$id.placeholder-description',
          'the description is the generator placeholder '
              '"${description.value}": name what this package is',
          file: file,
          line: description.line,
          evidence: description.value,
        ),
      );
    }

    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final stripped = lines[i].trim();
      for (final sentinel in commentary) {
        if (stripped.startsWith(sentinel)) {
          out.add(
            RuleFinding(
              '$id.commentary',
              'generator commentary: '
                  '${sentinel.length > 52 ? '${sentinel.substring(0, 52)}...' : sentinel}',
              file: file,
              line: i + 1,
              evidence: sentinel,
            ),
          );
        }
      }
    }
    return out;
  }
}
