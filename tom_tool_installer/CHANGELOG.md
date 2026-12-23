# Changelog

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
