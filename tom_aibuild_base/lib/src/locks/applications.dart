/// Which packages track their `pubspec.lock`: application packages do,
/// libraries keep it ignored. An
/// application's lock is the record of the dependency set it was built and
/// tested against; a library's lock means nothing to its consumers. Every
/// repository ignores `pubspec.lock` (the `dart create` boilerplate), so an
/// application re-includes its own lock with an anchored `!/pubspec.lock`
/// in its package `.gitignore` (a lock in a nested `test/` or `example/`
/// package below it stays ignored).
///
/// Which packages are applications is derived, so the set stays right as
/// packages are added: a package whose `pubspec.yaml` is tracked and that
/// has a tracked `bin/*.dart` (a CLI or server) or is a Flutter app (`sdk:
/// flutter` and a tracked `lib/main.dart`). Excluded: `zom_` fixtures,
/// templates, packages inside a `test/` or `example/` folder (or named
/// `example`), and the forks under `tom_ai/xternal` (they keep their
/// upstream's rules).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show RepoSet, isSkippedFolderName;

/// Folder names that make a package below them a fixture or an example.
const lockExcludedFolders = {
  'test',
  'example',
  'examples',
  'fixture',
  'fixtures',
  'testdata',
  'test_data',
};

/// The line `:locks --apply` writes above the re-include.
const lockReincludeMarker =
    '# Application package: its pubspec.lock is tracked (al_the_bear '
    'tom_app_locks, todo oqa2).';

/// Libraries with a convenience executable: not applications. Matched by
/// the package's `name:`, never by path; each entry gives its reason, which
/// `:locks --check` prints, so an exception stays visible. A package belongs
/// here only when most of its users depend on it as a library.
const libraryWithExecutable = {
  'tom_build_base':
      'the library most Tom tools depend on; bin/tom_attention.dart is a '
      'convenience CLI',
  'tom_webwork_testkit':
      'Webwork\'s test fixtures and coverage carriers, a dev dependency of '
      'thirteen packages; bin/webwork_coverage.dart runs the coverage as a '
      'process for tom_webwork_core\'s tests',
};

final _flutterSdk = RegExp(
  r'^\s*flutter:\s*\n\s*sdk:\s*flutter\s*$',
  multiLine: true,
);
final _pubspecName = RegExp(
  '''^name:\\s*['"]?([A-Za-z0-9_]+)''',
  multiLine: true,
);

/// Whether the root-relative path [rel] (with `/`) lies where no package
/// counts as an application: a `zom_` fixture, a template, a test or
/// example folder.
bool isLockExcludedPath(String rel) {
  for (final part in rel.split('/')) {
    if (part.startsWith('zom_')) return true;
    if (part == 'template' ||
        part == 'templates' ||
        part.endsWith('_template')) {
      return true;
    }
    if (lockExcludedFolders.contains(part)) return true;
  }
  return false;
}

/// Whether the root-relative path [rel] lies in a fork that keeps its
/// upstream's rules.
bool isXternalFork(String rel) => '/$rel/'.contains('/tom_ai/xternal/');

/// Whether a pubspec declares the Flutter SDK.
bool isFlutterPubspec(String pubspecText) => _flutterSdk.hasMatch(pubspecText);

/// The package name of a pubspec, or null.
String? pubspecName(String pubspecText) =>
    _pubspecName.firstMatch(pubspecText)?.group(1);

/// An application package of a repository.
class ApplicationPackage {
  const ApplicationPackage({
    required this.repository,
    required this.path,
    required this.name,
    required this.isFlutter,
  });

  /// The repository's folder, absolute.
  final String repository;

  /// Relative to [repository], with `/` (`''` the repository itself).
  final String path;
  final String name;
  final bool isFlutter;

  /// The package folder, absolute.
  String get directory =>
      path.isEmpty ? repository : p.joinAll([repository, ...path.split('/')]);

  /// The lock, relative to [repository].
  String get lockPath => path.isEmpty ? 'pubspec.lock' : '$path/pubspec.lock';

  /// The pub tool that resolves it.
  String get tool => isFlutter ? 'flutter' : 'dart';
}

/// A library with a convenience executable, left out of the applications.
typedef SkippedLibrary = ({String path, String name, String reason});

/// The tracked files of the repository at [repository], relative to it.
Set<String> trackedFiles(String repository) {
  final r = Process.runSync('git', [
    '-C',
    repository,
    'ls-files',
    '-z',
  ], stdoutEncoding: const SystemEncoding());
  if (r.exitCode != 0) return const {};
  return {
    for (final f in '${r.stdout}'.split('\x00'))
      if (f.isNotEmpty) f,
  };
}

/// The application packages of the repository at [repository] (with its
/// [tracked] files; read from git when not given). [rootRelative] is the
/// repository's path relative to the Tom root (the exclusions read it).
/// A package of [libraryWithExecutable] is not answered; it is added to
/// [skipped] when given.
List<ApplicationPackage> applicationsOf(
  String repository, {
  required String rootRelative,
  Set<String>? tracked,
  List<SkippedLibrary>? skipped,
}) {
  final files = tracked ?? trackedFiles(repository);
  final out = <ApplicationPackage>[];
  final pubspecs = [
    for (final f in files)
      if (f == 'pubspec.yaml' || f.endsWith('/pubspec.yaml')) f,
  ]..sort();
  for (final f in pubspecs) {
    final pkg = f == 'pubspec.yaml' ? '' : f.substring(0, f.length - 13);
    final rel = [
      if (rootRelative.isNotEmpty) rootRelative,
      if (pkg.isNotEmpty) pkg,
    ].join('/');
    if (isLockExcludedPath(rel)) continue;
    final prefix = pkg.isEmpty ? '' : '$pkg/';
    final hasBin = files.any(
      (x) =>
          x.startsWith('${prefix}bin/') &&
          x.endsWith('.dart') &&
          !x.substring(prefix.length + 4).contains('/'),
    );
    final String text;
    try {
      text = File(p.joinAll([repository, ...f.split('/')])).readAsStringSync();
    } on FileSystemException {
      continue;
    }
    final flutter = isFlutterPubspec(text);
    final flutterApp = flutter && files.contains('${prefix}lib/main.dart');
    if (!hasBin && !flutterApp) continue;
    final name = pubspecName(text) ?? '';
    final reason = libraryWithExecutable[name];
    if (reason != null) {
      skipped?.add((path: pkg, name: name, reason: reason));
      continue;
    }
    out.add(
      ApplicationPackage(
        repository: repository,
        path: pkg,
        name: name,
        isFlutter: flutter,
      ),
    );
  }
  return out;
}

/// The packages of the repository at [repository] whose `pubspec.lock` is
/// tracked although [applicationsOf] leaves them out: one in an example
/// folder (`example/`, `examples/`, or a package named `example`) that
/// tracks its lock, and, when [fork] (a fork keeps its upstream's rules),
/// every package that tracks its lock. The lock safety net commits their
/// modified locks as it does an application's (the dirty work's usual rules,
/// rule 2). `zom_` fixtures, templates and test folders stay out.
List<ApplicationPackage> trackedLockPackagesOf(
  String repository, {
  required String rootRelative,
  Set<String>? tracked,
  bool fork = false,
}) {
  final files = tracked ?? trackedFiles(repository);
  final out = <ApplicationPackage>[];
  final locks = [
    for (final f in files)
      if (f == 'pubspec.lock' || f.endsWith('/pubspec.lock')) f,
  ]..sort();
  for (final lock in locks) {
    final pkg = lock == 'pubspec.lock'
        ? ''
        : lock.substring(0, lock.length - 13);
    final spec = pkg.isEmpty ? 'pubspec.yaml' : '$pkg/pubspec.yaml';
    if (!files.contains(spec)) continue;
    final parts = pkg.split('/');
    final example = parts.any((x) => x == 'example' || x == 'examples');
    if (!fork && !example) continue;
    final rel = [
      if (rootRelative.isNotEmpty) rootRelative,
      if (pkg.isNotEmpty) pkg,
    ].join('/');
    final relParts = rel.split('/');
    if (relParts.any(
      (x) =>
          x.startsWith('zom_') ||
          x == 'template' ||
          x == 'templates' ||
          x.endsWith('_template') ||
          x == 'test' ||
          x == 'fixture' ||
          x == 'fixtures' ||
          x == 'testdata' ||
          x == 'test_data',
    )) {
      continue;
    }
    final String text;
    try {
      text = File(
        p.joinAll([repository, ...spec.split('/')]),
      ).readAsStringSync();
    } on FileSystemException {
      continue;
    }
    out.add(
      ApplicationPackage(
        repository: repository,
        path: pkg,
        name: pubspecName(text) ?? '',
        isFlutter: isFlutterPubspec(text),
      ),
    );
  }
  out.sort((a, b) => a.path.compareTo(b.path));
  return out;
}

/// Whether git ignores [path] (relative to [repository]).
bool isIgnored(String repository, String path) =>
    Process.runSync('git', [
      '-C',
      repository,
      'check-ignore',
      '-q',
      path,
    ]).exitCode ==
    0;

/// Folder names a lock walk never enters.
const lockWalkSkippedFolders = {
  '.git',
  '.dart_tool',
  'build',
  'node_modules',
  'ztmp',
  '.symlinks',
};

/// Every package below [root] that has a lock (a folder with a
/// `pubspec.yaml` and a `pubspec.lock`), and the orphan locks (a
/// `pubspec.lock` with no `pubspec.yaml` beside it: no package, nothing
/// `pub upgrade` can act on; the deliberately frozen diagnostic fixtures).
/// A folder holding `tom_skip.yaml` is skipped with everything below it.
/// Both lists are absolute and sorted.
({List<String> packages, List<String> orphans}) walkLocks(String root) {
  final packages = <String>[];
  final orphans = <String>[];
  _walkPackageFolders(root, (dir, names) {
    if (names.contains('pubspec.lock')) {
      (names.contains('pubspec.yaml') ? packages : orphans).add(dir);
    }
  });
  return (packages: packages..sort(), orphans: orphans..sort());
}

/// Every package below [root], [root] included (a folder with a
/// `pubspec.yaml`, with or without a lock), absolute and sorted; the same
/// folders skipped as [walkLocks] skips.
List<String> walkPackages(String root) {
  final packages = <String>[];
  _walkPackageFolders(root, (dir, names) {
    if (names.contains('pubspec.yaml')) packages.add(dir);
  });
  return packages..sort();
}

/// Calls [visit] with every folder below [root] (and [root]) and the names
/// it holds; a folder holding `tom_skip.yaml` is skipped with everything
/// below it, and so are [lockWalkSkippedFolders], skipped folder names and
/// the repository set's skipped folders.
void _walkPackageFolders(
  String root,
  void Function(String dir, Set<String> names) visit,
) {
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    final names = {for (final e in entries) p.basename(e.path)};
    if (names.contains('tom_skip.yaml')) return;
    visit(dir.path, names);
    for (final e in entries) {
      if (e is! Directory) continue;
      final name = p.basename(e.path);
      if (lockWalkSkippedFolders.contains(name) ||
          isSkippedFolderName(name) ||
          RepoSet.skippedFolders.contains(name)) {
        continue;
      }
      walk(e);
    }
  }

  walk(Directory(root));
}
