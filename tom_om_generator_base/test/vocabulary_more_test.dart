// The eleven constructs the POM, WSOM and BKOM records needed beyond the
// vocabulary, on packages written by the test:
//
// - MR-14 a map of nullable values keeps its value's `?` and class, a list of
//   numbers its element type;
// - OM-25 the field arguments are read: integer and string values, unique,
//   notConst, the element bounds, nullable, minProperties, @PatternKeys, and
//   a string alternative's values and refused constant;
// - OM-26 the class annotations are read: @OnePresent (repeatable),
//   @DependentRequired, @ListBound, @MinProperties, @MapRoot;
// - OM-27 the reference validator follows the class annotations, value lists
//   tell string alternatives apart, and the good definition validates clean;
// - OM-28 every finding of a misuse of the eleven;
// - JS-20 each is written as the hand-kept schemas write it, and the schema
//   is a valid draft 2020-12 schema;
// - JS-21 the good samples validate; each bad sample fails exactly where it
//   breaks one of them;
// - JS-22 a map root is written as its map: `propertyNames` and
//   `additionalProperties` at the root, nullable values admitting null.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

import 'support/fixture_package.dart';

const _good = r'''
import 'package:tom_om_generator_base/annotations.dart';

/// The process.
@ObjectModel('more', formatMajor: 1)
@StoredIn('more.yaml')
@WriteDiscipline(WriteMode.documentEdit)
class Proc {
  /// The categories: named ones or `x-<name>`.
  @Field(unique: true, minItems: 1)
  @AnyOf([
    Shape.string(values: ['todo', 'other']),
    Shape.string(pattern: r'^x-[a-z]+$'),
  ])
  List<Object>? categories;

  /// One mode or a list of modes.
  @OneOf([
    Shape.string(values: ['main', 'free']),
    Shape.listOf(
      Shape.string(values: ['main', 'free']),
      minItems: 1,
      unique: true,
    ),
  ])
  Object? mode;

  /// The minutes the user gets first.
  @Field(values: [0, 1, 3], defaultValue: 0)
  int? userFirst;

  /// Status name to todo status.
  @Field(values: ['completed', 'cancelled'])
  Map<String, String>? endMapping;

  /// The default choice.
  @Field(key: 'default', notConst: 'remove')
  String? defaultChoice;

  /// The options' order.
  @Field(unique: true, notConst: 'remove')
  List<String>? options;

  /// The weekdays, 0-6.
  @Field(itemMinimum: 0, itemMaximum: 6)
  List<num>? weekdays;

  /// The phases.
  List<Phase>? phases;

  /// The documents.
  List<DocRef>? documents;

  /// A build section.
  Section? section;

  /// Where a runner applies.
  Applies? applies;

  /// The model entries.
  List<ModelEntry>? entries;
}

/// A phase.
@DependentRequired('postGate', ['gate'])
@ListBound('steps', minItems: 1, unlessPresent: 'gate')
class Phase {
  /// The steps.
  @Field(required: true)
  List<String> steps = [];

  /// The gate.
  String? gate;

  /// The step after a passed gate.
  String? postGate;
}

/// A documents entry: one file, files, or a variable.
@OnePresent(['path', 'paths', 'fromVariable'])
class DocRef {
  /// One file.
  String? path;

  /// Files.
  List<String>? paths;

  /// A variable holding them.
  String? fromVariable;
}

/// A section with `<name>-defines` keys.
class Section {
  /// Convert.
  bool? convert;

  /// The defines.
  @PatternKeys(r'^.+-defines$')
  Map<String, Defines>? defines;
}

/// Defines.
class Defines {
  /// The name.
  String? name;
}

/// Where a runner applies: at least one condition.
@MinProperties(1)
class Applies {
  /// The operating system.
  String? os;

  /// The host.
  String? host;
}

/// A model entry: every key present.
class ModelEntry {
  /// The id.
  @Field(required: true)
  String id = '';

  /// A note, possibly null.
  @Field(required: true, nullable: true)
  String? note;

  /// A link, possibly null.
  @Field(required: true, nullable: true)
  Defines? link;
}

/// The package types: type name to type.
@MapRoot()
@StoredIn('types.yaml')
@WriteDiscipline(WriteMode.documentEdit)
class Types {
  /// The types.
  @Field(keyPattern: r'^[a-z_]+$')
  Map<String, PackageType?> types = {};
}

/// A package type.
class PackageType {
  /// Its language.
  String? language;
}
''';

const _broken = r'''
import 'package:tom_om_generator_base/annotations.dart';

class Bad {
  @Field(values: ['a', 1])
  String? mixed;

  @Field(values: [])
  String? empty;

  @Field(values: [1, 2])
  String? intOnString;

  @Field(values: ['a'])
  int? stringOnInt;

  @Field(unique: true)
  String? uniqueString;

  @Field(notConst: 'x')
  int? notConstInt;

  @Field(notConst: ['x'])
  String? notConstList;

  @Field(itemMinimum: 0)
  List<String>? itemMinStrings;

  @Field(itemMinimum: 5, itemMaximum: 1)
  List<int>? crossed;

  @Field(minProperties: 1)
  String? minPropsString;

  @Field(minProperties: -1)
  Map<String, String>? negative;

  @Field(nullable: true)
  String? optionalNullable;

  @Field(required: true, nullable: true)
  String nonNullable = '';

  @OneOf([Shape.string(values: []), Shape.integer()])
  Object? emptyShape;

  @AnyOf([Shape.string(notConst: ['x'])])
  Object? shapeConst;
}

@OnePresent(['a'])
@OnePresent(['a', 'nope'])
@OnePresent(['a', 'must'])
@DependentRequired('a', [])
@DependentRequired('b', ['nope', 'b'])
@ListBound('nope', minItems: 1, unlessPresent: 'a')
@ListBound('a', minItems: 1, unlessPresent: 'must')
class Keys {
  String? a;

  String? b;

  @Field(required: true)
  String must = '';
}

class Pats {
  @PatternKeys('^x-')
  String? notMap;

  @PatternKeys('^r-')
  @Field(required: true)
  Map<String, String> req = {};

  @PatternKeys('^k-')
  @Field(keyPattern: '^k')
  Map<String, String>? withKey;

  @PatternKeys('^fix')
  Map<String, String>? overlap;

  @PatternKeys('^k-')
  Map<String, String>? twice;

  String? fixed;
}

@MapRoot()
class BadRoot {
  String? a;

  String? b;
}

@MinProperties(3)
class Unreach {
  String? a;

  String? b;
}

@MinProperties(-1)
class Negative {
  String? a;
}
''';

Future<ModelReader> _readSource(String name, String source) async {
  final dir = Directory.systemTemp.createTempSync('om_more_${name}_');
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

Map<String, Object?> _decode(Map<String, Object?> schema) =>
    jsonDecode(JsonSchemaWriter.encode(schema)) as Map<String, Object?>;

void main() {
  late ModelReader good;
  late Map<String, Object?> schema;
  late Map<String, Object?> types;
  setUpAll(() async {
    final dir = Directory.systemTemp.createTempSync('om_more_good_');
    final pkg = p.normalize(dir.absolute.path);
    File(p.join(pkg, 'pubspec.yaml')).writeAsStringSync(
      'name: more\nenvironment:\n  sdk: ^3.13.0\n'
      'dependencies:\n  tom_om_generator_base: any\n',
    );
    File(p.join(pkg, 'lib', 'src', 'more.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_good);
    withPackageConfig(pkg, name: 'more');
    good = ModelReader(createAnalysisDriver(pkg), const ObjectModelRules());
    await good.analyzePackage(p.join(pkg, 'lib'));
    final writer = JsonSchemaWriter(good.classes, good.enums);
    schema = _decode(writer.schemaFor('Proc'));
    types = _decode(writer.schemaFor('Types'));
    dir.deleteSync(recursive: true);
  });

  ModelField field(String cls, String name) =>
      good.classes[cls]!.fields.firstWhere((f) => f.name == name);
  Map<String, Object?> def(String name) =>
      (schema[r'$defs']! as Map)[name] as Map<String, Object?>;
  Map<String, Object?> prop(String name) =>
      (schema['properties']! as Map)[name] as Map<String, Object?>;
  List<Map<String, Object?>> required(List<String> keys) => [
    for (final k in keys)
      {
        'required': [k],
      },
  ];

  group('model reader', () {
    test('MR-14 nullable map values and number lists are read', () {
      final map = field('Types', 'types');
      expect(map.isMap, isTrue);
      expect(map.mapValueTypeName, 'PackageType?');
      expect(map.mapValueIsComplex, isTrue);
      final weekdays = field('Proc', 'weekdays');
      expect(weekdays.isList, isTrue);
      expect(weekdays.listElementTypeName, 'num');
      expect(field('ModelEntry', 'note').isNullable, isTrue);
    });
  });

  group('object model', () {
    test('OM-25 the field arguments are read', () {
      final userFirst = field('Proc', 'userFirst').spec;
      expect(userFirst.integerValues, [0, 1, 3]);
      expect(userFirst.values, isNull);
      expect(userFirst.domain, [0, 1, 3]);
      expect(userFirst.valuesMixed, isFalse);
      expect(field('Proc', 'endMapping').spec.values, [
        'completed',
        'cancelled',
      ]);
      expect(field('Proc', 'endMapping').spec.integerValues, isNull);
      final options = field('Proc', 'options').spec;
      expect(options.unique, isTrue);
      expect(options.notConst, 'remove');
      expect(field('Proc', 'categories').spec.unique, isTrue);
      expect(field('Proc', 'defaultChoice').spec.unique, isFalse);
      final weekdays = field('Proc', 'weekdays').spec;
      expect(weekdays.itemMinimum, 0);
      expect(weekdays.itemMaximum, 6);
      final note = field('ModelEntry', 'note').spec;
      expect(note.required, isTrue);
      expect(note.nullable, isTrue);
      expect(field('ModelEntry', 'id').spec.nullable, isFalse);
      expect(field('Section', 'defines').spec.patternKeys, r'^.+-defines$');
      expect(field('Section', 'convert').spec.patternKeys, isNull);
      final shapes = field('Proc', 'categories').spec.alternatives!.shapes;
      expect(shapes[0].values, ['todo', 'other']);
      expect(shapes[1].values, isNull);
      expect(shapes[1].notConst, isNull);
    });

    test('OM-26 the class annotations are read', () {
      expect(good.classes['DocRef']!.concept.onePresent, [
        ['path', 'paths', 'fromVariable'],
      ]);
      final phase = good.classes['Phase']!.concept;
      expect(phase.dependentRequired.single.field, 'postGate');
      expect(phase.dependentRequired.single.requires, ['gate']);
      final bound = phase.listBounds.single;
      expect(bound.field, 'steps');
      expect(bound.minItems, 1);
      expect(bound.unlessPresent, 'gate');
      expect(good.classes['Applies']!.concept.minProperties, 1);
      expect(good.classes['Types']!.concept.mapRoot, isTrue);
      final proc = good.classes['Proc']!.concept;
      expect(proc.onePresent, isEmpty);
      expect(proc.dependentRequired, isEmpty);
      expect(proc.listBounds, isEmpty);
      expect(proc.minProperties, isNull);
      expect(proc.mapRoot, isFalse);
    });

    test('OM-27 the reference validator follows them; value lists tell '
        'strings apart; the definition validates clean', () {
      final phase = good.classes['Phase']!;
      expect(whenViolations(phase, {'steps': <Object?>[]}), [
        'steps needs 1 elements without gate',
      ]);
      expect(
        whenViolations(phase, {'steps': <Object?>[], 'gate': 'g'}),
        isEmpty,
      );
      expect(
        whenViolations(phase, {
          'steps': ['a'],
          'postGate': 'p',
        }),
        ['gate is required with postGate'],
      );
      final docRef = good.classes['DocRef']!;
      expect(whenViolations(docRef, {'path': 'a'}), isEmpty);
      expect(whenViolations(docRef, const {}), [
        'exactly one of path, paths, fromVariable is required',
      ]);
      expect(whenViolations(docRef, {'path': 'a', 'fromVariable': 'v'}), [
        'exactly one of path, paths, fromVariable is required',
      ]);
      expect(whenViolations(good.classes['Applies']!, const {}), [
        'at least 1 keys are required',
      ]);
      expect(whenViolations(good.classes['Applies']!, {'os': 'mac'}), isEmpty);

      final distinct = discriminate(
        AlternativesSpec(AlternativeKind.oneOf, const [
          ShapeSpec(ShapeKind.string, values: ['a', 'b']),
          ShapeSpec(ShapeKind.string, values: ['c']),
        ]),
        good.classes,
        good.enums,
      );
      expect([for (final d in distinct) d.distinct], [true, true]);
      final shared = discriminate(
        AlternativesSpec(AlternativeKind.oneOf, const [
          ShapeSpec(ShapeKind.string, values: ['a', 'b']),
          ShapeSpec(ShapeKind.string, values: ['b']),
        ]),
        good.classes,
        good.enums,
      );
      expect([for (final d in shared) d.distinct], [false, false]);

      expect(validateObjectModel(good.classes, good.enums), isEmpty);
    });

    test('OM-28 every finding of a misuse of the eleven', () async {
      final r = await _readSource('broken_more', _broken);
      final findings = validateObjectModel(r.classes, r.enums);
      expect([for (final f in findings) '${f.code} ${f.location}']..sort(), [
        'constOutsideType Bad.notConstList',
        'constOutsideType Bad.shapeConst',
        'dependentEmpty Keys.@DependentRequired(a)',
        'dependentSelf Keys.@DependentRequired(b)',
        'dependentUnknownField Keys.@DependentRequired(b)',
        'keywordNotApplicable Bad.itemMinStrings',
        'keywordNotApplicable Bad.minPropsString',
        'keywordNotApplicable Bad.notConstInt',
        'keywordNotApplicable Bad.uniqueString',
        'listBoundNeverApplies Keys.@ListBound(a)',
        'listBoundNotList Keys.@ListBound(a)',
        'listBoundUnknownField Keys.@ListBound(nope)',
        'mapRootShape BadRoot.@MapRoot',
        'minPropertiesNegative Bad.negative',
        'minPropertiesNegative Negative.@MinProperties(-1)',
        'minPropertiesUnreachable Unreach.@MinProperties(3)',
        'minimumAboveMaximum Bad.crossed',
        'nullableNotRequired Bad.optionalNullable',
        'nullableTypeNotNullable Bad.nonNullable',
        'onePresentRequired Keys.@OnePresent(a, must)',
        'onePresentTooFew Keys.@OnePresent(a)',
        'onePresentUnknownField Keys.@OnePresent(a, nope)',
        'patternKeysNotMap Pats.notMap',
        'patternKeysOverlap Pats.overlap',
        'patternKeysRequired Pats.req',
        'patternKeysTwice Pats.twice',
        'patternKeysWithKeyPattern Pats.withKey',
        'valuesEmpty Bad.empty',
        'valuesEmpty Bad.emptyShape',
        'valuesMixed Bad.mixed',
        'valuesOutsideType Bad.intOnString',
        'valuesOutsideType Bad.stringOnInt',
      ], reason: findings.join('\n'));
      expect(
        [
          for (final f in findings)
            if (f.code == 'valuesOutsideType') f.message,
        ],
        ['whole-number values on String?', 'string values on int?'],
      );
    });
  });

  group('schema writer', () {
    test('JS-20 each construct as the hand-kept schemas write it', () {
      expect(prop('categories'), {
        'description': 'The categories: named ones or `x-<name>`.',
        'type': ['array', 'null'],
        'items': {
          'anyOf': [
            {
              'type': 'string',
              'enum': ['todo', 'other'],
            },
            {'type': 'string', 'pattern': r'^x-[a-z]+$'},
          ],
        },
        'minItems': 1,
        'uniqueItems': true,
      });
      final mode = (prop('mode')['anyOf'] as List).first as Map;
      expect(mode['oneOf'], [
        {
          'type': 'string',
          'enum': ['main', 'free'],
        },
        {
          'type': 'array',
          'minItems': 1,
          'items': {
            'type': 'string',
            'enum': ['main', 'free'],
          },
          'uniqueItems': true,
        },
      ]);
      expect(prop('userFirst'), {
        'description': 'The minutes the user gets first.',
        'type': ['integer', 'null'],
        'enum': [0, 1, 3, null],
        'default': 0,
      });
      expect(prop('endMapping')['additionalProperties'], {
        'type': 'string',
        'enum': ['completed', 'cancelled'],
      });
      expect(prop('endMapping').containsKey('enum'), isFalse);
      expect(prop('default')['not'], {'const': 'remove'});
      expect(prop('options')['items'], {
        'type': 'string',
        'not': {'const': 'remove'},
      });
      expect(prop('options')['uniqueItems'], isTrue);
      expect(prop('weekdays')['items'], {
        'type': 'number',
        'minimum': 0,
        'maximum': 6,
      });
      final phase = def('Phase');
      expect(phase['dependentRequired'], {
        'postGate': ['gate'],
      });
      expect(phase['if'], {
        'not': {
          'required': ['gate'],
        },
      });
      expect(phase['then'], {
        'properties': {
          'steps': {'minItems': 1},
        },
      });
      expect(phase.containsKey('allOf'), isFalse);
      expect(
        def('DocRef')['oneOf'],
        required(['path', 'paths', 'fromVariable']),
      );
      final section = def('Section');
      expect((section['properties'] as Map).keys, ['convert']);
      expect(section['patternProperties'], {
        r'^.+-defines$': {r'$ref': r'#/$defs/Defines'},
      });
      expect(section['additionalProperties'], isFalse);
      expect(def('Applies')['minProperties'], 1);
      final entry = def('ModelEntry');
      expect(entry['required'], ['id', 'note', 'link']);
      expect((entry['properties'] as Map)['note'], {
        'description': 'A note, possibly null.',
        'type': ['string', 'null'],
      });
      expect((entry['properties'] as Map)['link'], {
        'description': 'A link, possibly null.',
        'anyOf': [
          {r'$ref': r'#/$defs/Defines'},
          {'type': 'null'},
        ],
      });
      expect((entry['properties'] as Map)['id'], {
        'description': 'The id.',
        'type': 'string',
      });
      for (final s in [schema, types]) {
        expect(
          JsonSchemaValidator({r'$ref': jsonSchemaDialect}).errors(s),
          isEmpty,
        );
      }
    });

    test('JS-21 the good samples validate; each bad one fails where it '
        'breaks a construct', () {
      final validator = JsonSchemaValidator(schema);
      final goodSample = {
        'categories': ['todo', 'x-mine'],
        'mode': ['main', 'free'],
        'userFirst': 3,
        'endMapping': {'done': 'completed'},
        'default': 'react',
        'options': ['a', 'b'],
        'weekdays': [0, 6],
        'phases': [
          {
            'steps': ['a'],
          },
          {'steps': <Object?>[], 'gate': 'g', 'postGate': 'p'},
        ],
        'documents': [
          {'path': 'a.md'},
          {
            'paths': ['b.md'],
          },
          {'fromVariable': 'v'},
        ],
        'section': {'convert': true, 'web-defines': <String, Object?>{}},
        'applies': {'os': 'mac'},
        'entries': [
          {'id': 'a', 'note': null, 'link': null},
          {
            'id': 'b',
            'note': 'n',
            'link': {'name': 'x'},
          },
        ],
      };
      expect(validator.errors(goodSample), isEmpty);
      expect(validator.errors({'mode': 'main'}), isEmpty);
      String where(Map<String, Object?> sample) => [
        for (final e in sortedByPath(validator.errors(sample)))
          '${e.location} ${e.keyword}',
      ].join(', ');
      expect(
        where({
          'categories': ['todo', 'todo'],
        }),
        contains('categories uniqueItems'),
      );
      expect(
        where({
          'categories': ['nope'],
        }),
        contains('categories/0 anyOf'),
      );
      expect(where({'mode': 'nope'}), contains('mode'));
      expect(where({'userFirst': 2}), contains('userFirst enum'));
      expect(
        where({
          'endMapping': {'done': 'nope'},
        }),
        contains('endMapping/done enum'),
      );
      expect(where({'default': 'remove'}), contains('default not'));
      expect(
        where({
          'options': ['a', 'remove'],
        }),
        contains('options/1 not'),
      );
      expect(
        where({
          'weekdays': [7],
        }),
        contains('weekdays/0 maximum'),
      );
      expect(
        where({
          'weekdays': [-1],
        }),
        contains('weekdays/0 minimum'),
      );
      expect(
        where({
          'phases': [
            {'steps': <Object?>[]},
          ],
        }),
        contains('phases/0/steps minItems'),
      );
      expect(
        where({
          'phases': [
            {
              'steps': ['a'],
              'postGate': 'p',
            },
          ],
        }),
        contains('phases/0 dependentRequired'),
      );
      for (final bad in [
        <String, Object?>{},
        {'path': 'a', 'fromVariable': 'v'},
      ]) {
        expect(
          where({
            'documents': [bad],
          }),
          contains('documents/0 oneOf'),
          reason: '$bad',
        );
      }
      // A class itself, for the class fields (nullable: `anyOf` [class,
      // null], whose failure names only the `anyOf`).
      String inDef(String name, Map<String, Object?> sample) {
        final v = JsonSchemaValidator({
          r'$defs': schema[r'$defs'],
          r'$ref': '#/\$defs/$name',
        });
        return [
          for (final e in sortedByPath(v.errors(sample)))
            '${e.location} ${e.keyword}',
        ].join(', ');
      }

      expect(
        where({
          'section': {'web-defines': 5},
        }),
        contains('section'),
      );
      expect(inDef('Section', {'web-defines': 5}), contains('web-defines'));
      expect(
        inDef('Section', {'defines': <String, Object?>{}}),
        contains('additionalProperties'),
      );
      expect(where({'applies': <String, Object?>{}}), contains('applies'));
      expect(inDef('Applies', const {}), contains('minProperties'));
      expect(
        where({
          'entries': [
            {'id': 'a', 'note': null},
          ],
        }),
        contains('entries/0 required'),
      );
    });

    test('JS-22 a map root is written as its map', () {
      expect(types['description'], 'The package types: type name to type.');
      expect(types['type'], 'object');
      expect(types['propertyNames'], {'pattern': r'^[a-z_]+$'});
      expect(types['additionalProperties'], {
        'anyOf': [
          {r'$ref': r'#/$defs/PackageType'},
          {'type': 'null'},
        ],
      });
      expect(types.containsKey('properties'), isFalse);
      expect((types[r'$defs'] as Map).keys, ['PackageType']);
      final validator = JsonSchemaValidator(types);
      expect(
        validator.errors({
          'dart': {'language': 'dart'},
          'flutter': null,
        }),
        isEmpty,
      );
      String where(Map<String, Object?> sample) => [
        for (final e in sortedByPath(validator.errors(sample)))
          '${e.location} ${e.keyword}',
      ].join(', ');
      // A key refused by `propertyNames` is reported as its pattern.
      expect(where({'Bad-Name': null}), ' pattern');
      expect(
        where({
          'dart': {'nope': 1},
        }),
        contains('dart'),
      );
    });
  });
}
