/// Editing a build file by JSON Pointer (`buildkit :config-set`,
/// `:config-add`, `:config-remove`): comments and layout kept, schema
/// violations refused.
///
/// Test IDs: AIBBAS-CED-1..8.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

const _project = '''
# yaml-language-server: \$schema=x.json
# The project's build file.

project_id: ONE   # the id
natures:
  - tom-framework   # the framework
  - tom-flutter
checks:
  off:
    format.dart: "generated code"
''';

void main() {
  late Directory tmp;
  late String file;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_ced_');
    file = p.join(tmp.path, 'buildkit.yaml');
    File(file).writeAsStringSync(_project);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String text() => File(file).readAsStringSync();

  test('AIBBAS-CED-1: a pointer resolves keys, list indexes and `-`; a key '
      'with a dot or a slash is one segment', () {
    final doc = {
      'checks': {
        'off': {'links.dead': 'x', 'a/b': 'y'},
      },
      'natures': ['a', 'b'],
    };
    expect(parsePointer('/checks/off/links.dead', doc), [
      'checks',
      'off',
      'links.dead',
    ]);
    expect(parsePointer('checks/off/a~1b', doc), ['checks', 'off', 'a/b']);
    expect(parsePointer('/natures/1', doc), ['natures', 1]);
    expect(parsePointer('/natures/-', doc), ['natures', 2]);
    expect(parsePointer('/new/0', doc), ['new', '0']);
    expect(
      () => parsePointer('/natures/x', doc),
      throwsA(isA<ConfigEditException>()),
    );
  });

  test('AIBBAS-CED-2: set keeps comments and layout, creates missing '
      'mappings, reads the value as YAML', () {
    final r = editConfigFile(
      file,
      ConfigEditOp.set,
      '/checks/severity/docs.as-is',
      value: parseConfigValue('warning'),
      hasValue: true,
    );
    expect(r.written, isTrue);
    expect(r.keyPath, ['checks', 'severity', 'docs.as-is']);
    expect(text(), contains('# The project\'s build file.'));
    expect(text(), contains('project_id: ONE   # the id'));
    expect(text(), contains('  - tom-framework   # the framework'));
    expect(text(), contains('docs.as-is: warning'));
    editConfigFile(
      file,
      ConfigEditOp.set,
      '/recursive',
      value: parseConfigValue('false'),
      hasValue: true,
    );
    expect(text(), contains('recursive: false'));
    expect(parseConfigValue('[a, b]'), ['a', 'b']);
    expect(parseConfigValue('3', asString: true), '3');
  });

  test('AIBBAS-CED-3: add appends to a list (created when missing) in its '
      'own layout', () {
    editConfigFile(
      file,
      ConfigEditOp.add,
      '/natures',
      value: 'tom-server',
      hasValue: true,
    );
    expect(
      text(),
      contains(
        '  - tom-framework   # the framework\n  - tom-flutter\n'
        '  - tom-server\n',
      ),
    );
    editConfigFile(
      file,
      ConfigEditOp.add,
      '/navigation/exclude',
      value: 'gen/**',
      hasValue: true,
    );
    expect(text(), contains('gen/**'));
    expect(
      () => editConfigFile(
        file,
        ConfigEditOp.add,
        '/project_id',
        value: 'X',
        hasValue: true,
      ),
      throwsA(isA<ConfigEditException>()),
    );
  });

  test('AIBBAS-CED-4: remove a key, an item by index, items by value', () {
    editConfigFile(file, ConfigEditOp.remove, '/checks/off/format.dart');
    expect(text(), isNot(contains('format.dart')));
    editConfigFile(file, ConfigEditOp.remove, '/natures/0');
    expect(text(), isNot(contains('tom-framework')));
    editConfigFile(
      file,
      ConfigEditOp.remove,
      '/natures',
      value: 'tom-flutter',
      hasValue: true,
    );
    expect(text(), isNot(contains('tom-flutter')));
    expect(text(), contains('project_id: ONE   # the id'));
    final none = editConfigFile(file, ConfigEditOp.remove, '/nothing/here');
    expect(none.changed, isFalse);
  });

  test('AIBBAS-CED-5: an edit that breaks the schema is refused and writes '
      'nothing; force writes it', () {
    final r = editConfigFile(
      file,
      ConfigEditOp.set,
      '/project_id',
      value: 'toolong-id',
      hasValue: true,
    );
    expect(r.refused, isTrue);
    expect(r.written, isFalse);
    expect(r.introduced.single.pointer, '/project_id');
    expect(text(), _project);
    final forced = editConfigFile(
      file,
      ConfigEditOp.set,
      '/project_id',
      value: 'toolong-id',
      hasValue: true,
      force: true,
    );
    expect(forced.written, isTrue);
    expect(text(), contains('toolong-id'));
  });

  test('AIBBAS-CED-6: violations already in the file do not block an '
      'unrelated edit', () {
    File(file).writeAsStringSync('project_id: TOOLONGPROJECTID\n');
    final r = editConfigFile(
      file,
      ConfigEditOp.set,
      '/description',
      value: 'd',
      hasValue: true,
    );
    expect(r.written, isTrue);
    expect(r.introduced, isEmpty);
  });

  test('AIBBAS-CED-7: dry run writes nothing; a missing file is created by '
      'set; other files are refused', () {
    final dry = editConfigFile(
      file,
      ConfigEditOp.set,
      '/description',
      value: 'd',
      hasValue: true,
      dryRun: true,
    );
    expect(dry.changed, isTrue);
    expect(dry.written, isFalse);
    expect(dry.text, contains('description: d'));
    expect(text(), _project);
    final master = p.join(tmp.path, 'sub', kMasterConfigFile);
    Directory(p.dirname(master)).createSync();
    editConfigFile(
      master,
      ConfigEditOp.set,
      '/checks/off/docs.as-is',
      value: 'history',
      hasValue: true,
    );
    expect(File(master).readAsStringSync(), contains('docs.as-is: history'));
    expect(
      () => editConfigFile(
        p.join(tmp.path, 'pubspec.yaml'),
        ConfigEditOp.set,
        '/name',
        value: 'x',
        hasValue: true,
      ),
      throwsA(isA<ConfigEditException>()),
    );
  });

  test('AIBBAS-CED-8: the result as JSON names what happened', () {
    final r = editConfigFile(
      file,
      ConfigEditOp.set,
      '/description',
      value: 'd',
      hasValue: true,
    );
    expect(r.toJson(), {
      'file': p.normalize(p.absolute(file)),
      'kind': 'project',
      'op': 'set',
      'path': ['description'],
      'changed': true,
      'written': true,
      'refused': false,
      'violations': <Object>[],
    });
  });
}
