/// The FOM of a Tom root, loaded from its workspace model: the fleet setup
/// (`.tom/fleet.yaml`), the build-artefact kinds (`.tom/build_artefacts.yaml`)
/// and the read side the fleet commands need — which host this is, which
/// repositories a host has, and how far a clone is behind its upstream.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart' show RepoEntry, RepoKind;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import 'build_artefacts.dart';
import 'fleet.dart';

/// The file naming this host's fleet id, overriding the hostname patterns
/// (relative to the root).
const fomMachineIdFile = '.tom/machine_id';

/// How far a clone is from its upstream, as the local refs show it (no
/// fetch: as current as the last fetch).
class RepoLag {
  const RepoLag({
    required this.path,
    this.branch,
    this.upstream,
    this.ahead = 0,
    this.behind = 0,
    this.problem,
  });

  /// The repository, relative to the root.
  final String path;

  /// The checked-out branch; null when the head is detached.
  final String? branch;

  /// The upstream branch (`origin/main`); null when it has none.
  final String? upstream;

  /// Commits on the branch its upstream lacks.
  final int ahead;

  /// Commits on the upstream the branch lacks.
  final int behind;

  /// Why nothing could be measured (no clone, no upstream, git failed);
  /// null when measured.
  final String? problem;

  /// Whether the clone matches its upstream.
  bool get even => problem == null && ahead == 0 && behind == 0;
}

/// The FOM of [model]'s root.
class Fom {
  Fom._(this.model);

  /// The FOM of [model]: one instance per model, so its files are read once.
  factory Fom.load(WorkspaceModel model) => _ofModel[model] ??= Fom._(model);

  static final _ofModel = Expando<Fom>('Fom.load');

  /// The workspace model it is read from.
  final WorkspaceModel model;

  /// What reading the FOM found wrong: a fleet setup or build-artefact list
  /// that does not read (`DiscoveryProblemCode.recordInvalid`). Filled as
  /// the parts are read.
  final List<DiscoveryProblem> problems = [];

  /// `.tom/fleet.yaml` relative to the root.
  String get fleetPath => '${model.root.configFolder}/fleet.yaml';

  FleetSetup? _fleet;
  bool _fleetRead = false;

  /// The fleet setup, read into the generated `FleetFile`; null when the
  /// root has none, or when it does not read ([problems] says why).
  FleetSetup? get fleet {
    if (_fleetRead) return _fleet;
    _fleetRead = true;
    final file = File(model.paths.join(fleetPath));
    if (!file.existsSync()) return null;
    try {
      return _fleet = FleetSetup.parse(file.readAsStringSync());
    } on FormatException catch (e) {
      // A YamlException is a FormatException too.
      problems.add(
        DiscoveryProblem(
          DiscoveryProblemCode.recordInvalid,
          fleetPath,
          e.message,
        ),
      );
    }
    return null;
  }

  BuildArtefacts? _artefacts;

  /// The build-artefact kinds in force: the root's
  /// `.tom/build_artefacts.yaml` read into the generated
  /// `BuildArtefactsFile`, else [BuildArtefacts.builtIn] (also when the file
  /// does not read: [problems] says why).
  BuildArtefacts get buildArtefacts => _artefacts ??= _loadArtefacts();

  BuildArtefacts _loadArtefacts() {
    try {
      return BuildArtefacts.load(model.root.path);
    } on BuildArtefactsException catch (e) {
      problems.add(
        DiscoveryProblem(
          DiscoveryProblemCode.recordInvalid,
          BuildArtefacts.fileName,
          e.problem,
        ),
      );
      return BuildArtefacts.builtIn;
    }
  }

  /// This host's fleet id: `.tom/machine_id` when present, else the first
  /// host of [fleet] whose `hostnames` globs match [hostname] (default this
  /// machine's short name, lower case); null when none does.
  String? hostId({String? hostname}) {
    final override = File(model.paths.join(fomMachineIdFile));
    if (override.existsSync()) {
      final id = override.readAsStringSync().trim();
      if (id.isNotEmpty) return id;
    }
    final name = (hostname ?? Platform.localHostname.split('.').first)
        .toLowerCase();
    for (final h in fleet?.hosts ?? const <FleetHost>[]) {
      if (h.hostnames.any((g) => _glob(g.toLowerCase()).hasMatch(name))) {
        return h.id;
      }
    }
    return null;
  }

  /// The `repos.yaml` entries host [id] clones: every entry without a
  /// `hosts:` list, and those whose list names [id] (an empty list is
  /// on-demand only, never counted). An entry below a workspace folder
  /// counts only when that workspace counts for [id] too. In the order of
  /// [WorkspaceModel.entries].
  List<RepoEntry> repositoriesOf(String id) {
    bool counts(RepoEntry e) => e.hosts == null || e.hosts!.contains(id);
    final workspaces = {
      for (final e in model.entries)
        if (e.kind == RepoKind.workspace) e.path: counts(e),
    };
    bool inCountedWorkspace(RepoEntry e) {
      for (final MapEntry(key: w, value: ok) in workspaces.entries) {
        if (e.path != w && e.path.startsWith('$w/') && !ok) return false;
      }
      return true;
    }

    return [
      for (final e in model.entries)
        if (counts(e) && inCountedWorkspace(e)) e,
    ];
  }

  /// How far the clone of repository [path] (relative to the root; `''` the
  /// root) is from its upstream on this host, from the local refs (run `git
  /// fetch` first for a current answer). Never throws.
  RepoLag lagOf(String path) {
    final dir = model.paths.join(path);
    if (FileSystemEntity.typeSync(p.join(dir, '.git')) ==
        FileSystemEntityType.notFound) {
      return RepoLag(path: path, problem: 'not cloned on this host');
    }
    String? git(List<String> args) {
      try {
        final r = Process.runSync('git', ['-C', dir, ...args]);
        return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
      } on ProcessException {
        return null;
      }
    }

    final branch = git(['symbolic-ref', '--quiet', '--short', 'HEAD']);
    final upstream = git([
      'rev-parse',
      '--abbrev-ref',
      '--symbolic-full-name',
      '@{upstream}',
    ]);
    if (upstream == null || upstream.isEmpty) {
      return RepoLag(
        path: path,
        branch: branch,
        problem: branch == null ? 'detached head' : 'no upstream',
      );
    }
    final counts = git([
      'rev-list',
      '--left-right',
      '--count',
      'HEAD...@{upstream}',
    ]);
    final parts = counts?.split(RegExp(r'\s+'));
    if (parts == null || parts.length != 2) {
      return RepoLag(
        path: path,
        branch: branch,
        upstream: upstream,
        problem: 'git rev-list failed',
      );
    }
    return RepoLag(
      path: path,
      branch: branch,
      upstream: upstream,
      ahead: int.parse(parts[0]),
      behind: int.parse(parts[1]),
    );
  }

  /// [lagOf] for every repository host [id] has that is cloned on this
  /// host, by path.
  Map<String, RepoLag> lagsOf(String id) => {
    for (final e in repositoriesOf(id))
      if (Directory(model.paths.join(e.path)).existsSync())
        e.path: lagOf(e.path),
  };

  /// [pattern] (a shell glob: `*`, `?`, `[...]`, `[!...]`) as a regular
  /// expression over the whole name, as Python's `fnmatchcase`.
  static RegExp _glob(String pattern) {
    final re = StringBuffer('^');
    for (var i = 0; i < pattern.length; i++) {
      final c = pattern[i];
      if (c == '*') {
        re.write('.*');
      } else if (c == '?') {
        re.write('.');
      } else if (c == '[') {
        final end = pattern.indexOf(']', i + 1);
        if (end < 0) {
          re.write(r'\[');
        } else {
          var set = pattern.substring(i + 1, end);
          if (set.startsWith('!')) set = '^${set.substring(1)}';
          re.write('[${set.replaceAll(r'\', r'\\')}]');
          i = end;
        }
      } else {
        re.write(RegExp.escape(c));
      }
    }
    re.write(r'$');
    return RegExp(re.toString());
  }
}
