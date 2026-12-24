/// The lock policy (workspace tooling, overlap "Lock policy",
/// DP-part-rules-4): `locks.tracked` — an application tracks its
/// `pubspec.lock`, a library keeps it ignored — and `locks.current` — an
/// application's tracked lock is not behind the newest pub.dev version of a
/// `tom_*` package that its constraint allows.
library;

import 'dart:io';

import '../../locks/applications.dart';
import '../../locks/lock_currency.dart';
import '../../locks/pub_dev.dart';
import '../rule.dart';
import 'rule_process.dart';

/// The project's application package (a package whose own tracked files
/// make it one), or null: a library, an excluded path, a fork, a folder
/// outside git.
ApplicationPackage? _applicationOf(RuleContext context, Set<String> tracked) {
  final rel = context.scope.path;
  if (isXternalFork(rel) || isLockExcludedPath(rel)) return null;
  final dir = context.snapshot.absolute(rel);
  for (final a in applicationsOf(dir, rootRelative: rel, tracked: tracked)) {
    if (a.path.isEmpty) return a;
  }
  return null;
}

/// `locks.tracked`: an application's `pubspec.lock` is tracked.
class LocksTrackedRule extends CheckRule {
  const LocksTrackedRule();

  @override
  String get id => 'locks.tracked';

  @override
  int get version => 1;

  @override
  String get title => 'An application tracks its pubspec.lock';

  @override
  String get rationale =>
      'al_the_bear todo oqa2 (b): an application\'s lock records the '
      'dependency set it was built and tested against, so it is tracked '
      '(an anchored `!/pubspec.lock` in its .gitignore); a library\'s lock '
      'means nothing to its consumers and stays ignored';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// What git tracks and ignores is the index's, not a file's content: the
  /// rule is never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'bin/*.dart', 'lib/main.dart', '.gitignore'],
    tools: ['git'],
    deterministic: false,
  );

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final dir = context.snapshot.absolute(context.scope.path);
    final tracked = trackedFiles(dir);
    final app = _applicationOf(context, tracked);
    if (app == null) return const [];
    final lock = '${context.scope.path}/pubspec.lock';
    if (isIgnored(dir, 'pubspec.lock')) {
      return [
        RuleFinding(
          'locks.tracked.ignored',
          'application ${app.name}, but its pubspec.lock is ignored',
          file: lock,
          evidence: app.name,
          repeat: 'buildkit :locks --apply',
        ),
      ];
    }
    if (!tracked.contains('pubspec.lock')) {
      return [
        RuleFinding(
          'locks.tracked.untracked',
          File(context.snapshot.absolute(lock)).existsSync()
              ? 'application ${app.name}, its pubspec.lock is not tracked'
              : 'application ${app.name} has no pubspec.lock',
          file: lock,
          evidence: app.name,
          repeat: File(context.snapshot.absolute(lock)).existsSync()
              ? 'git add ${context.scope.path}/pubspec.lock'
              : '${app.tool} pub get (in ${context.scope.path})',
        ),
      ];
    }
    return const [];
  }
}

/// `locks.current`: no hosted `tom_*` resolution of an application's
/// tracked lock is behind the newest version on pub.dev its constraint
/// allows (DP-part-rules-4); a resolution every newer version of which
/// needs something the lock does not resolve is held, not stale. pub.dev is
/// read once per run and kept for the day; offline the rule cannot run.
class LocksCurrentRule extends CheckRule {
  const LocksCurrentRule({this.indexFile});

  /// A recorded index (`{"packages": [...]}`) read instead of pub.dev
  /// (tests); a missing file is an offline run.
  final String? indexFile;

  @override
  String get id => 'locks.current';

  @override
  int get version => 1;

  @override
  String get title =>
      'An application\'s lock is not behind a published tom_* version';

  @override
  String get rationale =>
      'workspace_tooling DP-part-rules-4 (a): stale is behind the newest '
      'version on pub.dev that the constraint allows, the same on every '
      'host; `pub get` keeps a lock, so a release reaches an application '
      'only through an upgrade';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// It reads the network: never cached (pub.dev's answers are kept for
  /// the day by the index itself).
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'pubspec.lock'],
    tools: ['git'],
    deterministic: false,
  );

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final dir = context.snapshot.absolute(context.scope.path);
    final tracked = trackedFiles(dir);
    final app = _applicationOf(context, tracked);
    if (app == null || !tracked.contains('pubspec.lock')) return const [];
    final lock = '${context.scope.path}/pubspec.lock';
    final lockText = context.snapshot.text(lock);
    if (lockText == null) return const [];
    final List<LockResolution> found;
    try {
      final PubDevIndex index = indexFile != null
          ? MapPubDevIndex.fromFile(indexFile!)
          : HttpPubDevIndex();
      found = await assessLock(
        lockText: lockText,
        pubspecText: context.snapshot.text(
          '${context.scope.path}/pubspec.yaml',
        ),
        index: index,
      );
    } on PubDevUnavailable catch (e) {
      throw RuleCannotRun('$e; the lock is not judged');
    }
    return [
      for (final r in found)
        if (r.verdict == LockVerdict.stale)
          RuleFinding(
            'locks.current.stale',
            '${r.name} ${r.locked} is behind ${r.newest} on pub.dev'
                '${r.constraint == null ? '' : ' (its constraint ${r.constraint} allows it)'}',
            file: lock,
            evidence: r.name,
            repeat: 'buildkit :locks --upgrade --path ${context.scope.path}',
          ),
    ];
  }
}
