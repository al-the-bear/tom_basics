/// The closure of a citation corpus: is every file of the inspected packages
/// that cites a documentation set actually inside the corpus a rule scans?
///
/// The corpus of an `index-md` section-citation set is **closed and
/// enumerated** on purpose — a workspace-wide sweep would pull in projects
/// whose unrelated `§` usage would need exempting one by one. The cost of a
/// closed set is the failure this library prevents: a package documented
/// today and added to the list tomorrow is ungated in between, and nothing
/// says so. (In TomSpecs, eighteen SOM packages and twenty-five `doc/` folders
/// were written while the set still named nine READMEs, and thirty-one
/// violations had been accumulating unseen when they were listed.)
///
/// So this checks the *membership rule* rather than the citations: **a file
/// that cites the set must be reachable from the corpus.** It is deliberately
/// not a check that every package is listed — a package with no citations
/// needs no gate. The rule is *citing*, not *kind*.
///
/// **The walk covers every source directory a package writes, not only
/// `lib/`** ([citationSourceDirs]): a citing `tool/` script is precisely the
/// case the membership rule covers.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'section_citations.dart'
    show
        liftComments,
        listMarkdownSources,
        listScannedSources,
        sectionIdPattern;

/// One file that cites the set but no corpus setting reaches.
class CitationCoverageGap {
  /// Records one citing file that no corpus setting reaches.
  ///
  /// [kind] is required alongside [path] because the repair differs by kind:
  /// the corpus has separate lists, and the gap is only actionable once a
  /// reader knows which one to add the file to.
  const CitationCoverageGap({required this.path, required this.kind});

  /// The offending file or folder, relative to the workspace folder.
  final String path;

  /// Which list should have held it — `README`, `doc folder` or
  /// `source tree`.
  final String kind;
}

/// A `§N` citation anywhere in a file's text.
///
/// Deliberately coarser than the classifier: this asks only "does this file
/// cite at all", which decides whether it belongs in the corpus.
final RegExp _anyCitation = RegExp('§\\s?$sectionIdPattern');

bool _cites(File file) {
  try {
    return _anyCitation.hasMatch(file.readAsStringSync());
  } on FileSystemException {
    return false;
  }
}

/// The per-package source directories the walk inspects.
///
/// Enumerated rather than "every directory that is not `doc`", because a
/// package root also holds `build/`, `.dart_tool/` and language-specific
/// output trees whose citations are copies of ones already scanned where they
/// were written. These are where a person writes source.
const citationSourceDirs = ['lib', 'bin', 'test', 'tool', 'example'];

/// Whether [file] cites the set from a **comment** (the same per-kind lift
/// the classifier uses, so the two cannot disagree about what a comment is).
bool _citesInComments(File file) {
  try {
    return _anyCitation.hasMatch(
      liftComments(file.path, file.readAsStringSync()),
    );
  } on FileSystemException {
    return false;
  }
}

/// Every citing file of [packageRoots] that the corpus does not reach.
///
/// All paths are relative to [root] (the workspace folder): [readmes] the
/// READMEs scanned, [docRoots] the folders whose Markdown is scanned (a file
/// below one is covered), [sourceRoots] the source trees scanned.
List<CitationCoverageGap> findCitationCoverageGaps({
  required String root,
  required Iterable<String> packageRoots,
  required Iterable<String> readmes,
  required Iterable<String> docRoots,
  required Iterable<String> sourceRoots,
}) {
  final gaps = <CitationCoverageGap>[];
  final readmeSet = readmes.toSet();
  final sources = sourceRoots.toSet();
  final docs = docRoots.toSet();
  String rel(String abs) => p.relative(abs, from: root).replaceAll(r'\', '/');

  for (final packageRoot in packageRoots) {
    final dir = Directory(p.join(root, packageRoot));
    if (!dir.existsSync()) continue;

    final readme = File(p.join(dir.path, 'README.md'));
    if (readme.existsSync() &&
        _cites(readme) &&
        !readmeSet.contains(rel(readme.path))) {
      gaps.add(CitationCoverageGap(path: rel(readme.path), kind: 'README'));
    }

    final doc = Directory(p.join(dir.path, 'doc'));
    if (doc.existsSync()) {
      for (final path in listMarkdownSources(doc.path)) {
        if (!_cites(File(path))) continue;
        final relative = rel(path);
        final held = docs.any((r) => relative.startsWith('$r/'));
        if (!held) {
          gaps.add(CitationCoverageGap(path: relative, kind: 'doc folder'));
          break; // One gap per folder is the actionable unit.
        }
      }
    }

    for (final name in citationSourceDirs) {
      final source = Directory(p.join(dir.path, name));
      if (!source.existsSync() || sources.contains(rel(source.path))) continue;
      final citing = listScannedSources(
        source.path,
      ).map(File.new).any(_citesInComments);
      if (citing) {
        gaps.add(
          CitationCoverageGap(path: rel(source.path), kind: 'source tree'),
        );
      }
    }
  }
  return gaps;
}
