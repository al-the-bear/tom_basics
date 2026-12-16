# Tom Tool Installer API Reference: IO Module

The symbol-level reference of `package:tom_tool_installer/io.dart`, the
`dart:io` side of the installer: which routes can run here, the route runner
with its HTTP and process seams, LibreOffice detection and the short processes
it runs.

## Table of Contents

- [Overview](#overview)
- [Class Hierarchy](#class-hierarchy)
- [Classes](#classes)
  - [TomRouteInstaller](#tomrouteinstaller)
  - [TomInstallHttp](#tominstallhttp)
  - [TomInstallHttpClient](#tominstallhttpclient)
  - [TomInstallCancelled](#tominstallcancelled)
  - [TomLibreOfficeDetector](#tomlibreofficedetector)
  - [TomDetectionRun](#tomdetectionrun)
- [Global Functions and Constants](#global-functions-and-constants)

## Overview

`io.dart` re-exports the main library (`tom_tool_installer.dart`,
[api_summary_tool_installer.md](api_summary_tool_installer.md)) and the Agent
SDK server's installer (`lib/src/io/agent_sdk_server.dart`,
[api_summary_agent_sdk.md](api_summary_agent_sdk.md)); this document covers
the rest of what it exports.

Sources:

| Source | File declares |
| ------ | ------------- |
| `lib/src/io/install_support.dart` | `installExecutableExists`, `installRouteAvailability` |
| `lib/src/io/route_installer.dart` | `TomInstallMessages`, `englishInstallMessage`, `TomInstallProcessStarter`, `TomInstallHttp`, `TomInstallCancelled`, `TomInstallHttpClient`, `installSearchPath`, `elevatedPowerShellArguments`, `decodeInstallLog`, `installGlob`, `TomRouteInstaller` |
| `lib/src/io/libreoffice_detector.dart` | `TomLibreOfficeDetector`, `readPlistStrings` |
| `lib/src/io/detection_process.dart` | `TomDetectionRun`, `TomDetectionRunner`, `runDetectionProcess` |

A host shows an installable's routes, asks `installRouteAvailability` (or
`TomRouteInstaller.routeAvailability`) which of them can run here, and once
the user confirmed one calls `TomRouteInstaller.run`; the returned
`TomInstallRun` streams the output and ends with a `TomInstallResult`.
`TomLibreOfficeDetector` answers whether a usable LibreOffice is there, before
and after an install.

## Class Hierarchy

```text
Object
├── TomRouteInstaller
├── TomInstallHttp (abstract)
│   └── TomInstallHttpClient
├── TomInstallCancelled (implements Exception)
├── TomLibreOfficeDetector
└── TomDetectionRun (final)

Typedefs: TomInstallMessages, TomInstallProcessStarter, TomDetectionRunner.
```

## Classes

### TomRouteInstaller

`class`. Runs an installable's install routes for the install help: what the
install help's `onInstall` calls once the user confirmed a route.

- A package-manager route runs its commands in order (the next only after the
  one before exited 0), elevated the route's way: Homebrew as the user; winget
  as the user, its installer raising UAC; Chocolatey in an elevated PowerShell
  (`elevatedPowerShellArguments`); apt, dpkg and rpm through `pkexec`, as
  their commands carry it.
- A managed download fetches the archive into a scratch folder under the
  system's temporary folder, fetches its published SHA-256 and compares it — a
  mismatch stops it, nothing is unpacked or run — unpacks it with `tar -xzf`,
  collects the packages and runs the route's commands with them; the scratch
  folder is removed at the end.
- A by-hand or own-installer route is not run: it ends at once with exit code
  −1 and a message saying so.

Every command runs with `PATH` extended by `installSearchPath` and its
executable found on it; nothing is typed into a command (its standard input is
closed). Its output streams into the run; *Stop* kills the running process.
When the run has ended, `onExit` runs.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `TomRouteInstaller` | `TomRouteInstaller({TomInstallProcessStarter? startProcess, TomInstallHttp? http, Map<String, String>? environment, TomToolPlatform? platform, bool Function(String path)? executableExists, required TomInstallable installable, TomInstallMessages? messages, void Function(String event)? onTrail, void Function(Object error, StackTrace stack, String doing)? onError})` | The runner. Each parameter defaults to the desktop's: processes through `Process.start`, HTTP through `TomInstallHttpClient`, this process's environment, the platform this runs on (macOS when it is none of the three), files on disk. Tests give fakes. |

#### Properties

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `startProcess` | `final TomInstallProcessStarter startProcess` | Starts the commands. |
| `messages` | `final TomInstallMessages messages` | Reads the run's messages (default `englishInstallMessage`). |
| `onTrail` | `final void Function(String event)? onTrail` | Hears each step of a run, for the host's debug trail. |
| `onError` | `final void Function(Object error, StackTrace stack, String doing)? onError` | Hears an unexpected error of a run, with what it was doing. |
| `http` | `final TomInstallHttp http` | Fetches a managed download's archive and hash. |
| `platform` | `final TomToolPlatform platform` | The platform whose routes are offered and run. |
| `installable` | `final TomInstallable installable` | The installable whose routes are offered. |
| `searchPath` | `late final String searchPath` | `PATH` as the commands get it and their executables are looked up on. |
| `routes` | `List<TomInstallRoute> get routes` | The platform's routes. |
| `routeAvailability` | `late final Map<String, bool> routeAvailability` | Which of `routes` can run here, by route id: their package managers on `searchPath`. Read once. |

#### Methods

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `resolve` | `String resolve(String name)` | The name's full path on `searchPath` (on Windows also with `.exe`, `.cmd`, `.bat`, app execution aliases such as `winget.exe` included), or the name itself when it is not there or already a path. |
| `run` | `TomInstallRun run(TomInstallRoute route, {Future<void> Function()? onExit})` | Runs the route and answers the run the install help shows; `onExit` runs once it has ended (an error it throws goes to `onError`). |

### TomInstallHttp

`abstract class`. What a managed download fetches over HTTP (default
`TomInstallHttpClient`); a test gives a fake.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `TomInstallHttp` | `const TomInstallHttp()` | A const constructor for subclasses. |

#### Methods

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `getText` | `Future<String> getText(Uri url)` | The text at the URL (the published hash). |
| `download` | `Future<void> download(Uri url, File target, {required bool Function() cancelled, void Function(int received, int? total)? progress})` | Writes what the URL answers into `target`; stops with `TomInstallCancelled` once `cancelled` says so. `progress` hears the bytes received and the total, when known. |

### TomInstallHttpClient

`class`, extends `TomInstallHttp`. `TomInstallHttp` over `dart:io`'s
`HttpClient`, redirects followed (a download server may send each file to a
mirror); an answer other than HTTP 200 throws an `HttpException`.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `TomInstallHttpClient` | `const TomInstallHttpClient()` | The client. |

### TomInstallCancelled

`class`, implements `Exception`. The user stopped the run.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `TomInstallCancelled` | `const TomInstallCancelled()` | The exception. |

### TomLibreOfficeDetector

`class`. LibreOffice detection: where to look, what to read from a copy, the
cross-check, the states. On macOS it reads application bundles; on Linux and
Windows program folders (the `TomLibreOfficeTool.standard` locations). The
minimum version is the platform's. It starts nothing that stays running.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `TomLibreOfficeDetector` | `TomLibreOfficeDetector({String userPath = '', TomToolPlatform? platform, TomLibreOfficeTool tool = TomLibreOfficeTool.standard, List<String>? applicationFolders, List<String>? caskFolders, List<String>? macPortsFolders, List<String>? programFolderPatterns, TomDetectionRunner? run, String? scratch, String? searchPath, String? machineArchitecture, bool useSpotlight = true, Duration crossCheckTimeout = const Duration(seconds: 15)})` | A detector. `userPath` is the user's setting (empty: search); `platform` defaults to the one this runs on; `tool` is the descriptor the search locations and the minimum come from. macOS: `applicationFolders` default to `/Applications` and `~/Applications`, `caskFolders` and `macPortsFolders` to Homebrew's and MacPorts'. Linux and Windows: `programFolderPatterns` default to the descriptor's program folders. `run` runs the short processes (`mdfind`, `lipo`, `codesign`, `xattr`, `spctl`, `soffice`, `reg`); `scratch` holds the cross-check's private profile. |

#### Properties

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `platform` | `final TomToolPlatform platform` | The platform searched for. |
| `tool` | `final TomLibreOfficeTool tool` | The descriptor (locations, minimum versions). |
| `userPath` | `final String userPath` | The user's path setting; empty means *search*. |
| `applicationFolders` | `final List<String> applicationFolders` | The installation folders searched (`LibreOffice.app` in them first). |
| `caskFolders` | `final List<String> caskFolders` | Homebrew's cask folders (*Auto-detect*). |
| `macPortsFolders` | `final List<String> macPortsFolders` | MacPorts' application folders (*Auto-detect*). |
| `useSpotlight` | `final bool useSpotlight` | Whether Spotlight is asked. |
| `crossCheckTimeout` | `final Duration crossCheckTimeout` | The cross-check's timeout. |
| `programFolderPatterns` | `List<(String, String)> get programFolderPatterns` | The program-folder patterns searched on Linux and Windows, with their source names. |
| `minimumVersion` | `String get minimumVersion` | The platform's minimum version. |

#### Static Members

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `bundleId` | `static const String bundleId` | LibreOffice's bundle identifier, `org.libreoffice.script`. |
| `autoDetectNames` | `static final RegExp autoDetectNames` | The bundle names *Auto-detect* takes in the installation folders: `LibreOffice*.app`, `LibreOfficeDev*.app`, `Collabora Office*.app`. |
| `bundleOf` | `static String? bundleOf(String path)` | The `.app` bundle above the path (an executable or a folder inside a bundle), or the path itself when it is one; null when there is none. |
| `programFoldersInRegQuery` | `static List<String> programFoldersInRegQuery(String output)` | The program folders in `reg query <key>`'s output: every `REG_SZ` / `REG_EXPAND_SZ` value whatever its (localized) name, a value naming `soffice.exe` taken as its folder; each folder once, trailing separators dropped. |

#### Methods

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `detect` | `Future<LibreOfficeInstallation> detect()` | The start-up search. macOS: the user's path (its state, no fallback), then `LibreOffice.app` in the installation folders, then Spotlight (the newest usable hit); the first place holding a copy answers. Linux and Windows: the user's path, then the program folders of `programFolderPatterns`, on Windows those the registry names, and `soffice` on `PATH`; the newest usable copy. |
| `autoDetect` | `Future<List<LibreOfficeInstallation>> autoDetect()` | *Auto-detect*, the wider search: every copy found on `PATH`, in the installation folders and one level below them, in Homebrew's casks, MacPorts and Spotlight (Linux and Windows: every program folder, the registry's and every `soffice` on `PATH`), each checked, usable ones first, newest first. A copy reached two ways is listed once. |
| `check` | `Future<LibreOfficeInstallation> check(String path, {String source = 'setting'})` | Checks the copy at the path (a bundle, or a path inside one): what it reads from `Info.plist`, the bundle's parts, the minimum version, the architecture, the signature, quarantine and the cross-check with `soffice --version`. On Linux and Windows it is `checkProgramFolder`. |
| `checkProgramFolder` | `Future<LibreOfficeInstallation> checkProgramFolder(String path, {String source = 'setting'})` | The Linux / Windows check of a program folder (or the installation folder above it, or `soffice` in it): it must hold the platform's program files — a leftover folder does not count — and answer `soffice --version` under a private profile (the version and the cross-check in one; on Windows `program\version.ini`'s `MsiProductVersion` first, when it is there). |
| `registryProgramFolders` | `Future<List<String>> registryProgramFolders()` | The program folders the descriptor's registry keys name (Windows): each key read with `reg query`, parsed by `programFoldersInRegQuery`. A missing key answers nothing. |

### TomDetectionRun

`final class`. The result of a short process detection runs.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `TomDetectionRun` | `const TomDetectionRun(int exitCode, String stdout, String stderr, {bool timedOut = false})` | A result from its parts; `timedOut` when it was stopped. |

#### Properties

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `exitCode` | `final int exitCode` | The exit code (−1 when it could not be started or was stopped). |
| `stdout` | `final String stdout` | Its standard output. |
| `stderr` | `final String stderr` | Its standard error. |
| `timedOut` | `final bool timedOut` | Whether it was stopped at the timeout. |
| `ok` | `bool get ok` | Whether it exited 0 (and was not stopped). |
| `output` | `String get output` | What it printed, both streams, trimmed and joined by a line break. |

## Global Functions and Constants

### Functions

| Function | Signature | Description |
| -------- | --------- | ----------- |
| `installExecutableExists` | `bool installExecutableExists(String path, {required bool windows})` | Whether an executable is at the path: a file, or on Windows also an app execution alias (`winget.exe` in `%LOCALAPPDATA%\Microsoft\WindowsApps` is a reparse point `File.existsSync` does not see). It starts nothing. |
| `installRouteAvailability` | `Map<String, bool> installRouteAvailability(List<TomInstallRoute> routes, {String? searchPath, TomToolPlatform? platform})` | Which of the routes can run here, by route id: a route whose package manager's executables are all on `searchPath` (default `PATH`), or which needs none. On Windows an executable is also looked for with `.exe`, `.cmd` and `.bat`, app execution aliases included. What the install help's `routeAvailability` takes. It starts nothing. |
| `englishInstallMessage` | `String englishInstallMessage(String id, Map<String, Object?> params)` | The English messages of a run, by id (`byHandMessage`, `ownInstallerMessage`, `stoppedMessage`, `commandFailedMessage`, `logUnreadableMessage`, `noDownloadMessage`, `downloadingMessage`, `progressMessage`, `checkingHashMessage`, `hashUnreadableMessage`, `hashMismatchMessage`, `hashMatchesMessage`, `unpackFailedMessage`, `noPackagesMessage`, `packagesMessage`); an unknown id answers itself. |
| `installSearchPath` | `String installSearchPath(String path, TomToolPlatform platform)` | A `PATH` value with the folders a GUI app on the platform often lacks added at its end: on macOS Homebrew's `/opt/homebrew/bin` (Apple silicon) and `/usr/local/bin` (Intel), since an app started from Finder gets launchd's short `PATH`. Other platforms: the value as it is. |
| `elevatedPowerShellArguments` | `List<String> elevatedPowerShellArguments(String executable, List<String> arguments, String logPath)` | The PowerShell arguments that run the executable with its arguments in an elevated PowerShell (`TomInstallElevation.elevatedShell`): `Start-Process powershell -Verb RunAs -Wait -PassThru` asks for the rights (UAC), the elevated shell runs the command with all its output redirected into `logPath` (an elevated window's output cannot be piped back), and its exit code becomes the outer shell's. The inner command goes as `-EncodedCommand`, so no argument needs quoting twice. |
| `decodeInstallLog` | `String decodeInstallLog(List<int> bytes)` | The text of the log an elevated PowerShell wrote: a byte-order mark decides (UTF-16 LE / BE, UTF-8); without one, UTF-16 LE when the second byte is 0, else UTF-8; a malformed byte is replaced, never thrown. |
| `installGlob` | `List<String> installGlob(Directory root, String pattern)` | The files under `root` matching the pattern (`/`-separated segments, `*` within a segment), sorted. |
| `runDetectionProcess` | `Future<TomDetectionRun> runDetectionProcess(String executable, List<String> arguments, {Duration timeout = const Duration(seconds: 15)})` | The default `TomDetectionRunner`: `Process.start`, killed at the timeout. Its output is read as UTF-8, a malformed byte replaced (`reg.exe` answers in the console's code page). A process that cannot be started answers exit code −1 with the error as its standard error. |
| `readPlistStrings` | `Map<String, String> readPlistStrings(String xml)` | The `<key>` / `<string>` pairs of an XML property list (the values the detector reads), entities unescaped, without starting anything. |

### Typedefs

| Typedef | Declaration | Description |
| ------- | ----------- | ----------- |
| `TomInstallMessages` | `typedef TomInstallMessages = String Function(String id, Map<String, Object?> params)` | Reads a run's message by id with its parameters: a host resolves them in its own texts (the ids are the keys under its `install.` section, e.g. `downloadingMessage`); `englishInstallMessage` is the default. |
| `TomInstallProcessStarter` | `typedef TomInstallProcessStarter = Future<Process> Function(String executable, List<String> arguments, {Map<String, String>? environment})` | Starts an install command (default `Process.start`): the install runner's one door to processes, so a test gives a fake command. |
| `TomDetectionRunner` | `typedef TomDetectionRunner = Future<TomDetectionRun> Function(String executable, List<String> arguments, {Duration timeout})` | Runs an executable with its arguments, stopped after the timeout: the seam tests replace. |
