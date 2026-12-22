/// Run by AIBBAS-GRD-2 as a process of its own: `quick` evaluates a
/// condition and ends normally (the watchdog does not keep the process
/// alive); `hang` evaluates one that never returns, which the watchdog
/// ends after its hang limit.
library;

import 'dart:io';

import 'package:tom_aibuild_base/d4rt.dart';

Future<void> main(List<String> args) async {
  final context = EvalContext(folder: Directory.current.path);
  final expression = args.first == 'hang'
      ? '(() { while (true) {} })() == null'
      : 'true';
  final answer = await ScriptEngine.instance.condition(
    expression,
    context,
    hangLimit: const Duration(seconds: 2),
  );
  stdout.writeln('answer $answer');
}
