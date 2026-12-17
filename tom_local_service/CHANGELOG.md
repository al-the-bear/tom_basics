# Changelog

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
