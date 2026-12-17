// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Local services for Tom programs — a program that runs a service on the
/// user's machine and talks to it over a socket:
///
/// - process hardening (`tomLocalHardenProcess`, `tomLocalHardenServer`):
///   no core dumps, not dumpable or attachable, private files, the memory
///   lock and the swap check, per OS, with a report of what was achieved;
/// - local-IPC checks before a client sends anything: the runtime
///   directory and the socket are the user's alone (`tomLocalCheckFiles`),
///   the process answering runs as the user (`tomLocalCheckPeer`) and is the
///   service executable expected (`tomLocalJudgeService`);
/// - the runtime directory (`TomLocalRuntime`): per user, 0700, a
///   single-instance lock, an info file and endpoint files;
/// - Windows access lists (`tomLocalWindowsAclOf`,
///   `tomLocalRestrictWindowsDirectory`) and the per-OS data directory
///   (`tomLocalDataDirectory`, `tomLocalPrepareDataDirectory`).
library;

export 'src/data_directory.dart';
export 'src/hardening.dart';
export 'src/peer_check.dart';
export 'src/runtime.dart';
export 'src/service_trust.dart';
export 'src/windows_acl.dart';
