/// The `bundle-native:` section of a `buildkit.yaml`: the native binaries
/// `buildkit :bundle-native` places inside a macOS application bundle (an
/// Xcode Run Script phase calls it), each copied from the binaries layer (the
/// tom_binaries clone) to its place in the bundle and, where it names an
/// identifier, signed ad hoc.
library;

import 'checks_config.dart' show ConfigProblem;

/// The section's key.
const bundleNativeKey = 'bundle-native';

/// A signing identifier: letters, digits, `.`, `_` and `-`.
const bundleIdentifierPattern = r'^[A-Za-z0-9._-]+$';

final _identifier = RegExp(bundleIdentifierPattern);

/// One file (or folder) placed in the bundle.
class BundleNativeFile {
  const BundleNativeFile({
    required this.from,
    required this.to,
    this.sign,
    this.optional = false,
    this.fresh = false,
  });

  /// The source, relative to the binaries layer; `{platform}` is the host's
  /// binaries platform (`darwin-arm64`). A trailing `/` copies a folder's
  /// contents.
  final String from;

  /// The destination folder, relative to the application bundle
  /// (`Contents/MacOS`).
  final String to;

  /// The identifier it is signed ad hoc with (`codesign --force --sign -`
  /// with `--identifier` this); null: copied unsigned.
  final String? sign;

  /// A missing source is skipped instead of failing the run.
  final bool optional;

  /// The destination folder is emptied before this entry is copied.
  final bool fresh;
}

/// The section.
class BundleNativeConfig {
  const BundleNativeConfig({
    required this.files,
    this.root,
    this.debug = false,
  });

  /// The files, in the order they are placed.
  final List<BundleNativeFile> files;

  /// The binaries layer, relative to the project, when neither
  /// `TOM_BINARIES_ROOT` nor `TOM_BINARY_PATH` names it; null: the
  /// workspace's repository of kind `binaries`.
  final String? root;

  /// Whether a Debug build bundles too (default: only Release and Profile;
  /// `TOM_BUNDLE_NATIVE_BINARIES` overrides either way).
  final bool debug;

  static BundleNativeConfig? read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return null;
    void problem(String key, String message) =>
        problems.add(ConfigProblem(file, key, message));
    if (raw is! Map) {
      problem(bundleNativeKey, 'not a mapping');
      return null;
    }
    var ok = true;
    for (final k in raw.keys) {
      if (!const {'root', 'debug', 'files'}.contains(k)) {
        problem(bundleNativeKey, 'unknown key `$k`');
        ok = false;
      }
    }
    if (raw['root'] != null && raw['root'] is! String) {
      problem('$bundleNativeKey.root', 'no path');
      ok = false;
    }
    if (raw['debug'] != null && raw['debug'] is! bool) {
      problem('$bundleNativeKey.debug', 'no boolean');
      ok = false;
    }
    final list = raw['files'];
    if (list is! List || list.isEmpty) {
      problem('$bundleNativeKey.files', 'no list of files');
      return null;
    }
    final files = <BundleNativeFile>[];
    for (var i = 0; i < list.length; i++) {
      final entry = _file(list[i], '$bundleNativeKey.files[$i]', problem);
      if (entry == null) {
        ok = false;
      } else {
        files.add(entry);
      }
    }
    if (!ok) return null;
    return BundleNativeConfig(
      files: files,
      root: raw['root'] as String?,
      debug: raw['debug'] as bool? ?? false,
    );
  }

  static BundleNativeFile? _file(
    Object? v,
    String key,
    void Function(String key, String message) problem,
  ) {
    if (v is! Map) {
      problem(key, 'not a mapping');
      return null;
    }
    final errors = [
      for (final k in v.keys)
        if (!const {'from', 'to', 'sign', 'optional', 'fresh'}.contains(k))
          'unknown key `$k`',
      if (v['from'] is! String || (v['from'] as String).isEmpty)
        '`from` is no path',
      if (v['to'] is! String) '`to` is no path',
      if (v['to'] is String &&
          ((v['to'] as String).startsWith('/') ||
              (v['to'] as String).split('/').contains('..')))
        '`to` leaves the bundle',
      if (v['sign'] != null &&
          (v['sign'] is! String || !_identifier.hasMatch(v['sign'] as String)))
        '`sign` is no identifier',
      for (final b in const ['optional', 'fresh'])
        if (v[b] != null && v[b] is! bool) '`$b` is no boolean',
    ];
    if (errors.isNotEmpty) {
      for (final e in errors) {
        problem(key, e);
      }
      return null;
    }
    return BundleNativeFile(
      from: v['from'] as String,
      to: v['to'] as String,
      sign: v['sign'] as String?,
      optional: v['optional'] as bool? ?? false,
      fresh: v['fresh'] as bool? ?? false,
    );
  }
}
