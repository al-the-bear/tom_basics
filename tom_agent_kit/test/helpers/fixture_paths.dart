/// Paths of the skills' fixture fleets as bash and git read them.
///
/// The fixtures are built by `.claude/skills/_lib/fixtures/make_fixture_repos.sh`
/// under bash. On Windows a native path (`C:\Users\...`) handed to Git Bash
/// loses its backslashes, and a backslash in a git configuration value is an
/// escape; both read the forward-slash form (`C:/Users/...`). On macOS and
/// Linux it is the path itself.
library;

import 'dart:io';

/// [path] with forward slashes: what bash and a git configuration value read.
String fixturePath(String path) =>
    Platform.isWindows ? path.replaceAll(r'\', '/') : path;

/// The bash the fixture scripts run under: `TOM_BASH` when set; on Windows
/// Git Bash (the `bin/bash.exe` of the Git for Windows that `git` on PATH
/// belongs to, else its standard place), never `System32\bash.exe` (WSL),
/// which Windows' process search finds before PATH and which cannot read a
/// `C:/` path; elsewhere `bash`.
final String fixtureBash = () {
  final given = Platform.environment['TOM_BASH'];
  if (given != null && given.isNotEmpty) return given;
  if (!Platform.isWindows) return 'bash';
  final where = Process.runSync('where', ['git']);
  for (final line in '${where.stdout}'.split(RegExp(r'\r?\n'))) {
    final git = line.trim();
    if (git.isEmpty) continue;
    // <git>\cmd\git.exe or <git>\mingw64\bin\git.exe -> <git>\bin\bash.exe
    var dir = File(git).parent;
    for (var i = 0; i < 3; i++) {
      final bash = File('${dir.path}\\bin\\bash.exe');
      if (bash.existsSync()) return bash.path;
      dir = dir.parent;
    }
  }
  const standard = r'C:\Program Files\Git\bin\bash.exe';
  return File(standard).existsSync() ? standard : 'bash';
}();
