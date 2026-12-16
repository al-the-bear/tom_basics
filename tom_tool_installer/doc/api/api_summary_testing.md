# Tom Tool Installer API Reference: Testing Module

The symbol-level reference of `package:tom_tool_installer/testing.dart`: test
doubles for the route runner, with processes and HTTP played by the test, so
no test installs anything (`dart:io`).

## Table of Contents

- [Overview](#overview)
- [Class Hierarchy](#class-hierarchy)
- [Classes](#classes)
  - [FakeInstallStarter](#fakeinstallstarter)
  - [FakeInstallProcess](#fakeinstallprocess)
  - [FakeInstallHttp](#fakeinstallhttp)
- [Global Functions and Constants](#global-functions-and-constants)

## Overview

`testRouteInstaller` builds a `TomRouteInstaller`
([api_summary_io.md](api_summary_io.md)) whose processes come from a
`FakeInstallStarter` and whose HTTP is a `FakeInstallHttp`. The test plays
each process as it starts (`FakeInstallStarter.onStart`: write output, create
files, exit) and reads back what was started and fetched.

Sources:

| Source | File declares |
| ------ | ------------- |
| `lib/testing.dart` | `FakeInstallProcess`, `FakeInstallStarter`, `FakeInstallHttp`, `testRouteInstaller` |

`testing.dart` declares these itself and re-exports nothing; a test imports
`io.dart` beside it for the runner's types.

## Class Hierarchy

```text
Object
├── FakeInstallStarter
├── FakeInstallProcess (implements Process, dart:io)
└── TomInstallHttp (abstract, io.dart)
    └── FakeInstallHttp
```

## Classes

### FakeInstallStarter

`class`. The install runner's process starter for tests (a
`TomInstallProcessStarter` through `call`): every start is recorded in
`started`; `onStart` plays the process (by default it stays running until the
test ends it). Nothing is ever really run.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `FakeInstallStarter` | `FakeInstallStarter({void Function(FakeInstallProcess process)? onStart})` | A starter; `onStart` plays each process as it starts. |

#### Properties

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `onStart` | `void Function(FakeInstallProcess process)? onStart` | Plays a process as it starts (write output, create files, exit). |
| `started` | `final List<FakeInstallProcess> started` | The processes started, in order. |

#### Methods

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `call` | `Future<Process> call(String executable, List<String> arguments, {Map<String, String>? environment})` | The starter the runner takes: records a new `FakeInstallProcess`, plays it with `onStart` and answers it. |

### FakeInstallProcess

`class`, implements `Process` (`dart:io`). A process the install runner
started, played by the test: `out` and `err` write to its output, `exit` ends
it; `kill` ends it with −15. Its `pid` is 4242.

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `FakeInstallProcess` | `FakeInstallProcess(String executable, List<String> arguments, Map<String, String>? environment)` | The process the executable with its arguments was started as, with its environment. |

#### Properties

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `executable` | `final String executable` | What the runner started. |
| `arguments` | `final List<String> arguments` | Its arguments. |
| `environment` | `final Map<String, String>? environment` | The environment it was given. |
| `killed` | `bool killed` | Whether `kill` was called. |
| `exited` | `bool get exited` | Whether it has ended. |
| `stdinClosed` | `bool get stdinClosed` | Whether its standard input was closed (nothing is typed into an install). |

#### Methods

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `out` | `void out(String text)` | Writes the text to its standard output. |
| `err` | `void err(String text)` | Writes the text to its standard error. |
| `exit` | `void exit(int code)` | Ends it with the code, closing its output; later calls are ignored. |
| `kill` | `bool kill([ProcessSignal signal = ProcessSignal.sigterm])` | Records the kill and ends it with −15. |

### FakeInstallHttp

`class`, extends `TomInstallHttp`. A managed download's HTTP for tests:
`files` answers downloads, `texts` the hash; every URL asked for is recorded
in `requests`. A URL in neither map throws an `HttpException` (HTTP 404).

#### Constructors

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `FakeInstallHttp` | `FakeInstallHttp({Map<String, List<int>> files = const {}, Map<String, String> texts = const {}})` | The fake. |

#### Properties

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `files` | `final Map<String, List<int>> files` | What a download of a URL writes. |
| `texts` | `final Map<String, String> texts` | What a URL's text is. |
| `requests` | `final List<String> requests` | The URLs asked for, in order. |

#### Methods

| Member | Declaration | Description |
| ------ | ----------- | ----------- |
| `getText` | `Future<String> getText(Uri url)` | Records the URL and answers its text from `texts`. |
| `download` | `Future<void> download(Uri url, File target, {required bool Function() cancelled, void Function(int received, int? total)? progress})` | Records the URL, throws `TomInstallCancelled` when `cancelled` says so, writes its bytes from `files` into `target` and reports them as complete. |

## Global Functions and Constants

### Functions

| Function | Signature | Description |
| -------- | --------- | ----------- |
| `testRouteInstaller` | `TomRouteInstaller testRouteInstaller({FakeInstallStarter? starter, TomInstallHttp? http, TomToolPlatform platform = TomToolPlatform.macos, Set<String> executables = const {'/opt/homebrew/bin/brew'}, TomInstallable installable = TomLibreOfficeTool.standard, TomInstallMessages? messages})` | A route runner for tests on `platform` installing `installable`: processes through `starter` (default a `FakeInstallStarter` whose processes exit 1), `PATH` `/usr/bin:/bin` and only `executables` on disk (default Homebrew's `brew`), HTTP through `http` (default a `FakeInstallHttp` with nothing to answer), the English messages unless `messages` is given. It never runs a real install. |
