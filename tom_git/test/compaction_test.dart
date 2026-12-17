/// Branch compaction: a local bare repository rewritten to one commit, or
/// to the commits since a cut-off on a new root (git, where a binary
/// exists, reads the result and finds it sound); nothing to cut changes
/// nothing; a branch that moves in between is read again; and the same
/// against a remote over smart HTTP, pushed with the head read as the lease.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_git/io.dart';
import 'package:tom_git/testing.dart';
import 'package:tom_git/tom_git.dart';

GitPerson _at(int seconds, [String name = 'Writer']) =>
    GitPerson(name: name, email: '${name.toLowerCase()}@x', seconds: seconds);

final _compactor = _at(1800000000, 'Compactor');

String _message(GitObjectId old) =>
    'history compacted\n\nCompacted-From: ${old.hex}\n';

/// Commits [files] on `main` at [seconds].
Future<GitObjectId> _commit(
  GitRepository repo,
  Map<String, String> files,
  int seconds, {
  String message = 'save',
}) async {
  final parent = await repo.refs.read('refs/heads/main');
  final base = parent == null ? null : (await repo.readCommit(parent)).tree;
  final tree = await repo.editTree(
    base,
    writes: {for (final e in files.entries) e.key: utf8.encode(e.value)},
  );
  final commit = await repo.commit(
    tree: tree,
    parents: [?parent],
    message: message,
    author: _at(seconds),
  );
  await repo.refs.write('refs/heads/main', commit);
  return commit;
}

/// The first-parent line ending at [tip], newest first.
Future<List<GitCommit>> _line(GitRepository repo, GitObjectId tip) async {
  final out = <GitCommit>[];
  GitObjectId? id = tip;
  while (id != null) {
    final commit = await repo.readCommit(id);
    out.add(commit);
    id = commit.parents.isEmpty ? null : commit.parents.first;
  }
  return out;
}

bool _gitOnPath() {
  for (final dir in (Platform.environment['PATH'] ?? '').split(':')) {
    if (dir.isNotEmpty && File(p.join(dir, 'git')).existsSync()) return true;
  }
  return false;
}

/// A ref store that moves `main` once, just before the first guarded write
/// lands — another writer's save inside the compaction's window.
class _RacingRefs extends GitMemoryRefStore {
  Future<void> Function()? interfere;

  @override
  Future<void> write(
    String name,
    GitObjectId id, {
    GitObjectId? expected,
  }) async {
    final hook = interfere;
    if (expected != null && hook != null) {
      interfere = null;
      await hook();
    }
    return super.write(name, id, expected: expected);
  }
}

void main() {
  group('a local bare repository', () {
    late Directory scratch;
    late String path;
    late GitRepository repo;
    late List<GitObjectId> commits;

    setUp(() async {
      scratch = Directory.systemTemp.createTempSync('tom_git_compact_');
      path = p.join(scratch.path, 'vault.git');
      repo = gitOpenDirectory(path, create: true);
      commits = [
        await _commit(repo, {'a.txt': '1'}, 1700000000, message: 'one'),
        await _commit(repo, {'a.txt': '2'}, 1700100000, message: 'two'),
        await _commit(repo, {'b.txt': '3'}, 1700200000, message: 'three'),
        await _commit(repo, {'a.txt': '4'}, 1700300000, message: 'four'),
      ];
    });
    tearDown(() => scratch.deleteSync(recursive: true));

    test('GIT-COMPACT-1: the branch becomes one root commit holding the '
        'files as they are', () async {
      final head = commits.last;
      final headTree = (await repo.readCommit(head)).tree;
      final result = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      expect(result.compacted, isTrue);
      expect(result.oldHead, head);
      expect(result.kept, 0);
      expect(result.newHead, result.root);
      final tip = (await repo.refs.read('refs/heads/main'))!;
      expect(tip, result.newHead);
      final root = await repo.readCommit(tip);
      expect(root.parents, isEmpty);
      expect(root.tree, headTree);
      expect(root.author.name, 'Compactor');
      expect(
        root.message,
        'history compacted\n\nCompacted-From: ${head.hex}\n',
      );
      // Reopened from disk, the same.
      final again = gitOpenDirectory(path);
      expect(await again.refs.read('refs/heads/main'), tip);
    });

    test('GIT-COMPACT-2: a cut-off keeps the later commits, re-created with '
        'their trees, messages, authors and committers', () async {
      final result = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
        keepSince: DateTime.fromMillisecondsSinceEpoch(
          1700150000 * 1000,
          isUtc: true,
        ),
      );
      expect(result.kept, 2);
      final line = await _line(repo, result.newHead);
      expect(line.map((c) => c.message), [
        'four\n',
        'three\n',
        'history compacted\n\nCompacted-From: ${commits.last.hex}\n',
      ]);
      final old = await _line(repo, commits.last);
      // The root holds the files as they were at the cut (after "two").
      expect(line[2].tree, old[2].tree);
      for (final i in [0, 1]) {
        expect(line[i].tree, old[i].tree);
        expect(line[i].author.encode(), old[i].author.encode());
        expect(line[i].committer.encode(), old[i].committer.encode());
      }
      expect(line[2].parents, isEmpty);
    });

    test('GIT-COMPACT-3: git reads the compacted repository and finds it '
        'sound', () async {
      final result = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      final fsck = await Process.run('git', [
        '--git-dir',
        path,
        'fsck',
        '--strict',
      ]);
      expect(fsck.exitCode, 0, reason: '${fsck.stdout}${fsck.stderr}');
      final log = await Process.run('git', [
        '--git-dir',
        path,
        'log',
        '--format=%H %P',
        'main',
      ]);
      expect(
        (log.stdout as String).trim(),
        result.newHead.hex,
        reason: 'one commit, no parent',
      );
      final show = await Process.run('git', [
        '--git-dir',
        path,
        'show',
        'main:b.txt',
      ]);
      expect(show.stdout, '3');
    }, skip: _gitOnPath() ? false : 'no git binary on PATH to compare with');

    test('GIT-COMPACT-4: nothing to cut changes nothing', () async {
      final before = await repo.refs.read('refs/heads/main');
      final everything = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
        keepSince: DateTime.utc(2000),
      );
      expect(everything.compacted, isFalse);
      expect(everything.kept, 4);
      expect(everything.root, commits.first);
      expect(await repo.refs.read('refs/heads/main'), before);
      final once = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      final twice = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      expect(twice.compacted, isFalse, reason: 'the head is a root already');
      expect(twice.newHead, once.newHead);
    });

    test('GIT-COMPACT-5: no such branch', () async {
      await expectLater(
        repo.compactBranch(
          'gone',
          rootAuthor: _compactor,
          rootMessage: _message,
        ),
        throwsA(isA<GitCompactionException>()),
      );
    });
  });

  group('a branch that moves in between', () {
    test('GIT-COMPACT-6: a save that lands first is kept: the compaction '
        'reads again', () async {
      final refs = _RacingRefs();
      final repo = GitRepository(objects: GitMemoryObjectStore(), refs: refs);
      await _commit(repo, {'a.txt': '1'}, 1700000000);
      await _commit(repo, {'a.txt': '2'}, 1700100000);
      GitObjectId? landed;
      refs.interfere = () async =>
          landed = await _commit(repo, {'a.txt': 'saved'}, 1700200000);
      final result = await repo.compactBranch(
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      expect(result.oldHead, landed);
      final root = await repo.readCommit(result.newHead);
      expect(root.tree, (await repo.readCommit(landed!)).tree);
    });

    test(
      'GIT-COMPACT-7: a branch that keeps moving gives up as a race',
      () async {
        final refs = _RacingRefs();
        final repo = GitRepository(objects: GitMemoryObjectStore(), refs: refs);
        await _commit(repo, {'a.txt': '1'}, 1700000000);
        await _commit(repo, {'a.txt': '2'}, 1700100000);
        var saves = 0;
        Future<void> save() async {
          await _commit(repo, {'a.txt': 'save ${saves++}'}, 1700200000 + saves);
          refs.interfere = save;
        }

        refs.interfere = save;
        await expectLater(
          repo.compactBranch(
            'main',
            rootAuthor: _compactor,
            rootMessage: _message,
            maxAttempts: 2,
          ),
          throwsA(
            isA<GitCompactionException>().having((e) => e.race, 'race', isTrue),
          ),
        );
      },
    );
  });

  group('a remote', () {
    late GitMemoryServer server;
    late GitHttpRemote remote;

    setUp(() async {
      server = GitMemoryServer();
      await server.seed({'a.txt': utf8.encode('1')}, message: 'one');
      await server.seed({'b.txt': utf8.encode('2')}, message: 'two');
      await server.seed({'a.txt': utf8.encode('3')}, message: 'three');
      remote = GitHttpRemote(server.url, client: server.client);
    });

    test('GIT-COMPACT-8: pushed with a lease, the remote branch is one '
        'commit; only commits are sent', () async {
      final head = (await server.repository.refs.read('refs/heads/main'))!;
      final headTree = (await server.repository.readCommit(head)).tree;
      final clone = GitRepository.memory();
      final result = await clone.compactRemoteBranch(
        remote,
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      expect(result.compacted, isTrue);
      expect(result.oldHead, head);
      final tip = (await server.repository.refs.read('refs/heads/main'))!;
      expect(tip, result.newHead);
      final root = await server.repository.readCommit(tip);
      expect(root.parents, isEmpty);
      expect(root.tree, headTree);
      expect(server.requests['push'], 1);
      // A second clone fetches the compacted branch and reads the files.
      final fresh = GitRepository.memory();
      final fetched = await fresh.fetchBranch(remote, 'main');
      final entry = await fresh.entryAt(
        (await fresh.readCommit(fetched.tip!)).tree,
        'b.txt',
      );
      expect(utf8.decode(await fresh.readBlob(entry!.id)), '2');
    });

    test('GIT-COMPACT-9: a save landing before the push fails the lease; the '
        'compaction reads again and keeps it', () async {
      GitObjectId? landed;
      server.beforePush = () async {
        server.beforePush = null;
        landed = await server.seed({'c.txt': utf8.encode('saved')});
      };
      final clone = GitRepository.memory();
      final result = await clone.compactRemoteBranch(
        remote,
        'main',
        rootAuthor: _compactor,
        rootMessage: _message,
      );
      expect(result.oldHead, landed);
      final tip = (await server.repository.refs.read('refs/heads/main'))!;
      expect(tip, result.newHead);
      expect(
        await server.repository.entryAt(
          (await server.repository.readCommit(tip)).tree,
          'c.txt',
        ),
        isNotNull,
      );
      expect(server.requests['push'], 2);
    });

    test('GIT-COMPACT-10: saves landing at every attempt give up as a race; '
        'the remote keeps its history', () async {
      server.beforePush = () async {
        await server.seed({'c.txt': utf8.encode('${DateTime.now()}')});
      };
      await expectLater(
        GitRepository.memory().compactRemoteBranch(
          remote,
          'main',
          rootAuthor: _compactor,
          rootMessage: _message,
          maxAttempts: 2,
        ),
        throwsA(
          isA<GitCompactionException>().having((e) => e.race, 'race', isTrue),
        ),
      );
      final tip = (await server.repository.refs.read('refs/heads/main'))!;
      expect((await server.repository.readCommit(tip)).parents, isNotEmpty);
    });

    test('GIT-COMPACT-11: a remote without the branch', () async {
      await expectLater(
        GitRepository.memory().compactRemoteBranch(
          remote,
          'gone',
          rootAuthor: _compactor,
          rootMessage: _message,
        ),
        throwsA(isA<GitCompactionException>()),
      );
    });
  });
}
