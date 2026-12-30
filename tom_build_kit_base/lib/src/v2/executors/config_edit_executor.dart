/// Native v2 executors of the Buildkit Editor's edit commands: `:config-set`,
/// `:config-add`, `:config-remove` (one edit of a `buildkit_master.yaml` or
/// `buildkit.yaml`, comments and layout kept). The editor calls them as it
/// calls `:projects`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The names of the edit commands.
const String configSetCommandName = 'config-set';
const String configAddCommandName = 'config-add';
const String configRemoveCommandName = 'config-remove';

/// Exit code of an edit that was refused or could not be made.
const int configEditExitRefused = 2;

/// One edit of a build file: `:config-set <file> <pointer> <value>`,
/// `:config-add <file> <pointer> <value>`,
/// `:config-remove <file> <pointer> [<value>]`.
class ConfigEditExecutor extends CommandExecutor {
  ConfigEditExecutor(this.op, {this.out});

  final ConfigEditOp op;

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  String get _name => switch (op) {
    ConfigEditOp.set => configSetCommandName,
    ConfigEditOp.add => configAddCommandName,
    ConfigEditOp.remove => configRemoveCommandName,
  };

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$_name edits the file it names, not per project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(_name);
    final json = options['json'] == true;
    final positional =
        args.commandArgs[_name]?.positionalArgs ?? args.positionalArgs;
    final rawValue =
        options['value'] as String? ??
        (positional.length > 2 ? positional[2] : null);
    final needsValue = op != ConfigEditOp.remove;
    if (positional.length < 2 || (needsValue && rawValue == null)) {
      return _refuse(
        sink,
        json,
        'usage: buildkit :$_name <file> <pointer>'
        '${needsValue ? ' <value>' : ' [<value>]'}',
      );
    }
    final base = args.root ?? Directory.current.path;
    final file = p.isAbsolute(positional[0])
        ? positional[0]
        : p.join(base, positional[0]);
    try {
      final result = editConfigFile(
        file,
        op,
        positional[1],
        value: rawValue == null
            ? null
            : parseConfigValue(rawValue, asString: options['string'] == true),
        hasValue: rawValue != null,
        force: options['force'] == true,
        dryRun: args.dryRun,
      );
      _report(sink, json, result, args.dryRun);
      if (result.refused) {
        return ToolResult.failure(
          ':$_name refused: the edit breaks the file\'s schema (--force '
          'writes it anyway)',
          exitCode: configEditExitRefused,
        );
      }
      return const ToolResult.success();
    } on ConfigEditException catch (e) {
      return _refuse(sink, json, e.message);
    }
  }

  ToolResult _refuse(StringSink sink, bool json, String message) {
    if (json) {
      sink.writeln(jsonEncode({'ok': false, 'error': message}));
    }
    return ToolResult.failure(message, exitCode: configEditExitRefused);
  }

  void _report(
    StringSink sink,
    bool json,
    ConfigEditResult result,
    bool dryRun,
  ) {
    if (json) {
      sink.writeln(
        const JsonEncoder.withIndent(
          '  ',
        ).convert({'ok': !result.refused, ...result.toJson()}),
      );
      return;
    }
    final where = '/${result.keyPath.map(pointerSegment).join('/')}';
    final state = !result.changed
        ? 'unchanged'
        : result.refused
        ? 'refused'
        : dryRun
        ? 'would change'
        : 'written';
    sink.writeln('$state: ${result.file} ($_name $where)');
    for (final v in result.introduced) {
      sink.writeln('  schema: $v');
    }
    if (dryRun && result.changed) sink.write(result.text);
  }
}
