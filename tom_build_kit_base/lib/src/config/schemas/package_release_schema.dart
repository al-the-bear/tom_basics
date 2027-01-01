/// The schemas of `package:` (a project's `buildkit.yaml`) and `release:`
/// (a `buildkit_master.yaml`, its top level or a `scopes:` entry). The
/// typed readers (`package_release_config.dart`) check what depends on the
/// kind.
library;

import '../package_release_config.dart' show releaseKinds;
import '../project_tools.dart' show toolNamePattern;
import '../schema_node.dart';

const _strings = SchemaNode(
  type: 'array',
  items: SchemaNode(type: 'string', minLength: 1),
);

const _copies = SchemaNode(
  description:
      'Files copied into the package: `from` relative to the project, `to` relative to the package root (`{platform}`, `{arch}` allowed).',
  type: 'array',
  items: SchemaNode(
    type: 'object',
    additionalProperties: false,
    required: ['from', 'to'],
    properties: {
      'from': SchemaNode(type: 'string', minLength: 1),
      'to': SchemaNode(type: 'string', minLength: 1),
    },
  ),
);

/// `package:` of a `buildkit.yaml`.
const packageSchema = SchemaNode(
  description:
      'How the project is packaged: `buildkit :package` builds each kind declared (`--only` one), `--platform` narrows it to one target, `--install` installs a VSIX, `--reinstall-for-testing` writes the reinstall marker first, `--sign` signs (MSIX, macOS: with notarisation).',
  type: 'object',
  additionalProperties: false,
  properties: {
    'vsix': SchemaNode(
      description:
          'A VS Code extension, one VSIX per target platform (`vsce package --target`).',
      type: 'object',
      additionalProperties: false,
      properties: {
        'platforms': _strings,
        'prepare': SchemaNode(
          description:
              'Shell commands run first in the project folder (`npm run compile`).',
          type: 'array',
          items: SchemaNode(type: 'string', minLength: 1),
        ),
        'binaries': _copies,
        'output': SchemaNode(
          description:
              'The VSIX, relative to the project (`{name}`, `{version}`, `{platform}`).',
          type: 'string',
          defaultValue: 'build/vsix/{name}-{platform}.vsix',
        ),
        'reinstall-marker': SchemaNode(
          description:
              'The file `--reinstall-for-testing` writes the time into (`~/.vscode-tom-test-reinstall`).',
          type: 'string',
        ),
      },
    ),
    'deb': SchemaNode(
      description:
          'A Debian package per architecture, built with `dpkg-deb` (in `container` when it is not on the PATH).',
      type: 'object',
      additionalProperties: false,
      required: ['name', 'maintainer', 'description'],
      properties: {
        'name': SchemaNode(type: 'string', minLength: 1),
        'version': SchemaNode(type: 'string'),
        'maintainer': SchemaNode(type: 'string', minLength: 1),
        'description': SchemaNode(type: 'string', minLength: 1),
        'architectures': _strings,
        'depends': _strings,
        'section': SchemaNode(type: 'string'),
        'priority': SchemaNode(type: 'string'),
        'files': _copies,
        'output': SchemaNode(type: 'string', defaultValue: 'build/deb'),
        'container': SchemaNode(
          description: 'A Docker image dpkg-deb runs in (`ubuntu:24.04`).',
          type: 'string',
        ),
      },
    ),
    'msix': SchemaNode(
      description:
          'A Windows MSIX package (`makeappx pack`), signed with `signtool` and `--sign`.',
      type: 'object',
      additionalProperties: false,
      required: ['identity', 'publisher', 'display-name', 'executable'],
      properties: {
        'identity': SchemaNode(type: 'string', minLength: 1),
        'publisher': SchemaNode(type: 'string', minLength: 1),
        'display-name': SchemaNode(type: 'string', minLength: 1),
        'executable': SchemaNode(type: 'string', minLength: 1),
        'version': SchemaNode(type: 'string'),
        'architecture': SchemaNode(type: 'string'),
        'files': _copies,
        'output': SchemaNode(type: 'string', defaultValue: 'build/msix'),
        'certificate': SchemaNode(
          description:
              'The `.pfx` signing certificate; its password from `TOM_MSIX_CERT_PASSWORD`.',
          type: 'string',
        ),
      },
    ),
    'macos': SchemaNode(
      description:
          'A macOS app zipped for download; with `--sign` signed (hardened runtime), notarised and stapled first.',
      type: 'object',
      additionalProperties: false,
      required: ['app'],
      properties: {
        'app': SchemaNode(type: 'string', minLength: 1),
        'identity': SchemaNode(type: 'string'),
        'entitlements': SchemaNode(type: 'string'),
        'notarize-profile': SchemaNode(
          description: 'The `xcrun notarytool` keychain profile.',
          type: 'string',
        ),
        'output': SchemaNode(type: 'string'),
      },
    ),
  },
);

/// `release:` of a `buildkit_master.yaml`.
const releaseSchema = SchemaNode(
  description:
      'What a release of the repository publishes, by name: `buildkit :release --kind <kind> [<name>]` runs the entries of that kind (`--dry-run`: every check, nothing published). Paths are relative to the repository\'s folder.',
  type: 'object',
  propertyNames: SchemaNode(pattern: toolNamePattern),
  additionalProperties: SchemaNode(
    type: 'object',
    additionalProperties: false,
    required: ['kind'],
    properties: {
      'kind': SchemaNode(
        description:
            'snapshot: a repository\'s committed tree (or a workspace) as one commit in a public repository; apt: Debian packages into an APT repository (reprepro); vsix: assets of a GitHub release; website: build, test and push the built tree.',
        enumValues: releaseKinds,
      ),
      'description': SchemaNode(
        description:
            'What the release is; in an apt entry the Description of each suite, `{suite}` replaced by the suite\'s name.',
        type: 'string',
      ),
      'source': SchemaNode(type: 'string'),
      'workspace': SchemaNode(type: 'string'),
      'url': SchemaNode(type: 'string'),
      'clone': SchemaNode(type: 'string'),
      'branch': SchemaNode(type: 'string', defaultValue: 'main'),
      'allow': SchemaNode(type: 'string'),
      'suites': _strings,
      'architectures': _strings,
      'origin': SchemaNode(type: 'string'),
      'key': SchemaNode(type: 'string'),
      'key-name': SchemaNode(
        description:
            'apt: the base name of the exported public key files (`<key-name>.gpg`, `.asc`); default the origin.',
        type: 'string',
      ),
      'gnupg': SchemaNode(type: 'string'),
      'debs': _strings,
      'extra-files': _copies,
      'repository': SchemaNode(type: 'string', pattern: r'^[^/\s]+/[^/\s]+$'),
      'tag': SchemaNode(type: 'string'),
      'title': SchemaNode(type: 'string'),
      'files': _strings,
      'version-tag': SchemaNode(type: 'string'),
      'version-file': SchemaNode(
        description:
            'vsix, apt: the file `{version}` comes from (`package.json`, `pubspec.yaml`); in `version-tag:` (vsix) and `debs:` (apt).',
        type: 'string',
      ),
      'build': _strings,
      'test': _strings,
      'dir': SchemaNode(type: 'string'),
      'keep': _strings,
    },
  ),
);
