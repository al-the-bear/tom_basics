/// Writing a build file in place: comments, key order and layout stay.
///
/// Test IDs: AIBBAS-EDT-1..4.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

const _file = '''
# yaml-language-server: \$schema=x.json
# The project's build file.

project_id: ONE   # the id
navigation:
  # keep this comment
  recursive: false
checks:
  off:
    format.dart: "generated code"
''';

void main() {
  test('AIBBAS-EDT-1: setting a value keeps every comment and the order', () {
    final e = ConfigEditor(_file)
      ..set(['navigation', 'recursive'], true)
      ..set(['checks', 'severity', 'docs.as-is'], 'warning');
    final text = e.text;
    expect(text, contains('# yaml-language-server: \$schema=x.json'));
    expect(text, contains('project_id: ONE   # the id'));
    expect(text, contains('  # keep this comment\n  recursive: true'));
    expect(text, contains('docs.as-is: warning'));
    expect(text.indexOf('project_id'), lessThan(text.indexOf('navigation')));
  });

  test(
    'AIBBAS-EDT-2: append to a list (created when missing), remove a key',
    () {
      final e = ConfigEditor(_file)
        ..append(
          ['checks', 'exceptions'],
          {'rule': 'links.dead', 'path': 'a/**', 'reason': 'old'},
        )
        ..append(['checks', 'exceptions'], {'rule': 'links.x', 'reason': 'r'})
        ..remove(['checks', 'off'])
        ..remove(['not', 'there']);
      final text = e.text;
      expect(text, isNot(contains('format.dart')));
      expect(RegExp('rule: links').allMatches(text), hasLength(2));
      expect(text, contains('# The project\'s build file.'));
    },
  );

  test('AIBBAS-EDT-3: writeTo writes only a changed text; an empty file '
      'becomes a mapping', () {
    final tmp = Directory.systemTemp.createTempSync('aibb_edt_');
    try {
      final path = p.join(tmp.path, 'buildkit.yaml');
      File(path).writeAsStringSync(_file);
      expect(ConfigEditor.file(path).writeTo(path), isFalse);
      final e = ConfigEditor('')..set(['checks', 'off', 'docs.x'], 'why');
      expect(e.writeTo(path), isTrue);
      expect(File(path).readAsStringSync(), contains('docs.x: why'));
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });

  test('AIBBAS-EDT-4: an item appended to a block list followed by another '
      'key keeps the comments inside the list [2026-12-21]', () {
    const text =
        'checks:\n'
        '  exceptions:\n'
        '    - rule: a.b\n'
        '      reason: old\n'
        '    # note on c\n'
        '    - rule: a.c\n'
        '      reason: x\n'
        '  off:\n'
        '    f.g: h\n';
    final e = ConfigEditor(text)
      ..append(['checks', 'exceptions'], {'rule': 'a.d', 'reason': 'r'});
    expect(
      e.text,
      'checks:\n'
      '  exceptions:\n'
      '    - rule: a.b\n'
      '      reason: old\n'
      '    # note on c\n'
      '    - rule: a.c\n'
      '      reason: x\n'
      '    - rule: a.d\n'
      '      reason: r\n'
      '  off:\n'
      '    f.g: h\n',
    );
  });
}
