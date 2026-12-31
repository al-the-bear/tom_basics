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

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show findWorkspaceRootOrNull;

import '../../locks/applications.dart';
import '../../locks/lock_currency.dart';
import '../../locks/path_entries.dart';
import '../../locks/pub_dev.dart';
import '../../locks/pub_lock.dart';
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
///
/// Three settings widen it for a repository whose libraries, samples and
/// fixtures are run against their locks too (tom_specs checksplit10, the
/// questions of tom_specs_clitool's frozen-lock guard):
///
/// * `everyLock` — every lock in the project's folder and below (nested
///   samples and fixtures, the walk of `buildkit :locks --check --all`),
///   tracked or not, of an application or a library;
/// * `undeclaredPaths` — a direct `tom_*` dependency the lock resolves from
///   a path its pubspec does not declare (a package with a
///   `pubspec_overrides.yaml` declares there);
/// * `floors` — `{packages, surfaces}`: a sample or example (a package below
///   a `surfaces` path, relative to the workspace folder, or in a folder
///   named `example` / `examples`) declares each of `packages` with a floor
///   that is the newest version on pub.dev.
class LocksCurrentRule extends CheckRule {
  const LocksCurrentRule({this.indexFile});

  /// A recorded index (`{"packages": [...]}`) read instead of pub.dev
  /// (tests); a missing file is an offline run.
  final String? indexFile;

  @override
  String get id => 'locks.current';

  @override
  int get version => 2;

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
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'everyLock',
      defaultValue: false,
      description:
          'Judge every lock in the project\'s folder and below (libraries, '
          'nested samples and fixtures), tracked or not, not only an '
          'application\'s tracked lock.',
    ),
    RuleParameter(
      'undeclaredPaths',
      defaultValue: false,
      description:
          'Report a direct tom_* dependency a judged lock resolves from a '
          'path its pubspec does not declare.',
    ),
    RuleParameter(
      'floors',
      defaultValue: null,
      description:
          '{packages: [...], surfaces: [...]}: a sample or example (below a '
          'surfaces path, relative to the workspace folder, or in a folder '
          'named example or examples) declares each of packages with the '
          'newest version on pub.dev as its floor.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final projectDir = context.snapshot.absolute(context.scope.path);
    final everyLock = context.parameters['everyLock'] == true;
    final undeclaredPaths = context.parameters['undeclaredPaths'] == true;
    final floors = context.parameters['floors'];

    final List<String> judged;
    if (everyLock) {
      judged = walkLocks(projectDir).packages;
    } else {
      final tracked = trackedFiles(projectDir);
      final app = _applicationOf(context, tracked);
      judged = app == null || !tracked.contains('pubspec.lock')
          ? const []
          : [projectDir];
    }

    if (judged.isEmpty && floors is! Map) return const [];
    final out = <RuleFinding>[];
    try {
      final PubDevIndex index = indexFile != null
          ? MapPubDevIndex.fromFile(indexFile!)
          : HttpPubDevIndex();
      for (final dir in judged) {
        final rel = _rootRelative(context, dir);
        final lockText = _read(p.join(dir, 'pubspec.lock'));
        if (lockText == null) continue;
        final pubspecText = _read(p.join(dir, 'pubspec.yaml'));
        if (undeclaredPaths) {
          out.addAll(_undeclaredPaths(dir, rel, lockText, pubspecText));
        }
        for (final r in await assessLock(
          lockText: lockText,
          pubspecText: pubspecText,
          index: index,
        )) {
          if (r.verdict != LockVerdict.stale) continue;
          out.add(
            RuleFinding(
              'locks.current.stale',
              '${r.name} ${r.locked} is behind ${r.newest} on pub.dev'
                  '${r.constraint == null ? '' : ' (its constraint ${r.constraint} allows it)'}',
              file: '$rel/pubspec.lock',
              evidence: r.name,
              repeat: 'buildkit :locks --upgrade --path $rel',
            ),
          );
        }
      }
      if (floors is Map) {
        out.addAll(await _floorFindings(context, projectDir, floors, index));
      }
    } on PubDevUnavailable catch (e) {
      throw RuleCannotRun('$e; the lock is not judged');
    }
    return out;
  }

  /// The direct `tom_*` dependencies of the lock in [dir] resolved from a
  /// path its pubspec does not declare.
  List<RuleFinding> _undeclaredPaths(
    String dir,
    String rel,
    String lockText,
    String? pubspecText,
  ) {
    // An overrides file is a declaration too.
    if (File(p.join(dir, 'pubspec_overrides.yaml')).existsSync()) {
      return const [];
    }
    final declared = declaredPathDependencies(pubspecText ?? '');
    return [
      for (final e in parseLock(lockText).values)
        if (isOwnedPackage(e.name) &&
            e.source == 'path' &&
            (e.dependency ?? '').startsWith('direct') &&
            !declared.contains(e.name))
          RuleFinding(
            'locks.current.undeclared-path',
            '${e.name} is resolved from a path (${e.version}), but the '
                'pubspec declares no path dependency on it',
            file: '$rel/pubspec.lock',
            evidence: e.name,
            repeat:
                'pub get (in $rel): pub drops a path resolution the '
                'pubspec no longer declares',
          ),
    ];
  }

  /// The samples and examples below [projectDir] that declare a package of
  /// [floors]' `packages` with a floor below its newest version on pub.dev,
  /// or with none.
  Future<List<RuleFinding>> _floorFindings(
    RuleContext context,
    String projectDir,
    Map<Object?, Object?> floors,
    PubDevIndex index,
  ) async {
    List<String> strings(Object? v) => [
      if (v is List)
        for (final x in v) '$x',
    ];
    final packages = strings(floors['packages']).toSet();
    final surfaces = [
      for (final s in strings(floors['surfaces']))
        s.replaceAll(RegExp(r'/+$'), ''),
    ];
    final workspace =
        findWorkspaceRootOrNull(projectDir) ?? context.snapshot.tomRoot;
    final out = <RuleFinding>[];
    for (final dir in walkPackages(projectDir)) {
      final inWorkspace = p.split(p.relative(dir, from: workspace)).join('/');
      final isSurface =
          surfaces.any(
            (s) => inWorkspace == s || inWorkspace.startsWith('$s/'),
          ) ||
          inWorkspace.split('/').any((x) => x == 'example' || x == 'examples');
      if (!isSurface) continue;
      final rel = _rootRelative(context, dir);
      final declared = directConstraints(
        _read(p.join(dir, 'pubspec.yaml')) ?? '',
      );
      for (final name
          in declared.keys.where(packages.contains).toList()..sort()) {
        final constraint = declared[name]!;
        final floor = constraintFloor(constraint);
        final newest = _newestRelease(await index.package(name));
        if (floor != null &&
            (newest == null || comparePubVersions(floor, newest) >= 0)) {
          continue;
        }
        out.add(
          RuleFinding(
            'locks.current.floor',
            floor == null
                ? 'declares $name "$constraint", which has no floor'
                : 'declares $name "$constraint" while $newest is on '
                      'pub.dev: a sample names the release it runs against',
            file: '$rel/pubspec.yaml',
            evidence: name,
          ),
        );
      }
    }
    return out;
  }
}

/// The newest stable release of [package] that is not retracted.
String? _newestRelease(PubPackage? package) {
  String? newest;
  for (final v in package?.versions ?? const <PubVersion>[]) {
    if (v.retracted || isPreRelease(v.version)) continue;
    if (newest == null || comparePubVersions(v.version, newest) > 0) {
      newest = v.version;
    }
  }
  return newest;
}

/// [dir] (absolute) relative to the Tom root, with `/`.
String _rootRelative(RuleContext context, String dir) =>
    p.split(p.relative(dir, from: context.snapshot.tomRoot)).join('/');

String? _read(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return null;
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
          repeat:
              'buildkit :locks --upgrade --path ${context.scope.path} '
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
