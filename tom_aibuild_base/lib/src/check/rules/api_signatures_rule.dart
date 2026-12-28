/// `docs.api-signatures` (R-API): every signature a package's API
/// summaries (`doc/api/*.md`) quote in a ```dart fence agrees with the
/// analyzer's element model of the package ([checkApiSignatures]): the
/// member exists, its `const` / `factory` / `static`, its return type, each
/// parameter's kind, type and default; a bare class header its modifiers; a
/// top-level function, getter or typedef its export. A fence that is a
/// usage sample (a body, a statement) is not compared; one that parses as
/// neither declarations nor statements is a fault.
///
/// It resolves the package (`dart pub get` first), with the Dart SDK of
/// `DART_SDK`, `FLUTTER_ROOT` or the `dart` on the PATH.
library;

import 'package:path/path.dart' as p;

import '../apidocs/api_signatures.dart';
import '../apidocs/api_summary_check.dart' show apiSummaryFilesOf;
import '../rule.dart';
import 'dart_type_index.dart' show sdkLibraryRoot;
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures, dartPackageResolved;

/// `docs.api-signatures`.
class ApiSignaturesRule extends CheckRule {
  const ApiSignaturesRule();

  @override
  String get id => 'docs.api-signatures';

  @override
  int get version => 1;

  @override
  String get title => 'The signatures an API summary quotes are the code\'s';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a reader consults the summaries '
      'instead of the source, so a quoted signature that no longer holds '
      'misleads directly (tom_core\'s check_api_signatures.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      'pubspec.yaml',
      'pubspec.lock',
      '.dart_tool/package_config.json',
      'lib/**.dart',
      'doc/api/**',
    ],
    tools: ['dart'],
  );

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!documentRuleApplies(context, configured: false)) return const [];
    final scope = context.scope;
    final dir = context.snapshot.absolute(scope.path);
    if (apiSummaryFilesOf(dir).isEmpty) return const [];
    if (!dartPackageResolved(dir)) {
      return [
        RuleFinding(
          'docs.api-signatures.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): its signatures cannot be '
              'resolved',
          file: '${scope.path}/pubspec.yaml',
          repeat: 'cd ${scope.path} && dart pub get',
        ),
      ];
    }
    final sdkLib = sdkLibraryRoot();
    if (sdkLib == null) {
      return const [
        RuleFinding(
          'docs.api-signatures.no-sdk',
          'no Dart SDK found (DART_SDK, FLUTTER_ROOT or dart on the PATH): '
              'the signatures cannot be resolved',
        ),
      ];
    }
    final name = _nameOf(context) ?? p.basename(dir);
    final tally = await checkApiSignatures(
      dir,
      p.join(dir, 'doc', 'api'),
      name,
      sdkPath: p.dirname(sdkLib),
    );
    if (tally == null) {
      return [
        RuleFinding(
          'docs.api-signatures.not-resolved',
          'lib/$name.dart does not resolve: its signatures cannot be '
              'compared',
          file: '${scope.path}/lib/$name.dart',
        ),
      ];
    }
    return [
      for (final fault in tally.faults)
        if (RegExp(r'^(\S+?):(\d+)  (.*)$').firstMatch(fault) case final m?)
          RuleFinding(
            'docs.api-signatures.mismatch',
            m[3]!,
            file: '${scope.path}/${m[1]}',
            line: int.parse(m[2]!),
            evidence: m[3]!.split(':').first,
          ),
    ];
  }

  String? _nameOf(RuleContext context) =>
      RegExp(r'''^name:\s*['"]?([A-Za-z0-9_]+)''', multiLine: true)
          .firstMatch(
            context.snapshot.text('${context.scope.path}/pubspec.yaml') ?? '',
          )
          ?.group(1);
}
