/// tom_binaries keeps only origin's newest commit on disk (al_the_bear
/// diskcare3): what its clones take. No dependencies, so `wssetup` uses it
/// as well as the skills.
library;

/// The depth a clone of tom_binaries takes: the newest commit only.
const binariesCloneDepth = 1;

/// `tom_binaries_depth_url`: the URL a depth-limited clone or fetch takes.
/// git ignores `--depth` for a plain local path (it copies or links the whole
/// object store), so a local origin - a fixture's bare repository - is given
/// as `file://`.
String binariesDepthUrl(String url) {
  if (url.startsWith('/')) return 'file://$url';
  if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(url)) {
    return 'file:///${url.replaceAll(r'\', '/')}';
  }
  return url;
}
