/// `docs.line-citations`: a comment, figure or guide cites a line number
/// instead of naming the thing it means.
///
/// Two faults, the same mistake at two distances:
///
/// - `cross`: a citation naming a file and a line (`see tom_form.dart:214`,
///   `audit.md:496`). It rots on any edit to that file, and nothing about
///   making the edit brings the citation into view. The target may be a
///   file of any kind: the extension is matched against the extensions the
///   files of the repository actually carry (read off the tree, not
///   listed), so `server.port: 8080` and `127.0.0.1:3307` are not taken
///   for files while a citation of any real kind of file is.
/// - `self`: a line citation with no file (`(lines 13-17)`, `see line 12`),
///   pointing into the file it is written in. Any insertion above it moves
///   the target.
///
/// What is read:
///
/// - a Dart file's comment lines (`//`, `///`; not `////`), generated
///   files left out;
/// - every line of a figure (`.svg`): the citation a reader of the rendered
///   figure sees is the drawn `<text>`, not the XML comment;
/// - every line of the Markdown that navigates — a page under a `doc/`
///   folder, a `README.md`, and the guides a package names — fenced blocks
///   included; not a `CHANGELOG.md` (a dated record) nor anything under
///   `_agent_guidelines/` (workspace tooling).
///
/// A citation needs evidence that it is one: a plural range
/// (`lines 13-17`), a parenthesis (`(line 12)`) or a pointing word
/// (`see|per|at|in|from|cf. line 12`); a bare `line 2` (`a line 2 pixels
/// wide`) and a bare `:12` are not matched. URLs are blanked first: a
/// permalink pinned at a commit is a stable reference, and a `file://`
/// stack frame is a transcript.
///
/// The port of tom_core's `check_source_citations.py`.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart' show fromPackage, stringList;
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// Folder names neither the scan nor the extension vocabulary enters.
const _skipDirs = {
  '.dart_tool',
  'build',
  '.git',
  'node_modules',
  '__pycache__',
};

/// A comment line, `//` or `///`, capturing the prose after the slashes.
final _comment = RegExp(r'^\s*///?(?!/)(.*)$');

/// A URL, blanked before matching.
final _url = RegExp(r'\b(?:https?|file)://\S+');

/// A citation of a line of the file it is written in.
final _self = RegExp(
  r'\blines\s+\d+\s*[-–—]\s*\d+'
  r'|\(\s*lines?\s+\d+'
  r'|\b(?:see|per|at|in|from|cf\.?)\s+lines?\s+\d+',
  caseSensitive: false,
);

/// `name.<ext>:<n>` for an `ext` of [extensions] (lower case, no dot);
/// longest alternative first, so `foo.markdown:12` is not read as a
/// citation of `foo.m`. Null for an empty vocabulary.
RegExp? lineCitationCrossPattern(Iterable<String> extensions) {
  final sorted = {for (final e in extensions) e.toLowerCase()}.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  if (sorted.isEmpty) return null;
  final alternatives = sorted.map(RegExp.escape).join('|');
  return RegExp(
    r'\b[\w/.-]*\w\.(?:' + alternatives + r')\s*:\s*\d+',
    caseSensitive: false,
  );
}

/// The extension of the file name [name], lower case without the dot; null
/// for none (a dot file such as `.gitignore` has none).
String? fileExtension(String name) {
  final i = name.lastIndexOf('.');
  if (i <= 0 || i == name.length - 1) return null;
  return name.substring(i + 1).toLowerCase();
}

/// The extensions of the files below [dir] (absolute), read on every
/// call (a repository of some thousand files is walked in milliseconds). A
/// nested repository below [dir] (a folder with a `.git` entry) is not
/// entered: it is another repository's vocabulary.
Set<String> extensionsBelow(String dir) {
  final found = <String>{};
  void walk(Directory d) {
    final List<FileSystemEntity> entries;
    try {
      entries = d.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (_skipDirs.contains(name)) continue;
        if (FileSystemEntity.typeSync(p.join(e.path, '.git')) !=
            FileSystemEntityType.notFound) {
          continue;
        }
        walk(e);
      } else if (e is File) {
        if (fileExtension(name) case final ext?) found.add(ext);
      }
    }
  }

  walk(Directory(dir));
  return found;
}

/// The top of the git repository holding [dir] (absolute): the nearest
/// folder at or above it with a `.git` entry; null when there is none.
String? repositoryTop(String dir) {
  for (var d = p.normalize(dir); ; d = p.dirname(d)) {
    if (FileSystemEntity.typeSync(p.join(d, '.git')) !=
        FileSystemEntityType.notFound) {
      return d;
    }
    if (p.dirname(d) == d) return null;
  }
}

/// One line citation: its 1-based line, its kind (`cross`, `self`) and the
/// citing prose (URLs blanked, trimmed).
typedef LineCitation = ({int line, String kind, String prose});

/// The line citations of [text], a file named [name]: in a `.svg` or `.md`
/// every line is read, elsewhere (Dart) only the comment lines. [cross] is
/// the pattern of [lineCitationCrossPattern] (null: no `cross` citation is
/// recognised).
List<LineCitation> lineCitations(String name, String text, RegExp? cross) {
  final everyLine = name.endsWith('.svg') || name.endsWith('.md');
  final found = <LineCitation>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final String raw;
    if (everyLine) {
      raw = lines[i];
    } else {
      final m = _comment.firstMatch(lines[i]);
      if (m == null) continue;
      raw = m.group(1)!;
    }
    final prose = raw.replaceAll(_url, ' ');
    if (cross != null && cross.hasMatch(prose)) {
      found.add((line: i + 1, kind: 'cross', prose: prose.trim()));
    } else if (_self.hasMatch(prose)) {
      found.add((line: i + 1, kind: 'self', prose: prose.trim()));
    }
  }
  return found;
}

/// `docs.line-citations`.
class LineCitationsRule extends CheckRule {
  const LineCitationsRule();

  @override
  String get id => 'docs.line-citations';

  @override
  int get version => 1;

  @override
  String get title =>
      'A comment, figure or guide names what it cites, not a line number';

  @override
  String get rationale =>
      'a line number moves with every edit above it, silently: the citation '
      'goes on resolving to whatever slid into the line. Naming the class, '
      'member or section survives the edit (tom_core\'s '
      'check_source_citations.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The extension vocabulary is read off the package's repository, outside
  /// the scope: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['**.dart', '**.svg', '**.md'],
    pathParameters: ['vocabulary'],
    deterministic: false,
  );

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
      'documentNames',
      defaultValue: ['README.md'],
      levels: _levels,
      description:
          'Markdown file names that navigate wherever they are in the '
          'package (a README is read beside the code).',
    ),
    RuleParameter(
      'docFolders',
      defaultValue: ['doc'],
      levels: _levels,
      description:
          'Folder names whose Markdown navigates, at any depth of the '
          'package.',
    ),
    RuleParameter(
      'guides',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Globs (relative to the package) of more Markdown that navigates, '
          'e.g. `**.md` for a sample package whose guides are read beside '
          'its code.',
    ),
    RuleParameter(
      'exclude',
      defaultValue: [
        'CHANGELOG.md',
        '**/CHANGELOG.md',
        '_agent_guidelines/**',
        '**/_agent_guidelines/**',
      ],
      levels: _levels,
      description:
          'Globs (relative to the package) of Markdown never read: a '
          'CHANGELOG is a dated record, `_agent_guidelines/` is workspace '
          'tooling, a page explaining the rule quotes the shapes it forbids.',
    ),
    RuleParameter(
      'skipSuffixes',
      defaultValue: [
        '.reflection.dart',
        '_generated.dart',
        '_bridges.dart',
        '.g.dart',
      ],
      levels: _levels,
      description: 'File name endings of generated files not read.',
    ),
    RuleParameter(
      'vocabulary',
      defaultValue: null,
      levels: _levels,
      description:
          'Folders (relative to the package, `../` allowed) whose files\' '
          'extensions are the kinds of file a citation can name. Default: '
          'the git repository holding the package (the package itself '
          'outside one).',
    ),
    RuleParameter(
      'extensions',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Extensions (without the dot) always citable besides those read '
          'off the vocabulary folders.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final s = context.snapshot;
    final params = context.parameters;
    List<String> list(String name) => stringList(params[name], const []);
    final names = list('documentNames').toSet();
    final folders = list('docFolders').toSet();
    final guides = [for (final g in list('guides')) Glob(g, context: p.posix)];
    final exclude = [
      for (final g in list('exclude')) Glob(g, context: p.posix),
    ];
    final skipSuffixes = list('skipSuffixes');
    final packageDir = p.normalize(s.absolute(context.scope.path));

    final vocabularySetting = params['vocabulary'];
    final roots = vocabularySetting == null
        ? [repositoryTop(packageDir) ?? packageDir]
        : [
            for (final rel in stringList(vocabularySetting, const []))
              s.absolute(fromPackage(context, rel)),
          ];
    final cross = lineCitationCrossPattern({
      for (final root in roots) ...extensionsBelow(p.normalize(root)),
      for (final e in list('extensions')) e.replaceFirst(RegExp(r'^\.'), ''),
    });

    bool navigates(String rel) {
      if (exclude.any((g) => g.matches(rel))) return false;
      final parts = rel.split('/');
      return names.contains(parts.last) ||
          parts.take(parts.length - 1).any(folders.contains) ||
          guides.any((g) => g.matches(rel));
    }

    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final out = <RuleFinding>[];
    for (final file in s.files) {
      if (!file.startsWith(prefix)) continue;
      final rel = file.substring(prefix.length);
      final parts = rel.split('/');
      if (parts.any(_skipDirs.contains)) continue;
      final name = parts.last;
      if (!name.endsWith('.dart') &&
          !name.endsWith('.svg') &&
          !name.endsWith('.md')) {
        continue;
      }
      if (skipSuffixes.any(name.endsWith)) continue;
      if (name.endsWith('.md') && !navigates(rel)) continue;
      final text = s.text(file);
      if (text == null) continue;
      for (final c in lineCitations(name, text, cross)) {
        final excerpt = c.prose.length <= 70
            ? c.prose
            : '${c.prose.substring(0, 67)}...';
        out.add(
          RuleFinding(
            '$id.${c.kind}',
            c.kind == 'cross'
                ? 'cites a line of a file instead of naming what it means: '
                      '$excerpt'
                : 'cites a line of this file instead of naming what it '
                      'means: $excerpt',
            file: file,
            line: c.line,
            evidence: c.prose,
          ),
        );
      }
    }
    return out;
  }
}
