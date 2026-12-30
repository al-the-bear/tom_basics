/// Native v2 executor for the `:config-schemas` command: the JSON schemas
/// of the build files (`buildkit_master.schema.json`, `buildkit.schema.json`)
/// and of the model's JSON (`buildkit_model.schema.json`) written from their
/// Dart declarations in tom_aibuild_base.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String configSchemasCommandName = 'config-schemas';

/// Exit code of `--check` when a schema file is not current.
const int configSchemasExitStale = 1;

/// Writes the build files' schemas under the Tom root's
/// `.tom/json-schema/buildkit/` (or `--out`); with `--check` writes nothing
/// and exits [configSchemasExitStale] when a file is not current.
class ConfigSchemasExecutor extends CommandExecutor {
  ConfigSchemasExecutor({this.out});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':config-schemas works on the Tom root, not per project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(configSchemasCommandName);
    final check = options['check'] == true || args.dryRun;
    final folder =
        options['out'] as String? ??
        _schemaFolder(args.root ?? Directory.current.path);
    if (folder == null) {
      return ToolResult.failure(
        'no Tom root (.tom/tom_root.yaml) above '
        '${args.root ?? Directory.current.path}; name the folder with --out',
        exitCode: 2,
      );
    }
    final results = writeSchemaFiles(folder, check: check);
    for (final r in results) {
      final state = r.current ? 'current' : (check ? 'not current' : 'written');
      sink.writeln('  $state ${r.path}');
    }
    final stale = results.where((r) => !r.current).length;
    sink.writeln(
      'config-schemas: ${results.length} schema(s), $stale '
      '${check ? 'not current' : 'written'}',
    );
    if (check && stale > 0 && !args.dryRun) {
      return ToolResult.failure(
        '$stale schema(s) not current (run buildkit :config-schemas)',
        exitCode: configSchemasExitStale,
      );
    }
    return const ToolResult.success();
  }

  /// `<root>/<config folder>/json-schema/buildkit` of the Tom root at or
  /// above [start], or null.
  static String? _schemaFolder(String start) {
    for (var dir = p.normalize(p.absolute(start)); ; dir = p.dirname(dir)) {
      final marker = File(p.joinAll([dir, ...kTomRootFile.split('/')]));
      if (marker.existsSync()) {
        return p.joinAll([
          dir,
          _configFolder(marker),
          ...buildkitSchemaFolder.split('/'),
        ]);
      }
      if (p.dirname(dir) == dir) return null;
    }
  }

  /// The configuration folder `tom_root.yaml` names (`defaults: config:`),
  /// default `.tom`.
  static String _configFolder(File marker) {
    final match = RegExp(
      r'^\s+config:\s*([^\s#]+)',
      multiLine: true,
    ).firstMatch(marker.readAsStringSync());
    return match?.group(1) ?? '.tom';
  }
}
