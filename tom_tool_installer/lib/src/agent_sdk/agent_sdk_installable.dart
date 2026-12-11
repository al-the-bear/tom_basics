// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Anthropic's Claude Agent SDK as an installable: what the standalone AI
/// server needs and an application installs on the user's request, from the
/// lockfile it ships (`AgentSdkServerInstaller` in `agent_sdk.dart`).
library;

import '../install_route.dart';
import '../installable.dart';

/// The Agent SDK version the shipped lockfile locks (tom_core_agentic's
/// `node/package-lock.json`; its packaging test keeps the two equal).
const kAgentSdkVersion = '0.3.286';

/// Where Anthropic's terms for the Agent SDK are.
const kAgentSdkTermsUrl =
    'https://code.claude.com/docs/en/legal-and-compliance';

const _node = TomPackageManager(
  id: 'node',
  name: 'Node.js',
  executables: ['node'],
  homepage: 'https://nodejs.org/',
);

TomToolPlatformSpec _spec(TomToolPlatform platform) => TomToolPlatformSpec(
  platform: platform,
  minimumVersion: kAgentSdkVersion,
  routes: [
    TomInstallRoute(
      id: 'agent-sdk-npm-ci-${platform.name}',
      label: 'npm ci from the shipped lockfile',
      platform: platform,
      kind: TomInstallRouteKind.ownInstaller,
      commands: const [
        ['npm', 'ci', '--omit=dev', '--no-audit', '--no-fund'],
      ],
      packageManager: _node,
      versionOffered: kAgentSdkVersion,
      installs:
          'The Claude Agent SDK $kAgentSdkVersion and its dependencies, '
          'exactly as the shipped package-lock.json locks them, from the npm '
          'registry into the app\'s data folder (<app data>/ai)',
      steps: const [
        'npm downloads the Agent SDK and its dependencies (about a quarter '
            'of a gigabyte) with the Node.js the AI server runs on.',
        'The installed server is checked before it replaces the previous '
            'one; a failed install leaves everything as it was.',
      ],
    ),
  ],
);

/// The Claude Agent SDK the standalone AI server runs on.
final agentSdkInstallable = TomInstallable(
  id: 'claude-agent-sdk',
  name: 'Claude Agent SDK',
  publisher: 'Anthropic PBC',
  terms: const TomInstallTerms(
    name: 'Anthropic\'s terms for the Claude Agent SDK',
    url: kAgentSdkTermsUrl,
    notice:
        'The Claude Agent SDK is proprietary software of Anthropic, used under '
        'Anthropic\'s terms. It is not bundled with this app: Install '
        'downloads it onto this machine under those terms.',
  ),
  version: kAgentSdkVersion,
  // The lockfile pins one version; another is not this server's.
  newerVersions: TomNewerVersionRule.refuse,
  platforms: {
    for (final platform in TomToolPlatform.values) platform: _spec(platform),
  },
);
