/// A Markdown document of the workspace with its DocSpecs header.
library;

import 'dart:io';

/// The schema a DocSpecs document declares on its first line:
/// `<!-- docspec: <id>/<version> -->`.
class DocSpecHeader {
  const DocSpecHeader(this.id, this.version);

  final String id;
  final String version;

  @override
  String toString() => '$id/$version';
}

final _docspecLine = RegExp(
  r'^\s*<!--\s*docspec:\s*([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)\s*-->',
);

/// The [DocSpecHeader] the first line of [text] declares, or null.
DocSpecHeader? docSpecHeaderOf(String firstLine) {
  final m = _docspecLine.firstMatch(firstLine);
  return m == null ? null : DocSpecHeader(m.group(1)!, m.group(2)!);
}

/// A Markdown document. Its header is read on first use, its first line
/// only.
class MarkdownDocument {
  MarkdownDocument({required this.path, required this.absolutePath});

  /// Relative to the root, with `/`.
  final String path;

  final String absolutePath;

  DocSpecHeader? _header;
  bool _read = false;

  /// The DocSpecs schema the document declares, or null (also when it
  /// cannot be read).
  DocSpecHeader? get docspec {
    if (_read) return _header;
    _read = true;
    return _header = _firstLineHeader(File(absolutePath));
  }

  static DocSpecHeader? _firstLineHeader(File file) {
    try {
      final raf = file.openSync();
      try {
        final bytes = raf.readSync(512);
        final text = String.fromCharCodes(bytes);
        final end = text.indexOf('\n');
        return docSpecHeaderOf(end < 0 ? text : text.substring(0, end));
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }
}
