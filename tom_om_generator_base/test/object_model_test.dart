// The object-model vocabulary (lib/src/vocabulary.dart) read by
// ObjectModelRules (lib/src/object_model.dart), on the fixture model's
// concepts.dart:
//
// - OM-1 the model's name and format major;
// - OM-2 the file a concept lives in: path pattern and base, format, tracked;
// - OM-3 the write discipline (lockedRevision for running state included);
// - OM-4 the language targets (the todo record: typescript and schema only);
// - OM-5 the schema identity;
// - OM-6 openness;
// - OM-7 field rules: key, required, type, pattern, default, values, doc;
// - OM-8 relations: references (cross-quest) and derived inverse fields;
// - OM-9 the fixture's definition validates clean;
// - OM-10 every validation finding on a broken definition;
// - OM-11 a model's own annotation of a vocabulary name is not vocabulary;
// - OM-12 a class read with other rules gets the defaults;
// - OM-13 the value keywords: minimum and maximum, lengths, element counts and
//   element lengths;
// - OM-14 alternatives (@OneOf, @AnyOf: types and shapes) and union types are
//   read;
// - OM-15 the discriminators a reader tells alternatives apart by;
// - OM-16 conditional rules (@When) on a class and on a field are read;
// - OM-17 whenViolations, the reference a generated validator follows, finds
//   what the schema finds in the item samples;
// - OM-18 maps (key pattern), constants and media types are read;
// - OM-19 a concept's named locations, in declaration order, the first its
//   main location.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';
import 'package:yaml/yaml.dart';

import 'support/fixture_package.dart';

/// The object-model rules, reading only the fixture's concepts.dart (the
/// other fixture files use the fixture's own annotations).
class _ConceptRules extends ObjectModelRules {
  const _ConceptRules();

  @override
  bool includeFile(String sourceDir, String filePath) =>
      p.basename(filePath) == 'concepts.dart';
}

Future<ModelReader> _read(String package, ModelRules rules) async {
  final reader = ModelReader(createAnalysisDriver(package), rules);
  await reader.analyzePackage(p.join(package, 'lib'));
  return reader;
}

void main() {
  late ModelReader reader;
  late Map<String, ModelClass> c;
  setUpAll(() async {
    reader = await _read(fixturePackage(), const _ConceptRules());
    c = reader.classes;
  });

  FieldSpec spec(String cls, String field) =>
      c[cls]!.fields.firstWhere((f) => f.name == field).spec;

  test('OM-1 the model name and format major', () {
    expect(c['SampleModel']!.concept.model, 'sample_pom');
    expect(c['SampleModel']!.concept.formatMajor, 16);
    expect(c['TodoRecord']!.concept.formatMajor, isNull);
  });

  test('OM-2 the file a concept lives in', () {
    final todo = c['TodoRecord']!.concept.storage!;
    expect(todo.path, 'quests/{quest}/todos.{quest}.todo.yaml');
    expect(
      [todo.base, todo.format, todo.tracked],
      [PathBase.ai, FileFormat.yaml, true],
    );
    expect(todo.placeholders, ['quest', 'quest']);
    expect(todo.hasSchemaFile, isTrue);

    final trail = c['TrailEntry']!.concept.storage!;
    expect(trail.format, FileFormat.markdownEntries);
    expect(trail.placeholders, ['quest', 'host']);
    expect(trail.hasSchemaFile, isFalse);

    final leases = c['LeaseTable']!.concept.storage!;
    expect(
      [leases.base, leases.format, leases.tracked],
      [PathBase.tomRoot, FileFormat.gitRef, false],
    );
    expect(leases.hasSchemaFile, isFalse);

    expect(c['TodoDecision']!.concept.storage, isNull);
  });

  test('OM-3 the write discipline', () {
    expect(c['TodoRecord']!.concept.writeMode, WriteMode.documentEdit);
    expect(c['TrailEntry']!.concept.writeMode, WriteMode.appendOnlyPerHost);
    expect(c['LeaseTable']!.concept.writeMode, WriteMode.gitCompareAndSwap);
    // Running state: lock file, content-hash revision check, atomic write.
    expect(c['QueueSettings']!.concept.writeMode, WriteMode.lockedRevision);
    expect(c['QueueSettings']!.concept.storage!.tracked, isFalse);
    expect(c['TodoDecision']!.concept.writeMode, isNull);
  });

  test('OM-4 the language targets', () {
    final todo = c['TodoRecord']!.concept;
    expect(todo.targets, {LanguageTarget.typescript, LanguageTarget.schema});
    expect(todo.generates(LanguageTarget.dart), isFalse);
    expect(c['TrailEntry']!.concept.targets, LanguageTarget.values.toSet());
  });

  test('OM-5 the schema identity', () {
    final todo = c['TodoRecord']!.concept;
    expect(todo.schemaId, endsWith('/schemas/todo/1.3/todo.schema.json'));
    expect(todo.schemaVersion, '1.3');
    expect(c['TrailEntry']!.concept.schemaId, isNull);
  });

  test('OM-6 openness', () {
    expect(c['TodoRecord']!.concept.open, isTrue);
    expect(c['TodoDecision']!.concept.open, isFalse);
  });

  test('OM-7 field rules', () {
    final id = spec('TodoRecord', 'id');
    expect(
      [id.key, id.required, id.pattern],
      ['id', true, r'^[a-z][A-Za-z0-9_-]*$'],
    );
    expect(spec('TodoRecord', 'status').defaultValue, 'TodoStatus.notStarted');
    final created = spec('TodoRecord', 'created');
    expect(
      [created.type, created.doc, created.required],
      ['date', 'The creation date, YYYY-MM-DD.', false],
    );
    final priority = spec('TodoRecord', 'priority');
    expect(priority.values, ['low', 'medium', 'high']);
    expect(priority.defaultValue, 'medium');
    expect(spec('TodoRecord', 'blockedBy').key, 'blocked_by');
    final plain = spec('TodoRecord', 'decisions');
    expect(
      [plain.key, plain.required, plain.type, plain.reference],
      ['decisions', false, null, null],
    );
  });

  test('OM-8 relations', () {
    final blockedBy = spec('TodoRecord', 'blockedBy').reference!;
    expect([blockedBy.target, blockedBy.crossQuest], ['TodoRecord', true]);
    final blocking = spec('TodoRecord', 'blocking');
    expect(blocking.isDerived, isTrue);
    expect(
      [blocking.inverse!.field, blocking.inverse!.concept],
      ['blockedBy', 'TodoRecord'],
    );
    expect(spec('TodoRecord', 'blockedBy').isDerived, isFalse);
  });

  test('OM-9 the fixture definition validates clean', () {
    expect(validateObjectModel(c, reader.enums), isEmpty);
  });

  test('OM-10 every finding of a broken definition', () async {
    final dir = Directory.systemTemp.createTempSync('om_broken_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pkg = p.normalize(dir.absolute.path);
    File(p.join(pkg, 'pubspec.yaml')).writeAsStringSync(
      'name: broken\nenvironment:\n  sdk: ^3.13.0\n'
      'dependencies:\n  tom_om_generator_base: any\n',
    );
    File(p.join(pkg, 'lib', 'src', 'broken.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:tom_om_generator_base/annotations.dart';

enum Kind { a, b }

@ObjectModel('one', formatMajor: 1)
class RootOne {}

@ObjectModel('two', formatMajor: 2)
class RootTwo {}

class Other {}

@StoredIn('x.yaml')
@StoredIn('y.yaml')
@StoredIn('z.md', name: 'notes', format: FileFormat.markdownEntries)
@Targets([])
@When.present('nope', then: [Require.present('good')])
@When.contains('good', 'x', then: [Require.present('missing')])
@When.equals('bad', 'x')
class Broken {
  @RefersTo(Other)
  String good = '';

  @RefersTo(Missing)
  String? bad;

  @InverseOf('nothing', concept: Other)
  List<String> derived = [];

  @Field(pattern: '[unclosed')
  String? pat;

  @Field(defaultValue: 'c', values: ['a', 'b'])
  String? outside;

  @Field(values: ['a'])
  Kind kind = Kind.a;

  @Field(key: 'good')
  String? clash;

  @Field(minLength: 1, itemMinLength: 1)
  int notAString = 0;

  @Field(minimum: 5, maximum: 2)
  int range = 3;

  @Field(minItems: 3, maxItems: 1)
  List<String> few = [];

  @Field(itemMaxLength: 2, minimum: 1)
  List<int> numbers = [];

  @OneOf([])
  Object? none;

  @OneOf([Missing, Other])
  Object? unknown;

  @OneOf([Shape.string(), Shape.string(pattern: 'x')])
  Object? twoStrings;

  @OneOf([Other, Spare])
  Object? twoPlainClasses;

  @OneOf([Other])
  @AnyOf([Other])
  Object? both;

  @UnionOf([])
  Object? noTypes;

  @UnionOf([JsonType.string])
  String? typedUnion;

  @UnionOf([JsonType.string])
  @OneOf([Other])
  Object? unionAndAlternatives;

  @When.present('ref', thenIs: Missing)
  Object? choosesUnknown;

  @When.present('zzz', thenIs: Other)
  Object? testsUnknown;

  @When.present('ref')
  Object? choosesNothing;

  Map<int, String> intKeys = {};

  @Field(keyPattern: 'x')
  String? keyOnString;

  @Field(constValue: 3)
  String? wrongConst;

  @Field(constValue: 'c')
  Kind kindConst = Kind.a;

  @Field(mediaType: 'text/markdown')
  int? mediaOnInt;

  @Field(mediaType: 'markdown')
  String? badMedia;
}

class Spare {}

class Missing {}
''');
    withPackageConfig(pkg, name: 'broken');
    final r = await _read(pkg, const ObjectModelRules());
    // Missing is a class of the model; remove it to name nothing.
    r.classes.remove('Missing');
    final findings = validateObjectModel(r.classes, r.enums);
    expect(
      [
        for (final f in findings)
          if (f.location == 'Broken.notAString' ||
              f.location == 'Broken.numbers')
            f.message,
      ],
      [
        '`minLength` applies to a string field, not to int',
        '`itemMinLength` applies to a list of strings, not to int',
        '`minimum` applies to a number field, not to List<int>',
        '`itemMaxLength` applies to a list of strings, not to List<int>',
      ],
    );
    expect(
      {for (final f in findings) '${f.code} ${f.location}'},
      {
        'formatMajorTwice (model)',
        'targetsEmpty Broken',
        'storageWithoutWrite Broken',
        'referenceUnknown Broken.bad',
        'inverseUnknown Broken.derived',
        'patternInvalid Broken.pat',
        'defaultOutsideDomain Broken.outside',
        'valuesOnEnum Broken.kind',
        'keyTwice Broken.clash',
        'keywordNotApplicable Broken.notAString',
        'minimumAboveMaximum Broken.range',
        'minimumAboveMaximum Broken.few',
        'keywordNotApplicable Broken.numbers',
        'alternativesEmpty Broken.none',
        'alternativeUnknown Broken.unknown',
        'alternativesIndistinct Broken.twoStrings',
        'alternativesIndistinct Broken.twoPlainClasses',
        'alternativesTwice Broken.both',
        'unionEmpty Broken.noTypes',
        'unionNotObject Broken.typedUnion',
        'unionWithAlternatives Broken.unionAndAlternatives',
        'whenUnknownField Broken.@When(nope)',
        'whenContainsNotList Broken.@When(good)',
        'whenUnknownField Broken.@When(good)',
        'whenEmpty Broken.@When(bad)',
        'whenTypeUnknown Broken.choosesUnknown',
        'whenUnknownField Broken.testsUnknown',
        'whenEmpty Broken.choosesNothing',
        'mapKeyNotString Broken.intKeys',
        'keyPatternNotMap Broken.keyOnString',
        'constOutsideType Broken.wrongConst',
        'constOutsideType Broken.kindConst',
        'mediaTypeNotString Broken.mediaOnInt',
        'mediaTypeInvalid Broken.badMedia',
        'locationNameTwice Broken',
        'locationFormatsDiffer Broken',
      },
    );
  });

  test(
    'OM-11 a model\'s own annotation of a vocabulary name is not read',
    () async {
      final all = await _read(fixturePackage(), const _AllRules());
      // model.dart's Todo.decisions carries the fixture's own @RefersTo.
      final decisions = all.classes['Todo']!.fields.firstWhere(
        (f) => f.name == 'decisions',
      );
      expect(decisions.getAnnotation('RefersTo'), isNotNull);
      expect(decisions.spec.reference, isNull);
    },
  );

  test('OM-12 a class read with other rules gets the defaults', () async {
    final plain = await _read(fixturePackage(), const _PlainRules());
    final todo = plain.classes['TodoRecord']!;
    expect(todo.concept.storage, isNull);
    expect(todo.concept.targets, LanguageTarget.values.toSet());
    expect(
      todo.fields.firstWhere((f) => f.name == 'blockedBy').spec.key,
      'blockedBy',
    );
  });

  test('OM-13 the value keywords', () {
    final version = spec('FleetSetup', 'version');
    expect([version.minimum, version.maximum], [1, 9]);
    final hosts = spec('FleetSetup', 'hosts');
    expect([hosts.minItems, hosts.maxItems], [1, 16]);
    final root = spec('FleetHost', 'root');
    expect([root.minLength, root.maxLength], [1, 200]);
    final names = spec('FleetHost', 'hostnames');
    expect(
      [names.minItems, names.itemMinLength, names.itemMaxLength],
      [1, 1, 63],
    );
    expect(spec('FleetHost', 'weight').minimum, 0.5);
    final plain = spec('TodoRecord', 'id');
    expect([
      plain.minimum,
      plain.maximum,
      plain.minLength,
      plain.maxLength,
      plain.minItems,
      plain.maxItems,
      plain.itemMinLength,
      plain.itemMaxLength,
    ], everyElement(isNull));
  });

  test('OM-14 alternatives and union types are read', () {
    final day = spec('Schedule', 'day').alternatives!;
    expect(day.kind, AlternativeKind.oneOf);
    expect(
      [
        for (final a in day.shapes) [a.kind, a.minimum, a.maximum, a.value],
      ],
      [
        [ShapeKind.integer, 1, 31, null],
        [ShapeKind.constant, null, null, 'last'],
      ],
    );
    final reference = spec('Schedule', 'reference').alternatives!;
    expect([for (final a in reference.shapes) a.target], ['PathRef', 'UrlRef']);
    final sets = spec('Schedule', 'sets').alternatives!;
    expect(sets.kind, AlternativeKind.anyOf);
    expect(
      [for (final a in sets.shapes) a.label],
      ['TodoStatus', 'list of TodoStatus'],
    );
    expect(sets.shapes.last.element!.target, 'TodoStatus');
    expect(spec('Schedule', 'more').alternatives!.shapes, hasLength(2));
    expect(spec('Schedule', 'body').unionTypes, [
      JsonType.object,
      JsonType.string,
    ]);
    expect(spec('Schedule', 'body').alternatives, isNull);
    expect(spec('TodoRecord', 'id').unionTypes, isNull);
  });

  test('OM-15 the discriminators of the alternatives', () {
    String show(AlternativeDiscriminator d) =>
        '${d.shape.label} ${d.jsonType.name} ${d.requiredKeys} '
        '${d.value} ${d.distinct}';
    expect(
      [
        for (final d in discriminate(
          spec('Schedule', 'reference').alternatives!,
          c,
          reader.enums,
        ))
          show(d),
      ],
      ['PathRef object [path] null true', 'UrlRef object [url] null true'],
    );
    expect(
      [
        for (final d in discriminate(
          spec('Schedule', 'day').alternatives!,
          c,
          reader.enums,
        ))
          show(d),
      ],
      ['integer integer [] null true', '"last" string [] last true'],
    );
    expect(
      [
        for (final d in discriminate(
          spec('Schedule', 'sets').alternatives!,
          c,
          reader.enums,
        ))
          show(d),
      ],
      [
        'TodoStatus string [] null true',
        'list of TodoStatus array [] null true',
      ],
    );
  });

  test('OM-16 conditional rules are read', () {
    final rules = c['Item']!.concept.rules;
    expect(
      [for (final r in rules) '${r.test.name} ${r.field} ${r.values}'],
      [
        'contains itemTypes [issue]',
        'contains itemTypes [mail]',
        'equals state [closed]',
        'present ref []',
      ],
    );
    expect(
      [
        for (final r in rules.first.then)
          '${r.kind.name} ${r.field} ${r.pattern}',
      ],
      [r'pattern id ^[A-Z]+-[a-z]+$'],
    );
    expect(rules.first.otherwise.single.pattern, r'^[a-z][a-z0-9_-]*$');
    expect(rules[1].then.single.kind, RequireKind.present);
    expect(rules[2].otherwise.single.kind, RequireKind.absent);
    expect([rules.last.refuse, rules.first.refuse], [true, false]);
    final entry = spec('ItemList', 'items').when!;
    expect(
      [entry.test, entry.field, entry.thenIs, entry.elseIs],
      [ConditionTest.present, 'ref', 'ItemPointer', 'Item'],
    );
    expect(c['TodoRecord']!.concept.rules, isEmpty);
    expect(spec('TodoRecord', 'id').when, isNull);
  });

  test('OM-17 whenViolations finds what the schema finds', () {
    List<Object?> items(String name) =>
        (loadYaml(
              File(p.join('test', 'fixtures', 'samples', name))
                  .readAsStringSync(),
            ) as Map)['items']
            as List;
    Map<String, Object?> plain(Object? e) => {
      for (final MapEntry(:key, :value) in (e as Map).entries) '$key': value,
    };
    final item = c['Item']!;
    // A full item is checked; a pointer entry (with ref) is no item.
    List<List<String>> check(String name) => [
      for (final e in items(name))
        if (!(e as Map).containsKey('ref')) whenViolations(item, plain(e)),
    ];
    expect(check('items_good.yaml'), everyElement(isEmpty));
    expect(check('items_bad.yaml'), [
      [r'id does not match ^[a-z][a-z0-9_-]*$'],
      [r'id does not match ^[A-Z]+-[a-z]+$'],
      ['mail_to is required'],
      ['closed_on is not allowed'],
      ['closed_on is required'],
    ]);
    expect(whenViolations(item, {'id': 'x', 'ref': 'y'}), [
      'refused: ref present',
    ]);
  });

  test('OM-18 maps, constants and media types are read', () {
    final guidelines = spec('Settings', 'guidelines');
    expect(guidelines.keyPattern, r'^[a-z][a-z_]*$');
    expect(
      [for (final a in guidelines.alternatives!.shapes) a.label],
      ['string', 'list of string'],
    );
    expect(spec('Settings', 'values').unionTypes, [
      JsonType.string,
      JsonType.number,
      JsonType.boolean,
    ]);
    expect(spec('Settings', 'day').constValue, 'last');
    final status = spec('Settings', 'status');
    expect(
      [status.constValue, status.constName],
      ['TodoStatus.completed', 'completed'],
    );
    expect(spec('Settings', 'notes').mediaType, 'text/markdown');
    final plain = spec('TodoRecord', 'id');
    expect(
      [plain.keyPattern, plain.constValue, plain.mediaType],
      [null, null, null],
    );
  });

  test('OM-19 a concept\'s named locations', () {
    final todo = c['TodoRecord']!.concept;
    expect(
      [
        for (final l in todo.locations)
          '${l.name} ${l.path} ${l.base.name} ${l.format.name} ${l.tracked}',
      ],
      [
        'own quests/{quest}/todos.{quest}.todo.yaml ai yaml true',
        'archived quests/{quest}/todos-archived.{quest}.todo.yaml ai yaml true',
        'session quests/{quest}/session-todo.{host}.{quest}.todo.yaml ai yaml '
            'false',
      ],
    );
    expect(todo.storage, same(todo.locations.first));
    expect(todo.locations[2].placeholders, ['quest', 'host', 'quest']);
    final trail = c['TrailEntry']!.concept;
    expect(trail.locations, hasLength(1));
    expect(trail.storage!.name, isNull);
    expect(c['TodoDecision']!.concept.locations, isEmpty);
  });
}

/// The object-model rules over the whole fixture: they also serialize the
/// fixture's `Pattern` objects, which model.dart's annotations hold.
class _AllRules extends ObjectModelRules {
  const _AllRules();

  @override
  bool serializesObject(type) => type.element.name == 'Pattern';
}

/// Plain rules over concepts.dart only.
class _PlainRules extends ModelRules {
  const _PlainRules();

  @override
  bool includeFile(String sourceDir, String filePath) =>
      p.basename(filePath) == 'concepts.dart';
}
