# A local service and its clients

A local service runs as one user and serves that user's programs through a
socket on the same machine. Two things must hold: nobody else gets at the
service's memory or files, and a client talks to the service it means and not
to a process that took its place. This package gives each side what it needs.

## The service

### Harden the process first

```dart
final achieved = tomLocalHardenProcess();
```

The map says which measure took: `noCoreDumps`, `notDumpable` (Linux),
`notAttachable` (macOS), `memoryAccessDenied` (Windows), `privateFiles`
(umask 077). A server that keeps secrets calls `tomLocalHardenServer()`
instead and refuses to start on what `tomLocalHardeningGaps` reports, each gap
with the measure and how to fix it (a sysctl, a unit setting). Swap that is not
encrypted is reported by `tomLocalUnencryptedSwapIn`.

A Windows service that runs as an account of its own for one user calls
`tomLocalAllowPeerQuery(userSid, serviceSid)`: the user may then read who the
service's process runs as, which its clients check, and nothing that reaches
the process's memory.

### The runtime directory

```dart
final runtime = TomLocalRuntime.forApp('demo');
await runtime.prepare();   // created 0700, or checked when it is there
await runtime.acquire();   // TomLocalAlreadyRunning: another instance runs
await runtime.writeInfo({'version': '1.0.0'});
```

`tomLocalRuntimeDirectory` names the place: `$TMPDIR/<name>` on macOS,
`$XDG_RUNTIME_DIR/<name>` on Linux, `%LOCALAPPDATA%\<name>\run` on Windows, or
an override variable. `prepare` refuses a directory another user owns or others
can enter. On Windows the directory's ACL grants the user and SYSTEM alone
(`tomLocalRestrictWindowsDirectory`), and the accounts `windowsAlso` names
beside them (the account of a Windows service an installer made for the
user).

The lock is held for the life of the process; `release` gives it back, and a
process that dies gives it back with it. `writeFile` and `writePort` write
atomically, so a client never reads half a file.

### The endpoint

On macOS and Linux the endpoint is a Unix socket in the runtime directory,
made the user's alone with `tomLocalOwnerOnly`. On Windows it is a loopback
TCP port, written to a port file of the runtime directory.

## The client

Before it sends anything, a client checks:

1. **The files:** `tomLocalCheckFiles` with the runtime directory and the
   socket or port file — each the user's and closed to everyone else, never
   through a link. `TomLocalEndpointMissing` means no service runs.
2. **The peer:** `tomLocalCheckPeer` on the connected socket — the process at
   the other end runs as this user (on Windows: as this user or as the named
   Windows service, `windowsServiceName`).
3. **The program**, when it matters which one answers: the facts
   `TomLocalSystemEndpointInspector` measures, judged by
   `tomLocalJudgeService` against the executables the client expects.

A refusal is a `TomLocalUntrustedException` naming the reason
(`TomLocalUntrustedReason`: owner, mode, peer user, peer executable);
`tomLocalUntrustedAdvice` turns it into a sentence for the user.

## Testing the decisions

Each check splits into measuring and judging. The judgements take recorded
facts (`TomLocalFileFacts`, `TomLocalEndpointFacts`, `TomLocalServicePeer`),
so a test states what another OS would report and checks the decision there.
The inspectors (`TomLocalClientInspector`, `TomLocalEndpointInspector`) can be
replaced by a test's own.

## The data directory

`tomLocalDataDirectory(name: 'Demo', xdgName: 'demo')` is
`~/Library/Application Support/Demo` on macOS, `%LOCALAPPDATA%\Demo` on
Windows and `$XDG_DATA_HOME/demo` (or `~/.local/share/demo`) elsewhere;
`tomLocalPrepareDataDirectory` creates it private, or makes an existing one
the user's alone, and says what it did (`created`, `tightened`); on Windows
`windowsAlso` names accounts it may grant as well.
