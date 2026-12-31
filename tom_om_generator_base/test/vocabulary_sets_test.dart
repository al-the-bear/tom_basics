// The four constructs the todo schema needed beyond the vocabulary
// (decision TR-1 (a)), on a package written by the test:
//
// - MR-13 a list of lists (`List<List<String>>`) is read as one: its depth,
//   its element `List<String>` (no class), its innermost element;
// - OM-20 `@AnyPresent` key sets are read, repeatable, in order;
// - OM-21 a list alternative's keywords (minItems, maxItems, unique,
//   notContains, whenContains / maxItemsWhenContains) are read;
// - OM-22 a type test in a condition (`@When.present(ofType:)`) is read, and
//   whenHolds / whenViolations follow it and the key sets;
// - OM-23 the inner lists' element count (`itemMinItems`, `itemMaxItems`) is
//   read, and the good definition validates clean;
// - OM-24 every finding of a misuse of the four;
// - JS-17 each is written as the hand-kept todo schema writes it
//   (`anyOf` of `required`, the list keywords, `if` with a `type`, an array
//   of arrays), and the schema is a valid draft 2020-12 schema;
// - JS-18 the good samples validate; each bad sample fails exactly where it
//   breaks one of them;
// - JS-19 a field typed `Object` without alternatives is any value, never a
//   `$ref` to a class `Object` the schema does not define.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

import 'support/fixture_package.dart';

const _good = r'''
import 'package:tom_om_generator_base/annotations.dart';

/// The document.
@ObjectModel('sets', formatMajor: 1)
@StoredIn('sets.yaml')
@WriteDiscipline(WriteMode.documentEdit)
class Doc {
  /// The references.
  List<Ref>? refs;

  /// The reporters.
  List<Reporter>? reporters;

  /// The choice per aspect: a choice, added choices, replacing choices.
  @AnyOf([
    Shape.string(pattern: r'^[^+]'),
    Shape.listOf(
      Shape.string(pattern: r'^\+'),
      minItems: 1,
      unique: true,
      notContains: '+remove',
    ),
    Shape.listOf(
      Shape.string(pattern: r'^[^+]'),
      unique: true,
      whenContains: 'remove',
      maxItemsWhenContains: 1,
    ),
  ])
  Map<String, Object>? choices;

  /// The phases, each a non-empty list.
  @Field(itemMinItems: 1, itemMaxItems: 3)
  List<List<String>>? phases;

  /// The entries.
  List<Entry>? entries;
}

/// A reference: a path, a URL or a description.
@AnyPresent(['path', 'url', 'description'])
class Ref {
  /// The path.
  String? path;

  /// The URL.
  String? url;

  /// The description.
  String? description;
}

/// A reporter: a login or a name, and an email or a phone.
@AnyPresent(['login', 'name'])
@AnyPresent(['email', 'phone'])
class Reporter {
  /// The login.
  String? login;

  /// The name.
  String? name;

  /// The email.
  String? email;

  /// The phone.
  String? phone;
}

/// An entry: a pointer (a string `ref`) is refused here.
@When.present('ref', ofType: JsonType.string, refuse: true)
class Entry {
  /// The id.
  @Field(required: true)
  String id = '';

  /// What it points to.
  Object? ref;
}
''';

const _broken = r'''
import 'package:tom_om_generator_base/annotations.dart';

@AnyPresent(['only'])
@AnyPresent(['only', 'nope'])
@AnyPresent(['only', 'must'])
@When.present('name', ofType: JsonType.integer, refuse: true)
class Bad {
  String? only;

  @Field(required: true)
  String must = '';

  String? name;

  @AnyOf([
    Shape.listOf(Shape.string(), minItems: 3, maxItems: 1),
    Shape.listOf(Shape.string(), whenContains: 'remove'),
    Shape.listOf(Shape.string(), notContains: ['a']),
  ])
  Object? shapes;

  @Field(itemMinItems: 1)
  List<String>? flat;

  List<List<List<String>>>? deep;
}
''';

Future<ModelReader> _readSource(String name, String source) async {
  final dir = Directory.systemTemp.createTempSync('om_sets_${name}_');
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

void main() {
  late ModelReader good;
  late Map<String, Object?> schema;
  setUpAll(() async {
    final dir = Directory.systemTemp.createTempSync('om_sets_good_');
    final pkg = p.normalize(dir.absolute.path);
    File(p.join(pkg, 'pubspec.yaml')).writeAsStringSync(
      'name: sets\nenvironment:\n  sdk: ^3.13.0\n'
      'dependencies:\n  tom_om_generator_base: any\n',
    );
    File(p.join(pkg, 'lib', 'src', 'sets.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_good);
    withPackageConfig(pkg, name: 'sets');
    good = ModelReader(createAnalysisDriver(pkg), const ObjectModelRules());
    await good.analyzePackage(p.join(pkg, 'lib'));
    schema = jsonDecode(
      JsonSchemaWriter.encode(
        JsonSchemaWriter(good.classes, good.enums).schemaFor('Doc'),
      ),
    ) as Map<String, Object?>;
    dir.deleteSync(recursive: true);
  });

  ModelField field(String cls, String name) =>
      good.classes[cls]!.fields.firstWhere((f) => f.name == name);
  Map<String, Object?> def(String name) =>
      (schema[r'$defs']! as Map)[name] as Map<String, Object?>;
  Map<String, Object?> prop(String name) =>
      (schema['properties']! as Map)[name] as Map<String, Object?>;

  group('model reader', () {
    test('MR-13 a list of lists is read as one', () {
      final phases = field('Doc', 'phases');
      expect(phases.isList, isTrue);
      expect(phases.typeName, 'List<List<String>>');
      expect(phases.listDepth, 2);
      expect(phases.listElementIsList, isTrue);
      expect(phases.listElementTypeName, 'List<String>');
      expect(phases.listElementIsComplex, isFalse);
      expect(phases.innerElementTypeName, 'String');
      expect(phases.innerElementIsComplex, isFalse);
      final refs = field('Doc', 'refs');
      expect(refs.listDepth, 1);
      expect(refs.listElementIsList, isFalse);
      expect(refs.listElementIsComplex, isTrue);
      expect(refs.innerElementTypeName, isNull);
    });
  });

  group('object model', () {
    test('OM-20 key sets are read, repeatable, in order', () {
      expect(good.classes['Ref']!.concept.anyPresent, [
        ['path', 'url', 'description'],
      ]);
      expect(good.classes['Reporter']!.concept.anyPresent, [
        ['login', 'name'],
        ['email', 'phone'],
      ]);
      expect(good.classes['Doc']!.concept.anyPresent, isEmpty);
    });

    test('OM-21 a list alternative\'s keywords are read', () {
      final shapes = field('Doc', 'choices').spec.alternatives!.shapes;
      final added = shapes[1];
      expect(added.kind, ShapeKind.list);
      expect(added.minItems, 1);
      expect(added.maxItems, isNull);
      expect(added.unique, isTrue);
      expect(added.notContains, '+remove');
      expect(added.element!.pattern, r'^\+');
      final replacing = shapes[2];
      expect(replacing.whenContains, 'remove');
      expect(replacing.maxItemsWhenContains, 1);
      expect(replacing.minItems, isNull);
      expect(shapes[0].unique, isFalse);
    });

    test('OM-22 a type test is read, and the reference validators follow '
        'it and the key sets', () {
      final rule = good.classes['Entry']!.concept.rules.single;
      expect(rule.ofType, JsonType.string);
      expect(rule.refuse, isTrue);
      String keyOf(String f) => f;
      expect(whenHolds(rule, {'id': 'a', 'ref': 'q/a'}, keyOf), isTrue);
      expect(whenHolds(rule, {'id': 'a', 'ref': null}, keyOf), isFalse);
      expect(whenHolds(rule, {'id': 'a', 'ref': 5}, keyOf), isFalse);
      expect(whenHolds(rule, {'id': 'a'}, keyOf), isFalse);
      expect(
        whenViolations(good.classes['Entry']!, {'id': 'a', 'ref': 'q/a'}),
        ['refused: ref present'],
      );
      expect(
        whenViolations(good.classes['Entry']!, {'id': 'a', 'ref': null}),
        isEmpty,
      );
      expect(whenViolations(good.classes['Reporter']!, {'login': 'x'}), [
        'one of email, phone is required',
      ]);
      expect(
        whenViolations(good.classes['Reporter']!, {'name': 'x', 'phone': '1'}),
        isEmpty,
      );
      expect(whenViolations(good.classes['Ref']!, const {}), [
        'one of path, url, description is required',
      ]);
    });

    test('OM-23 the inner lists\' element count is read; the definition '
        'validates clean', () {
      final spec = field('Doc', 'phases').spec;
      expect(spec.itemMinItems, 1);
      expect(spec.itemMaxItems, 3);
      expect(validateObjectModel(good.classes, good.enums), isEmpty);
    });

    test('OM-24 every finding of a misuse of the four', () async {
      final r = await _readSource('broken_sets', _broken);
      final findings = validateObjectModel(r.classes, r.enums);
      expect(
        {for (final f in findings) '${f.code} ${f.location}'},
        {
          'anyPresentTooFew Bad.@AnyPresent(only)',
          'anyPresentUnknownField Bad.@AnyPresent(only, nope)',
          'anyPresentRequired Bad.@AnyPresent(only, must)',
          'whenOfTypeImpossible Bad.@When(name)',
          'minimumAboveMaximum Bad.shapes',
          'listConditionIncomplete Bad.shapes',
          'constOutsideType Bad.shapes',
          'keywordNotApplicable Bad.flat',
          'listTooDeep Bad.deep',
        },
        reason: findings.join('\n'),
      );
      expect(
        [
          for (final f in findings)
            if (f.code == 'keywordNotApplicable') f.message,
        ],
        ['`itemMinItems` applies to a list of lists, not to List<String>'],
      );
    });
  });

  group('schema writer', () {
    test('JS-17 each construct as the hand-kept todo schema writes it', () {
      expect(def('Ref')['anyOf'], [
        {
          'required': ['path'],
        },
        {
          'required': ['url'],
        },
        {
          'required': ['description'],
        },
      ]);
      expect(def('Reporter')['anyOf'], [
        {
          'required': ['login'],
        },
        {
          'required': ['name'],
        },
      ]);
      expect(def('Reporter')['allOf'], [
        {
          'anyOf': [
            {
              'required': ['email'],
            },
            {
              'required': ['phone'],
            },
          ],
        },
      ]);
      final choices =
          (prop('choices')['additionalProperties'] as Map)['anyOf'] as List;
      expect(choices[1], {
        'type': 'array',
        'minItems': 1,
        'items': {'type': 'string', 'pattern': r'^\+'},
        'not': {
          'contains': {'const': '+remove'},
        },
        'uniqueItems': true,
      });
      expect(choices[2], {
        'type': 'array',
        'items': {'type': 'string', 'pattern': r'^[^+]'},
        'if': {
          'contains': {'const': 'remove'},
        },
        'then': {'maxItems': 1},
        'uniqueItems': true,
      });
      expect(prop('phases'), {
        'description': 'The phases, each a non-empty list.',
        'type': ['array', 'null'],
        'items': {
          'type': 'array',
          'minItems': 1,
          'maxItems': 3,
          'items': {'type': 'string'},
        },
      });
      expect(def('Entry')['allOf'], [
        {
          'if': {
            'required': ['ref'],
            'properties': {
              'ref': {'type': 'string'},
            },
          },
          'then': false,
        },
      ]);
      expect(
        JsonSchemaValidator({r'$ref': jsonSchemaDialect}).errors(schema),
        isEmpty,
      );
    });

    test('JS-18 the good samples validate; each bad one fails where it '
        'breaks a construct', () {
      final validator = JsonSchemaValidator(schema);
      final goodSample = {
        'refs': [
          {'path': 'a.md'},
          {'url': 'https://x'},
          {'description': 'd', 'path': 'b.md'},
        ],
        'reporters': [
          {'login': 'l', 'email': 'e'},
          {'name': 'n', 'phone': '1'},
        ],
        'choices': {
          'one': 'react',
          'added': ['+react', '+vue'],
          'replacing': ['react', 'vue'],
          'removed': ['remove'],
          'none': <Object?>[],
        },
        'phases': [
          ['a'],
          ['b', 'c'],
        ],
        'entries': [
          {'id': 'a'},
          {'id': 'b', 'ref': null},
          {'id': 'c', 'ref': 5},
        ],
      };
      expect(validator.errors(goodSample), isEmpty);
      String where(Map<String, Object?> sample) => [
        for (final e in sortedByPath(validator.errors(sample)))
          '${e.location} ${e.keyword}',
      ].join(', ');
      expect(
        where({
          'refs': [
            {'other': 1},
          ],
        }),
        contains('refs/0 anyOf'),
      );
      expect(
        where({
          'reporters': [
            {'login': 'l'},
          ],
        }),
        contains('reporters/0 anyOf'),
      );
      for (final bad in [
        ['+a', '+a'],
        ['+remove'],
        ['remove', 'x'],
        ['a', 'a'],
        ['+a', 'b'],
      ]) {
        expect(
          where({
            'choices': {'x': bad},
          }),
          contains('choices/x anyOf'),
          reason: '$bad',
        );
      }
      expect(
        where({
          'phases': [<Object?>[]],
        }),
        contains('phases/0 minItems'),
      );
      expect(
        where({
          'phases': [
            ['a', 'b', 'c', 'd'],
          ],
        }),
        contains('phases/0 maxItems'),
      );
      expect(
        where({
          'entries': [
            {'id': 'a', 'ref': 'q/a'},
          ],
        }),
        contains('entries/0'),
      );
    });

    test('JS-19 an Object field is any value, no dangling reference', () {
      final ref = (def('Entry')['properties'] as Map)['ref'];
      expect(ref, {'description': 'What it points to.'});
      expect(jsonEncode(schema), isNot(contains(r'#/$defs/Object')));
    });
  });
}
