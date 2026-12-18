# Changelog

## 0.1.1

- **Accounts also allowed on Windows:** `tomLocalRestrictWindowsDirectory`
  (`also`), `TomLocalRuntime` and `TomLocalRuntime.forApp` (`windowsAlso`)
  and `tomLocalPrepareDataDirectory` (`windowsAlso`) keep and accept the
  accounts named beside the user and SYSTEM, e.g. the account of a Windows
  service an installer made for the user.

## 0.1.0

- **Process hardening:** `tomLocalHardenProcess`, `tomLocalHardenServer`,
  `tomLocalHardeningGaps`, `tomLocalUnencryptedSwapIn`, and on Windows
  `tomLocalAllowPeerQuery` and `tomLocalEnableDebugPrivilege`.
- **Peer and file checks:** `tomLocalCheckPeer`, `tomLocalCheckFiles`,
  `tomLocalJudgeFile`, `tomLocalPeerUser`, `tomLocalOwnerOnly`, the Windows
  TCP owner, process SID and image, and service SIDs.
- **Service checks:** `tomLocalJudgeService`, `tomLocalJudgeEndpointFiles`,
  `tomLocalJudgeServicePeer`, `TomLocalSystemEndpointInspector`,
  `tomLocalUntrustedAdvice`.
- **Windows ACLs:** `tomLocalWindowsAclOf`, `tomLocalWindowsOnlyWriters`,
  `tomLocalWindowsOnlyGranted`, `tomLocalRestrictWindowsDirectory`.
- **The runtime directory:** `TomLocalRuntime` (per user, single-instance
  lock, info and port files) and `tomLocalRuntimeDirectory`.
- **The data directory:** `tomLocalDataDirectory`,
  `tomLocalPrepareDataDirectory`.
- Taken from the Tom Secrets Manager's local service, generalised.
