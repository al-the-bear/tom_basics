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
      ..['TOM_PULL_LIBRARY_LOCKS'] = '0'
      // No run records (tom_build_base's RunRecorder): a buildkit run in a
      // fixture tree under the real root's ztmp/ would write its record into
      // the real root's testlog/results/ (pushing the real runs out of its
      // last 20), one outside every root into the fixture root's untracked
      // testlog/, which the pushing skills name as uncommitted work.
      ..['TOM_NO_RUN_RECORD'] = '1';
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

// -------------------------------------------------------------- the fleet

/// One host's row of a fixture `.tom/fleet.yaml` (the port of
/// `fixture_setup.sh`'s `fixture_fleet_yaml`): a null field is left out.
typedef FleetHostRow = ({
  String id,
  String? ssh,
  String? root,
  String? shell,
  bool? ai,
  bool? build,
  String? platform,
});

/// Writes `<root>/.tom/fleet.yaml` with [driver] and [hosts]; each host's
/// hostname pattern is `fixture-<id>`, which no real machine answers (a
/// fixture names its host by `.tom/machine_id`).
void writeFleetYaml(String root, String driver, List<FleetHostRow> hosts) {
  final b = StringBuffer()
    ..writeln('# A fixture fleet (fleet_fixture.dart).')
    ..writeln('version: 1')
    ..writeln('driver: $driver')
    ..writeln('hosts:');
  for (final h in hosts) {
    b
      ..writeln('  - id: ${h.id}')
      ..writeln('    hostnames: ["fixture-${h.id}"]');
    if (h.ssh != null) b.writeln('    ssh: ${h.ssh}');
    if (h.root != null) b.writeln('    root: "${fixturePath(h.root!)}"');
    if (h.shell != null) b.writeln('    shell: ${h.shell}');
    if (h.ai != null) b.writeln('    ai: ${h.ai}');
    if (h.build != null) b.writeln('    build: ${h.build}');
    if (h.platform != null) b.writeln('    platform: ${h.platform}');
  }
  File(p.join(root, '.tom', 'fleet.yaml'))
    ..createSync(recursive: true)
    ..writeAsStringSync('$b');
}

/// Writes `<root>/.tom/tom_root.yaml` (the port of `fixture_root_marker`).
void writeRootMarker(String root) {
  File(p.join(root, '.tom', 'tom_root.yaml'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      '# Marks this folder as the root of a Tom workspace (fixture).\n'
      'version: 1\n',
    );
}

/// A fixture fleet: the Dart port of `make_fixture_repos.sh`.
///
/// `remotes/` holds the bare origins root, app, inner, lib, only2, fork,
/// state, bin, up and ondemand; `hosts/host<n>/` one Tom root per stand-in
/// machine: a
/// clone of root.git with its `.tom/tom_root.yaml`, `.tom/fleet.yaml`
/// (host1..hostN, driver host1), `.tom/machine_id`, `repos.yaml` and the
/// clones of the entries - `code/app` (with a `lib/app.versioner.dart`),
/// `code/app/inner` (a clone inside another clone's folder), `libs/lib`,
/// `only2` (host2 only), `forks/fork` on `tom/1.0-patches`, `state/_ai`,
/// `bin/tom_binaries`, `up/up` detached at its pin (`up/ondemand` is cloned
/// on no host), the link `wsA/_ai -> ../state/_ai`, and `tools/scratch`
/// named under `unmanaged:`.
///
/// The origins are named `git@fxdart:<name>.git`, which an `insteadOf` rule
/// of the test's [HermeticGit] maps onto its copy's `remotes/` (what
/// `TOM_FIXTURE_GIT_URLS=1` does for the shell fixtures): repos.yaml and the
/// clones hold no absolute path, so one template fleet is built per test
/// file (and per [shape]) and copied per test; only the rule and each
/// host's `.tom/fleet.yaml` are written for the copy.
class FixtureFleet {
  FixtureFleet._(this.dest, this.hostCount, this.upPin, this.ondemandPin);

  /// The branch of the fork entry.
  static const forkBranch = 'tom/1.0-patches';

  /// The URL prefix of every origin.
  static const urlBase = 'git@fxdart:';

  /// The fleet's folder (`remotes/`, `hosts/`).
  final String dest;

  /// How many hosts.
  final int hostCount;

  /// The commit `up/up` is pinned to, and `up/ondemand`'s.
  final String upPin;
  final String ondemandPin;

  String get remotes => p.join(dest, 'remotes');
  String get hostsDir => p.join(dest, 'hosts');

  /// The Tom root of host [n] (1-based).
  String host(int n) => p.join(hostsDir, 'host$n');

  /// The origin of [name] (`app`, `lib`, ...) as the clones name it.
  String url(String name) => '$urlBase$name.git';

  /// The bare origin folder of [name].
  String remote(String name) => p.join(remotes, '$name.git');

  /// What the shell fixtures source from `manifest.env`.
  Map<String, String> get manifest => {
    'FIXTURE_DEST': fixturePath(dest),
    'FIXTURE_REMOTES': fixturePath(remotes),
    'FIXTURE_URLBASE': urlBase,
    'FIXTURE_HOSTS': fixturePath(hostsDir),
    'FIXTURE_HOST_COUNT': '$hostCount',
    'FIXTURE_UP_PIN': upPin,
    'FIXTURE_ONDEMAND_PIN': ondemandPin,
    'FIXTURE_FORK_BRANCH': forkBranch,
  };

  /// A fleet of [hosts] hosts in [dest] (created, empty) for the test whose
  /// git is [git]: a copy of the template shape [shape] (built the first
  /// time, with [extend] run on the built template fleet - e.g. packages
  /// committed and pushed - so every copy starts from it).
  static Future<FixtureFleet> create(
    Directory dest,
    HermeticGit git, {
    int hosts = 2,
    String shape = 'plain',
    FutureOr<void> Function(FixtureFleet template, HermeticGit git)? extend,
  }) async {
    String? up;
    String? ondemand;
    await FixtureShapes.copy('fleet_${hosts}_$shape', dest, (t) async {
      // The template's own git config, beside it (not copied with it).
      final tgit = HermeticGit.create(
        Directory('${t.path}.gitconfig')..createSync(recursive: true),
      );
      final f = await _build(t.path, hosts, tgit);
      if (extend != null) await extend(f, tgit);
      File(p.join(t.path, '.pins'))
          .writeAsStringSync('${f.upPin}\n${f.ondemandPin}\n');
    });
    final pins = File(p.join(dest.path, '.pins')).readAsLinesSync();
    up = pins[0];
    ondemand = pins[1];
    final fleet = FixtureFleet._(dest.path, hosts, up, ondemand);
    fleet._relocate(git);
    return fleet;
  }

  /// The copy's own paths: the origins' rule and each host's fleet.yaml.
  void _relocate(HermeticGit git) {
    git.git(dest, [
      'config',
      '--global',
      'url.${fixturePath(remotes)}/.insteadOf',
      urlBase,
    ]);
    for (var n = 1; n <= hostCount; n++) {
      writeFleetYaml(host(n), 'host1', [
        for (var k = 1; k <= hostCount; k++)
          (
            id: 'host$k',
            ssh: null,
            root: host(k),
            shell: 'bash',
            ai: true,
            build: null,
            platform: null,
          ),
      ]);
    }
  }

  static Future<FixtureFleet> _build(
    String dest,
    int hosts,
    HermeticGit git,
  ) async {
    final remotes = p.join(dest, 'remotes');
    final seed = p.join(dest, '.seed');
    Directory(remotes).createSync(recursive: true);
    Directory(p.join(dest, 'hosts')).createSync(recursive: true);
    git.git(dest, [
      'config',
      '--global',
      'url.${fixturePath(remotes)}/.insteadOf',
      urlBase,
    ]);
    String seedRepo(String name, String branch, String file, String content) {
      final work = p.join(seed, name);
      git.git(dest, ['init', '-q', '-b', branch, work]);
      File(p.join(work, file))
        ..createSync(recursive: true)
        ..writeAsStringSync('$content\n');
      git.git(work, ['add', '-A']);
      git.git(work, ['commit', '-q', '-m', 'seed $name']);
      git.git(dest, [
        'clone',
        '-q',
        '--bare',
        work,
        p.join(remotes, '$name.git'),
      ]);
      return '${git.git(work, ['rev-parse', 'HEAD']).stdout}'.trim();
    }

    seedRepo('app', 'main', 'lib/app.versioner.dart', 'const buildNumber = 1;');
    seedRepo('inner', 'main', 'README.md', 'inner');
    seedRepo('lib', 'main', 'README.md', 'lib');
    seedRepo('only2', 'main', 'README.md', 'only2');
    seedRepo('fork', forkBranch, 'README.md', 'fork');
    seedRepo('state', 'main', 'quests/q/todos.q.todo.yaml', 'todos: []');
    seedRepo('bin', 'main', 'tom/readme.txt', 'binaries');
    final upPin = seedRepo('up', 'main', 'README.md', 'upstream');
    final ondemandPin = seedRepo('ondemand', 'main', 'README.md', 'on demand');

    final rootWork = p.join(seed, 'root');
    git.git(dest, ['init', '-q', '-b', 'main', rootWork]);
    writeRootMarker(rootWork);
    File(p.join(rootWork, 'repos.yaml')).writeAsStringSync('''
# repos.yaml of the fixture fleet (fleet_fixture.dart).
version: 1
root: {url: "${urlBase}root.git", branch: main}
repos:
  - {path: code/app, url: "${urlBase}app.git", kind: code, branch: main}
  - {path: code/app/inner, url: "${urlBase}inner.git", kind: code, branch: main}
  - {path: libs/lib, url: "${urlBase}lib.git", kind: code, branch: main}
  - {path: only2, url: "${urlBase}only2.git", kind: code, branch: main, hosts: [host2]}
  - {path: forks/fork, url: "${urlBase}fork.git", kind: fork, branch: $forkBranch, notes: "a patch series, fast-forward only"}
  - {path: state/_ai, url: "${urlBase}state.git", kind: ai, branch: main}
  - {path: bin/tom_binaries, url: "${urlBase}bin.git", kind: binaries, branch: main}
  - {path: up/up, url: "${urlBase}up.git", kind: upstream, pin: $upPin}
  - {path: up/ondemand, url: "${urlBase}ondemand.git", kind: upstream, pin: $ondemandPin, hosts: []}
links:
  - {path: wsA/_ai, target: ../state/_ai}
unmanaged:
  - {path: tools/scratch, notes: "a clone a tool makes and owns"}
''');
    File(p.join(rootWork, '.gitignore')).writeAsStringSync(
      [
        '/.tom/machine_id',
        '/.tom/fleet.yaml',
        '/ztmp/',
        '/code/',
        '/libs/',
        '/only2/',
        '/forks/',
        '/state/',
        '/bin/',
        '/up/',
        '/wsA/',
        '/tools/',
        '',
      ].join('\n'),
    );
    git.git(rootWork, ['add', '-A']);
    git.git(rootWork, ['commit', '-q', '-m', 'seed root']);
    git.git(dest, [
      'clone',
      '-q',
      '--bare',
      rootWork,
      p.join(remotes, 'root.git'),
    ]);

    final fleet = FixtureFleet._(dest, hosts, upPin, ondemandPin);
    for (var n = 1; n <= hosts; n++) {
      final h = fleet.host(n);
      void clone(String name, String path, [List<String> extra = const []]) =>
          git.git(dest, [
            'clone',
            '-q',
            ...extra,
            fleet.url(name),
            p.join(h, path),
          ]);
      git.git(dest, ['clone', '-q', fleet.url('root'), h]);
      File(p.join(h, '.tom', 'machine_id')).writeAsStringSync('host$n\n');
      clone('app', 'code/app');
      clone('inner', 'code/app/inner');
      File(p.join(h, 'code', 'app', '.git', 'info', 'exclude'))
          .writeAsStringSync('/inner/\n', mode: FileMode.append);
      clone('lib', 'libs/lib');
      if (n == 2) clone('only2', 'only2');
      clone('fork', 'forks/fork', ['--branch', forkBranch]);
      clone('state', 'state/_ai');
      clone('bin', 'bin/tom_binaries');
      clone('up', 'up/up', ['--no-checkout']);
      git.git(p.join(h, 'up', 'up'), ['checkout', '-q', '--detach', upPin]);
      Directory(p.join(h, 'wsA')).createSync();
      Link(p.join(h, 'wsA', '_ai')).createSync(p.join('..', 'state', '_ai'));
    }
    Directory(seed).deleteSync(recursive: true);
    fleet._relocate(git);
    return fleet;
  }
}

// ------------------------------------------------------------ the Python

/// The interpreter the skills run their Python with (`tom_py_interpreter`
/// of `_lib/core_lib.sh`: one with PyYAML and jsonschema, whatever python3
/// comes first on PATH), or null when there is none.
final String? skillPython = () {
  if (fleetSkills == null) return null;
  final r = Process.runSync(fixtureBash, [
    '-c',
    '. "\$0/core_lib.sh" >/dev/null 2>&1 || exit 97; tom_py_interpreter; '
        'printf %s "\${TOM_PYTHON:-}"',
    fixturePath(fleetLib),
  ]);
  final py = '${r.stdout}'.trim();
  if (r.exitCode != 0 || py.isEmpty) return null;
  final ok = Process.runSync(py, ['-c', 'import yaml, jsonschema']);
  return ok.exitCode == 0 ? py : null;
}();

/// [fleetSkip], else a named skip when no Python with PyYAML and jsonschema
/// is on this machine.
String? get pythonSkip =>
    fleetSkip ??
    (skillPython == null
        ? 'no python3 with PyYAML and jsonschema on this machine'
        : null);

/// `repos.py` (or another of the skills' Python programs) run without
/// PyYAML: `import yaml` raises ImportError, so its own reader is taken.
List<String> withoutPyYaml(String program, List<String> args) => [
  '-c',
  'import runpy, sys\nsys.modules["yaml"] = None\nsys.argv = sys.argv[1:]\n'
      'runpy.run_path(sys.argv[0], run_name="__main__")',
  program,
  ...args,
];

// ------------------------------------------------------------- the probes

/// What a [probeSkillLib] run reported.
class SkillProbe {
  SkillProbe._(this.result, this.values);

  /// The bash process.
  final ProcessResult result;

  /// The values the snippet reported with `emit` / `emitrc`.
  final Map<String, String> values;

  /// The value [key] reported; fails the test when it was not reported.
  String operator [](String key) {
    final v = values[key];
    if (v == null) {
      fail('the probe reported no "$key" (${values.keys.join(', ')}): '
          '${result.stdout}${result.stderr}');
    }
    return v;
  }

  /// The exit code `emitrc <key>` recorded for [key].
  int rc(String key) => int.parse(this['$key.rc']);

  /// Everything the snippet printed.
  String get output => '${result.stdout}${result.stderr}';
}

/// Runs [script] under bash with the skills' library [lib] sourced (the
/// shell fixtures' way to drive the library with stand-in functions; null:
/// no library), in a scratch folder of its own, with [git]'s environment (a
/// [HermeticGit] of its own when none is given) plus [extra]. The snippet
/// reports values to the test: `emit <key> <value>`, and
/// `emitrc <key> <command...>` - the command's stdout as `<key>` and its exit
/// code as `<key>.rc` (in a subshell, as `$(...)` runs it). `$FX_SCRATCH` is
/// the scratch folder, `$FX_LIB` the skills' `_lib`, `$FX_SKILLS` the skills.
Future<SkillProbe> probeSkillLib(
  String script, {
  String? lib = 'fleet_run_lib.sh',
  HermeticGit? git,
  Map<String, String> extra = const {},
  String? cwd,
}) async {
  final scratch = FleetScratch.create('probe');
  final env = (git ?? HermeticGit.create(scratch)).env;
  final emitFile = File(p.join(scratch.path, 'emit.dat'))..writeAsStringSync('');
  final prelude =
      '${lib == null ? '' : '. "\$0/$lib" || exit 97\n'}'
      'emit() { printf \'%s\\037%s\\036\' "\$1" "\$2" >> "\$FX_EMIT"; }\n'
      'emitrc() { local _k="\$1" _o _r; shift; _o="\$("\$@")"; _r=\$?; '
      'emit "\$_k" "\$_o"; emit "\$_k.rc" "\$_r"; }\n';
  final result = await Process.run(
    fixtureBash,
    ['-c', '$prelude$script', fixturePath(fleetLib)],
    environment: env({
      'FX_EMIT': fixturePath(emitFile.path),
      'FX_SCRATCH': fixturePath(scratch.path),
      'FX_LIB': fixturePath(fleetLib),
      'FX_SKILLS': fixturePath(fleetSkills!),
      ...extra,
    }),
    includeParentEnvironment: false,
    workingDirectory: cwd,
  );
  final values = <String, String>{};
  for (final record in emitFile.readAsStringSync().split('\x1e')) {
    final i = record.indexOf('\x1f');
    if (i < 0) continue;
    values[record.substring(0, i)] = record.substring(i + 1);
  }
  return SkillProbe._(result, values);
}

// ---------------------------------------------------------- the real tree

/// The real tree's tom_binaries (its repos.yaml's `kind: binaries` entry,
/// as `tom_binaries_path` reads it), or null.
final String? realBinaries = () {
  if (fleetSkills == null) return null;
  final r = Process.runSync(fixtureBash, [
    '-c',
    '. "\$1/tom_lib.sh" && cd "\$2" && tom_binaries_path',
    '_',
    fixturePath(fleetLib),
    fixturePath(fleetRoot),
  ]);
  final path = '${r.stdout}'.trim();
  return r.exitCode == 0 && path.isNotEmpty ? path : null;
}();

/// The built `_ai` merge-driver bundle of [realBinaries], or null.
String? get realAiMergeDriverBundle => realBinaries == null
    ? null
    : p.join(realBinaries!, 'merge_drivers', 'ai_merge_drivers.cjs');

// ------------------------------------------------------- skills on a host

/// Runs the skill [skill]'s script (`<skills>/<skill>/<skill>.sh`, or
/// [script]) in the Tom root [host]: its working folder and `TOM_WS_ROOT`,
/// with [env] (a [HermeticGit.env]) and a closed stdin (no terminal).
/// Answers the exit code and everything it printed.
Future<(int, String)> runSkillIn(
  String host,
  String skill,
  List<String> args, {
  required Map<String, String> env,
  String? script,
}) async {
  final proc = await Process.start(
    fixtureBash,
    [fixturePath(script ?? p.join(fleetSkills!, skill, '$skill.sh')), ...args],
    environment: {...env, 'TOM_WS_ROOT': fixturePath(host)},
    includeParentEnvironment: false,
    workingDirectory: host,
  );
  await proc.stdin.close();
  final out = proc.stdout.transform(const SystemEncoding().decoder).join();
  final err = proc.stderr.transform(const SystemEncoding().decoder).join();
  final rc = await proc.exitCode;
  return (rc, '${await out}${await err}');
}

/// The fixture git operations the fleet tests share.
extension FixtureGitOps on HermeticGit {
  /// Writes [content] (a line) to [file] of [repo], adds and commits it.
  void commitFile(String repo, String file, String content, String message) {
    File(p.join(repo, file))
      ..createSync(recursive: true)
      ..writeAsStringSync('$content\n');
    git(repo, ['add', '--', file]);
    git(repo, ['commit', '-q', '-m', message]);
  }

  /// [dir]'s HEAD commit.
  String head(String dir) => '${git(dir, ['rev-parse', 'HEAD']).stdout}'.trim();

  /// The commit subjects of [ref] in [repo] (a clone or a bare origin).
  List<String> subjects(String repo, [String ref = 'HEAD']) =>
      '${git(repo, ['log', '--format=%s', ref]).stdout}'
          .split('\n')
          .where((l) => l.isNotEmpty)
          .toList();
}

/// [probeSkillLib] on [fleet] (whose git is [git]): the snippet gets what the
/// shell fixtures read from `manifest.env` (`FIXTURE_REMOTES`,
/// `FIXTURE_URLBASE`, `FIXTURE_HOSTS`, the pins, `FIXTURE_FORK_BRANCH`),
/// `H1`..`H<n>` (the hosts), `GIT`, `cf <repo> <file> <content> <message>`
/// (write, add, commit) and `fixture_url <remote folder>` (the URL a clone
/// names that origin by).
Future<SkillProbe> probeFleet(
  FixtureFleet fleet,
  HermeticGit git,
  String script, {
  String? lib,
  Map<String, String> extra = const {},
  String? cwd,
}) {
  final hosts = [
    for (var n = 1; n <= fleet.hostCount; n++)
      'H$n=\'${fixturePath(fleet.host(n))}\'',
  ].join('; ');
  return probeSkillLib(
    '$hosts\nGIT=git\n'
    r'''
cf() { printf '%s\n' "$3" > "$1/$2" && git -C "$1" add -- "$2" && git -C "$1" commit -q -m "$4"; }
fixture_url() { printf '%s%s' "$FIXTURE_URLBASE" "$(basename "$1")"; }
'''
    '$script',
    lib: lib,
    git: git,
    extra: {...fleet.manifest, ...extra},
    cwd: cwd,
  );
}
