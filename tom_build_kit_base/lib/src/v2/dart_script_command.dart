/// The `dart` command line that runs a Dart script or package executable.
library;

/// The command that runs [target] with [args]: a Dart file (`*.dart`) as
/// `dart <file>`, anything else — a package executable (`pkg:exe`), or
/// nothing for the package's own — as `dart run`.
///
/// **Never `dart run <file>`:** `dart run` reads an argument holding `@` as
/// `package@version`, so a file in a worktree whose folder holds `@`
/// (`tom_basics@api_migration`, a release worktree `<clone>@release-1.2.0`)
/// fails with "Not a valid package name". `dart <file>` takes the path as it
/// is.
List<String> dartScriptCommand(
  String? target, [
  List<String> args = const [],
]) => target != null && target.endsWith('.dart')
    ? ['dart', target, ...args]
    : ['dart', 'run', ?target, ...args];
