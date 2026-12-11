// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The LibreOffice descriptor (`part-libreoffice-detection`, *Reuse by the
/// guided install*; DPLD-3, DPLD-4): per platform the tested version, where a
/// copy is looked for, the warnings, and the install routes the install help
/// offers. Pure Dart: the detector (`io.dart`) and the install help read it;
/// a host runs the routes.
library;

import 'package:meta/meta.dart';

import '../install_route.dart';
import '../installable.dart';
import 'libreoffice_installation.dart';

/// The LibreOffice descriptor: a [TomInstallable] with the download page
/// as its by-hand route. [TomLibreOfficeTool.standard] is LibreOffice's.
@immutable
final class TomLibreOfficeTool extends TomInstallable {
  /// A descriptor from its parts.
  const TomLibreOfficeTool({
    required super.name,
    required String super.downloadPage,
    required super.terms,
    required super.platforms,
    super.id = 'libreoffice',
    super.publisher = 'The Document Foundation',
    super.version = kLibreOfficeMinimumVersion,
    super.newerVersions = TomNewerVersionRule.acceptWithNotice,
  });

  /// The official download page: the by-hand route.
  @override
  String get downloadPage => super.downloadPage!;

  /// What the user is told about the licence.
  String get licenceNotice => terms.notice;

  /// LibreOffice (DPLD-1, DPLD-3, DPLD-4; versions checked 2026-11-19).
  static const standard = TomLibreOfficeTool(
    name: 'LibreOffice',
    downloadPage: kLibreOfficeDownloadPage,
    terms: TomInstallTerms(
      name: 'MPL-2.0',
      url: 'https://www.libreoffice.org/about-us/licenses/',
      notice:
          'LibreOffice is free software of The Document Foundation '
          '(MPL-2.0). It is not bundled with this app: you install it.',
    ),
    platforms: {
      TomToolPlatform.macos: TomToolPlatformSpec(
        platform: TomToolPlatform.macos,
        minimumVersion: kLibreOfficeMinimumVersion,
        searchLocations: {
          'applications': ['/Applications'],
          'home': ['~/Applications'],
          'homebrew': [
            '/opt/homebrew/Caskroom/libreoffice',
            '/usr/local/Caskroom/libreoffice',
          ],
          'macports': ['/opt/local/Applications', '/Applications/MacPorts'],
        },
        programFiles: [
          'Contents/Frameworks/libmergedlo.dylib',
          'Contents/MacOS/soffice',
          'Contents/Resources',
        ],
        programFolder: '/Applications/LibreOffice.app/Contents/Frameworks',
        routes: [
          TomInstallRoute(
            id: 'macos-brew-cask',
            installs: 'LibreOffice.app into /Applications, through Homebrew\'s libreoffice cask',
            label: 'Homebrew',
            platform: TomToolPlatform.macos,
            kind: TomInstallRouteKind.packageManager,
            commands: [
              ['brew', 'install', '--cask', 'libreoffice'],
            ],
            elevation: TomInstallElevation.none,
            packageManager: _homebrew,
            versionOffered: '26.8.3',
            steps: [
              'Homebrew downloads TDF\'s LibreOffice disk image and copies '
                  'LibreOffice.app into /Applications.',
              'Open LibreOffice once from Finder, so that macOS confirms it.',
              'Then choose Check again.',
            ],
          ),
          _byHandMacos,
        ],
      ),
      TomToolPlatform.linux: TomToolPlatformSpec(
        platform: TomToolPlatform.linux,
        minimumVersion: kLibreOfficeMinimumVersionLinux,
        searchLocations: {
          'tdf': ['/opt/libreoffice*/program'],
          'distribution': [
            '/usr/lib/libreoffice/program',
            '/usr/lib64/libreoffice/program',
          ],
        },
        programFiles: ['soffice', 'libmergedlo.so'],
        programFolder: '/opt/libreoffice<x.y>/program',
        warnings: [
          'The Snap and Flatpak packages of LibreOffice do not work: they '
              'are sandboxed, so the editor cannot load LibreOffice from '
              'them.',
          'The editor expects LibreOffice\'s program folder at '
              '/opt/libreoffice<x.y>/program, where TDF\'s packages install '
              'it (the distribution\'s packages use '
              '/usr/lib/libreoffice/program).',
          'The distribution\'s own LibreOffice (Ubuntu 24.04: 24.2, '
              'Fedora 43: 25.8) is too old.',
        ],
        routes: [
          TomInstallRoute(
            id: 'linux-tdf-deb',
            installs: 'TDF\'s .deb packages of LibreOffice, installed system-wide by dpkg (into /opt/libreoffice<x.y>)',
            label: 'TDF\'s .deb packages (Debian, Ubuntu)',
            platform: TomToolPlatform.linux,
            kind: TomInstallRouteKind.managedDownload,
            commands: [
              ['pkexec', 'dpkg', '-i', kInstallPackagesPlaceholder],
            ],
            elevation: TomInstallElevation.pkexec,
            packageManager: _dpkg,
            versionOffered: '26.8.3.1',
            download: TomManagedDownload(
              version: '26.8.3',
              urlTemplate:
                  '$kTdfStableDownloads/{version}/deb/x86_64/'
                  'LibreOffice_{version}_Linux_x86-64_deb.tar.gz',
              hash: TomDownloadHashCheck(
                urlTemplate:
                    '$kTdfStableDownloads/{version}/deb/x86_64/'
                    'LibreOffice_{version}_Linux_x86-64_deb.tar.gz.sha256',
              ),
              signatureUrlTemplate:
                  '$kTdfStableDownloads/{version}/deb/x86_64/'
                  'LibreOffice_{version}_Linux_x86-64_deb.tar.gz.asc',
              packageGlob: 'LibreOffice_*_Linux_x86-64_deb/DEBS/*.deb',
            ),
            steps: [
              'The app downloads LibreOffice\'s .deb archive from '
                  'download.documentfoundation.org and checks its SHA-256.',
              'It unpacks the archive and installs its packages with dpkg; '
                  'the system asks for your password.',
              'LibreOffice lands in /opt/libreoffice<x.y>.',
            ],
          ),
          TomInstallRoute(
            id: 'linux-tdf-rpm',
            installs: 'TDF\'s .rpm packages of LibreOffice, installed system-wide by rpm (into /opt/libreoffice<x.y>)',
            label: 'TDF\'s .rpm packages (Fedora, openSUSE)',
            platform: TomToolPlatform.linux,
            kind: TomInstallRouteKind.managedDownload,
            commands: [
              ['pkexec', 'rpm', '-Uvh', kInstallPackagesPlaceholder],
            ],
            elevation: TomInstallElevation.pkexec,
            packageManager: _rpm,
            versionOffered: '26.8.3.1',
            download: TomManagedDownload(
              version: '26.8.3',
              urlTemplate:
                  '$kTdfStableDownloads/{version}/rpm/x86_64/'
                  'LibreOffice_{version}_Linux_x86-64_rpm.tar.gz',
              hash: TomDownloadHashCheck(
                urlTemplate:
                    '$kTdfStableDownloads/{version}/rpm/x86_64/'
                    'LibreOffice_{version}_Linux_x86-64_rpm.tar.gz.sha256',
              ),
              signatureUrlTemplate:
                  '$kTdfStableDownloads/{version}/rpm/x86_64/'
                  'LibreOffice_{version}_Linux_x86-64_rpm.tar.gz.asc',
              packageGlob: 'LibreOffice_*_Linux_x86-64_rpm/RPMS/*.rpm',
            ),
            steps: [
              'The app downloads LibreOffice\'s .rpm archive from '
                  'download.documentfoundation.org and checks its SHA-256.',
              'It unpacks the archive and installs its packages with rpm; '
                  'the system asks for your password.',
              'LibreOffice lands in /opt/libreoffice<x.y>.',
            ],
          ),
          TomInstallRoute(
            id: 'linux-apt-ppa',
            installs: 'The LibreOffice PPA added to apt\'s sources, then LibreOffice installed system-wide by apt (into /usr/lib/libreoffice)',
            label: 'apt with the LibreOffice PPA (Ubuntu)',
            platform: TomToolPlatform.linux,
            kind: TomInstallRouteKind.packageManager,
            commands: [
              ['pkexec', 'add-apt-repository', '-y', 'ppa:libreoffice/ppa'],
              ['pkexec', 'apt-get', 'update'],
              ['pkexec', 'apt-get', 'install', '-y', 'libreoffice'],
            ],
            elevation: TomInstallElevation.pkexec,
            packageManager: _aptPpa,
            versionOffered: '26.8.3.1',
            steps: [
              'Adds the LibreOffice team\'s stable PPA '
                  '(ppa:libreoffice/ppa) to apt\'s sources.',
              'Updates apt\'s package lists and installs libreoffice; the '
                  'system asks for your password.',
              'LibreOffice lands in /usr/lib/libreoffice and is updated '
                  'with the system from then on.',
            ],
          ),
          _byHandLinux,
        ],
      ),
      TomToolPlatform.windows: TomToolPlatformSpec(
        platform: TomToolPlatform.windows,
        minimumVersion: kLibreOfficeMinimumVersion,
        searchLocations: {
          'programFiles': [r'C:\Program Files\LibreOffice\program'],
        },
        programFiles: ['soffice.exe', 'mergedlo.dll'],
        programFolder: r'C:\Program Files\LibreOffice\program',
        registryKeys: [
          r'HKLM\SOFTWARE\LibreOffice\UNO\InstallPath',
          r'HKLM\SOFTWARE\WOW6432Node\LibreOffice\UNO\InstallPath',
          r'HKCU\SOFTWARE\LibreOffice\UNO\InstallPath',
        ],
        routes: [
          TomInstallRoute(
            id: 'windows-winget',
            installs: 'LibreOffice for all users into C:\\Program Files\\LibreOffice, through winget\'s TheDocumentFoundation.LibreOffice package',
            label: 'winget',
            platform: TomToolPlatform.windows,
            kind: TomInstallRouteKind.packageManager,
            commands: [
              [
                'winget',
                'install',
                '--id',
                'TheDocumentFoundation.LibreOffice',
                '-e',
                '--accept-package-agreements',
                '--accept-source-agreements',
              ],
            ],
            elevation: TomInstallElevation.installerRaises,
            packageManager: _winget,
            versionOffered: '26.8.3.1',
            steps: [
              'winget downloads TDF\'s LibreOffice installer (.msi).',
              'Windows asks for administrator rights: confirm the prompt.',
              'LibreOffice lands in C:\\Program Files\\LibreOffice.',
            ],
          ),
          TomInstallRoute(
            id: 'windows-choco',
            installs: 'LibreOffice for all users into C:\\Program Files\\LibreOffice, through Chocolatey\'s libreoffice-fresh package',
            label: 'Chocolatey',
            platform: TomToolPlatform.windows,
            kind: TomInstallRouteKind.packageManager,
            commands: [
              ['choco', 'install', 'libreoffice-fresh', '-y'],
            ],
            elevation: TomInstallElevation.elevatedShell,
            packageManager: _choco,
            versionOffered: '26.8.3',
            steps: [
              'Chocolatey needs an elevated shell: the command runs in a '
                  'PowerShell started as administrator.',
              'It installs the libreoffice-fresh package into '
                  'C:\\Program Files\\LibreOffice.',
            ],
          ),
          _byHandWindows,
        ],
      ),
    },
  );
}

/// LibreOffice's official download page: the by-hand route.
const kLibreOfficeDownloadPage =
    'https://www.libreoffice.org/download/download-libreoffice/';

/// The minimum version on Linux (DPLD-4): any 26.8 counts, so the stable
/// PPA's build counts while it is a bugfix release behind TDF's.
const kLibreOfficeMinimumVersionLinux = '26.8.0';

/// TDF's stable release folders (mirrored by MirrorBrain: appending
/// `.sha256` to a file's URL answers its SHA-256, `.mirrorlist` its
/// mirrors and hashes; `.asc` is TDF's GPG signature).
const kTdfStableDownloads =
    'https://download.documentfoundation.org/libreoffice/stable';

const _homebrew = TomPackageManager(
  id: 'brew',
  name: 'Homebrew',
  executables: ['brew'],
  homepage: 'https://brew.sh',
);

const _winget = TomPackageManager(
  id: 'winget',
  name: 'winget (App Installer)',
  executables: ['winget'],
  homepage: 'https://learn.microsoft.com/windows/package-manager/winget/',
);

const _choco = TomPackageManager(
  id: 'choco',
  name: 'Chocolatey',
  executables: ['choco'],
  homepage: 'https://chocolatey.org/install',
);

const _dpkg = TomPackageManager(
  id: 'dpkg',
  name: 'dpkg',
  executables: ['dpkg', 'pkexec'],
);

const _rpm = TomPackageManager(
  id: 'rpm',
  name: 'rpm',
  executables: ['rpm', 'pkexec'],
);

const _aptPpa = TomPackageManager(
  id: 'apt',
  name: 'apt with add-apt-repository',
  executables: ['apt-get', 'add-apt-repository', 'pkexec'],
);

const _byHandSteps = [
  'Open LibreOffice\'s download page and download the installer for this '
      'computer.',
  'Install it as the page says.',
  'Then choose Check again.',
];

const _byHandMacos = TomInstallRoute(
  id: 'macos-download',
  label: 'Download from libreoffice.org',
  platform: TomToolPlatform.macos,
  kind: TomInstallRouteKind.byHand,
  url: kLibreOfficeDownloadPage,
  versionOffered: '26.8.3.1',
  steps: _byHandSteps,
);

const _byHandLinux = TomInstallRoute(
  id: 'linux-download',
  label: 'Download from libreoffice.org',
  platform: TomToolPlatform.linux,
  kind: TomInstallRouteKind.byHand,
  url: kLibreOfficeDownloadPage,
  versionOffered: '26.8.3.1',
  steps: _byHandSteps,
);

const _byHandWindows = TomInstallRoute(
  id: 'windows-download',
  label: 'Download from libreoffice.org',
  platform: TomToolPlatform.windows,
  kind: TomInstallRouteKind.byHand,
  url: kLibreOfficeDownloadPage,
  versionOffered: '26.8.3.1',
  steps: _byHandSteps,
);
