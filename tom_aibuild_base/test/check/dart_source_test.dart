/// Tests for `dartLinesInsideStrings` (dart_source.dart).
///
/// Test IDs: AIBBAS-DSRC-1..5.
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/dart_source.dart';

void main() {
  test('AIBBAS-DSRC-1: the lines after the opening line of a multi-line '
      'string, raw or not, single or double quoted, lie inside it; the '
      'closing line too, the line after it not [2027-01-02]', () {
    const source = """
a
const x = r'''
in1
''';
b
const y = \"\"\"
in2
\"\"\";
c
""";
    // A multi-line string drops a newline right after its opening quotes:
    // the first line of the source is `a`.
    expect(dartLinesInsideStrings(source), [
      false, // a
      false, // const x = r'''
      true, // in1
      true, // ''';
      false, // b
      false, // const y = """
      true, // in2
      true, // """;
      false, // c
      false, // after the last newline
    ]);
  });

  test('AIBBAS-DSRC-2: quotes in comments open nothing; a single-line '
      'string ends at its line; an escaped quote does not close a string '
      '[2027-01-02]', () {
    const source = """
// a ''' in a comment
/* and ''' in a block */
final s = 'it\\'s fine';
final u = 'unterminated
next
""";
    expect(dartLinesInsideStrings(source).every((x) => !x), isTrue);
  });

  test('AIBBAS-DSRC-3: an interpolation is code: a string inside it does not '
      'end the outer one, and the outer one goes on after it [2027-01-02]', () {
    const source = """
final s = '''
\${f('x')} and \${"y"}
still inside
''';
after
""";
    expect(dartLinesInsideStrings(source), [
      false,
      true,
      true,
      true,
      false,
      false,
    ]);
  });

  test('AIBBAS-DSRC-4: the code mask: code outside strings and comments, '
      'an interpolation inside a string code again [2027-01-02]', () {
    const source = r"""a 'b' // c
"d${e}f" /* g */ h""";
    final mask = dartCodeMask(source);
    String code() => String.fromCharCodes([
      for (var i = 0; i < source.length; i++)
        mask[i] ? source.codeUnitAt(i) : 0x2E,
    ]);
    // Quotes, string text, interpolation openers and comments are no
    // code; the expression and braces of an interpolation are.
    expect(code(), 'a ... ....\n....e}.. ....... h');
  });

  test('AIBBAS-DSRC-5: a backslash at the end of a line inside a string '
      'keeps the line count [2027-01-02]', () {
    const source = "final s = '''\nx\\\ny\n''';\nafter\n";
    expect(dartLinesInsideStrings(source), [
      false, // final s = '''
      true, // x\
      true, // y
      true, // ''';
      false, // after
      false, // after the last newline
    ]);
  });
}
