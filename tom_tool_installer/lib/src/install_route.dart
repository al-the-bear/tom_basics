// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// How a tool is installed, per platform: the routes (package managers,
/// managed downloads, by hand), how each gets its rights, the downloads they
/// fetch with their hash checks, and where a copy is looked for. Pure Dart,
/// no `dart:io`: descriptors (`TomInstallable`) carry them, `io.dart` runs
/// them.
library;

import 'package:meta/meta.dart';

/// A desktop platform a tool is described for.
enum TomToolPlatform {
  /// macOS.
  macos,

  /// Linux.
  linux,

  /// Windows.
  windows;

  /// The platform named as `Platform.operatingSystem` names it (`macos`,
  /// `linux`, `windows`); `null` for any other.
  static TomToolPlatform? fromName(String name) => switch (name) {
    'macos' => macos,
    'linux' => linux,
    'windows' => windows,
    _ => null,
  };

  /// The name shown to the user.
  String get label => switch (this) {
    macos => 'macOS',
    linux => 'Linux',
    windows => 'Windows',
  };
}

/// How a route gets the rights it needs.
enum TomInstallElevation {
  /// Runs as the user (Homebrew).
  none,

  /// Runs as the user; the installer it starts asks for the rights itself
  /// (winget's MSI raises the UAC prompt).
  installerRaises,

  /// Must be started from an elevated shell (Chocolatey: PowerShell run as
  /// administrator).
  elevatedShell,

  /// Each command runs through `pkexec`, which asks for the password
  /// (polkit) before it runs.
  pkexec;

  /// What the confirmation says about it.
  String get description => switch (this) {
    none => 'Runs as you; no administrator rights are asked for.',
    installerRaises =>
      'Runs as you; the installer asks for administrator rights '
          '(a Windows security prompt).',
    elevatedShell =>
      'Needs administrator rights: it must run in a PowerShell started '
          'as administrator.',
    pkexec =>
      'Needs administrator rights: the system asks for your password '
          '(pkexec) before each command.',
  };
}

/// What a route is.
enum TomInstallRouteKind {
  /// A package manager installs it.
  packageManager,

  /// The host downloads the publisher's archive (LibreOffice: TDF's), checks
  /// its hash, unpacks it and installs its packages ([TomManagedDownload]).
  managedDownload,

  /// The user downloads and installs it by hand from the download page.
  byHand,

  /// The application's own installer for the tool runs it (the Agent SDK
  /// server: `npm ci` from the shipped lockfile into the app's data folder);
  /// [TomInstallRoute.commands] show what it runs.
  ownInstaller,
}

/// A program a route needs, and how a host checks it is there: every one of
/// [executables] on `PATH` (`installRouteAvailability` in `io.dart`).
@immutable
final class TomPackageManager {
  /// A package manager from its parts.
  const TomPackageManager({
    required this.id,
    required this.name,
    required this.executables,
    this.homepage,
  });

  /// Its id, e.g. `brew`.
  final String id;

  /// Its name, e.g. `Homebrew`.
  final String name;

  /// The executables that must all be on `PATH` (without `.exe`).
  final List<String> executables;

  /// Where to get it, when it is missing.
  final String? homepage;
}

/// A hash a managed download is checked against.
@immutable
final class TomDownloadHashCheck {
  /// A hash check from its parts.
  const TomDownloadHashCheck({
    required this.urlTemplate,
    this.algorithm = 'sha256',
    this.format = '<hex digest>  <file name>',
  });

  /// The hash algorithm, `sha256`.
  final String algorithm;

  /// Where the published hash is, with `{version}` (e.g. `26.8.3`).
  final String urlTemplate;

  /// What the file holds: the first word is the hex digest.
  final String format;

  /// The hash file's URL for [version].
  String url(String version) => urlTemplate.replaceAll('{version}', version);

  /// The hex digest in a hash file's [text] (its first word, lower case);
  /// `null` when there is none.
  static String? digestIn(String text) {
    final m = RegExp(r'\b([0-9a-fA-F]{64})\b').firstMatch(text);
    return m?.group(1)!.toLowerCase();
  }
}

/// The publisher's archive a [TomInstallRouteKind.managedDownload] route
/// installs (LibreOffice: TDF's):
/// the host downloads [url], checks it against [hash], unpacks it into a
/// scratch folder, collects the files matching [packageGlob] (relative to
/// the scratch folder) and runs the route's commands with `{packages}`
/// replaced by them (one argument each).
@immutable
final class TomManagedDownload {
  /// A download from its parts.
  const TomManagedDownload({
    required this.urlTemplate,
    required this.hash,
    required this.packageGlob,
    required this.version,
    this.signatureUrlTemplate,
  });

  /// The archive, with `{version}`.
  final String urlTemplate;

  /// The hash it is checked against before anything is unpacked.
  final TomDownloadHashCheck hash;

  /// The release folder's version the templates are filled with (`26.8.3`).
  final String version;

  /// The packages in the unpacked archive, e.g.
  /// `LibreOffice_*_Linux_x86-64_deb/DEBS/*.deb`.
  final String packageGlob;

  /// TDF's detached GPG signature, with `{version}` (optional to check).
  final String? signatureUrlTemplate;

  /// The archive's URL for [version] (default [TomManagedDownload.version]).
  String url([String? version]) =>
      urlTemplate.replaceAll('{version}', version ?? this.version);

  /// The archive's file name.
  String fileName([String? version]) => url(version).split('/').last;

  /// The hash file's URL.
  String hashUrl([String? version]) => hash.url(version ?? this.version);

  /// The signature's URL, when there is one.
  String? signatureUrl([String? version]) =>
      signatureUrlTemplate?.replaceAll('{version}', version ?? this.version);
}

/// The placeholder in a managed download's commands that stands for the
/// unpacked packages (one argument each).
const kInstallPackagesPlaceholder = '{packages}';

/// One way to install the tool on one platform.
@immutable
final class TomInstallRoute {
  /// A route from its parts.
  const TomInstallRoute({
    required this.id,
    required this.label,
    required this.platform,
    required this.kind,
    this.commands = const [],
    this.elevation = TomInstallElevation.none,
    this.steps = const [],
    this.packageManager,
    this.versionOffered,
    this.download,
    this.url,
    this.installs,
  });

  /// Its id, e.g. `macos-brew-cask`.
  final String id;

  /// What the user reads, e.g. `Homebrew`.
  final String label;

  /// The platform it is for.
  final TomToolPlatform platform;

  /// What it is.
  final TomInstallRouteKind kind;

  /// The commands it runs, in order, each as its argument list; the next
  /// only when the one before exited 0. A managed download's carry
  /// [kInstallPackagesPlaceholder].
  final List<List<String>> commands;

  /// How it gets its rights.
  final TomInstallElevation elevation;

  /// The few things the user does or sees, in order.
  final List<String> steps;

  /// The package manager it needs (none for a by-hand route).
  final TomPackageManager? packageManager;

  /// The version of the tool it delivers (LibreOffice's routes: DPLD-3's
  /// table, 2026-11-19; the PPA's checked on an Ubuntu 24.04 install,
  /// 2026-11-24).
  final String? versionOffered;

  /// The archive a managed download installs.
  final TomManagedDownload? download;

  /// The page a by-hand route opens.
  final String? url;

  /// What it installs where, as the confirmation tells the user before it
  /// runs, e.g. *LibreOffice.app into /Applications*. Every runnable route
  /// says it (`TomInstallable.problems`).
  final String? installs;

  /// Whether the host runs it ([commands] or [download]).
  bool get runnable => kind != TomInstallRouteKind.byHand;

  /// The commands as one would type them, one per line.
  List<String> get commandLines => [
    for (final argv in commands) argv.map(_quote).join(' '),
  ];

  static String _quote(String arg) =>
      arg.isEmpty || arg.contains(RegExp(r'\s')) ? '"$arg"' : arg;

  /// [commands] with [kInstallPackagesPlaceholder] replaced by [packages].
  List<List<String>> commandsWith(List<String> packages) => [
    for (final argv in commands)
      [
        for (final arg in argv)
          if (arg == kInstallPackagesPlaceholder) ...packages else arg,
      ],
  ];

  @override
  String toString() => 'TomInstallRoute($id)';
}

/// What the tool is on one platform.
@immutable
final class TomToolPlatformSpec {
  /// A platform's description from its parts.
  const TomToolPlatformSpec({
    required this.platform,
    required this.minimumVersion,
    this.searchLocations = const {},
    this.programFiles = const [],
    this.programFolder = '',
    this.routes = const [],
    this.warnings = const [],
    this.registryKeys = const [],
  });

  /// The platform.
  final TomToolPlatform platform;

  /// The lowest version that counts as `found`.
  final String minimumVersion;

  /// Where a copy is looked for, by detection's `source` name, in order;
  /// `~` is the home folder and a `*` in a segment matches within it.
  /// macOS: installation folders holding `LibreOffice.app`; Linux and
  /// Windows: program folders.
  final Map<String, List<String>> searchLocations;

  /// The files a program folder (macOS: a bundle) must hold to count as an
  /// installation of the tool (LibreOffice: the leftover folder seen on
  /// Windows does not).
  final List<String> programFiles;

  /// Where the program folder of the official build is, e.g.
  /// `/opt/libreoffice<x.y>/program`.
  final String programFolder;

  /// The install routes, in the order offered (the by-hand route last).
  final List<TomInstallRoute> routes;

  /// What the user should know on this platform.
  final List<String> warnings;

  /// Registry keys whose string values name a program folder (Windows):
  /// TDF's installer writes `UNO\InstallPath` (its default value and
  /// `LibreOffice <x.y>`, e.g. `C:\Program Files\LibreOffice\program`) and
  /// removes it on uninstall, so a leftover folder leaves no entry. The
  /// detector reads them with `reg query` and checks each folder as it
  /// checks [searchLocations].
  final List<String> registryKeys;

  /// Every folder pattern of [searchLocations], in order.
  List<String> get allSearchLocations => [
    for (final folders in searchLocations.values) ...folders,
  ];
}
