// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Every install shows the publisher, the terms and what goes where, and
/// needs the user's confirmation (legal question L-3): so every installable
/// this package ships names them, and one that does not is caught here.
library;

import 'package:test/test.dart';
import 'package:tom_tool_installer/tom_tool_installer.dart';

TomInstallable _with({
  String publisher = 'Publisher',
  String termsName = 'Terms',
  String termsUrl = 'https://example.com/terms',
  String notice = 'Not bundled.',
  String version = '1.0.0',
  String? installs = 'the tool into /opt/tool',
}) => TomInstallable(
  id: 'tool',
  name: 'Tool',
  publisher: publisher,
  terms: TomInstallTerms(name: termsName, url: termsUrl, notice: notice),
  version: version,
  platforms: {
    TomToolPlatform.linux: TomToolPlatformSpec(
      platform: TomToolPlatform.linux,
      minimumVersion: version,
      routes: [
        TomInstallRoute(
          id: 'linux-apt',
          label: 'apt',
          platform: TomToolPlatform.linux,
          kind: TomInstallRouteKind.packageManager,
          installs: installs,
        ),
      ],
    ),
  },
);

void main() {
  test('TTI-1: every installable the package ships is complete: publisher, '
      'terms with an https link and a notice, an exact version, and what '
      'every runnable route installs where', () {
    expect(TomInstallables.all.map((i) => i.id), [
      'libreoffice',
      'claude-agent-sdk',
    ]);
    for (final installable in TomInstallables.all) {
      expect(installable.problems, isEmpty, reason: installable.id);
    }
  });

  test('TTI-2: an installable without publisher, terms or version is '
      'refused', () {
    expect(_with().problems, isEmpty);
    expect(_with(publisher: ' ').problems, contains('tool: no publisher'));
    expect(_with(termsName: '').problems, contains('tool: no terms'));
    expect(
      _with(termsUrl: 'http://example.com').problems,
      contains('tool: no https link to the terms'),
    );
    expect(_with(notice: '').problems, contains('tool: no terms notice'));
    expect(_with(version: '').problems, contains('tool: no version'));
    expect(
      _with(installs: null).problems,
      contains('tool: route linux-apt does not say what it installs where'),
    );
  });

  test('TTI-3: LibreOffice carries its tested versions and accepts a newer '
      'one with an untested-version notice (WF-12 (b))', () {
    const lo = TomLibreOfficeTool.standard;
    expect(lo.publisher, 'The Document Foundation');
    expect(lo.terms.name, 'MPL-2.0');
    expect(lo.version, '26.8.3.1');
    expect(lo.minimumVersion(TomToolPlatform.macos), '26.8.3.1');
    expect(lo.minimumVersion(TomToolPlatform.windows), '26.8.3.1');
    expect(lo.minimumVersion(TomToolPlatform.linux), '26.8.0');
    expect(
      lo.versionStatus('26.8.3.1', TomToolPlatform.macos),
      TomVersionStatus.tested,
    );
    expect(
      lo.versionStatus('27.2.0.1', TomToolPlatform.macos),
      TomVersionStatus.newerUntested,
    );
    expect(lo.accepts('27.2.0.1', TomToolPlatform.macos), isTrue);
    expect(
      lo.untestedNotice('27.2.0.1', TomToolPlatform.macos),
      'LibreOffice 27.2.0.1 is newer than the tested 26.8.3.1: it is used, '
      'but it has not been tested with this app.',
    );
    expect(lo.untestedNotice('26.8.3.1', TomToolPlatform.macos), isNull);
    expect(
      lo.versionStatus('26.2.7.2', TomToolPlatform.macos),
      TomVersionStatus.tooOld,
    );
    expect(lo.accepts('26.2.7.2', TomToolPlatform.macos), isFalse);
    // Snap and Flatpak are never offered for LibreOffice.
    for (final platform in TomToolPlatform.values) {
      for (final route in lo.routes(platform)) {
        expect(
          route.commandLines.join(' '),
          isNot(matches(RegExp(r'\b(snap|flatpak)\b'))),
          reason: route.id,
        );
      }
    }
  });

  test('TTI-4: the Agent SDK is Anthropic\'s, under Anthropic\'s terms, at the '
      'locked version only; its route is the app\'s own npm installer', () {
    expect(agentSdkInstallable.publisher, 'Anthropic PBC');
    expect(agentSdkInstallable.terms.url, kAgentSdkTermsUrl);
    expect(agentSdkInstallable.version, kAgentSdkVersion);
    expect(
      agentSdkInstallable.versionStatus('0.4.0', TomToolPlatform.linux),
      TomVersionStatus.newerRefused,
    );
    for (final platform in TomToolPlatform.values) {
      final route = agentSdkInstallable.routes(platform).single;
      expect(route.kind, TomInstallRouteKind.ownInstaller);
      expect(route.runnable, isTrue);
      expect(route.commandLines.single, startsWith('npm ci'));
    }
  });
}
