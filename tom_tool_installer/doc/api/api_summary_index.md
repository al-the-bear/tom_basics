# Tom Tool Installer API Reference: Index

Symbol-level API summaries for the public API of `tom_tool_installer`, under
`doc/api/`: one per public library. Each lists every public type, function and
constant of what it mirrors and names every public member.
`buildkit :apisummary --strict` checks them against the code: every public
symbol of `lib/*.dart` named in some summary, and no summary naming API the
package does not declare.

## Table of Contents

- [Quick Navigation](#quick-navigation)
- [Tool Installer Module](#tool-installer-module)
- [IO Module](#io-module)
- [Agent SDK Module](#agent-sdk-module)
- [Testing Module](#testing-module)
- [Alphabetical Class Index](#alphabetical-class-index)
- [Alphabetical Function Index](#alphabetical-function-index)
- [Alphabetical Constant Index](#alphabetical-constant-index)

## Quick Navigation

| Module Reference | Library | Description |
| --- | --- | --- |
| [Tool Installer](api_summary_tool_installer.md) | `tom_tool_installer.dart` | The descriptors (`TomInstallable`), their routes per platform, the install run, and the LibreOffice and Agent SDK descriptors. Pure Dart. |
| [IO](api_summary_io.md) | `io.dart` | Which routes can run here, the route runner, LibreOffice detection. Exports the other two product libraries too. |
| [Agent SDK](api_summary_agent_sdk.md) | `agent_sdk.dart` | The standalone AI server's packaging, release gate, post-install check and installer. |
| [Testing](api_summary_testing.md) | `testing.dart` | Fake processes, a fake HTTP and a route runner for tests. |

The package README explains what the parts are for; the install help and the
confirmation dialog are `tom_tool_installer_ui`'s.

## Tool Installer Module

### Classes

| Class | Description | Link |
| --- | --- | --- |
| `TomInstallable` | An external tool an application installs on the user's request. | [→](api_summary_tool_installer.md#tominstallable) |
| `TomInstallTerms` | The terms a tool is used and installed under. | [→](api_summary_tool_installer.md#tominstallterms) |
| `TomNewerVersionRule` | What an application does with a newer version than the tested one (enum). | [→](api_summary_tool_installer.md#tomnewerversionrule) |
| `TomVersionStatus` | Where a detected version stands against the tested version (enum). | [→](api_summary_tool_installer.md#tomversionstatus) |
| `TomInstallables` | The installables this package describes. | [→](api_summary_tool_installer.md#tominstallables) |
| `TomToolPlatform` | A desktop platform a tool is described for (enum). | [→](api_summary_tool_installer.md#tomtoolplatform) |
| `TomToolPlatformSpec` | What the tool is on one platform. | [→](api_summary_tool_installer.md#tomtoolplatformspec) |
| `TomInstallRoute` | One way to install the tool on one platform. | [→](api_summary_tool_installer.md#tominstallroute) |
| `TomInstallRouteKind` | What a route is (enum). | [→](api_summary_tool_installer.md#tominstallroutekind) |
| `TomInstallElevation` | How a route gets the rights it needs (enum). | [→](api_summary_tool_installer.md#tominstallelevation) |
| `TomPackageManager` | A program a route needs. | [→](api_summary_tool_installer.md#tompackagemanager) |
| `TomManagedDownload` | The archive a managed-download route installs. | [→](api_summary_tool_installer.md#tommanageddownload) |
| `TomDownloadHashCheck` | A hash a managed download is checked against. | [→](api_summary_tool_installer.md#tomdownloadhashcheck) |
| `TomInstallRun` | One run of a route: its output and its end. | [→](api_summary_tool_installer.md#tominstallrun) |
| `TomInstallResult` | How an install run ended. | [→](api_summary_tool_installer.md#tominstallresult) |
| `TomInstallRunController` | What a host builds a run with. | [→](api_summary_tool_installer.md#tominstallruncontroller) |
| `TomLibreOfficeTool` | The LibreOffice descriptor. | [→](api_summary_tool_installer.md#tomlibreofficetool) |
| `LibreOfficeInstallation` | One answer of LibreOffice detection. | [→](api_summary_tool_installer.md#libreofficeinstallation) |
| `LibreOfficeState` | The state of a LibreOffice copy (enum). | [→](api_summary_tool_installer.md#libreofficestate) |

### Functions

| Function | Signature | Description | Link |
| --- | --- | --- | --- |
| `compareToolVersions` | `int compareToolVersions(String a, String b)` | Compares two dotted version numbers. | [→](api_summary_tool_installer.md#functions) |
| `libreOfficeStateMessage` | `String libreOfficeStateMessage(LibreOfficeInstallation installation)` | What detection's state says to the user. | [→](api_summary_tool_installer.md#functions) |

### Global Variables

| Variable | Type | Description | Link |
| --- | --- | --- | --- |
| `kInstallPackagesPlaceholder` | `String` | The packages placeholder in a managed download's commands. | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeMinimumVersion` | `String` | The minimum LibreOffice version on macOS and Windows. | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeMinimumVersionLinux` | `String` | The minimum LibreOffice version on Linux. | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeDownloadUrl` | `String` | LibreOffice's download page, shown with `missing` and `tooOld`. | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeDownloadPage` | `String` | LibreOffice's official download page, the by-hand route. | [→](api_summary_tool_installer.md#constants) |
| `kTdfStableDownloads` | `String` | TDF's stable release folders. | [→](api_summary_tool_installer.md#constants) |
| `kAgentSdkVersion` | `String` | The Agent SDK version the shipped lockfile locks. | [→](api_summary_tool_installer.md#constants) |
| `kAgentSdkTermsUrl` | `String` | Where Anthropic's terms for the Agent SDK are. | [→](api_summary_tool_installer.md#constants) |
| `agentSdkInstallable` | `TomInstallable` | The Claude Agent SDK as an installable. | [→](api_summary_tool_installer.md#constants) |

### Typedefs

| Typedef | Description | Link |
| --- | --- | --- |
| `TomInstallRouteRunner` | Runs a route for the user and reports through the run. | [→](api_summary_tool_installer.md#typedefs) |

## IO Module

### Classes

| Class | Description | Link |
| --- | --- | --- |
| `TomRouteInstaller` | Runs an installable's install routes on the user's confirmed request. | [→](api_summary_io.md#tomrouteinstaller) |
| `TomInstallHttp` | What a managed download fetches over HTTP. | [→](api_summary_io.md#tominstallhttp) |
| `TomInstallHttpClient` | `TomInstallHttp` over `dart:io`'s `HttpClient`. | [→](api_summary_io.md#tominstallhttpclient) |
| `TomInstallCancelled` | The user stopped the run. | [→](api_summary_io.md#tominstallcancelled) |
| `TomLibreOfficeDetector` | LibreOffice detection. | [→](api_summary_io.md#tomlibreofficedetector) |
| `TomDetectionRun` | The result of a short process detection runs. | [→](api_summary_io.md#tomdetectionrun) |

### Functions

| Function | Signature | Description | Link |
| --- | --- | --- | --- |
| `installExecutableExists` | `bool installExecutableExists(String path, {required bool windows})` | Whether an executable is at a path. | [→](api_summary_io.md#functions) |
| `installRouteAvailability` | `Map<String, bool> installRouteAvailability(List<TomInstallRoute> routes, {String? searchPath, TomToolPlatform? platform})` | Which routes can run here. | [→](api_summary_io.md#functions) |
| `englishInstallMessage` | `String englishInstallMessage(String id, Map<String, Object?> params)` | The English messages of a run. | [→](api_summary_io.md#functions) |
| `installSearchPath` | `String installSearchPath(String path, TomToolPlatform platform)` | `PATH` with the folders a GUI app often lacks. | [→](api_summary_io.md#functions) |
| `elevatedPowerShellArguments` | `List<String> elevatedPowerShellArguments(String executable, List<String> arguments, String logPath)` | Runs a command in an elevated PowerShell. | [→](api_summary_io.md#functions) |
| `decodeInstallLog` | `String decodeInstallLog(List<int> bytes)` | The text of an elevated PowerShell's log. | [→](api_summary_io.md#functions) |
| `installGlob` | `List<String> installGlob(Directory root, String pattern)` | The files under a folder matching a pattern. | [→](api_summary_io.md#functions) |
| `runDetectionProcess` | `Future<TomDetectionRun> runDetectionProcess(String executable, List<String> arguments, {Duration timeout})` | The default detection runner. | [→](api_summary_io.md#functions) |
| `readPlistStrings` | `Map<String, String> readPlistStrings(String xml)` | The key / string pairs of an XML property list. | [→](api_summary_io.md#functions) |

### Typedefs

| Typedef | Description | Link |
| --- | --- | --- |
| `TomInstallMessages` | Reads a run's message by id. | [→](api_summary_io.md#typedefs) |
| `TomInstallProcessStarter` | Starts an install command. | [→](api_summary_io.md#typedefs) |
| `TomDetectionRunner` | Runs a short detection process. | [→](api_summary_io.md#typedefs) |

## Agent SDK Module

### Classes

| Class | Description | Link |
| --- | --- | --- |
| `AgentSdkServerInstaller` | Installs the AI server's dependencies into the app's data folder. | [→](api_summary_agent_sdk.md#agentsdkserverinstaller) |
| `AgentSdkServerInstallResult` | What an install ended with. | [→](api_summary_agent_sdk.md#agentsdkserverinstallresult) |
| `AgentSdkServerInstallState` | The installer's state on disk (enum). | [→](api_summary_agent_sdk.md#agentsdkserverinstallstate) |
| `AgentSdkNodeRuntime` | What the installing Node said about itself. | [→](api_summary_agent_sdk.md#agentsdknoderuntime) |
| `AgentSdkPlatformChoice` | Which Claude Code CLI an install will get, or why none. | [→](api_summary_agent_sdk.md#agentsdkplatformchoice) |
| `AgentSdkPayloadVerification` | What the post-install check found. | [→](api_summary_agent_sdk.md#agentsdkpayloadverification) |
| `AgentSdkStagingReport` | What a staging run did. | [→](api_summary_agent_sdk.md#agentsdkstagingreport) |
| `AgentSdkStagingException` | The build cannot stage the server's source. | [→](api_summary_agent_sdk.md#agentsdkstagingexception) |
| `AgentSdkSourceVerification` | What the release gate found. | [→](api_summary_agent_sdk.md#agentsdksourceverification) |
| `AgentSdkMessage` | What the Agent SDK side says, as a code and parameters. | [→](api_summary_agent_sdk.md#agentsdkmessage) |
| `AgentSdkMessageCode` | The codes of `AgentSdkMessage`. | [→](api_summary_agent_sdk.md#agentsdkmessagecode) |

### Functions

| Function | Signature | Description | Link |
| --- | --- | --- | --- |
| `stageAgentSdkServer` | `AgentSdkStagingReport stageAgentSdkServer({required String nodeSourceDir, required String destination})` | Copies the server's source files beside the built executable. | [→](api_summary_agent_sdk.md#functions) |
| `verifyAgentSdkServerSource` | `AgentSdkSourceVerification verifyAgentSdkServerSource({required String sourceDir})` | The release gate. | [→](api_summary_agent_sdk.md#functions) |
| `verifyAgentSdkPayloadFor` | `AgentSdkPayloadVerification verifyAgentSdkPayloadFor({required String payloadDir, required String? expectedPlatform})` | The post-install check. | [→](api_summary_agent_sdk.md#functions) |
| `chooseAgentSdkPlatform` | `AgentSdkPlatformChoice chooseAgentSdkPlatform({required String nodePlatform, required String nodeArch, required Set<String> shipped, String? sdkVersion})` | Which CLI package an install gets. | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkInLockfile` | `({String? version, Set<String> platforms})? agentSdkInLockfile(String lockfile)` | The locked SDK version and its platforms. | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkPlatformFor` | `String? agentSdkPlatformFor({required String operatingSystem, required bool isArm64})` | The SDK's platform suffix for a host. | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkHostPlatform` | `String? get agentSdkHostPlatform` | The platform suffix of this Dart process's machine (test seam). | [→](api_summary_agent_sdk.md#functions) |
| `runAgentSdkCommand` | `Future<int> runAgentSdkCommand(String executable, List<String> arguments, {...})` | The production command runner. | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkNodeMissing` | `AgentSdkMessage agentSdkNodeMissing(LlmNodeResolution node)` | The message for no Node found. | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkNodeNotRunnable` | `AgentSdkMessage agentSdkNodeNotRunnable(String nodeExecutable)` | The message for a Node that cannot run. | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkNodeTooOld` | `AgentSdkMessage agentSdkNodeTooOld(String nodeExecutable, int major)` | The message for a Node that is too old. | [→](api_summary_agent_sdk.md#functions) |

### Global Variables

| Variable | Type | Description | Link |
| --- | --- | --- | --- |
| `agentSdkServerScriptName` | `String` | The server script a packaged app ships. | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkServerPayloadDir` | `String` | The AI server's folder name. | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkServerLockfileName` | `String` | The lockfile `npm ci` installs from. | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkServerSourceFiles` | `List<String>` | The three files a packaged app carries. | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkInstallMarkerName` | `String` | The file an install writes last. | [→](api_summary_agent_sdk.md#constants) |
| `requiredNodeMajorVersion` | `int` | The lowest Node major version accepted. | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkInstallExplanationUrl` | `String` | Where a user reads what Install does. | [→](api_summary_agent_sdk.md#constants) |

### Typedefs

| Typedef | Description | Link |
| --- | --- | --- |
| `AgentSdkCommandRunner` | Runs one command, reporting its output line by line. | [→](api_summary_agent_sdk.md#typedefs) |

## Testing Module

### Classes

| Class | Description | Link |
| --- | --- | --- |
| `FakeInstallStarter` | The install runner's process starter for tests. | [→](api_summary_testing.md#fakeinstallstarter) |
| `FakeInstallProcess` | A process played by the test. | [→](api_summary_testing.md#fakeinstallprocess) |
| `FakeInstallHttp` | A managed download's HTTP for tests. | [→](api_summary_testing.md#fakeinstallhttp) |

### Functions

| Function | Signature | Description | Link |
| --- | --- | --- | --- |
| `testRouteInstaller` | `TomRouteInstaller testRouteInstaller({...})` | A route runner for tests that never runs a real install. | [→](api_summary_testing.md#functions) |

## Alphabetical Class Index

| Class | Module | Link |
| --- | --- | --- |
| `AgentSdkNodeRuntime` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdknoderuntime) |
| `AgentSdkPayloadVerification` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkpayloadverification) |
| `AgentSdkPlatformChoice` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkplatformchoice) |
| `AgentSdkServerInstallResult` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkserverinstallresult) |
| `AgentSdkServerInstallState` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkserverinstallstate) |
| `AgentSdkServerInstaller` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkserverinstaller) |
| `AgentSdkSourceVerification` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdksourceverification) |
| `AgentSdkStagingException` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkstagingexception) |
| `AgentSdkMessage` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkmessage) |
| `AgentSdkMessageCode` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkmessagecode) |
| `AgentSdkStagingReport` | Agent SDK | [→](api_summary_agent_sdk.md#agentsdkstagingreport) |
| `FakeInstallHttp` | Testing | [→](api_summary_testing.md#fakeinstallhttp) |
| `FakeInstallProcess` | Testing | [→](api_summary_testing.md#fakeinstallprocess) |
| `FakeInstallStarter` | Testing | [→](api_summary_testing.md#fakeinstallstarter) |
| `LibreOfficeInstallation` | Tool Installer | [→](api_summary_tool_installer.md#libreofficeinstallation) |
| `LibreOfficeState` | Tool Installer | [→](api_summary_tool_installer.md#libreofficestate) |
| `TomDetectionRun` | IO | [→](api_summary_io.md#tomdetectionrun) |
| `TomDownloadHashCheck` | Tool Installer | [→](api_summary_tool_installer.md#tomdownloadhashcheck) |
| `TomInstallCancelled` | IO | [→](api_summary_io.md#tominstallcancelled) |
| `TomInstallElevation` | Tool Installer | [→](api_summary_tool_installer.md#tominstallelevation) |
| `TomInstallHttp` | IO | [→](api_summary_io.md#tominstallhttp) |
| `TomInstallHttpClient` | IO | [→](api_summary_io.md#tominstallhttpclient) |
| `TomInstallResult` | Tool Installer | [→](api_summary_tool_installer.md#tominstallresult) |
| `TomInstallRoute` | Tool Installer | [→](api_summary_tool_installer.md#tominstallroute) |
| `TomInstallRouteKind` | Tool Installer | [→](api_summary_tool_installer.md#tominstallroutekind) |
| `TomInstallRun` | Tool Installer | [→](api_summary_tool_installer.md#tominstallrun) |
| `TomInstallRunController` | Tool Installer | [→](api_summary_tool_installer.md#tominstallruncontroller) |
| `TomInstallTerms` | Tool Installer | [→](api_summary_tool_installer.md#tominstallterms) |
| `TomInstallable` | Tool Installer | [→](api_summary_tool_installer.md#tominstallable) |
| `TomInstallables` | Tool Installer | [→](api_summary_tool_installer.md#tominstallables) |
| `TomLibreOfficeDetector` | IO | [→](api_summary_io.md#tomlibreofficedetector) |
| `TomLibreOfficeTool` | Tool Installer | [→](api_summary_tool_installer.md#tomlibreofficetool) |
| `TomManagedDownload` | Tool Installer | [→](api_summary_tool_installer.md#tommanageddownload) |
| `TomNewerVersionRule` | Tool Installer | [→](api_summary_tool_installer.md#tomnewerversionrule) |
| `TomPackageManager` | Tool Installer | [→](api_summary_tool_installer.md#tompackagemanager) |
| `TomRouteInstaller` | IO | [→](api_summary_io.md#tomrouteinstaller) |
| `TomToolPlatform` | Tool Installer | [→](api_summary_tool_installer.md#tomtoolplatform) |
| `TomToolPlatformSpec` | Tool Installer | [→](api_summary_tool_installer.md#tomtoolplatformspec) |
| `TomVersionStatus` | Tool Installer | [→](api_summary_tool_installer.md#tomversionstatus) |

## Alphabetical Function Index

| Function | Module | Link |
| --- | --- | --- |
| `agentSdkHostPlatform` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkInLockfile` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkNodeMissing` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkNodeNotRunnable` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkNodeTooOld` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `agentSdkPlatformFor` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `chooseAgentSdkPlatform` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `compareToolVersions` | Tool Installer | [→](api_summary_tool_installer.md#functions) |
| `decodeInstallLog` | IO | [→](api_summary_io.md#functions) |
| `elevatedPowerShellArguments` | IO | [→](api_summary_io.md#functions) |
| `englishInstallMessage` | IO | [→](api_summary_io.md#functions) |
| `installExecutableExists` | IO | [→](api_summary_io.md#functions) |
| `installGlob` | IO | [→](api_summary_io.md#functions) |
| `installRouteAvailability` | IO | [→](api_summary_io.md#functions) |
| `installSearchPath` | IO | [→](api_summary_io.md#functions) |
| `libreOfficeStateMessage` | Tool Installer | [→](api_summary_tool_installer.md#functions) |
| `readPlistStrings` | IO | [→](api_summary_io.md#functions) |
| `runAgentSdkCommand` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `runDetectionProcess` | IO | [→](api_summary_io.md#functions) |
| `stageAgentSdkServer` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `testRouteInstaller` | Testing | [→](api_summary_testing.md#functions) |
| `verifyAgentSdkPayloadFor` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |
| `verifyAgentSdkServerSource` | Agent SDK | [→](api_summary_agent_sdk.md#functions) |

## Alphabetical Constant Index

| Constant | Module | Link |
| --- | --- | --- |
| `agentSdkInstallExplanationUrl` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkInstallMarkerName` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkInstallable` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `agentSdkServerLockfileName` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkServerPayloadDir` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkServerScriptName` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
| `agentSdkServerSourceFiles` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
| `kAgentSdkTermsUrl` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kAgentSdkVersion` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kInstallPackagesPlaceholder` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeDownloadPage` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeDownloadUrl` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeMinimumVersion` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kLibreOfficeMinimumVersionLinux` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `kTdfStableDownloads` | Tool Installer | [→](api_summary_tool_installer.md#constants) |
| `requiredNodeMajorVersion` | Agent SDK | [→](api_summary_agent_sdk.md#constants) |
