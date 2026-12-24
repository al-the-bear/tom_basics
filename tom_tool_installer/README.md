# Tom Tool Installer

One place for installing the external tools an application needs but does not
bundle: LibreOffice for the office editor, Anthropic's Claude Agent SDK for the
standalone AI server, other providers' SDKs later. Every install shows who
publishes the tool, under which terms and what goes where, and runs only after
the user confirmed it.

## What it holds

| Part | Library | What |
| --- | --- | --- |
| Descriptors | `tom_tool_installer.dart` | `TomInstallable`: id, name, publisher, terms (`TomInstallTerms`: name, https link, notice), the exact version an application is tested with, what happens with a newer one (`TomNewerVersionRule`: accepted with an *untested version* notice, or refused), and per platform (`TomToolPlatformSpec`) the tested version, where a copy is looked for and the install routes. `problems` names what a descriptor lacks; `TomInstallables.all` lists the ones this package ships, and its tests require each to be complete. |
| Routes | `tom_tool_installer.dart` | `TomInstallRoute`: a package manager (Homebrew, winget, Chocolatey, apt with a PPA, dpkg, rpm), a managed download (an archive fetched, checked against its published SHA-256, unpacked, its packages installed), the application's own installer (npm from a lockfile), or by hand; its commands, its elevation (`TomInstallElevation`), its steps and what it installs where (`installs`). |
| Runs | `tom_tool_installer.dart` | `TomInstallRun` (the output as it comes, the end as `TomInstallResult`) made with `TomInstallRunController`; `TomInstallRouteRunner` is what the install help calls. |
| LibreOffice | `tom_tool_installer.dart`, `io.dart` | `TomLibreOfficeTool.standard` (The Document Foundation, MPL-2.0; tested with 26.8.3.1 on macOS and Windows, 26.8.0 on Linux; a newer version used with an *untested version* notice; never Snap or Flatpak), `LibreOfficeInstallation` and `libreOfficeStateMessage`, and `TomLibreOfficeDetector` (`io.dart`: the user's path, the platform's folders, Spotlight, `PATH`, Homebrew and MacPorts, the cross-check with `soffice --version`, the Windows registry keys). |
| Claude Agent SDK | `tom_tool_installer.dart`, `agent_sdk.dart` | `agentSdkInstallable` (Anthropic PBC, Anthropic's terms, the locked version `kAgentSdkVersion` only), and `AgentSdkServerInstaller`: `npm ci --omit=dev` from the shipped lockfile into the app's data folder with the Node the server runs on, the tree checked (`verifyAgentSdkPayloadFor`) before it replaces the previous one; the packaging's staging and release gate (`stageAgentSdkServer`, `verifyAgentSdkServerSource`). What the server, the transports, a run and an AI session say is an `AgentSdkMessage` (a code and its parameters), worded by `tom_tool_installer_ui`; `agentSdkRunCause` / `agentSdkFromRunCause` carry one, or the gate's `LlmUnavailability`, as a run error's `LlmCause`. |
| Running routes | `io.dart` | `installRouteAvailability` (which routes' package managers are on `PATH`), and `TomRouteInstaller`: runs a confirmed route with its elevation (Chocolatey in an elevated PowerShell, apt/dpkg/rpm through `pkexec`), `PATH` extended by Homebrew's folders on macOS, a managed download hash-checked before anything is unpacked, its output streamed, *Stop* killing it. Its messages are ids a host reads in its own texts (`TomInstallMessages`; English by default). |
| Test doubles | `testing.dart` | `FakeInstallStarter`, `FakeInstallProcess`, `FakeInstallHttp`, `testRouteInstaller`: no test installs anything. |

The install help and the confirmation dialog are `tom_tool_installer_ui`'s
(`tom_ai/modules`).

API reference: [doc/api/api_summary_index.md](doc/api/api_summary_index.md),
one summary per library.

## Usage

```dart
import 'package:tom_tool_installer/io.dart';

final installation = await TomLibreOfficeDetector().detect();
final installer = TomRouteInstaller(installable: TomLibreOfficeTool.standard);
// After the user confirmed a route in the install help:
final run = installer.run(route, onExit: detectAgain);
await run.output.forEach(stdout.write);
final result = await run.result;
```

## Tests

```sh
testkit :test
```

## License

BSD-3-Clause; see [LICENSE](LICENSE). The tools it installs are not part of
it: each comes from its publisher under its publisher's terms, which the
install shows before it runs.
