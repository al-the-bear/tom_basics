/// What the two skills of the area share with every fleet skill's library
/// (`core_lib.sh`, `repos_lib.sh`): the log lines of `tom_log`, the root
/// (`ws_root`), the test-tree guard (`tom_refuse_unguarded_test_tree`), and
/// printf's padding. Kept here until the shared skill library has them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// `tom_log`: `[info]` and `[step]` lines on [out], `[warn]` and `[err] `
/// lines on [err]; `--quiet` drops the info lines.
class FleetLog {
  /// A log onto two sinks.
  FleetLog(this.out, this.err, {this.quiet = false});

  /// stdout.
  final StringSink out;

  /// stderr.
  final StringSink err;

  /// `--quiet`.
  final bool quiet;

  /// `tom_log info`.
  void info(String message) {
    if (!quiet) out.writeln('[info] $message');
  }

  /// `tom_log step`.
  void step(String message) => out.writeln('[step] $message');

  /// `tom_log warn`.
  void warn(String message) => err.writeln('[warn] $message');

  /// `tom_log err`.
  void error(String message) => err.writeln('[err]  $message');
}

/// [s] padded on the right to [width] BYTES of UTF-8, as bash's
/// `printf %-Ns` pads (`—` takes three).
String fleetPadRight(String s, int width) {
  final n = utf8.encode(s).length;
  return n >= width ? s : s + ' ' * (width - n);
}

/// [s] padded on the left to [width] bytes (`printf %<width>s`).
String fleetPadLeft(String s, int width) {
  final n = utf8.encode(s).length;
  return n >= width ? s : ' ' * (width - n) + s;
}

/// The root of the Tom workspace (`ws_root`): [given] (buildkit's `-R`)
/// when set, else `TOM_WS_ROOT`, else the nearest folder at or above [cwd]
/// holding `.tom/tom_root.yaml`; null when there is none.
String? fleetWsRoot({
  String? given,
  Map<String, String>? environment,
  String? cwd,
}) {
  if (given != null && given.isNotEmpty) return p.normalize(p.absolute(given));
  final env = (environment ?? Platform.environment)['TOM_WS_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  var dir = p.normalize(p.absolute(cwd ?? Directory.current.path));
  while (dir != '/' && dir.isNotEmpty) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final parent = p.dirname(dir);
    if (parent == dir) break;
    dir = parent;
  }
  return null;
}

/// What `ws_root` says when there is no root.
String fleetNoRootMessage(String cwd) =>
    'ws_root: not inside a Tom workspace (no .tom/tom_root.yaml above '
    '\$PWD=$cwd)';

/// The test-tree guard (`tom_refuse_unguarded_test_tree`): a root in a
/// `…_wsnew` folder runs only with `GIT_CONFIG_GLOBAL` naming a file inside
/// that folder. Answers the three error lines of the refusal, or null when
/// the run may go on.
List<String>? fleetTestTreeRefusal(
  String who,
  String? root, {
  Map<String, String>? environment,
}) {
  if (root == null) return null;
  final parent = p.dirname(root);
  if (!p.basename(parent).endsWith('_wsnew')) return null;
  final cfg = (environment ?? Platform.environment)['GIT_CONFIG_GLOBAL'] ?? '';
  if (cfg.isNotEmpty && File(cfg).existsSync()) {
    try {
      final realParent = Directory(parent).resolveSymbolicLinksSync();
      final realCfg = p.join(
        Directory(p.dirname(cfg)).resolveSymbolicLinksSync(),
        p.basename(cfg),
      );
      if (p.isWithin(realParent, realCfg)) return null;
    } on FileSystemException {
      // Not resolvable: refused below.
    }
  }
  return [
    '$who: refused - the root $root is a test tree (in $parent), and '
        'GIT_CONFIG_GLOBAL (${cfg.isEmpty ? 'unset' : cfg}) is not a file '
        'inside $parent.',
    '  With the host\'s own global git config a run here would repoint this '
        'host\'s merge drivers into the test tree.',
    '  Copy ~/.gitconfig to $parent/gitconfig and run with '
        'GIT_CONFIG_GLOBAL=$parent/gitconfig.',
  ];
}
