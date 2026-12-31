/// `:publish --verify`: a published package's own tests run the way a
/// consumer runs them — from the archive on pub.dev, against dependencies
/// resolved from pub.dev, in a folder with no workspace siblings.
///
/// Only running the archive shows what a lexical check cannot: a test that
/// builds its paths from `Directory.current`, or fixtures git does not track
/// (so the archive leaves them out). It downloads the actual archive rather
/// than rebuilding one, since a reconstruction would re-implement pub's
/// packaging rules and miss exactly that.
///
/// It is faithful only when the local package is what is published, so a
/// package that is not `SAME` (`--scan`) is refused unless `--allow-drift`.
/// `--preflight` asks the same one step earlier: each package's own tests
/// on the local tree, before anything is uploaded.
///
/// A package that ships no tests by design (no `test/`, a `.pubignore` that
/// keeps `test/` out, or dev dependencies that are not all hosted, so the
/// stage leaves `test/` behind) is `NONE`: neither a pass nor a skip. A
/// package whose archive lacks the tests it ships fails.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'dependents.dart' show ProbeRunner, runProbeCommand;
import 'pub_dev_api.dart';
import 'scan.dart';
import 'scratch.dart';

/// One package's verification.
class VerifyResult {
  const VerifyResult(this.status, this.name, this.text, {this.tail = ''});

  /// `PASS`, `FAIL`, `SKIP`, `NONE` or `REFUSED`.
  final String status;
  final String name;
  final String text;

  /// The end of the failing command's output.
  final String tail;

  bool get failed => status == 'FAIL' || status == 'REFUSED';
}

/// Why the package in [dir] ships no tests by design; null when it ships
/// them.
String? noTestsByDesign(String dir) {
  if (!Directory(p.join(dir, 'test')).existsSync()) return 'no test/ directory';
  final ignore = File(p.join(dir, '.pubignore'));
  if (ignore.existsSync() &&
      ignore.readAsLinesSync().any(
        (l) => RegExp(r'^/?test/?$').hasMatch(l.trim()),
      )) {
    return '.pubignore keeps test/ out of the archive';
  }
  final y = loadYaml(File(p.join(dir, 'pubspec.yaml')).readAsStringSync());
  final dev = y is YamlMap ? y['dev_dependencies'] : null;
  if (dev is YamlMap &&
      dev.values.any(
        (v) => v is YamlMap && (v.containsKey('path') || v.containsKey('git')),
      )) {
    return 'its dev dependencies are not all hosted, so the stage leaves '
        'test/ behind';
  }
  return null;
}

bool _isFlutter(String pubspec) {
  final y = loadYaml(pubspec);
  final deps = y is YamlMap ? y['dependencies'] : null;
  return deps is YamlMap && deps.containsKey('flutter');
}

String _tail(String out, int n) {
  final lines = out.trimRight().split('\n');
  return lines.skip(lines.length > n ? lines.length - n : 0).join('\n');
}

/// Verifies published packages.
class PublishedTestsVerifier {
  PublishedTestsVerifier({
    required this.api,
    required this.work,
    ProbeRunner? runner,
    this.allowDrift = false,
  }) : runner = runner ?? runProbeCommand;

  final PubDevApi api;

  /// The scratch folder (`ztmp/published_tests`); copies of an earlier run
  /// beside it (`published_tests_<yyyymmdd>_<hhmmss>`) are removed when a run
  /// starts, so only the newest run is kept ([removeOldRunCopies]).
  final String work;
  final ProbeRunner runner;
  final bool allowDrift;

  /// The package in [dir], run from its archive on pub.dev.
  Future<VerifyResult> verify(String dir) async {
    removeOldRunCopies(work);
    final text = File(p.join(dir, 'pubspec.yaml')).readAsStringSync();
    final y = loadYaml(text) as YamlMap;
    final name = '${y['name']}';
    final version = '${y['version'] ?? ''}';
    if (version.isEmpty || version == 'null') {
      return VerifyResult('SKIP', name, 'no version in its pubspec.yaml');
    }
    if (!allowDrift) {
      final scan = await scanPackage(dir, api, scratch: p.join(work, 'scan'));
      if (scan.state != 'SAME') {
        return VerifyResult(
          'REFUSED',
          name,
          '$version is ${scan.state}${scan.detail.isEmpty ? '' : ' (${scan.detail})'}: '
              'running the archive would answer for a tree that is not here; '
              'publish first, or pass --allow-drift',
        );
      }
    }
    final List<int>? archive;
    try {
      archive = await api.archive(name, version);
    } on PubDevApiUnavailable catch (e) {
      return VerifyResult('SKIP', name, '$version: ${e.reason}');
    }
    if (archive == null) {
      return VerifyResult(
        'SKIP',
        name,
        '$version is not on pub.dev yet (propagation can take minutes)',
      );
    }
    final pkgWork = p.join(work, 'archive', name);
    await extractArchive(archive, pkgWork);
    // A path override would defeat the point; pub keeps it out of archives,
    // and this is the belt to those braces.
    final overrides = File(p.join(pkgWork, 'pubspec_overrides.yaml'));
    if (overrides.existsSync()) overrides.deleteSync();
    if (!Directory(p.join(pkgWork, 'test')).existsSync()) {
      final reason = noTestsByDesign(dir);
      return reason != null
          ? VerifyResult(
              'NONE',
              name,
              '$version ships no tests by design ($reason)',
            )
          : VerifyResult(
              'FAIL',
              name,
              '$version: the archive carries no test/ directory, but the '
                  'package ships one',
            );
    }
    return _getAndTest(
      name,
      '$name $version',
      pkgWork,
      _isFlutter(text),
      'shipped tests do not pass from the archive',
    );
  }

  /// The package in [dir], its own tests on the local tree.
  Future<VerifyResult> preflight(String dir) async {
    removeOldRunCopies(work);
    final text = File(p.join(dir, 'pubspec.yaml')).readAsStringSync();
    final name = '${(loadYaml(text) as YamlMap)['name']}';
    if (!Directory(p.join(dir, 'test')).existsSync()) {
      return VerifyResult('NONE', name, 'no test/ directory');
    }
    return _getAndTest(
      name,
      name,
      dir,
      _isFlutter(text),
      'its own tests fail on the local tree; do not publish',
    );
  }

  Future<VerifyResult> _getAndTest(
    String name,
    String label,
    String dir,
    bool flutter,
    String failure,
  ) async {
    final tool = flutter ? 'flutter' : 'dart';
    final (getCode, getOut) = await runner([tool, 'pub', 'get'], dir);
    if (getCode != 0) {
      return VerifyResult(
        'FAIL',
        name,
        "$label: '$tool pub get' failed",
        tail: _tail(getOut, 15),
      );
    }
    final (testCode, testOut) = await runner([tool, 'test'], dir);
    if (testCode == 0) return VerifyResult('PASS', name, label);
    return VerifyResult(
      'FAIL',
      name,
      '$label: $failure',
      tail: _tail(testOut, 25),
    );
  }
}
