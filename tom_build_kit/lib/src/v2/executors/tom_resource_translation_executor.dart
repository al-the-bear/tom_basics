/// Native v2 executors for `:tom-resource-export` and `:tom-resource-import`:
/// a package's texts handed to translation tools as XLIFF 2.0 and taken back
/// ([exportTranslations], [importTranslation]), per project of the traversal
/// that has a reference file (`lib/resources/<package>_<reference>.json`).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../tomresources/tom_resource_translation.dart';
import '../../tomresources/tom_resources.dart';

/// The name of the export command.
const String tomResourceExportCommandName = 'tom-resource-export';

/// The name of the import command.
const String tomResourceImportCommandName = 'tom-resource-import';

List<String>? _languagesOption(Map<String, dynamic> options) {
  final value = options['languages'];
  if (value == null) return null;
  final list = value is List ? value.map((v) => '$v') : '$value'.split(',');
  final languages = [
    for (final l in list)
      if (l.trim().isNotEmpty) l.trim(),
  ];
  return languages.isEmpty ? null : languages;
}

String _relative(CommandContext context) {
  final relative = p.relative(context.path, from: context.executionRoot);
  return relative == '.' ? context.name : relative;
}

/// The path [argument] names, relative to the folder buildkit is started
/// in.
String _resolve(String argument) => p.normalize(p.absolute(argument));

/// Writes one XLIFF file per target language: into the folder the command
/// names (`:tom-resource-export <dir>`, relative to the folder buildkit is
/// started in), else
/// the package's `tom-resource-translation: dir` (default
/// `build/translations`).
class TomResourceExportExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final rel = _relative(context);
    final projectDir = p.normalize(p.absolute(context.path));
    final options = args.optionsFor(tomResourceExportCommandName);
    final positional =
        args.commandArgs[tomResourceExportCommandName]?.positionalArgs ??
        const <String>[];
    final dirOption = positional.isNotEmpty
        ? positional.first
        : options['dir'] as String?;
    // Straight to stdout: print() runs through the console-markdown zone.
    final TranslationExport? run;
    try {
      run = exportTranslations(
        projectDir,
        dir: dirOption == null ? null : _resolve(dirOption),
        languages: _languagesOption(options),
        reference: options['reference'] as String?,
      );
    } on TomResourcesException catch (e) {
      stdout.writeln('  $rel: export: $e');
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'export: $e',
      );
    }
    if (run == null) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'no reference texts',
      );
    }
    if (run.units.isEmpty) {
      stdout.writeln(
        '  $rel: export: no target language (tom-resource-translation: '
        'languages, or --languages)',
      );
    }
    for (final file in run.written) {
      stdout.writeln('  $rel: wrote $file');
    }
    final summary = [
      for (final entry in run.units.entries)
        '${entry.key} ${entry.value} units',
    ].join(', ');
    stdout.writeln(
      '  $rel: export: ${run.written.length} written, '
      '${run.unchanged.length} unchanged${summary.isEmpty ? '' : ' ($summary)'}',
    );
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message:
          '${run.written.length} written, ${run.unchanged.length} unchanged',
    );
  }
}

/// Reads XLIFF files back into the package's language files: the files the
/// command names (`:tom-resource-import <file or dir>`, relative to the
/// folder buildkit is started in; a file of another package is left alone), else every
/// `<package>_<language>.xlf` in the package's exchange folder.
class TomResourceImportExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final rel = _relative(context);
    final projectDir = p.normalize(p.absolute(context.path));
    final package = pubspecName(projectDir);
    final options = args.optionsFor(tomResourceImportCommandName);
    final positional =
        args.commandArgs[tomResourceImportCommandName]?.positionalArgs ??
        const <String>[];
    final List<File> files;
    try {
      if (positional.isEmpty) {
        final config = TranslationConfig.of(projectDir, package);
        final dir = options['dir'] as String?;
        files = translationFilesIn(
          Directory(
            dir == null ? p.join(projectDir, config.dir) : _resolve(dir),
          ),
          package,
        );
      } else {
        files = [
          for (final argument in positional)
            ...switch (_resolve(argument)) {
              final path when Directory(path).existsSync() =>
                translationFilesIn(Directory(path), package),
              final path when File(path).existsSync() =>
                // A file of another package belongs to that package's run.
                _isOf(File(path), package) ? [File(path)] : const <File>[],
              final path => throw TomResourcesException('$path: no such file'),
            },
        ];
      }
    } on TomResourcesException catch (e) {
      stdout.writeln('  $rel: import: $e');
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'import: $e',
      );
    }
    if (files.isEmpty) {
      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: 'no translation files',
      );
    }
    var failures = 0;
    var written = 0;
    for (final file in files) {
      final shown = p.relative(file.path, from: context.executionRoot);
      final TranslationImport run;
      try {
        run = importTranslation(projectDir, file, dryRun: args.dryRun);
      } on TomResourcesException catch (e) {
        stdout.writeln('  $rel: import: $e');
        failures++;
        continue;
      }
      for (final warning in run.warnings) {
        stdout.writeln('  $rel: ${run.language}: warning: $warning');
      }
      for (final refusal in run.refused) {
        stdout.writeln('  $rel: ${run.language}: refused: $refusal');
      }
      for (final finding in run.findings) {
        stdout.writeln(
          '  $rel: ${run.language}: ${finding.level.name}: '
          '${finding.kind}: ${finding.message}',
        );
      }
      if (run.failed) {
        stdout.writeln(
          '  $rel: ${run.language}: $shown: nothing written '
          '(${run.refused.length} refused unit(s), '
          '${run.findings.where((f) => f.isError).length} error(s))',
        );
        failures++;
        continue;
      }
      if (run.written) written++;
      stdout.writeln(
        '  $rel: ${run.language}: ${run.written
            ? 'wrote'
            : args.dryRun
            ? 'would write'
            : 'unchanged'} ${run.file} '
        '(${run.imported.length} translated, '
        '${run.untranslated.length} without a translation)',
      );
    }
    if (failures > 0) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'import: $failures of ${files.length} file(s) refused',
      );
    }
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: '$written of ${files.length} language file(s) written',
    );
  }

  static bool _isOf(File file, String package) =>
      p.basename(file.path).startsWith('${package}_');
}
