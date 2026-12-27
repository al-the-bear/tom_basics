# Changelog

## 0.2.0

- **One runtime-directory rule for a service and its clients:**
  `tomLocalRuntimeDirectories` lists the candidates in order. On Linux,
  `/run/user/<uid>/<name>` comes between `$XDG_RUNTIME_DIR/<name>` and
  `/tmp/<name>-<uid>` when `/run/user/<uid>` is a directory of the user's
  own, closed to everyone else (logind makes it at a login; an SSH session
  or a system service may not have `XDG_RUNTIME_DIR` set). The override
  variable may list several directories (`:`, `;` on Windows).
  `tomLocalRuntimeDirectory` is the first candidate (where a service
  binds); `tomLocalFindRuntimeDirectory` and `TomLocalRuntime.forApp`'s
  `endpoint` take the first candidate holding the endpoint, else the
  first (where a client looks).
- On Linux without `XDG_RUNTIME_DIR`, a service now binds in
  `/run/user/<uid>/<name>` when that folder is the user's own, where it
  bound in `/tmp/<name>-<uid>` before.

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
