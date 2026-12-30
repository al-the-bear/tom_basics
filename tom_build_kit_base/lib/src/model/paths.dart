/// How the model writes and compares paths: relative to the root, with `/`
/// on every platform, compared as the platform's file system compares them.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// Paths of one root: [relative] turns any path (absolute or relative to the
/// root, with the platform's separator or `/`) into the root-relative form
/// with `/` (`''` for the root itself, null outside it); [key] is that form
/// as the platform compares paths (case-folded where the file system ignores
/// case).
class ModelPaths {
  /// [root] absolute. [caseSensitive] defaults to the platform's: false on
  /// Windows and macOS, whose default file systems ignore case. [context] is
  /// the platform's path style (tests pass `p.windows`).
  ModelPaths(String root, {bool? caseSensitive, p.Context? context})
    : _ctx = context ?? p.context,
      caseSensitive =
          caseSensitive ?? !(Platform.isWindows || Platform.isMacOS),
      root = (context ?? p.context).normalize(
        (context ?? p.context).absolute(root),
      );

  final p.Context _ctx;

  /// The root, absolute and normalized.
  final String root;

  /// Whether two paths differing only in case are different paths.
  final bool caseSensitive;

  /// [path] relative to [root] with `/`, `''` for the root itself, or null
  /// when it lies outside the root. A relative [path] is taken relative to
  /// the root.
  String? relative(String path) {
    final abs = absolute(path);
    if (key(abs) == key(root)) return '';
    final within = caseSensitive
        ? _ctx.isWithin(root, abs)
        : _ctx.isWithin(root.toLowerCase(), abs.toLowerCase());
    if (!within) return null;
    return _ctx.split(_ctx.relative(abs, from: root)).join('/');
  }

  /// [path] absolute and normalized; a relative one is resolved against the
  /// root (a root-relative path with `/` works on every platform).
  String absolute(String path) {
    final native = path.replaceAll('/', _ctx.separator);
    return _ctx.normalize(
      _ctx.isAbsolute(native) ? native : _ctx.join(root, native),
    );
  }

  /// The absolute path of root-relative [rel] (`/`-separated).
  String join(String rel) => rel.isEmpty
      ? root
      : _ctx.normalize(_ctx.joinAll([root, ...rel.split('/')]));

  /// [rel] as the platform compares it.
  String key(String rel) => caseSensitive ? rel : rel.toLowerCase();

  /// Whether root-relative [inner] is [outer] or lies below it.
  bool isAtOrBelow(String outer, String inner) {
    final o = key(outer);
    final i = key(inner);
    return o.isEmpty || i == o || i.startsWith('$o/');
  }
}
