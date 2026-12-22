/// The D4rt engine of one isolate: one source-based interpreter `tom_d4rt`
/// with the facade's, DCli's and path's bridges, created the first time a
/// script or an eval callback runs and kept warm for the rest of the
/// process (a worker isolate: the rest of the run). Every script and eval
/// callback of the isolate runs in that one interpreter, never one per
/// script (DP-part-runner-6); a script is parsed once per content hash and
/// its program run again on later calls.
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:tom_d4rt/d4rt.dart';

import 'bridges/registration.b.dart';
import 'facade.dart';

/// The library scripts import the facade from.
const scriptingLibrary = 'package:tom_aibuild_base/scripting.dart';

/// The libraries a script may import besides `dart:` ones.
const allowedScriptImports = {
  scriptingLibrary,
  'package:tom_dcli/dcli.dart',
  'package:path/path.dart',
};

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

  /// The isolate's one interpreter, created on the first call.
  D4rt? _d4rt;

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

  /// Runs the entry point [entry] of the script [source] (read from
  /// [path], for messages) with [context]; awaits it when it is async.
  Future<Object?> call(
    String source,
    String path,
    String entry,
    Object context,
  ) async {
    checkScriptImports(source, path);
    final key = '${sha256.convert(utf8.encode(source))}';
    final previous = _current;
    _current = context;
    try {
      final watch = Stopwatch()..start();
      final d4rt = _d4rt ??= _interpreter();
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
        positionalArgs: [context],
      );
      warmUp ??= watch.elapsed;
      return result is Future ? await result : result;
    } on ScriptException {
      rethrow;
    } catch (e) {
      throw ScriptException(path, _message(e));
    } finally {
      _current = previous;
    }
  }

  /// Evaluates the condition [expression] (an eval callback) with
  /// [context]: `project`, `env`, `tool(name)`, `exists(path)` and
  /// `succeeds(command, args)` are in scope. An expression only: a `;` is refused.
  Future<bool> condition(String expression, EvalContext context) async {
    final what = 'eval: $expression';
    if (expression.contains(';')) {
      throw ScriptException(what, 'an eval callback is one expression');
    }
    final source =
        '''
import '$scriptingLibrary';

bool condition(EvalContext c) {
  final project = c.project;
  final env = c.env;
  bool tool(String name) => c.tool(name);
  bool exists(String path) => c.exists(path);
  bool succeeds(String command, [List<String> args = const []]) =>
      c.succeeds(command, args);
  return ($expression);
}
''';
    final result = await call(source, what, 'condition', context);
    if (result is! bool) {
      throw ScriptException(what, 'answers ${result.runtimeType}, not bool');
    }
    return result;
  }

  D4rt _interpreter() {
    interpreters++;
    final d4rt = D4rt();
    AibuildD4rtBridges.register(d4rt);
    d4rt.registerGlobalGetter(
      'scriptContext',
      () => _current,
      scriptingLibrary,
    );
    return d4rt;
  }

  static String _message(Object e) {
    final text = '$e';
    return text.length > 2000 ? '${text.substring(0, 2000)}...' : text;
  }
}

final _directive = RegExp(
  r'''^\s*(import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Refuses a script that imports anything but the facade, DCli, path and
/// `dart:` libraries, or exports or has parts.
void checkScriptImports(String source, String path) {
  for (final m in _directive.allMatches(source)) {
    final kind = m.group(1)!;
    final uri = m.group(2)!;
    if (kind != 'import') {
      throw ScriptException(path, 'a script has no $kind ($uri)');
    }
    if (uri.startsWith('dart:') || allowedScriptImports.contains(uri)) {
      continue;
    }
    throw ScriptException(
      path,
      'imports $uri; a script imports only the facade ($scriptingLibrary), '
      'DCli, path and dart: libraries',
    );
  }
}
