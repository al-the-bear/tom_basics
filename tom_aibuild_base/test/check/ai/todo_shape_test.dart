/// Pass 1 of the guard, SHAPE. Ports the shape-engine cases of
/// `_ai/schemas/test_todo_schema_guard.py` (corpus_duplicate_key_names_file_
/// and_line, corpus_timestamp_in_date_field_fails_and_its_date_passes,
/// engine_classify_message_contract, corpus_names_a_shared_classification,
/// duplicate_keys_are_refused_on_whichever_loader_is_in_use) and the
/// parse / torn-read / UTF-8 behaviour of `todo_validation.py`, plus what
/// the port decided (python-jsonschema's messages and evaluation, Python
/// regexes, the date format, the cross-check with `package:json_schema`).
///
/// Test IDs: AIBBAS-TSH-1..24.
library;

import 'dart:convert';
import 'dart:io';

import 'package:json_schema/json_schema.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart' show JsonSchemaReferenceError;
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_shape.dart';

String _tomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) throw StateError('no Tom root above ${Directory.current}');
    dir = up;
  }
}

final _schemaFile = todoSchemaPath(p.join(_tomRoot(), '_ai'));

Map<String, Object?> _schema() =>
    jsonDecode(File(_schemaFile).readAsStringSync()) as Map<String, Object?>;

const _valid = '''
quest: demo
todos:
  - id: demo1
    description: A valid item
    status: completed
    completed_date: 2026-07-27
''';

const _duplicateKey = '''
quest: demo
todos:
  - id: dup1
    description: A stamped completion date, then a null under the same key.
    status: completed
    completed_date: 2026-09-08
    completed_date: null
''';

const _timestampedDate = '''
quest: demo
todos:
  - id: demo1
    description: Completed, the date written as a timestamp
    status: completed
    completed_date: 2026-10-20T12:37:25+0200
    created: 2026-10-01
''';

Map<String, Object?> _todo(Map<String, Object?> fields) => {
  'todos': [fields],
};

/// One instance per branch of the classifier, with the keyword that must
/// fire, its label(s) and python-jsonschema's message (the guard's
/// `CLASSIFY_CONTRACT`, the messages measured with jsonschema 4.26).
final _contract = <(Map<String, Object?>, String, List<String>, String)>[
  (
    _todo({'id': 'a', 'description': 'd', 'status': 'done'}),
    'enum',
    ['enum:status'],
    "todos/0/status: 'done' is not one of ['not-started', 'in-progress', "
        "'blocked', 'completed', 'cancelled', 'decision-needed', 'failed', "
        "'waiting-for-repeat', 'group', 'none']",
  ),
  (
    _todo({
      'id': 'a',
      'description': 'd',
      'status': 'not-started',
      'priority': 'urgent',
    }),
    'enum',
    ['enum:priority'],
    "todos/0/priority: 'urgent' is not one of ['low', 'medium', 'high', "
        "'critical', None]",
  ),
  (
    _todo({'id': 'a', 'status': 'not-started'}),
    'required',
    ['missing:description'],
    "todos/0: 'description' is a required property",
  ),
  (
    _todo({'id': 'BAD', 'description': 'd', 'status': 'not-started'}),
    'pattern',
    ['pattern:id'],
    "todos/0/id: 'BAD' does not match "
        "'^(?:[a-z][a-z0-9_äñößü-]*|[0-9][a-z0-9_äñößü-]*[a-zäñößü]"
        "[a-z0-9_äñößü-]*)\$'",
  ),
  (
    _todo({
      'id': 'a',
      'description': 'd',
      'status': 'not-started',
      'tags': 'scalar',
    }),
    'type',
    ['type:tags'],
    "todos/0/tags: 'scalar' is not of type 'array', 'null'",
  ),
  (
    _todo({
      'id': 'a',
      'description': 'd',
      'status': 'not-started',
      'completed': true,
      'resolution': 'r',
      'text': 't',
    }),
    'additionalProperties',
    ['extra:completed', 'extra:resolution', 'extra:text'],
    "todos/0: Additional properties are not allowed ('completed', "
        "'resolution', 'text' were unexpected)",
  ),
  (
    _todo({
      'id': 'a',
      'description': 'd',
      'status': 'completed',
      'completed_date': '2026-10-20T12:37:25+0200',
    }),
    'format',
    ['format:completed_date'],
    "todos/0/completed_date: '2026-10-20T12:37:25+0200' is not a 'date'",
  ),
];

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('aibb_tsh_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void put(String rel, String text) {
    final f = File(p.join(tmp.path, rel));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  ShapeResult shape([TodoSchemaValidator? validator]) => checkShape(
    AiCorpus.onDisk(tmp.path),
    validator ?? TodoSchemaValidator(_schema()),
  );

  test('AIBBAS-TSH-1: a duplicate key is a parse error naming file and '
      'line (corpus_duplicate_key_names_file_and_line)', () {
    put('quests/demo/todos.dup.todo.yaml', _duplicateKey);
    final r = shape();
    final f = r.findings.single;
    expect(f.kind, 'parse-error');
    expect(f.path, 'quests/demo/todos.dup.todo.yaml');
    expect(f.line, 7);
    expect(f.detail, contains('Duplicate mapping key'));
    expect(f.detail, contains('line 7'));
    expect(r.perFile.keys, ['quests/demo/todos.dup.todo.yaml']);
    expect(r.perFile.values.single.single, startsWith('PARSE: '));
    expect(r.reasons, {'parse-error': 1});
  });

  test('AIBBAS-TSH-2: a timestamp in a date field fails and its date passes '
      '(corpus_timestamp_in_date_field_fails_and_its_date_passes)', () {
    put('quests/demo/todos.demo.todo.yaml', _timestampedDate);
    final bad = shape();
    expect(bad.perFile, hasLength(1));
    expect(bad.findings.map((f) => f.kind), ['format:completed_date']);
    put(
      'quests/demo/todos.demo.todo.yaml',
      _timestampedDate.replaceAll('2026-10-20T12:37:25+0200', '2026-10-20'),
    );
    final good = shape();
    expect(good.perFile, isEmpty);
    expect(good.findings, isEmpty);
  });

  test('AIBBAS-TSH-3: the classifier contract: one violation per row, its '
      'keyword, its labels and python-jsonschema\'s message '
      '(engine_classify_message_contract)', () {
    final v = TodoSchemaValidator(_schema());
    for (final (instance, keyword, labels, message) in _contract) {
      final errs = v.iterErrors(instance);
      expect(errs, hasLength(1), reason: '$keyword: $errs');
      expect(errs.single.keyword, keyword);
      expect(classifyShapeError(errs.single), labels);
      expect(errs.single.formatted, message);
    }
  });

  test('AIBBAS-TSH-4: a recognised keyword whose key cannot be named falls '
      'back to the raw label (engine_classify_message_contract, second '
      'half)', () {
    for (final (keyword, message) in const [
      ('required', '‘description’ is a required property'),
      (
        'additionalProperties',
        'Additional properties are not allowed (‘completed’ was unexpected)',
      ),
    ]) {
      final e = JsonSchemaError(keyword, message, const []);
      expect(classifyShapeError(e), [
        String.fromCharCodes(message.runes.take(60)),
      ]);
    }
    expect(quotedKeys("'a' and 'b'"), ['a', 'b']);
    expect(quotedKeys('‘a’'), isEmpty);
  });

  test('AIBBAS-TSH-5: the shared classification is named only when every '
      'finding alike is a schema class, twice or more '
      '(corpus_names_a_shared_classification)', () {
    expect(
      sharedClassification({'missing:priority': 4}),
      'all 4 findings are `missing:priority`; if you just edited the schema, '
      'that is where to look',
    );
    for (final label in [
      'enum:status',
      'extra:owner',
      'pattern:id',
      'type:tags',
    ]) {
      expect(sharedClassification({label: 2}), isNotNull, reason: label);
    }
    expect(sharedClassification({}), isNull);
    expect(sharedClassification({'missing:priority': 1}), isNull);
    expect(
      sharedClassification({'missing:priority': 3, 'enum:status': 1}),
      isNull,
    );
    expect(sharedClassification({'parse-error': 5}), isNull);
    expect(sharedClassification({"'x' is too long": 5}), isNull);
  });

  test('AIBBAS-TSH-6: through the pass, a schema tightened in memory makes '
      'every file fail alike and the hint names it '
      '(corpus_names_a_shared_classification, report half)', () {
    for (final (name, first) in const [('a', 'demo1'), ('b', 'demo3')]) {
      put(
        'quests/demo/todos.$name.todo.yaml',
        _valid.replaceAll('demo1', first),
      );
    }
    final clean = shape();
    expect(clean.perFile, isEmpty);
    expect(clean.hint, isNull);

    final tight = _schema();
    final todo = (tight[r'$defs'] as Map)['todo'] as Map;
    todo['required'] = [...(todo['required'] as List), 'priority'];
    final broken = shape(TodoSchemaValidator(tight));
    expect(broken.perFile, hasLength(2));
    expect(broken.hint, startsWith('all 2 findings are `missing:priority`'));
  });

  test('AIBBAS-TSH-7: a duplicate key is refused by the one loader; a '
      'single key parses '
      '(duplicate_keys_are_refused_on_whichever_loader_is_in_use)', () {
    expect(
      () => parseTodoYaml('a: 1\na: 2\n'),
      throwsA(
        isA<TodoParseError>().having((e) => e.duplicateKey, 'dup', isTrue),
      ),
    );
    expect(parseTodoYaml('a: 1\n'), {'a': 1});
  });

  test('AIBBAS-TSH-8: bytes that are no UTF-8 are a parse error, never a '
      'document with replacement characters', () {
    expect(
      () => decodeTodoBytes([0x61, 0x3a, 0x20, 0xff, 0x0a]),
      throwsA(
        isA<TodoParseError>().having(
          (e) => e.message,
          'message',
          contains('not UTF-8'),
        ),
      ),
    );
    final f = File(p.join(tmp.path, 'quests/demo/todos.bin.todo.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([...utf8.encode(_valid), 0xff, 0xfe]);
    expect(f.existsSync(), isTrue);
    final r = shape();
    expect(r.findings.single.kind, 'parse-error');
    expect(r.findings.single.detail, contains('not UTF-8'));
  });

  test('AIBBAS-TSH-9: text that is no YAML document (a torn write, two '
      'documents) is a parse error, not a crash', () {
    put('quests/demo/todos.torn.todo.yaml', 'quest: demo\ntodos:\n  - id: [');
    put('quests/demo/todos.two.todo.yaml', '$_valid---\n$_valid');
    final r = shape();
    expect(r.findings.map((f) => (f.kind, f.path)), [
      ('parse-error', 'quests/demo/todos.torn.todo.yaml'),
      ('parse-error', 'quests/demo/todos.two.todo.yaml'),
    ]);
    expect(r.reasons, {'parse-error': 2});
  });

  test('AIBBAS-TSH-10: an empty file is the document null, a type error '
      'at the root labelled type:?', () {
    put('quests/demo/todos.empty.todo.yaml', '');
    final r = shape();
    expect(r.findings.single.kind, 'type:?');
    expect(r.perFile.values.single, [": None is not of type 'object'"]);
  });

  test('AIBBAS-TSH-11: unquoted dates stay strings and YAML 1.1 booleans '
      'read as booleans, as the guard\'s reader normalises them', () {
    expect(parseTodoYaml('a: yes\nb: 2026-07-17\nc: on\n'), {
      'a': true,
      'b': '2026-07-17',
      'c': true,
    });
    put('quests/demo/todos.demo.todo.yaml', _valid);
    expect(shape().findings, isEmpty);
  });

  test('AIBBAS-TSH-12: one additionalProperties violation naming three keys '
      'is one error of the file and three labelled findings', () {
    put(
      'quests/demo/todos.demo.todo.yaml',
      '$_valid    completed: true\n    resolution: r\n    text: t\n',
    );
    final r = shape();
    expect(r.perFile.values.single, hasLength(1));
    expect(r.findings.map((f) => f.kind), [
      'extra:completed',
      'extra:resolution',
      'extra:text',
    ]);
    expect(r.findings.first.todoId, 'demo1');
    expect(r.findings.first.field, 'todos/0');
  });

  test('AIBBAS-TSH-13: the date format is exactly YYYY-MM-DD and a real '
      'day; non-strings are left to type', () {
    expect(isIsoDate('2026-10-20'), isTrue);
    expect(isIsoDate('2028-02-29'), isTrue);
    expect(isIsoDate('2026-02-29'), isFalse);
    expect(isIsoDate('2026-13-01'), isFalse);
    expect(isIsoDate('0000-01-01'), isFalse);
    expect(isIsoDate('20261020'), isFalse);
    expect(isIsoDate('2026-W43-1'), isFalse);
    expect(isIsoDate('2026-10-20T12:37:25'), isFalse);
    expect(isIsoDate('2026-10-20\n'), isTrue, reason: "Python's \$");
    expect(isIsoDate(5), isTrue);
    expect(isIsoDate(null), isTrue);
  });

  test('AIBBAS-TSH-14: Python regexes: \$ also before a final newline, . '
      'everything but \\n, \\d and \\s Unicode-wide, named groups', () {
    expect(pythonRegExp(r'^[a-z]+$').hasMatch('abc\n'), isTrue);
    expect(pythonRegExp(r'^[a-z]+$').hasMatch('abc\n\n'), isFalse);
    expect(pythonRegExp(r'^[^\n\r]*$').hasMatch('title\n'), isTrue);
    expect(pythonRegExp(r'^a.c$').hasMatch('a\rc'), isTrue);
    expect(pythonRegExp(r'^a.c$').hasMatch('a\nc'), isFalse);
    expect(pythonRegExp(r'^\d+$').hasMatch('٣٤'), isTrue);
    expect(pythonRegExp(r'^\s$').hasMatch('\x1c'), isTrue);
    expect(pythonRegExp(r'^\S+$').hasMatch('a\x85b'), isFalse);
    expect(pythonRegExp(r'^[^/\s]+$').hasMatch('a b'), isFalse);
    expect(pythonRegExp(r'^(?P<x>a)(?P=x)$').hasMatch('aa'), isTrue);
    expect(pythonRegExp(r'^a\-b$').hasMatch('a-b'), isTrue);
    expect(pythonRegExp(r'^\Aab\Z').hasMatch('ab'), isTrue);
    expect(pythonRegExp(r'b').hasMatch('abc'), isTrue, reason: 're.search');
  });

  test('AIBBAS-TSH-15: Python repr of the values a message quotes', () {
    expect(pyRepr("it's"), '"it\'s"');
    expect(pyRepr('a\'b"c'), "'a\\'b\"c'");
    expect(pyRepr('a\nb\\'), r"'a\nb\\'");
    expect(pyRepr('äñ '), r"'äñ\xa0'");
    expect(pyRepr(1.0), '1.0');
    expect(pyRepr(-1.5), '-1.5');
    expect(pyRepr(1e16), '1e+16');
    expect(pyRepr(0.0001), '0.0001');
    expect(pyRepr(0.00001), '1e-05');
    expect(pyRepr(123456789.125), '123456789.125');
    expect(pyRepr([1, true, null, 'x']), "[1, True, None, 'x']");
    expect(pyRepr({'a': 1, 'b': <Object?>[]}), "{'a': 1, 'b': []}");
  });

  test('AIBBAS-TSH-16: anyOf / oneOf / minimum / const carry '
      'python-jsonschema\'s message and its first 60 characters as label', () {
    final v = TodoSchemaValidator(_schema());
    final errs = v.iterErrors(
      _todo({
        'id': 'a',
        'description': 'd',
        'status': 'not-started',
        'scope': {'files': 'x'},
      }),
    );
    expect(errs.single.keyword, 'anyOf');
    expect(
      errs.single.formatted,
      "todos/0/scope: {'files': 'x'} is not valid under any of the given "
      'schemas',
    );
    expect(classifyShapeError(errs.single), [
      "{'files': 'x'} is not valid under any of the given schemas",
    ]);
    final local = TodoSchemaValidator({
      'properties': {
        'n': {'minimum': 0},
        'c': {'const': 'k'},
        'o': {
          'oneOf': [
            {'type': 'string'},
            {'type': 'string'},
          ],
        },
      },
    });
    expect(
      local.iterErrors({'n': -1.5, 'c': 'z', 'o': 'x'}).map((e) {
        return e.formatted;
      }),
      [
        'n: -1.5 is less than the minimum of 0',
        "c: 'k' was expected",
        "o: 'x' is valid under each of {'type': 'string'}, {'type': 'string'}",
      ],
    );
  });

  test('AIBBAS-TSH-17: errors inside if/then/else and allOf are yielded '
      'where they occur, not collapsed into one wrapper error', () {
    final v = TodoSchemaValidator(_schema());
    final errs = v.iterErrors(
      _todo({'id': 'BAD', 'description': 5, 'status': 'done'}),
    );
    expect(errs.map(classifyShapeError).expand((l) => l).toSet(), {
      'pattern:id',
      'type:description',
      'enum:status',
    });
  });

  test('AIBBAS-TSH-18: \$ref hides its siblings (Draft 7); propertyNames '
      'errors are reported at the object', () {
    final v = TodoSchemaValidator({
      r'$defs': {
        's': {'type': 'string'},
      },
      'properties': {
        'a': {r'$ref': r'#/$defs/s', 'type': 'integer'},
        'o': {
          'propertyNames': {'pattern': r'^[a-z]+$'},
        },
      },
    });
    expect(v.iterErrors({'a': 'x'}), isEmpty);
    final e = v.iterErrors({
      'o': {'B': 1},
    }).single;
    expect(classifyShapeError(e), ['pattern:o']);
  });

  test('AIBBAS-TSH-19: an unresolvable or remote \$ref is refused, not '
      'passed', () {
    final v = TodoSchemaValidator({r'$ref': r'#/$defs/missing'});
    expect(
      () => v.iterErrors(1),
      throwsA(isA<JsonSchemaReferenceError>()),
    );
    final remote = TodoSchemaValidator({r'$ref': 'http://x/y.json'});
    expect(
      () => remote.iterErrors(1),
      throwsA(isA<JsonSchemaReferenceError>()),
    );
  });

  test('AIBBAS-TSH-20: the verdicts agree with package:json_schema on the '
      'contract rows and on valid todos', () {
    final schema = _schema();
    final reference = JsonSchema.create(
      schema,
      schemaVersion: SchemaVersion.draft7,
      customFormats: {
        'date': (ctx, value) {
          if (!isIsoDate(value)) ctx.addError('not a date');
          return ctx;
        },
        'uri': (ctx, value) => ctx,
      },
    );
    final mine = TodoSchemaValidator(schema);
    final instances = [
      for (final row in _contract) row.$1,
      parseTodoYaml(_valid),
      parseTodoYaml(_timestampedDate),
      _todo({'ref': 'demo/x'}),
      _todo({'id': 'a', 'description': 'd', 'status': 'blocked'}),
    ];
    for (final i in instances) {
      expect(
        mine.isValid(i),
        reference.validate(i).isValid,
        reason: jsonEncode(i),
      );
    }
  });

  test('AIBBAS-TSH-21: a violation\'s finding names the todo it lies in and '
      'the instance path', () {
    put(
      'quests/demo/todos.demo.todo.yaml',
      '$_valid  - id: demo2\n    description: d\n    status: done\n',
    );
    final f = shape().findings.single;
    expect(f.kind, 'enum:status');
    expect(f.todoId, 'demo2');
    expect(f.field, 'todos/1/status');
    expect(f.path, 'quests/demo/todos.demo.todo.yaml');
  });

  test('AIBBAS-TSH-22: the corpus walk skips ztmp and sees each physical '
      'file once', () {
    put('quests/demo/todos.demo.todo.yaml', _valid);
    put('ztmp/scratch/todos.bad.todo.yaml', 'todos: x\n');
    Link(
      p.join(tmp.path, 'mount'),
    ).createSync(p.join(tmp.path, 'quests'), recursive: true);
    final corpus = AiCorpus.onDisk(tmp.path);
    expect(corpus.files, ['quests/demo/todos.demo.todo.yaml']);
    expect(shape().findings, isEmpty);
  });

  test('AIBBAS-TSH-23: the live corpus is read and its shape findings are '
      'well formed (anti-vacuity)', () {
    final corpus = corpusOnDisk(_tomRoot());
    expect(corpus.data.length, greaterThan(20));
    final r = checkShape(corpus, TodoSchemaValidator.fromFile(_schemaFile));
    for (final f in r.findings) {
      expect(f.path, isNotNull);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('AIBBAS-TSH-24: the rule is a constant repository rule of the ai '
      'scope that never caches', () {
    const rule = AiShapeRule();
    expect(rule.id, 'ai.shape');
    expect(rule.inputs.deterministic, isFalse);
    expect(rule.target.repositoryKinds, {'ai'});
  });
}
