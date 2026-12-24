# Changelog

## 0.4.1

- **A run's failures as codes** (webwork agentsdkreasons3): the AI server's
  `credentialRejected`, `runFailed` (no text of its own), `messageUnreadable`,
  `transportFailed`, `runStalled`, and the AI session's
  `sessionStartFailed`, `sessionStopped`, `sessionFailed`, `sessionClosed`.
  New values of `AgentSdkMessageCode`: an exhaustive `switch` over it adds the
  cases (`tom_tool_installer_ui`'s is the one in the workspace).
- `agentSdkRunCause` / `agentSdkFromRunCause`: an `AgentSdkMessage` or the
  gate's `LlmUnavailability` as tom_llm's `LlmCause` and back, so a run
  error's cause crosses an isolate and the trail file and is worded where it
  is shown.

## 0.4.0

- The transports' own reasons are codes of the same vocabulary
  (`tom_core_agentic`): the standalone server's start (`serverScriptNotFound`,
  `configDirFailed`, `serverNoPort`, `serverUnreadableReadyLine`,
  `serverClosedWhileStarting`, `serverExited`, `serverStartTimeout`,
  `notConnected`), the hosted VS Code CLI server (`vsCodeNotServing`,
  `vsCodeWorkspaceNotFound`, `vsCodeWorkspaceAmbiguous`,
  `serverConnectFailed`) and the gate (`noServerReachable`) (webwork
  agentsdkreasons2).

## 0.3.0

- **Breaking:** the Agent SDK server's installer, its checks and its Node
  probe say nothing to a user; every reason, problem and progress step is an
  `AgentSdkMessage` (an `AgentSdkMessageCode` and the parameters its wording
  takes; value equality; `toString` is the developer's form
  `agentSdk.<code> (k: v, ...)`), worded by `tom_tool_installer_ui`
  (`agentSdkMessageText`). Web-safe, exported by `tom_tool_installer.dart`
  and `agent_sdk.dart` (webwork agentsdkreasons1).
- **Breaking:** `agentSdkNodeMissingReason`, `agentSdkNodeNotRunnableReason`
  and `agentSdkNodeTooOldReason` are `agentSdkNodeMissing` (the floor and the
  search's `LlmNodeFinding` values), `agentSdkNodeNotRunnable` and
  `agentSdkNodeTooOld`, answering an `AgentSdkMessage`;
  `agentSdkNodeSearchReport` is gone (the findings are worded by
  `tom_tool_installer_ui`, `agentSdkNodeFindingsText`).
- **Breaking:** `AgentSdkPlatformChoice.refusal`,
  `AgentSdkServerInstallResult.failure`, `AgentSdkStagingException.problem`
  (was `message`) and the `problems` of `AgentSdkSourceVerification` and
  `AgentSdkPayloadVerification` are messages; `AgentSdkServerInstaller.install`
  reports its progress as messages (`onProgress`), npm's own lines as
  `AgentSdkMessageCode.npmOutput`.

## 0.2.1

- `agentSdkNodeSearchReport`: where a Node search looked and what it found,
  said from the findings `tom_llm` 0.2.0 hands out (`LlmNodeResolution.findings`,
  which replace its English `report`); `agentSdkNodeMissingReason` puts it in
  its sentence (webwork 05d_woneb17). Still English, as every sentence of
  `agent_sdk_server.dart` (webwork agentsdkreasons1).

## 0.2.0

- `LibreOfficeInstallation.reasonCode` (`LibreOfficeReason`, one code per
  reason the detector gives) and `reasonParams` (the values its wording
  takes: paths, versions, the failing check's output): the user's wording is
  made where the reason is shown (`tom_tool_installer_ui`). `reason` stays as
  the English developer message for logs. The detector sets all three at
  every site; equality, `hashCode` and `toString` count the code and its
  parameters.
- The auto-detection drops a leftover folder by its code
  (`LibreOfficeReason.notProgramFolder`), not by the message's words.

## 0.1.0

- First version: one install package for external tools. `TomInstallable`
  (publisher, terms, exact version, the newer-version rule, routes per
  platform, `problems`), the routes and runs, `TomRouteInstaller`, LibreOffice
  (`TomLibreOfficeTool`, `TomLibreOfficeDetector`, from `tom_office_editor`;
  the runner from `tom_forge_office_lok`) and the Claude Agent SDK
  (`agentSdkInstallable`, `AgentSdkServerInstaller`, from
  `tom_core_agentic`).
