/// `docs.cli-options` (project): a tom_build_base tool's README command table
/// names exactly the commands the tool declares, and each row exactly the
/// options its command declares.
///
/// The declared side is the tool's own `--dump-definitions` (tom_build_base's
/// `ToolDefinitionSerializer`: every command with its options, wiring left
/// out), run in the project with the setting `command`. The documented side
/// is the table in the section of `readme` whose heading is `heading`: a row
/// whose first cell is a command in backticks (`` `:name` `` or `` `name` ``)
/// and whose last cell names the options (`` `--option` ``, or with a value
/// placeholder, `` `--option <value>` ``). The section ends
/// at the next heading of its level or above.
///
/// Both ways: a declared command without a row (`.missing-row`), a row naming
/// no declared command (`.unknown-command`), a declared option the row does
/// not name (`.undocumented-option`), a named option the command does not
/// declare (`.unknown-option`). Unset (`heading` missing) the rule does
/// nothing.
///
/// The rule came from tom_specs_clitool's `test/entrypoint_options_test.dart`
/// (tom_specs checksplit7).
library;

import 'dart:io';

import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;
import 'package:yaml/yaml.dart';

import '../rule.dart';
import 'rule_process.dart';

/// The rows of the command table in the section of [markdown] headed
/// [heading]: each row's command and the options its last cell names; null
/// when no heading reads [heading].
Map<String, Set<String>>? cliTableRows(String markdown, String heading) {
  final lines = markdown.split('\n');
  final headingLine = RegExp(r'^(#{1,6})\s+(.*?)\s*$');
  int? level;
  final rows = <String, Set<String>>{};
  var inFence = false;
  for (final line in lines) {
    if (line.trimLeft().startsWith('```')) inFence = !inFence;
    if (inFence) continue;
    final h = headingLine.firstMatch(line);
    if (h != null) {
      final l = h.group(1)!.length;
      if (level != null && l <= level) break;
      if (level == null && h.group(2) == heading) level = l;
      continue;
    }
    if (level == null) continue;
    final m = RegExp(
      r'^\| `:?([A-Za-z0-9][A-Za-z0-9_-]*)` \|',
    ).firstMatch(line);
    if (m == null) continue;
    final cells = line.split(' | ');
    rows[m.group(1)!] = {
      for (final o in RegExp(
        r'`--([A-Za-z0-9][A-Za-z0-9-]*)(?:[ =][^`]*)?`',
      ).allMatches(cells.last))
        o.group(1)!,
    };
  }
  return level == null ? null : rows;
}

/// The commands and their option names in a tool's `--dump-definitions`
/// [output] (anything before its `name:` line is ignored); null when it does
/// not read.
Map<String, Set<String>>? declaredCliCommands(String output) {
  final start = RegExp(r'^name: ', multiLine: true).firstMatch(output);
  if (start == null) return null;
  final Object? y;
  try {
    y = loadYaml(output.substring(start.start));
  } on YamlException {
    return null;
  }
  if (y is! YamlMap) return null;
  final commands = y['commands'];
  if (commands is! YamlMap) return {};
  return {
    for (final e in commands.entries)
      '${e.key}': {
        if (e.value is YamlMap && e.value['options'] is YamlList)
          for (final o in e.value['options'] as YamlList)
            if (o is YamlMap && o['name'] != null) '${o['name']}',
      },
  };
}

/// `docs.cli-options`: see the library documentation.
class CliOptionsRule extends CheckRule {
  const CliOptionsRule();

  @override
  String get id => 'docs.cli-options';

  @override
  int get version => 1;

  @override
  String get title =>
      'A tool\'s README command table matches its commands\' options';

  @override
  String get rationale =>
      'A command table drifts from the tool in both directions: an option '
      'added without a mention, a row citing a flag renamed away. The tool\'s '
      'own definitions are the record';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget();

  /// The tool's definitions come from running it: read live.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**'], deterministic: false);

  static const _levels = {ConfigOrigin.project};

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'heading',
      defaultValue: null,
      levels: _levels,
      description:
          'The heading text of the README section holding the command table '
          '(unset: the rule does nothing).',
    ),
    RuleParameter(
      'readme',
      defaultValue: 'README.md',
      levels: _levels,
      description: 'The README, relative to the project.',
    ),
    RuleParameter(
      'command',
      defaultValue: null,
      levels: _levels,
      description:
          'How to run the tool, run in the project with --dump-definitions '
          'appended: a list, e.g. [dart, run, bin/tool.dart].',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final heading = context.parameters['heading'];
    if (heading == null) return const [];
    final scope = context.scope.path;
    final prefix = scope.isEmpty ? '' : '$scope/';
    final dir = context.snapshot.absolute(scope);
    RuleFinding bad(String message) =>
        RuleFinding('$id.bad-setting', message, file: '${prefix}buildkit.yaml');
    final command = context.parameters['command'];
    if (heading is! String ||
        command is! List ||
        command.isEmpty ||
        command.any((c) => c is! String)) {
      return [bad('`heading` (text) and `command` (a list) are both needed')];
    }
    final readmeName = '${context.parameters['readme'] ?? 'README.md'}';
    final readmeFile = '$prefix$readmeName';
    final readmePath = File(context.snapshot.absolute(readmeFile));
    if (!readmePath.existsSync()) return [bad('no README at `$readmeName`')];
    final readme = readmePath.readAsStringSync();
    final rows = cliTableRows(readme, heading);
    if (rows == null) {
      return [bad('`$readmeName` has no heading `$heading`')];
    }
    final run = await runTool('${command.first}', [
      for (final c in command.skip(1)) '$c',
      '--dump-definitions',
    ], workingDirectory: dir);
    final declared = run.exitCode == 0 ? declaredCliCommands(run.stdout) : null;
    if (declared == null) {
      return [
        RuleFinding(
          '$id.not-run',
          '`${command.join(' ')} --dump-definitions` did not print the tool\'s '
              'definitions (exit ${run.exitCode}): '
              '${_lastLine('${run.stderr}\n${run.stdout}')}',
          file: '${prefix}buildkit.yaml',
        ),
      ];
    }
    final out = <RuleFinding>[];
    for (final c in declared.keys.toList()..sort()) {
      final named = rows[c];
      if (named == null) {
        out.add(
          RuleFinding(
            '$id.missing-row',
            'the command `$c` has no row in the table under `$heading`',
            file: readmeFile,
            evidence: c,
          ),
        );
        continue;
      }
      for (final o in declared[c]!.difference(named).toList()..sort()) {
        out.add(
          RuleFinding(
            '$id.undocumented-option',
            '`$c` declares `--$o`, which its row does not name',
            file: readmeFile,
            evidence: '$c --$o',
          ),
        );
      }
      for (final o in named.difference(declared[c]!).toList()..sort()) {
        out.add(
          RuleFinding(
            '$id.unknown-option',
            'the row of `$c` names `--$o`, which the command does not declare',
            file: readmeFile,
            evidence: '$c --$o',
          ),
        );
      }
    }
    for (final c
        in rows.keys.where((c) => !declared.containsKey(c)).toList()..sort()) {
      out.add(
        RuleFinding(
          '$id.unknown-command',
          'the table under `$heading` has a row for `$c`, which the tool does '
              'not declare',
          file: readmeFile,
          evidence: c,
        ),
      );
    }
    return out;
  }
}

String _lastLine(String output) {
  final lines = [
    for (final l in output.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  return lines.isEmpty ? 'no output' : lines.last;
}
