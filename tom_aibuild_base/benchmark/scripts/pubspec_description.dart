import 'package:tom_aibuild_base/scripting.dart';

/// A Dart package's pubspec describes it.
void check(CheckContext c) {
  final pubspec = c.yaml('pubspec.yaml');
  if (pubspec is Map && pubspec['description'] == null) {
    c.finding(
      'bench.pubspec.description',
      'pubspec.yaml has no description',
      file: 'pubspec.yaml',
    );
  }
}
