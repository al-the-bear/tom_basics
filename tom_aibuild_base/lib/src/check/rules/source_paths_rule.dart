/// `docs.source-paths`: a `**Source:**` pointer names a path that exists,
/// and a module directory a document names exists or is recorded as gone.
///
/// **The pointer.** A line starting `**Source:**` tells the reader to go
/// and read something; it is false the moment the target is gone, whatever
/// the document around it is for, so no document kind is exempt. Each code
/// span on the line is a path, accepted when it names a file or folder
/// relative to
///
/// - the document's own folder (a sibling document, `x.md`),
/// - the repository (a package-prefixed path, `tom_x/lib/src/forms/`),
/// - the Tom root,
/// - each folder of the `roots` parameter (a sibling repository, the
///   workspace folder), or
/// - each package a `**Package:**` / `**Packages:**` line at most three
///   lines above names in code spans (a package-relative `lib/src/...`).
///
/// The same bare `lib/src/...` with no such line is unresolvable and is
/// reported (`unresolved`).
///
/// **The directory claim.** A backticked module directory with its trailing
/// slash — package-relative (`lib/src/x/`, read in the package holding the
/// document) or package-prefixed (`tom_x/lib/src/x/`, the package found by
/// name) — names a folder. Naming a removed folder in prose is legitimate,
/// but it must be accounted for: a claim that is not on disk passes only
/// when its last segment is named in backticks in one of the
/// `removalRecords`; otherwise it is `unrecorded`. A directory git never
/// tracked (an empty one) has documentation as its only witness, which is
/// why the documentation is cross-checked.
///
/// The repository's tracked Markdown is read (`git ls-files`, as the link
/// rules read it); fenced code blocks are not prose and are skipped.
///
/// The port of tom_core's `check_doc_source_paths.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../rule.dart';
import 'link_rules.dart' show defaultLinkExcludes, trackedMarkdown;

final _fence = RegExp(r'^\s*(?:```|~~~)');
final _sourceLine = RegExp(r'^\*\*Source:\*\*\s+(.+?)\s*$');
final _packageLine = RegExp(r'^\*\*Packages?:\*\*\s+(.+?)\s*$');
final _codeSpan = RegExp(r'`([^`]+)`');

/// A backticked module directory: `lib/src/x/` or `<package>/lib/src/x/`.
/// The trailing slash makes it a directory claim; a `.dart` path is the
/// pointer check's.
final _moduleDir = RegExp(r'`((?:[a-z_]\w*/)?lib/src/[\w/]+?)/`');

/// How far above a `**Source:**` line a `**Package:**` line may sit.
const sourcePackageLookbehind = 3;

/// Folder names never entered when packages are indexed by name.
const _indexSkipped = {'build', 'node_modules', 'ephemeral', 'ztmp', 'testlog'};

/// The packages named in code spans by the `**Package:**` line qualifying
/// the `**Source:**` line at [index] of [lines]: the nearest within
/// [sourcePackageLookbehind] lines above; empty when there is none (or it
/// names its packages without backticks).
List<String> sourcePackages(List<String> lines, int index) {
  for (var offset = 1; offset <= sourcePackageLookbehind; offset++) {
    final j = index - offset;
    if (j < 0) break;
    final m = _packageLine.firstMatch(lines[j]);
    if (m != null) {
      return [for (final c in _codeSpan.allMatches(m[1]!)) c[1]!];
    }
  }
  return const [];
}

/// `(line, paths, packages)` of each `**Source:**` pointer of [text]
/// outside fenced blocks (1-based lines).
List<(int, List<String>, List<String>)> sourcePointers(String text) {
  final lines = text.split('\n');
  final out = <(int, List<String>, List<String>)>[];
  var inFence = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].replaceAll('\r', '');
    if (_fence.hasMatch(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    final m = _sourceLine.firstMatch(line);
    if (m == null) continue;
    out.add((
      i + 1,
      [for (final c in _codeSpan.allMatches(m[1]!)) c[1]!],
      sourcePackages(lines, i),
    ));
  }
  return out;
}

/// `(line, claim)` of each module directory claim of [text] outside fenced
/// blocks, the claim without its trailing slash. A `**Source:**` line holds
/// no claim: its paths are pointers, judged more strictly.
List<(int, String)> directoryClaims(String text) {
  final lines = text.split('\n');
  final out = <(int, String)>[];
  var inFence = false;
  for (var i = 0; i < lines.length; i++) {
    if (_fence.hasMatch(lines[i])) {
      inFence = !inFence;
      continue;
    }
    if (inFence || _sourceLine.hasMatch(lines[i].replaceAll('\r', ''))) {
      continue;
    }
    for (final m in _moduleDir.allMatches(lines[i])) {
      out.add((i + 1, m[1]!));
    }
  }
  return out;
}

final Map<String, Map<String, String>> _indexes = {};

/// Every package (a folder holding a `pubspec.yaml`) below [bases], by
/// folder name, the first found winning (the bases in order, each walked
/// sorted); read once per isolate.
Map<String, String> _packageIndex(List<String> bases) =>
    _indexes.putIfAbsent(bases.join('\u0000'), () {
      final index = <String, String>{};
      void walk(Directory dir) {
        final List<FileSystemEntity> entries;
        try {
          entries = dir.listSync(followLinks: false)
            ..sort((a, b) => a.path.compareTo(b.path));
        } on FileSystemException {
          return;
        }
        if (entries.any(
          (e) => e is File && p.basename(e.path) == 'pubspec.yaml',
        )) {
          index.putIfAbsent(p.basename(dir.path), () => dir.path);
        }
        for (final e in entries) {
          final name = p.basename(e.path);
          if (e is Directory &&
              !name.startsWith('.') &&
              !name.contains('@') &&
              !_indexSkipped.contains(name)) {
            walk(e);
          }
        }
      }

      for (final base in bases) {
        walk(Directory(base));
      }
      return index;
    });

/// The documents `docs.source-paths` does not judge by default: test
/// fixtures, and the changelogs, which record older states (a release that
/// removed a folder names it there).
const defaultSourcePathExcludes = [
  ...defaultLinkExcludes,
  'CHANGELOG.md',
  '**/CHANGELOG.md',
];

/// `docs.source-paths`.
class SourcePathsRule extends CheckRule {
  const SourcePathsRule();

  @override
  String get id => 'docs.source-paths';

  @override
  int get version => 1;

  @override
  String get title =>
      'A **Source:** pointer and a named module directory exist';

  @override
  String get rationale =>
      'a pointer to a deleted path breaks from a distance: nothing about '
      'deleting a folder brings the paragraph citing it into view '
      '(tom_core\'s check_doc_source_paths.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'ai', 'workspace', 'root'},
    fileGlobs: ['**.md'],
  );

  /// The targets lie anywhere on disk (the repository's code, sibling
  /// repositories, the removal records): never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['**.md'],
    pathParameters: ['removalRecords'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'roots',
      defaultValue: <String>[],
      description:
          'More folders (relative to the repository, `../` allowed) a '
          'pointer is resolved against and packages are looked up in by '
          'name, after the repository and the Tom root: a sibling '
          'repository, the workspace folder.',
    ),
    RuleParameter(
      'removalRecords',
      defaultValue: <String>[],
      description:
          'The documents recording removed directories (relative to the '
          'repository, `../` allowed; a folder stands for its `*.md` files, '
          '`*` is allowed in the last segment). A module directory that is '
          'not on disk passes when its name is in backticks in one of them. '
          'Default: none, so every absent directory claim is reported.',
    ),
    RuleParameter(
      'directoryClaims',
      defaultValue: true,
      description:
          'Judge backticked module directories (`lib/src/x/`) too, not only '
          '**Source:** pointers.',
    ),
    RuleParameter(
      'exclude',
      defaultValue: defaultSourcePathExcludes,
      description:
          'Globs (relative to the repository) of documents not judged: test '
          'fixtures, and the changelogs, which record older states '
          '(documentation_guidelines.md § 3).',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final repo = p.normalize(s.absolute(context.scope.path));
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    List<String> list(String name) => [
      for (final v in (context.parameters[name] as List?) ?? const []) '$v',
    ];
    final roots = [for (final r in list('roots')) p.normalize(p.join(repo, r))];
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ??
              defaultSourcePathExcludes)
        Glob('$g', context: p.posix),
    ];
    final judgeDirs = context.parameters['directoryClaims'] != false;
    final bases = [repo, ...roots];
    final pathBases = [repo, p.normalize(s.tomRoot), ...roots];
    String? corpus;

    /// The folder of package [name]: `<base>/<name>` holding a pubspec,
    /// else the index of every package below the bases, else an existing
    /// `<base>/<name>`.
    String? packageDir(String name) {
      for (final b in bases) {
        if (File(p.join(b, name, 'pubspec.yaml')).existsSync()) {
          return p.join(b, name);
        }
      }
      final indexed = _packageIndex(bases)[name];
      if (indexed != null) return indexed;
      for (final b in bases) {
        if (FileSystemEntity.typeSync(p.join(b, name)) !=
            FileSystemEntityType.notFound) {
          return p.join(b, name);
        }
      }
      return null;
    }

    bool exists(String abs) =>
        FileSystemEntity.typeSync(abs) != FileSystemEntityType.notFound;

    final out = <RuleFinding>[];
    for (final doc in trackedMarkdown(s)) {
      if (excludes.any((g) => g.matches(doc.substring(prefix.length)))) {
        continue;
      }
      final text = s.text(doc);
      if (text == null) continue;
      for (final (line, paths, packages) in sourcePointers(text)) {
        for (final path in paths) {
          final candidates = [
            p.join(p.dirname(s.absolute(doc)), path),
            for (final b in pathBases) p.join(b, path),
            for (final pkg in packages)
              if (packageDir(pkg) case final dir?) p.join(dir, path),
          ];
          if (candidates.any(exists)) continue;
          final qualifier = packages.isEmpty
              ? ''
              : ' (relative to ${packages.join(', ')})';
          out.add(
            RuleFinding(
              '$id.unresolved',
              'the **Source:** pointer `$path`$qualifier names nothing on '
                  'disk',
              file: doc,
              line: line,
              evidence: path,
            ),
          );
        }
      }
      if (!judgeDirs) continue;
      final claims = directoryClaims(text);
      if (claims.isEmpty) continue;
      final package = _packageOf(s.absolute(doc), repo);
      for (final (line, claim) in claims) {
        final List<String> candidates;
        if (claim.startsWith('lib/')) {
          if (package == null) continue;
          candidates = [p.join(package, claim)];
        } else {
          final slash = claim.indexOf('/');
          final named = packageDir(claim.substring(0, slash));
          candidates = [
            for (final b in bases) p.join(b, claim),
            if (named != null) p.join(named, claim.substring(slash + 1)),
          ];
        }
        if (candidates.any((c) => Directory(c).existsSync())) continue;
        final name = claim.substring(claim.lastIndexOf('/') + 1);
        corpus ??= _corpus(list('removalRecords'), repo);
        if (corpus.contains('`$name`')) continue;
        out.add(
          RuleFinding(
            '$id.unrecorded',
            '`$claim/` is absent and no removal record names `$name`',
            file: doc,
            line: line,
            evidence: '$claim/',
          ),
        );
      }
    }
    return out;
  }

  /// The package folder holding the document [abs]: the nearest folder
  /// with a `pubspec.yaml`, up to [repo] itself; null outside one.
  static String? _packageOf(String abs, String repo) {
    for (var d = p.dirname(abs); ; d = p.dirname(d)) {
      if (File(p.join(d, 'pubspec.yaml')).existsSync()) return d;
      if (d == repo || !p.isWithin(repo, d) || d == p.dirname(d)) {
        return null;
      }
    }
  }

  /// The text of every removal record [entries] names (relative to
  /// [repo]).
  static String _corpus(List<String> entries, String repo) {
    final files = <String>[];
    for (final entry in entries) {
      final abs = p.normalize(p.join(repo, entry));
      final base = p.basename(abs);
      if (base.contains('*')) {
        final glob = Glob(base, context: p.posix);
        final dir = Directory(p.dirname(abs));
        if (!dir.existsSync()) continue;
        files.addAll(
          [
            for (final e in dir.listSync())
              if (e is File && glob.matches(p.basename(e.path))) e.path,
          ]..sort(),
        );
      } else if (Directory(abs).existsSync()) {
        files.addAll(
          [
            for (final e in Directory(abs).listSync())
              if (e is File && e.path.endsWith('.md')) e.path,
          ]..sort(),
        );
      } else if (File(abs).existsSync()) {
        files.add(abs);
      }
    }
    return [
      for (final f in files)
        () {
          try {
            return utf8.decode(File(f).readAsBytesSync(), allowMalformed: true);
          } on FileSystemException {
            return '';
          }
        }(),
    ].join('\n');
  }
}
