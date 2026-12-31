// ModelReader on the annotated fixture model (test/fixtures/sample_model):
//
// - MR-1 classes and enums are read, statics and build-version files are not;
// - MR-2 each field's type is classified: list first, then enum, opaque,
//   primitive, complex; nullability changes no kind;
// - MR-3 a field without a comment inherits its superclass's, and the
//   superclass chain is recorded;
// - MR-4 annotation arguments are constant-folded: defaults written, a Type as
//   its class name, enums qualified, maps and serialized objects as JSON
//   objects, markers empty;
// - MR-5 a constant object the rules do not serialize stops the run, naming
//   the class, the member, the annotation and the argument;
// - MR-6 the rules override or drop an argument;
// - MR-7 the rules add class and field extras, with the reader's serializer;
// - MR-8 the source folder and file filter come from the rules;
// - MR-10 an enum keeps its own doc comment, markers removed;
// - MR-11 a map is classified before a list: its key and value types, the
//   value complex or an enum;
// - MR-12 a repeated annotation is kept once per occurrence, in order;
// - MR-15 the write mode lockedRevision is read as an enum constant.

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

import 'support/fixture_package.dart';

final _fixture = fixturePackage();

/// The fixture's rules: `Prose` is opaque, `Pattern` objects serialize, a
/// class carries whether it is stored, a field the target it refers to.
class _FixtureRules extends ModelRules {
  const _FixtureRules();

  @override
  bool isOpaqueType(String typeName) => typeName == 'Prose';

  @override
  bool serializesObject(InterfaceType type) => type.element.name == 'Pattern';

  @override
  Map<String, Object?> classExtras(ClassContext context) => {
    'stored': context.annotations.any((a) => a.name == 'Stored'),
  };

  @override
  Map<String, Object?> fieldExtras(FieldContext context) {
    final refersTo = context.element.metadata.annotations
        .map((a) => a.computeConstantValue())
        .whereType<DartObject>()
        .where((v) => v.type?.element?.name == 'RefersTo')
        .map((v) => context.serialize(v.getField('target')!, 'target'))
        .firstOrNull;
    return refersTo == null ? const {} : {'refersTo': refersTo};
  }
}

Future<ModelReader> _read([ModelRules rules = const _FixtureRules()]) async {
  final reader = ModelReader(createAnalysisDriver(_fixture), rules);
  await reader.analyzePackage(p.join(_fixture, 'lib'));
  return reader;
}

ModelField _field(ModelReader r, String cls, String name) =>
    r.classes[cls]!.fields.firstWhere((f) => f.name == name);

void main() {
  late ModelReader reader;
  setUpAll(() async => reader = await _read());

  test('MR-1 classes and enums are read, statics and versioner files not', () {
    expect(
      reader.classes.keys,
      unorderedEquals([
        'Stored',
        'RefersTo',
        'Pattern',
        'Holder',
        'Marker',
        'Base',
        'Todo',
        'Decision',
        'Person',
        'Prose',
        'SampleModel',
        'TodoRecord',
        'TodoDecision',
        'TrailEntry',
        'LeaseTable',
        'QueueSettings',
        'FleetSetup',
        'FleetHost',
        'PathRef',
        'UrlRef',
        'Schedule',
        'Item',
        'ItemPointer',
        'ItemList',
        'Settings',
      ]),
    );
    expect(
      reader.enums.keys,
      unorderedEquals(['Format', 'TodoState', 'TodoStatus', 'ItemType']),
    );
    expect(reader.enums['TodoState']!.values, ['open', 'active', 'done']);
    expect(reader.enums['TodoState']!.valueDocs, {
      'open': 'Not started yet.',
      'active': 'Being worked on.',
    });
    expect(
      reader.classes['Todo']!.fields.map((f) => f.name),
      isNot(contains('counter')),
    );
  });

  test('MR-2 each field is classified', () {
    final title = _field(reader, 'Todo', 'title');
    expect(
      [title.typeName, title.isPrimitive, title.isComplex],
      ['String', true, false],
    );

    final priority = _field(reader, 'Todo', 'priority');
    expect(
      [priority.typeName, priority.isNullable, priority.isPrimitive],
      ['int?', true, true],
    );
    expect(priority.isComplex, isFalse);

    final state = _field(reader, 'Todo', 'state');
    expect([state.isEnum, state.isComplex], [true, false]);
    expect(state.enumValues, ['open', 'active', 'done']);
    expect(state.enumValueDocs.keys, ['open', 'active']);

    final tags = _field(reader, 'Todo', 'tags');
    expect(
      [tags.isList, tags.typeName, tags.listElementTypeName],
      [true, 'List<String>', 'String'],
    );
    expect([tags.listElementIsComplex, tags.isPrimitive], [false, false]);

    final history = _field(reader, 'Todo', 'history');
    expect(
      [history.listElementIsEnum, history.listElementIsComplex],
      [true, false],
    );

    final decisions = _field(reader, 'Todo', 'decisions');
    expect(
      [decisions.listElementTypeName, decisions.listElementIsComplex],
      ['Decision', true],
    );

    final filedBy = _field(reader, 'Todo', 'filedBy');
    expect(
      [filedBy.typeName, filedBy.isNullable, filedBy.isComplex],
      ['Person?', true, true],
    );

    final notes = _field(reader, 'Todo', 'notes');
    expect(
      [notes.isOpaque, notes.isComplex, notes.isPrimitive],
      [true, false, false],
    );
  });

  test('MR-2b without the rule an opaque type is complex', () async {
    final plain = await _read(const _NoOpaqueRules());
    final notes = _field(plain, 'Todo', 'notes');
    expect([notes.isOpaque, notes.isComplex], [false, true]);
  });

  test('MR-3 inherited doc comments and the superclass chain', () {
    expect(
      _field(reader, 'Todo', 'id').docComment,
      'The identifier of the record.',
    );
    expect(reader.classes['Todo']!.superclassNames, ['Base']);
    expect(reader.classes['Base']!.superclassNames, isEmpty);
    expect(reader.classes['Todo']!.docComment, 'A todo record.');
  });

  test('MR-4 annotation arguments are constant-folded', () {
    final todo = reader.classes['Todo']!;
    expect(todo.getAnnotation('Stored')!.arguments, {
      'path': '_ai/quests/{quest}/todos.{quest}.todo.yaml',
      'format': 'Format.yaml',
      'tracked': true,
    });
    expect(todo.getAnnotation('Holder')!.arguments['value'], {
      'kind': 'Format.json',
      'note': 'x',
      'n': 2,
    });
    expect(todo.getAnnotation('Marker')!.arguments, isEmpty);
    expect(
      _field(reader, 'Todo', 'decisions').getAnnotation('RefersTo')!.arguments,
      {'target': 'Decision'},
    );
    final pattern =
        _field(
              reader,
              'Todo',
              'title',
            ).getAnnotation('Holder')!.arguments['value']
            as Map<String, Object?>;
    expect(pattern.keys.toList(), ['regex', 'note', 'strict']);
    expect(pattern, {
      r'regex': r'^\S',
      'note': 'no leading space',
      'strict': false,
    });
  });

  test('MR-5 an object the rules do not serialize stops the run', () async {
    await expectLater(
      _read(const ModelRules()),
      throwsA(
        isA<UnserializableAnnotationArgument>()
            .having((e) => e.className, 'className', 'Todo')
            .having((e) => e.member, 'member', 'title')
            .having((e) => e.annotation, 'annotation', 'Holder')
            .having((e) => e.argument, 'argument', 'value'),
      ),
    );
  });

  test('MR-6 the rules override or drop an argument', () async {
    final r = await _read(const _OverridingRules());
    expect(r.classes['Todo']!.getAnnotation('Stored')!.arguments, {
      'path': '<path>',
      'format': 'Format.yaml',
    });
  });

  test('MR-7 class and field extras', () {
    expect(reader.classes['Todo']!.extras, {'stored': true});
    expect(reader.classes['Person']!.extras, {'stored': false});
    expect(_field(reader, 'Todo', 'decisions').extras, {
      'refersTo': 'Decision',
    });
    expect(_field(reader, 'Todo', 'title').extras, isEmpty);
  });

  test(
    'MR-8 the source folder and the file filter come from the rules',
    () async {
      final r = await _read(const _OpaqueOnlyRules());
      expect(r.classes.keys, ['Prose']);
      expect(r.enums, isEmpty);

      final missing = ModelReader(
        createAnalysisDriver(_fixture),
        const ModelRules(),
      );
      await expectLater(
        missing.analyzePackage(p.join(_fixture, 'no_such_lib')),
        throwsA(isA<StateError>()),
      );
    },
  );

  test('MR-10 an enum keeps its own doc comment, markers removed', () {
    expect(reader.enums['TodoState']!.docComment, 'The state a todo is in.');
    expect(
      reader.enums['TodoStatus']!.docComment,
      'The status of a todo record.',
    );
    expect(
      reader.enums['Format']!.docComment,
      'The formats a stored class may have.',
    );
  });

  test('MR-11 a map field is classified with its key and value', () {
    ModelField f(String name) =>
        reader.classes['Settings']!.fields.firstWhere((x) => x.name == name);
    String show(ModelField x) =>
        '${x.typeName} map=${x.isMap} key=${x.mapKeyTypeName} '
        'value=${x.mapValueTypeName} complex=${x.mapValueIsComplex} '
        'enum=${x.mapValueIsEnum} list=${x.isList} '
        'fieldComplex=${x.isComplex} primitive=${x.isPrimitive} '
        'nullable=${x.isNullable}';
    expect(
      show(f('counts')),
      'Map<String, int> map=true key=String value=int complex=false '
      'enum=false list=false fieldComplex=false primitive=false '
      'nullable=false',
    );
    expect(
      show(f('decisions')),
      'Map<String, TodoDecision> map=true key=String value=TodoDecision '
      'complex=true enum=false list=false fieldComplex=false '
      'primitive=false nullable=true',
    );
    expect(f('notes').isMap, isFalse);
  });

  test('MR-12 a repeated annotation is kept once per occurrence', () {
    final stored = [
      for (final a in reader.classes['TodoRecord']!.annotations)
        if (a.name == 'StoredIn') a,
    ];
    expect(
      [for (final a in stored) a.arguments['name']],
      ['own', 'archived', 'session'],
    );
    expect(stored.last.arguments['tracked'], false);
    expect(
      reader.classes['TodoRecord']!
          .getAnnotation('StoredIn')!
          .arguments['name'],
      'own',
    );
  });

  test('MR-15 the write mode lockedRevision is read as an enum constant', () {
    expect(
      reader.classes['QueueSettings']!
          .getAnnotation('WriteDiscipline')!
          .arguments,
      {'mode': 'WriteMode.lockedRevision'},
    );
  });

  test('MR-9 isPrimitiveTypeName and stripNullable', () {
    expect(isPrimitiveTypeName('DateTime?'), isTrue);
    expect(isPrimitiveTypeName('Person'), isFalse);
    expect(stripNullable('int?'), 'int');
    expect(stripNullable('int'), 'int');
  });
}

/// Writes every `Stored.path` as `<path>` and drops `Stored.tracked`.
class _OverridingRules extends _FixtureRules {
  const _OverridingRules();

  @override
  Object? overrideArgument(
    String annotation,
    String argument,
    DartObject value,
  ) {
    if (annotation != 'Stored') return ModelRules.readAsUsual;
    return switch (argument) {
      'path' => '<path>',
      'tracked' => null,
      _ => ModelRules.readAsUsual,
    };
  }
}

/// Reads only `opaque.dart`.
class _OpaqueOnlyRules extends _FixtureRules {
  const _OpaqueOnlyRules();

  @override
  bool includeFile(String sourceDir, String filePath) =>
      p.basename(filePath) == 'opaque.dart';
}

/// The fixture's rules without the opaque type.
class _NoOpaqueRules extends _FixtureRules {
  const _NoOpaqueRules();

  @override
  bool isOpaqueType(String typeName) => false;
}
