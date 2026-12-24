// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// One place for installing external tools an application needs but does not
/// bundle (LibreOffice, the Claude Agent SDK, other providers' SDKs): each is
/// a [TomInstallable] naming its publisher, its terms, the exact version an
/// application is tested with, and per platform where a copy is looked for
/// and the routes that install it. Pure Dart and web-safe; detection, the
/// route runner and the Agent SDK installer are in `io.dart`, the install
/// help and the terms confirmation in `tom_tool_installer_ui`, which also
/// words the Agent SDK side's [AgentSdkMessage] values.
library;

export 'src/agent_sdk/agent_sdk_cause.dart';
export 'src/agent_sdk/agent_sdk_installable.dart';
export 'src/agent_sdk/agent_sdk_message.dart';
export 'src/install_route.dart';
export 'src/install_run.dart';
export 'src/installable.dart';
export 'src/installables.dart';
export 'src/libreoffice/libreoffice_installation.dart';
export 'src/libreoffice/libreoffice_tool.dart';
