// The manifests (lib/src/manifests.dart): the version a manifest declares —
// rewritten, raised (never moved back) and read in every format (the tests
// moved with the code) — and writeManifest, whose text in every format reads
// back the facts it was given.
import 'dart:convert';

import 'package:test/test.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';
import 'package:yaml/yaml.dart';

const _spec = ManifestSpec(
  name: 'sample_pkg',
  version: '1.2.3',
  description: 'A sample: generated, with a colon',
  license: 'BSD-3-Clause',
  repository: 'https://github.com/al-the-bear/sample',
  dependencies: {'zeta': '^2.0.0', 'alpha': '^1.0.0'},
  devDependencies: {'test': '^1.25.6'},
  languageConstraint: '^3.11.0',
  group: 'net.example',
  banner: 'GENERATED — do not edit by hand.',
);

void main() {
  group('rewriteManifestVersion', () {
    test('pubspec version line', () {
      const src = 'name: foo\nversion: 0.0.0\n\nenvironment:\n  sdk: ^3.11.4\n';
      final out = rewriteManifestVersion(src, ManifestFormat.pubspec, '1.0.0');
      expect(out, contains('version: 1.0.0'));
      expect(out, isNot(contains('0.0.0')));
    });

    test('pyproject version', () {
      const src = '[project]\nname = "foo"\nversion = "0.0.0"\n';
      final out = rewriteManifestVersion(
        src,
        ManifestFormat.pyproject,
        '1.0.0',
      );
      expect(out, contains('version = "1.0.0"'));
    });

    test('package.json version', () {
      const src = '{\n  "name": "foo",\n  "version": "0.0.0"\n}\n';
      final out = rewriteManifestVersion(
        src,
        ManifestFormat.packageJson,
        '1.0.0',
      );
      expect(out, contains('"version": "1.0.0"'));
    });

    test('Cargo.toml rewrites the package version, not later ones', () {
      const src =
          '[package]\nname = "foo"\nversion = "0.0.0"\n\n'
          '[dependencies]\nserde = { version = "1.0" }\n';
      final out = rewriteManifestVersion(
        src,
        ManifestFormat.cargoToml,
        '2.0.0',
      );
      expect(out, contains('name = "foo"\nversion = "2.0.0"'));
      // The dependency version is untouched (replaceFirst).
      expect(out, contains('serde = { version = "1.0" }'));
    });

    test('go version constant gets a v-prefix', () {
      const src = 'package somv0\n\nconst Version = "v0.0.0"\n';
      final out = rewriteManifestVersion(
        src,
        ManifestFormat.goVersionConst,
        '1.0.0',
      );
      expect(out, contains('Version = "v1.0.0"'));
    });

    test('Makefile VERSION variable', () {
      const src = 'VERSION := 0.0.0\nCC := gcc\n';
      final out = rewriteManifestVersion(
        src,
        ManifestFormat.makefileVar,
        '1.0.0',
      );
      expect(out, contains('VERSION := 1.0.0'));
    });

    test('is idempotent', () {
      const src = 'name: foo\nversion: 1.0.0\n';
      final out = rewriteManifestVersion(src, ManifestFormat.pubspec, '1.0.0');
      expect(out, src);
    });

    test('throws when no version field exists', () {
      expect(
        () => rewriteManifestVersion(
          'name: foo\n',
          ManifestFormat.pubspec,
          '1.0.0',
        ),
        throwsStateError,
      );
    });
  });

  group('alignManifestVersionContent: a runtime released past the model '
      'keeps its version', () {
    test('a runtime behind the model is raised to it', () {
      const src = 'name: foo\nversion: 1.23.0\n';
      expect(
        alignManifestVersionContent(src, ManifestFormat.pubspec, '1.23.1'),
        contains('version: 1.23.1'),
      );
    });

    test('a runtime ahead of the model is left as it is', () {
      const src = 'name: foo\nversion: 1.29.0\n';
      expect(
        alignManifestVersionContent(src, ManifestFormat.pubspec, '1.23.1'),
        src,
      );
      const go = 'package somv0\n\nconst Version = "v1.30.0"\n';
      expect(
        alignManifestVersionContent(
          go,
          ManifestFormat.goVersionConst,
          '1.29.0',
        ),
        go,
      );
      const json = '{\n  "name": "foo",\n  "version": "2.0.0"\n}\n';
      expect(
        alignManifestVersionContent(json, ManifestFormat.packageJson, '1.0.0'),
        json,
      );
    });

    test('readManifestVersion reads every format', () {
      expect(
        readManifestVersion('version: 1.2.3\n', ManifestFormat.pubspec),
        '1.2.3',
      );
      expect(
        readManifestVersion(
          '[package]\nversion = "1.2.3"\n',
          ManifestFormat.cargoToml,
        ),
        '1.2.3',
      );
      expect(
        readManifestVersion('VERSION := 1.2.3\n', ManifestFormat.makefileVar),
        '1.2.3',
      );
      expect(
        readManifestVersion(
          '<project><version>1.2.3</version></project>',
          ManifestFormat.pomXml,
        ),
        '1.2.3',
      );
      expect(
        readManifestVersion('name: foo\n', ManifestFormat.pubspec),
        isNull,
      );
    });

    test('a version that is not semantic is realigned', () {
      const src = 'name: foo\nversion: dev\n';
      expect(
        alignManifestVersionContent(src, ManifestFormat.pubspec, '1.0.0'),
        contains('version: 1.0.0'),
      );
    });
  });

  group('writeManifest', () {
    test(
      'every format declares the version readManifestVersion reads back',
      () {
        for (final format in ManifestFormat.values) {
          final text = writeManifest(_spec, format);
          expect(readManifestVersion(text, format), '1.2.3', reason: '$format');
          expect(text, endsWith('\n'), reason: '$format');
          expect(
            rewriteManifestVersion(text, format, '2.0.0'),
            isNot(text),
            reason: '$format',
          );
        }
      },
    );

    test('is deterministic: the same spec gives the same text', () {
      for (final format in ManifestFormat.values) {
        expect(writeManifest(_spec, format), writeManifest(_spec, format));
      }
    });

    test('pubspec.yaml reads back as YAML with sorted dependencies', () {
      final text = writeManifest(_spec, ManifestFormat.pubspec);
      expect(text, startsWith('# GENERATED — do not edit by hand.\n'));
      final yaml = loadYaml(text) as YamlMap;
      expect(yaml['name'], 'sample_pkg');
      expect(yaml['description'], 'A sample: generated, with a colon');
      expect(yaml['version'], '1.2.3');
      expect((yaml['environment'] as YamlMap)['sdk'], '^3.11.0');
      expect((yaml['dependencies'] as YamlMap).keys.toList(), [
        'alpha',
        'zeta',
      ]);
      expect((yaml['dev_dependencies'] as YamlMap)['test'], '^1.25.6');
    });

    test('package.json reads back as JSON, without a banner', () {
      final json = jsonDecode(
        writeManifest(_spec, ManifestFormat.packageJson),
      ) as Map<String, Object?>;
      expect(json['name'], 'sample_pkg');
      expect(json['license'], 'BSD-3-Clause');
      expect((json['dependencies'] as Map).keys.toList(), ['alpha', 'zeta']);
      expect(json['engines'], {'node': '^3.11.0'});
    });

    test('Cargo.toml and pyproject.toml carry their tables', () {
      final cargo = writeManifest(_spec, ManifestFormat.cargoToml);
      expect(
        cargo,
        contains('[package]\nname = "sample_pkg"\nversion = "1.2.3"'),
      );
      expect(
        cargo,
        contains('[dependencies]\nalpha = "^1.0.0"\nzeta = "^2.0.0"'),
      );
      expect(cargo, contains('[dev-dependencies]\ntest = "^1.25.6"'));
      final py = writeManifest(_spec, ManifestFormat.pyproject);
      expect(py, contains('dependencies = ["alpha^1.0.0", "zeta^2.0.0"]'));
      expect(py, contains('[project.urls]'));
    });

    test('pom.xml, version.go and Makefile', () {
      final pom = writeManifest(_spec, ManifestFormat.pomXml);
      expect(pom, contains('<groupId>net.example</groupId>'));
      expect(
        pom,
        contains(
          '<artifactId>sample_pkg</artifactId>\n  <version>1.2.3</version>',
        ),
      );
      expect(pom, contains('<scope>test</scope>'));
      expect(
        writeManifest(_spec, ManifestFormat.goVersionConst),
        contains('package sample_pkg\n'),
      );
      expect(
        writeManifest(_spec, ManifestFormat.makefileVar),
        endsWith('NAME := sample_pkg\nVERSION := 1.2.3\n'),
      );
    });

    test('empty optional facts are left out', () {
      const bare = ManifestSpec(name: 'b', version: '0.1.0');
      expect(
        writeManifest(bare, ManifestFormat.pubspec),
        'name: b\nversion: 0.1.0\n',
      );
      expect(jsonDecode(writeManifest(bare, ManifestFormat.packageJson)), {
        'name': 'b',
        'version': '0.1.0',
      });
    });

    test('manifestFileName names each format\'s file', () {
      expect(manifestFileName(ManifestFormat.pubspec), 'pubspec.yaml');
      expect(manifestFileName(ManifestFormat.cargoToml), 'Cargo.toml');
      expect(manifestFileName(ManifestFormat.goVersionConst), 'version.go');
    });
  });
}
