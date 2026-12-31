/// The lock policy (workspace tooling, overlap "Lock policy",
/// DP-part-rules-4): `locks.tracked` — an application tracks its
/// `pubspec.lock`, a library keeps it ignored — and `locks.current` — an
/// application's tracked lock is not behind the newest pub.dev version of a
/// `tom_*` package that its constraint allows — and `locks.sdk` — an
/// application's `pubspec.yaml` SDK minimum is not below what its tracked lock
/// needs — and `locks.path` — a package an application's tracked lock takes
/// by path is recorded at the version its pubspec declares.
library;

import 'dart:io';

import '../../locks/applications.dart';
import '../../locks/lock_currency.dart';
import '../../locks/path_entries.dart';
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

/// `locks.path`: every package an application's tracked lock takes by path
/// (a path dependency, a `pubspec_overrides.yaml`) is recorded at the
/// version that package's `pubspec.yaml` declares. A release of the path
/// package leaves the lock at the old version, and `pub get
/// --enforce-lockfile` then refuses it on every host (build_tom pathlocks1).
/// A frozen fixture is exempt by its place (test and example folders are no
/// applications) or by a `checks:` exception.
class LocksPathRule extends CheckRule {
  const LocksPathRule();

  @override
  String get id => 'locks.path';

  @override
  int get version => 1;

  @override
  String get title =>
      'An application\'s lock records its path packages at their version';

  @override
  String get rationale =>
      'build_tom pathlocks1: the fleet binaries build of 2026-12-29 failed '
      '`pub get --enforce-lockfile` where a tracked lock still named the '
      'version a path package had before its release';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// It reads the path packages' pubspecs, outside the project: never
  /// cached.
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
    return [
      for (final e in stalePathEntries(dir, lockText))
        RuleFinding(
          'locks.path.stale',
          '${e.name} is recorded at ${e.locked}, but its path package '
              'declares ${e.current}: `pub get --enforce-lockfile` refuses '
              'the lock',
          file: lock,
          evidence: e.name,
          repeat: 'buildkit :locks --upgrade --path ${context.scope.path} '
              '(or `pub get` there), then commit the lock',
        ),
    ];
  }
}

/// `locks.sdk`: an application's SDK constraint (`environment:` `sdk:` and
/// `flutter:` in `pubspec.yaml`) allows no SDK its tracked lock cannot be
/// used with: its minimum is not below the lock's (`sdks:` `dart:` and
/// `flutter:`). Below it, `pub get --enforce-lockfile` fails on the SDKs the
/// package claims to support, and so do the prerequisites its guide names.
class LocksSdkRule extends CheckRule {
  const LocksSdkRule();

  @override
  String get id => 'locks.sdk';

  @override
  int get version => 1;

  @override
  String get title =>
      'An application\'s SDK minimum is not below what its lock needs';

  @override
  String get rationale =>
      'tom_specs rcytrial11 (trial 07_rcy1, T22): a package declared '
      '`sdk: ^3.11.4` while its committed lock needed 3.13.0, so '
      '`pub get --enforce-lockfile` failed on the SDKs it named; the '
      'pubspec is raised to the lock\'s minimum, never the lock re-resolved '
      'on an older SDK';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'pubspec.lock', 'bin/*.dart', 'lib/main.dart'],
    tools: ['git'],
    deterministic: false,
  );

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final dir = context.snapshot.absolute(context.scope.path);
    final tracked = trackedFiles(dir);
    final app = _applicationOf(context, tracked);
    if (app == null || !tracked.contains('pubspec.lock')) return const [];
    final pubspec = '${context.scope.path}/pubspec.yaml';
    final lock = '${context.scope.path}/pubspec.lock';
    return [
      for (final f in sdkLockFindings(
        pubspecText: context.snapshot.text(pubspec) ?? '',
        lockText: context.snapshot.text(lock) ?? '',
      ))
        RuleFinding(
          'locks.sdk.below',
          '${f.sdk} minimum ${f.declared} in pubspec.yaml is below the lock\'s '
              '${f.needed}: raise the constraint to the lock\'s range',
          file: pubspec,
          evidence: f.sdk,
        ),
    ];
  }
}

/// One SDK whose minimum a pubspec declares below its lock's.
class SdkLockFinding {
  /// `dart` or `flutter`.
  final String sdk;

  /// The pubspec's minimum and the lock's.
  final String declared, needed;

  /// Every part.
  const SdkLockFinding(this.sdk, this.declared, this.needed);
}

/// The SDKs whose minimum [pubspecText] (`environment:` `sdk:` for Dart,
/// `flutter:`) declares below the minimum [lockText] needs (`sdks:`). A
/// constraint without a minimum (`any`), or a lock that names no SDK, is no
/// finding.
List<SdkLockFinding> sdkLockFindings({
  required String pubspecText,
  required String lockText,
}) {
  final out = <SdkLockFinding>[];
  for (final (sdk, key) in [('dart', 'sdk'), ('flutter', 'flutter')]) {
    final declared = _minimum(_sectionValue(pubspecText, 'environment', key));
    final needed = _minimum(_sectionValue(lockText, 'sdks', sdk));
    if (declared == null || needed == null) continue;
    if (_compareVersions(declared, needed) < 0) {
      out.add(SdkLockFinding(sdk, declared, needed));
    }
  }
  return out;
}

/// The value of [key] under the top-level [section] of a YAML [text], its
/// quotes removed; null when absent.
String? _sectionValue(String text, String section, String key) {
  final lines = text.split('\n');
  final start = lines.indexWhere((l) => l.trimRight() == '$section:');
  if (start < 0) return null;
  for (final line in lines.skip(start + 1)) {
    if (line.isNotEmpty && !line.startsWith(' ') && !line.startsWith('#')) {
      break;
    }
    final m = RegExp(
      '^\\s+${RegExp.escape(key)}:\\s*(.+?)\\s*\$',
    ).firstMatch(line);
    if (m != null) return m.group(1)!.replaceAll(RegExp('^["\']|["\']\$'), '');
  }
  return null;
}

/// The minimum a version constraint allows: `^x.y.z`, `>=x.y.z …`, or a bare
/// version; null for `any` or a constraint without a lower bound.
String? _minimum(String? constraint) {
  if (constraint == null) return null;
  final m = RegExp(
    r'^(?:\^|>=\s*)?(\d+\.\d+\.\d+)',
  ).firstMatch(constraint.trim());
  return m?.group(1);
}

/// Semantic comparison of two `x.y.z` versions (the release part only).
int _compareVersions(String a, String b) {
  final x = a.split('.').map(int.parse).toList();
  final y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}
