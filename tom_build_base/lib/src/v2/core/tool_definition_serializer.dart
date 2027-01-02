import 'dart:convert';

import '../folder/fs_folder.dart';
import '../folder/natures/declared_natures.dart';
import '../folder/natures/dart_project_folder.dart';
import '../folder/natures/buildkit_folder.dart';
import '../folder/natures/extension_folder.dart';
import '../folder/natures/git_folder.dart';
import '../folder/natures/language_folders.dart';
import 'command_definition.dart';
import 'option_definition.dart';
import 'tool_definition.dart';

/// Serializes a [ToolDefinition] tree to YAML format.
///
/// Used by the `--dump-definitions` flag to output all native commands,
/// options, and metadata. The host tool calls this on nested tools to
/// auto-discover their definitions.
///
/// ```dart
/// final yaml = ToolDefinitionSerializer.toYaml(myToolDefinition);
/// print(yaml);
/// ```
class ToolDefinitionSerializer {
  /// Serialize a [ToolDefinition] to YAML string.
  ///
  /// Includes all tool metadata, global options, and command definitions.
  /// Does NOT include commands added via tool wiring — those are the
  /// host tool's concern.
  static String toYaml(ToolDefinition tool) {
    final buf = StringBuffer();

    // Tool metadata
    buf.writeln('name: ${tool.name}');
    buf.writeln('version: ${tool.version}');
    buf.writeln('description: ${_yamlString(tool.description)}');
    buf.writeln('mode: ${_modeToString(tool.mode)}');
    buf.writeln('config_name: ${tool.configName}');
    buf.writeln('pipeline_name: ${tool.pipelineName}');

    // Features
    buf.writeln('features:');
    buf.writeln('  project_traversal: ${tool.features.projectTraversal}');
    buf.writeln('  git_traversal: ${tool.features.gitTraversal}');
    buf.writeln('  recursive_scan: ${tool.features.recursiveScan}');
    buf.writeln('  interactive_mode: ${tool.features.interactiveMode}');
    buf.writeln('  dry_run: ${tool.features.dryRun}');
    buf.writeln('  json_output: ${tool.features.jsonOutput}');
    buf.writeln('  verbose: ${tool.features.verbose}');

    // Natures
    if (tool.requiredNatures != null && tool.requiredNatures!.isNotEmpty) {
      buf.writeln(
        'required_natures: [${tool.requiredNatures!.map(_typeToString).join(', ')}]',
      );
    }
    final toolWorksWith = _naturesList(
      tool.worksWithNatures,
      tool.worksWithNatureNames,
    );
    if (toolWorksWith != null) {
      buf.writeln('works_with_natures: $toolWorksWith');
    }
    if (tool.natureDeclarations.isNotEmpty) {
      // JSON is YAML: the declarations in one line, read back as they are.
      buf.writeln(
        'natures: ${jsonEncode({for (final d in tool.natureDeclarations) d.name: d.toMap()})}',
      );
    }

    // Global options (tool-specific, not the common ones)
    if (tool.globalOptions.isNotEmpty) {
      buf.writeln('global_options:');
      for (final opt in tool.globalOptions) {
        buf.writeln('  - ${_optionToYamlInline(opt)}');
      }
    } else {
      buf.writeln('global_options: []');
    }

    // Commands
    if (tool.commands.isNotEmpty) {
      buf.writeln('commands:');
      for (final cmd in tool.commands) {
        _writeCommand(buf, cmd);
      }
    } else if (tool.mode == ToolMode.singleCommand ||
        tool.mode == ToolMode.hybrid) {
      // For single-command tools, there are no sub-commands
      // but we still output an empty commands section for consistency
      buf.writeln('commands: {}');
    }

    return buf.toString();
  }

  /// Parse YAML output from `--dump-definitions` back into a
  /// [ToolDefinition].
  ///
  /// This is used by the host tool to parse the nested tool's definition
  /// response for wiring purposes.
  static ToolDefinition fromYaml(String yaml) {
    // Use simple line-by-line parsing to avoid yaml package dependency
    // in the serializer itself (the yaml package parses YamlMap, not Map).
    // For a robust implementation, the caller should use the yaml package.
    throw UnimplementedError(
      'Use ToolDefinitionParser.fromYamlMap() with a parsed YAML map instead',
    );
  }

  /// Parse a YAML map (from the `yaml` package) into a [ToolDefinition].
  ///
  /// Used by the wiring loader to parse `--dump-definitions` output.
  static ToolDefinition fromYamlMap(Map<dynamic, dynamic> map) {
    final name = map['name'] as String? ?? '';
    final version = map['version']?.toString() ?? '1.0.0';
    final description = map['description'] as String? ?? '';
    final mode = _modeFromString(map['mode'] as String? ?? 'multi_command');
    final configName = map['config_name']?.toString();
    final pipelineName = map['pipeline_name']?.toString();

    // Parse features
    final featMap = map['features'];
    final features = featMap is Map
        ? NavigationFeatures(
            projectTraversal: featMap['project_traversal'] == true,
            gitTraversal: featMap['git_traversal'] == true,
            recursiveScan: featMap['recursive_scan'] == true,
            interactiveMode: featMap['interactive_mode'] == true,
            dryRun: featMap['dry_run'] == true,
            jsonOutput: featMap['json_output'] == true,
            verbose: featMap['verbose'] == true,
          )
        : const NavigationFeatures();

    // Parse global options
    final globalOptsList = map['global_options'];
    final globalOptions = <OptionDefinition>[];
    if (globalOptsList is List) {
      for (final optMap in globalOptsList) {
        if (optMap is Map) {
          globalOptions.add(_optionFromMap(optMap));
        }
      }
    }

    // Parse natures
    final worksWithNatures = _parseNaturesList(map['works_with_natures']);
    final requiredNatures = _parseNaturesList(map['required_natures']);
    final natureDeclarations = NatureDeclaration.parseAll(
      map['natures'],
      source: name,
    );

    // Parse commands
    final commandsMap = map['commands'];
    final commands = <CommandDefinition>[];
    if (commandsMap is Map) {
      for (final entry in commandsMap.entries) {
        final cmdName = entry.key.toString();
        final cmdMap = entry.value;
        if (cmdMap is Map) {
          commands.add(_commandFromMap(cmdName, cmdMap));
        }
      }
    }

    return ToolDefinition(
      name: name,
      version: version,
      description: description,
      mode: mode,
      configName: configName,
      pipelineName: pipelineName,
      features: features,
      globalOptions: globalOptions,
      commands: commands,
      worksWithNatures: worksWithNatures,
      worksWithNatureNames: _parseNatureNames(map['works_with_natures']),
      natureDeclarations: natureDeclarations,
      requiredNatures: requiredNatures.isEmpty ? null : requiredNatures,
    );
  }

  // --- Private helpers ---

  /// `works_with_natures` as written: nature types, then nature names; null
  /// when both are empty.
  static String? _naturesList(Set<Type> types, Set<String> names) {
    if (types.isEmpty && names.isEmpty) return null;
    return '[${[...types.map(_typeToString), ...names].join(', ')}]';
  }

  static void _writeCommand(StringBuffer buf, CommandDefinition cmd) {
    buf.writeln('  ${cmd.name}:');
    buf.writeln('    description: ${_yamlString(cmd.description)}');

    if (cmd.aliases.isNotEmpty) {
      buf.writeln('    aliases: [${cmd.aliases.join(', ')}]');
    }

    if (cmd.options.isNotEmpty) {
      buf.writeln('    options:');
      for (final opt in cmd.options) {
        buf.writeln('      - ${_optionToYamlInline(opt)}');
      }
    }

    if (cmd.requiredNatures != null && cmd.requiredNatures!.isNotEmpty) {
      buf.writeln(
        '    required_natures: [${cmd.requiredNatures!.map(_typeToString).join(', ')}]',
      );
    }
    final worksWith = _naturesList(
      cmd.worksWithNatures,
      cmd.worksWithNatureNames,
    );
    if (worksWith != null) buf.writeln('    works_with_natures: $worksWith');

    if (cmd.hidden) {
      buf.writeln('    hidden: true');
    }
  }

  static String _optionToYamlInline(OptionDefinition opt) {
    final parts = <String>['name: ${opt.name}'];

    if (opt.abbr != null) {
      parts.add('abbr: ${opt.abbr}');
    }

    parts.add('type: ${_optionTypeToString(opt.type)}');
    parts.add('description: ${_yamlString(opt.description)}');

    if (opt.defaultValue != null) {
      parts.add('default: ${_yamlString(opt.defaultValue!)}');
    }
    if (opt.valueName != null) {
      parts.add('value_name: ${opt.valueName}');
    }
    if (opt.mandatory) {
      parts.add('mandatory: true');
    }
    if (opt.negatable) {
      parts.add('negatable: true');
    }
    if (opt.hidden) {
      parts.add('hidden: true');
    }
    if (opt.splitCommas) {
      parts.add('split_commas: true');
    }
    if (opt.allowedValues != null && opt.allowedValues!.isNotEmpty) {
      parts.add('allowed: [${opt.allowedValues!.join(', ')}]');
    }

    return '{ ${parts.join(', ')} }';
  }

  static CommandDefinition _commandFromMap(
    String name,
    Map<dynamic, dynamic> map,
  ) {
    final description = map['description'] as String? ?? '';

    // Aliases
    final aliasesList = map['aliases'];
    final aliases = <String>[];
    if (aliasesList is List) {
      for (final a in aliasesList) {
        aliases.add(a.toString());
      }
    }

    // Options
    final optsList = map['options'];
    final options = <OptionDefinition>[];
    if (optsList is List) {
      for (final optMap in optsList) {
        if (optMap is Map) {
          options.add(_optionFromMap(optMap));
        }
      }
    }

    final hidden = map['hidden'] == true;
    final requiredNatures = _parseNaturesList(map['required_natures']);

    return CommandDefinition(
      name: name,
      description: description,
      aliases: aliases,
      options: options,
      worksWithNatures: _parseNaturesList(map['works_with_natures']),
      worksWithNatureNames: _parseNatureNames(map['works_with_natures']),
      requiredNatures: requiredNatures.isEmpty ? null : requiredNatures,
      hidden: hidden,
    );
  }

  static OptionDefinition _optionFromMap(Map<dynamic, dynamic> map) {
    final name = map['name'] as String? ?? '';
    final abbr = map['abbr'] as String?;
    final description = map['description'] as String? ?? '';
    final typeStr = map['type'] as String? ?? 'flag';
    final type = _optionTypeFromString(typeStr);
    final defaultValue = map['default']?.toString();
    final valueName = map['value_name'] as String?;
    final mandatory = map['mandatory'] == true;
    final negatable = map['negatable'] == true;
    final hidden = map['hidden'] == true;
    final splitCommas = map['split_commas'] == true;

    final allowedList = map['allowed'];
    final allowedValues = allowedList is List
        ? allowedList.map((e) => e.toString()).toList()
        : null;

    return OptionDefinition(
      name: name,
      abbr: abbr,
      description: description,
      type: type,
      defaultValue: defaultValue,
      valueName: valueName,
      mandatory: mandatory,
      negatable: negatable,
      hidden: hidden,
      allowedValues: allowedValues,
      splitCommas: splitCommas,
    );
  }

  static String _modeToString(ToolMode mode) {
    switch (mode) {
      case ToolMode.multiCommand:
        return 'multi_command';
      case ToolMode.singleCommand:
        return 'single_command';
      case ToolMode.hybrid:
        return 'hybrid';
    }
  }

  static ToolMode _modeFromString(String str) {
    switch (str) {
      case 'multi_command':
        return ToolMode.multiCommand;
      case 'single_command':
        return ToolMode.singleCommand;
      case 'hybrid':
        return ToolMode.hybrid;
      default:
        return ToolMode.multiCommand;
    }
  }

  static String _optionTypeToString(OptionType type) {
    switch (type) {
      case OptionType.flag:
        return 'flag';
      case OptionType.option:
        return 'option';
      case OptionType.multiOption:
        return 'multi';
    }
  }

  static OptionType _optionTypeFromString(String str) {
    switch (str) {
      case 'flag':
        return OptionType.flag;
      case 'option':
        return OptionType.option;
      case 'multi':
        return OptionType.multiOption;
      default:
        return OptionType.flag;
    }
  }

  static String _typeToString(Type type) => type.toString();

  /// Parse a string name to a Type for natures.
  static Type? _stringToType(String name) {
    switch (name) {
      case 'FsFolder':
        return FsFolder;
      case 'DartProjectFolder':
        return DartProjectFolder;
      case 'FlutterProjectFolder':
        return FlutterProjectFolder;
      case 'DartConsoleFolder':
        return DartConsoleFolder;
      case 'DartPackageFolder':
        return DartPackageFolder;
      case 'VsCodeExtensionFolder':
        return VsCodeExtensionFolder;
      case 'BuildRunnerFolder':
        return BuildRunnerFolder;
      case 'BuildkitMasterFolder':
        return BuildkitMasterFolder;
      case 'DeclaredNatureFolder':
        return DeclaredNatureFolder;
      case 'GitFolder':
        return GitFolder;
      case 'BuildkitFolder':
        return BuildkitFolder;
      case 'TypeScriptFolder':
        return TypeScriptFolder;
      case 'LanguageProjectFolder':
        return LanguageProjectFolder;
      case 'JavaScriptFolder':
        return JavaScriptFolder;
      case 'PythonFolder':
        return PythonFolder;
      case 'JavaFolder':
        return JavaFolder;
      case 'GoFolder':
        return GoFolder;
      case 'RustFolder':
        return RustFolder;
      case 'ScalaFolder':
        return ScalaFolder;
      case 'NativeProjectFolder':
        return NativeProjectFolder;
      case 'CFolder':
        return CFolder;
      case 'CppFolder':
        return CppFolder;
      default:
        return null;
    }
  }

  /// Parse a list of nature type names to a `Set<Type>`.
  static Set<Type> _parseNaturesList(dynamic list) {
    if (list is! List) return {};
    final result = <Type>{};
    for (final item in list) {
      final type = _stringToType(item.toString());
      if (type != null) result.add(type);
    }
    return result;
  }

  /// The entries of a `works_with_natures` list written as nature names
  /// (lower case, as [natureName] and declarations write them; a type name
  /// starts upper case): [CommandDefinition.worksWithNatureNames].
  static Set<String> _parseNatureNames(dynamic list) {
    if (list is! List) return {};
    return {
      for (final item in list)
        if (RegExp(r'^[a-z][a-z0-9_-]*$').hasMatch('$item')) '$item',
    };
  }

  /// Escape a string for YAML output.
  ///
  /// Wraps in quotes if the string contains special YAML characters.
  /// [value] as a YAML scalar that reads back as exactly [value], in block
  /// and in flow context alike (option descriptions are written inside
  /// `{ ... }`): plain when nothing in it means something to YAML, else
  /// double-quoted with backslash, quote and control characters escaped.
  static String _yamlString(String value) {
    if (_isPlainSafe(value)) return value;
    final escaped = value
        .replaceAll('\\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return '"$escaped"';
  }

  /// Characters that end or change a plain scalar somewhere: flow
  /// indicators, comment and mapping markers, quotes, escapes, line breaks.
  static final _unsafeChars = RegExp(r'''[:#,\[\]{}"'\\\n\r\t]''');

  /// Characters that start something other than a plain scalar.
  static final _unsafeStart = RegExp(r'^[-?:&*!|>%@`\s]');

  /// Plain scalars YAML reads as another type.
  static final _reserved = RegExp(
    r'^(?:true|false|yes|no|on|off|null|~|[-+]?(?:\d[\d_]*(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?|0x[0-9a-fA-F]+|0o[0-7]+|[-+]?\.(?:inf|Inf|INF)|\.(?:nan|NaN|NAN))$',
    caseSensitive: false,
  );

  static bool _isPlainSafe(String value) =>
      value.isNotEmpty &&
      !value.endsWith(' ') &&
      !_unsafeChars.hasMatch(value) &&
      !_unsafeStart.hasMatch(value) &&
      !_reserved.hasMatch(value);
}
