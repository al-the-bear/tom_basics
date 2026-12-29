/// The `.gitignore` of a generated package: the build artifacts a generator
/// declares are ignored, the rest of the file is the package's own.
library;

/// The header [ensureGitignoreContent] writes above the globs it adds, unless
/// the caller names its own.
const String defaultGitignoreHeader =
    '# --- generated package build artifacts (managed) ---';

/// [existing] `.gitignore` content with every glob in [globs] ignored: the
/// missing ones are appended under [header] (written once). Idempotent — a
/// file that already ignores all of them is returned unchanged, and nothing
/// already in it is removed or reordered.
String ensureGitignoreContent(
  String existing,
  List<String> globs, {
  String header = defaultGitignoreHeader,
}) {
  final lines = existing.split('\n').map((l) => l.trim()).toSet();
  final missing = [
    for (final g in globs)
      if (!lines.contains(g.trim())) g,
  ];
  if (missing.isEmpty) {
    return existing;
  }
  final b = StringBuffer(existing);
  if (existing.isNotEmpty && !existing.endsWith('\n')) {
    b.writeln();
  }
  if (!existing.contains(header)) {
    if (existing.isNotEmpty) b.writeln();
    b.writeln(header);
  }
  for (final g in missing) {
    b.writeln(g);
  }
  return b.toString();
}
