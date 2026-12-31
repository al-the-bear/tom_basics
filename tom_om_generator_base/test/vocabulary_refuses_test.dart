// A refused combination of keys (`@Refuses` with `KeySet`s), as buildkit's
// testkit section needs it, on packages written by the test:
//
// - MR-16 a `KeySet` argument is serialized (kind and fields) under any rules;
// - OM-29 `@Refuses` is read, repeatable, in order, each combination's key
//   sets with their kind;
// - OM-30 whenViolations reports a combination that holds, and the good
//   definition validates clean;
// - OM-31 every finding of a misuse: an empty combination, an empty key set,
//   a field the class lacks;
// - JS-23 the combinations are written as the hand-kept buildkit schema
//   writes them (`not: {anyOf: [{allOf: [...]}]}`), a valid draft 2020-12
//   schema;
// - JS-24 the good samples validate; each refused combination fails at the
//   object's `not`.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

import 'support/fixture_package.dart';

const _good = r'''
import 'package:tom_om_generator_base/annotations.dart';

/// A testkit section.
@ObjectModel('refuses', formatMajor: 1)
@StoredIn('testkit.yaml')
@WriteDiscipline(WriteMode.documentEdit)
@Refuses([
  KeySet.none(['runner', 'command', 'each']),
  KeySet.any(['report', 'reportPath', 'build']),
])
@Refuses([
  KeySet.all(['each']),
  KeySet.any(['runner', 'command', 'report', 'reportPath']),
])
class Testkit {
  /// The runner.
  String? runner;

  /// The command.
  String? command;

  /// The per-file runner.
  List<String>? each;

  /// The report.
  String? report;

  /// Where the report goes.
  @Field(key: 'report-path')
  String? reportPath;

  /// A build step.
  String? build;

  /// The testers.
  List<Tester>? testers;
}

/// A tester: no `each` with `build`; `each` refuses `args`.
@Refuses([KeySet.none(['each']), KeySet.any(['build'])])
@Refuses([KeySet.all(['each', 'name']), KeySet.any(['args'])])
class Tester {
  /// Its name.
  String? name;

  /// The per-file runner.
  List<String>? each;

  /// A build step.
  String? build;

  /// Its arguments.
  List<String>? args;
}
''';

const _broken = r'''
import 'package:tom_om_generator_base/annotations.dart';

@Refuses([])
@Refuses([KeySet.none([]), KeySet.any(['a'])])
@Refuses([KeySet.all(['a']), KeySet.any(['nope'])])
class Bad {
  String? a;
}
''';

Future<ModelReader> _read(String name, String source) async {
  final dir = Directory.systemTemp.createTempSync('om_refuses_${name}_');
  addTearDown(() => dir.deleteSync(recursive: true));
  final pkg = p.normalize(dir.absolute.path);
  File(p.join(pkg, 'pubspec.yaml')).writeAsStringSync(
    'name: $name\nenvironment:\n  sdk: ^3.13.0\n'
    'dependencies:\n  tom_om_generator_base: any\n',
  );
  File(p.join(pkg, 'lib', 'src', '$name.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync(source);
  withPackageConfig(pkg, name: name);
  final reader = ModelReader(
    createAnalysisDriver(pkg),
    const ObjectModelRules(),
  );
  await reader.analyzePackage(p.join(pkg, 'lib'));
  return reader;
}

Map<String, Object?> _required(String key) => {
  'required': [key],
};

Map<String, Object?> _notRequired(String key) => {'not': _required(key)};

void main() {
  late ModelReader good;
  late Map<String, Object?> schema;
  setUpAll(() async {
    final dir = Directory.systemTemp.createTempSync('om_refuses_good_');
    final pkg = p.normalize(dir.absolute.path);
    File(p.join(pkg, 'pubspec.yaml')).writeAsStringSync(
      'name: refuses\nenvironment:\n  sdk: ^3.13.0\n'
      'dependencies:\n  tom_om_generator_base: any\n',
    );
    File(p.join(pkg, 'lib', 'src', 'refuses.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_good);
    withPackageConfig(pkg, name: 'refuses');
    good = ModelReader(createAnalysisDriver(pkg), const ObjectModelRules());
    await good.analyzePackage(p.join(pkg, 'lib'));
    schema = jsonDecode(
      JsonSchemaWriter.encode(
        JsonSchemaWriter(good.classes, good.enums).schemaFor('Testkit'),
      ),
    ) as Map<String, Object?>;
    dir.deleteSync(recursive: true);
  });

  group('model reader', () {
    test('MR-16 a KeySet argument is serialized', () {
      final refuses = [
        for (final a in good.classes['Tester']!.annotations)
          if (a.name == 'Refuses') a,
      ];
      expect(refuses.first.arguments, {
        'sets': [
          {
            'kind': 'KeySetKind.none',
            'fields': ['each'],
          },
          {
            'kind': 'KeySetKind.any',
            'fields': ['build'],
          },
        ],
      });
    });
  });

  group('object model', () {
    test('OM-29 @Refuses is read, repeatable, in order', () {
      final refuses = good.classes['Testkit']!.concept.refuses;
      expect(refuses, hasLength(2));
      expect(
        [
          for (final s in refuses.first)
            '${s.kind.name}: ${s.fields.join(', ')}',
        ],
        ['none: runner, command, each', 'any: report, reportPath, build'],
      );
      expect(
        [
          for (final s in refuses.last)
            '${s.kind.name}: ${s.fields.join(', ')}',
        ],
        ['all: each', 'any: runner, command, report, reportPath'],
      );
      expect(good.classes['Tester']!.concept.refuses, hasLength(2));
    });

    test('OM-30 whenViolations reports a refused combination; the '
        'definition validates clean', () {
      final testkit = good.classes['Testkit']!;
      expect(whenViolations(testkit, {'report': 'r'}), [
        'refused: none of runner, command, each with any of report, '
            'report-path, build',
      ]);
      expect(
        whenViolations(testkit, {
          'each': ['x'],
          'report-path': 'p',
        }),
        [
          'refused: all of each with any of runner, command, report, report-path',
        ],
      );
      expect(whenViolations(testkit, {'runner': 'r', 'report': 'x'}), isEmpty);
      expect(
        whenViolations(testkit, {
          'each': ['x'],
          'build': 'b',
        }),
        isEmpty,
      );
      expect(whenViolations(testkit, const {}), isEmpty);
      final tester = good.classes['Tester']!;
      expect(
        whenViolations(tester, {
          'each': ['x'],
          'args': ['a'],
        }),
        isEmpty,
        reason: 'the all-set needs name too',
      );
      expect(
        whenViolations(tester, {
          'each': ['x'],
          'name': 'n',
          'args': ['a'],
        }),
        ['refused: all of each, name with any of args'],
      );
      expect(validateObjectModel(good.classes, good.enums), isEmpty);
    });

    test('OM-31 every finding of a misuse', () async {
      final r = await _read('broken_refuses', _broken);
      final findings = validateObjectModel(r.classes, r.enums);
      expect(
        [for (final f in findings) '${f.code} ${f.location}'],
        [
          'refusesEmpty Bad.@Refuses()',
          'refusesEmpty Bad.@Refuses(none of ; any of a)',
          'refusesUnknownField Bad.@Refuses(all of a; any of nope)',
        ],
        reason: findings.join('\n'),
      );
    });
  });

  group('schema writer', () {
    test('JS-23 written as the hand-kept buildkit schema writes them', () {
      expect(schema['not'], {
        'anyOf': [
          {
            'allOf': [
              _notRequired('runner'),
              _notRequired('command'),
              _notRequired('each'),
              {
                'anyOf': [
                  _required('report'),
                  _required('report-path'),
                  _required('build'),
                ],
              },
            ],
          },
          {
            'allOf': [
              _required('each'),
              {
                'anyOf': [
                  _required('runner'),
                  _required('command'),
                  _required('report'),
                  _required('report-path'),
                ],
              },
            ],
          },
        ],
      });
      final tester = (schema[r'$defs']! as Map)['Tester'] as Map;
      expect((tester['not'] as Map)['anyOf'], [
        {
          'allOf': [
            _notRequired('each'),
            {
              'anyOf': [_required('build')],
            },
          ],
        },
        {
          'allOf': [
            {
              'required': ['each', 'name'],
            },
            {
              'anyOf': [_required('args')],
            },
          ],
        },
      ]);
      expect(
        JsonSchemaValidator({r'$ref': jsonSchemaDialect}).errors(schema),
        isEmpty,
      );
    });

    test('JS-24 the good samples validate; a refused combination fails', () {
      final validator = JsonSchemaValidator(schema);
      for (final ok in [
        <String, Object?>{},
        {'runner': 'r', 'report': 'x'},
        {
          'each': ['x'],
          'build': 'b',
        },
        {
          'testers': [
            {
              'each': ['x'],
              'build': 'b',
            },
            {'name': 'n'},
          ],
        },
      ]) {
        expect(validator.errors(ok), isEmpty, reason: '$ok');
      }
      String where(Map<String, Object?> sample) => [
        for (final e in sortedByPath(validator.errors(sample)))
          '${e.location} ${e.keyword}',
      ].join(', ');
      expect(where({'report': 'r'}), contains(' not'));
      expect(
        where({
          'each': ['x'],
          'command': 'c',
        }),
        contains(' not'),
      );
      expect(
        where({
          'testers': [
            {'build': 'b'},
          ],
        }),
        contains('testers/0 not'),
      );
    });
  });
}
