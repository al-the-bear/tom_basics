/// `versions.stamp` (project): every version stamp a package carries
/// (`lib/**/version.versioner.dart`, written by `buildkit :versioner`, which
/// tools print as their `--version`) states the version of the package's
/// `pubspec.yaml`. A banner that cannot tell two releases apart is believed
/// all the same: a stale `d4rtgen --version` once made a batch of regenerated
/// bridges impossible to attribute. Ported from the agent container's
/// `_bin/check_version_stamps.py`.
library;

import '../rule.dart';

final _stampVersion = RegExp(r"static const String version = '([^']*)'");
final _pubspecVersion = RegExp(r'^version:\s*(\S+)', multiLine: true);

/// `versions.stamp`.
class VersionStampRule extends CheckRule {
  const VersionStampRule();

  @override
  String get id => 'versions.stamp';

  @override
  int get version => 1;

  @override
  String get title => 'A package\'s version stamp states its pubspec version';

  @override
  String get rationale =>
      'buildkit :versioner writes the stamp tools print as --version; a stamp '
      'behind the pubspec attributes a release to the wrong version '
      '(_bin/check_version_stamps.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target =>
      const RuleTarget(fileGlobs: ['lib/**/version.versioner.dart']);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'buildkit.yaml', 'lib/**/version.versioner.dart'],
  );

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final stamps = s.glob('lib/**/version.versioner.dart');
    if (stamps.isEmpty) return const [];
    final declared = _pubspecVersion
        .firstMatch(s.text('${prefix}pubspec.yaml') ?? '')
        ?.group(1);
    final configured = RegExp(
      r'^versioner:',
      multiLine: true,
    ).hasMatch(s.text('${prefix}buildkit.yaml') ?? '');
    final out = <RuleFinding>[];
    for (final stamp in stamps) {
      final stamped = _stampVersion.firstMatch(s.text(stamp) ?? '')?.group(1);
      if (stamped == null || declared == null) {
        out.add(
          RuleFinding(
            'versions.stamp.unreadable',
            stamped == null
                ? 'the stamp states no `static const String version`'
                : 'the pubspec states no version',
            file: stamp,
          ),
        );
        continue;
      }
      if (stamped == declared) continue;
      out.add(
        RuleFinding(
          'versions.stamp.stale',
          'the stamp says $stamped, the pubspec $declared'
              '${configured ? '' : ' (the package has no `versioner:` '
                        'section, so :versioner never refreshes it: give it '
                        'one, or delete the stamp)'}',
          file: stamp,
          evidence: stamped,
          repeat: configured ? 'buildkit -p . :versioner' : null,
        ),
      );
    }
    return out;
  }
}
