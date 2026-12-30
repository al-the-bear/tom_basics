/// `docs.api-summary` (R-API): a package's API reference (`doc/api/`)
/// against the code it documents — the check of `buildkit :apisummary`
/// ([checkApiSummary]) as a rule, and with `modules` the conventions of a
/// reference organised by module ([checkApiReferenceModules]); its repair
/// writes what the module checks find missing ([fillApiReference]).
///
/// **Names** (every package with summaries): a public symbol no summary
/// names is `missing`; a name a summary presents as API (a `### Name`
/// heading, a member table's first cell, `` `Type.member` ``) that the
/// package does not declare is `stale`. `alsoFrom` names the packages whose
/// API this package re-exports and documents as its own (a package split in
/// two): their entry points and declarations count as this package's.
///
/// **Modules** (`modules: {layer, topLevel?}`): per module folder under
/// `lib/src/<layer>/` the package's libraries export, a summary
/// `api_summary_<module>.md` (`no-summary`, `orphan-summary`), linked from
/// `api_summary_index.md` (`no-index`, `index-link`), whose `Source:` list
/// names exactly the exported files as full paths (`source`), which names
/// every exported type and function (`unnamed`, and the index: `index`),
/// lists the free functions in `## Global Functions and Constants`
/// (`functions`), gives every enum a heading and the `## Enums` section
/// (`enums`), and names each member of every class it gives a section
/// (`members`). A name the module checks report is not reported again as
/// `missing`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../apidocs/api_reference_modules.dart';
import '../apidocs/api_reference_writer.dart';
import '../apidocs/api_summary_check.dart';
import '../rule.dart';
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// `docs.api-summary`.
class ApiSummaryRule extends CheckRule {
  const ApiSummaryRule();

  static const _defaults = <String, Object?>{
    'alsoFrom': <String>[],
    'modules': null,
  };

  @override
  String get id => 'docs.api-summary';

  @override
  int get version => 1;

  @override
  String get title => 'The API reference documents the code';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a package\'s doc/api/ names its '
      'public API and nothing else (buildkit :apisummary), and a reference '
      'organised by module keeps its summaries, Source lists, index and '
      'sections whole (tom_core\'s check_api_reference.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'lib/**.dart', 'doc/api/**'],
    pathParameters: ['alsoFrom'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'alsoFrom',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Folders of packages (relative to the package) whose API this '
          'package re-exports and documents as its own.',
    ),
    RuleParameter(
      'modules',
      defaultValue: null,
      levels: _levels,
      description:
          'The module layout the reference follows: `{layer: <folder under '
          'lib/src/, "" for lib/src itself>, topLevel?: <the module the files '
          'straight under it form>}`; the module checks and the repair are on '
          'with it.',
    ),
  ];

  @override
  bool get fixes => true;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final package = _package(context);
    if (package == null) return const [];
    final (dir, name, alsoFrom, layout) = package;
    final s = context.snapshot;
    String rel(String packageRelative) =>
        '${context.scope.path}/$packageRelative';
    final out = <RuleFinding>[];
    final reported = <String>{};
    if (layout != null) {
      final modules = checkApiReferenceModules(
        ApiReferencePackage(dir, name, layout, alsoFrom: alsoFrom),
      );
      for (final f in modules) {
        if (f.subject != null) {
          reported
            ..add(f.subject!)
            ..add(f.subject!.split('.').last);
        }
        out.add(
          RuleFinding(
            'docs.api-summary.${f.code}',
            f.message,
            file: f.file == null ? null : rel(f.file!),
            line: f.line,
            evidence: f.subject,
          ),
        );
      }
    }
    final report = checkApiSummary(
      dir,
      name,
      alsoFrom: alsoFrom.values.toList(),
    );
    String fromAbsolute(String file) {
      final abs = p.isAbsolute(file) ? file : p.join(dir, file);
      return p.split(p.relative(abs, from: s.tomRoot)).join('/');
    }

    for (final f in report.missing) {
      if (reported.contains(f.symbol)) continue;
      out.add(
        RuleFinding(
          'docs.api-summary.missing',
          '`${f.symbol}` (${f.kind}) is public API no summary names',
          file: fromAbsolute(f.file),
          line: f.line,
          evidence: f.symbol,
        ),
      );
    }
    for (final f in report.stale) {
      out.add(
        RuleFinding(
          'docs.api-summary.stale',
          '`${f.symbol}` is presented as API (${f.kind}), but the package '
              'does not declare it',
          file: fromAbsolute(f.file),
          line: f.line,
          evidence: f.symbol,
        ),
      );
    }
    return out;
  }

  @override
  Future<RuleFixResult> fix(RuleContext context) async {
    final package = _package(context);
    if (package == null) return const RuleFixResult();
    final (dir, name, alsoFrom, layout) = package;
    if (layout == null) {
      return RuleFixResult(
        notes: [
          '${context.scope.path}/doc/api: the names a summary owes are '
              'written by hand (the repair needs `modules`)',
        ],
      );
    }
    final written = fillApiReference(
      ApiReferencePackage(dir, name, layout, alsoFrom: alsoFrom),
    );
    return RuleFixResult(
      written: [
        for (final f in written)
          p.split(p.relative(f, from: context.snapshot.tomRoot)).join('/'),
      ],
    );
  }

  /// The package folder, its name, `alsoFrom` (name -> folder) and its
  /// module layout; null when the rule is not on for it: a Tom library (an
  /// application only with settings) with summaries, or with `modules`.
  (String, String, Map<String, String>, ApiModuleLayout?)? _package(
    RuleContext context,
  ) {
    final configured = parametersSet(context, _defaults);
    if (!documentRuleApplies(context, configured: configured)) return null;
    final dir = context.snapshot.absolute(context.scope.path);
    final layout = _layout(context.parameters['modules']);
    if (layout == null && apiSummaryFilesOf(dir).isEmpty) return null;
    final alsoFrom = <String, String>{};
    for (final rel in stringList(context.parameters['alsoFrom'], const [])) {
      final folder = p.normalize(p.join(dir, rel));
      final name = _nameOf(folder);
      if (name != null) alsoFrom[name] = folder;
    }
    return (dir, _nameOf(dir) ?? p.basename(dir), alsoFrom, layout);
  }

  static ApiModuleLayout? _layout(Object? value) {
    if (value is! Map) return null;
    return ApiModuleLayout(
      layer: '${value['layer'] ?? ''}',
      topLevelModule: value['topLevel'] == null ? null : '${value['topLevel']}',
    );
  }

  static String? _nameOf(String dir) {
    final pubspec = File(p.join(dir, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return null;
    return RegExp(
      r'''^name:\s*['"]?([A-Za-z0-9_]+)''',
      multiLine: true,
    ).firstMatch(pubspec.readAsStringSync())?.group(1);
  }
}
