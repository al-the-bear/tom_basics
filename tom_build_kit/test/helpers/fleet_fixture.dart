/// The harness of the fleet fixture tests: the Dart port of the skills'
/// fixture suite (`.claude/skills/_lib/fixtures/run_all.sh`, al_the_bear
/// 05a_wst1a2 and its group todos).
///
/// - [fleetSkills]: the fleet skills above this package; without them every
///   fleet fixture test is a named skip ([fleetSkip]), never a pass or a
///   false failure.
/// - [FleetScratch]: a scratch folder per test under the real tree's `ztmp/`
///   (the system temp folder outside a Tom tree), deleted after the test.
/// - [HermeticGit]: the test's own global git configuration, as
///   `hermetic_git.sh` gives a shell fixture: the user's and the system's
///   configuration never reach a fixture, and a skill's `git config --global`
///   lands in the test's file.
/// - [FixtureShapes]: a fixture shape is built once per test run and copied
///   per test - an APFS clone (`cp -c`) on macOS, `cp -a --reflink=auto` on
///   Linux, a tar of the template on Windows.
/// - [runSkillLib]: runs a snippet of the skills' shell library
///   (`_lib/tom_lib.sh`), the skills' own code, under bash.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'fixture_paths.dart';

/// `.claude/skills` above this package (the fixtures' shell harness in it),
/// or null.
final String? fleetSkills = () {
  var dir = Directory.current.absolute.path;
  while (true) {
    final candidate = p.join(dir, '.claude', 'skills');
    if (File(p.join(candidate, '_lib', 'fixtures', 'make_fixture_repos.sh'))
        .existsSync()) {
      return candidate;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}();

/// Why the fleet fixture tests are skipped here, or null.
final String? fleetSkip = fleetSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package '
          '(a bare checkout)'
    : null;

/// The Tom root holding [fleetSkills] (the real tree).
String get fleetRoot => p.dirname(p.dirname(fleetSkills!));

/// The skills' shell library folder.
String get fleetLib => p.join(fleetSkills!, '_lib');

/// A named skip when [tool] is not on PATH (`--version` or `-h` does not
/// start), else [fleetSkip].
String? skipWithout(String tool, {List<String> probe = const ['--version']}) {
  if (fleetSkip != null) return fleetSkip;
  try {
    Process.runSync(tool, probe);
    return null;
  } on ProcessException {
    return '$tool is not on PATH';
  }
}

var _scratchCount = 0;

/// Told apart per test file: every file of a `dart test` run is an isolate of
/// the same process (the same pid), and files run in parallel (`-P fleet`).
final String _isolateToken =
    '${pid}_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

/// Scratch folders of one test.
abstract final class FleetScratch {
  /// A new folder named after [name], deleted when the current test ends
  /// (kept with `TOM_FIXTURE_KEEP=1`).
  static Directory create(String name) {
    final ztmp = fleetSkills == null
        ? null
        : Directory(p.join(fleetRoot, 'ztmp'));
    final base = ztmp != null && ztmp.existsSync()
        ? ztmp
        : Directory.systemTemp;
    _scratchCount++;
    final dir = Directory(
      p.join(base.path, 'fixture_dart_${name}_${_isolateToken}_$_scratchCount'),
    )..createSync(recursive: true);
    final real = Directory(dir.resolveSymbolicLinksSync());
    if (Platform.environment['TOM_FIXTURE_KEEP'] != '1') {
      addTearDown(() {
        if (real.existsSync()) real.deleteSync(recursive: true);
      });
    }
    return real;
  }
}

/// A test's own git configuration (the port of `hermetic_git.sh`).
class HermeticGit {
  HermeticGit._(this.config, this.include);

  /// The global configuration file the test's git reads and writes.
  final File config;

  /// A configuration the test's file includes (a user's hostile settings).
  final String? include;

  /// A configuration in [dir]: fixture identity, `main`, file protocol
  /// allowed, and [include] included when given.
  static HermeticGit create(Directory dir, {String? include}) {
    final file = File(p.join(dir.path, 'hermetic.gitconfig'));
    final buffer = StringBuffer()
      ..writeln('[user]')
      ..writeln('\tname = fixture')
      ..writeln('\temail = fixture@local')
      ..writeln('[init]')
      ..writeln('\tdefaultBranch = main')
      ..writeln('[protocol "file"]')
      ..writeln('\tallow = always');
    if (include != null) {
      buffer
        ..writeln('[include]')
        ..writeln('\tpath = ${fixturePath(include)}');
    }
    file.writeAsStringSync('$buffer');
    return HermeticGit._(file, include);
  }

  /// The environment a fixture's git and skills run with: this process's,
  /// without any fixture variable of an outer run, with this configuration.
  Map<String, String> env([Map<String, String> extra = const {}]) {
    final out = <String, String>{
      for (final e in Platform.environment.entries)
        if (!e.key.startsWith('TOM_FIXTURE_') &&
            e.key != 'GIT_CONFIG_GLOBAL' &&
            e.key != 'GIT_CONFIG_NOSYSTEM')
          e.key: e.value,
    };
    out
      ..['GIT_CONFIG_GLOBAL'] = fixturePath(config.path)
      ..['GIT_CONFIG_NOSYSTEM'] = '1'
      ..['TOM_FIXTURE_HERMETIC_GITCONFIG'] = fixturePath(config.path)
      ..['TOM_FIXTURE_GIT_URLS'] = '1'
      ..['TOM_PULL_LIBRARY_LOCKS'] = '0';
    if (Platform.isWindows) {
      final msys = out['MSYS'] ?? '';
      if (!msys.contains('winsymlinks:')) {
        out['MSYS'] = '${msys.isEmpty ? '' : '$msys '}winsymlinks:nativestrict';
      }
    }
    out.addAll(extra);
    return out;
  }

  /// `git <args>` in [dir] with [env]; fails the test on a non-zero exit
  /// unless [check] is false.
  ProcessResult git(
    String dir,
    List<String> args, {
    bool check = true,
    Map<String, String> extra = const {},
  }) {
    final r = Process.runSync(
      'git',
      ['-C', dir, ...args],
      environment: env(extra),
      includeParentEnvironment: false,
    );
    if (check && r.exitCode != 0) {
      fail('git ${args.join(' ')} in $dir: ${r.stderr}${r.stdout}');
    }
    return r;
  }
}

/// Runs [snippet] under bash with the skills' shell library sourced
/// (`_lib/tom_lib.sh`): `$@` holds [args]. [env] is the whole environment
/// (a [HermeticGit.env]); [bash] an absolute bash for a test that narrows
/// PATH.
Future<ProcessResult> runSkillLib(
  String snippet, {
  required Map<String, String> env,
  List<String> args = const [],
  String? cwd,
  String lib = 'tom_lib.sh',
  String? bash,
}) => Process.run(
  bash ?? fixtureBash,
  ['-c', '. "\$0/$lib" || exit 97; $snippet', fixturePath(fleetLib), ...args],
  environment: env,
  includeParentEnvironment: false,
  workingDirectory: cwd,
);

/// Runs a skill's script (or any script of the skills) under bash.
Future<ProcessResult> runSkillScript(
  String script,
  List<String> args, {
  required Map<String, String> env,
  String? cwd,
}) => Process.run(
  fixtureBash,
  [fixturePath(script), ...args],
  environment: env,
  includeParentEnvironment: false,
  workingDirectory: cwd,
);

/// Fixture shapes: each built once per test run (per test process) into a
/// template, then copied for every test that needs one.
abstract final class FixtureShapes {
  static final _templates = <String, Future<Directory>>{};
  static Directory? _root;

  /// [dest] becomes a copy of the shape [name] (built by [build] into an
  /// empty folder the first time it is asked for); answers [dest].
  static Future<Directory> copy(
    String name,
    Directory dest,
    FutureOr<void> Function(Directory template) build,
  ) async {
    final template = await _templates.putIfAbsent(name, () async {
      final root = _root ??= _shapeRoot();
      final dir = Directory(p.join(root.path, name))..createSync();
      await build(dir);
      return dir;
    });
    await copyTree(template, dest);
    return dest;
  }

  static Directory _shapeRoot() {
    final ztmp = fleetSkills == null
        ? null
        : Directory(p.join(fleetRoot, 'ztmp'));
    final base = ztmp != null && ztmp.existsSync()
        ? ztmp
        : Directory.systemTemp;
    return Directory(p.join(base.path, 'fixture_dart_shapes_$_isolateToken'))
      ..createSync(recursive: true);
  }

  /// Removes the templates: every test file that uses shapes calls it in
  /// its `tearDownAll` (kept with `TOM_FIXTURE_KEEP=1`).
  static void dispose() {
    final root = _root;
    _templates.clear();
    _root = null;
    if (root != null &&
        root.existsSync() &&
        Platform.environment['TOM_FIXTURE_KEEP'] != '1') {
      root.deleteSync(recursive: true);
    }
  }
}

/// Copies the contents of [from] into [to] (created), keeping symlinks,
/// modes and a git repository's files: an APFS clone on macOS, a reflink
/// where the Linux file system has them, a tar stream on Windows.
Future<void> copyTree(Directory from, Directory to) async {
  to.createSync(recursive: true);
  final ProcessResult r;
  if (Platform.isMacOS) {
    final clone = await Process.run('cp', [
      '-c',
      '-R',
      '${from.path}/.',
      to.path,
    ]);
    r = clone.exitCode == 0
        ? clone
        : await Process.run('cp', ['-R', '${from.path}/.', to.path]);
  } else if (Platform.isWindows) {
    final tar = p.join(to.parent.path, '${p.basename(to.path)}.tar');
    final pack = await Process.run('tar', ['-cf', tar, '-C', from.path, '.']);
    if (pack.exitCode != 0) fail('tar of ${from.path}: ${pack.stderr}');
    r = await Process.run('tar', ['-xf', tar, '-C', to.path]);
    File(tar).deleteSync();
  } else {
    r = await Process.run('cp', [
      '-a',
      '--reflink=auto',
      '${from.path}/.',
      to.path,
    ]);
  }
  if (r.exitCode != 0) {
    fail('copy ${from.path} -> ${to.path}: ${r.stderr}');
  }
}

/// Makes [path] executable (Windows has no mode bit: a no-op there).
void makeExecutable(String path) {
  if (Platform.isWindows) return;
  final r = Process.runSync('chmod', ['+x', path]);
  if (r.exitCode != 0) fail('chmod +x $path: ${r.stderr}');
}
