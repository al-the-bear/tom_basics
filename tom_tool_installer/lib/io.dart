// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The `dart:io` side of the installer: which routes can run here
/// ([installRouteAvailability]), the route runner ([TomRouteInstaller]),
/// LibreOffice detection ([TomLibreOfficeDetector]) and the Agent SDK
/// server's installer ([AgentSdkServerInstaller]).
library;

export 'tom_tool_installer.dart';

export 'src/io/agent_sdk_server.dart';
export 'src/io/detection_process.dart';
export 'src/io/install_support.dart';
export 'src/io/libreoffice_detector.dart';
export 'src/io/route_installer.dart';
