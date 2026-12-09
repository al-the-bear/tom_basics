// Git's tree ids, checked against the git command line: the trees of the
// files below were written by `git write-tree`.
import 'package:test/test.dart';
import 'package:tom_github_api/tom_github_api.dart';

void main() {
  const files = <String, GitTreeLeaf>{
    'a.txt': (mode: '100644', sha: '43dd47ea691c90a5fa7827892c70241913351963'),
    // Sorted before `dir/`: git orders a folder as if its name ended in `/`.
    'dir-x': (mode: '100755', sha: 'e25f1814e51579d5f55c0f1fe0135ddb28a47f4a'),
    'dir/b.txt': (
      mode: '100644',
      sha: '64c5e5885a4b06010b3a0c20edb7900dd0311025',
    ),
    'dir/sub/c': (
      mode: '100644',
      sha: 'c1b0730e0133447badcfd47fd144e254807b06e1',
    ),
  };

  test('GITTREE-1: every tree id is the one git writes', () {
    expect(gitTreeShas(files), {
      '': 'b3ee072dcedb77d846056a5bfa3af32e45fc8811',
      'dir': 'b5492cf2c20d51589820755f82123caf802fbd90',
      'dir/sub': 'eb419bb6d84a1cb33305c7398c075ebc821e7c41',
    });
  });

  test('GITTREE-2: the empty tree is git\'s', () {
    expect(gitTreeShas({}), {'': '4b825dc642cb6eb9a060e54bf8d69288fbee4904'});
  });

  test('GITTREE-3: withBlob replaces a file and adds one, and the tree is '
      'the one git writes for the result', () {
    final tree = GitHubTree(
      sha: 'b3ee072dcedb77d846056a5bfa3af32e45fc8811',
      truncated: false,
      entries: [
        for (final f in files.entries)
          GitHubTreeEntry(
            path: f.key,
            mode: GitHubTreeEntryMode.parse(f.value.mode),
            sha: f.value.sha,
            size: 3,
          ),
        // A listing's folder entries; their shas are recomputed.
        const GitHubTreeEntry(
          path: 'dir',
          mode: GitHubTreeEntryMode.subdirectory,
          type: 'tree',
          sha: 'stale',
        ),
      ],
    );

    final next = tree
        .withBlob('dir/b.txt', '1d19714ffbc272ba0da6eb419d66123c20527174', 5)
        .withBlob('new/f', 'ef073cc45ccc66c921adc7ccc6221e38aa54ae17', 1);

    expect(next.sha, '23485dd88aa6c975c4b94aa4d116a054a5f30aa7');
    final byPath = {for (final e in next.entries) e.path: e};
    expect(byPath['dir-x']!.mode, GitHubTreeEntryMode.executable);
    expect(byPath['dir/b.txt']!.size, 5);
    expect(byPath['new']!.type, 'tree');
    expect(byPath['dir/sub']!.sha, 'eb419bb6d84a1cb33305c7398c075ebc821e7c41');
  });

  test('GITTREE-4: a truncated listing is refused', () {
    const tree = GitHubTree(sha: 's', truncated: true, entries: []);
    expect(() => tree.withBlob('a', 'b', 1), throwsStateError);
  });
}
