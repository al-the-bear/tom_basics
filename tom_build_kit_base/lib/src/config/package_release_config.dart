/// Packaging and releases: the `package:` section of a project's
/// `buildkit.yaml` (`buildkit :package`: a VS Code extension per platform, a
/// Debian package, an MSIX package, a signed and notarised macOS app) and the
/// `release:` entries of a `buildkit_master.yaml` — its top level for the
/// repository holding it, a `scopes:` entry for that repository
/// (`buildkit :release --kind snapshot|apt|vsix|website`).
library;

import 'checks_config.dart' show ConfigProblem;
import 'project_tools.dart' show toolNamePattern;

/// The keys of the sections.
const packageKey = 'package';
const releaseKey = 'release';

/// The kinds of a package and of a release entry.
const packageKinds = ['vsix', 'deb', 'msix', 'macos'];
const releaseKinds = ['snapshot', 'apt', 'vsix', 'website'];

/// A file or folder copied into a package: [from] relative to the project,
/// [to] relative to the package's root; both may hold `{platform}` (a VSIX
/// target) or `{arch}` (a Debian or MSIX architecture).
class PackageCopy {
  const PackageCopy(this.from, this.to);

  final String from;
  final String to;

  static List<PackageCopy> _read(Object? raw, List<String> errors, String key) {
    if (raw == null) return const [];
    if (raw is! List) {
      errors.add('`$key` is no list');
      return const [];
    }
    final out = <PackageCopy>[];
    for (final e in raw) {
      if (e is Map && e['from'] is String && e['to'] is String) {
        out.add(PackageCopy(e['from'] as String, e['to'] as String));
      } else {
        errors.add('`$key` entries are {from, to}');
      }
    }
    return out;
  }
}

/// `package: vsix:` — a VS Code extension, one VSIX per target platform.
class VsixPackage {
  const VsixPackage({
    this.platforms = const [],
    this.prepare = const [],
    this.binaries = const [],
    this.output = defaultOutput,
    this.reinstallMarker,
  });

  static const defaultOutput = 'build/vsix/{name}-{platform}.vsix';

  /// `vsce package --target` platforms (`darwin-arm64`, `linux-x64`,
  /// `win32-x64`); empty: one VSIX without a target.
  final List<String> platforms;

  /// Shell commands run first in the project folder (`npm install`, `npm
  /// run compile`).
  final List<String> prepare;

  /// What one platform's VSIX carries besides the extension: copied in
  /// before it is packed, removed again after.
  final List<PackageCopy> binaries;

  /// The VSIX file, relative to the project (`{name}`, `{version}`,
  /// `{platform}`).
  final String output;

  /// The file `--reinstall-for-testing` writes the time into before the
  /// install (the extension reads it after the reload); null: none.
  final String? reinstallMarker;
}

/// `package: deb:` — a Debian package per architecture.
class DebPackage {
  const DebPackage({
    required this.name,
    required this.maintainer,
    required this.description,
    this.version,
    this.architectures = const ['amd64'],
    this.depends = const [],
    this.section = 'utils',
    this.priority = 'optional',
    this.files = const [],
    this.output = 'build/deb',
    this.container,
  });

  final String name;

  /// Default: the version of the project's `pubspec.yaml` or `package.json`.
  final String? version;
  final String maintainer;
  final String description;
  final List<String> architectures;
  final List<String> depends;
  final String section;
  final String priority;

  /// The package's files: `to` is the path on the installed system.
  final List<PackageCopy> files;

  /// The folder the `.deb` files go to, relative to the project.
  final String output;

  /// A Docker image `dpkg-deb` runs in when it is not on the PATH (macOS).
  final String? container;
}

/// `package: msix:` — a Windows MSIX package, signed with `--sign`.
class MsixPackage {
  const MsixPackage({
    required this.identity,
    required this.publisher,
    required this.displayName,
    required this.executable,
    this.version,
    this.architecture = 'x64',
    this.files = const [],
    this.output = 'build/msix',
    this.certificate,
  });

  /// The package identity name (`AlTheBear.TomSecretsManager`).
  final String identity;

  /// The publisher, as the signing certificate's subject (`CN=...`).
  final String publisher;
  final String displayName;

  /// The executable, relative to the package root.
  final String executable;

  /// Four parts (`1.2.3.0`); default the project's version with `.0`.
  final String? version;
  final String architecture;
  final List<PackageCopy> files;
  final String output;

  /// The `.pfx` signing certificate; its password comes from the
  /// environment variable `TOM_MSIX_CERT_PASSWORD`.
  final String? certificate;
}

/// `package: macos:` — a macOS app zipped for download; with `--sign`
/// signed (hardened runtime), notarised and stapled first.
class MacosPackage {
  const MacosPackage({
    required this.app,
    this.identity,
    this.entitlements,
    this.notarizeProfile,
    this.output,
  });

  /// The `.app` bundle, relative to the project.
  final String app;

  /// The Developer ID Application identity `--sign` signs with.
  final String? identity;
  final String? entitlements;

  /// The `xcrun notarytool` keychain profile; null: not notarised.
  final String? notarizeProfile;

  /// The zip, relative to the project; default beside the app.
  final String? output;
}

/// A project's `package:` section.
class PackageConfig {
  const PackageConfig({this.vsix, this.deb, this.msix, this.macos});

  final VsixPackage? vsix;
  final DebPackage? deb;
  final MsixPackage? msix;
  final MacosPackage? macos;

  /// The kinds it declares, in [packageKinds] order.
  List<String> get kinds => [
    if (vsix != null) 'vsix',
    if (deb != null) 'deb',
    if (msix != null) 'msix',
    if (macos != null) 'macos',
  ];

  static PackageConfig? read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return null;
    if (raw is! Map) {
      problems.add(ConfigProblem(file, packageKey, 'not a mapping'));
      return null;
    }
    T? kind<T>(
      String key,
      T Function(Map<dynamic, dynamic>, List<String>) build,
    ) {
      final v = raw[key];
      if (v == null) return null;
      final errors = <String>[];
      if (v is! Map) {
        errors.add('not a mapping');
      }
      final built = v is Map ? build(v, errors) : null;
      for (final e in errors) {
        problems.add(ConfigProblem(file, '$packageKey.$key', e));
      }
      return errors.isEmpty ? built : null;
    }

    for (final k in raw.keys) {
      if (!packageKinds.contains(k)) {
        problems.add(
          ConfigProblem(
            file,
            packageKey,
            'unknown kind `$k` (${packageKinds.join(', ')})',
          ),
        );
      }
    }
    return PackageConfig(
      vsix: kind('vsix', (v, errors) {
        errors.addAll(
          _unknown(v, const {
            'platforms',
            'prepare',
            'binaries',
            'output',
            'reinstall-marker',
          }),
        );
        errors.addAll(_lists(v, const ['platforms', 'prepare']));
        return VsixPackage(
          platforms: _strings(v['platforms']),
          prepare: _strings(v['prepare']),
          binaries: PackageCopy._read(v['binaries'], errors, 'binaries'),
          output: v['output']?.toString() ?? VsixPackage.defaultOutput,
          reinstallMarker: v['reinstall-marker']?.toString(),
        );
      }),
      deb: kind('deb', (v, errors) {
        errors.addAll(
          _unknown(v, const {
            'name',
            'version',
            'maintainer',
            'description',
            'architectures',
            'depends',
            'section',
            'priority',
            'files',
            'output',
            'container',
          }),
        );
        errors.addAll(
          _required(v, const ['name', 'maintainer', 'description']),
        );
        errors.addAll(_lists(v, const ['architectures', 'depends']));
        return DebPackage(
          name: '${v['name']}',
          version: v['version']?.toString(),
          maintainer: '${v['maintainer']}',
          description: '${v['description']}',
          architectures: v['architectures'] == null
              ? const ['amd64']
              : _strings(v['architectures']),
          depends: _strings(v['depends']),
          section: v['section']?.toString() ?? 'utils',
          priority: v['priority']?.toString() ?? 'optional',
          files: PackageCopy._read(v['files'], errors, 'files'),
          output: v['output']?.toString() ?? 'build/deb',
          container: v['container']?.toString(),
        );
      }),
      msix: kind('msix', (v, errors) {
        errors.addAll(
          _unknown(v, const {
            'identity',
            'publisher',
            'display-name',
            'executable',
            'version',
            'architecture',
            'files',
            'output',
            'certificate',
          }),
        );
        errors.addAll(
          _required(v, const [
            'identity',
            'publisher',
            'display-name',
            'executable',
          ]),
        );
        return MsixPackage(
          identity: '${v['identity']}',
          publisher: '${v['publisher']}',
          displayName: '${v['display-name']}',
          executable: '${v['executable']}',
          version: v['version']?.toString(),
          architecture: v['architecture']?.toString() ?? 'x64',
          files: PackageCopy._read(v['files'], errors, 'files'),
          output: v['output']?.toString() ?? 'build/msix',
          certificate: v['certificate']?.toString(),
        );
      }),
      macos: kind('macos', (v, errors) {
        errors.addAll(
          _unknown(v, const {
            'app',
            'identity',
            'entitlements',
            'notarize-profile',
            'output',
          }),
        );
        errors.addAll(_required(v, const ['app']));
        return MacosPackage(
          app: '${v['app']}',
          identity: v['identity']?.toString(),
          entitlements: v['entitlements']?.toString(),
          notarizeProfile: v['notarize-profile']?.toString(),
          output: v['output']?.toString(),
        );
      }),
    );
  }
}

/// One `release:` entry: what a release of the repository publishes, by
/// kind. Paths are relative to the repository's folder.
class ReleaseEntry {
  const ReleaseEntry({
    required this.name,
    required this.kind,
    this.description = '',
    this.source,
    this.workspace,
    this.url,
    this.clone,
    this.branch = 'main',
    this.allow,
    this.suites = const [],
    this.architectures = const ['amd64', 'arm64'],
    this.origin,
    this.key,
    this.keyName,
    this.gnupg,
    this.debs = const [],
    this.extraFiles = const [],
    this.repository,
    this.tag,
    this.title,
    this.files = const [],
    this.versionTag,
    this.versionFile,
    this.build = const [],
    this.test = const [],
    this.dir,
    this.keep = const [],
  });

  final String name;

  /// One of [releaseKinds].
  final String kind;

  /// What the release is; in an apt entry the Description of each suite,
  /// `{suite}` replaced by the suite's name ([suiteDescription]).
  final String description;

  /// [description] for [suite] (`{suite}` replaced), else [fallback] when
  /// the description is empty.
  String suiteDescription(String suite, {required String fallback}) =>
      description.isEmpty ? fallback : description.replaceAll('{suite}', suite);

  // snapshot: a repository's tree (source, url) or a workspace (workspace).

  /// The repository whose committed tree is published, relative to the
  /// folder; default the folder's own repository.
  final String? source;

  /// A workspace folder published as one release (tom_release): its name,
  /// or `root`.
  final String? workspace;

  /// The target repository's URL (snapshot, apt, website).
  final String? url;

  /// The target's clone, relative to the folder (apt, website); default a
  /// scratch clone of [url].
  final String? clone;
  final String branch;

  /// gitleaks findings whose matched text matches this regular expression
  /// are known false positives (snapshot).
  final String? allow;

  // apt: Debian packages into an APT repository through reprepro.
  final List<String> suites;
  final List<String> architectures;

  /// The repository's Origin and Label.
  final String? origin;

  /// The signing key's fingerprint and the GnuPG home holding it.
  final String? key;
  final String? gnupg;

  /// The base name of the exported public key files (`<keyName>.gpg`,
  /// `.asc`); null: the origin.
  final String? keyName;

  /// The `.deb` files, globs relative to the folder; `{version}` is the
  /// version of [versionFile].
  final List<String> debs;

  /// Files copied into the target besides what the release writes.
  final List<PackageCopy> extraFiles;

  // vsix: assets of a GitHub release.

  /// `owner/name` of the GitHub repository holding the release.
  final String? repository;
  final String? tag;
  final String? title;

  /// The assets, globs relative to the folder.
  final List<String> files;

  /// A second release named per version (`vscode-extension-v{version}`).
  final String? versionTag;

  /// Where `{version}` comes from (`package.json`, `pubspec.yaml`): a vsix
  /// entry's `version-tag:`, an apt entry's `debs:`.
  final String? versionFile;

  // website: build, test, then the built tree pushed.
  final List<String> build;
  final List<String> test;

  /// The built tree, relative to the folder.
  final String? dir;

  /// Files of the target kept although the tree does not hold them
  /// (`CNAME`).
  final List<String> keep;

  /// Reads the `release:` entries at [key] of [file].
  static Map<String, ReleaseEntry> read(
    Object? raw, {
    required String file,
    required String key,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return const {};
    if (raw is! Map) {
      problems.add(ConfigProblem(file, key, 'not a mapping'));
      return const {};
    }
    final name = RegExp(toolNamePattern);
    final out = <String, ReleaseEntry>{};
    for (final e in raw.entries) {
      final at = '$key.${e.key}';
      final v = e.value;
      final errors = <String>[];
      if (!name.hasMatch('${e.key}')) {
        errors.add('not a name (lower case, digits, - and _)');
      } else if (v is! Map) {
        errors.add('not a mapping');
      } else {
        errors.addAll(_releaseErrors(v));
      }
      if (errors.isNotEmpty) {
        for (final m in errors) {
          problems.add(ConfigProblem(file, at, m));
        }
        continue;
      }
      final m = v as Map;
      final copyErrors = <String>[];
      out['${e.key}'] = ReleaseEntry(
        name: '${e.key}',
        kind: '${m['kind']}',
        description: m['description']?.toString() ?? '',
        source: m['source']?.toString(),
        workspace: m['workspace']?.toString(),
        url: m['url']?.toString(),
        clone: m['clone']?.toString(),
        branch: m['branch']?.toString() ?? 'main',
        allow: m['allow']?.toString(),
        suites: _strings(m['suites']),
        architectures: m['architectures'] == null
            ? const ['amd64', 'arm64']
            : _strings(m['architectures']),
        origin: m['origin']?.toString(),
        key: m['key']?.toString(),
        keyName: m['key-name']?.toString(),
        gnupg: m['gnupg']?.toString(),
        debs: _strings(m['debs']),
        extraFiles: PackageCopy._read(
          m['extra-files'],
          copyErrors,
          'extra-files',
        ),
        repository: m['repository']?.toString(),
        tag: m['tag']?.toString(),
        title: m['title']?.toString(),
        files: _strings(m['files']),
        versionTag: m['version-tag']?.toString(),
        versionFile: m['version-file']?.toString(),
        build: _strings(m['build']),
        test: _strings(m['test']),
        dir: m['dir']?.toString(),
        keep: _strings(m['keep']),
      );
      for (final c in copyErrors) {
        problems.add(ConfigProblem(file, at, c));
      }
    }
    return out;
  }

  static const _byKind = {
    'snapshot': {'source', 'workspace', 'url', 'branch', 'allow'},
    'apt': {
      'url',
      'clone',
      'branch',
      'suites',
      'architectures',
      'origin',
      'key',
      'key-name',
      'gnupg',
      'debs',
      'version-file',
      'extra-files',
    },
    'vsix': {
      'repository',
      'tag',
      'title',
      'files',
      'version-tag',
      'version-file',
    },
    'website': {'build', 'test', 'dir', 'url', 'clone', 'branch', 'keep'},
  };

  static List<String> _releaseErrors(Map<dynamic, dynamic> v) {
    final kind = v['kind'];
    if (!releaseKinds.contains(kind)) {
      return ['`kind` is none of ${releaseKinds.join(', ')}'];
    }
    final allowed = {'kind', 'description', ..._byKind[kind]!};
    return [
      for (final k in v.keys)
        if (!allowed.contains(k)) '`$k` is no key of a $kind release',
      ..._lists(v, const [
        'suites',
        'architectures',
        'debs',
        'files',
        'build',
        'test',
        'keep',
      ]),
      ...switch (kind) {
        'snapshot' => [
          if ((v['workspace'] == null) == (v['url'] == null))
            'a snapshot names either `workspace` or `url`',
          if (v['workspace'] != null && v['source'] != null)
            '`source` goes with `url`, not `workspace`',
        ],
        'apt' => _required(v, const ['url', 'suites', 'key', 'debs']),
        'vsix' => _required(v, const ['repository', 'tag', 'files']),
        _ => _required(v, const ['dir', 'url']),
      },
    ];
  }
}

List<String> _unknown(Map<dynamic, dynamic> v, Set<String> known) => [
  for (final k in v.keys)
    if (!known.contains(k)) 'unknown key `$k`',
];

List<String> _required(Map<dynamic, dynamic> v, List<String> keys) => [
  for (final k in keys)
    if (v[k] == null ||
        (v[k] is String && (v[k] as String).isEmpty) ||
        (v[k] is List && (v[k] as List).isEmpty))
      '`$k` is missing',
];

List<String> _lists(Map<dynamic, dynamic> v, List<String> keys) => [
  for (final k in keys)
    if (v[k] != null && v[k] is! List) '`$k` is no list',
];

List<String> _strings(Object? v) => [
  for (final x in v is List ? v : const <Object?>[]) '$x',
];
