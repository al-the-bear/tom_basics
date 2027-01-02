/// `buildkit :skill-build-binaries` and `:skill-build-all-binaries`
/// (buildkit_ws_commands.md § 1.6, § 1.9; decisions WSC-13, -14, -23).
///
/// Both build into tom_binaries:
///
/// 1. The generators first (tom_d4rt_generator, tom_reflection_generator:
///    `:versioner :pubget :compiler`), as `build_binaries.sh` step 2.
/// 2. `:skill-build-binaries`: the projects that compile a release
///    executable; `:skill-build-all-binaries`: every project (as
///    `build_binaries.sh` step 3) — `:versioner :pubget :d4rtgen
///    :reflectiongenerator --no-cache :compiler`, run by a buildkit
///    subprocess with `TOM_BINARY_PATH` = `tom_binaries/tom`, as every build
///    of the layer (the shared step records of `.buildkit/steps` stay where
///    the other hosts find them).
/// 3. Every binary the run wrote into `tom/<platform>/` that is no release
///    binary is moved to `all/<platform>/` (ignored by tom_binaries/.gitignore).
/// 4. buildkit itself (a project that opts out of being compiled by buildkit:
///    buildkit, findproject, wssetup) is compiled to `<name>.new` beside its
///    target, the target renamed aside to `<name>.old` (a running executable
///    can be renamed, also on Windows) and the new one given its name; the
///    `.old` files are deleted on the next run. When the running buildkit is
///    too old for this command, `bootstrap_binaries.sh` is the fallback.
/// 5. The short names: a symlink on macOS and Linux; on Windows a Git Bash
///    script and a `.cmd` (and a hard link with `windows-hard-link`).
///
/// The binaries another tool builds and the bundled ones are named and left
/// as they are. `--list` prints the set and where each entry is declared.
///
/// `:skill-build-core-binaries` builds the core binaries only
/// ([binCoreBinaries]). `--as-committed` (any of the three; the fleet skill
/// `tom_create_all_binaries` builds this way) builds the committed state and
/// leaves every repository walked as it was: no `:versioner`, `:pubget
/// --enforce-lockfile`, no `:d4rtgen` / `:reflectiongenerator` (a
/// `:regenerate --check` instead: a stale generated file is reported, not
/// rewritten), no commit; what the build touched is put back and named.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show BuildArtefacts, BuildArtefactsException;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

import '../../platform_utils.dart';
import '../incremental/generator_lock.dart';
import '../executors/locks_executor.dart' show findTomRoot;
import '../incremental/generator_steps.dart' show generatorVersion;
import '../pub_get_runner.dart' show isTrackedFile;
import 'binaries_messages.dart';
import 'binaries_pubget.dart';
import 'release_set.dart';

/// What a build step returns.
typedef BinStepResult = ({int exitCode, String output});

/// The SDK versions of a host: null where the SDK is not there.
typedef BinSdkVersions = ({String? dart, String? flutter});

/// Answers the host's SDK versions (tests: a fake).
typedef BinSdkProbe = BinSdkVersions Function();

/// The host's SDKs: `dart --version` and `flutter --version --machine`
/// (its `frameworkVersion`); on Windows through the shell, where flutter is
/// a batch file.
BinSdkVersions binDefaultSdkProbe() {
  String? run(String exe, List<String> args) {
    try {
      final r = Process.runSync(exe, args, runInShell: Platform.isWindows);
      return r.exitCode == 0 ? '${r.stdout}${r.stderr}' : null;
    } on ProcessException {
      return null;
    }
  }

  final dart = RegExp(r'Dart SDK version: (\S+)')
      .firstMatch(run('dart', ['--version']) ?? '')?[1];
  final machine = run('flutter', ['--version', '--machine']) ?? '';
  final flutter = RegExp(r'"frameworkVersion"\s*:\s*"([^"]+)"')
      .firstMatch(machine)?[1];
  return (dart: dart, flutter: flutter);
}

/// The build baseline of the workspace at [root]: `build-baseline:` of its
/// `buildkit_master.yaml` (the exact Dart and Flutter every build host
/// builds with), or null when it declares none.
BinSdkVersions? binBuildBaseline(String root) {
  final file = File(p.join(root, 'buildkit_master.yaml'));
  if (!file.existsSync()) return null;
  final Object? doc;
  try {
    doc = loadYaml(file.readAsStringSync());
  } on YamlException {
    return null;
  }
  final b = doc is YamlMap ? doc['build-baseline'] : null;
  if (b is! YamlMap) return null;
  String? v(String key) => b[key] == null ? null : '${b[key]}';
  final baseline = (dart: v('dart'), flutter: v('flutter'));
  return baseline.dart == null && baseline.flutter == null ? null : baseline;
}

/// Runs buildkit with [args] in [workingDirectory] with [environment].
typedef BinBuildkitRunner = Future<BinStepResult> Function(
  List<String> args, {
  required Map<String, String> environment,
  required String workingDirectory,
});

/// Compiles [dartFile] of [projectDir] to [output].
typedef BinSelfCompiler = Future<BinStepResult> Function(
  String projectDir,
  String dartFile,
  String output,
);

/// The projects compiled first: the generators the others need on PATH.
const binGeneratorProjects = ['tom_d4rt_generator', 'tom_reflection_generator'];

/// The commands of the full build (`build_binaries.sh` step 3).
const binBuildCommands = [
  ':versioner',
  ':pubget',
  ':d4rtgen',
  ':reflectiongenerator',
  '--no-cache',
  ':compiler',
];

/// The core binaries (BLD-2 (c)): what buildkit compiles itself of the VS
/// Code extension's bundle, plus the generators. The extension's bundling
/// builds and copies the rest it needs (tomspecs, md_export, typst).
const binCoreBinaries = {
  'buildkit',
  'findproject',
  'wssetup',
  'testkit',
  'issuekit',
  'd4rtgen',
  'reflectiongenerator',
  'astgen',
  'tom_bs',
};

/// The commands of a build of the committed state (`--as-committed`): no
/// `:versioner`, no regeneration, the tracked locks enforced, and an
/// untracked (library) lock resolved anew: what a host resolved months ago is
/// no part of the committed state, and the freshness check after the build
/// judges a library's generated files against it (build_tom genfresh1).
const binAsCommittedCommands = [
  ':pubget',
  '--enforce-lockfile',
  '--upgrade-untracked',
  ':compiler',
];

/// The `:pubget` of the full build: its projects' dependencies resolved, as
/// committed ([binAsCommittedCommands]) or as [binBuildCommands] resolves
/// them. The full build runs it only for the projects
/// `binPubgetSelection` names, then the rest of its commands over every
/// project ([binFullBuildAfterPubget]).
List<String> binFullBuildPubget({required bool asCommitted}) => asCommitted
    ? const [':pubget', '--enforce-lockfile', '--upgrade-untracked']
    : const [':pubget'];

/// The commands of the full build after its `:pubget`, over every project
/// (each skips a project without its configuration).
List<String> binFullBuildAfterPubget({required bool asCommitted}) => asCommitted
    ? const [':compiler']
    : const [':d4rtgen', ':reflectiongenerator', '--no-cache', ':compiler'];

/// The check an as-committed build runs instead of regenerating: whether the
/// committed bridges and reflection files are current. It writes no project
/// file.
const binFreshnessCheck = [
  ':regenerate',
  '--check',
  '--only',
  'bridges',
  '--only',
  'reflection',
];

/// What a repository had changed before an as-committed run: each changed or
/// untracked path (relative, `/`) with its content (null: not a file).
typedef BinSnapshot = Map<String, Map<String, List<int>?>>;

/// What an as-committed build does with a file whose state differs from
/// before the run ([binRestoreDecision]).
enum BinRestoreDecision {
  /// Put back: a build step changed it, nobody since, and it is a build
  /// artefact.
  restore,

  /// Left: no build step changed it (someone else did, during the run).
  notByTheBuild,

  /// Left: changed again after the step that wrote it.
  changedSince,

  /// Left: a build step changed it, but it is no build artefact, so the
  /// restore cannot tell it from a session's edit during the same step.
  notAnArtefact,
}

/// Whether an as-committed build puts a file back: only what a build step
/// [wrote], [unchangedSince] that step, and that is a build [artefact]
/// (a version stamp, a bridge, a reflection file, a lock, a plugin
/// registrant); every other change is someone's work and stays.
BinRestoreDecision binRestoreDecision({
  required bool wrote,
  required bool unchangedSince,
  required bool artefact,
}) {
  if (!wrote) return BinRestoreDecision.notByTheBuild;
  if (!unchangedSince) return BinRestoreDecision.changedSince;
  if (!artefact) return BinRestoreDecision.notAnArtefact;
  return BinRestoreDecision.restore;
}

/// Whether [name] is a file a swap set aside (`<name>.old`, `<name>.old.<n>`).
bool binIsOld(String name) =>
    name.endsWith('.old') || RegExp(r'\.old\.\d+$').hasMatch(name);

/// Deletes the files a previous swap set aside in [dir]; one still in use
/// (Windows) stays for the next run.
int binDeleteOld(String dir) {
  var n = 0;
  final d = Directory(dir);
  if (!d.existsSync()) return 0;
  for (final f in d.listSync(followLinks: false)) {
    if (f is! File || !binIsOld(p.basename(f.path))) continue;
    try {
      f.deleteSync();
      n++;
    } on FileSystemException {
      // Still running: deleted next time.
    }
  }
  return n;
}

/// Puts [built] in place of [target] without overwriting it in place: an
/// existing target is renamed aside to `<target>.old` (a running executable
/// can be renamed, also on Windows; one in use cannot be deleted or
/// overwritten), then [built] gets its name.
void binSwapIn(String built, String target) {
  final type = FileSystemEntity.typeSync(target, followLinks: false);
  if (type != FileSystemEntityType.notFound) {
    var old = '$target.old';
    if (FileSystemEntity.typeSync(old, followLinks: false) !=
        FileSystemEntityType.notFound) {
      try {
        File(old).deleteSync();
      } on FileSystemException {
        old = '$target.old.${DateTime.now().microsecondsSinceEpoch}';
      }
    }
    if (type == FileSystemEntityType.link) {
      Link(target).deleteSync();
    } else {
      File(target).renameSync(old);
    }
  }
  File(built).renameSync(target);
}

/// The tom_binaries clone: [given], else the `kind: binaries` entry of the
/// repos.yaml above [root] for this host, else `<root>/tom_binaries`.
String binTomBinaries(String root, {String? given}) {
  if (given != null) return p.normalize(p.absolute(given));
  try {
    final set = RepoSet.discover(root);
    if (set != null) {
      for (final e in set.manifest.entries) {
        if (e.kind == RepoKind.binaries && e.isForHost(set.host)) {
          return p.join(set.root, p.joinAll(e.path.split('/')));
        }
      }
    }
  } on Object {
    // No or an unreadable repos.yaml: the default below.
  }
  return p.join(root, 'tom_binaries');
}

/// Runs this buildkit again as a subprocess (the compiled binary, or the Dart
/// script it was started from), output streamed to [progress].
BinBuildkitRunner binDefaultBuildkit(StringSink progress) =>
    (args, {required environment, required workingDirectory}) async {
      final exe = Platform.resolvedExecutable;
      final viaDart =
          p.basenameWithoutExtension(exe) == 'dart' &&
          Platform.script.scheme == 'file' &&
          Platform.script.path.endsWith('.dart');
      final command = viaDart
          ? [exe, Platform.script.toFilePath(), ...args]
          : [exe, ...args];
      return binRunStreamed(command, environment, workingDirectory, progress);
    };

/// `dart pub get` once per project, then `dart compile exe`; with
/// [enforceLockfile] the pub get of a project with a tracked lock enforces it.
BinSelfCompiler binDefaultSelfCompiler(
  StringSink progress, {
  bool enforceLockfile = false,
}) {
  final got = <String>{};
  return (projectDir, dartFile, output) async {
    if (got.add(projectDir)) {
      final r = await binRunStreamed(
        [
          'dart',
          'pub',
          'get',
          if (enforceLockfile && isTrackedFile(projectDir, 'pubspec.lock'))
            '--enforce-lockfile',
        ],
        Platform.environment,
        projectDir,
        progress,
      );
      if (r.exitCode != 0) return r;
    }
    return binRunStreamed(
      ['dart', 'compile', 'exe', dartFile, '-o', output],
      Platform.environment,
      projectDir,
      progress,
    );
  };
}

/// Runs [command], every line of its output written to [progress]; answers
/// the exit code and the last 40 lines.
Future<BinStepResult> binRunStreamed(
  List<String> command,
  Map<String, String> environment,
  String workingDirectory,
  StringSink progress,
) async {
  final tail = <String>[];
  void line(String l) {
    progress.writeln(l);
    tail.add(l);
    if (tail.length > 40) tail.removeAt(0);
  }

  final Process proc;
  try {
    proc = await Process.start(
      command.first,
      command.skip(1).toList(),
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: Platform.isWindows,
    );
  } on ProcessException catch (e) {
    return (exitCode: 127, output: '$e');
  }
  final a = proc.stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .listen(line)
      .asFuture<void>();
  final b = proc.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .listen(line)
      .asFuture<void>();
  final code = await proc.exitCode;
  await Future.wait([a, b]);
  return (exitCode: code, output: tail.join('\n'));
}

/// Whether [dir] is a git clone (or a worktree).
bool binIsClone(String dir) =>
    FileSystemEntity.typeSync(p.join(dir, '.git')) !=
    FileSystemEntityType.notFound;

/// Whether [path] (relative to its repository) is a file of the kinds the
/// build writes: a version stamp, a generated bridge, a lock.
bool binIsBuildOutput(String path) {
  final name = p.posix.basename(path);
  return name == 'version.versioner.dart' ||
      name.endsWith('.b.dart') ||
      name == 'pubspec.lock';
}

/// The `pubspec.lock` (relative to [repo], `/`) of the project holding
/// [path]: the nearest folder above it with a `pubspec.yaml`; null when none.
String? binProjectLock(String repo, String path) {
  var dir = p.posix.dirname(path);
  while (true) {
    final abs = p.joinAll([repo, ...p.posix.split(dir)]);
    if (File(p.join(abs, 'pubspec.yaml')).existsSync()) {
      return dir == '.' ? 'pubspec.lock' : '$dir/pubspec.lock';
    }
    if (dir == '.' || dir == '/' || dir.isEmpty) return null;
    dir = p.posix.dirname(dir);
  }
}

/// The changed and untracked paths of the clone [repo] (relative, `/`).
Set<String> binChangedPaths(String repo) {
  final r = Process.runSync('git', [
    'status',
    '--porcelain=v1',
    '-z',
    '--untracked-files=all',
  ], workingDirectory: repo);
  if (r.exitCode != 0) return const {};
  final out = <String>{};
  final parts = '${r.stdout}'.split('\u0000');
  for (var i = 0; i < parts.length; i++) {
    final e = parts[i];
    if (e.length < 4) continue;
    out.add(e.substring(3));
    // A rename names its source next: skip it.
    if (e[0] == 'R' || e[0] == 'C') i++;
  }
  return out;
}

/// Commits [paths] of [repo] by path (`git commit --only`), new files
/// marked first; null when done, else git's message.
String? binCommitPaths(String repo, List<String> paths, String message) {
  final untracked = [
    for (final f in paths)
      if (Process.runSync('git', [
            'ls-files',
            '--error-unmatch',
            '--',
            f,
          ], workingDirectory: repo).exitCode !=
          0)
        f,
  ];
  if (untracked.isNotEmpty) {
    final add = Process.runSync('git', [
      'add',
      '-N',
      '--',
      ...untracked,
    ], workingDirectory: repo);
    if (add.exitCode != 0) return '${add.stderr}'.trim();
  }
  final commit = Process.runSync('git', [
    'commit',
    '--only',
    '-q',
    '-m',
    message,
    '--',
    ...paths,
  ], workingDirectory: repo);
  return commit.exitCode == 0
      ? null
      : '${commit.stderr}${commit.stdout}'.trim();
}

/// One build of the release binaries ([all]: the full build).
class SkillBinariesBuild {
  SkillBinariesBuild({
    required this.set,
    required this.binaries,
    required this.all,
    this.core = false,
    this.asCommitted = false,
    String? platform,
    this.dryRun = false,
    DateTime? now,
    BinBuildkitRunner? buildkit,
    BinSelfCompiler? compileSelf,
    StringSink? progress,
    String Function(String binary)? generatorVersionOf,
    BinSdkProbe? sdkVersions,
  }) : _generatorVersionOf = generatorVersionOf ?? generatorVersion,
       _sdkVersions = sdkVersions ?? binDefaultSdkProbe,
       platform = platform ?? PlatformUtils.getCurrentPlatform(),
       now = now ?? DateTime.now(),
       _progress = progress ?? stderr {
    _buildkit = buildkit ?? binDefaultBuildkit(_progress);
    _compileSelf =
        compileSelf ??
        binDefaultSelfCompiler(_progress, enforceLockfile: asCommitted);
  }

  final ReleaseSet set;

  /// The tom_binaries clone.
  final String binaries;
  final bool all;

  /// Only the core binaries ([binCoreBinaries]).
  final bool core;

  /// Build the committed state and leave the repositories as they were.
  final bool asCommitted;
  final String platform;
  final bool dryRun;
  final DateTime now;
  final StringSink _progress;
  late final BinBuildkitRunner _buildkit;
  late final BinSelfCompiler _compileSelf;
  final String Function(String binary) _generatorVersionOf;
  final BinSdkProbe _sdkVersions;

  late final RunReport report;
  late final DateTime _started;

  /// An as-committed run: the repositories' changed paths as the last step
  /// left them, and each path a step changed with its content after that
  /// step ([_recordWrites]).
  BinSnapshot? _last;
  final BinSnapshot _written = {};

  /// The commands run (or, with -n, that would run).
  final planned = <String>[];

  String get command => all
      ? ':skill-build-all-binaries'
      : core
      ? ':skill-build-core-binaries'
      : ':skill-build-binaries';
  String get _tom => p.join(binaries, 'tom', platform);
  String get _all => p.join(binaries, 'all', platform);
  bool get _win => platform.startsWith('win32');

  Future<RunReport> run() async {
    // Whole seconds: file times may be stored without the fraction.
    _started = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000,
    );
    report = RunReport(
      tool: 'buildkit',
      command: command,
      root: set.root,
      host: Platform.localHostname,
      started: now,
      given: const [],
      names: RepoNames(const []),
    );
    if (!_refused()) await _build();
    return report;
  }

  bool _refused() {
    if (set.problems.isNotEmpty) {
      report.add(
        binSet.raise(
          finding: '${set.problems.length} problem(s):',
          evidence: [ReportEvidence('problems', set.problems)],
          state: 'Nothing was built.',
        ),
      );
      return true;
    }
    if (_offBaseline()) return true;
    if (!Directory(p.join(binaries, '.git')).existsSync() &&
        !File(p.join(binaries, '.git')).existsSync()) {
      report.add(
        binNoClone.raise(
          finding: 'No clone at $binaries.',
          state: 'Nothing was built.',
        ),
      );
      return true;
    }
    final ignored = Process.runSync('git', [
      'check-ignore',
      '-q',
      'all/$platform/probe',
    ], workingDirectory: binaries);
    if (ignored.exitCode != 0) {
      report.add(
        binNotIgnored.raise(
          finding: 'git check-ignore all/$platform/ in $binaries: not ignored.',
          state: 'Nothing was built; add /all/ to tom_binaries/.gitignore.',
        ),
      );
      return true;
    }
    return false;
  }

  /// The build baseline (`build-baseline:` of buildkit_master.yaml): a host
  /// whose Dart or Flutter differs from it, in either direction, builds
  /// nothing, so a generated file is never rewritten by another SDK.
  bool _offBaseline() {
    final baseline = binBuildBaseline(set.root);
    if (baseline == null) return false;
    final host = _sdkVersions();
    final off = <String>[
      if (baseline.dart != null && host.dart != baseline.dart)
        'Dart ${host.dart ?? 'not found'}, the baseline is ${baseline.dart}',
      if (baseline.flutter != null && host.flutter != baseline.flutter)
        'Flutter ${host.flutter ?? 'not found'}, the baseline is '
            '${baseline.flutter}',
    ];
    if (off.isEmpty) return false;
    report.add(
      binBaseline.raise(
        finding:
            'This host builds with another SDK than the build baseline of '
            'buildkit_master.yaml:',
        evidence: [ReportEvidence('sdks', off)],
        state: 'Nothing was built and nothing was regenerated or rewritten.',
      ),
    );
    return true;
  }

  Map<String, String> get _environment {
    final sep = _win ? ';' : ':';
    return {
      ...Platform.environment,
      'TOM_BINARY_PATH': p.join(binaries, 'tom'),
      // :d4rtgen moves each consumer's generator lock to the installed
      // generator before regenerating it (generator_lock.dart); a build of
      // the committed state moves no lock.
      if (!asCommitted) generatorLockEnv: '1',
      'PATH': '$_tom$sep${Platform.environment['PATH'] ?? ''}',
    };
  }

  Future<bool> _step(String label, List<String> args) async {
    planned.add('buildkit ${args.join(' ')}');
    if (dryRun) return true;
    _progress.writeln('=== $label: buildkit ${args.join(' ')}');
    final r = await _buildkit(
      args,
      environment: _environment,
      workingDirectory: set.root,
    );
    _recordWrites();
    if (r.exitCode == 0) return true;
    _stepFailed(label, args, r);
    return false;
  }

  /// After a step of an as-committed run: every path whose state the step
  /// changed (its content, or whether git names it) is recorded with its
  /// content now, what the restore compares against.
  void _recordWrites() {
    final last = _last;
    if (last == null) return;
    final now = _snapshot();
    for (final repo in {...last.keys, ...now.keys}) {
      final a = last[repo] ?? const <String, List<int>?>{};
      final b = now[repo] ?? const <String, List<int>?>{};
      for (final f in {...a.keys, ...b.keys}) {
        final changed =
            a.containsKey(f) != b.containsKey(f) || !_sameBytes(a[f], b[f]);
        if (changed) (_written[repo] ??= {})[f] = _bytes(repo, f);
      }
    }
    _last = now;
  }

  Future<void> _build() async {
    final full = set.forPlatform(platform);
    final release = core
        ? [
            for (final b in full)
              if (binCoreBinaries.contains(b.name) &&
                  b.kind == ReleaseKind.compiled)
                b,
          ]
        : full;
    final compiled = [
      for (final b in release)
        if (b.kind == ReleaseKind.compiled) b,
    ];
    final selfBuilt = [
      for (final b in compiled)
        if (b.selfBuilt) b,
    ];
    final others = [
      for (final b in compiled)
        if (!b.selfBuilt) b,
    ];
    report.lookedAt.addAll([
      for (final b in compiled) 'tom/$platform/${b.fileName(platform)}',
    ]);
    if (!dryRun) {
      Directory(_all).createSync(recursive: true);
      Directory(_tom).createSync(recursive: true);
      final removed = binDeleteOld(_tom);
      if (removed > 0) {
        report.changed(
          ReportDone('tom/$platform', [
            'deleted $removed file(s) set aside last time (*.old)',
          ]),
        );
      }
    }

    // What every repository had changed before the run: never committed;
    // an as-committed run puts every repository back to it.
    final before = dryRun ? const <String, Set<String>>{} : _changedPaths();
    final snapshot = dryRun || !asCommitted ? null : _snapshot();
    _last = snapshot;

    // 1. The generators.
    final generators = [
      for (final g in binGeneratorProjects)
        if (releaseProjects(set.root).any((d) => p.basename(d) == g)) g,
    ];
    if (generators.isNotEmpty) {
      await _step('the generators', [
        for (final g in generators) ...['-p', g],
        if (asCommitted)
          ...binAsCommittedCommands
        else ...[
          ':versioner',
          ':pubget',
          ':compiler',
        ],
      ]);
    }

    // 2. The release projects (the core ones), or every project.
    final commands = asCommitted ? binAsCommittedCommands : binBuildCommands;
    final List<String> builtDirs;
    if (all) {
      await _fullBuild();
      builtDirs = releaseProjects(set.root);
    } else {
      final projects = <String>{
        for (final b in others) p.basename(b.projectDir!),
      }..removeAll(generators);
      builtDirs = [
        for (final b in others)
          if (projects.contains(p.basename(b.projectDir!))) b.projectDir!,
      ];
      if (projects.isNotEmpty) {
        await _step(core ? 'the core projects' : 'the release projects', [
          for (final x in projects.toList()..sort()) ...['-p', x],
          ...commands,
        ]);
      }
    }
    if (!dryRun && !asCommitted) _reportGeneratorLocks(builtDirs);

    // The committed generated files are compiled as they are: whether they
    // are current is checked, never fixed. Why after the build: its :pubget
    // has put every locked package into the pub cache the check reads.
    if (asCommitted) {
      await _checkFreshness(
        all
            ? const []
            : {
                ...generators,
                for (final b in compiled) p.basename(b.projectDir!),
              }.toList(),
      );
    }

    // 3. Every binary this run wrote that is no release binary goes to
    // all/<platform>/; the release ones stay where the compiler wrote them.
    final keep = <String>{
      for (final b in full) ...[
        b.name,
        ...b.builtFiles(platform),
        ...b.shortFiles(platform),
        for (final n in {b.name, b.fileName(platform)}) ...[
          '$n.buildkit.json',
          '$n.build.json',
        ],
      ],
    };
    if (!dryRun) {
      final moved = <String>[];
      for (final f in Directory(_tom).listSync(followLinks: false)) {
        final name = p.basename(f.path);
        if (f is! File ||
            name.startsWith('.') ||
            binIsOld(name) ||
            keep.contains(name)) {
          continue;
        }
        // Only what this run wrote: anything older was there before it.
        // (Links and folders stay: a short name, an application bundle.)
        if (f.statSync().modified.isBefore(_started)) continue;
        final to = p.join(_all, name);
        if (FileSystemEntity.isLinkSync(to)) {
          Link(to).deleteSync();
        } else if (File(to).existsSync()) {
          File(to).deleteSync();
        }
        f.renameSync(to);
        moved.add(name);
      }
      if (moved.isNotEmpty) {
        report.changed(
          ReportDone('all/$platform', [
            'moved ${moved.length} file(s) that are no release binaries out of tom/$platform/',
          ], files: moved..sort()),
        );
      }
    }
    for (final b in others) {
      final main = p.join(_tom, b.fileName(platform));
      if (dryRun) {
        report.changed(
          ReportDone('tom/$platform/${b.fileName(platform)}', [
            'would be built by its project\'s :compiler',
          ]),
        );
        continue;
      }
      if (!File(main).existsSync()) {
        report.add(
          binMissing.raise(
            finding:
                '${b.fileName(platform)} (${b.project}) was not written to '
                'tom/$platform/.',
            state: 'The other release binaries are in place.',
          ),
        );
        continue;
      }
      final fresh = !File(main).statSync().modified.isBefore(_started);
      report.changed(
        ReportDone('tom/$platform/${b.fileName(platform)}', [
          fresh
              ? 'built (${b.project})'
              : 'up to date (${b.project}: its :compiler had nothing to do)',
        ]),
      );
    }

    // 4. buildkit itself: its version stamp first (:versioner :pubget, as
    // every other project), then compiled beside the target and swapped in.
    final selfProjects = <String>{
      for (final b in selfBuilt) p.basename(b.projectDir!),
    };
    if (selfProjects.isNotEmpty && !asCommitted) {
      await _step('buildkit itself (version stamp)', [
        for (final x in selfProjects.toList()..sort()) ...['-p', x],
        ':versioner',
        ':pubget',
      ]);
    }
    for (final b in selfBuilt) {
      final target = p.join(_tom, b.fileName(platform));
      final built = '$target.new';
      final source = 'bin/${b.name}.dart';
      planned.add(
        'dart compile exe $source -o $built (${b.project}), swapped in',
      );
      if (dryRun) {
        report.changed(
          ReportDone('tom/$platform/${b.fileName(platform)}', [
            'would be compiled beside it and swapped in',
          ]),
        );
        continue;
      }
      final r = await _compileSelf(b.projectDir!, source, built);
      _recordWrites();
      if (r.exitCode != 0 || !File(built).existsSync()) {
        report.add(
          binBuildFailed.raise(
            finding:
                'Compiling ${b.name} (${b.project}) failed (exit ${r.exitCode}).',
            evidence: [
              ReportEvidence('output', r.output.split('\n'), label: 'Output:'),
            ],
            state: 'The ${b.fileName(platform)} there stays.',
          ),
        );
        continue;
      }
      binSwapIn(built, target);
      report.changed(
        ReportDone('tom/$platform/${b.fileName(platform)}', [
          'built (${b.project}) and swapped in; the old one is '
              '${b.fileName(platform)}.old until the next run',
        ]),
      );
    }

    // 5. The short names.
    for (final b in release) {
      for (final s in b.shortNames) {
        _short(b, s);
      }
    }

    // 6. What is not built here.
    final notHere = [
      for (final b in release)
        if (b.kind != ReleaseKind.compiled) b,
    ];
    if (notHere.isNotEmpty) {
      report.add(
        binNotBuilt.raise(
          finding:
              '${notHere.length} release binaries are not built by buildkit:',
          evidence: [
            ReportEvidence('binaries', [
              for (final b in notHere)
                '${b.name}: ${b.kind == ReleaseKind.bundled ? 'bundled' : 'built by ${b.builtBy}'}'
                    '${_exists(b) ? '' : ' (missing on $platform)'}',
            ]),
          ],
          state: 'Left as they are.',
        ),
      );
    }

    // 7. What the build wrote into the repositories: committed by path; a
    // build of the committed state puts it all back instead.
    if (!dryRun) {
      if (asCommitted) {
        _restore(snapshot!);
      } else {
        _commitBuildOutputs(before);
      }
    }

    if (all && !dryRun) {
      final rest = Directory(_all).existsSync()
          ? Directory(_all)
                .listSync(followLinks: false)
                .where((f) => !p.basename(f.path).endsWith('.buildkit.json'))
                .length
          : 0;
      report.changed(
        ReportDone('all/$platform', [
          '$rest other binaries (no release binary; ignored by git)',
        ]),
      );
    }
  }

  /// The freshness check of an as-committed build over [projects] (none:
  /// every project): a generated file that is not current is a finding.
  /// The full build: the version stamps (not as committed), `:pubget` for
  /// the projects that compile something here or whose generated files the
  /// freshness check reads, then the generators and `:compiler` over every
  /// project. A checked project the traversal does not reach (the
  /// navigation excludes it) is resolved from its own folder.
  Future<void> _fullBuild() async {
    if (!asCommitted) await _step('the version stamps', const [':versioner']);
    final selection = await binPubgetSelection(set.root, platform: platform);
    _progress.writeln('=== ${selection.summary}');
    planned.add(selection.summary);
    final pubget = binFullBuildPubget(asCommitted: asCommitted);
    if (selection.projects.isNotEmpty) {
      final args = [
        for (final x in selection.projects) ...['-p', x.name],
        ...pubget,
      ];
      planned.add('buildkit ${args.join(' ')}');
      if (!dryRun) {
        _progress.writeln('=== the dependencies: buildkit ${args.join(' ')}');
        final r = await _buildkit(
          args,
          environment: _environment,
          workingDirectory: set.root,
        );
        _recordWrites();
        if (r.exitCode != 0) _stepFailed('the dependencies', args, r);
        final reached = binProjectsInOutput(r.output, set.root);
        for (final x in selection.projects) {
          if (!x.checked || reached.contains(p.normalize(x.dir))) continue;
          _progress.writeln(
            '=== ${x.name} (not reached by the traversal): buildkit '
            '${pubget.join(' ')}',
          );
          final own = await _buildkit(
            pubget,
            environment: _environment,
            workingDirectory: x.dir,
          );
          _recordWrites();
          if (own.exitCode != 0) {
            _stepFailed('the dependencies of ${x.name}', pubget, own);
          }
        }
      } else {
        planned.add(
          'buildkit ${pubget.join(' ')} in each checked project the '
          'traversal does not reach',
        );
      }
    }
    await _step(
      'the full build',
      binFullBuildAfterPubget(asCommitted: asCommitted),
    );
  }

  void _stepFailed(String label, List<String> args, BinStepResult r) {
    report.add(
      binBuildFailed.raise(
        finding:
            '$label failed (exit ${r.exitCode}): buildkit ${args.join(' ')}',
        evidence: [
          ReportEvidence('output', r.output.split('\n'), label: 'Output:'),
        ],
        state: 'The steps after it ran; what was built is in place.',
      ),
    );
  }

  Future<void> _checkFreshness(List<String> projects) async {
    final args = [
      for (final x in projects.toList()..sort()) ...['-p', x],
      ...binFreshnessCheck,
    ];
    planned.add('buildkit ${args.join(' ')}');
    if (dryRun) return;
    _progress.writeln('=== the generated files: buildkit ${args.join(' ')}');
    final r = await _buildkit(
      args,
      environment: _environment,
      workingDirectory: set.root,
    );
    _recordWrites();
    if (r.exitCode == 0) return;
    report.add(
      binNotCurrent.raise(
        finding:
            'buildkit ${args.join(' ')} exited ${r.exitCode}: a committed '
            'generated file is not current (or the check could not run).',
        evidence: [
          ReportEvidence('output', r.output.split('\n'), label: 'Output:'),
        ],
        state: 'Nothing was regenerated: the committed files were compiled.',
      ),
    );
  }

  /// Every walked repository's changed and untracked paths with their
  /// content, before an as-committed run.
  BinSnapshot _snapshot() => {
    for (final repo in _buildRepositories())
      repo: {for (final f in binChangedPaths(repo)) f: _bytes(repo, f)},
  };

  static List<int>? _bytes(String repo, String path) {
    final file = File(p.joinAll([repo, ...p.posix.split(path)]));
    return file.existsSync() ? file.readAsBytesSync() : null;
  }

  static bool _sameBytes(List<int>? a, List<int>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Puts back what the build changed in every repository of [snapshot],
  /// and only that ([binRestoreDecision]): a build artefact a step changed
  /// and nobody touched since is checked out, removed or given its content
  /// from before the run (`restored`). Every other file whose state differs
  /// is someone's work during the run and stays as it is, named with why
  /// (`left`); one the build overwrote keeps its content from before the run
  /// in a saved copy. A repository whose git status still differs in
  /// anything else is an error (`not-restored`).
  void _restore(BinSnapshot snapshot) {
    final restored = <String>[];
    final left = <String>[];
    final failed = <String>[];
    final BuildArtefacts artefacts;
    try {
      artefacts = BuildArtefacts.load(findTomRoot(set.root));
    } on BuildArtefactsException catch (e) {
      failed.add('the build-artefact list cannot be read: $e; nothing put back');
      _reportRestore(restored, left, failed);
      return;
    }
    final saveRoot = p.join(
      findTomRoot(set.root) ?? set.root,
      'ztmp',
      'binaries_before_run_${_stamp(_started)}',
    );
    for (final MapEntry(key: repo, value: was) in snapshot.entries) {
      final rel = p.relative(repo, from: set.root);
      final name = rel == '.' ? p.basename(repo) : rel;
      final written = _written[repo] ?? const <String, List<int>?>{};
      final keep = <String>{};
      final candidates = {
        for (final f in binChangedPaths(repo))
          if (!was.containsKey(f)) f,
        for (final MapEntry(key: f, value: bytes) in was.entries)
          if (!_sameBytes(bytes, _bytes(repo, f))) f,
      };
      for (final f in candidates.toList()..sort()) {
        if (_isBelow(p.join(repo, f), saveRoot)) {
          keep.add(f);
          continue;
        }
        final decision = binRestoreDecision(
          wrote: written.containsKey(f),
          unchangedSince: _sameBytes(written[f], _bytes(repo, f)),
          artefact: artefacts.kinds.any((k) => k.matches(f)),
        );
        if (decision != BinRestoreDecision.restore) {
          keep.add(f);
          var why = switch (decision) {
            BinRestoreDecision.notByTheBuild =>
              'changed during the run, not by the build',
            BinRestoreDecision.changedSince =>
              'changed again after the build wrote it',
            _ => 'the build changed it, but it is no build artefact',
          };
          final before = was[f];
          if (decision == BinRestoreDecision.notAnArtefact &&
              before != null) {
            final copy = File(p.joinAll([saveRoot, name, ...p.posix.split(f)]));
            try {
              copy.parent.createSync(recursive: true);
              copy.writeAsBytesSync(before);
              why += '; its content from before the run is in '
                  '${p.relative(copy.path, from: set.root)}';
            } on FileSystemException catch (e) {
              why += '; its content from before the run could not be kept '
                  '(${e.message})';
            }
          }
          left.add('$name: $f ($why)');
          continue;
        }
        _putBack(repo, name, f, was, restored, failed);
      }
      final after = binChangedPaths(repo).difference(keep);
      final expected = was.keys.toSet().difference(keep);
      final lost = expected.difference(after);
      final extra = after.difference(expected);
      if (lost.isNotEmpty || extra.isNotEmpty) {
        failed.add(
          '$name: git status differs from before the run '
          '(${[...extra.map((f) => '+$f'), ...lost.map((f) => '-$f')].join(', ')})',
        );
      }
    }
    _reportRestore(restored, left, failed);
  }

  /// Puts [f] of [repo] back as [was] had it: its content from before the
  /// run, or (clean then) the committed file, or removed when the build
  /// added it.
  void _putBack(
    String repo,
    String name,
    String f,
    Map<String, List<int>?> was,
    List<String> restored,
    List<String> failed,
  ) {
    final file = File(p.joinAll([repo, ...p.posix.split(f)]));
    try {
      if (was.containsKey(f)) {
        final bytes = was[f];
        if (bytes == null) {
          if (file.existsSync()) file.deleteSync();
        } else {
          file.parent.createSync(recursive: true);
          file.writeAsBytesSync(bytes);
        }
        restored.add('$name: $f (its content from before the run)');
      } else if (isTrackedFile(repo, f)) {
        final r = Process.runSync('git', [
          'checkout',
          '--',
          f,
        ], workingDirectory: repo);
        if (r.exitCode == 0) {
          restored.add('$name: $f (put back)');
        } else {
          failed.add('$name: $f: ${'${r.stderr}'.trim()}');
        }
      } else {
        file.deleteSync();
        restored.add('$name: $f (removed: the build added it)');
      }
    } on FileSystemException catch (e) {
      failed.add('$name: $f: ${e.message}');
    }
  }

  static bool _isBelow(String path, String folder) =>
      p.isWithin(folder, path) || p.equals(folder, path);

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.year % 100)}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}';
  }

  void _reportRestore(
    List<String> restored,
    List<String> left,
    List<String> failed,
  ) {
    if (restored.isNotEmpty) {
      restored.sort();
      report.add(
        binRestored.raise(
          finding:
              '${restored.length} file(s) the build changed were put back:',
          evidence: [ReportEvidence('files', restored)],
          state: 'What the build wrote is as it was before the run; no '
              'commit.',
        ),
      );
    }
    if (left.isNotEmpty) {
      report.add(
        binLeft.raise(
          finding:
              '${left.length} file(s) changed during the run were left as '
              'they are:',
          evidence: [ReportEvidence('files', left)],
          state: 'Someone may be working on them: check each, nothing was '
              'put back.',
        ),
      );
    }
    if (failed.isNotEmpty) {
      report.add(
        binNotRestored.raise(
          finding: '${failed.length} file(s) could not be put back:',
          evidence: [ReportEvidence('files', failed)],
          state: 'Restore them by hand (git checkout -- <file>).',
        ),
      );
    }
  }

  /// The consumers among [dirs] (a `d4rtgen:` section) whose
  /// `tom_d4rt_generator` lock is not on the installed generator after the
  /// build: `:d4rtgen` skipped them (generator_lock.dart).
  void _reportGeneratorLocks(List<String> dirs) {
    final target = installedGeneratorVersion(
      _generatorVersionOf(p.join(_tom, _win ? 'd4rtgen.exe' : 'd4rtgen')),
    );
    if (target == null) return;
    final behind = <String>[];
    for (final dir in {...dirs}.toList()..sort()) {
      if (!_hasD4rtgen(dir)) continue;
      final locked = lockedPackageVersion(dir, generatorPackage);
      if (locked == null || locked == target) continue;
      final constraint = packageConstraint(dir, generatorPackage);
      behind.add(
        '${p.relative(dir, from: set.root)}: locks $locked'
        '${constraint == null ? '' : ' (constraint $constraint)'}',
      );
    }
    if (behind.isEmpty) return;
    report.add(
      binNotRegenerated.raise(
        finding:
            '${behind.length} consumer(s) could not take $generatorPackage '
            '$target, the installed generator:',
        evidence: [ReportEvidence('consumers', behind)],
        state: 'Their bridges were not regenerated.',
      ),
    );
  }

  static bool _hasD4rtgen(String dir) {
    final file = File(p.join(dir, 'buildkit.yaml'));
    if (!file.existsSync()) return false;
    return RegExp(
      r'^d4rtgen:',
      multiLine: true,
    ).hasMatch(file.readAsStringSync());
  }

  /// The repositories of the workspace the build writes into: the code and
  /// fork clones of `repos.yaml` at or below the workspace root (tom_binaries
  /// and `_ai` are pushed by their own commands), else the root's own clone.
  List<String> _buildRepositories() {
    final root = p.normalize(set.root);
    RepoSet? repos;
    try {
      repos = RepoSet.discover(root);
    } on Object {
      repos = null;
    }
    if (repos == null) {
      return [if (binIsClone(root)) root];
    }
    return [
      for (final m in repos.members)
        if (m.onDisk &&
            m.inGitSet &&
            m.kind != RepoKind.binaries &&
            m.kind != RepoKind.ai &&
            (p.equals(m.path, root) || p.isWithin(root, m.path)))
          m.path,
    ];
  }

  /// Every repository's changed and untracked paths now.
  Map<String, Set<String>> _changedPaths() => {
    for (final repo in _buildRepositories()) repo: binChangedPaths(repo),
  };

  /// Commits, per repository, the files of the kinds the build writes
  /// ([binIsBuildOutput]) that changed during the run; a file already changed
  /// before it is held ([binHeld]).
  void _commitBuildOutputs(Map<String, Set<String>> before) {
    final held = <String>[];
    for (final repo in _buildRepositories()) {
      final was = before[repo] ?? const <String>{};
      final now = binChangedPaths(repo);
      final rel = p.relative(repo, from: set.root);
      final name = rel == '.' ? p.basename(repo) : rel;
      final heldHere = {
        for (final f in now)
          if (binIsBuildOutput(f) && was.contains(f)) f,
      };
      // A project's bridges and its generator lock are one pair: its freshness
      // test certifies the bridges against the lock. When the lock is held,
      // so are the bridges the build wrote beside it.
      final wrote = <String>[];
      for (final f in now) {
        if (!binIsBuildOutput(f) || was.contains(f)) continue;
        final lock = f.endsWith('.b.dart') ? binProjectLock(repo, f) : null;
        if (lock != null && heldHere.contains(lock)) {
          heldHere.add(f);
        } else {
          wrote.add(f);
        }
      }
      wrote.sort();
      held.addAll([for (final f in heldHere) '$name: $f']);
      if (wrote.isEmpty) continue;
      final error = binCommitPaths(
        repo,
        wrote,
        'binaries build ($platform): what it wrote\n\n'
        'buildkit $command: the version stamps, the generator locks moved to '
        'the installed\ngenerator and the bridges it regenerated.',
      );
      if (error != null) {
        report.add(
          binCommitFailed.raise(
            finding: 'git commit in $name: $error',
            evidence: [ReportEvidence('files', wrote)],
            state: 'Left as the build wrote them.',
          ),
        );
        continue;
      }
      report.changed(
        ReportDone(name, [
          'committed ${wrote.length} file(s) the build wrote',
        ], files: wrote),
      );
    }
    if (held.isNotEmpty) {
      held.sort();
      report.add(
        binHeld.raise(
          finding: '${held.length} file(s) were changed before the run:',
          evidence: [ReportEvidence('files', held)],
          state: 'Left as they are, not committed.',
        ),
      );
    }
  }

  /// Whether [b] is there: its file in its folder, or for an entry with a
  /// `path:` of its own (pdfium, sqlite_vec) that folder.
  bool _exists(ReleaseBinary b) =>
      FileSystemEntity.typeSync(
        b.path != null
            ? b.folder(binaries, platform)
            : p.join(b.folder(binaries, platform), b.name),
        followLinks: false,
      ) !=
      FileSystemEntityType.notFound;

  /// Creates a short name of [b] (a symlink; on Windows a Git Bash script, a
  /// `.cmd` and, with `windows-hard-link`, a hard link).
  void _short(ReleaseBinary b, ReleaseShortName s) {
    final folder = b.folder(binaries, platform);
    final target = s.target ?? b.fileName(platform);
    final rel = 'tom/$platform/${s.name}';
    if (!File(p.join(folder, target)).existsSync() &&
        !Link(p.join(folder, target)).existsSync()) {
      return; // Nothing to point to on this platform.
    }
    if (dryRun) {
      report.changed(ReportDone(rel, ['would point to $target']));
      return;
    }
    if (!_win) {
      final link = Link(p.join(folder, s.name));
      if (link.existsSync() && link.targetSync() == target) return;
      if (FileSystemEntity.typeSync(link.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        FileSystemEntity.isLinkSync(link.path)
            ? link.deleteSync()
            : File(link.path).deleteSync();
      }
      link.createSync(target);
      report.changed(ReportDone(rel, ['-> $target']));
      return;
    }
    final changed = <String>[];
    void write(String file, String text) {
      final f = File(p.join(folder, file));
      if (f.existsSync() && f.readAsStringSync() == text) return;
      f.writeAsStringSync(text);
      changed.add(file);
    }

    write(
      s.name,
      '#!/bin/sh\n'
      '# Alias for $target in Git Bash (git symlinks are off on Windows checkouts).\n'
      'exec "\$(dirname "\$0")/$target" "\$@"\n',
    );
    write('${s.name}.cmd', '@"%~dp0$target" %*\r\n');
    if (b.windowsHardLink) {
      final link = p.join(folder, '${s.name}.exe');
      if (File(link).existsSync()) {
        final aside = '$link.old';
        try {
          if (File(aside).existsSync()) File(aside).deleteSync();
          File(link).renameSync(aside);
        } on FileSystemException {
          File(link)
              .renameSync('$link.old.${DateTime.now().microsecondsSinceEpoch}');
        }
      }
      try {
        final r = Process.runSync('cmd', [
          '/c',
          'mklink',
          '/H',
          link,
          p.join(folder, target),
        ]);
        if (r.exitCode == 0) changed.add('${s.name}.exe');
      } on ProcessException {
        // No cmd (a Windows layout written on another platform): no link.
      }
    }
    if (changed.isNotEmpty) {
      report.changed(ReportDone(rel, ['-> $target'], files: changed));
    }
  }

  Map<String, Object?> toJson() => {
    'platform': platform,
    'binaries': binaries,
    'all': all,
    'core': core,
    'asCommitted': asCommitted,
    'commands': planned,
  };
}

/// The `--list` of the release set, as text.
String binListText(ReleaseSet set, String platform) {
  final b = StringBuffer()
    ..writeln(
      'The release binaries (${set.binaries.length}; on $platform: '
      '${set.forPlatform(platform).length}):',
    )
    ..writeln();
  for (final x in set.binaries) {
    final how = switch (x.kind) {
      ReleaseKind.compiled =>
        'compiled by ${x.project}${x.selfBuilt ? ' (swapped in)' : ''}',
      ReleaseKind.external => 'built by ${x.builtBy}',
      ReleaseKind.bundled => 'bundled',
    };
    b.writeln('  ${x.name}${x.path != null ? '  (${x.path}/)' : ''}');
    b.writeln('      $how');
    if (x.files.isNotEmpty) b.writeln('      files: ${x.files.join(', ')}');
    if (x.shortNames.isNotEmpty) {
      b.writeln(
        '      short: ${[for (final s in x.shortNames) s.target == null ? s.name : '${s.name} -> ${s.target}'].join(', ')}'
        '${x.windowsHardLink ? ' (hard link on Windows)' : ''}',
      );
    }
    if (x.platforms != null) {
      b.writeln('      platforms: ${x.platforms!.join(', ')}');
    }
    b.writeln('      declared in: ${x.declaredIn.join(', ')}');
  }
  if (set.problems.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Problems:');
    for (final x in set.problems) {
      b.writeln('  $x');
    }
  }
  return '$b';
}
