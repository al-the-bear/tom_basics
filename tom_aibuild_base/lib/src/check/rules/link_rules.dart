/// The link rules (`links.*`, DP-part-inventory-6 (a)): every repository's
/// tracked Markdown, held to tom_core's four kinds — `links.dead`,
/// `links.absolute`, `links.guideline`, `links.reference` — and the anchor
/// check `links.anchor`. Ported from tom_core's `tool/check_doc_links.py`,
/// the workspace sweep `_bin/check_doc_links_workspace.py` (its written-off
/// areas are `checks:` exceptions with a reason) and the anchor half of
/// `tool/check_doc_tocs.py`.
///
/// **Run class `repository`.** A link is judged from the file that writes
/// it, so a project rule could judge a project's documents — but much of
/// the workspace's Markdown lies outside every project (the workspace
/// folder's `_doc/`, a repository's README and guidelines, the
/// specifications), and a repository holds it all. A repository item reads
/// the repository's tracked Markdown once (`git ls-files`, what a reader who
/// clones it receives) and its five rules share one scan in the batch.
///
/// **Code is not prose.** Fenced blocks are skipped and inline code is
/// blanked before scanning (or `operator [](Object? key)` would read as a
/// link). External URLs are not checked: a check that reaches the network
/// fails when the network does.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart' show RepoClass, RepoSet;

import '../markdown.dart';
import '../rule.dart';
import '../snapshot.dart';

/// The link faults the rules report, one kind per rule.
enum LinkKind { dead, absolute, guideline, reference, anchor }

/// One fault of the scan: its kind, where it is written and the target (the
/// label of a dangling reference).
class LinkFault {
  const LinkFault(this.kind, this.file, this.line, this.target);

  final LinkKind kind;

  /// Relative to the Tom root.
  final String file;
  final int line;
  final String target;
}

/// The repository-relative globs the link rules leave out by default: test
/// fixtures, deliberately fake projects whose documents are not ours to
/// judge.
const defaultLinkExcludes = ['test/fixtures/**', '**/test/fixtures/**'];

final _fence = RegExp(r'^\s*(?:```|~~~)');
final _codeSpan = RegExp(r'``[^`]*``|`[^`]*`');
final _link = RegExp(
  r'\[[^\]]*\]\(\s*(?:<([^>]*)>|([^)\s]+))(?:\s+"[^"]*")?\s*\)',
);
final _external = RegExp(r'^(?:[a-z][a-z0-9+.-]*:|//)', caseSensitive: false);
final _reference = RegExp(r'\[(`[^`\]]+`)\](?!\()');
final _definition = RegExp(r'^\s{0,3}\[([^\]]+)\]:\s*\S', multiLine: true);
final _quoted = RegExp(r'``.+?``');
final _docSpecsId = RegExp(r'<!--\[([^\]\s]+)\]\s*-->');
final _htmlId = RegExp(
  r'''<[a-zA-Z][^>]*\s(?:id|name)\s*=\s*["']([^"']+)["']''',
);

const _guidelines = '_agent_guidelines';

/// `(line, target)` of every link outside code in [text] (1-based lines).
/// A fence toggles rather than being matched to its own delimiter: an
/// unclosed fence makes the rest of the file code, the safe reading.
List<(int, String)> markdownLinks(String text) {
  final out = <(int, String)>[];
  var inside = false;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_fence.hasMatch(line)) {
      inside = !inside;
      continue;
    }
    if (inside) continue;
    final prose = line.replaceAllMapped(_codeSpan, (m) => ' ' * m[0]!.length);
    for (final m in _link.allMatches(prose)) {
      out.add((i + 1, m[1] ?? m[2]!));
    }
  }
  return out;
}

/// `(line, label)` of every reference link whose label is an inline code
/// span and which [text] defines nowhere (`[label]: target`): dartdoc's
/// bracket syntax carried into Markdown, rendered as literal brackets.
/// A double-backtick span quotes the shape and is not one.
List<(int, String)> danglingReferences(String text) {
  final defined = {
    for (final m in _definition.allMatches(text)) m[1]!.trim().toLowerCase(),
  };
  final out = <(int, String)>[];
  var inside = false;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_fence.hasMatch(line)) {
      inside = !inside;
      continue;
    }
    if (inside) continue;
    final prose = line.replaceAllMapped(_quoted, (m) => ' ' * m[0]!.length);
    // A bracket inside a code span is literal text (`opens `[` without a
    // closing `]``): only a `[` outside every span opens a reference.
    final spans = [
      for (final m in _codeSpan.allMatches(prose)) (m.start, m.end),
    ];
    for (final m in _reference.allMatches(prose)) {
      if (spans.any((s) => m.start > s.$1 && m.start < s.$2)) continue;
      if (!defined.contains(m[1]!.trim().toLowerCase())) {
        out.add((i + 1, m[1]!));
      }
    }
  }
  return out;
}

/// The fragments a Markdown document defines, lower case: its headings'
/// anchors as GitHub numbers them, the `id` / `name` of its HTML elements
/// (`<a id="ov-x"></a>`) and its DocSpecs heading ids (`<!--[FRE-REQU-3]-->`,
/// which the MD Browser resolves).
Set<String> documentAnchors(String text) {
  final prose = _outsideFences(text);
  return {
    ...MarkdownOutline.parse(text).anchors,
    for (final m in _htmlId.allMatches(prose)) m[1]!.toLowerCase(),
    for (final m in _docSpecsId.allMatches(prose)) m[1]!.toLowerCase(),
  };
}

/// [text] with the lines of its fenced code blocks (fences included)
/// blanked: an id quoted in a code sample defines no anchor.
String _outsideFences(String text) {
  final open = RegExp(r'^ {0,3}(`{3,}|~{3,})');
  final out = <String>[];
  String? fence;
  for (final line in text.split('\n')) {
    if (fence != null) {
      final close = RegExp(
        '^ {0,3}${RegExp.escape(fence[0])}{${fence.length},}\\s*\$',
      );
      if (close.hasMatch(line.replaceAll('\r', ''))) fence = null;
      out.add('');
      continue;
    }
    final m = open.firstMatch(line);
    if (m != null) {
      fence = m.group(1);
      out.add('');
      continue;
    }
    out.add(line);
  }
  return out.join('\n');
}

/// Decodes `%XX` escapes as a renderer does (a target is a URL); a target
/// that does not decode is taken as written.
String _unquote(String s) {
  try {
    return Uri.decodeComponent(s);
  } on ArgumentError {
    return s;
  }
}

final Map<String, List<String>> _missingRepositories = {};

/// The root-relative paths of the repositories `repos.yaml` lists that are
/// not cloned on this host: a link into one is resolved through the
/// manifest and cannot be judged here.
List<String> notClonedRepositories(String tomRoot) =>
    _missingRepositories.putIfAbsent(tomRoot, () {
      try {
        return [
          for (final m in RepoSet.load(root: tomRoot).members)
            if (m.repoClass == RepoClass.missing && m.relPath.isNotEmpty)
              m.relPath,
        ];
      } on Object {
        return const [];
      }
    });

final _scans = Expando<List<LinkFault>>();

/// The faults of every kind in the repository of [snapshot], scanned once
/// per batch and shared by the five rules.
List<LinkFault> linkFaults(ScopeSnapshot snapshot) =>
    _scans[snapshot] ??= _scan(snapshot);

/// The tracked Markdown of the repository of [snapshot] (`git ls-files`:
/// what a reader who clones it receives), relative to the Tom root; the
/// walked files where git cannot answer.
List<String> trackedMarkdown(ScopeSnapshot snapshot) {
  final dir = snapshot.absolute(snapshot.scopePath);
  final prefix = snapshot.scopePath.isEmpty ? '' : '${snapshot.scopePath}/';
  try {
    final r = Process.runSync('git', [
      'ls-files',
      '-z',
      '--',
      '*.md',
    ], workingDirectory: dir);
    if (r.exitCode == 0) {
      return [
        for (final name in '${r.stdout}'.split('\u0000'))
          if (name.isNotEmpty) '$prefix$name',
      ];
    }
  } on ProcessException {
    // No git: the walked files stand in.
  }
  return snapshot.glob('**.md');
}

List<LinkFault> _scan(ScopeSnapshot snapshot) {
  final faults = <LinkFault>[];
  final notCloned = notClonedRepositories(snapshot.tomRoot);
  final anchors = <String, Set<String>?>{};
  Set<String>? anchorsOf(String abs) => anchors.putIfAbsent(abs, () {
    try {
      return documentAnchors(File(abs).readAsStringSync());
    } on FileSystemException {
      return null;
    }
  });
  for (final rel in trackedMarkdown(snapshot)) {
    final text = snapshot.text(rel);
    if (text == null) continue; // tracked, deleted in the working tree
    final source = snapshot.absolute(rel);
    final sourceDir = p.dirname(source);
    final inGuidelines = p.split(rel).contains(_guidelines);
    for (final (line, target) in markdownLinks(text)) {
      if (_external.hasMatch(target)) continue;
      final hash = target.indexOf('#');
      final fragment = hash < 0 ? '' : _unquote(target.substring(hash + 1));
      if (target.startsWith('/')) {
        faults.add(LinkFault(LinkKind.absolute, rel, line, target));
        continue;
      }
      final bare = _unquote(hash < 0 ? target : target.substring(0, hash));
      if (bare.isEmpty) {
        if (fragment.isNotEmpty &&
            !anchorsOf(source)!.contains(fragment.toLowerCase())) {
          faults.add(LinkFault(LinkKind.anchor, rel, line, target));
        }
        continue;
      }
      final resolved = p.normalize(p.join(sourceDir, bare));
      if (FileSystemEntity.typeSync(resolved) ==
          FileSystemEntityType.notFound) {
        final rooted = p
            .split(p.relative(resolved, from: snapshot.tomRoot))
            .join('/');
        final elsewhere = notCloned.any(
          (r) => rooted == r || rooted.startsWith('$r/'),
        );
        if (!elsewhere) {
          faults.add(LinkFault(LinkKind.dead, rel, line, target));
        }
        continue;
      }
      if (!inGuidelines && p.split(resolved).contains(_guidelines)) {
        faults.add(LinkFault(LinkKind.guideline, rel, line, target));
      }
      if (fragment.isNotEmpty && resolved.toLowerCase().endsWith('.md')) {
        final known = anchorsOf(resolved);
        if (known != null && !known.contains(fragment.toLowerCase())) {
          faults.add(LinkFault(LinkKind.anchor, rel, line, target));
        }
      }
    }
    for (final (line, label) in danglingReferences(text)) {
      faults.add(LinkFault(LinkKind.reference, rel, line, '[$label]'));
    }
  }
  return faults;
}

/// One of the five link rules: the faults of its kind in its repository.
abstract class LinkRule extends CheckRule {
  const LinkRule();

  LinkKind get kind;

  /// What a fault of the kind means, for the finding's message.
  String get message;

  @override
  String get id => 'links.${kind.name}';

  @override
  int get version => 1;

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'ai', 'workspace'},
    fileGlobs: ['**.md'],
  );

  @override
  RuleInputs get inputs => const RuleInputs(globs: ['**.md']);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: defaultLinkExcludes,
      description:
          'Globs (relative to the repository) of documents not judged: test '
          'fixtures.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ?? defaultLinkExcludes)
        Glob('$g', context: p.posix),
    ];
    return [
      for (final f in linkFaults(context.snapshot))
        if (f.kind == kind &&
            !excludes.any((g) => g.matches(f.file.substring(prefix.length))))
          RuleFinding(
            id,
            '$message: ${f.target}',
            file: f.file,
            line: f.line,
            evidence: f.target,
          ),
    ];
  }
}

/// `links.dead`: a relative target that is not on disk (a link into a
/// repository `repos.yaml` lists but this host has not cloned is not
/// judged).
class DeadLinkRule extends LinkRule {
  const DeadLinkRule();
  @override
  LinkKind get kind => LinkKind.dead;
  @override
  String get title => 'Relative links open a file that exists';
  @override
  String get message => 'the link opens nothing';
  @override
  String get rationale =>
      'tom_core check_doc_links.py DEAD; workspace_tooling '
      'DP-part-inventory-6 (a)';
}

/// `links.absolute`: a target beginning with `/`, which Markdown resolves
/// against the file-system root: it opens neither in VS Code nor on GitHub.
class AbsoluteLinkRule extends LinkRule {
  const AbsoluteLinkRule();
  @override
  LinkKind get kind => LinkKind.absolute;
  @override
  String get title => 'No link starts with /';
  @override
  String get message =>
      'a link starting with / resolves against the file-system root';
  @override
  String get rationale =>
      'tom_core check_doc_links.py ABSOLUTE; workspace_tooling '
      'DP-part-inventory-6 (a)';
}

/// `links.guideline`: a document outside a `_agent_guidelines/` folder
/// linking into one — a package's documentation depending on the workspace
/// guidelines, which ship with neither the package nor its page.
class GuidelineLinkRule extends LinkRule {
  const GuidelineLinkRule();
  @override
  LinkKind get kind => LinkKind.guideline;
  @override
  String get title => 'No document links into the guidelines from outside';
  @override
  String get message =>
      'a document outside _agent_guidelines/ links into the guidelines';
  @override
  String get rationale =>
      'tom_core check_doc_links.py GUIDELINE; the documentation seam '
      '(documentation_guidelines.md)';
}

/// `links.reference`: a bracketed inline code span with no target and no
/// definition — dartdoc's syntax in Markdown, rendered as literal brackets.
class ReferenceLinkRule extends LinkRule {
  const ReferenceLinkRule();
  @override
  LinkKind get kind => LinkKind.reference;
  @override
  String get title => 'No bracketed code span without a definition';
  @override
  String get message =>
      'a bracketed code span with no target renders as literal brackets '
      '(drop the brackets)';
  @override
  String get rationale =>
      'tom_core check_doc_links.py REFERENCE; workspace_tooling '
      'DP-part-inventory-6 (a)';
}

/// `links.anchor`: a link to `file.md#section` (or `#section`) whose target
/// has no such heading or element id.
class AnchorLinkRule extends LinkRule {
  const AnchorLinkRule();
  @override
  LinkKind get kind => LinkKind.anchor;
  @override
  String get title => 'Links to a section name a heading that exists';
  @override
  String get message => 'the target has no heading or id for the fragment';
  @override
  String get rationale =>
      'tom_core check_doc_tocs.py DANGLING / CROSS; workspace_tooling '
      'DP-part-inventory-6 (a)';
}

/// The five link rules.
const linkRules = <CheckRule>[
  DeadLinkRule(),
  AbsoluteLinkRule(),
  GuidelineLinkRule(),
  ReferenceLinkRule(),
  AnchorLinkRule(),
];
