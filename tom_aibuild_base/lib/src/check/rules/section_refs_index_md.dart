/// The `index-md` convention of `docs.section-refs`: a documentation set
/// whose `index.md` owns its citation convention (a bare `§N` is this
/// document, five ways a document name governs a citation, the
/// `<!-- section-cite: exhibit … -->` exemption; `../citations/
/// section_citations.dart` is the decision procedure).
///
/// The set is configured in the rule's setting `indexMd`, paths relative to
/// the workspace folder holding the repository: `index`, `corpusDocuments`,
/// `readmes`, `docFolders`, `sources`, `shortNames`, and the closure
/// (`closure`, `coveredFolders`): a file of the closure's packages that cites
/// the set and that none of the lists reaches is reported, so a package
/// documented today is gated today (`../citations/citation_coverage.dart`).
///
/// Findings: a citation resolving to no heading
/// (`docs.section-refs.no-such-section`), an exhibit marker id excusing no
/// citation on its line (`.stale-exhibit`), a citing file no list reaches
/// (`.uncovered`), a setting that cannot be read (`.bad-setting`).
///
/// The convention came from tom_specs_clitool's `:gate-section-citations`
/// and its scan-set closure (tom_specs checksplit8).
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../citations/citation_coverage.dart';
import '../citations/section_citations.dart';
import '../rule.dart';
import 'citation_rules.dart' show citationWorkspaceRoot, tomRootRelative;

List<String> _strings(Object? value) => [
  if (value is List)
    for (final v in value)
      if (v is String && v.isNotEmpty) v,
];

/// The findings of the `index-md` convention for [settings] (the rule's
/// `indexMd`).
List<RuleFinding> checkIndexMdConvention(
  RuleContext context,
  Object? settings,
) {
  const code = 'docs.section-refs';
  RuleFinding bad(String message) => RuleFinding('$code.bad-setting', message);
  if (settings is! Map || settings['index'] is! String) {
    return [
      bad('the `index-md` convention needs `indexMd: {index: <folder>}`'),
    ];
  }
  final root = citationWorkspaceRoot(context);
  String abs(String rel) => p.normalize(p.join(root, rel));
  final index = settings['index'] as String;
  final docDir = abs(index);
  if (!File(p.join(docDir, 'index.md')).existsSync()) {
    return [bad('`$index` holds no `index.md`')];
  }
  final shortNamesSetting = settings['shortNames'];
  final shortNames = <String, String>{
    if (shortNamesSetting is Map)
      for (final e in shortNamesSetting.entries) '${e.key}': '${e.value}',
  };
  final readmes = _strings(settings['readmes']);
  final docFolders = _strings(settings['docFolders']);
  final sources = _strings(settings['sources']);

  final report = checkSectionCitations(
    docDir: docDir,
    corpusDocuments: [
      for (final d in _strings(settings['corpusDocuments'])) abs(d),
    ],
    extraFiles: [
      for (final r in readmes) abs(r),
      for (final f in docFolders) ...listMarkdownSources(abs(f)),
    ],
    extraSources: [
      for (final src in sources)
        ...(Directory(abs(src)).existsSync()
            ? listScannedSources(abs(src))
            : [abs(src)]),
    ],
    shortNames: shortNames,
  );

  final out = <RuleFinding>[
    for (final c in report.violations)
      RuleFinding(
        '$code.no-such-section',
        c.describe(relativeTo: root),
        file: tomRootRelative(context, c.file),
        line: c.line,
        evidence: c.document == null ? '§${c.id}' : '${c.document} §${c.id}',
      ),
    for (final st in report.staleExemptions)
      RuleFinding(
        '$code.stale-exhibit',
        st.describe(relativeTo: root),
        file: tomRootRelative(context, st.file),
        line: st.line,
        evidence: st.id,
      ),
  ];

  final closure = _strings(settings['closure']);
  if (closure.isNotEmpty) {
    for (final gap in findCitationCoverageGaps(
      root: root,
      packageRoots: closure,
      readmes: readmes,
      docRoots: [index, ...docFolders, ..._strings(settings['coveredFolders'])],
      sourceRoots: sources,
    )) {
      out.add(
        RuleFinding(
          '$code.uncovered',
          '${gap.path} cites the documentation set but no ${gap.kind} entry '
              'of `indexMd` reaches it: add it to the matching list, or the '
              'citations in it are never checked',
          file: tomRootRelative(context, abs(gap.path)),
          evidence: gap.kind,
        ),
      );
    }
  }
  return out;
}
