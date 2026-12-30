/// Native v2 executor for the `:regenerate` command: the generated artefacts
/// of the selected projects — the `regenerate:` entries of their
/// `buildkit.yaml` (fixtures, schemas, OpenAPI documents, migrations,
/// assets) and the D4rt bridges and reflection files of the projects with
/// the `d4rt` and `reflection` natures — regenerated only when the hashes of
/// a step's inputs, outputs or generator changed since its last run (S-9),
/// or with `--check` judged without writing any of them.
///
/// **The state** of a project is `.dart_tool/buildkit/regenerate.json`: per
/// step the hashes of its inputs, its outputs and its generator, taken after
/// its last successful run or a check that found it current. A step whose
/// three hashes are unchanged is current without starting its generator.
///
/// **A failed generator leaves nothing behind**: every file of the project
/// it changed is put back as it was before the step.
///
/// **`--check`** writes no file of the project: a step whose hashes match its
/// state is current by a lookup; otherwise the generator's own check runs
/// (`d4rtgen --dry-run`, `reflectiongenerator --check`, an entry's `check:`
/// command, a tool's `freshness:` arguments), and an entry without one is
/// regenerated in place, compared and put back. A file it writes outside
/// its declared outputs is a finding (`writes-undeclared`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String regenerateCommandName = 'regenerate';

/// The state file of a project, relative to it.
const regenerateStateFile = '.dart_tool/buildkit/regenerate.json';

/// The step and kind names of the generators buildkit drives besides the
/// `regenerate:` entries.
const d4rtStep = 'd4rtgen';
const reflectionStep = 'reflectiongenerator';
const bridgesKind = 'bridges';
const reflectionKind = 'reflection';

/// What the D4rt and reflection generators read: their package's Dart
/// code, manifests and settings (the generated files among them).
const builtinGeneratorInputs = [
  '**.dart',
  'pubspec.yaml',
  'pubspec.lock',
  'buildkit.yaml',
  'build.yaml',
];

/// Folder names a project's file listing never enters.
const _skippedFolders = {'.dart_tool', 'build', 'node_modules'};

/// Runs `buildkit :regenerate`.
class RegenerateExecutor extends CommandExecutor {
  RegenerateExecutor({
    this.out,
    this.d4rtgen = 'd4rtgen',
    this.reflectiongenerator = 'reflectiongenerator',
  });

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// The D4rt bridge generator and the reflection generator run (a name on
  /// the PATH, or a path; tests hand their own).
  final String d4rtgen;
  final String reflectiongenerator;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            ':regenerate selects its own projects (-p, --repo, --path, '
            '--only)',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(regenerateCommandName);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findWorkspaceRootOrNull(start) ?? start;
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      log: stderr.writeln,
    );
    final only = _list(options['only']);
    final run = _Run(
      model: model,
      check: options['check'] == true,
      force: options['force'] == true,
      dryRun: args.dryRun,
      sink: sink,
      generators: (d4rtgen: d4rtgen, reflection: reflectiongenerator),
    );
    final projects = [
      for (final project in model.projects)
        if (_selected(project, model, args.projectPatterns, options)) project,
    ];
    var steps = 0;
    for (final project in projects) {
      final planned = [
        for (final s in stepsOf(project, model))
          if (only.isEmpty || only.contains(s.name) || only.contains(s.kind)) s,
      ];
      if (planned.isEmpty) continue;
      sink.writeln('${project.id} (${project.path})');
      for (final step in planned) {
        steps++;
        await run.step(project, step);
      }
    }
    sink.writeln(run.summary(steps));
    if (steps == 0 && only.isNotEmpty) {
      return ToolResult.failure(
        'no selected project has a step named ${only.join(', ')}',
      );
    }
    return run.failed
        ? ToolResult.failure(
            run.check
                ? ':regenerate --check: ${run.stale} step(s) not current, '
                      '${run.errors} failed'
                : ':regenerate: ${run.errors} step(s) failed',
          )
        : const ToolResult.success();
  }

  /// The steps of [project]: its `regenerate:` entries, then the bridges of a
  /// `d4rt` project and the reflection files of a `reflection` project.
  static List<RegenerateStep> stepsOf(Project project, WorkspaceModel model) {
    final config = model.projectConfig(project);
    return [
      for (final e
          in (config?.regenerate ?? const <String, RegenerateEntry>{}).values)
        RegenerateStep.entry(e),
      if (project.natures.contains('d4rt'))
        const RegenerateStep.builtin(d4rtStep, bridgesKind),
      if (project.natures.contains('reflection'))
        const RegenerateStep.builtin(reflectionStep, reflectionKind),
    ];
  }

  static bool _selected(
    Project project,
    WorkspaceModel model,
    List<String> patterns,
    Map<String, Object?> options,
  ) {
    if (patterns.isNotEmpty &&
        !patterns.any((g) {
          final glob = Glob(g, context: p.posix);
          return glob.matches(project.id) ||
              glob.matches(project.name) ||
              glob.matches(project.path);
        })) {
      return false;
    }
    final repos = _list(options['repo']);
    if (repos.isNotEmpty &&
        !repos.any(
          (r) =>
              project.repository != null &&
              model.paths.key(project.repository!) ==
                  model.paths.key(model.paths.relative(r) ?? r),
        )) {
      return false;
    }
    final paths = _list(options['path']);
    if (paths.isNotEmpty &&
        !paths.any((raw) {
          final rel = model.paths.relative(raw) ?? raw;
          return model.paths.isAtOrBelow(rel, project.path) ||
              model.paths.isAtOrBelow(project.path, rel);
        })) {
      return false;
    }
    return true;
  }

  /// An option's values: repeated, comma-separated, or both.
  static List<String> _list(Object? v) => [
    for (final e in switch (v) {
      final List<dynamic> l => l,
      final String s => [s],
      _ => const [],
    })
      for (final part in '$e'.split(','))
        if (part.trim().isNotEmpty) part.trim(),
  ];
}

/// One step of a project: a `regenerate:` entry, or a generator buildkit
/// drives (`d4rtgen`, `reflectiongenerator`).
class RegenerateStep {
  RegenerateStep.entry(RegenerateEntry declared)
    : entry = declared,
      name = declared.name,
      kind = declared.kind;

  const RegenerateStep.builtin(this.name, this.kind) : entry = null;

  final String name;
  final String kind;

  /// The entry; null for a generator buildkit drives.
  final RegenerateEntry? entry;

  List<String> get inputs => entry?.inputs ?? builtinGeneratorInputs;

  /// The outputs; a driven generator's are among its inputs.
  List<String> get outputs => entry?.outputs ?? const [];
}

/// The three hashes a step is current by.
typedef _Hashes = ({String inputs, String outputs, String generator});

/// What a check found.
typedef _Verdict = ({bool current, List<String> lines, bool failed});

class _Run {
  _Run({
    required this.model,
    required this.check,
    required this.force,
    required this.dryRun,
    required this.sink,
    required this.generators,
  });

  final WorkspaceModel model;
  final bool check;
  final bool force;
  final bool dryRun;
  final StringSink sink;
  final ({String d4rtgen, String reflection}) generators;

  int regenerated = 0;
  int upToDate = 0;
  int stale = 0;
  int errors = 0;
  final Map<String, String> _versions = {};

  bool get failed => errors > 0 || (check && stale > 0);

  String summary(int steps) => check
      ? '$steps step(s): ${steps - stale - errors} current, $stale not '
            'current, $errors failed'
      : '$steps step(s): $regenerated regenerated, $upToDate up to date, '
            '$errors failed';

  Future<void> step(Project project, RegenerateStep step) async {
    final dir = project.absolutePath;
    final label = '  ${step.kind} ${step.name}';
    final outside = _outsideRepository(project, step);
    if (outside != null) {
      errors++;
      sink.writeln('$label: FAILED: $outside');
      return;
    }
    final state = _State.read(dir);
    final String generator;
    try {
      generator = await _generatorHash(project, step);
    } on Object catch (e) {
      errors++;
      sink.writeln('$label: FAILED: $e');
      return;
    }
    final hashes = _hashesOf(dir, step, generator);
    if (!force && state.matches(step.name, hashes)) {
      upToDate++;
      sink.writeln(
        '$label: ${check ? 'current' : 'up to date'} (inputs unchanged)',
      );
      return;
    }
    if (dryRun) {
      sink.writeln('$label: [DRY RUN] would ${check ? 'check' : 'regenerate'}');
      return;
    }
    if (check) {
      await _check(project, step, state, generator, label);
    } else {
      await _regenerate(project, step, state, generator, label);
    }
  }

  Future<void> _regenerate(
    Project project,
    RegenerateStep step,
    _State state,
    String generator,
    String label,
  ) async {
    final dir = project.absolutePath;
    final before = _Snapshot.take(dir, _siblingRoots(step));
    final result = await _runGenerator(project, step);
    final changed = before.changes(dir);
    if (result.exitCode != 0) {
      before.restore(dir, changed);
      errors++;
      state
        ..forget(step.name)
        ..write(dir);
      sink.writeln(
        '$label: FAILED (exit ${result.exitCode}); its '
        '${changed.length} changed file(s) put back',
      );
      for (final line in _tail(result.output)) {
        sink.writeln('    $line');
      }
      return;
    }
    regenerated++;
    state
      ..record(step.name, _hashesOf(dir, step, generator))
      ..write(dir);
    sink.writeln('$label: regenerated, ${changed.length} file(s) changed');
    for (final f in changed) {
      sink.writeln('    generated-changed  ${_rel(project, f)}');
    }
  }

  Future<void> _check(
    Project project,
    RegenerateStep step,
    _State state,
    String generator,
    String label,
  ) async {
    final dir = project.absolutePath;
    final verdict = await _verdict(project, step);
    if (verdict.failed) {
      errors++;
    } else if (!verdict.current) {
      stale++;
    } else {
      upToDate++;
      state
        ..record(step.name, _hashesOf(dir, step, generator))
        ..write(dir);
    }
    final word = verdict.failed
        ? 'FAILED'
        : verdict.current
        ? 'current'
        : 'NOT CURRENT';
    sink.writeln('$label: $word');
    for (final line in verdict.lines) {
      sink.writeln('    $line');
    }
  }

  Future<_Verdict> _verdict(Project project, RegenerateStep step) async {
    final dir = project.absolutePath;
    final entry = step.entry;
    if (entry == null) {
      // The driven generators read the resolved dependencies: without a lock
      // they cannot judge the files (d4rtgen: `No exports found in barrel
      // files`), and that is said as it is.
      if (!File(p.join(dir, 'pubspec.lock')).existsSync()) {
        return (
          current: false,
          failed: true,
          lines: const [
            'no pubspec.lock: the dependencies are not resolved, so the '
                'generated files cannot be judged (dart pub get first)',
          ],
        );
      }
      return step.name == d4rtStep ? _d4rtCheck(dir) : _reflectionCheck(dir);
    }
    if (entry.check.isNotEmpty) return _commandCheck(dir, entry.check);
    if (entry.tool != null) {
      final tool = _toolOf(project, entry.tool!);
      if (tool.freshness.isNotEmpty) {
        final compiled = await _compile(project, tool);
        return _commandCheck(dir, [compiled.binary, ...tool.freshness]);
      }
    }
    return _inPlaceCheck(project, step);
  }

  /// Regenerates in place, compares and puts every file back.
  Future<_Verdict> _inPlaceCheck(Project project, RegenerateStep step) async {
    final dir = project.absolutePath;
    final before = _Snapshot.take(dir, _siblingRoots(step));
    final result = await _runGenerator(project, step);
    final changed = before.changes(dir);
    before.restore(dir, changed);
    if (result.exitCode != 0) {
      return (
        current: false,
        failed: true,
        lines: [
          'the generator exited with ${result.exitCode}',
          ..._tail(result.output),
        ],
      );
    }
    final outputs = _globs(step.outputs);
    final lines = <String>[];
    var undeclared = false;
    for (final f in changed) {
      final declared = outputs.any((g) => g.matches(f));
      undeclared |= !declared;
      lines.add(
        '${declared ? 'stale' : 'writes-undeclared'}  ${_rel(project, f)}',
      );
    }
    return (current: changed.isEmpty, failed: undeclared, lines: lines);
  }

  Future<_Verdict> _commandCheck(String dir, List<String> command) async {
    final r = await _exec(command.first, command.skip(1).toList(), dir);
    return (
      current: r.exitCode == 0,
      failed: false,
      lines: r.exitCode == 0 ? const <String>[] : _tail(r.output),
    );
  }

  Future<_Verdict> _d4rtCheck(String dir) async {
    final r = await _exec(generators.d4rtgen, const ['--dry-run'], dir);
    final lines = <String>[];
    final local = <String>[];
    for (final line in r.output.split('\n')) {
      final m = RegExp(r'^\s+would (change|create)\s+(\S.*)$').firstMatch(line);
      if (m == null) continue;
      final path = m.group(2)!.trim();
      if (await _gitIgnored(dir, path)) {
        local.add(_hostLocal(path));
      } else {
        lines.add('stale  $path');
      }
    }
    final failed = r.exitCode != 0 || !r.output.contains('[DRY RUN]');
    return (
      current: lines.isEmpty && !failed,
      failed: failed,
      lines: failed
          ? [...lines, ...local, ..._tail(r.output)]
          : [...lines, ...local],
    );
  }

  /// Whether git ignores [path] (relative to [dir], either separator): such
  /// an output is generated on each host and never committed (a D4rt
  /// project's `bin/d4rtrun.b.dart`), so it is no part of the committed
  /// state the check judges; each host's copy is whatever it last wrote.
  static Future<bool> _gitIgnored(String dir, String path) async {
    final r = await _exec('git', [
      'check-ignore',
      '-q',
      '--',
      path.replaceAll('\\', '/'),
    ], dir);
    return r.exitCode == 0;
  }

  static String _hostLocal(String path) =>
      'not judged  $path (ignored by git: generated on each host, never '
      'committed)';

  Future<_Verdict> _reflectionCheck(String dir) async {
    final r = await _exec(generators.reflection, const ['--check'], dir);
    final lines = <String>[];
    final local = <String>[];
    for (final line in r.output.split('\n')) {
      if (!RegExp(r'^\s+(STALE|FAILED)').hasMatch(line)) continue;
      final path = RegExp(r'^\s+STALE[^:]*:\s*(\S.*)$').firstMatch(line)?[1];
      if (path != null && await _gitIgnored(dir, path.trim())) {
        local.add(_hostLocal(path.trim()));
      } else {
        lines.add(line.trim());
      }
    }
    final failed = lines.any((l) => l.startsWith('FAILED'));
    // Stale only in files git ignores: the committed files are current.
    final current = r.exitCode == 0 || (lines.isEmpty && local.isNotEmpty);
    return (
      current: current,
      failed: failed,
      lines: current || lines.isNotEmpty
          ? [...lines, ...local]
          : _tail(r.output),
    );
  }

  Future<({int exitCode, String output})> _runGenerator(
    Project project,
    RegenerateStep step,
  ) async {
    final dir = project.absolutePath;
    final entry = step.entry;
    if (entry == null) {
      return _exec(
        step.name == d4rtStep ? generators.d4rtgen : generators.reflection,
        const [],
        dir,
      );
    }
    if (entry.tool != null) {
      final compiled = await _compile(project, _toolOf(project, entry.tool!));
      return _exec(compiled.binary, entry.args, dir);
    }
    return _exec(entry.command.first, entry.command.skip(1).toList(), dir);
  }

  /// What a step's result depends on besides its files: the entry as
  /// declared and its program's sources, or the driven generator's version.
  Future<String> _generatorHash(Project project, RegenerateStep step) async {
    final entry = step.entry;
    if (entry == null) {
      final exe = step.name == d4rtStep
          ? generators.d4rtgen
          : generators.reflection;
      final version = _versions[exe] ??= (await _exec(exe, const [
        '--version',
      ], project.absolutePath)).output.trim();
      return _sha('${step.name} $version');
    }
    final tool = entry.tool == null
        ? null
        : _cache.keyOf(project.absolutePath, _toolOf(project, entry.tool!));
    return _sha(
      jsonEncode({
        'kind': entry.kind,
        'inputs': entry.inputs,
        'outputs': entry.outputs,
        'command': entry.command,
        'tool': entry.tool,
        'toolKey': tool,
        'args': entry.args,
      }),
    );
  }

  _Hashes _hashesOf(String dir, RegenerateStep step, String generator) {
    final files = _filesWith(dir, _siblingRoots(step));
    return (
      inputs: _hashFiles(dir, files, step.inputs),
      outputs: step.outputs.isEmpty ? '' : _hashFiles(dir, files, step.outputs),
      generator: generator,
    );
  }

  ProjectTool _toolOf(Project project, String name) {
    final tool = model.projectConfig(project)?.tools[name];
    if (tool == null) {
      throw StateError(
        'the tools: section of ${project.path}/buildkit.yaml declares no '
        '`$name`',
      );
    }
    return tool;
  }

  late final ToolCache _cache = ToolCache(
    p.join(model.paths.join(model.projectScope), toolCacheFolder),
  );

  Future<CompiledTool> _compile(Project project, ProjectTool tool) =>
      _cache.ensure(
        projectDir: project.absolutePath,
        projectId: project.id,
        tool: tool,
        log: (m) => sink.writeln('    [tool] $m'),
      );

  String _rel(Project project, String rel) => p.posix.normalize(
    project.path.isEmpty ? rel : '${project.path}/$rel',
  );

  /// Why [step] may not run: a `../` glob naming a folder outside the
  /// project's repository (or a project in no repository); null when none.
  String? _outsideRepository(Project project, RegenerateStep step) {
    final roots = _siblingRoots(step);
    if (roots.isEmpty) return null;
    final repository = project.repository;
    if (repository == null) {
      return '`${roots.first}` names another project, but ${project.path} '
          'is in no repository';
    }
    final repoDir = p.normalize(model.paths.join(repository));
    for (final r in roots) {
      final at = p.normalize(p.join(project.absolutePath, r));
      if (!p.isWithin(repoDir, at)) {
        return '`$r` lies outside the repository $repository: a `../` glob '
            'names a project of the same repository';
      }
    }
    return null;
  }
}

/// The folders [step]'s `../` globs lie in ([siblingBase]), relative to the
/// project: their files are hashed, snapshot and compared with the
/// project's own.
List<String> _siblingRoots(RegenerateStep step) {
  final entry = step.entry;
  if (entry == null) return const [];
  return {
    for (final g in [...entry.inputs, ...entry.outputs]) ?siblingBase(g),
  }.toList()..sort();
}

/// The files of the project at [dir] and of the sibling folders [roots]
/// (relative to it, `../...`), sorted.
List<String> _filesWith(String dir, List<String> roots) => [
  ..._files(dir),
  for (final r in roots)
    for (final f in _files(p.join(dir, r))) '$r/$f',
]..sort();

/// A project's state: per step its hashes after its last good run.
class _State {
  _State(this._steps);

  factory _State.read(String dir) {
    final f = File(p.join(dir, regenerateStateFile));
    try {
      final json = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      return _State({
        for (final e in json.entries)
          if (e.value is Map) e.key: (e.value! as Map).cast<String, Object?>(),
      });
    } on Object {
      return _State({});
    }
  }

  final Map<String, Map<String, Object?>> _steps;

  bool matches(String step, _Hashes h) {
    final s = _steps[step];
    return s != null &&
        s['inputs'] == h.inputs &&
        s['outputs'] == h.outputs &&
        s['generator'] == h.generator;
  }

  void record(String step, _Hashes h) => _steps[step] = {
    'inputs': h.inputs,
    'outputs': h.outputs,
    'generator': h.generator,
  };

  void forget(String step) => _steps.remove(step);

  void write(String dir) {
    final f = File(p.join(dir, regenerateStateFile))
      ..parent.createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_steps));
  }
}

/// Every file of a project before a generator runs, with its bytes: what it
/// changed is named and can be put back.
class _Snapshot {
  _Snapshot(this._bytes, this._folders, this._roots);

  /// The project's files and those of the sibling folders [roots] a step's
  /// `../` globs name.
  factory _Snapshot.take(String dir, [List<String> roots = const []]) {
    final files = _filesWith(dir, roots);
    return _Snapshot(
      {for (final rel in files) rel: File(p.join(dir, rel)).readAsBytesSync()},
      _foldersOfFiles(files),
      roots,
    );
  }

  final List<String> _roots;

  final Map<String, Uint8List> _bytes;

  /// The folders that existed: a folder a generator made is removed again
  /// when putting back leaves it empty.
  final Set<String> _folders;

  /// The files created, changed or removed since, sorted.
  List<String> changes(String dir) {
    final gone = _bytes.keys.toSet();
    final out = <String>{};
    for (final rel in _filesWith(dir, _roots)) {
      gone.remove(rel);
      final old = _bytes[rel];
      if (old == null ||
          !_same(old, File(p.join(dir, rel)).readAsBytesSync())) {
        out.add(rel);
      }
    }
    out.addAll(gone);
    return out.toList()..sort();
  }

  /// Puts [changed] back: removed and changed files rewritten, created ones
  /// deleted.
  void restore(String dir, List<String> changed) {
    for (final rel in changed) {
      final f = File(p.join(dir, rel));
      final old = _bytes[rel];
      if (old == null) {
        if (f.existsSync()) f.deleteSync();
        _removeMadeFolders(dir, p.posix.dirname(rel));
      } else {
        f
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(old);
      }
    }
  }

  void _removeMadeFolders(String dir, String rel) {
    var at = rel;
    while (at != '.' && at.isNotEmpty && !_folders.contains(at)) {
      final d = Directory(p.join(dir, at));
      if (!d.existsSync() || d.listSync().isNotEmpty) return;
      d.deleteSync();
      at = p.posix.dirname(at);
    }
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The folders of [files] (paths relative to a project, with `/`): the
/// folders a put-back may remove again when a generator made them.
Set<String> _foldersOfFiles(List<String> files) => {
  for (final f in files)
    for (var at = p.posix.dirname(f); at != '.'; at = p.posix.dirname(at)) at,
};

/// The files of the project at [dir], relative to it with `/`, sorted:
/// hidden folders, `.dart_tool`, `build` and `node_modules` left out.
List<String> _files(String dir) {
  final out = <String>[];
  void walk(Directory d) {
    final List<FileSystemEntity> entries;
    try {
      entries = d.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (!name.startsWith('.') && !_skippedFolders.contains(name)) walk(e);
      } else if (e is File) {
        out.add(p.split(p.relative(e.path, from: dir)).join('/'));
      }
    }
  }

  walk(Directory(dir));
  return out..sort();
}

List<Glob> _globs(List<String> patterns) => [
  for (final g in patterns) Glob(g, context: p.posix),
];

String _hashFiles(String dir, List<String> files, List<String> patterns) {
  final globs = _globs(patterns);
  final all = BytesBuilder(copy: false);
  for (final rel in files) {
    if (!globs.any((g) => g.matches(rel))) continue;
    all
      ..add(utf8.encode('$rel\u0000'))
      ..add(sha256.convert(File(p.join(dir, rel)).readAsBytesSync()).bytes);
  }
  return sha256.convert(all.takeBytes()).toString();
}

String _sha(String text) => sha256.convert(utf8.encode(text)).toString();

Future<({int exitCode, String output})> _exec(
  String executable,
  List<String> args,
  String dir,
) async {
  try {
    final r = await Process.run(
      executable,
      args,
      workingDirectory: dir,
      runInShell: Platform.isWindows,
    );
    return (exitCode: r.exitCode, output: '${r.stdout}\n${r.stderr}');
  } on ProcessException catch (e) {
    return (exitCode: 127, output: '$executable: ${e.message}');
  }
}

List<String> _tail(String output, [int n = 8]) {
  final lines = [
    for (final l in output.split('\n'))
      if (l.trim().isNotEmpty) l.trimRight(),
  ];
  return lines.length <= n ? lines : lines.sublist(lines.length - n);
}
