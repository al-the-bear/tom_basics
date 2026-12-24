# Tom Tool Installer API Reference: Tool Installer Module

The symbol-level reference of the main library,
`package:tom_tool_installer/tom_tool_installer.dart`: the descriptors of the
external tools an application installs on the user's request, their install
routes per platform, the run a host reports an install through, and the two
descriptors this package ships (LibreOffice and the Claude Agent SDK). The
library is pure Dart and web-safe; detection, the route runner and the Agent
SDK installer are in `io.dart` ([api_summary_io.md](api_summary_io.md),
[api_summary_agent_sdk.md](api_summary_agent_sdk.md)).

## Table of Contents

- [Overview](#overview)
- [Class Hierarchy](#class-hierarchy)
- [Classes](#classes)
  - [TomInstallable](#tominstallable)
  - [TomInstallTerms](#tominstallterms)
  - [TomNewerVersionRule](#tomnewerversionrule)
  - [TomVersionStatus](#tomversionstatus)
  - [TomInstallables](#tominstallables)
  - [TomToolPlatform](#tomtoolplatform)
  - [TomToolPlatformSpec](#tomtoolplatformspec)
  - [TomInstallRoute](#tominstallroute)
  - [TomInstallRouteKind](#tominstallroutekind)
  - [TomInstallElevation](#tominstallelevation)
  - [TomPackageManager](#tompackagemanager)
  - [TomManagedDownload](#tommanageddownload)
  - [TomDownloadHashCheck](#tomdownloadhashcheck)
  - [TomInstallRun](#tominstallrun)
  - [TomInstallResult](#tominstallresult)
  - [TomInstallRunController](#tominstallruncontroller)
  - [TomLibreOfficeTool](#tomlibreofficetool)
  - [LibreOfficeInstallation](#libreofficeinstallation)
  - [LibreOfficeReason](#libreofficereason)
  - [LibreOfficeState](#libreofficestate)
- [Global Functions and Constants](#global-functions-and-constants)

## Overview

Every tool an application needs but does not bundle is a `TomInstallable`:
its id and name, its publisher, the terms it is used under, the exact version
the application is tested with, what happens with a newer version, and per
platform a `TomToolPlatformSpec` saying the version tested there, where a copy
is looked for and the install routes in the order offered. An install shows
the publisher, the terms and what goes where, and runs only after the user
confirmed it. `TomInstallable.problems` names what a descriptor lacks;
`TomInstallables.all` lists the descriptors this package ships.

Sources:

| Source | File declares |
| --- | --- |
| `lib/src/installable.dart` | `TomInstallTerms`, `TomNewerVersionRule`, `TomVersionStatus`, `compareToolVersions`, `TomInstallable` |
| `lib/src/installables.dart` | `TomInstallables` |
| `lib/src/install_route.dart` | `TomToolPlatform`, `TomInstallElevation`, `TomInstallRouteKind`, `TomPackageManager`, `TomDownloadHashCheck`, `TomManagedDownload`, `kInstallPackagesPlaceholder`, `TomInstallRoute`, `TomToolPlatformSpec` |
| `lib/src/install_run.dart` | `TomInstallResult`, `TomInstallRun`, `TomInstallRunController`, `TomInstallRouteRunner` |
| `lib/src/libreoffice/libreoffice_tool.dart` | `TomLibreOfficeTool`, `kLibreOfficeDownloadPage`, `kLibreOfficeMinimumVersionLinux`, `kTdfStableDownloads` |
| `lib/src/libreoffice/libreoffice_installation.dart` | `kLibreOfficeMinimumVersion`, `kLibreOfficeDownloadUrl`, `LibreOfficeState`, `LibreOfficeReason`, `LibreOfficeInstallation`, `libreOfficeStateMessage` |
| `lib/src/agent_sdk/agent_sdk_installable.dart` | `kAgentSdkVersion`, `kAgentSdkTermsUrl`, `agentSdkInstallable` |

The library `agent_sdk.dart` exports `installable.dart`, `install_route.dart`
and the Agent SDK's installable from this list, together with the Agent SDK
server's installer; `io.dart` exports this whole library.

## Class Hierarchy

```text
Object
├── TomInstallable (base)
│   └── TomLibreOfficeTool (final)
├── TomInstallTerms
├── TomInstallables (abstract final, static only)
├── TomToolPlatformSpec
├── TomInstallRoute
├── TomPackageManager
├── TomManagedDownload
├── TomDownloadHashCheck
├── TomInstallRun
├── TomInstallResult
├── TomInstallRunController
└── LibreOfficeInstallation

Enums: TomNewerVersionRule, TomVersionStatus, TomToolPlatform,
TomInstallRouteKind, TomInstallElevation, LibreOfficeState.

Typedefs: TomInstallRouteRunner.
```

## Classes

### TomInstallable

`base class`, `@immutable`. An external tool an application installs on the
user's request. `platforms` say per platform the version tested there (its
`minimumVersion`), where a copy is looked for and the install routes, in the
order offered. `problems` names what a descriptor lacks; a descriptor with
problems is not shipped (the package's tests check every one listed in
`TomInstallables.all`).

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomInstallable` | `const TomInstallable({required String id, required String name, required String publisher, required TomInstallTerms terms, required String version, required Map<TomToolPlatform, TomToolPlatformSpec> platforms, TomNewerVersionRule newerVersions = TomNewerVersionRule.acceptWithNotice, String? downloadPage})` | A descriptor from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `id` | `final String id` | A stable id, e.g. `libreoffice`. |
| `name` | `final String name` | The tool's name, e.g. `LibreOffice`. |
| `publisher` | `final String publisher` | Who publishes it, e.g. `The Document Foundation`. |
| `terms` | `final TomInstallTerms terms` | The terms it is used and installed under. |
| `version` | `final String version` | The exact version the application is tested with (where a platform tests another, its spec's `minimumVersion` says so). |
| `newerVersions` | `final TomNewerVersionRule newerVersions` | What happens with a newer version than the tested one. |
| `platforms` | `final Map<TomToolPlatform, TomToolPlatformSpec> platforms` | Each platform's description and routes. |
| `downloadPage` | `final String? downloadPage` | The publisher's download page, for the by-hand route. |
| `problems` | `List<String> get problems` | What the descriptor lacks to be shown to a user before an install: a publisher, terms with a name, an `https://` link and a notice, an exact version, and per platform a tested version and, for every runnable route, what it installs where. Empty when it is complete. |

#### Methods

| Member | Declaration | Description |
| --- | --- | --- |
| `spec` | `TomToolPlatformSpec spec(TomToolPlatform platform)` | The platform's description (the platform must be described). |
| `minimumVersion` | `String minimumVersion(TomToolPlatform platform)` | The version tested on the platform: the lowest one used; `version` when the platform is not described. |
| `meetsMinimum` | `bool meetsMinimum(String detected, TomToolPlatform platform)` | Whether `detected` reaches the platform's tested version. |
| `accepts` | `bool accepts(String detected, TomToolPlatform platform)` | Whether `detected` is usable on the platform: tested, or newer and accepted. |
| `versionStatus` | `TomVersionStatus versionStatus(String detected, TomToolPlatform platform)` | Where `detected` stands against the platform's tested version. |
| `untestedNotice` | `String? untestedNotice(String detected, TomToolPlatform platform)` | The *untested version* notice for `detected` on the platform, or null when it is the tested version or not used at all. |
| `routes` | `List<TomInstallRoute> routes(TomToolPlatform platform)` | The platform's install routes, in the order offered; empty when the platform is not described. |
| `route` | `TomInstallRoute? route(String id)` | The route with that id, on any platform; null when there is none. |

### TomInstallTerms

`final class`, `@immutable`. The terms a tool is used and installed under: a
licence or a publisher's terms of use.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomInstallTerms` | `const TomInstallTerms({required String name, required String url, required String notice})` | Terms from their parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `name` | `final String name` | The terms' name, e.g. `MPL-2.0` or `Anthropic Commercial Terms`. |
| `url` | `final String url` | Where the user reads them. |
| `notice` | `final String notice` | What the user is told about them before an install, e.g. that the tool is not bundled with the application. |

### TomNewerVersionRule

`enum`. What an application does with a version newer than the one it is
tested with.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `acceptWithNotice` | `acceptWithNotice` | Uses it, telling the user it is untested. |
| `refuse` | `refuse` | Does not use it. |

### TomVersionStatus

`enum`. Where a detected version stands against an installable's tested
version.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `tooOld` | `tooOld` | Older than the tested version: not used. |
| `tested` | `tested` | The tested version. |
| `newerUntested` | `newerUntested` | Newer than the tested version, used with an *untested version* notice. |
| `newerRefused` | `newerRefused` | Newer than the tested version, which the installable does not accept. |

### TomInstallables

`abstract final class`. The installables this package describes. Its tests
require each to be complete (`TomInstallable.problems` empty): a publisher,
terms with a link, an exact version, and what every runnable route installs
where.

#### Static Members

| Member | Declaration | Description |
| --- | --- | --- |
| `all` | `static final List<TomInstallable> all` | `TomLibreOfficeTool.standard` and `agentSdkInstallable`. |

### TomToolPlatform

`enum`. A desktop platform a tool is described for.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `macos` | `macos` | macOS. |
| `linux` | `linux` | Linux. |
| `windows` | `windows` | Windows. |

#### Static Members

| Member | Declaration | Description |
| --- | --- | --- |
| `fromName` | `static TomToolPlatform? fromName(String name)` | The platform named as `Platform.operatingSystem` names it (`macos`, `linux`, `windows`); null for any other. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `label` | `String get label` | The name shown to the user (`macOS`, `Linux`, `Windows`). |

### TomToolPlatformSpec

`final class`, `@immutable`. What the tool is on one platform.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomToolPlatformSpec` | `const TomToolPlatformSpec({required TomToolPlatform platform, required String minimumVersion, Map<String, List<String>> searchLocations = const {}, List<String> programFiles = const [], String programFolder = '', List<TomInstallRoute> routes = const [], List<String> warnings = const [], List<String> registryKeys = const []})` | A platform's description from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `platform` | `final TomToolPlatform platform` | The platform. |
| `minimumVersion` | `final String minimumVersion` | The lowest version that counts as found. |
| `searchLocations` | `final Map<String, List<String>> searchLocations` | Where a copy is looked for, by detection's `source` name, in order; `~` is the home folder and a `*` in a segment matches within it. macOS: installation folders holding `LibreOffice.app`; Linux and Windows: program folders. |
| `programFiles` | `final List<String> programFiles` | The files a program folder (macOS: a bundle) must hold to count as a copy of the tool; a leftover folder does not. |
| `programFolder` | `final String programFolder` | Where the program folder of the official build is, e.g. `/opt/libreoffice<x.y>/program`. |
| `routes` | `final List<TomInstallRoute> routes` | The install routes, in the order offered (the by-hand route last). |
| `warnings` | `final List<String> warnings` | What the user should know on this platform. |
| `registryKeys` | `final List<String> registryKeys` | Registry keys whose string values name a program folder (Windows). The detector reads them with `reg query` and checks each folder as it checks `searchLocations`; an uninstall removes the key, so a leftover folder leaves no entry. |
| `allSearchLocations` | `List<String> get allSearchLocations` | Every folder pattern of `searchLocations`, in order. |

### TomInstallRoute

`final class`, `@immutable`. One way to install the tool on one platform.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomInstallRoute` | `const TomInstallRoute({required String id, required String label, required TomToolPlatform platform, required TomInstallRouteKind kind, List<List<String>> commands = const [], TomInstallElevation elevation = TomInstallElevation.none, List<String> steps = const [], TomPackageManager? packageManager, String? versionOffered, TomManagedDownload? download, String? url, String? installs})` | A route from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `id` | `final String id` | Its id, e.g. `macos-brew-cask`. |
| `label` | `final String label` | What the user reads, e.g. `Homebrew`. |
| `platform` | `final TomToolPlatform platform` | The platform it is for. |
| `kind` | `final TomInstallRouteKind kind` | What it is. |
| `commands` | `final List<List<String>> commands` | The commands it runs, in order, each as its argument list; the next only when the one before exited 0. A managed download's carry `kInstallPackagesPlaceholder`. |
| `elevation` | `final TomInstallElevation elevation` | How it gets its rights. |
| `steps` | `final List<String> steps` | The few things the user does or sees, in order. |
| `packageManager` | `final TomPackageManager? packageManager` | The package manager it needs (none for a by-hand route). |
| `versionOffered` | `final String? versionOffered` | The version of the tool it delivers. |
| `download` | `final TomManagedDownload? download` | The archive a managed download installs. |
| `url` | `final String? url` | The page a by-hand route opens. |
| `installs` | `final String? installs` | What it installs where, as the confirmation tells the user before it runs, e.g. *LibreOffice.app into /Applications*. Every runnable route says it (`TomInstallable.problems`). |
| `runnable` | `bool get runnable` | Whether the host runs it (every kind but by hand). |
| `commandLines` | `List<String> get commandLines` | The commands as one would type them, one per line (an empty argument or one with whitespace quoted). |

#### Methods

| Member | Declaration | Description |
| --- | --- | --- |
| `commandsWith` | `List<List<String>> commandsWith(List<String> packages)` | `commands` with `kInstallPackagesPlaceholder` replaced by `packages`, one argument each. |

### TomInstallRouteKind

`enum`. What a route is.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `packageManager` | `packageManager` | A package manager installs it. |
| `managedDownload` | `managedDownload` | The host downloads the publisher's archive, checks its hash, unpacks it and installs its packages (`TomManagedDownload`). |
| `byHand` | `byHand` | The user downloads and installs it by hand from the download page. |
| `ownInstaller` | `ownInstaller` | The application's own installer for the tool runs it (the Agent SDK server: `npm ci` from the shipped lockfile into the app's data folder); `TomInstallRoute.commands` show what it runs. |

### TomInstallElevation

`enum`. How a route gets the rights it needs.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `none` | `none` | Runs as the user (Homebrew). |
| `installerRaises` | `installerRaises` | Runs as the user; the installer it starts asks for the rights itself (winget's MSI raises the UAC prompt). |
| `elevatedShell` | `elevatedShell` | Must be started from an elevated shell (Chocolatey: PowerShell run as administrator). |
| `pkexec` | `pkexec` | Each command runs through `pkexec`, which asks for the password (polkit) before it runs. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `description` | `String get description` | What the confirmation says about it. |

### TomPackageManager

`final class`, `@immutable`. A program a route needs, and how a host checks
it is there: every one of `executables` on `PATH` (`installRouteAvailability`
in `io.dart`).

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomPackageManager` | `const TomPackageManager({required String id, required String name, required List<String> executables, String? homepage})` | A package manager from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `id` | `final String id` | Its id, e.g. `brew`. |
| `name` | `final String name` | Its name, e.g. `Homebrew`. |
| `executables` | `final List<String> executables` | The executables that must all be on `PATH` (without `.exe`). |
| `homepage` | `final String? homepage` | Where to get it, when it is missing. |

### TomManagedDownload

`final class`, `@immutable`. The archive a
`TomInstallRouteKind.managedDownload` route installs: the host downloads
`url`, checks it against `hash`, unpacks it into a scratch folder, collects the
files matching `packageGlob` (relative to the scratch folder) and runs the
route's commands with `{packages}` replaced by them (one argument each).

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomManagedDownload` | `const TomManagedDownload({required String urlTemplate, required TomDownloadHashCheck hash, required String packageGlob, required String version, String? signatureUrlTemplate})` | A download from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `urlTemplate` | `final String urlTemplate` | The archive, with `{version}`. |
| `hash` | `final TomDownloadHashCheck hash` | The hash it is checked against before anything is unpacked. |
| `version` | `final String version` | The release folder's version the templates are filled with (`26.8.3`). |
| `packageGlob` | `final String packageGlob` | The packages in the unpacked archive, e.g. `LibreOffice_*_Linux_x86-64_deb/DEBS/*.deb`. |
| `signatureUrlTemplate` | `final String? signatureUrlTemplate` | The publisher's detached GPG signature, with `{version}` (optional to check). |

#### Methods

| Member | Declaration | Description |
| --- | --- | --- |
| `url` | `String url([String? version])` | The archive's URL for `version` (default the download's own). |
| `fileName` | `String fileName([String? version])` | The archive's file name. |
| `hashUrl` | `String hashUrl([String? version])` | The hash file's URL. |
| `signatureUrl` | `String? signatureUrl([String? version])` | The signature's URL, when there is one. |

### TomDownloadHashCheck

`final class`, `@immutable`. A hash a managed download is checked against.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomDownloadHashCheck` | `const TomDownloadHashCheck({required String urlTemplate, String algorithm = 'sha256', String format = '<hex digest>  <file name>'})` | A hash check from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `algorithm` | `final String algorithm` | The hash algorithm, `sha256`. |
| `urlTemplate` | `final String urlTemplate` | Where the published hash is, with `{version}` (e.g. `26.8.3`). |
| `format` | `final String format` | What the file holds: the first word is the hex digest. |

#### Methods

| Member | Declaration | Description |
| --- | --- | --- |
| `url` | `String url(String version)` | The hash file's URL for `version`. |

#### Static Members

| Member | Declaration | Description |
| --- | --- | --- |
| `digestIn` | `static String? digestIn(String text)` | The hex digest in a hash file's text (the first 64-digit hex word, lower case); null when there is none. |

### TomInstallRun

`final class`. One run of a route: `output` streams what the commands print
(text as it comes; the install help shows it as it is), `result` completes
with the end. `cancel`, when given, stops it.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomInstallRun` | `TomInstallRun({required Stream<String> output, required Future<TomInstallResult> result, void Function()? cancel})` | A run from its parts. |
| `TomInstallRun.finished` | `factory TomInstallRun.finished(TomInstallResult result, {String output = ''})` | A run that ended at once (e.g. the host refused it). |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `output` | `final Stream<String> output` | The commands' output. |
| `result` | `final Future<TomInstallResult> result` | The end. |
| `cancel` | `final void Function()? cancel` | Stops the run (the host kills its process); null when it cannot be stopped. |

### TomInstallResult

`final class`, `@immutable`. How an install run ended.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomInstallResult` | `const TomInstallResult(int exitCode, {String? message})` | An end from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `exitCode` | `final int exitCode` | The last command's exit code (−1: it could not be started, a hash did not match, it was stopped). |
| `message` | `final String? message` | What the host says about it, e.g. *The SHA-256 does not match.* |
| `ok` | `bool get ok` | Whether every command exited 0. |

### TomInstallRunController

`final class`. What a host builds a `TomInstallRun` with: `add` the output as
it comes, `finish` at the end. The output stream is single-subscription, so
output added before the install help listens is kept.

```dart
final c = TomInstallRunController();
final process = await Process.start(argv.first, argv.sublist(1));
process.stdout.transform(utf8.decoder).listen(c.add);
process.stderr.transform(utf8.decoder).listen(c.add);
process.exitCode.then(c.finish);
return c.run;
```

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomInstallRunController` | `TomInstallRunController({void Function()? onCancel})` | A controller; `onCancel` makes the run stoppable. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `run` | `late final TomInstallRun run` | The run the install help is given. |
| `isFinished` | `bool get isFinished` | Whether `finish` was called. |

#### Methods

| Member | Declaration | Description |
| --- | --- | --- |
| `add` | `void add(String text)` | Adds output (ignored once the run has finished). |
| `finish` | `void finish(int exitCode, {String? message})` | Ends the run with `exitCode`; later calls are ignored. |

### TomLibreOfficeTool

`final class`, `@immutable`, extends `TomInstallable`. The LibreOffice
descriptor: a `TomInstallable` with the download page as its by-hand route.
`TomLibreOfficeTool.standard` is LibreOffice's; the detector (`io.dart`) and
the install help read it, and a host runs its routes.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `TomLibreOfficeTool` | `const TomLibreOfficeTool({required String name, required String downloadPage, required TomInstallTerms terms, required Map<TomToolPlatform, TomToolPlatformSpec> platforms, String id = 'libreoffice', String publisher = 'The Document Foundation', String version = kLibreOfficeMinimumVersion, TomNewerVersionRule newerVersions = TomNewerVersionRule.acceptWithNotice})` | A descriptor from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `downloadPage` | `String get downloadPage` | The official download page: the by-hand route (never null here). |
| `licenceNotice` | `String get licenceNotice` | What the user is told about the licence (`terms.notice`). |

#### Static Members

| Member | Declaration | Description |
| --- | --- | --- |
| `standard` | `static const TomLibreOfficeTool standard` | LibreOffice: The Document Foundation, MPL-2.0, tested with `kLibreOfficeMinimumVersion` on macOS and Windows and `kLibreOfficeMinimumVersionLinux` on Linux, a newer version used with an *untested version* notice. Routes: macOS Homebrew's cask; Linux TDF's `.deb` and `.rpm` archives (managed downloads through `pkexec`) and apt with the LibreOffice PPA; Windows winget and Chocolatey; on every platform the download page by hand, last. On Linux it warns that the Snap and Flatpak packages do not work and that the distribution's own LibreOffice is too old. |

### LibreOfficeInstallation

`final class`, `@immutable`. One answer of LibreOffice detection: a copy (or
none) and its state. The detector is `TomLibreOfficeDetector` in `io.dart`.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `LibreOfficeInstallation` | `const LibreOfficeInstallation({required LibreOfficeState state, String? bundlePath, String? version, String? bundleId, String? reason, LibreOfficeReason? reasonCode, Map<String, Object?> reasonParams = const {}, String source = '', String? programFolder, String? sofficeExecutable, String? minimumVersion})` | An answer from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `state` | `final LibreOfficeState state` | The state. |
| `bundlePath` | `final String? bundlePath` | The application bundle (`…/LibreOffice.app`; on Linux and Windows the installation folder above `program`), or null when none. |
| `version` | `final String? version` | `CFBundleShortVersionString`, e.g. `26.8.3.1`. |
| `bundleId` | `final String? bundleId` | `CFBundleIdentifier`, e.g. `org.libreoffice.script`. |
| `reason` | `final String? reason` | Why the copy is not usable: the output of the failing check, for logs and diagnostics. |
| `reasonCode` | `final LibreOfficeReason? reasonCode` | Why the copy is not usable, as a closed code `tom_tool_installer_ui` words; null when the state says it all (found, too old, quarantined) or only `reason` was set. |
| `reasonParams` | `final Map<String, Object?> reasonParams` | The values the wording of `reasonCode` takes (named on each `LibreOfficeReason`). |
| `source` | `final String source` | Where it was found: `setting`, `applications`, `home`, `spotlight`, `path`, `homebrew`, `macports`; on Linux `tdf`, `distribution`; on Windows `programFiles`. |
| `programFolder` | `final String? programFolder` | The program folder, when it is not the macOS bundle's `Contents/Frameworks` (Linux: `/opt/libreoffice26.8/program`). |
| `sofficeExecutable` | `final String? sofficeExecutable` | `soffice`, when it is not the macOS bundle's `Contents/MacOS/soffice`. |
| `minimumVersion` | `final String? minimumVersion` | The platform's minimum version detection compared with (set on `tooOld`); null means `kLibreOfficeMinimumVersion`. |
| `isUnusableSetting` | `bool get isUnusableSetting` | Whether the user's path setting names something that is no usable LibreOffice (nothing there, or not a LibreOffice): the install help's *unusable path*. |
| `isUsable` | `bool get isUsable` | Whether the helper can be started with it (state `found`). |
| `programPath` | `String? get programPath` | The program folder handed to the helper (`lok_init_2`'s install path): `Contents/Frameworks`, holding `libmergedlo.dylib`; on Linux and Windows `programFolder`. |
| `sofficePath` | `String? get sofficePath` | `Contents/MacOS/soffice`; on Linux and Windows `sofficeExecutable`. |

Two answers are equal when their state, bundle path, version, reason and
program folder are.

### LibreOfficeReason

`enum`. Why a LibreOffice copy is not usable, as a closed code, each naming
the parameters it carries: none found (`noBundleFound`,
`noProgramFolderFound`, `nothingAtPath`), not a complete LibreOffice
(`infoPlistMissing`, `noVersion`, `notLibreOffice`, `incomplete`,
`notProgramFolder`), the wrong architecture (`intelOnAppleSilicon`,
`wrongArchitecture`), damaged (`codesignFailed`), and the version check
(`versionTimedOut`, `versionFailed`, `noReportedVersion`, `versionMismatch`).

### LibreOfficeState

`enum`. The state of a LibreOffice copy, or of the search for one.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `found` | `found` | Usable, at or above the minimum version. |
| `missing` | `missing` | No copy anywhere (or none at the path the user set). |
| `tooOld` | `tooOld` | A copy below the minimum version. |
| `damaged` | `damaged` | The bundle is incomplete, its library is missing or of another architecture, its signature fails, or the version cross-check fails. |
| `quarantined` | `quarantined` | The bundle carries `com.apple.quarantine` and has not been opened yet, so Gatekeeper would block the helper loading its libraries. |

## Global Functions and Constants

### Functions

| Function | Signature | Description |
| --- | --- | --- |
| `compareToolVersions` | `int compareToolVersions(String a, String b)` | Compares two dotted version numbers (`26.8.3.1`, `22.12.0`) part by part; a missing or non-numeric part counts as 0. |
| `libreOfficeStateMessage` | `String libreOfficeStateMessage(LibreOfficeInstallation installation)` | What detection's state says to the user, one sentence per `LibreOfficeState`. |

### Typedefs

| Typedef | Declaration | Description |
| --- | --- | --- |
| `TomInstallRouteRunner` | `typedef TomInstallRouteRunner = TomInstallRun Function(TomInstallRoute route)` | Runs a route for the user (after the install help's confirmation): the host runs its commands (a managed download first downloads, checks and unpacks the archive) and reports through the run. |

### Constants

| Constant | Type | Description |
| --- | --- | --- |
| `kInstallPackagesPlaceholder` | `String` | `{packages}`: the placeholder in a managed download's commands that stands for the unpacked packages (one argument each). |
| `kLibreOfficeMinimumVersion` | `String` | `26.8.3.1`: the minimum LibreOffice version on macOS and Windows; each platform's is in `TomLibreOfficeTool.standard`. |
| `kLibreOfficeMinimumVersionLinux` | `String` | `26.8.0`: the minimum version on Linux; any 26.8 counts, so the stable PPA's build counts while it is a bugfix release behind TDF's. |
| `kLibreOfficeDownloadUrl` | `String` | `https://www.libreoffice.org/download/`: LibreOffice's download page, shown with `missing` and `tooOld`. |
| `kLibreOfficeDownloadPage` | `String` | `https://www.libreoffice.org/download/download-libreoffice/`: LibreOffice's official download page, the by-hand route. |
| `kTdfStableDownloads` | `String` | `https://download.documentfoundation.org/libreoffice/stable`: TDF's stable release folders (appending `.sha256` to a file's URL answers its SHA-256, `.mirrorlist` its mirrors and hashes; `.asc` is TDF's GPG signature). |
| `kAgentSdkVersion` | `String` | `0.3.286`: the Agent SDK version the shipped lockfile locks (tom_core_agentic's packaging test keeps the two equal). |
| `kAgentSdkTermsUrl` | `String` | Where Anthropic's terms for the Agent SDK are. |
| `agentSdkInstallable` | `TomInstallable` (final variable) | The Claude Agent SDK the standalone AI server runs on: Anthropic PBC, Anthropic's terms, version `kAgentSdkVersion` only (`TomNewerVersionRule.refuse`), and on every platform one `TomInstallRouteKind.ownInstaller` route, `npm ci --omit=dev --no-audit --no-fund` from the shipped lockfile into the app's data folder (`<app data>/ai`), needing Node.js. |
