/// The facade D4rt scripts work with (`package:tom_aibuild_base/scripting.dart`):
/// a few plain classes made for compact scripting, implemented on the
/// workspace model, the check runner's snapshot and its findings, and
/// bridged into the interpreter (`buildkit :d4rtgen`). Not read-only: a step
/// script writes files and runs tools through it.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../check/markdown.dart';
import '../check/rule.dart';
import '../check/snapshot.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../model/workspace_model.dart';

/// A project as a script sees it.
class ScriptProject {
  ScriptProject({
    required this.id,
    required this.name,
    required this.path,
    required this.folder,
    this.language = '',
    this.primaryNature = '',
    this.natures = const [],
    this.version,
    this.description,
    this.repository,
  });

  /// The model's [project].
  factory ScriptProject.of(Project project) => ScriptProject(
    id: project.id,
    name: project.name,
    path: project.path,
    folder: project.absolutePath,
    language: project.language,
    primaryNature: project.primaryNature,
    natures: project.natures,
    version: project.version,
    description: project.description,
    repository: project.repository,
  );

  final String id;
  final String name;

  /// Relative to the Tom root, with `/`.
  final String path;

  /// Absolute.
  final String folder;
  final String language;
  final String primaryNature;
  final List<String> natures;
  final String? version;
  final String? description;

  /// The repository it is in, relative to the Tom root.
  final String? repository;

  bool hasNature(String nature) => natures.contains(nature);

  @override
  String toString() => '$id ($path)';
}

/// The workspace as a script sees it: the projects of the model, found by
/// id or path.
class ScriptWorkspace {
  ScriptWorkspace({
    required this.root,
    required this.folder,
    required this.projects,
  });

  /// The model's workspace folder with its projects.
  factory ScriptWorkspace.of(WorkspaceModel model) => ScriptWorkspace(
    root: model.root.path,
    folder: model.paths.join(model.projectScope),
    projects: [for (final project in model.projects) ScriptProject.of(project)],
  );

  /// The Tom root, absolute.
  final String root;

  /// The workspace folder, absolute.
  final String folder;
  final List<ScriptProject> projects;

  ScriptProject? project(String idOrPath) {
    for (final pr in projects) {
      if (pr.id == idOrPath || pr.path == idOrPath || pr.name == idOrPath) {
        return pr;
      }
    }
    return null;
  }

  List<ScriptProject> withNature(String nature) => [
    for (final pr in projects)
      if (pr.hasNature(nature)) pr,
  ];
}

/// What a rule script's `void check(CheckContext c)` gets: its scope's files
/// (read once per batch, shared with every other rule of the batch), its
/// parameters, and where its findings go. Paths are relative to the scope.
class CheckContext {
  CheckContext(this._scope, this._snapshot, this.parameters, {this.project});

  final RuleScope _scope;
  final ScopeSnapshot _snapshot;

  /// The rule's effective parameters.
  final Map<String, Object?> parameters;

  /// The project of a project rule; null for a repository or workspace rule.
  final ScriptProject? project;

  final List<RuleFinding> _findings = [];

  /// The scope's path relative to the Tom root (`''` the workspace).
  String get scope => _scope.path;

  /// The scope's folder, absolute.
  String get folder => _snapshot.absolute(_scope.path);

  String _rooted(String rel) =>
      _scope.path.isEmpty ? rel : '${_scope.path}/$rel';

  String _scoped(String rooted) =>
      _scope.path.isEmpty ? rooted : rooted.substring(_scope.path.length + 1);

  /// The scope's files matching [glob], relative to the scope, sorted.
  List<String> files([String glob = '**']) => [
    for (final f in _snapshot.glob(glob)) _scoped(f),
  ];

  /// Whether [path] (relative to the scope) is a file of the scope.
  bool exists(String path) => _snapshot.text(_rooted(path)) != null;

  /// The text of [path], or null when there is none.
  String? text(String path) => _snapshot.text(_rooted(path));

  /// The lines of [path] (empty when there is none).
  List<String> lines(String path) => text(path)?.split('\n') ?? const [];

  /// The YAML of [path] as plain values, or null.
  Object? yaml(String path) => _snapshot.yaml(_rooted(path));

  /// The text of [path] under the Markdown heading [heading] (its exact
  /// line, e.g. `## Repository tooling`) up to the next heading of the same
  /// or a higher level; null when the heading is not there.
  String? section(String path, String heading) {
    final all = lines(path);
    final start = all.indexWhere((l) => l.trimRight() == heading);
    if (start < 0) return null;
    final level = heading.indexOf(' ');
    final out = <String>[];
    for (final line in all.skip(start + 1)) {
      final hashes = RegExp(r'^(#+) ').firstMatch(line)?.group(1)?.length;
      if (hashes != null && hashes <= level) break;
      out.add(line);
    }
    return out.join('\n');
  }

  /// The headings, links and fenced code blocks of the Markdown file
  /// [path], parsed once per batch and shared with the batch's other rules;
  /// null when there is no such file.
  MarkdownOutline? markdown(String path) => _snapshot.markdown(_rooted(path));

  /// The 1-based line of [path] that holds [needle], or null.
  int? lineOf(String path, String needle) {
    final i = lines(path).indexWhere((l) => l.contains(needle));
    return i < 0 ? null : i + 1;
  }

  /// Reports a finding; [file] is relative to the scope.
  void finding(
    String code,
    String message, {
    String? file,
    int? line,
    String? evidence,
  }) => _findings.add(
    RuleFinding(
      code,
      message,
      file: file == null ? null : _rooted(file),
      line: line,
      evidence: evidence,
    ),
  );

  int get findingCount => _findings.length;

  /// The findings reported so far (the host's side).
  List<RuleFinding> takeFindings() => List.of(_findings);
}

/// What an eval callback (a condition in a build file) sees: the project it
/// is evaluated for, the environment, whether a tool is on the PATH, whether
/// a file exists, whether a command succeeds.
class EvalContext {
  EvalContext({required this.folder, this.project, Map<String, String>? env})
    : env = env ?? Platform.environment;

  /// The folder relative paths are read from, absolute.
  final String folder;
  final ScriptProject? project;
  final Map<String, String> env;

  /// Whether [name] is an executable on the PATH.
  bool tool(String name) => _onPath(name, env);

  /// Whether [path] (relative to [folder], or absolute) exists.
  bool exists(String path) {
    final abs = p.isAbsolute(path) ? path : p.join(folder, path);
    return FileSystemEntity.typeSync(abs) != FileSystemEntityType.notFound;
  }

  /// Whether [command] with [args] exits 0, run in [folder] with [env]
  /// (a readiness check: `succeeds('docker', ['exec', 'db', 'pg_isready'])`);
  /// false when it cannot start.
  bool succeeds(String command, [List<String> args = const []]) {
    try {
      return Process.runSync(
            command,
            args,
            workingDirectory: folder,
            environment: env,
            runInShell: Platform.isWindows,
          ).exitCode ==
          0;
    } on ProcessException {
      return false;
    }
  }
}

/// What a step script's `Future<void> step(StepContext c)` gets: the
/// workspace, its arguments, a log, and the generic tools. Files and
/// processes beyond these come from DCli.
class StepContext {
  StepContext({
    required this.workspace,
    required this.folder,
    this.args = const [],
    StringSink? output,
  }) : _output = output ?? stdout;

  final ScriptWorkspace workspace;

  /// The folder the step runs in, absolute.
  final String folder;

  /// The arguments after the script's path.
  final List<String> args;
  final StringSink _output;

  /// Writes a line to the run's output.
  void log(String message) => _output.writeln(message);

  /// Writes [text] to [path] (relative to [folder], or absolute), creating
  /// its folder; answers whether the file changed.
  bool write(String path, String text) {
    final file = File(p.isAbsolute(path) ? path : p.join(folder, path));
    if (file.existsSync() && file.readAsStringSync() == text) return false;
    file
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    return true;
  }

  /// Runs a tool of the workspace (`buildkit`, `testkit`, ...) with [args]
  /// in [folder], its output passed through; answers its exit code.
  Future<int> tool(String name, List<String> args) async {
    final process = await Process.start(
      name,
      args,
      workingDirectory: folder,
      runInShell: Platform.isWindows,
    );
    process.stdout.listen((b) => _output.write(String.fromCharCodes(b)));
    process.stderr.listen((b) => _output.write(String.fromCharCodes(b)));
    return process.exitCode;
  }
}

bool _onPath(String name, Map<String, String> env) {
  final sep = Platform.isWindows ? ';' : ':';
  final exts = Platform.isWindows ? ['.exe', '.bat', '.cmd', ''] : [''];
  for (final dir in (env['PATH'] ?? '').split(sep)) {
    if (dir.isEmpty) continue;
    for (final ext in exts) {
      if (File(p.join(dir, '$name$ext')).existsSync()) return true;
    }
  }
  return false;
}
