// ensureGitignoreContent (lib/src/gitignore.dart): the missing globs appended
// under a managed header, nothing removed, idempotent.
import 'package:test/test.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

void main() {
  group('ensureGitignoreContent', () {
    test('appends missing globs under a managed header', () {
      final out = ensureGitignoreContent('build/\n', ['*.tgz', 'dist/']);
      expect(out, 'build/\n\n$defaultGitignoreHeader\n*.tgz\ndist/\n');
    });

    test('is idempotent when all globs already present', () {
      const existing = 'build/\n*.tgz\ndist/\n';
      expect(ensureGitignoreContent(existing, ['*.tgz', 'dist/']), existing);
      final once = ensureGitignoreContent('build/\n', ['dist/']);
      expect(ensureGitignoreContent(once, ['dist/']), once);
    });

    test('handles an empty starting file', () {
      expect(
        ensureGitignoreContent('', ['dist/']),
        '$defaultGitignoreHeader\ndist/\n',
      );
    });

    test('writes the header once, and the caller names its own', () {
      final first = ensureGitignoreContent('a\n', ['b'], header: '# mine');
      final second = ensureGitignoreContent(first, ['c'], header: '# mine');
      expect(second, 'a\n\n# mine\nb\nc\n');
    });

    test('adds a newline to a file that does not end with one', () {
      expect(
        ensureGitignoreContent('build/', ['dist/']),
        startsWith('build/\n'),
      );
    });
  });
}
