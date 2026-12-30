/// The rules for pull and reconcile (the root's `repo_skills.md` § 2.4) as
/// the `:skill-*` commands apply them per repository: the host's role (the
/// driver, where the run is started, or a peer), the build artefacts of a
/// repository in that role (rule 7: tom_aibuild_base [BuildArtefacts], read
/// from the Tom root's `.tom/build_artefacts.yaml`), and the target
/// revisions a fleet run records on the driver (rule 3).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

/// The role of the host a `:skill-*` command runs on in a fleet run.
enum SkillRole {
  /// Where the run is started: its committed state is the target; its
  /// uncommitted work is left as it is.
  driver,

  /// Any other host: it takes the target; its build artefacts are put back.
  peer,
}

/// The role named by `--role`, else by `TOM_FR_ROLE` in [environment];
/// [SkillRole.driver] when neither names one. Null for a value that is no
/// role.
SkillRole? skillRoleOf(String? option, Map<String, String> environment) {
  final v = (option ?? environment['TOM_FR_ROLE'] ?? '').trim();
  if (v.isEmpty) return SkillRole.driver;
  return SkillRole.values.where((r) => r.name == v).firstOrNull;
}

/// The build artefacts of one repository in one role.
class SkillArtefacts {
  SkillArtefacts(
    this.kinds, {
    required this.peer,
    required this.fork,
    required this.applicationLocks,
  });

  /// The repository at [abs] ([rootRelative] to the Tom root; a fork when
  /// [fork]) with [kinds], for [role].
  factory SkillArtefacts.of(
    BuildArtefacts kinds,
    String abs, {
    required String rootRelative,
    required SkillRole role,
    required bool fork,
  }) => SkillArtefacts(
    kinds,
    peer: role == SkillRole.peer,
    fork: fork,
    applicationLocks: {
      for (final a in applicationsOf(abs, rootRelative: rootRelative))
        a.lockPath,
    },
  );

  final BuildArtefacts kinds;
  final bool peer;
  final bool fork;

  /// The locks of the repository's application packages (the lock policy's
  /// derivation); every other `pubspec.lock` is a library's.
  final Set<String> applicationLocks;

  /// The kind of the repository-relative [path], or null for a real change.
  BuildArtefactKind? kindOf(String path) {
    final normal = path.replaceAll(r'\', '/');
    final lock = normal == 'pubspec.lock' || normal.endsWith('/pubspec.lock');
    return kinds.kindOf(
      normal,
      peer: peer,
      fork: fork,
      library: lock && !applicationLocks.contains(normal),
    );
  }

  /// Whether [path] is a build artefact here.
  bool isArtefact(String path) => kindOf(path) != null;
}

/// The target revisions of a fleet run (`--targets <file>`): one
/// `<repository path> TAB <commit>` per line, the path relative to the root
/// (`.` the root itself), recorded on the driver when the run starts.
class SkillTargets {
  SkillTargets(this.commits, {this.file});

  /// Path (relative to the root, `.` the root) to commit.
  final Map<String, String> commits;

  /// The file they were read from.
  final String? file;

  /// Reads [file]. Throws [FormatException] naming the bad line.
  factory SkillTargets.read(String file) {
    final commits = <String, String>{};
    for (final (i, line) in File(file).readAsLinesSync().indexed) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final parts = line.split('\t');
      final rel = parts.first.trim();
      final sha = parts.length == 2 ? parts[1].trim() : '';
      if (parts.length != 2 ||
          rel.isEmpty ||
          !RegExp(r'^[0-9a-fA-F]{7,64}$').hasMatch(sha)) {
        throw FormatException(
          '$file line ${i + 1}: expected `<repository path> TAB <commit>`, '
          'got "$line"',
        );
      }
      commits[_normal(rel)] = sha;
    }
    return SkillTargets(commits, file: file);
  }

  /// The target commit of the repository at [rel] (`''` or `.` the root).
  String? of(String rel) => commits[_normal(rel)];

  static String _normal(String rel) {
    final r = p.posix.normalize(rel.replaceAll(r'\', '/'));
    return r.isEmpty ? '.' : r;
  }
}
