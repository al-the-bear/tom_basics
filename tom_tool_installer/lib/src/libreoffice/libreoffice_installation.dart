// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// What LibreOffice detection answers: [LibreOfficeInstallation]. Pure Dart;
/// the detector itself (`dart:io`) is `TomLibreOfficeDetector` in `io.dart`.
library;

import 'package:meta/meta.dart';

/// The minimum LibreOffice version on macOS and Windows (DPLD-1): the
/// version installed on mbp, the one the prototype is tested against. Linux's
/// is `kLibreOfficeMinimumVersionLinux` (DPLD-4); each platform's is in
/// `TomLibreOfficeTool.standard`.
const kLibreOfficeMinimumVersion = '26.8.3.1';

/// LibreOffice's download page, shown with `missing` and `tooOld`.
const kLibreOfficeDownloadUrl = 'https://www.libreoffice.org/download/';

/// The state of a LibreOffice copy, or of the search for one.
enum LibreOfficeState {
  /// Usable, at or above the minimum version.
  found,

  /// No copy anywhere (or none at the path the user set).
  missing,

  /// A copy below the minimum version.
  tooOld,

  /// The bundle is incomplete, its library is missing or of another
  /// architecture, its signature fails, or the version cross-check fails.
  damaged,

  /// The bundle carries `com.apple.quarantine` and has not been opened yet,
  /// so Gatekeeper would block the helper loading its libraries.
  quarantined,
}

/// Why a LibreOffice copy is not usable, as a closed code: whoever shows it
/// words it from the code and [LibreOfficeInstallation.reasonParams]
/// (`tom_tool_installer_ui` has an entry per code). The parameters each code
/// carries are named on it.
enum LibreOfficeReason {
  /// No `LibreOffice.app` in the installation folders or Spotlight (macOS).
  noBundleFound,

  /// No program folder in the searched places, the registry (Windows) or on
  /// `PATH` (Linux, Windows). `folders`: the searched patterns, joined with
  /// `, `; `registry`: whether the registry was searched.
  noProgramFolderFound,

  /// Nothing at the path checked. `path`.
  nothingAtPath,

  /// The bundle has no `Contents/Info.plist`. `path`: the bundle.
  infoPlistMissing,

  /// `Info.plist` has no `CFBundleShortVersionString`. `path`: the bundle.
  noVersion,

  /// The bundle's identifier is no LibreOffice's. `path`: the bundle;
  /// `identifier`.
  notLibreOffice,

  /// The bundle lacks some of its parts. `path`: the bundle; `missing`: the
  /// parts, joined with `, `.
  incomplete,

  /// The folder holds no LibreOffice program files (a leftover). `path`: the
  /// program folder; `missing`: the files, joined with `, `.
  notProgramFolder,

  /// An Intel build on an Apple Silicon Mac.
  intelOnAppleSilicon,

  /// The library is built for other architectures. `architectures`: those
  /// it is built for, joined with `, `; `machine`: this Mac's.
  wrongArchitecture,

  /// `codesign --verify` failed. `output`: its output.
  codesignFailed,

  /// `soffice --version` did not answer in time. `seconds`: the timeout.
  versionTimedOut,

  /// `soffice --version` failed. `exitCode`; `output`.
  versionFailed,

  /// `soffice --version` reported no version. `output`.
  noReportedVersion,

  /// `soffice --version` reports another version than the bundle's
  /// `Info.plist` (macOS) or `program/version.ini` (Windows). `reported`;
  /// `expected`; `source`: `Info.plist` or `version.ini`; `output`.
  versionMismatch,
}

/// One answer of detection: a copy (or none) and its state.
@immutable
final class LibreOfficeInstallation {
  /// An answer from its parts.
  const LibreOfficeInstallation({
    required this.state,
    this.bundlePath,
    this.version,
    this.bundleId,
    this.reason,
    this.reasonCode,
    this.reasonParams = const {},
    this.source = '',
    this.programFolder,
    this.sofficeExecutable,
    this.minimumVersion,
  });

  /// The state.
  final LibreOfficeState state;

  /// The application bundle (`…/LibreOffice.app`; on Linux and Windows the
  /// installation folder above `program`), or `null` when none.
  final String? bundlePath;

  /// `CFBundleShortVersionString`, e.g. `26.8.3.1`.
  final String? version;

  /// `CFBundleIdentifier`, e.g. `org.libreoffice.script`.
  final String? bundleId;

  /// Why the copy is not usable, as the developer's English message for
  /// logs and diagnostics (with the failing check's output): not for the
  /// user. The user reads [reasonCode] with [reasonParams], worded where it
  /// is shown.
  final String? reason;

  /// Why the copy is not usable, as a closed code; `null` when the state says
  /// it all (found, too old, quarantined) or an older caller set only
  /// [reason].
  final LibreOfficeReason? reasonCode;

  /// The values the wording of [reasonCode] takes (named on each
  /// [LibreOfficeReason]): paths, versions, a check's output.
  final Map<String, Object?> reasonParams;

  /// Where it was found: `setting`, `applications`, `home`, `spotlight`,
  /// `path`, `homebrew`, `macports`; on Linux `tdf`, `distribution`; on
  /// Windows `programFiles`.
  final String source;

  /// The program folder, when it is not the macOS bundle's
  /// `Contents/Frameworks` (Linux: `/opt/libreoffice26.8/program`).
  final String? programFolder;

  /// `soffice`, when it is not the macOS bundle's `Contents/MacOS/soffice`.
  final String? sofficeExecutable;

  /// The platform's minimum version detection compared with (set on
  /// `tooOld`); `null` means [kLibreOfficeMinimumVersion].
  final String? minimumVersion;

  /// Whether the user's path setting names something that is no usable
  /// LibreOffice (nothing there, or not a LibreOffice): the install help's
  /// *unusable path*.
  bool get isUnusableSetting =>
      source == 'setting' &&
      (state == LibreOfficeState.missing || state == LibreOfficeState.damaged);

  /// Whether the helper can be started with it.
  bool get isUsable => state == LibreOfficeState.found;

  /// The program folder handed to the helper (`lok_init_2`'s install path):
  /// `Contents/Frameworks`, holding `libmergedlo.dylib`.
  /// On Linux and Windows [programFolder].
  String? get programPath =>
      programFolder ??
      (bundlePath == null ? null : '$bundlePath/Contents/Frameworks');

  /// `Contents/MacOS/soffice`; on Linux and Windows [sofficeExecutable].
  String? get sofficePath =>
      sofficeExecutable ??
      (bundlePath == null ? null : '$bundlePath/Contents/MacOS/soffice');

  @override
  bool operator ==(Object other) =>
      other is LibreOfficeInstallation &&
      other.state == state &&
      other.bundlePath == bundlePath &&
      other.version == version &&
      other.reason == reason &&
      other.reasonCode == reasonCode &&
      _sameParams(other.reasonParams, reasonParams) &&
      other.programFolder == programFolder;

  @override
  int get hashCode => Object.hash(
    state,
    bundlePath,
    version,
    reason,
    reasonCode,
    Object.hashAllUnordered(
      reasonParams.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    programFolder,
  );

  static bool _sameParams(Map<String, Object?> a, Map<String, Object?> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (!b.containsKey(key) || b[key] != value) return false;
    }
    return true;
  }

  @override
  String toString() =>
      'LibreOfficeInstallation(${state.name}'
      '${bundlePath == null ? '' : ', $bundlePath'}'
      '${version == null ? '' : ', $version'}'
      '${reasonCode == null ? '' : ', ${reasonCode!.name}'}'
      '${reason == null ? '' : ', $reason'})';
}

/// What detection's state says, in English, for logs (the user's wording is
/// `tom_tool_installer_ui`'s and `tom_office_editor`'s).
String libreOfficeStateMessage(LibreOfficeInstallation installation) =>
    switch (installation.state) {
      LibreOfficeState.found =>
        'LibreOffice ${installation.version ?? ''} is ready.',
      LibreOfficeState.missing => 'LibreOffice is not installed.',
      LibreOfficeState.tooOld =>
        'LibreOffice ${installation.version ?? '?'} is older than '
            '${installation.minimumVersion ?? kLibreOfficeMinimumVersion}.',
      LibreOfficeState.damaged =>
        'LibreOffice at ${installation.bundlePath ?? '?'} cannot be used.',
      LibreOfficeState.quarantined =>
        'LibreOffice has not been opened yet. Open it once from Finder to '
            'confirm it.',
    };
