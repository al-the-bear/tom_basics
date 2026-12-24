# Tom Tool Installer API Reference: Agent SDK Module

The symbol-level reference of `package:tom_tool_installer/agent_sdk.dart`:
what a packaged app carries of the standalone AI server, and the installer
that turns it into a runnable server on the user's machine.

## Table of Contents

- [Overview](#overview)
- [Class Hierarchy](#class-hierarchy)
- [Classes](#classes)
  - [AgentSdkServerInstaller](#agentsdkserverinstaller)
  - [AgentSdkServerInstallResult](#agentsdkserverinstallresult)
  - [AgentSdkServerInstallState](#agentsdkserverinstallstate)
  - [AgentSdkNodeRuntime](#agentsdknoderuntime)
  - [AgentSdkPlatformChoice](#agentsdkplatformchoice)
  - [AgentSdkPayloadVerification](#agentsdkpayloadverification)
  - [AgentSdkStagingReport](#agentsdkstagingreport)
  - [AgentSdkStagingException](#agentsdkstagingexception)
  - [AgentSdkSourceVerification](#agentsdksourceverification)
  - [AgentSdkMessage](#agentsdkmessage)
  - [AgentSdkMessageCode](#agentsdkmessagecode)
- [Global Functions and Constants](#global-functions-and-constants)

## Overview

The standalone AI transport runs a Node script that imports Anthropic's Claude
Agent SDK. The script is BSD-3-Clause; the SDK is proprietary, licensed under
Anthropic's terms, and is not redistributed inside an application. So a
packaged app carries exactly three files of the server — the script, its
`package.json` and its `package-lock.json` (`agentSdkServerSourceFiles`) — in
`<app-executable-dir>/ai/`, and no `node_modules`. The SDK and its
dependencies are installed by the user, on their machine, under Anthropic's
terms, when they press Install in the availability notice:
`AgentSdkServerInstaller` runs `npm ci --omit=dev` from the shipped lockfile
into the app's own data folder, then checks what npm produced.

The installer runs npm with the Node the server will run on, because the SDK
runs the Claude Code CLI as a native binary from a per-platform package that
npm selects by the installing Node's `process.platform` and `process.arch` —
the same two values the SDK resolves the binary by at run time. It does not
fetch or provide a Node runtime (Node is a prerequisite the user supplies,
checked against `requiredNodeMajorVersion`), and it never installs on its own
initiative: only an explicit user action starts it.

Sources:

| Source | File declares |
| --- | --- |
| `lib/src/io/agent_sdk_server.dart` | Everything in this document but the messages. |
| `lib/src/agent_sdk/agent_sdk_message.dart` | `AgentSdkMessage`, `AgentSdkMessageCode` (web-safe, also exported by `tom_tool_installer.dart`). |
| `lib/src/agent_sdk/agent_sdk_cause.dart` | `agentSdkRunCause`, `agentSdkFromRunCause` (web-safe, also exported by `tom_tool_installer.dart`). |

Every reason, problem and progress step the module reports is an
`AgentSdkMessage` — a code and the parameters its wording takes. The package
says nothing to a user: `tom_tool_installer_ui` words the messages
(`agentSdkMessageText`), and their `toString` is the developer's form for logs
and command-line tools.

`agent_sdk.dart` also exports `installable.dart`, `install_route.dart` and the
Agent SDK's installable (`agentSdkInstallable`, `kAgentSdkVersion`,
`kAgentSdkTermsUrl`), documented in
[api_summary_tool_installer.md](api_summary_tool_installer.md). `io.dart`
exports this module too.

The module has three sides:

- **The build side** (the packaging): `stageAgentSdkServer` copies the three
  source files beside the built executable; `verifyAgentSdkServerSource` is the
  release gate.
- **The user's side** (the post-install check): `verifyAgentSdkPayloadFor`
  checks that an installed tree can run.
- **The installer**: `AgentSdkServerInstaller` with its result, its state and
  the Node it probes.

## Class Hierarchy

```text
Object
├── AgentSdkServerInstaller (final)
├── AgentSdkServerInstallResult (final)
├── AgentSdkNodeRuntime (final)
├── AgentSdkPlatformChoice (final)
├── AgentSdkPayloadVerification (final)
├── AgentSdkStagingReport (final)
├── AgentSdkSourceVerification (final)
└── AgentSdkStagingException (final, implements Exception)

Enums: AgentSdkServerInstallState.

Typedefs: AgentSdkCommandRunner.
```

## Classes

### AgentSdkServerInstaller

`final class`. Installs the AI server's dependencies into the app's data
folder, on the user's request. `sourceDir` holds the three shipped files;
`installDir` is `<app-data>/ai`, where the runnable server ends up. The install
is built in a sibling directory and moved into place only after it passed
`verifyAgentSdkPayloadFor`, so an interrupted or failed install leaves the
previous state — installed or not — exactly as it was. The Node the install
runs with is not a property of the installer but of each `install`: the
transport's resolution, the one the server will run on.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkServerInstaller` | `AgentSdkServerInstaller({required String sourceDir, required String installDir, List<String>? npmCommand, AgentSdkCommandRunner? runCommand})` | The installer. `npmCommand` is the npm command as executable plus leading arguments, or null to use the npm that ships with the Node the install is given (falling back to `npm` on `PATH`); `runCommand` defaults to `runAgentSdkCommand`. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `sourceDir` | `final String sourceDir` | The shipped server source: the packaged app's `ai/` folder, or a source checkout's `tom_core_agentic/node`. |
| `installDir` | `final String installDir` | Where the server is installed: `<app-data>/ai`. |
| `serverScript` | `String get serverScript` | The server script the transport runs once installed. |
| `state` | `AgentSdkServerInstallState get state` | Whether the server is installed and current: a handful of stats and one lockfile comparison; called from a probe, never from the availability gate. |

#### Static Members

| Member | Declaration | Description |
| --- | --- | --- |
| `installDirFor` | `static String installDirFor(String appDataDirectory)` | The `<app-data>/ai` directory for an app data directory. |

#### Methods

| Member | Declaration | Description |
| --- | --- | --- |
| `install` | `Future<AgentSdkServerInstallResult> install({required LlmNodeResolution node, void Function(AgentSdkMessage step)? onProgress})` | Installs the server on the Node `node` (tom_llm) resolved: checks the shipped source, probes the Node (the same messages as the transport's probe when none is found, it cannot run or it is too old), reads the locked SDK and its platforms, chooses the CLI (`chooseAgentSdkPlatform`), runs `npm ci --omit=dev --no-audit --no-fund` in a staging folder with that Node first on `PATH`, checks the tree, writes the install marker and moves it into place. Never throws; every failure is an outcome with a message for the user, and every one leaves the previous install alone. `onProgress` receives a message per step and every line npm writes (`AgentSdkMessageCode.npmOutput`). |

### AgentSdkServerInstallResult

`final class`. What `AgentSdkServerInstaller.install` ended with.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkServerInstallResult.failed` | `const AgentSdkServerInstallResult.failed(AgentSdkMessage failure, {AgentSdkPayloadVerification? verification})` | A failed install with its message for the user (and the post-install check, when it ran). |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `ok` | `final bool ok` | Whether the server is installed and passed its post-install check. |
| `failure` | `final AgentSdkMessage? failure` | Why not, as a message `tom_tool_installer_ui` words; null when `ok`. |
| `platform` | `final String? platform` | The CLI platform installed, e.g. `darwin-arm64`; null on failure. |
| `sdkVersion` | `final String? sdkVersion` | The Agent SDK version installed; null on failure. |
| `verification` | `final AgentSdkPayloadVerification? verification` | The post-install check, when it ran. |

### AgentSdkServerInstallState

`enum`. The installer's state as of the last look at the disk.

#### Values

| Member | Declaration | Description |
| --- | --- | --- |
| `notInstalled` | `notInstalled` | Nothing installed, or an install that never finished. |
| `outdated` | `outdated` | Installed, but from a different lockfile than this app carries — an app update moved the SDK, and the old tree is not what this server expects. |
| `installed` | `installed` | Installed from this app's lockfile, and checked. |

### AgentSdkNodeRuntime

`final class`. What the installing Node said about itself.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkNodeRuntime` | `const AgentSdkNodeRuntime({required String version, required int? major, required String platform, required String arch, required String execPath})` | A runtime from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `version` | `final String version` | `process.versions.node`, e.g. `22.22.3`. |
| `major` | `final int? major` | The major version, or null when `version` is not that shape. |
| `platform` | `final String platform` | `process.platform` (`darwin`, `linux`, `win32`). |
| `arch` | `final String arch` | `process.arch` (`arm64`, `x64`). |
| `execPath` | `final String execPath` | `process.execPath`: the interpreter's absolute path. |

### AgentSdkPlatformChoice

`final class`. Which Claude Code CLI an install will get, or why it can get
none. Made by `chooseAgentSdkPlatform` (it has no public constructor).

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `platform` | `final String? platform` | The SDK platform suffix npm will install (`darwin-arm64`, …), or null when `refusal` is set. |
| `refusal` | `final AgentSdkMessage? refusal` | Why no CLI can be installed for this Node (`platformUnsupported`, `platformWindowsOnArm`, `platformNotShipped`; the wording names the remedy); null when `platform` is set. |
| `ok` | `bool get ok` | Whether a CLI was chosen. |

### AgentSdkPayloadVerification

`final class`. What `verifyAgentSdkPayloadFor` found: a list of problems
rather than a throw on the first one, so fixing three faults takes one
install, not three.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkPayloadVerification` | `const AgentSdkPayloadVerification({required String payloadDir, required List<AgentSdkMessage> problems, required List<String> cliPlatforms, required String? expectedPlatform})` | A verification from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `payloadDir` | `final String payloadDir` | The directory that was checked. |
| `problems` | `final List<AgentSdkMessage> problems` | Everything wrong with it, in the order checked. Empty means runnable. |
| `cliPlatforms` | `final List<String> cliPlatforms` | The platform CLI packages actually present, by suffix, sorted. |
| `expectedPlatform` | `final String? expectedPlatform` | The platform the install was expected to carry, or null for "any one". |
| `ok` | `bool get ok` | Whether the installed server can run. |

### AgentSdkStagingReport

`final class`. What a staging run (`stageAgentSdkServer`) did, so a build log
says something a human can check.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkStagingReport` | `const AgentSdkStagingReport({required String destination, required List<String> files, required int byteCount})` | A report from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `destination` | `final String destination` | Where the source files were written. |
| `files` | `final List<String> files` | The files written, by name. |
| `byteCount` | `final int byteCount` | Bytes written. |

### AgentSdkStagingException

`final class`, implements `Exception`. Thrown when the build cannot stage the
server's source. A build failure, never a runtime one: at run time a missing
server is the availability gate.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkStagingException` | `const AgentSdkStagingException(AgentSdkMessage problem)` | The exception with its problem. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `problem` | `final AgentSdkMessage problem` | What is missing (`stagingSourceMissing`, `stagingFileMissing`). |

### AgentSdkSourceVerification

`final class`. What `verifyAgentSdkServerSource` found: everything wrong with
the AI server source a build carries. Empty `problems` means shippable.

#### Constructors

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkSourceVerification` | `const AgentSdkSourceVerification({required String sourceDir, required List<AgentSdkMessage> problems})` | A verification from its parts. |

#### Properties

| Member | Declaration | Description |
| --- | --- | --- |
| `sourceDir` | `final String sourceDir` | The directory that was checked. |
| `problems` | `final List<AgentSdkMessage> problems` | Everything wrong with it, in the order checked. |
| `ok` | `bool get ok` | Whether the build's AI server source is shippable. |

### AgentSdkMessage

`final class`. One thing the Agent SDK side says, as a value: its code and the
parameters its wording takes. Equal when the codes are and the parameters hold
the same values (lists, sets and maps by content). `toString` is the
developer's form, `agentSdk.<code> (k: v, ...)`, never a sentence.

| Member | Declaration | Description |
| --- | --- | --- |
| `AgentSdkMessage` | `const AgentSdkMessage(AgentSdkMessageCode code, [Map<String, Object?> params = const {}])` | A message with its parameters. |
| `code` | `final AgentSdkMessageCode code` | What is said. |
| `params` | `final Map<String, Object?> params` | The values its wording takes, by name. |

### AgentSdkMessageCode

`enum`. The codes, each documented with the parameters it takes: the Node
(`nodeMissing`, `nodeNotRunnable`, `nodeTooOld`); the CLI choice
(`platformUnsupported`, `platformWindowsOnArm`, `platformNotShipped`);
staging (`stagingSourceMissing`, `stagingFileMissing`); the release gate
(`sourceMissing`, `sourceFileMissing`, `sourceFileEmpty`,
`lockfileWithoutSdk`, `lockfileWithoutPlatforms`, `sourceCarriesNodeModules`,
`sourceCarriesSdk`); the post-install check (`payloadNotInstalled`,
`scriptMissing`, `scriptEmpty`, `manifestMissing`, `manifestEmpty`,
`sdkNotInstalled`, `sdkManifestUnreadable`, `sdkNoEntryPoint`,
`sdkEntryPointMissing`, `sdkEntryPointEmpty`, `sdkPeerMissing`, `cliNone`,
`cliWrongPlatform`, `cliForeignPlatforms`, `cliMissing`, `cliEmpty`,
`cliNotExecutable`); install failures (`installSourceMissing`,
`installLockfileWithoutSdk`, `installPrepareFailed`, `npmNotRunnable`,
`npmFailed`, `installCheckFailed`, `installMoveFailed`); progress
(`checkingNode`, `installing`, `runningNpm`, `npmOutput`, `checkingInstall`,
`installed`); and the install state as a transport reports it
(`serverNotInstalled`, `serverOutdated`, `installedOutsideApp`,
`nothingToInstall`, `installRunning`); the transports' own reasons, as
`tom_core_agentic` records them: the standalone server's start
(`serverScriptNotFound`, `configDirFailed`, `serverNoPort`,
`serverUnreadableReadyLine`, `serverClosedWhileStarting`, `serverExited`,
`serverStartTimeout`, `notConnected`), the hosted VS Code CLI server
(`vsCodeNotServing`, `vsCodeWorkspaceNotFound`, `vsCodeWorkspaceAmbiguous`,
`serverConnectFailed`) and the gate (`noServerReachable`); a run's failures
(`credentialRejected`, `runFailed`, `messageUnreadable`, `transportFailed`,
`runStalled`) and an AI session's (`sessionStartFailed`, `sessionStopped`,
`sessionFailed`, `sessionClosed`), which `tom_core_agentic` carries as a run
error's cause.

## Global Functions and Constants

### Functions

| Function | Signature | Description |
| --- | --- | --- |
| `stageAgentSdkServer` | `AgentSdkStagingReport stageAgentSdkServer({required String nodeSourceDir, required String destination})` | Copies the server's three source files from `nodeSourceDir` into `destination`, the `ai/` folder beside the built executable. `destination` is replaced, not merged, and no `node_modules` is ever copied. Throws `AgentSdkStagingException` when the source folder or a file is missing. |
| `verifyAgentSdkServerSource` | `AgentSdkSourceVerification verifyAgentSdkServerSource({required String sourceDir})` | The release gate: checks that a build's `ai/` folder carries exactly what a release may ship of the AI server. Missing: no folder, a source file missing or empty, a lockfile that does not lock the SDK or whose SDK declares no platform CLI packages. Too much: a `node_modules`, or anything of the Agent SDK anywhere in the folder. |
| `verifyAgentSdkPayloadFor` | `AgentSdkPayloadVerification verifyAgentSdkPayloadFor({required String payloadDir, required String? expectedPlatform})` | The post-install check: whether an installed AI server holds a tree the transport can run — the script and manifest present and non-empty, the SDK's entry point (read from its manifest's `main`) and its `peerDependencies` installed, a CLI package for `expectedPlatform` (on Linux also its `-musl` twin) and no other, each CLI binary present, non-empty and executable. `expectedPlatform` null means "any one CLI"; a tree with no CLI at all is a problem either way. A caller checking for this Dart host passes `agentSdkHostPlatform`. |
| `chooseAgentSdkPlatform` | `AgentSdkPlatformChoice chooseAgentSdkPlatform({required String nodePlatform, required String nodeArch, required Set<String> shipped, String? sdkVersion})` | Decides which Claude Code CLI package an install for a Node reporting `nodePlatform` / `nodeArch` (`process.platform`, `process.arch`) gets, from the platform suffixes the locked SDK ships. Never "nothing": a Node the SDK ships no CLI for is refused (`refusal`) before anything is downloaded. Windows on ARM refuses rather than falling back to the x64 CLI, naming an x64 Node as the remedy. |
| `agentSdkInLockfile` | `({String? version, Set<String> platforms})? agentSdkInLockfile(String lockfile)` | The locked SDK version and the platform suffixes it ships a CLI for, read from a `package-lock.json`'s text; null when the lockfile does not lock the SDK (or is no JSON object). |
| `agentSdkPlatformFor` | `String? agentSdkPlatformFor({required String operatingSystem, required bool isArm64})` | The Agent SDK's name for a host's platform package suffix — `darwin-arm64`, `linux-x64`, `win32-x64` — or null for a host it ships no CLI for. It answers for the Dart process; the installer asks the Node it will run instead. |
| `agentSdkHostPlatform` | `@visibleForTesting String? get agentSdkHostPlatform` | Top-level getter: the platform suffix for the machine this Dart process is running on. A test seam for suites checking a payload on the machine that built it. |
| `runAgentSdkCommand` | `Future<int> runAgentSdkCommand(String executable, List<String> arguments, {required String workingDirectory, required Map<String, String> environment, required void Function(String line) onOutput})` | The production `AgentSdkCommandRunner`: `Process.start` with no shell (except a Windows `npm.cmd` fallback, whose arguments are constants), standard input closed, both output streams reported line by line; answers the exit code. |
| `agentSdkNodeMissing` | `AgentSdkMessage agentSdkNodeMissing(LlmNodeResolution node)` | A search that found no Node at or above the floor (`nodeMissing`: `floor`, and `findings`, the resolution's `LlmNodeFinding` values). |
| `agentSdkNodeNotRunnable` | `AgentSdkMessage agentSdkNodeNotRunnable(String nodeExecutable)` | A Node that cannot be run at all (`nodeNotRunnable`: `path`, `floor`). |
| `agentSdkRunCause` | `LlmCause? agentSdkRunCause(Object? value)` | `value` as a run error's cause (tom_llm's `LlmCause`): an `AgentSdkMessage` is `agentSdk.<code>` with its parameters (nested messages and sets converted), the gate's `LlmUnavailability` is `llm.unavailable` with one `llm.unavailableTransport` per transport, an `LlmCause` is returned as it is; null for anything else. Web-safe, also exported by `tom_tool_installer.dart`. |
| `agentSdkFromRunCause` | `Object? agentSdkFromRunCause(LlmCause cause)` | The value a cause stands for: the `AgentSdkMessage` or the `LlmUnavailability` `agentSdkRunCause` made; null for a cause of another vocabulary or a code this version does not know. |
| `agentSdkNodeTooOld` | `AgentSdkMessage agentSdkNodeTooOld(String nodeExecutable, int major)` | A Node below `requiredNodeMajorVersion` (`nodeTooOld`: `path`, `major`, `floor`). |

### Typedefs

| Typedef | Declaration | Description |
| --- | --- | --- |
| `AgentSdkCommandRunner` | `typedef AgentSdkCommandRunner = Future<int> Function(String executable, List<String> arguments, {required String workingDirectory, required Map<String, String> environment, required void Function(String line) onOutput})` | Runs one command and reports its output line by line; returns its exit code; throws `ProcessException` when the command cannot be started. The seam the installer's suite replaces. |

### Constants

| Constant | Type | Description |
| --- | --- | --- |
| `agentSdkServerScriptName` | `String` | `agent_sdk_server.js`: the file a packaged app ships and the standalone transport runs; the packaging, the verifier and the transport name the same file through it. |
| `agentSdkServerPayloadDir` | `String` | `ai`: the name of the AI server's folder both beside the app executable (the server's source) and in the app's data folder (the runnable server). |
| `agentSdkServerLockfileName` | `String` | `package-lock.json`: the lockfile the shipped source carries and `npm ci` installs from. |
| `agentSdkServerSourceFiles` | `List<String>` | The three files a packaged app carries of the AI server, and the only ones: the script, `package.json` and the lockfile. |
| `agentSdkInstallMarkerName` | `String` | `.agent_sdk_install.json`: the file an install writes last, after its tree passed the post-install check; its presence is what "installed" means. |
| `requiredNodeMajorVersion` | `int` | The lowest Node major version the shipped server and the Agent SDK accept: tom_llm's `llmRequiredNodeMajorVersion`, so the discovery that picks a Node and the probe that checks one enforce the same floor. |
| `agentSdkInstallExplanationUrl` | `String` | Where a user is sent to read what Install does and why it is needed: the "Installing the server" section of `tom_core_agentic`'s README. |
