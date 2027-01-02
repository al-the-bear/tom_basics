/// The accepted live-driver drift of `_ai` (F21): the port of
/// `_fr_ai_drift_ffable` (`.claude/skills/_lib/fleet_run_lib.sh`), the
/// classifier the fleet run's `_ai` convergence check asks. The fleet_run
/// area reports with it; it lives here because it is a question about the
/// `_ai` clone alone.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../ws/ws_common.dart';

/// `_fr_ai_drift_ffable <ai> <head>...`: `true` iff every probed head is an
/// ancestor of (or equal to) the fleet's union — `origin/main` of the `_ai`
/// clone [ai] after a fetch. `false` the moment a head cannot be vouched
/// for: `?` or empty (an unreachable host), an object absent from the
/// repository, or a head off the union (genuine divergence); also when [ai]
/// is no clone, the fetch fails or there is no `origin/main`.
Future<bool> aiDriftFastForwardable(
  String ai,
  List<String> heads, {
  Map<String, String>? environment,
}) async {
  if (ai.isEmpty ||
      FileSystemEntity.typeSync(p.join(ai, '.git')) ==
          FileSystemEntityType.notFound) {
    return false;
  }
  final g = WsGit(ai, environment);
  if (!await g.ok(['fetch', '-q', 'origin'])) return false;
  final union = await g.out(['rev-parse', '-q', '--verify', 'origin/main']);
  if (union.isEmpty) return false;
  for (final h in heads) {
    if (h.isEmpty || h == '?') return false;
    if (!await g.ok(['cat-file', '-e', '$h^{commit}'])) return false;
    if (!await g.ok(['merge-base', '--is-ancestor', h, union])) return false;
  }
  return true;
}
