import 'package:tom_aibuild_base/scripting.dart';

/// Every relative Markdown link of the project's documents names a file of
/// the project (a heavier rule: it reads every document).
void check(CheckContext c) {
  final link = RegExp(r'\]\(([^)#\s]+)\)');
  final files = c.files('**');
  final known = files.toSet();
  for (final f in c.files('**.md')) {
    final dir = f.contains('/') ? f.substring(0, f.lastIndexOf('/') + 1) : '';
    for (final m in link.allMatches(c.text(f) ?? '')) {
      final target = m.group(1)!;
      if (target.contains(':') ||
          target.startsWith('/') ||
          target.startsWith('..')) {
        continue;
      }
      if (!known.contains('$dir$target') &&
          !known.any((k) => k.startsWith('$dir$target/'))) {
        c.finding('bench.links.dead', '$f links $target', file: f);
      }
    }
  }
}
