// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// What an installable external tool is: who publishes it, under which
/// terms, the version an application is tested with and what it does with a
/// newer one, and per platform where a copy is looked for and how it is
/// installed. Every install shows the publisher, the terms and what goes
/// where, and runs only after the user confirmed it (legal question L-3).
library;

import 'package:meta/meta.dart';

import 'install_route.dart';

/// The terms a tool is used and installed under: a licence or a publisher's
/// terms of use.
@immutable
final class TomInstallTerms {
  /// The terms [name], read at [url], with the [notice] the user is told
  /// before an install.
  const TomInstallTerms({
    required this.name,
    required this.url,
    required this.notice,
  });

  /// The terms' name, e.g. `MPL-2.0` or `Anthropic Commercial Terms`.
  final String name;

  /// Where the user reads them.
  final String url;

  /// What the user is told about them before an install, e.g. that the tool
  /// is not bundled with the application.
  final String notice;
}

/// What an application does with a version newer than the one it is tested
/// with.
enum TomNewerVersionRule {
  /// Uses it, telling the user it is untested (WF-12 (b) for LibreOffice).
  acceptWithNotice,

  /// Does not use it.
  refuse,
}

/// Where a detected version stands against an installable's tested version.
enum TomVersionStatus {
  /// Older than the tested version: not used.
  tooOld,

  /// The tested version.
  tested,

  /// Newer than the tested version, used with an *untested version* notice.
  newerUntested,

  /// Newer than the tested version, which the installable does not accept.
  newerRefused,
}

/// Compares two dotted version numbers (`26.8.3.1`, `22.12.0`) part by
/// part; a missing or non-numeric part counts as 0.
int compareToolVersions(String a, String b) {
  final pa = a.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pb = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  for (var i = 0; i < pa.length || i < pb.length; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// An external tool an application installs on the user's request.
///
/// [platforms] say per platform the version tested there (its
/// `minimumVersion`), where a copy is looked for and the install routes, in
/// the order offered. [problems] names what a descriptor lacks; a descriptor
/// with problems is not shipped (the package's tests check every one it
/// lists in `TomInstallables.all`).
@immutable
base class TomInstallable {
  const TomInstallable({
    required this.id,
    required this.name,
    required this.publisher,
    required this.terms,
    required this.version,
    required this.platforms,
    this.newerVersions = TomNewerVersionRule.acceptWithNotice,
    this.downloadPage,
  });

  /// A stable id, e.g. `libreoffice`.
  final String id;

  /// The tool's name, e.g. `LibreOffice`.
  final String name;

  /// Who publishes it, e.g. `The Document Foundation`.
  final String publisher;

  /// The terms it is used and installed under.
  final TomInstallTerms terms;

  /// The exact version the application is tested with (where a platform
  /// tests another, its spec's `minimumVersion` says so).
  final String version;

  /// What happens with a newer version than the tested one.
  final TomNewerVersionRule newerVersions;

  /// Each platform's description and routes.
  final Map<TomToolPlatform, TomToolPlatformSpec> platforms;

  /// The publisher's download page, for the by-hand route.
  final String? downloadPage;

  /// [platform]'s description.
  TomToolPlatformSpec spec(TomToolPlatform platform) => platforms[platform]!;

  /// The version tested on [platform]: the lowest one used.
  String minimumVersion(TomToolPlatform platform) =>
      platforms[platform]?.minimumVersion ?? version;

  /// Whether [detected] reaches [platform]'s tested version.
  bool meetsMinimum(String detected, TomToolPlatform platform) =>
      compareToolVersions(detected, minimumVersion(platform)) >= 0;

  /// Whether [detected] is usable on [platform]: tested, or newer and
  /// accepted.
  bool accepts(String detected, TomToolPlatform platform) =>
      switch (versionStatus(detected, platform)) {
        TomVersionStatus.tested || TomVersionStatus.newerUntested => true,
        TomVersionStatus.tooOld || TomVersionStatus.newerRefused => false,
      };

  /// Where [detected] stands against [platform]'s tested version.
  TomVersionStatus versionStatus(String detected, TomToolPlatform platform) {
    final c = compareToolVersions(detected, minimumVersion(platform));
    if (c < 0) return TomVersionStatus.tooOld;
    if (c == 0) return TomVersionStatus.tested;
    return newerVersions == TomNewerVersionRule.acceptWithNotice
        ? TomVersionStatus.newerUntested
        : TomVersionStatus.newerRefused;
  }

  /// The *untested version* notice for [detected] on [platform], or null
  /// when it is the tested version or not used at all (WF-12 (b)).
  String? untestedNotice(String detected, TomToolPlatform platform) =>
      versionStatus(detected, platform) == TomVersionStatus.newerUntested
      ? '$name $detected is newer than the tested '
            '${minimumVersion(platform)}: it is used, but it has not been '
            'tested with this app.'
      : null;

  /// [platform]'s install routes, in the order offered.
  List<TomInstallRoute> routes(TomToolPlatform platform) =>
      platforms[platform]?.routes ?? const [];

  /// The route [id], on any platform; `null` when there is none.
  TomInstallRoute? route(String id) {
    for (final s in platforms.values) {
      for (final r in s.routes) {
        if (r.id == id) return r;
      }
    }
    return null;
  }

  /// What the descriptor lacks to be shown to a user before an install:
  /// a publisher, terms with a name, a link and a notice, an exact version,
  /// and per platform a tested version and, for every runnable route, what
  /// it installs where. Empty when it is complete.
  List<String> get problems => [
    if (id.trim().isEmpty) 'no id',
    if (name.trim().isEmpty) '$id: no name',
    if (publisher.trim().isEmpty) '$id: no publisher',
    if (terms.name.trim().isEmpty) '$id: no terms',
    if (!terms.url.startsWith('https://')) '$id: no https link to the terms',
    if (terms.notice.trim().isEmpty) '$id: no terms notice',
    if (version.trim().isEmpty) '$id: no version',
    if (platforms.isEmpty) '$id: no platform',
    for (final spec in platforms.values) ...[
      if (spec.minimumVersion.trim().isEmpty)
        '$id: no tested version on ${spec.platform.name}',
      for (final route in spec.routes)
        if (route.runnable && (route.installs ?? '').trim().isEmpty)
          '$id: route ${route.id} does not say what it installs where',
    ],
  ];
}
