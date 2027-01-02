/// What the commands of the area `misc` share beyond the area `code`'s
/// executor base ([SkillCodeExecutor]): the command line read as the
/// skills read it (positionals, values, repeated options), the platform
/// directory of `tom_binaries`, bash's `read` with a tab `IFS`, a sink that
/// drops what it is given (`>/dev/null 2>&1`) and the local time stamp the
/// skills write (`date +%Y-%m-%dT%H:%M%z` with a colon in the offset).
library;

import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../code/code_commands.dart';
import '../code/skill_log.dart';

/// The base of the area's executors: the area `code`'s preamble (the fleet
/// setup, the test-tree guard, the steps) with the reads of this area.
abstract class MiscSkillExecutor extends SkillCodeExecutor {
  MiscSkillExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.skillsLib,
    super.locksRunner,
    this.workingDirectory,
  });

  /// The folder the skill was started in (`$PWD`); default the process's.
  final String? workingDirectory;

  /// `$PWD`.
  String get cwd => workingDirectory ?? Directory.current.path;

  /// The positionals written after the command.
  List<String> positionals(CliArgs args) =>
      args.commandArgs[command]?.positionalArgs ?? const [];

  /// The value of option [name] ('' and absent: null); the last one of a
  /// repeated option.
  String? value(CliArgs args, String name) =>
      miscValue(args.optionsFor(command)[name]);

  /// Every value of the repeatable option [name], in order.
  List<String> values(CliArgs args, String name) =>
      miscValues(args.optionsFor(command)[name]);

  /// Whether flag [name] is given.
  bool flag(CliArgs args, String name) =>
      args.optionsFor(command)[name] == true;

  /// The `--quiet` of the run.
  bool quietOf(CliArgs args) => flag(args, 'quiet');
}

/// An option's value as the skills take it: a string, the last of a list;
/// null for none, `true` (given without a value) or ''.
String? miscValue(Object? v) => switch (v) {
  final List<dynamic> l when l.isNotEmpty => '${l.last}',
  final String s when s.isNotEmpty => s,
  _ => null,
};

/// Every value of a repeatable option, in order.
List<String> miscValues(Object? v) => switch (v) {
  final List<dynamic> l => [for (final x in l) '$x'],
  final String s => [s],
  _ => const [],
};

/// The [ToolResult] of exit [code] of the command [command].
ToolResult miscExit(int code, String command) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(':$command: exit $code', exitCode: code);

/// A sink that drops everything (`>/dev/null 2>&1`).
class MiscNullSink implements StringSink {
  @override
  void write(Object? obj) {}
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {}
  @override
  void writeCharCode(int charCode) {}
  @override
  void writeln([Object? obj = '']) {}
}

/// A log of [log]'s dry run and quiet that writes nowhere.
SkillLog miscSilentLog(SkillLog log) => SkillLog(
  out: MiscNullSink(),
  err: MiscNullSink(),
  dryRun: log.dryRun,
  quiet: log.quiet,
);

/// The platform folder of `tom_binaries/tom/` and the setup tool's file
/// name on it (the scripts' `uname -s`-`uname -m` case): `darwin-arm64` /
/// `wssetup`, `linux-x64` / `wssetup`, `win32-x64` / `wssetup.exe`; null
/// elsewhere.
({String platform, String exe})? miscWssetupPlatform([Abi? abi]) =>
    switch (abi ?? Abi.current()) {
      Abi.macosArm64 => (platform: 'darwin-arm64', exe: 'wssetup'),
      Abi.linuxX64 => (platform: 'linux-x64', exe: 'wssetup'),
      Abi.windowsX64 => (platform: 'win32-x64', exe: 'wssetup.exe'),
      _ => null,
    };

/// `tom_setup_workspace --this-host`'s platform: darwin-arm64, darwin-x64,
/// linux-x64, linux-arm64, win32-x64, '' elsewhere.
String miscThisHostPlatform([Abi? abi]) => switch (abi ?? Abi.current()) {
  Abi.macosArm64 => 'darwin-arm64',
  Abi.macosX64 => 'darwin-x64',
  Abi.linuxX64 => 'linux-x64',
  Abi.linuxArm64 => 'linux-arm64',
  Abi.windowsX64 || Abi.windowsArm64 || Abi.windowsIA32 => 'win32-x64',
  _ => '',
};

/// bash's `IFS=$'\t' read -r v1 ... vN <<<"$line"`: tabs are whitespace to
/// `read`, so runs of them separate one field and leading and trailing
/// ones go; the last variable takes the rest of the line. Answers [n]
/// fields ('' for the ones the line does not fill).
List<String> miscReadTabs(String line, int n) {
  var rest = line.replaceAll(RegExp(r'^\t+|\t+$'), '');
  final out = <String>[];
  for (var i = 0; i < n; i++) {
    if (i == n - 1) {
      out.add(rest);
      rest = '';
      continue;
    }
    final m = RegExp(r'\t+').firstMatch(rest);
    if (m == null) {
      out.add(rest);
      rest = '';
    } else {
      out.add(rest.substring(0, m.start));
      rest = rest.substring(m.end);
    }
  }
  return out;
}

/// `date +%Y-%m-%dT%H:%M%z`, its offset written `+HH:MM`.
String miscLocalMinute([DateTime? at]) {
  final t = at ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final off = t.timeZoneOffset;
  final sign = off.isNegative ? '-' : '+';
  final m = off.inMinutes.abs();
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}'
      'T${two(t.hour)}:${two(t.minute)}$sign${two(m ~/ 60)}:${two(m % 60)}';
}

/// `date +%Y%m%d%H%M%S`.
String miscStamp([DateTime? at]) {
  final t = at ?? DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

/// `cd "$(dirname X)" && pwd -P` joined with `basename X`: [path] with its
/// folder resolved (the folder must exist).
String miscPhysical(String path) {
  final abs = p.normalize(p.absolute(path));
  return p.join(
    Directory(p.dirname(abs)).resolveSymbolicLinksSync(),
    p.basename(abs),
  );
}

/// Whether anything is at [path] (a dangling link counts).
bool miscExists(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) !=
    FileSystemEntityType.notFound;

/// `[[ -n "$(ls -A <dir>)" ]]` for a folder.
bool miscNonEmptyDir(String dir) {
  try {
    return Directory(dir).listSync().isNotEmpty;
  } on FileSystemException {
    return false;
  }
}
