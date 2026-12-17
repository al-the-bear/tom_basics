/// Branch compaction: rewriting a branch to a single root commit — the files
/// as they are now — or keeping the commits since a cut-off on top of a
/// root that holds the files as they were then, and moving the branch only
/// while it still holds the head that was read.
///
/// - [gitCompactRemoteBranch] pushes the rewritten branch over smart HTTP,
///   the head it read as the old value: a forced update with a lease, which
///   GitHub's REST ref update cannot express. Only the new commits are sent;
///   their trees are the remote's already.
/// - [GitRepositoryCompaction.compactBranch] rewrites a branch of a
///   repository in place (a bare repository on disk, one in memory), the ref
///   moved by compare-and-swap.
///
/// A save that lands between the read and the update makes the update fail;
/// the compaction reads the head again and starts over, up to `maxAttempts`
/// times, then gives up with [GitCompactionException.race].
library;

import 'object_id.dart';
import 'objects.dart';
import 'pack.dart';
import 'ref_store.dart';
import 'remote.dart';
import 'remote_sync.dart';
import 'repository.dart';

/// Reads the commit with an id — from a local repository, a fetched clone,
/// or a remote's API.
typedef GitCommitReader = Future<GitCommit> Function(GitObjectId id);

/// What a compaction did.
class GitCompactionResult {
  const GitCompactionResult({
    required this.oldHead,
    required this.newHead,
    required this.root,
    required this.kept,
    required this.compacted,
  });

  /// The head before.
  final GitObjectId oldHead;

  /// The head after (the old head when nothing was cut).
  final GitObjectId newHead;

  /// The root commit the branch now starts at (the old root when nothing
  /// was cut).
  final GitObjectId root;

  /// The commits re-created above the root.
  final int kept;

  /// Whether the branch was rewritten.
  final bool compacted;

  @override
  String toString() => compacted
      ? 'GitCompactionResult($oldHead → $newHead, $kept kept)'
      : 'GitCompactionResult(nothing to cut at $oldHead)';
}

/// A compaction that could not be completed.
class GitCompactionException implements Exception {
  GitCompactionException(this.message, {this.race = false});

  /// What went wrong.
  final String message;

  /// Whether every attempt lost a race against another writer.
  final bool race;

  @override
  String toString() => 'GitCompactionException: $message';
}

/// The new commits of a compaction, oldest first, and its outcome.
class _Plan {
  _Plan(this.objects, this.result);

  final List<GitObject> objects;
  final GitCompactionResult result;
}

/// Plans the compaction of the line ending at [head]: the root commit
/// ([rootMessage] of the old head, by [rootAuthor]) holding the tree of the
/// newest commit committed before [keepSince] (`null`: the head itself), and
/// every later first-parent commit re-created on it with its tree, author,
/// committer and message.
Future<_Plan> _plan({
  required GitObjectId head,
  required GitCommitReader readCommit,
  required GitPerson rootAuthor,
  required String Function(GitObjectId oldHead) rootMessage,
  required DateTime? keepSince,
}) async {
  final cut = keepSince?.toUtc().millisecondsSinceEpoch;
  final line = <(GitObjectId, GitCommit)>[];
  GitObjectId? baseId;
  GitCommit? base;
  var id = head;
  while (true) {
    final commit = await readCommit(id);
    if (cut == null || commit.committer.seconds * 1000 < cut) {
      baseId = id;
      base = commit;
      break;
    }
    line.add((id, commit));
    if (commit.parents.isEmpty) break;
    id = commit.parents.first;
  }
  if (base == null || base.parents.isEmpty) {
    // The window reaches back to the root, or the head is a root already.
    return _Plan(
      const [],
      GitCompactionResult(
        oldHead: head,
        newHead: head,
        root: baseId ?? line.last.$1,
        kept: line.length,
        compacted: false,
      ),
    );
  }
  final objects = <GitObject>[];
  GitObjectId write(GitCommit commit) {
    final object = commit.toObject();
    objects.add(object);
    return GitObjectId.hash('commit', object.content);
  }

  final message = rootMessage(head);
  final root = write(
    GitCommit(
      tree: base.tree,
      parents: const [],
      author: rootAuthor,
      committer: rootAuthor,
      message: message.endsWith('\n') ? message : '$message\n',
    ),
  );
  var tip = root;
  for (final (_, commit) in line.reversed) {
    tip = write(
      GitCommit(
        tree: commit.tree,
        parents: [tip],
        author: commit.author,
        committer: commit.committer,
        message: commit.message,
      ),
    );
  }
  return _Plan(
    objects,
    GitCompactionResult(
      oldHead: head,
      newHead: tip,
      root: root,
      kept: line.length,
      compacted: true,
    ),
  );
}

/// Compacts [branch] of [remote]: reads its head, plans the rewrite with
/// [readCommit] (which must reach the head's first-parent line — a fetched
/// clone's `readCommit`, or the remote's API), and pushes it with the head
/// read as the expected old value.
///
/// [keepSince] keeps the commits committed at or after it (`null`, the
/// default: none — the branch becomes one commit holding the files as they
/// are now). The root commit carries [rootMessage] (given the old head, so
/// it can name it) and [rootAuthor] as author and committer. Nothing to
/// cut pushes nothing. A push refused because the branch moved is retried
/// from a fresh read, up to [maxAttempts] times. [prepare] runs after each
/// listing, before the commits are read (a clone fetches the head there).
Future<GitCompactionResult> gitCompactRemoteBranch({
  required GitHttpRemote remote,
  required String branch,
  required GitCommitReader readCommit,
  required GitPerson rootAuthor,
  required String Function(GitObjectId oldHead) rootMessage,
  DateTime? keepSince,
  int maxAttempts = 3,
  Future<void> Function(GitRemoteRefs listing)? prepare,
}) async {
  final ref = 'refs/heads/$branch';
  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    final listing = await remote.listPushRefs();
    final head = listing.refs[ref];
    if (head == null) {
      throw GitCompactionException('the remote has no branch $branch');
    }
    if (prepare != null) await prepare(listing);
    final plan = await _plan(
      head: head,
      readCommit: readCommit,
      rootAuthor: rootAuthor,
      rootMessage: rootMessage,
      keepSince: keepSince,
    );
    if (!plan.result.compacted) return plan.result;
    final pushed = await remote.push([
      GitRefUpdate(ref, oldId: head, newId: plan.result.newHead),
    ], gitWritePack(plan.objects));
    if (pushed.ok) return plan.result;
    final current = (await remote.listPushRefs()).refs[ref];
    if (pushed.unpackError != null || current == head) {
      throw GitCompactionException('the remote refused it: $pushed');
    }
  }
  throw GitCompactionException(
    'the branch $branch moved during each of $maxAttempts attempts',
    race: true,
  );
}

/// Compaction of a repository's own branches.
extension GitRepositoryCompaction on GitRepository {
  /// Compacts [branch] of this repository in place, as
  /// [gitCompactRemoteBranch] does a remote's: the new commits written to
  /// the object store, the ref moved only while it still holds the head
  /// read ([GitRefStore.write] with `expected`). The old commits stay in
  /// the object store, unreferenced by the branch.
  Future<GitCompactionResult> compactBranch(
    String branch, {
    required GitPerson rootAuthor,
    required String Function(GitObjectId oldHead) rootMessage,
    DateTime? keepSince,
    int maxAttempts = 3,
  }) async {
    final ref = 'refs/heads/$branch';
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final head = await refs.read(ref);
      if (head == null) {
        throw GitCompactionException('the repository has no branch $branch');
      }
      final plan = await _plan(
        head: head,
        readCommit: readCommit,
        rootAuthor: rootAuthor,
        rootMessage: rootMessage,
        keepSince: keepSince,
      );
      if (!plan.result.compacted) return plan.result;
      for (final object in plan.objects) {
        await objects.write(object);
      }
      try {
        await refs.write(ref, plan.result.newHead, expected: head);
        return plan.result;
      } on GitRefConflict {
        continue;
      }
    }
    throw GitCompactionException(
      'the branch $branch moved during each of $maxAttempts attempts',
      race: true,
    );
  }

  /// Compacts [branch] of [remote] with this repository as the clone the
  /// commits are read from: each attempt fetches the branch first, then
  /// [gitCompactRemoteBranch] pushes the rewrite with a lease.
  Future<GitCompactionResult> compactRemoteBranch(
    GitHttpRemote remote,
    String branch, {
    required GitPerson rootAuthor,
    required String Function(GitObjectId oldHead) rootMessage,
    DateTime? keepSince,
    int maxAttempts = 3,
  }) => gitCompactRemoteBranch(
    remote: remote,
    branch: branch,
    readCommit: readCommit,
    rootAuthor: rootAuthor,
    rootMessage: rootMessage,
    keepSince: keepSince,
    maxAttempts: maxAttempts,
    prepare: (listing) =>
        fetchBranch(remote, branch, refs: listing).then((_) {}),
  );
}
