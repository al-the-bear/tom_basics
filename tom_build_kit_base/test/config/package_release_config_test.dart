/// `package:` of `buildkit.yaml` and `release:` of `buildkit_master.yaml`
/// (top level and `scopes:` entries): typed reading, the problems they
/// report, and the schemas' declarations.
///
/// Test IDs: AIBBAS-PKR-1..5.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _package = '''
package:
  vsix:
    platforms: [darwin-arm64, linux-x64]
    prepare: [npm run compile]
    binaries:
      - {from: "../../../tom_binaries/tom/{platform}/tom_bs", to: "bin/{platform}/tom_bs"}
    reinstall-marker: ~/.vscode-tom-test-reinstall
  deb:
    name: tom-secrets-manager
    maintainer: Alexis Kyaw <al@example.com>
    description: The secrets manager.
    architectures: [amd64, arm64]
    depends: [libsecret-1-0]
    files:
      - {from: "build/linux/{arch}/release/bundle", to: "/opt/tom-secrets-manager"}
    container: ubuntu:24.04
  msix:
    identity: AlTheBear.TomSecretsManager
    publisher: CN=Al the Bear
    display-name: Tom Secrets Manager
    executable: tom_secrets_app.exe
    certificate: windows/signing.pfx
  macos:
    app: build/macos/Build/Products/Release/Demo.app
    identity: "Developer ID Application: Al (TEAM)"
    notarize-profile: tom-notary
''';

const _master = '''
release:
  uam-public:
    kind: snapshot
    source: tom_uam
    url: https://github.com/al-the-bear/tom_uam_public.git
    allow: "UAM-[0-9]{3}-"
  container:
    kind: snapshot
    workspace: tom_agent_container
scopes:
  - scope: app_secrets_manager
    release:
      apt:
        kind: apt
        url: https://github.com/al-the-bear/tom_apt_repository.git
        suites: [stable, testing]
        key: 4D2EAD97
        origin: Tom Secrets Manager
        key-name: tom-secrets-manager
        description: 'Tom Secrets Manager ({suite}; in development)'
        debs: ['tom_secrets_build/release/{version}/deb/*.deb']
        version-file: tom_secrets_app/pubspec.yaml
        extra-files: [{from: tom_secrets_build/tool/index.html, to: index.html}]
  - scope: tom_ai/vscode
    release:
      extension:
        kind: vsix
        repository: al-the-bear/tom_binaries
        tag: vscode-extension-latest
        files: [tom_vscode_extension/build/vsix/*.vsix]
        version-tag: vscode-extension-v{version}
        version-file: tom_vscode_extension/package.json
      site:
        kind: website
        build: [./run_build.sh]
        dir: website/build/jaspr
        url: https://github.com/al-the-bear/enterprise-web-content.git
        keep: [CNAME]
''';

ConfigFile _file(ConfigFileKind kind, String text) => ConfigFile(
  kind: kind,
  path: kind == ConfigFileKind.project
      ? 'p/buildkit.yaml'
      : 'buildkit_master.yaml',
  absolutePath: '/r/x.yaml',
  raw: (plainJson(loadYaml(text))! as Map).cast<String, Object?>(),
);

void main() {
  test('AIBBAS-PKR-1: package: is read typed, each kind [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = ProjectConfig.read(
      _file(ConfigFileKind.project, _package),
      problems: problems,
    );
    expect(problems, isEmpty);
    final pkg = config.package!;
    expect(pkg.kinds, ['vsix', 'deb', 'msix', 'macos']);
    expect(pkg.vsix!.platforms, ['darwin-arm64', 'linux-x64']);
    expect(pkg.vsix!.binaries.single.to, 'bin/{platform}/tom_bs');
    expect(pkg.vsix!.output, VsixPackage.defaultOutput);
    expect(pkg.vsix!.reinstallMarker, '~/.vscode-tom-test-reinstall');
    expect(pkg.deb!.architectures, ['amd64', 'arm64']);
    expect(pkg.deb!.files.single.to, '/opt/tom-secrets-manager');
    expect(pkg.deb!.container, 'ubuntu:24.04');
    expect(pkg.deb!.section, 'utils');
    expect(pkg.msix!.displayName, 'Tom Secrets Manager');
    expect(pkg.msix!.architecture, 'x64');
    expect(pkg.macos!.notarizeProfile, 'tom-notary');
  });

  test('AIBBAS-PKR-2: a package kind that breaks its rules is left out with '
      'its problems [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = ProjectConfig.read(
      _file(ConfigFileKind.project, '''
package:
  deb: {name: x}
  vsix: {platforms: darwin-arm64, binaries: [{from: a}]}
  rpm: {}
'''),
      problems: problems,
    );
    expect(config.package!.kinds, isEmpty);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'package: unknown kind `rpm` (vsix, deb, msix, macos)',
      'package.vsix: `platforms` is no list',
      'package.vsix: `binaries` entries are {from, to}',
      'package.deb: `maintainer` is missing',
      'package.deb: `description` is missing',
    ]);
  });

  test('AIBBAS-PKR-3: release: is read at the top level and per repository '
      'scope [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = WorkspaceConfig.read(
      _file(ConfigFileKind.master, _master),
      problems: problems,
    );
    expect(problems, isEmpty);
    expect(config.release.keys, ['uam-public', 'container']);
    expect(config.release['uam-public']!.source, 'tom_uam');
    expect(config.release['uam-public']!.allow, 'UAM-[0-9]{3}-');
    expect(config.release['container']!.workspace, 'tom_agent_container');
    final apt = config.scopes[0].release['apt']!;
    expect(apt.kind, 'apt');
    expect(apt.suites, ['stable', 'testing']);
    expect(apt.architectures, ['amd64', 'arm64']);
    expect(apt.extraFiles.single.to, 'index.html');
    expect(apt.keyName, 'tom-secrets-manager');
    expect(apt.versionFile, 'tom_secrets_app/pubspec.yaml');
    expect(apt.debs, ['tom_secrets_build/release/{version}/deb/*.deb']);
    expect(apt.origin, 'Tom Secrets Manager');
    expect(
      apt.suiteDescription('testing', fallback: 'x'),
      'Tom Secrets Manager (testing; in development)',
    );
    expect(
      config.release['uam-public']!.suiteDescription('stable', fallback: 'O'),
      config.release['uam-public']!.description.isEmpty
          ? 'O'
          : config.release['uam-public']!.description,
    );
    final vsix = config.scopes[1].release['extension']!;
    expect(vsix.repository, 'al-the-bear/tom_binaries');
    expect(vsix.versionTag, 'vscode-extension-v{version}');
    final site = config.scopes[1].release['site']!;
    expect(site.build, ['./run_build.sh']);
    expect(site.keep, ['CNAME']);
    expect(site.branch, 'main');
  });

  test('AIBBAS-PKR-4: a release entry that breaks its kind\'s rules is left '
      'out with its problems [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = WorkspaceConfig.read(
      _file(ConfigFileKind.master, '''
release:
  both: {kind: snapshot, workspace: w, url: u}
  neither: {kind: snapshot}
  apt: {kind: apt, url: u, tag: t}
  odd: {kind: ftp}
'''),
      problems: problems,
    );
    expect(config.release, isEmpty);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'release.both: a snapshot names either `workspace` or `url`',
      'release.neither: a snapshot names either `workspace` or `url`',
      'release.apt: `tag` is no key of a apt release',
      'release.apt: `suites` is missing',
      'release.apt: `key` is missing',
      'release.apt: `debs` is missing',
      'release.odd: `kind` is none of snapshot, apt, vsix, website',
    ]);
  });

  test('AIBBAS-PKR-5: the schemas declare package: and release: (top level '
      'and scopes) [2026-12-25]', () {
    expect(
      validateSchema(
        buildkitSchema,
        (plainJson(loadYaml(_package))! as Map).cast<String, Object?>(),
      ),
      isEmpty,
    );
    expect(
      validateSchema(
        buildkitMasterSchema,
        (plainJson(loadYaml(_master))! as Map).cast<String, Object?>(),
      ),
      isEmpty,
    );
    final bad = validateSchema(buildkitMasterSchema, {
      'release': {
        'x': {'kind': 'ftp'},
        'y': {'kind': 'vsix', 'repository': 'no-owner'},
      },
    });
    expect(bad.map((v) => v.pointer).toSet(), {
      '/release/x/kind',
      '/release/y/repository',
    });
    expect(
      validateSchema(buildkitSchema, {
        'package': {'rpm': <String, Object?>{}},
      }).map((v) => v.pointer),
      ['/package/rpm'],
    );
  });
}
