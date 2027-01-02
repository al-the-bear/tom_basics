/// When a lock counts as stale (DP-part-rules-4): a hosted `tom_*`
/// resolution behind the newest version on pub.dev that its constraint
/// allows. pub.dev settles it the same way on every host, whatever this
/// machine's pub cache holds.
///
/// A newer version can require something the lock cannot take (a
/// `tom_analyzer_shared` that needs `analyzer ^14.1` in a lock resolving
/// analyzer 10): `pub upgrade` cannot move such a lock, so it is *held* by
/// that dependency, reported apart with the constraint that holds it, and
/// not stale. A third-party dependency holds only when something keeps it:
/// the package's own constraint on it, or a locked package outside what
/// `pub upgrade --unlock-transitive <package>` frees (the package and its
/// locked dependencies, transitively) whose constraint excludes every
/// version that would do; otherwise the same upgrade moves it, and the
/// resolution is stale. A `tom_*` dependency that a newer published version could
/// satisfy holds nothing back (the same upgrade moves it), unless every
/// such version is held in turn: the reason then names the chain down to
/// the constraint at its bottom. Another locked `tom_*` package whose
/// constraint excludes the newer version holds it too, unless a published
/// version of that package admits it (pub would move both). Anything the
/// check cannot read leaves the
/// resolution stale: it errs towards naming a lock, never towards hiding
/// one.
library;

import 'pub_dev.dart';
import 'pub_lock.dart';

/// The packages the lock policy looks at: the ones this workspace
/// publishes.
bool isOwnedPackage(String name) => name.startsWith('tom_');

/// What [assessLock] found for one resolution.
enum LockVerdict {
  /// A newer allowed version exists that the lock could take.
  stale,

  /// Every newer allowed version needs something the lock does not resolve,
  /// or the package's own constraint allows no newer release (only raising
  /// it moves the lock).
  held,
}

/// A hosted `tom_*` resolution behind pub.dev.
class LockResolution {
  const LockResolution({
    required this.name,
    required this.locked,
    required this.newest,
    required this.verdict,
    this.constraint,
    this.blocker,
  });

  final String name;
  final String locked;

  /// The newest version the lock could take (stale), or the newest allowed
  /// one (held).
  final String newest;
  final LockVerdict verdict;

  /// The package's own constraint on it, when it is a direct dependency.
  final String? constraint;

  /// Why it is held: `dep constraint (this lock: x)`, maybe `, held by ...`.
  final String? blocker;

  @override
  String toString() => verdict == LockVerdict.stale
      ? '$name $locked -> $newest'
      : '$name $locked -> $newest needs $blocker';
}

/// The hosted `tom_*` resolutions of a lock behind pub.dev, in lock order.
///
/// [pubspecText] gives the package's own constraints on its direct
/// dependencies: a newer version they exclude is never stale, and when they
/// allow none the resolution is held by that constraint; without it every
/// published version counts. Pre-releases count only for a
/// resolution that is a pre-release itself; retracted versions never.
/// Throws [PubDevUnavailable] when pub.dev cannot be read.
Future<List<LockResolution>> assessLock({
  required String lockText,
  String? pubspecText,
  required PubDevIndex index,
  bool Function(String name) owned = isOwnedPackage,
}) async {
  final entries = parseLock(lockText);
  final resolved = {
    for (final e in entries.values)
      if (e.isHosted) e.name: e.version,
  };
  final direct = pubspecText == null
      ? const <String, String>{}
      : directConstraints(pubspecText);
  final assess = _Assessment(index, resolved, direct, owned);
  final out = <LockResolution>[];
  for (final e in entries.values) {
    if (!e.isHosted || !owned(e.name)) continue;
    final pkg = await publishedListing(index, e.name, e.version);
    if (pkg == null) continue;
    final constraint = direct[e.name];
    final published = [
      for (final v in pkg.versions)
        if (!v.retracted &&
            comparePubVersions(v.version, e.version) > 0 &&
            (!isPreRelease(v.version) || isPreRelease(e.version)))
          v.version,
    ];
    final newer = [
      for (final v in published)
        if (constraint == null || allows(constraint, v)) v,
    ];
    if (newer.isEmpty) {
      // A newer release the package's own constraint excludes: only raising
      // the constraint moves the lock, a decision (held, never stale).
      if (published.isNotEmpty && constraint != null) {
        out.add(
          LockResolution(
            name: e.name,
            locked: e.version,
            newest: published.last,
            verdict: LockVerdict.held,
            constraint: constraint,
            blocker: 'its constraint raised${assess.ownHold(e.name)}',
          ),
        );
      }
      continue;
    }
    String? newestAdmissible;
    for (final v in newer.reversed) {
      if (await assess.blocker(e.name, v, const {}) == null) {
        newestAdmissible = v;
        break;
      }
    }
    out.add(
      newestAdmissible != null
          ? LockResolution(
              name: e.name,
              locked: e.version,
              newest: newestAdmissible,
              verdict: LockVerdict.stale,
              constraint: constraint,
            )
          : LockResolution(
              name: e.name,
              locked: e.version,
              newest: newer.last,
              verdict: LockVerdict.held,
              constraint: constraint,
              blocker: await assess.blocker(e.name, newer.last, const {}),
            ),
    );
  }
  return out;
}

class _Assessment {
  _Assessment(this.index, this.resolved, this.direct, this.owned);

  final PubDevIndex index;
  final Map<String, String> resolved;

  /// The package's own constraints on its direct dependencies.
  final Map<String, String> direct;
  final bool Function(String) owned;

  /// Whether [version] of [name] counts for the walk: published, not
  /// retracted, allowed by the package's own constraint on it.
  bool _eligible(String name, PubVersion v) =>
      !v.retracted &&
      (direct[name] == null || allows(direct[name]!, v.version));

  /// Why [name] [version] cannot come into the lock, or null when it can:
  ///
  /// - one of its own dependencies excludes what the lock resolves
  ///   (`dep constraint (this lock: x)`); a `tom_*` one holds only when
  ///   every version of it that would do is held in turn (`, held by ...`),
  ///   a third-party one only when the package's own constraint or a locked
  ///   package the upgrade does not free keeps every such version out
  ///   ([_thirdPartyHold]);
  /// - another locked `tom_*` package excludes it and no published version
  ///   of that package that admits it can come in (`dep x needs name
  ///   constraint`).
  ///
  /// A version already on the walk ([visiting], a dependency cycle) counts
  /// as movable: the cycle moves together; a package on the walk is moving,
  /// so its locked constraints hold nothing back.
  Future<String?> blocker(
    String name,
    String version,
    Set<String> visiting,
  ) async {
    final published = (await index.package(name))?.version(version);
    if (published == null) return null;
    final here = {...visiting, '$name@$version'};
    for (final dep in published.dependencies.entries) {
      final locked = resolved[dep.key];
      if (locked == null || allows(dep.value, locked)) continue;
      final constraint = _unquoted(dep.value);
      final reason = '${dep.key} $constraint (this lock: $locked)';
      if (!owned(dep.key)) {
        final hold = await _thirdPartyHold(dep.key, dep.value, locked, here);
        if (hold != null) return reason + hold;
        continue;
      }
      final candidates = [
        for (final v
            in (await index.package(dep.key))?.versions ?? const <PubVersion>[])
          if (_eligible(dep.key, v) && allows(dep.value, v.version)) v.version,
      ];
      if (candidates.isEmpty) return reason + ownHold(dep.key);
      final inner = await _firstMovable(dep.key, candidates, here);
      if (inner != null) return '$reason, held by $inner';
    }
    final moving = {for (final h in here) h.substring(0, h.indexOf('@'))};
    for (final d in resolved.entries) {
      if (!owned(d.key) || moving.contains(d.key)) continue;
      final dependent = await publishedListing(index, d.key, d.value);
      final constraint = dependent?.version(d.value)?.dependencies[name];
      if (constraint == null || allows(constraint, version)) continue;
      final candidates = [
        for (final v in dependent!.versions)
          if (_eligible(d.key, v) &&
              allows(v.dependencies[name] ?? 'any', version))
            v.version,
      ];
      final reason = '${d.key} ${d.value} needs $name ${_unquoted(constraint)}';
      if (candidates.isEmpty) return reason + ownHold(d.key);
      final inner = await _firstMovable(d.key, candidates, here);
      if (inner != null) return '$reason, held by $inner';
    }
    return null;
  }

  /// Null when one of [candidates] (newest first) of [name] can come in;
  /// else the reason the newest is held.
  Future<String?> _firstMovable(
    String name,
    List<String> candidates,
    Set<String> here,
  ) async {
    String? inner;
    for (final v in candidates.reversed) {
      final found = here.contains('$name@$v')
          ? null
          : await blocker(name, v, here);
      if (found == null) return null;
      inner ??= found;
    }
    return inner;
  }

  /// Why the third-party [dep] cannot move to a version [needed] allows
  /// (`''` when it simply has none, or pub.dev does not know it), or null
  /// when `pub upgrade --unlock-transitive` of the walk's first package moves
  /// it: a version exists that the package's own constraint admits and that
  /// no locked package outside the freed set ([_freed]) excludes.
  Future<String?> _thirdPartyHold(
    String dep,
    String needed,
    String locked,
    Set<String> here,
  ) async {
    final listing = await index.package(dep);
    if (listing == null) return '';
    final candidates = [
      for (final v in listing.versions)
        if (_eligible(dep, v) &&
            allows(needed, v.version) &&
            (!isPreRelease(v.version) || isPreRelease(locked)))
          v.version,
    ];
    if (candidates.isEmpty) return ownHold(dep);
    final root = here.first.substring(0, here.first.indexOf('@'));
    final freed = {
      ...await _freed(root),
      for (final h in here) h.substring(0, h.indexOf('@')),
      dep,
    };
    final outside = <(String, String, String)>[];
    for (final d in resolved.entries) {
      if (freed.contains(d.key)) continue;
      final c = (await index.package(
        d.key,
      ))?.version(d.value)?.dependencies[dep];
      if (c != null) outside.add((d.key, d.value, c));
    }
    String? first;
    for (final v in candidates.reversed) {
      final excluding = [
        for (final o in outside)
          if (!allows(o.$3, v)) o,
      ];
      if (excluding.isEmpty) return null;
      final o = excluding.first;
      first ??= ', held by ${o.$1} ${o.$2} needs $dep ${_unquoted(o.$3)}';
    }
    return first;
  }

  final Map<String, Future<Set<String>>> _freedCache = {};

  /// What `pub upgrade --unlock-transitive [root]` frees: [root] and the
  /// packages it depends on in the lock, transitively (each locked version's
  /// dependencies as pub.dev publishes them; one it does not know ends the
  /// walk there).
  Future<Set<String>> _freed(String root) =>
      _freedCache.putIfAbsent(root, () async {
        final out = <String>{root};
        final todo = [root];
        while (todo.isNotEmpty) {
          final name = todo.removeLast();
          final version = resolved[name];
          if (version == null) continue;
          final deps =
              (await index.package(name))?.version(version)?.dependencies ??
              const <String, String>{};
          for (final d in deps.keys) {
            if (resolved.containsKey(d) && out.add(d)) todo.add(d);
          }
        }
        return out;
      });

  /// `, held by the package's constraint <name> <c>` when the package's
  /// own constraint on [name] keeps every version that would do out.
  String ownHold(String name) => direct[name] == null
      ? ''
      : ", held by the package's constraint $name ${_unquoted(direct[name]!)}";

  static String _unquoted(String c) => c.replaceAll(RegExp('''['"]'''), '');
}
