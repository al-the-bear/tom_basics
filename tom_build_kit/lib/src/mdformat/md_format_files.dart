/// The files `buildkit :mdformat` formats: the Markdown under the paths it
/// is given, without generated files, build output and other repositories'
/// own documents.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'md_format.dart';

/// Folders a walk never enters: build output, tool caches, scratch space and
/// generated documentation.
const mdformatSkippedFolders = {
  'build',
  'node_modules',
  'ztmp',
  'generated-doc',
  'testlog',
};

/// Folders a walk does not enter inside an `ai` repository (`_ai`): the
/// user's notes, and what the extension writes (session histories, memory).
const mdformatSkippedAiFolders = {'notes', 'history', 'memory'};

/// Kinds of nested repositories a walk leaves out: upstream projects' own
/// documents (forks and upstream clones), binaries, and the AI state, which
/// is formatted file by file when a document is written.
const mdformatSkippedRepoKinds = {
  RepoKind.fork,
  RepoKind.upstream,
  RepoKind.binaries,
  RepoKind.ai,
};

/// Whether [file] is generated Markdown, written by a tool with its own
/// layout (TomSpecs renditions and readable renditions): never formatted.
bool isGeneratedMarkdown(String file) {
  final name = p.basename(file);
  return name.endsWith('.tomspecs.md') || name.endsWith('.readable.md');
}

/// One file's outcome.
class MdformatFile {
  const MdformatFile(
    this.path, {
    required this.changed,
    this.skipped,
    this.findings = const [],
  });

  /// The file, as found (relative to the working directory when below it).
  final String path;

  /// Whether formatting changes it.
  final bool changed;

  /// Why a file named explicitly was not formatted.
  final String? skipped;

  /// The lines only a person can fix ([MarkdownFinding]).
  final List<MarkdownFinding> findings;
}

/// The outcome of a run.
class MdformatReport {
  MdformatReport(this.files);

  final List<MdformatFile> files;

  /// The files formatting changes (or changed).
  List<MdformatFile> get changed => [
    for (final f in files)
      if (f.changed) f,
  ];

  /// The files named explicitly but left out, with the reason.
  List<MdformatFile> get skipped => [
    for (final f in files)
      if (f.skipped != null) f,
  ];

  /// The files read.
  int get checked => files.where((f) => f.skipped == null).length;

  /// Every finding with the file it is in.
  List<(MdformatFile, MarkdownFinding)> get findings => [
    for (final f in files)
      for (final finding in f.findings) (f, finding),
  ];
}

/// Formats the Markdown under [paths] (files or folders, relative to
/// [workingDirectory]); with [check] nothing is written, the report says
/// what would change. [exclude] globs are matched against each file's path
/// relative to [workingDirectory].
MdformatReport formatMarkdownFiles(
  List<String> paths, {
  required String workingDirectory,
  bool check = false,
  List<String> exclude = const [],
}) {
  final cwd = p.normalize(p.absolute(workingDirectory));
  final globs = [for (final g in exclude) Glob(g, context: p.posix)];
  final repoKinds = _RepoKinds(cwd);
  final results = <MdformatFile>[];

  String shown(String file) {
    final rel = p.relative(file, from: cwd);
    return rel.startsWith('..') ? file : rel;
  }

  bool excluded(String file) {
    final rel = p.posix.joinAll(p.split(p.relative(file, from: cwd)));
    return globs.any((g) => g.matches(rel));
  }

  void formatFile(String file) {
    final source = File(file).readAsStringSync();
    final result = formatMarkdownWithFindings(source);
    final changed = result.text != source;
    if (changed && !check) File(file).writeAsStringSync(result.text);
    results.add(
      MdformatFile(shown(file), changed: changed, findings: result.findings),
    );
  }

  void walk(String dir, {required bool inAi}) {
    final entries = Directory(dir).listSync(followLinks: false)
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (name.startsWith('.') || mdformatSkippedFolders.contains(name)) {
          continue;
        }
        if (inAi && mdformatSkippedAiFolders.contains(name)) continue;
        var nestedAi = inAi;
        if (Directory(p.join(e.path, '.git')).existsSync() ||
            File(p.join(e.path, '.git')).existsSync()) {
          final kind = repoKinds.of(e.path);
          if (mdformatSkippedRepoKinds.contains(kind)) continue;
          nestedAi = kind == RepoKind.ai;
        }
        walk(e.path, inAi: nestedAi);
      } else if (e is File &&
          name.endsWith('.md') &&
          !isGeneratedMarkdown(e.path) &&
          !excluded(e.path)) {
        formatFile(e.path);
      }
    }
  }

  for (final given in paths.isEmpty ? const ['.'] : paths) {
    final path = p.normalize(p.join(cwd, given));
    if (FileSystemEntity.isDirectorySync(path)) {
      walk(path, inAi: repoKinds.isInsideAi(path));
    } else if (File(path).existsSync()) {
      if (isGeneratedMarkdown(path)) {
        results.add(
          MdformatFile(
            shown(path),
            changed: false,
            skipped: 'generated: its generator writes its layout',
          ),
        );
      } else {
        formatFile(path);
      }
    } else {
      throw FileSystemException('no such file or folder', given);
    }
  }
  return MdformatReport(results);
}

/// The kinds of the repositories `repos.yaml` lists, by absolute path.
class _RepoKinds {
  _RepoKinds(String start) {
    final root = findReposRoot(start);
    if (root == null) return;
    try {
      final manifest = ReposManifest.read(p.join(root, kReposManifestFile));
      for (final e in manifest.entries) {
        _kinds[p.normalize(p.joinAll([root, ...e.path.split('/')]))] = e.kind;
      }
      _kinds[p.normalize(p.join(root, '_ai'))] ??= RepoKind.ai;
    } on Object {
      // An unreadable repos.yaml: nested repositories are walked as code.
    }
  }

  final Map<String, RepoKind> _kinds = {};

  RepoKind? of(String dir) =>
      _kinds[p.normalize(p.absolute(dir))] ?? _kinds[_resolved(dir)];

  /// Whether [dir] lies in an `ai` repository (a walk started inside `_ai`).
  bool isInsideAi(String dir) {
    final resolved = _resolved(dir);
    return _kinds.entries.any(
      (e) =>
          e.value == RepoKind.ai &&
          (resolved == e.key || p.isWithin(e.key, resolved)),
    );
  }

  static String _resolved(String dir) {
    try {
      return Directory(dir).resolveSymbolicLinksSync();
    } on FileSystemException {
      return p.normalize(p.absolute(dir));
    }
  }
}
