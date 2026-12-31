/// The links between Markdown files, listed with their verdicts, and moved
/// with the documents they point at: the library behind `buildkit :md-links`
/// and `buildkit :md-relink`.
///
/// A document set whose documents link each other by file name alone (the
/// renditions of a TomSpecs set, which lie in one folder) reaches a copy kept
/// elsewhere — a step folder's copy of a round, a review folder — only once
/// its links carry the path to the others. [readMdLinks] lists the links of a
/// file, the ones that do not resolve marked, so a move can be planned;
/// [relinkMarkdown] rewrites links by mappings ([MdRelinkMapping]), so a
/// moved or copied document links again.
///
/// **The verdicts are the link rules'.** A link whose target is not on disk
/// is `noFile` exactly when `links.dead` reports it (a target inside a
/// repository `repos.yaml` lists but this host has not cloned is
/// `notCloned`, which `links.dead` leaves unjudged); a link to a Markdown
/// file whose fragment names no heading, HTML id or DocSpecs heading id is
/// `noAnchor` exactly when `links.anchor` reports it ([documentAnchors],
/// compared without case).
///
/// Only inline links to local files are read: `[text](target)`, not a URL,
/// not a bare `#anchor`, not inside fenced code or an inline code span.
///
/// The library came from tom_specs_clitool's `md_links_cli.dart`
/// (`tomspecs :md-links`, `:md-relink`; tom_specs checksplit9).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'rules/link_rules.dart' show documentAnchors, notClonedRepositories;

/// One inline link to a local file.
class MdLink {
  /// The file holding the link.
  final String file;

  /// Its 1-based line.
  final int line;

  /// The link target as written, without the anchor.
  final String target;

  /// The anchor (without `#`), or null.
  final String? anchor;

  /// The file the target resolves to, from the holding file's folder.
  final String resolved;

  /// Why the link does not resolve (`noFile`, `noAnchor`), `notCloned` for a
  /// target in a repository this host has not cloned, or null.
  final String? dead;

  /// All parts are known where a link is read.
  const MdLink({
    required this.file,
    required this.line,
    required this.target,
    required this.anchor,
    required this.resolved,
    required this.dead,
  });

  /// Whether the link opens nothing (`noFile` or `noAnchor`): what the link
  /// rules report.
  bool get isDead => dead == 'noFile' || dead == 'noAnchor';

  /// The JSON form of `buildkit :md-links --json`.
  Map<String, Object?> toJson() => {
    'file': file,
    'line': line,
    'target': target,
    'anchor': ?anchor,
    'resolved': resolved,
    'dead': ?dead,
  };
}

final RegExp _inlineLink = RegExp(r'\]\(([^()\s]+)\)');
final RegExp _fence = RegExp(r'^\s{0,3}(```|~~~)');

/// Whether [target] names a local file (no scheme, no bare anchor, not
/// rooted).
bool _isLocal(String target) =>
    target.isNotEmpty &&
    !target.startsWith('#') &&
    !RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(target) &&
    !target.startsWith('/');

/// The inline links to local files in [file], each judged against the file
/// it resolves to.
///
/// With [tomRoot] a missing target inside a repository the root's
/// `repos.yaml` lists but this host has not cloned is `notCloned`, as
/// `links.dead` leaves it unjudged; without it, `noFile`.
List<MdLink> readMdLinks(
  File file, {
  Map<String, Set<String>?>? anchorCache,
  String? tomRoot,
}) {
  final cache = anchorCache ?? <String, Set<String>?>{};
  Set<String>? anchorsOf(String path) =>
      cache.putIfAbsent(p.normalize(File(path).absolute.path), () {
        try {
          return documentAnchors(File(path).readAsStringSync());
        } on FileSystemException {
          return null;
        }
      });
  final notCloned = tomRoot == null
      ? const <String>[]
      : notClonedRepositories(tomRoot);

  final out = <MdLink>[];
  var inFence = false;
  final lines = const LineSplitter().convert(file.readAsStringSync());
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_fence.hasMatch(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    for (final m in _inlineLink.allMatches(
      line.replaceAll(RegExp('`[^`]*`'), ''),
    )) {
      final raw = m.group(1)!;
      if (!_isLocal(raw)) continue;
      final hash = raw.indexOf('#');
      final target = hash < 0 ? raw : raw.substring(0, hash);
      final anchor = hash < 0 ? null : raw.substring(hash + 1);
      final resolved = p.normalize(
        p.join(file.parent.path, _decodedTarget(target)),
      );
      String? dead;
      if (FileSystemEntity.typeSync(resolved) ==
          FileSystemEntityType.notFound) {
        final rooted = tomRoot == null
            ? null
            : p
                  .split(
                    p.relative(
                      p.normalize(File(resolved).absolute.path),
                      from: tomRoot,
                    ),
                  )
                  .join('/');
        dead =
            rooted != null &&
                notCloned.any((r) => rooted == r || rooted.startsWith('$r/'))
            ? 'notCloned'
            : 'noFile';
      } else if (anchor != null &&
          anchor.isNotEmpty &&
          resolved.toLowerCase().endsWith('.md')) {
        final known = anchorsOf(resolved);
        if (known != null &&
            !known.contains(_decodedTarget(anchor).toLowerCase())) {
          dead = 'noAnchor';
        }
      }
      out.add(
        MdLink(
          file: file.path,
          line: i + 1,
          target: target,
          anchor: anchor,
          resolved: resolved,
          dead: dead,
        ),
      );
    }
  }
  return out;
}

/// The Markdown files [paths] name: a file as given, a folder's `*.md`
/// files below it, sorted.
List<File> markdownFiles(List<String> paths) {
  final out = <String>{};
  for (final path in paths) {
    if (FileSystemEntity.isDirectorySync(path)) {
      for (final e in Directory(path).listSync(recursive: true)) {
        if (e is File && e.path.endsWith('.md')) out.add(e.path);
      }
    } else {
      out.add(path);
    }
  }
  return [for (final f in out.toList()..sort()) File(f)];
}

/// One mapping of [relinkMarkdown]:
///
/// * `<name>=<location>` — every link to a file named `<name>`, wherever it
///   points now, goes to `<location>`;
/// * `<old-location>/<name>=<location>` — only the links that resolve to the
///   file `<old-location>/<name>` go to `<location>`, so two versions of one
///   document (the copy of a round, the document of record) are moved apart.
///
/// Locations are paths read from the working directory, or absolute.
class MdRelinkMapping {
  /// The file name links are matched by.
  final String name;

  /// The file a link must resolve to (normalised, absolute), or null to match
  /// every link to [name].
  final String? from;

  /// Where the links go (normalised, absolute).
  final String to;

  const MdRelinkMapping._(this.name, this.from, this.to);

  /// Reads `<name>=<location>` or `<old-location>/<name>=<location>`.
  factory MdRelinkMapping.parse(String spec) {
    final eq = spec.indexOf('=');
    if (eq <= 0 || eq == spec.length - 1) {
      throw FormatException('a mapping is <name>=<location>: $spec');
    }
    final left = spec.substring(0, eq), right = spec.substring(eq + 1);
    String abs(String s) => p.normalize(File(s).absolute.path);
    return MdRelinkMapping._(
      p.basename(left),
      left.contains('/') ? abs(left) : null,
      abs(right),
    );
  }

  /// The mapping of one moved file or folder: every link resolving to
  /// [from] goes to [to] (both read from the working directory, or
  /// absolute).
  factory MdRelinkMapping.move(String from, String to) {
    String abs(String s) => p.normalize(File(s).absolute.path);
    return MdRelinkMapping._(p.basename(from), abs(from), abs(to));
  }

  /// Whether [link] is one this mapping moves.
  bool matches(MdLink link) =>
      p.basename(link.target) == name &&
      (from == null || p.normalize(File(link.resolved).absolute.path) == from);
}

/// One link [relinkMarkdown] rewrote: its 1-based line, the target as it
/// was written and as it is now (anchors not included).
typedef MdRelinked = ({int line, String from, String to});

/// [text] of [file] with the links [mappings] move rewritten, and how many.
///
/// A target is matched decoded (`%20` read as a space); a rewritten target
/// keeps the original's spelling of spaces and its trailing `/`. Each
/// rewrite is added to [changes] when given.
///
/// Links are resolved from [file]'s folder. With [movedTo] they are written
/// relative to that file's folder instead: [text] is what [file] holds, and
/// the text returned is for [movedTo], the place it moves to.
(String, int) relinkMarkdown(
  File file,
  String text,
  List<MdRelinkMapping> mappings, {
  List<MdRelinked>? changes,
  File? movedTo,
}) {
  final writtenFrom = p.normalize((movedTo ?? file).parent.absolute.path);
  var count = 0;
  var inFence = false;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_fence.hasMatch(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    lines[i] = line.replaceAllMapped(_inlineLink, (m) {
      final raw = m.group(1)!;
      if (!_isLocal(raw)) return m.group(0)!;
      final hash = raw.indexOf('#');
      final target = hash < 0 ? raw : raw.substring(0, hash);
      final rest = hash < 0 ? '' : raw.substring(hash);
      final decoded = _decodedTarget(target);
      final link = MdLink(
        file: file.path,
        line: i + 1,
        target: decoded,
        anchor: null,
        resolved: p.normalize(p.join(file.parent.path, decoded)),
        dead: null,
      );
      for (final map in mappings) {
        if (!map.matches(link)) continue;
        final rel = p.relative(map.to, from: writtenFrom);
        if (rel == p.normalize(decoded)) return m.group(0)!;
        var written = p.posix.joinAll(p.split(rel));
        if (target.contains('%')) written = written.replaceAll(' ', '%20');
        if (target.endsWith('/') && !written.endsWith('/')) written += '/';
        if (written == target) return m.group(0)!;
        count++;
        changes?.add((line: i + 1, from: target, to: written));
        return ']($written$rest)';
      }
      return m.group(0)!;
    });
  }
  return (lines.join('\n'), count);
}

/// [target] with its percent escapes decoded; as written when it has a `%`
/// that is no escape.
String _decodedTarget(String target) {
  try {
    return Uri.decodeFull(target);
  } on ArgumentError {
    return target;
  }
}
