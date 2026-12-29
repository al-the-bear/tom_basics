// The fixture model's package config. The fixture depends on this package by
// path for the vocabulary; rather than run `dart pub get` in the fixture, the
// tests write the config it would write (only the two packages the fixture's
// imports reach). `.dart_tool/` is ignored by git.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The fixture model's root, with its package config written; absolute.
String fixturePackage() {
  final root = p.normalize(p.absolute('test/fixtures/sample_model'));
  return withPackageConfig(root);
}

/// [packageRoot] with a package config naming the package itself and this
/// package (`tom_om_generator_base`), written when it differs; returns it.
String withPackageConfig(String packageRoot, {String name = 'sample_model'}) {
  final base = p.normalize(p.absolute('.'));
  final config =
      '${const JsonEncoder.withIndent('  ').convert({
        'configVersion': 2,
        'packages': [
          {'name': name, 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.13'},
          {'name': 'tom_om_generator_base', 'rootUri': Uri.directory(base).toString(), 'packageUri': 'lib/', 'languageVersion': '3.13'},
        ],
      })}\n';
  final file = File(p.join(packageRoot, '.dart_tool', 'package_config.json'));
  if (!file.existsSync() || file.readAsStringSync() != config) {
    file
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(config);
  }
  return packageRoot;
}
