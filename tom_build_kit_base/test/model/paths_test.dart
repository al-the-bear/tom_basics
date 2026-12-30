/// How the model writes and compares paths (ModelPaths): root-relative with
/// `/` on every platform, Windows paths included, compared case-folded where
/// the file system ignores case.
///
/// Test IDs: AIBBAS-PTH-1..4.
library;

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

void main() {
  test('AIBBAS-PTH-1: absolute and root-relative paths become root-relative '
      'with /; outside the root is null', () {
    final paths = ModelPaths('/r/root', caseSensitive: true, context: p.posix);
    expect(paths.relative('/r/root'), '');
    expect(paths.relative('/r/root/a/b/../c'), 'a/c');
    expect(paths.relative('a/b'), 'a/b');
    expect(paths.relative('/r/other'), isNull);
    expect(paths.join('a/c'), '/r/root/a/c');
    expect(paths.join(''), '/r/root');
  });

  test('AIBBAS-PTH-2: Windows paths are kept with / ', () {
    final paths = ModelPaths(
      r'C:\Code\al_the_bear',
      caseSensitive: false,
      context: p.windows,
    );
    expect(
      paths.relative(r'C:\Code\al_the_bear\inhouse\ws\_ai'),
      'inhouse/ws/_ai',
    );
    expect(paths.relative('inhouse/ws'), 'inhouse/ws');
    expect(paths.join('inhouse/ws'), r'C:\Code\al_the_bear\inhouse\ws');
    expect(paths.relative(r'c:\code\AL_THE_BEAR\x'), 'x');
  });

  test('AIBBAS-PTH-3: keys compare as the platform compares', () {
    final insensitive = ModelPaths('/r', caseSensitive: false);
    final sensitive = ModelPaths('/r', caseSensitive: true);
    expect(insensitive.key('Tom_AI'), insensitive.key('tom_ai'));
    expect(sensitive.key('Tom_AI'), isNot(sensitive.key('tom_ai')));
  });

  test('AIBBAS-PTH-4: isAtOrBelow by whole segments; the root holds all', () {
    final paths = ModelPaths('/r', caseSensitive: true, context: p.posix);
    expect(paths.isAtOrBelow('a', 'a'), isTrue);
    expect(paths.isAtOrBelow('a', 'a/b'), isTrue);
    expect(paths.isAtOrBelow('a', 'ab'), isFalse);
    expect(paths.isAtOrBelow('', 'x/y'), isTrue);
  });
}
