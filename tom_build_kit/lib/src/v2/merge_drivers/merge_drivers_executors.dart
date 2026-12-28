/// `buildkit :merge-driver <driver> %O %A %B %L %P` (git's merge driver) and
/// `buildkit :merge-drivers --register | --check` (build_tom 04_wst3).
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';

import 'merge_driver_probe.dart';
import 'merge_drivers.dart';

ToolResult _exit(int code, String what) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(what, exitCode: code);

Future<ItemResult> _noTraversal(CommandContext context, String command) async =>
    ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':$command runs without the traversal',
    );

/// `:merge-driver`: merges %B into %A as git asks; exit 0 merged, 1 git keeps
/// its conflict markers.
class MergeDriverExecutor extends CommandExecutor {
  MergeDriverExecutor({this.err});
  final StringSink? err;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'merge-driver');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final e = err ?? stderr;
    final argv = args.commandArgs['merge-driver']?.positionalArgs ?? const [];
    final code = mergeDriverCliMain(argv, e.writeln);
    return _exit(code, 'merge-driver');
  }
}

/// `:merge-drivers --register | --check [--drivers a,b] [--command <buildkit>]`.
class MergeDriversExecutor extends CommandExecutor {
  MergeDriversExecutor({this.out, this.err, this.environment});
  final StringSink? out;
  final StringSink? err;
  final Map<String, String>? environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'merge-drivers');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final o = out ?? stdout;
    final e = err ?? stderr;
    final opts = args.optionsFor('merge-drivers');
    final register = opts['register'] == true;
    final check = opts['check'] == true;
    if (register == check) {
      e.writeln('merge-drivers: give --register or --check');
      return _exit(2, 'usage');
    }
    final given = opts['drivers'];
    final drivers = given is String && given.isNotEmpty
        ? given.split(',').where((d) => d.isNotEmpty).toList()
        : mergeDriverNames;
    final unknown = drivers.where((d) => !mergeDriverTitles.containsKey(d));
    if (unknown.isNotEmpty || drivers.isEmpty) {
      e.writeln('FAIL unknown or no drivers: ${unknown.join(', ')}');
      return _exit(2, 'usage');
    }
    final buildkit = resolveBuildkit(
      given: opts['command'] is String ? opts['command'] as String : null,
      environment: environment,
    );
    if (buildkit == null) {
      e.writeln(
        'merge-drivers: no buildkit to register (not run as buildkit, none '
        'on the PATH; give --command)',
      );
      return _exit(1, 'no buildkit');
    }
    if (args.dryRun) {
      for (final d in drivers) {
        o.writeln('merge.$d.driver = ${mergeDriverCommandLine(buildkit, d)}');
      }
      return const ToolResult.success();
    }
    final problem = registerMergeDrivers(
      buildkit,
      drivers,
      environment: environment,
    );
    if (problem != null) {
      e.writeln('merge-drivers: $problem');
      return _exit(1, 'register');
    }
    if (register) {
      o.writeln('registered: ${drivers.join(', ')} -> $buildkit');
      return const ToolResult.success();
    }
    var failed = 0;
    final width = drivers.fold<int>(0, (w, d) => d.length > w ? d.length : w);
    for (final d in drivers) {
      final command = registeredMergeDriver(d, environment: environment);
      if (command == null) {
        o.writeln(
          'FAIL ${d.padRight(width)} not registered in global git config',
        );
        failed++;
        continue;
      }
      final (ok, reason) = await probeMergeDriver(
        d,
        command,
        environment: environment,
      );
      o.writeln('${ok ? 'OK  ' : 'FAIL'} ${d.padRight(width)} $reason');
      if (!ok) failed++;
    }
    return _exit(failed == 0 ? 0 : 1, 'probe');
  }
}
