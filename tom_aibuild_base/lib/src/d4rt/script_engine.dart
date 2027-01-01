/// The D4rt engine of one isolate: one source-based interpreter `tom_d4rt`
/// with the facade's, DCli's and path's bridges, created the first time a
/// script or an eval callback runs and kept warm for the rest of the
/// process (a worker isolate: the rest of the run). Every script and eval
/// callback of the isolate runs in that one interpreter, never one per
/// script (DP-part-runner-6); a script is parsed once per content hash and
/// its program run again on later calls.
///
/// The guards (part D4rt and DCli): an eval callback has one second
/// ([evalTimeLimit]); a rule script is read-only (script_guard.dart); a
/// script may require a newer host than the one running it
/// (`// requires: buildkit >= 1.70.0`), and a facade member the host's
/// bridges lack is reported as the host being too old.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:tom_d4rt/d4rt.dart';

import '../stats/script_stats.dart' show ScriptRuns;
import 'bridges/registration.b.dart';
import 'facade.dart';
import 'script_guard.dart';

/// How long an eval callback may take: one that takes longer is an error of
/// its configuration file.
const evalTimeLimit = Duration(seconds: 1);

/// How long an eval callback may run before the process stops: a callback
/// that never returns blocks the isolate, so a watchdog isolate ends the
/// process with the callback named.
const evalHangLimit = Duration(seconds: 10);

/// The tool the engine runs in and its version, for the requirements a
/// script declares and the messages of version skew.
class ScriptHost {
  const ScriptHost(this.name, this.version);

  /// `buildkit`, `testkit`.
  final String name;

  /// `1.70.0` (a build suffix `+...` is ignored).
  final String version;
}

/// The library scripts import the facade from.
const scriptingLibrary = 'package:tom_aibuild_base/scripting.dart';

/// The libraries a script may import besides `dart:` ones (and the
/// libraries the host's extensions add, [ScriptEngine.extend]).
const allowedScriptImports = {
  scriptingLibrary,
  'package:tom_dcli/dcli.dart',
  'package:path/path.dart',
};

/// A host's addition to the engine: the bridges a tool built on this
/// package registers on the one interpreter (its own API for its scripts)
/// and the library URIs those scripts import it from. tomspecs adds its
/// check API and the SOM bridges this way; the engine stays one interpreter,
/// warm for every script of the process.
class ScriptEngineExtension {
  /// The extension [name] (for messages and de-duplication), its
  /// [register] callback and the [imports] its scripts may use.
  const ScriptEngineExtension(this.name, this.register, this.imports);

  /// Its name, e.g. `tomspecs`; an extension of the same name is added once.
  final String name;

  /// Registers the extension's bridges and globals on the interpreter.
  final void Function(D4rt interpreter) register;

  /// The library URIs a script may import because of it.
  final Set<String> imports;
}

/// A script or eval callback that cannot run, or failed: the script's path
/// (or the expression) and the interpreter's message, which names the line.
class ScriptException implements Exception {
  ScriptException(this.source, this.message);

  /// The script's path, or `eval: <expression>`.
  final String source;
  final String message;

  @override
  String toString() => '$source: $message';
}

/// The D4rt engine of this isolate.
class ScriptEngine {
  ScriptEngine._();

  static ScriptEngine? _instance;

  /// This isolate's engine, created on first use: a run without a script
  /// or an eval callback pays nothing.
  static ScriptEngine get instance => _instance ??= ScriptEngine._();

  /// Whether this isolate's engine exists (is warm or warming).
  static bool get created => _instance != null;

  /// The context the running entry point gets through the `scriptContext`
  /// getter on later calls.
  static Object? _current;

  /// The tool this process is (set by it at start-up); null: requirements
  /// are not checked and skew is reported without a version.
  static ScriptHost? host;

  static final List<ScriptEngineExtension> _extensions = [];

  /// The extensions added so far ([extend]).
  static List<ScriptEngineExtension> get extensions =>
      List.unmodifiable(_extensions);

  /// The library URIs scripts may import: [allowedScriptImports] and the
  /// extensions'.
  static Set<String> get scriptImports => {
    ...allowedScriptImports,
    for (final e in _extensions) ...e.imports,
  };

  /// Adds a host's [extension] to the engine: its bridges are registered on
  /// the interpreter (now, when it exists; else when it is created) and its
  /// imports are allowed. An extension of the same name is added once.
  static void extend(ScriptEngineExtension extension) {
    if (_extensions.any((e) => e.name == extension.name)) return;
    _extensions.add(extension);
    final d4rt = _instance?._d4rt;
    if (d4rt != null) extension.register(d4rt);
  }

  /// The isolate's one interpreter, created on the first call.
  GuardedD4rt? _d4rt;

  /// Whether this isolate's interpreter has run a condition (see
  /// [condition]).
  bool _conditionsWarm = false;

  /// The parsed scripts, by content hash.
  final Map<String, D4rtProgram> _programs = {};

  /// How long the first script took to load in this engine: interpreter,
  /// bridges, analyzer and the script's parse (the warm-up); null before.
  Duration? warmUp;

  /// Interpreters created: 1 once the engine ran anything (DP-part-runner-6).
  int interpreters = 0;

  /// Scripts parsed (one per content hash).
  int parsed = 0;

  /// Calls served by an already parsed script.
  int warmCalls = 0;

  /// The DCli operations the interpreter guards (script_guard.dart); empty
  /// before the interpreter exists.
  Set<String> get guarded => _d4rt?.guarded ?? const {};

  /// Runs the entry point [entry] of the script [source] (read from
  /// [path], for messages) with [context]; awaits it when it is async.
  /// [readOnly] (a rule script) refuses DCli's write operations.
  Future<Object?> call(
    String source,
    String path,
    String entry,
    Object context, {
    bool readOnly = false,
  }) => _run(source, path, entry, [context], context, readOnly: readOnly);

  /// Runs a `buildkit :dcli` script: its `main` (with [args] when it takes
  /// them), DCli's write operations allowed. [initSource] (a file of
  /// declarations, `-init-source`) is put before the script.
  Future<Object?> runScript(
    String source,
    String path, {
    List<String> args = const [],
    String? initSource,
  }) {
    final full = initSource == null
        ? source
        : combineScriptSources(initSource, source);
    final takesArgs = RegExp(
      r'\bmain\s*\(\s*List\s*<\s*String\s*>',
    ).hasMatch(full);
    final watch = Stopwatch()..start();
    // Every D4rt script buildkit runs counts in the run statistics.
    return _run(
      full,
      path,
      'main',
      takesArgs ? [List<String>.of(args)] : const [],
      null,
      readOnly: false,
    ).whenComplete(() => ScriptRuns.count(p.absolute(path), watch.elapsed));
  }

  Future<Object?> _run(
    String source,
    String path,
    String entry,
    List<Object?> arguments,
    Object? context, {
    required bool readOnly,
  }) async {
    checkScriptImports(source, path);
    checkScriptRequirements(source, path, host);
    final key = '${sha256.convert(utf8.encode(source))}';
    final previous = _current;
    final previousGuard = ScriptGuard.readOnly;
    _current = context;
    ScriptGuard.readOnly = readOnly;
    final d4rt = _d4rt ??= _interpreter();
    _permit(d4rt, readOnly: readOnly);
    try {
      final watch = Stopwatch()..start();
      var program = _programs[key];
      if (program == null) {
        program = _programs[key] = d4rt.parse(source);
        parsed++;
      } else {
        warmCalls++;
      }
      final result = d4rt.executeProgram(
        program,
        name: entry,
        positionalArgs: arguments,
      );
      warmUp ??= watch.elapsed;
      return result is Future ? await result : result;
    } on ScriptException {
      rethrow;
    } catch (e) {
      throw ScriptException(path, skewMessage('$e', host) ?? _message(e));
    } finally {
      _current = previous;
      ScriptGuard.readOnly = previousGuard;
      _permit(d4rt, readOnly: previousGuard);
    }
  }

  /// Evaluates the condition [expression] (an eval callback) with
  /// [context]: `project`, `env`, `tool(name)`, `exists(path)` and
  /// `succeeds(command, args)` are in scope. An expression only: a `;` is
  /// refused. One that takes longer than [limit] is an error; one still
  /// running after [hangLimit] ends the process (see [evalHangLimit]).
  Future<bool> condition(
    String expression,
    EvalContext context, {
    Duration limit = evalTimeLimit,
    Duration hangLimit = evalHangLimit,
  }) async {
    final what = 'eval: $expression';
    if (expression.contains(';')) {
      throw ScriptException(what, 'an eval callback is one expression');
    }
    String sourceOf(String body) =>
        '''
import '$scriptingLibrary';

bool condition(EvalContext c) {
  final project = c.project;
  final env = c.env;
  bool tool(String name) => c.tool(name);
  bool exists(String path) => c.exists(path);
  bool succeeds(String command, [List<String> args = const []]) =>
      c.succeeds(command, args);
  return ($body);
}
''';
    final source = sourceOf(expression);
    // The limit is the callback's own time: the isolate's first condition
    // warms the interpreter (its creation, the facade's bridges) untimed, so
    // a loaded host's cold start is never charged to a configuration file.
    if (!_conditionsWarm) {
      await call(
        sourceOf('true'),
        'eval: warm-up',
        'condition',
        context,
        readOnly: true,
      );
      _conditionsWarm = true;
    }
    final watchdog = await _Watchdog.instance;
    final ticket = watchdog.arm(
      hangLimit,
      'eval callback `$expression` still runs after '
      '${hangLimit.inSeconds} s (its limit is ${_limitText(limit)}): '
      'stopped. Fix the condition in its configuration file.',
    );
    final watch = Stopwatch()..start();
    final Object? result;
    try {
      result = await call(source, what, 'condition', context, readOnly: true);
    } finally {
      watchdog.disarm(ticket);
    }
    if (watch.elapsed > limit) {
      throw ScriptException(
        what,
        'took ${watch.elapsedMilliseconds} ms, over the '
        '${_limitText(limit)} limit of an eval callback',
      );
    }
    if (result is! bool) {
      throw ScriptException(what, 'answers ${result.runtimeType}, not bool');
    }
    return result;
  }

  /// The interpreter's own dart:io (File, Directory, Process, Socket,
  /// Platform) needs grants: a step or `:dcli` script has all of these,
  /// a read-only run (a rule script, an eval callback) only reading files;
  /// DCli's writers are refused by the guard (script_guard.dart).
  static final List<Permission> _fullPermissions = [
    FilesystemPermission.any,
    ProcessRunPermission.any,
    NetworkPermission.any,
    DangerousPermission.any,
  ];
  static final List<Permission> _readOnlyPermissions = [
    FilesystemPermission.read,
  ];

  /// Grants [d4rt] the permissions of a read-only or a full run; switched
  /// around each call (calls in an isolate run one at a time).
  static void _permit(GuardedD4rt d4rt, {required bool readOnly}) {
    for (final p in [..._fullPermissions, ..._readOnlyPermissions]) {
      d4rt.revoke(p);
    }
    for (final p in readOnly ? _readOnlyPermissions : _fullPermissions) {
      d4rt.grant(p);
    }
  }

  GuardedD4rt _interpreter() {
    interpreters++;
    final d4rt = GuardedD4rt();
    AibuildD4rtBridges.register(d4rt);
    for (final e in _extensions) {
      e.register(d4rt);
    }
    d4rt.registerGlobalGetter(
      'scriptContext',
      () => _current,
      scriptingLibrary,
    );
    return d4rt;
  }

  static String _limitText(Duration d) => d.inMilliseconds % 1000 == 0
      ? '${d.inSeconds} s'
      : '${d.inMilliseconds} ms';

  static String _message(Object e) {
    final text = '$e';
    return text.length > 2000 ? '${text.substring(0, 2000)}...' : text;
  }
}

/// Ends the process when an eval callback blocks its isolate for longer
/// than its hang limit: an isolate of its own, armed before a callback and
/// disarmed after it, that writes the reason to stderr and exits with 70.
class _Watchdog {
  _Watchdog._(this._send);

  final SendPort _send;
  int _next = 0;

  static Future<_Watchdog>? _instance;

  static Future<_Watchdog> get instance => _instance ??= _spawn();

  static Future<_Watchdog> _spawn() async {
    final port = ReceivePort();
    await Isolate.spawn(_main, port.sendPort, errorsAreFatal: false);
    final send = await port.first as SendPort;
    return _Watchdog._(send);
  }

  int arm(Duration after, String message) {
    final ticket = ++_next;
    _send.send((ticket, after.inMilliseconds, message));
    return ticket;
  }

  void disarm(int ticket) => _send.send((ticket, -1, ''));

  static void _main(SendPort reply) {
    final inbox = ReceivePort();
    reply.send(inbox.sendPort);
    final timers = <int, Timer>{};
    inbox.listen((message) {
      final (ticket, millis, text) = message as (int, int, String);
      if (millis < 0) {
        timers.remove(ticket)?.cancel();
        return;
      }
      timers[ticket] = Timer(Duration(milliseconds: millis), () {
        stderr.writeln('Error: $text');
        exit(70);
      });
    });
  }
}

/// [initSource]'s declarations before [source]: the imports of both first
/// (each once), then the init source's body, then the script's.
String combineScriptSources(String initSource, String source) {
  final imports = <String>{};
  final importLine = RegExp(r'''^\s*import\s+['"]''');
  String body(String text) => text
      .split('\n')
      .where((line) {
        if (importLine.hasMatch(line)) {
          imports.add(line.trim());
          return false;
        }
        return true;
      })
      .join('\n');
  final initBody = body(initSource);
  final mainBody = body(source);
  return '${imports.join('\n')}\n\n$initBody\n\n$mainBody';
}

final _requirement = RegExp(
  r'^\s*//\s*requires:\s*([a-z_]+)\s*>=\s*(\d+(?:\.\d+){0,2})',
  multiLine: true,
);

/// Refuses a script whose `// requires: <tool> >= <version>` names the
/// running [host] in a version it is older than: `needs buildkit >= 1.70.0
/// (this is buildkit 1.69.1)`. Requirements on another tool are not checked.
void checkScriptRequirements(String source, String path, ScriptHost? host) {
  if (host == null) return;
  for (final m in _requirement.allMatches(source)) {
    if (m.group(1) != host.name) continue;
    final needed = m.group(2)!;
    if (compareVersions(host.version, needed) < 0) {
      throw ScriptException(
        path,
        'needs ${host.name} >= $needed (this is ${host.name} '
        '${host.version.split('+').first})',
      );
    }
  }
}

/// Compares dotted versions numerically (`1.9.0` < `1.10.0`); a build
/// suffix (`+12`) and a pre-release (`-dev`) are ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
    for (final x in v.split(RegExp('[+-]')).first.split('.'))
      int.tryParse(x) ?? 0,
  ];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < 3; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}

/// The facade's types: a member missing on one of them is version skew.
const facadeTypes = {
  'CheckContext',
  'EvalContext',
  'MarkdownCodeBlock',
  'MarkdownOutline',
  'MarkdownHeading',
  'MarkdownLink',
  'ScriptProject',
  'ScriptWorkspace',
  'StepContext',
};

/// The message for an interpreter error [error] that is a member the
/// [host]'s facade lacks: the script was written for a newer host. Null
/// when [error] is not one.
String? skewMessage(String error, ScriptHost? host) {
  final found = _missingFacadeMember(error);
  if (found == null) return null;
  final member =
      '`${found.type}.${found.member}` is not in its scripting facade';
  if (host == null) {
    return 'needs a newer version of the tool running it: $member';
  }
  return 'needs a newer ${host.name} than ${host.version.split('+').first}: '
      '$member (declare `// requires: ${host.name} >= <version>` in the '
      'script)';
}

/// The interpreter's two ways of saying a bridged type lacks a member:
/// `Bridged class 'X' has no instance method named 'm'` and
/// `Undefined property or method 'm' on bridged instance of 'X'`.
final _noMember = RegExp(r"Bridged class '(\w+)' has no [\w ]*?named '(\w+)'");
final _undefined = RegExp(
  r"Undefined [\w ]*?'(\w+)' on bridged (?:instance of|class) '(\w+)'",
);

({String type, String member})? _missingFacadeMember(String error) {
  final a = _noMember.firstMatch(error);
  if (a != null && facadeTypes.contains(a[1])) {
    return (type: a[1]!, member: a[2]!);
  }
  final b = _undefined.firstMatch(error);
  if (b != null && facadeTypes.contains(b[2])) {
    return (type: b[2]!, member: b[1]!);
  }
  return null;
}

final _directive = RegExp(
  r'''^\s*(import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Refuses a script that imports anything but the facade, DCli, path, the
/// libraries the host's extensions add ([ScriptEngine.extend]) and `dart:`
/// libraries, or exports or has parts.
void checkScriptImports(String source, String path) {
  final allowed = ScriptEngine.scriptImports;
  for (final m in _directive.allMatches(source)) {
    final kind = m.group(1)!;
    final uri = m.group(2)!;
    if (kind != 'import') {
      throw ScriptException(path, 'a script has no $kind ($uri)');
    }
    if (uri.startsWith('dart:') || allowed.contains(uri)) {
      continue;
    }
    throw ScriptException(
      path,
      'imports $uri; a script imports only the facade ($scriptingLibrary), '
      'DCli, path${ScriptEngine.extensions.isEmpty ? '' : ', the host\'s libraries (${ScriptEngine.extensions.expand((e) => e.imports).join(', ')})'} and dart: libraries',
    );
  }
}
