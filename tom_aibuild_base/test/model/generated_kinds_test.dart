import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  group('generatedKindOf', () {
    test('AIBBAS-GEN-1: each kind is named with its writing step', () {
      final cases = {
        'lib/src/bridges/foo.b.dart': ('d4rt-bridge', 'buildkit :d4rtgen'),
        'lib/a.reflection.dart': (
          'reflection',
          'buildkit :reflectiongenerator',
        ),
        'lib/a.reflection_segment.dart': (
          'reflection',
          'buildkit :reflectiongenerator',
        ),
        'lib/src/version.versioner.dart': ('versioner', 'buildkit :versioner'),
        'lib/m.g.dart': ('build-runner', 'dart run build_runner build'),
        'lib/m.freezed.dart': ('build-runner', 'dart run build_runner build'),
        'test/m.mocks.dart': ('build-runner', 'dart run build_runner build'),
        'lib/r.gr.dart': ('build-runner', 'dart run build_runner build'),
        'tom_build_state.json': ('build-state', 'buildkit (incremental steps)'),
        'app/pubspec.lock': ('pub-lock', 'buildkit :locks / dart pub get'),
        'pubspec.lock': ('pub-lock', 'buildkit :locks / dart pub get'),
        'macos/Flutter/GeneratedPluginRegistrant.swift': (
          'plugin-registrant',
          'flutter pub get',
        ),
        'linux/flutter/generated_plugin_registrant.cc': (
          'plugin-registrant',
          'flutter pub get',
        ),
        'windows/flutter/generated_plugins.cmake': (
          'plugin-registrant',
          'flutter pub get',
        ),
        'ios/Podfile.lock': ('podfile-lock', 'pod install (flutter build)'),
        'web/package-lock.json': ('npm-lock', 'npm install'),
      };
      final wrong = <String>[];
      cases.forEach((path, want) {
        final kind = generatedKindOf(path);
        if (kind?.id != want.$1 || kind?.step != want.$2) {
          wrong.add(
            '$path: ${kind?.id}/${kind?.step}, want ${want.$1}/${want.$2}',
          );
        }
      });
      expect(wrong, isEmpty, reason: wrong.join('\n'));
    });

    test('AIBBAS-GEN-2: other files are no generated file', () {
      for (final path in [
        'lib/main.dart',
        'lib/glob.dart',
        'pubspec.yaml',
        'lib/b.dart',
        'docs/pubspec.lock.md',
        'package.json',
      ]) {
        expect(generatedKindOf(path), isNull, reason: path);
      }
    });

    test('AIBBAS-GEN-3: backslash paths and the freshness kinds', () {
      expect(generatedKindOf(r'lib\x.b.dart')?.id, 'd4rt-bridge');
      final fresh = [
        for (final k in generatedKinds)
          if (k.hasFreshnessCheck) '${k.id}:${k.freshnessNature}',
      ];
      expect(fresh, ['d4rt-bridge:d4rt', 'reflection:reflection']);
      expect(generatedKindById('pub-lock')?.hasFreshnessCheck, isFalse);
      expect(generatedKindById('nope'), isNull);
    });
  });
}
