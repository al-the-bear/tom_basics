# Tom Local Service

Published on pub.dev as [`tom_local_service` 0.1.0](https://pub.dev/packages/tom_local_service).

> Tom Local Service is part of the **Tom framework** by al-the-bear.
> Distributed under the terms in this package's license — see
> [LICENSE](LICENSE).

What a program needs to run as a local service of one user, and what its
clients need to trust it: process hardening, checks of the process at the
other end of a local socket, and a runtime directory only the user can enter.
macOS, Linux and Windows, through FFI.

## Features

- **Process hardening** (`tomLocalHardenProcess`): no core dumps, no
  debugger or memory reader attaching (Linux `PR_SET_DUMPABLE`, macOS
  `PT_DENY_ATTACH`, Windows a process DACL), files created private (umask
  077). `tomLocalHardenServer` adds what a server refuses to start without
  (`tomLocalHardeningGaps`), the Yama ptrace scope and unencrypted swap
  (`tomLocalUnencryptedSwapIn`).
- **Peer checks** (`tomLocalCheckPeer`): the user at the other end of a Unix
  socket (`LOCAL_PEERCRED` / `SO_PEERCRED`), the process owning a loopback TCP
  connection on Windows (its owner SID, or a Windows service's SID).
- **File checks** (`tomLocalCheckFiles`, `tomLocalJudgeFile`): a socket, a
  port file or a directory owned by the user and closed to everyone else
  (`lstat`, so a link is never followed; Windows: the ACL's writers and
  grantees, `tomLocalWindowsOnlyWriters`, `tomLocalWindowsOnlyGranted`).
- **Service checks** (`tomLocalJudgeService`): the process answering a
  client is the user's and runs one of the executables the client expects;
  `TomLocalSystemEndpointInspector` measures it, `tomLocalUntrustedAdvice`
  says what to do about a refusal.
- **The runtime directory** (`TomLocalRuntime`): per user, `0700` (Windows:
  the user and SYSTEM), a single-instance lock, an info file and port files
  written atomically. `tomLocalRuntimeDirectories` lists the candidates per
  OS (an override variable may list several), `tomLocalRuntimeDirectory`
  names the one a service binds in (the first), and
  `tomLocalFindRuntimeDirectory` the one a client uses (the first holding
  the endpoint, else the first), so the two meet whatever their
  environments say.
- **The data directory** (`tomLocalDataDirectory`,
  `tomLocalPrepareDataDirectory`): the per-OS place for a program's data,
  created private.

> **Status:** the API is unstable. Version numbers are publishing counters;
> any release may break you.

The package depends on `ffi` and `crypto` alone. Every check answers a
judgement from recorded facts (`TomLocalFileFacts`, `TomLocalEndpointFacts`)
beside the function that measures them, so the decisions are tested on every
OS and the measurements on the OS they belong to.

## Usage

```dart
import 'dart:io';

import 'package:tom_local_service/tom_local_service.dart';

Future<void> main() async {
  tomLocalHardenProcess();
  final runtime = TomLocalRuntime.forApp('demo');
  await runtime.prepare();
  await runtime.acquire(); // TomLocalAlreadyRunning when another one runs
  final socket = runtime.path('client.sock');
  final server = await ServerSocket.bind(
    InternetAddress(socket, type: InternetAddressType.unix),
    0,
  );
  tomLocalOwnerOnly([socket]);
  // ... serve; a client checks before it sends anything:
  //   tomLocalCheckFiles([('client socket', socket, 'socket')]);
  //   tomLocalCheckPeer(connection);
  await server.close();
  await runtime.release();
}
```

The example (`example/tom_local_service_example.dart`) runs a service and its
client in one process and checks each step. The guide is
[doc/local_service.md](doc/local_service.md).

## Per OS

| | macOS | Linux | Windows |
| --- | --- | --- | --- |
| Hardening | core dumps off, `PT_DENY_ATTACH`, umask | core dumps off, not dumpable, umask | process DACL without memory access |
| Peer | `LOCAL_PEERCRED`, `proc_pidpath` | `SO_PEERCRED`, `/proc/<pid>/exe` | `GetExtendedTcpTable`, the process token's SID and image |
| Files | owner and mode | owner and mode | the ACL's writers and grantees |
| Runtime directory | `$TMPDIR`, then `/tmp/<name>-<uid>` | `$XDG_RUNTIME_DIR`, then `/run/user/<uid>` when it is the user's own, then `/tmp/<name>-<uid>` | `%LOCALAPPDATA%` |

## Limits

- A check sees who is at the other end now; it does not authenticate a
  remote party. Use it for local endpoints of one user.
- On Windows the peer of a TCP connection is found through the TCP table,
  which a process of the same user can read; the service's SID is what
  tells services apart (`tomLocalWindowsServiceSid`).
- Hardening on Linux depends on what the kernel allows (Yama, seccomp);
  `tomLocalHardeningGaps` says what is missing instead of failing silently.

## Tests

`testkit :test` runs the hardening of a child process, the peer and file
checks on real sockets and files, the service decisions from recorded facts,
the runtime directory with its lock held by another process, the data
directory per OS and the example. They run on macOS, Linux and Windows.

## License

BSD-3-Clause, see [LICENSE](LICENSE).
