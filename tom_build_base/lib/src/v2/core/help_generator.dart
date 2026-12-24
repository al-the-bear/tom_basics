import 'console_markdown_zone.dart';
import 'help_topic.dart';
import 'option_definition.dart';
import 'command_definition.dart';
import 'tool_definition.dart';

/// Generates help text from tool and command definitions.
///
/// Produces markdown-styled help output that can be rendered
/// by console_markdown for ANSI-colored terminal output.
class HelpGenerator {
  /// A code span of help text: `` `lib/**/*.dart` ``.
  static final RegExp _codeSpan = RegExp(r'`([^`\n]+)`');

  /// A tool's help text ([ToolDefinition.description], a footer, a command's
  /// or option's description, a topic) as help writes it: a code span
  /// (`` `lib/**/*.dart` ``) is literal text, written without its backticks
  /// and protected from console markdown ([consoleLiteral]), so a glob keeps
  /// its asterisks and a path its underscores; the rest stays console
  /// markdown. Every help path applies it, so the text reads the same
  /// rendered, piped and in a nested tool's help.
  static String helpText(String text) =>
      text.replaceAllMapped(_codeSpan, (m) => consoleLiteral(m[1]));

  /// How a command is written on [tool]'s command line:  before it,
  /// nothing for a tool with [ToolDefinition.prefixlessCommands].
  static String _prefix(ToolDefinition? tool) =>
      tool?.prefixlessCommands ?? false ? '' : ':';

  /// Generate tool-level help text.
  ///
  /// Shows tool description, usage, global options, and available commands.
  /// If [nestedCommandNames] is provided, commands with those names are
  /// grouped under a separate "Nested Commands" section.
  static String generateToolHelp(
    ToolDefinition tool, {
    Set<String> nestedCommandNames = const {},
  }) {
    final buf = StringBuffer();

    // Header
    buf.writeln('**${tool.name}** v${tool.version}');
    buf.writeln();
    buf.writeln(helpText(tool.description));
    buf.writeln();

    // Usage
    buf.writeln('<cyan>**Usage**</cyan>');
    if (tool.mode == ToolMode.multiCommand) {
      buf.writeln(
        '  ${tool.name} [global-options] ${_prefix(tool)}command [command-options]',
      );
    } else {
      buf.writeln('  ${tool.name} [options]');
    }
    buf.writeln();

    // Global options
    if (tool.allGlobalOptions.isNotEmpty) {
      buf.writeln('<yellow>**Global Options**</yellow>');
      _writeOptions(buf, tool.allGlobalOptions);
      buf.writeln();
    }

    // Split commands into native, grouped and nested
    final nativeCommands = <CommandDefinition>[];
    final nestedCommands = <CommandDefinition>[];
    final grouped = <String, List<CommandDefinition>>{};
    for (final cmd in tool.visibleCommands) {
      if (nestedCommandNames.contains(cmd.name)) {
        nestedCommands.add(cmd);
      } else if (cmd.group != null) {
        (grouped[cmd.group!] ??= []).add(cmd);
      } else {
        nativeCommands.add(cmd);
      }
    }

    // Native commands
    if (nativeCommands.isNotEmpty) {
      buf.writeln('<green>**Commands**</green>');
      for (final cmd in nativeCommands) {
        final aliasStr = cmd.aliases.isNotEmpty
            ? ' (${cmd.aliases.join(', ')})'
            : '';
        buf.writeln('  ${_prefix(tool)}${cmd.name}$aliasStr');
        buf.writeln('      ${helpText(cmd.description)}');
      }
      buf.writeln();
    }

    // Grouped commands, each group under its own heading
    for (final MapEntry(key: heading, value: cmds) in grouped.entries) {
      buf.writeln('<green>**$heading**</green>');
      for (final cmd in cmds) {
        final aliasStr = cmd.aliases.isNotEmpty
            ? ' (${cmd.aliases.join(', ')})'
            : '';
        buf.writeln('  ${_prefix(tool)}${cmd.name}$aliasStr');
        buf.writeln('      ${helpText(cmd.description)}');
      }
      buf.writeln();
    }

    // Nested commands (from wired tools)
    if (nestedCommands.isNotEmpty) {
      buf.writeln('<green>**Nested Commands**</green>');
      for (final cmd in nestedCommands) {
        buf.writeln('  ${_prefix(tool)}${cmd.name}');
        buf.writeln('      ${helpText(cmd.description)}');
      }
      buf.writeln();
    }

    if (nativeCommands.isNotEmpty ||
        grouped.isNotEmpty ||
        nestedCommands.isNotEmpty) {
      buf.writeln(
        helpText(
          '  Use `${tool.name} ${_prefix(tool)}command --help` for '
          'command-specific help.',
        ),
      );
      buf.writeln();
    }

    // Help topics
    if (tool.helpTopics.isNotEmpty) {
      buf.writeln('<magenta>**Help Topics**</magenta>');
      for (final topic in tool.helpTopics) {
        buf.writeln('  ${topic.name.padRight(20)} ${helpText(topic.summary)}');
      }
      buf.writeln();
      buf.writeln(
        helpText('  Use `${tool.name} help <topic>` for detailed information.'),
      );
      buf.writeln();
    }

    // Footer
    if (tool.helpFooter != null) {
      buf.writeln(helpText(tool.helpFooter!));
    }

    return buf.toString();
  }

  /// Generate command-level help text.
  ///
  /// Shows command description, usage, and all options including
  /// inherited traversal options.
  static String generateCommandHelp(
    CommandDefinition command, {
    ToolDefinition? tool,
  }) {
    final buf = StringBuffer();
    final toolName = tool?.name ?? 'tool';

    // Header
    final prefix = _prefix(tool);
    buf.writeln('**$prefix${command.name}**');
    if (command.aliases.isNotEmpty) {
      buf.writeln(
        'Aliases: ${command.aliases.map((a) => '$prefix$a').join(', ')}',
      );
    }
    buf.writeln();
    buf.writeln(helpText(command.description));
    buf.writeln();
    if (command.details != null) {
      buf.writeln(command.details!.trimRight());
      buf.writeln();
    }

    // Usage
    buf.writeln('<cyan>**Usage**</cyan>');
    buf.writeln(
      '  $toolName [global-options] $prefix${command.name} [options]',
    );
    buf.writeln();

    // Command options
    if (command.options.isNotEmpty) {
      buf.writeln('<yellow>**Command Options**</yellow>');
      _writeOptions(buf, command.options);
      buf.writeln();
    }

    // Traversal options
    if (command.supportsProjectTraversal) {
      buf.writeln('<yellow>**Project Traversal Options**</yellow>');
      _writeOptions(buf, projectTraversalOptions);
      buf.writeln();
    }

    if (command.supportsGitTraversal) {
      buf.writeln('<yellow>**Git Traversal Options**</yellow>');
      _writeOptions(buf, gitTraversalOptions);
      buf.writeln();
    }

    // Per-command filters
    if (command.supportsPerCommandFilter) {
      buf.writeln(
        '<dim>This command supports per-command --project and --exclude filters.</dim>',
      );
      buf.writeln();
    }

    // Nature requirements
    if (command.requiredNatures != null &&
        command.requiredNatures!.isNotEmpty) {
      buf.writeln(
        '<dim>Requires: ${command.requiredNatures!.map(_natureName).join(', ')}</dim>',
      );
      buf.writeln();
    }

    // Common meta-options
    buf.writeln('<dim>**Common Options**</dim>');
    buf.writeln('  -h, --help                  Show this help');
    buf.writeln('  -v, --verbose               Verbose output');
    if (tool?.features.dryRun ?? false) {
      buf.writeln('  -n, --dry-run               Show what would be done');
    }
    buf.writeln();

    // Exit codes
    if (command.exitCodes != null && command.exitCodes!.isNotEmpty) {
      buf.writeln('<cyan>**Exit Codes**</cyan>');
      final codes = command.exitCodes!.keys.toList()..sort();
      for (final code in codes) {
        buf.writeln('  $code  ${command.exitCodes![code]}');
      }
      buf.writeln();
    }

    // Examples
    if (command.examples.isNotEmpty) {
      buf.writeln('<green>**Examples**</green>');
      for (final example in command.examples) {
        buf.writeln('  ${consoleLiteral(example)}');
      }
      buf.writeln();
    }

    return buf.toString();
  }

  /// Generate help text for a help topic.
  static String generateTopicHelp(HelpTopic topic, {ToolDefinition? tool}) {
    final buf = StringBuffer();
    if (tool != null) {
      buf.writeln('**${tool.name}** v${tool.version}');
      buf.writeln();
    }
    final toolName = tool?.name ?? 'tool';
    buf.write(helpText(topic.content.replaceAll('{TOOL}', toolName)));
    return buf.toString();
  }

  /// Generate a short usage summary for error messages.
  static String generateUsageSummary(ToolDefinition tool) {
    final buf = StringBuffer();
    buf.writeln('Usage: ${tool.name} [options]');
    if (tool.mode == ToolMode.multiCommand && tool.commands.isNotEmpty) {
      final cmdNames = tool.visibleCommands
          .take(5)
          .map((c) => '${_prefix(tool)}${c.name}')
          .join(', ');
      buf.writeln(
        'Commands: $cmdNames${tool.visibleCommands.length > 5 ? '...' : ''}',
      );
    }
    buf.writeln();
    buf.writeln('Use --help for more information.');
    return buf.toString();
  }

  /// Generate option help for a single option.
  static String generateOptionHelp(OptionDefinition option) {
    final buf = StringBuffer();
    buf.write('  ');

    // Short form
    if (option.abbr != null) {
      buf.write('-${option.abbr}');
      if (option.type != OptionType.flag) {
        buf.write(' <${option.valueName ?? 'value'}>');
      }
      buf.write(', ');
    }

    // Long form
    buf.write('--${option.name}');
    if (option.type != OptionType.flag) {
      buf.write('=<${option.valueName ?? 'value'}>');
    }

    // Description
    buf.writeln();
    buf.write('      ${helpText(option.description)}');

    // Default value
    if (option.defaultValue != null) {
      buf.write(' (default: ${option.defaultValue})');
    }

    buf.writeln();
    return buf.toString();
  }

  /// The column an option's description starts at.
  static const _optionColumn = 30;

  /// Write options in formatted help style.
  static void _writeOptions(StringBuffer buf, List<OptionDefinition> options) {
    for (final opt in options.where((o) => !o.hidden)) {
      final shortPart = opt.abbr != null ? '-${opt.abbr}, ' : '    ';
      final longPart = '--${opt.name}';

      final valuePart = opt.type != OptionType.flag
          ? '=<${opt.valueName ?? 'value'}>'
          : '';

      final optStr = '$shortPart$longPart$valuePart';
      // An option wider than the column would run into its description:
      // the description goes on the next line, at the column.
      buf.write(
        optStr.length < _optionColumn - 2
            ? '  ${optStr.padRight(_optionColumn - 2)}'
            : '  $optStr\n${' ' * _optionColumn}',
      );
      // A default the reader cannot see in --help is a trap, and the opt-out
      // form of a negatable flag is the only way to turn a default-on flag off.
      final suffix = StringBuffer();
      if (opt.type == OptionType.flag && opt.defaultValue != null) {
        suffix.write(' (default: ${opt.defaultValue == 'true' ? 'on' : 'off'}');
        if (opt.negatable) suffix.write('; --no-${opt.name} to disable');
        suffix.write(')');
      } else if (opt.type == OptionType.flag && opt.negatable) {
        suffix.write(' (--no-${opt.name} to disable)');
      }
      buf.writeln('${helpText(opt.description)}$suffix');

      if (opt.defaultValue != null) {
        buf.writeln('${' ' * _optionColumn}Default: ${opt.defaultValue}');
      }
      final allowed = opt.allowedValues;
      if (allowed != null && allowed.isNotEmpty) {
        buf.writeln('${' ' * _optionColumn}One of: ${allowed.join(', ')}');
      }
    }
  }

  /// Get human-readable name for a nature type.
  static String _natureName(Type type) {
    final name = type.toString();
    // Convert DartProjectFolder -> Dart Project
    return name
        .replaceAll('Folder', '')
        .replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m.group(1)}')
        .trim();
  }
}

/// ANSI color codes for terminal output.
///
/// These can be embedded in help text for direct rendering,
/// or stripped for plain-text output.
class AnsiColors {
  static const reset = '\x1B[0m';
  static const bold = '\x1B[1m';
  static const dim = '\x1B[2m';
  static const red = '\x1B[31m';
  static const green = '\x1B[32m';
  static const yellow = '\x1B[33m';
  static const blue = '\x1B[34m';
  static const magenta = '\x1B[35m';
  static const cyan = '\x1B[36m';
  static const white = '\x1B[37m';

  const AnsiColors._();

  /// Wrap text with a color code.
  static String wrap(String text, String color) => '$color$text$reset';

  /// Strip all ANSI codes from text.
  static String strip(String text) {
    return text.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');
  }
}
