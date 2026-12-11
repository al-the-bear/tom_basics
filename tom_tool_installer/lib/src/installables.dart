// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

import 'agent_sdk/agent_sdk_installable.dart';
import 'installable.dart';
import 'libreoffice/libreoffice_tool.dart';

/// The installables this package describes. Its tests require each to be
/// complete (`TomInstallable.problems` empty): a publisher, terms with a
/// link, an exact version, and what every runnable route installs where.
abstract final class TomInstallables {
  static final List<TomInstallable> all = [
    TomLibreOfficeTool.standard,
    agentSdkInstallable,
  ];
}
