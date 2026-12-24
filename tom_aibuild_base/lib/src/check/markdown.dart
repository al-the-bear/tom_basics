/// The outline of a Markdown document as rules read it: its headings, links
/// and fenced code blocks, each with its 1-based line. Parsed once per batch by the
/// snapshot (`ScopeSnapshot.markdown`) and handed to rule scripts through
/// `CheckContext.markdown(path)`. A small line reader, not a full CommonMark
/// parser: ATX headings (`# ...`), fenced code blocks (` ``` ` and `~~~`),
/// inline links and images (`[text](target)`), autolinks (`<https://...>`)
/// and reference definitions (`[label]: target`); nothing inside a code
/// block or an inline code span is a heading or a link.
library;

/// A heading: `## Title` is level 2 with the text `Title`.
class MarkdownHeading {
  MarkdownHeading(this.level, this.text, this.line);

  final int level;
  final String text;
  final int line;

  /// The GitHub-style anchor of the heading (`#build-clean`), without `#`.
  String get anchor => markdownAnchor(text);

  @override
  String toString() => '${'#' * level} $text (line $line)';
}

/// A link: an inline link or image, an autolink, or a reference definition.
class MarkdownLink {
  MarkdownLink(this.text, this.target, this.line, {this.image = false});

  /// The link text (the label of a reference definition, empty for an
  /// autolink).
  final String text;

  /// The target as written, title stripped (`doc/a.md#part`, `https://...`).
  final String target;
  final int line;

  /// An image (`![alt](src)`).
  final bool image;

  /// Whether the target is a URL (has a scheme such as `https:`) or a mail
  /// address.
  bool get isExternal => RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(target);

  /// The path part of a local target (before `#`), empty for an anchor
  /// within the document.
  String get path => target.split('#').first;

  /// The anchor part (after `#`), null when there is none.
  String? get anchor {
    final i = target.indexOf('#');
    return i < 0 ? null : target.substring(i + 1);
  }

  @override
  String toString() => '[$text]($target) (line $line)';
}

/// A fenced code block.
class MarkdownCodeBlock {
  MarkdownCodeBlock(this.language, this.text, this.line);

  /// The info string's first word (`dart`, `yaml`), empty when none.
  final String language;

  /// The block's content, without its fences.
  final String text;

  /// The line of its opening fence.
  final int line;

  @override
  String toString() => '```$language (line $line)';
}

/// The headings, links and code blocks of a Markdown document.
class MarkdownOutline {
  MarkdownOutline(this.headings, this.links, this.codeBlocks);

  final List<MarkdownHeading> headings;
  final List<MarkdownLink> links;
  final List<MarkdownCodeBlock> codeBlocks;

  /// The anchors of the document's headings, numbered as GitHub numbers a
  /// repeated one (`usage`, `usage-1`).
  Set<String> get anchors {
    final seen = <String, int>{};
    final out = <String>{};
    for (final h in headings) {
      final base = h.anchor;
      final n = seen[base] ?? 0;
      seen[base] = n + 1;
      out.add(n == 0 ? base : '$base-$n');
    }
    return out;
  }

  /// The first heading with [text], or null.
  MarkdownHeading? heading(String text) =>
      headings.where((h) => h.text == text).firstOrNull;

  /// Reads [source].
  static MarkdownOutline parse(String source) {
    final headings = <MarkdownHeading>[];
    final links = <MarkdownLink>[];
    final blocks = <MarkdownCodeBlock>[];
    final lines = source.split('\n');
    String? fence;
    var fenceLine = 0;
    var fenceLanguage = '';
    final body = <String>[];
    final heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*?))?[ \t]*#*[ \t]*$');
    final fenceOpen = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*([^`\s]*)');
    final definition = RegExp(r'^ {0,3}\[([^\]]+)\]:\s*<?(\S+?)>?(?:\s+.*)?$');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].replaceAll('\r', '');
      final number = i + 1;
      if (fence != null) {
        final close = RegExp(
          '^ {0,3}${RegExp.escape(fence[0])}{${fence.length},}\\s*\$',
        );
        if (close.hasMatch(line)) {
          blocks.add(
            MarkdownCodeBlock(fenceLanguage, body.join('\n'), fenceLine),
          );
          fence = null;
          body.clear();
        } else {
          body.add(line);
        }
        continue;
      }
      final open = fenceOpen.firstMatch(line);
      if (open != null) {
        fence = open.group(1);
        fenceLanguage = open.group(2) ?? '';
        fenceLine = number;
        continue;
      }
      final h = heading.firstMatch(line);
      if (h != null) {
        headings.add(
          MarkdownHeading(
            h.group(1)!.length,
            (h.group(2) ?? '').trim(),
            number,
          ),
        );
      }
      final d = definition.firstMatch(line);
      if (d != null) {
        links.add(MarkdownLink(d.group(1)!, d.group(2)!, number));
        continue;
      }
      links.addAll(_inlineLinks(line, number));
    }
    if (fence != null) {
      // An unclosed fence runs to the end of the document.
      blocks.add(MarkdownCodeBlock(fenceLanguage, body.join('\n'), fenceLine));
    }
    return MarkdownOutline(headings, links, blocks);
  }

  static final _codeSpan = RegExp(r'(`+)(?:(?!\1).)+?\1');
  static final _inline = RegExp(
    r'(!?)\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*<?([^)\s>]*)>?(?:\s+"[^"]*")?\s*\)',
  );
  static final _auto = RegExp(r'<((?:https?|ftp|mailto):[^>\s]+)>');

  static List<MarkdownLink> _inlineLinks(String line, int number) {
    // Code spans hide what looks like a link.
    final text = line.replaceAllMapped(_codeSpan, (m) => ' ' * m[0]!.length);
    return [
      for (final m in _inline.allMatches(text))
        MarkdownLink(m[2]!, m[3]!, number, image: m[1] == '!'),
      for (final m in _auto.allMatches(text)) MarkdownLink('', m[1]!, number),
    ];
  }
}

/// The GitHub anchor of a heading [text], from its rendered text: a link
/// contributes its label, HTML comments and elements render as nothing (a
/// DocSpecs heading id `<!--[ID]-->`, an `<a id>`; `TomBean<T>` keeps its
/// `T`), HTML entities are
/// decoded; then lower case,
/// punctuation removed (`_` and `-` kept), each space a `-` (runs are not
/// collapsed: `A — B` is `a--b`).
String markdownAnchor(String text) =>
    _decodeEntities(
          text
              .replaceAllMapped(_headingLink, (m) => m[1]!)
              .replaceAll(_htmlComment, '')
              .replaceAll(_htmlTag, '')
              .trim(),
        )
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '')
        .replaceAll(' ', '-');

final _htmlComment = RegExp(r'<!--.*?-->');
// The HTML elements a heading carries (an anchor, inline formatting); a
// generic type argument (`TomBean<T>`) is text, and its letters stay.
final _htmlTag = RegExp(
  r'</?(?:a|span|br|img|sup|sub|b|i|em|strong|code|kbd|small|u|s|mark|div|p)'
  r'(?:\s[^>]*)?/?>',
  caseSensitive: false,
);
final _headingLink = RegExp(r'!?\[([^\]]*)\]\([^)]*\)');

String _decodeEntities(String text) => text
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');
