/// A project's identity: the id and name rules (`projectIdError`,
/// `projectNameError`), the custom natures of `buildkit.yaml`'s `natures:`
/// (`customNatureError`), what the listing carries of them (`idFromBuildkit`,
/// `customNatures`) and the `--nature` selector.
///
/// Test IDs: BLDBAS-PID-1..8.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  test('BLDBAS-PID-1: a project id is 2 to 8 upper-case letters and digits, '
      'starting with a letter [2026-12-02]', () {
    for (final ok in ['BB', 'D4G', 'TODOM', 'WWTODO', 'ABCDEFGH']) {
      expect(projectIdError(ok), isNull, reason: ok);
    }
    for (final bad in [
      '',
      'A',
      'ABCDEFGHI',
      'bb',
      'Bb',
      'TOM_SPEC_ENGINE',
      '4D',
      'D-4',
    ]) {
      expect(projectIdError(bad), isNotNull, reason: bad);
    }
    expect(projectIdError('A'), contains('2 to 8'));
    expect(projectIdError('TOM_SPEC_ENGINE'), contains('2 to 8'));
    expect(projectIdError('bb'), contains('upper-case'));
    expect(projectIdError('4D'), contains('letter'));
  });

  test('BLDBAS-PID-2: a project name is not empty and unique among the others '
      '[2026-12-02]', () {
    expect(projectNameError('tom_core', ['tom_basics']), isNull);
    expect(projectNameError('', const []), contains('empty'));
    expect(projectNameError('  ', const []), contains('empty'));
    expect(
      projectNameError('c', ['cpp', 'c']),
      contains('more than one project'),
    );
  });

  test(
    'BLDBAS-PID-3: a custom nature is lower-case letters, digits and hyphens, '
    'starting with a letter, and no nature buildkit detects [2026-12-02]',
    () {
      for (final ok in ['tom-framework', 'tom-flutter', 'x2', 'server']) {
        expect(customNatureError(ok), isNull, reason: ok);
      }
      expect(customNatureError('Tom-Framework'), contains('pattern'));
      expect(customNatureError('tom_framework'), contains('pattern'));
      expect(customNatureError('-x'), contains('pattern'));
      expect(customNatureError(''), contains('pattern'));
      for (final detected in ['flutter', 'dart_package', 'python', 'git']) {
        expect(detectedNatureNames, contains(detected));
      }
      expect(customNatureError('python'), contains('detects'));
      expect(customNatureError('buildkit'), contains('detects'));
    },
  );

  group('the listing and the selector', () {
    late Directory ws;

    void write(String rel, String text) => File(p.join(ws.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    setUp(() {
      ws = Directory(
        Directory.systemTemp
            .createTempSync('bb_pid_')
            .resolveSymbolicLinksSync(),
      );
      write('buildkit_master.yaml', '');
      write('core/pubspec.yaml', 'name: tom_core_x\n');
      write(
        'core/buildkit.yaml',
        'project_id: TCX\nnatures: [tom-framework, tom-server]\n',
      );
      write('app/pubspec.yaml', 'name: tom_app_x\n');
      write('app/buildkit.yaml', 'natures:\n  - tom-flutter\n');
      write('plain/pubspec.yaml', 'name: plain_x\n');
      write('odd/pubspec.yaml', 'name: odd_x\n');
      write('odd/buildkit.yaml', 'natures: tom-framework\n');
    });
    tearDown(() => ws.deleteSync(recursive: true));

    Future<Map<String, ListedProject>> listing() async => {
      for (final x in await listProjects(
        ProjectTraversalInfo(
          scan: ws.path,
          executionRoot: ws.path,
          recursive: false,
          buildOrder: false,
        ),
      ))
        x.path: x,
    };

    test('BLDBAS-PID-4: idFromBuildkit says whether the id is a project_id '
        '[2026-12-02]', () async {
      final l = await listing();
      expect(l['core']!.id, 'TCX');
      expect(l['core']!.idFromBuildkit, isTrue);
      expect(l['plain']!.id, 'plain_x');
      expect(l['plain']!.idFromBuildkit, isFalse);
      expect(l['app']!.idFromBuildkit, isFalse, reason: 'no project_id');
      expect(l['core']!.toJson()['idFromBuildkit'], isTrue);
      expect(l['plain']!.toJson()['idFromBuildkit'], isFalse);
    });

    test(
      'BLDBAS-PID-5: the natures: of buildkit.yaml are carried after the '
      'detected natures and on their own in customNatures [2026-12-02]',
      () async {
        final l = await listing();
        final core = l['core']!;
        expect(core.customNatures, ['tom-framework', 'tom-server']);
        expect(core.natures.sublist(core.natures.length - 2), [
          'tom-framework',
          'tom-server',
        ]);
        expect(core.natures, containsAll(['dart', 'buildkit']));
        expect(l['app']!.customNatures, ['tom-flutter']);
        expect(l['plain']!.customNatures, isEmpty);
        expect(l['odd']!.customNatures, ['tom-framework'], reason: 'a scalar');
        expect(core.toJson()['customNatures'], ['tom-framework', 'tom-server']);
        expect(l['plain']!.toJson()['customNatures'], isEmpty);
      },
    );

    Future<(List<String>, ProcessingResult)> select(
      List<String> natures,
    ) async {
      final names = <String>[];
      final result = await BuildBase.traverse(
        info: ProjectTraversalInfo(
          executionRoot: ws.path,
          scan: ws.path,
          natureSelectors: natures,
        ),
        requiredNatures: {DartProjectFolder},
        run: (ctx) async {
          names.add(ctx.name);
          return true;
        },
      );
      return (names..sort(), result);
    }

    test('BLDBAS-PID-6: --nature selects by custom and detected natures alike '
        '[2026-12-02]', () async {
      expect((await select(['tom-framework'])).$1, ['core', 'odd']);
      expect((await select(['tom-flutter', 'tom-server'])).$1, ['app', 'core']);
      expect((await select(['buildkit'])).$1, ['app', 'core', 'odd']);
      expect((await select([])).$1, ['app', 'core', 'odd', 'plain']);
    });

    test('BLDBAS-PID-7: a --nature no project has is reported and nothing runs '
        '[2026-12-02]', () async {
      final (names, result) = await select(['tom-framework', 'nope']);
      expect(names, isEmpty);
      expect(result.unmatchedNatures, ['nope']);
      expect(result.hasUnmatchedSelectors, isTrue);
      expect(
        describeUnmatchedNatures(['nope'], scanRoot: ws.path),
        contains("--nature selector matched no project: 'nope'"),
      );
    });

    test('BLDBAS-PID-8: --nature is parsed into the project traversal '
        '[2026-12-02]', () {
      final args = CliArgParser().parse([
        '--nature=tom-framework,tom-flutter',
        '--nature',
        'python',
      ]);
      expect(args.natureSelectors, ['tom-framework', 'tom-flutter', 'python']);
      expect(
        args.toProjectTraversalInfo(executionRoot: ws.path).natureSelectors,
        ['tom-framework', 'tom-flutter', 'python'],
      );
    });
  });
}
