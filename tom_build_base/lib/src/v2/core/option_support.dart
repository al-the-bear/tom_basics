/// The options a tool's command line may name, and the messages for one it
/// may not (build_tom unkopt1).
library;

import 'dart:math' as math;

import 'command_definition.dart';
import 'option_definition.dart';
import 'tool_definition.dart';

/// What a tool supports on its command line: exactly the options its help
/// lists — [ToolDefinition.allGlobalOptions] (the tool's own global options
/// and the framework options its features give) and each command's own
/// options — under their names and abbreviations, a declared negatable flag
/// also as `--no-<flag>`, and `-?` for `--help`.
///
/// An option outside it would be stored and ignored, so the run would report
/// success for something it did not do; [CliArgParser] refuses it instead.
class OptionSupport {
  /// The support of [tool].
  OptionSupport(this.tool);

  /// The tool whose command line is checked.
  final ToolDefinition tool;

  late final Set<String> _global = {
    '?',
    for (final opt in tool.allGlobalOptions) ..._names(opt),
  };

  /// Whether [name] (a long name, or a letter without a long form) is one of
  /// the tool's global options.
  bool supportsGlobally(String name) => _global.contains(name);

  /// Whether [command] declares [name] (its name, abbreviation or the
  /// `no-` form of a negatable flag).
  bool commandSupports(CommandDefinition command, String name) =>
      command.options.any((opt) => _names(opt).contains(name));

  /// The commands of the tool that declare [name].
  List<CommandDefinition> commandsDeclaring(String name) => [
    for (final cmd in tool.commands)
      if (commandSupports(cmd, name)) cmd,
  ];

  /// The refusal of [name], given before any command, that neither the tool
  /// nor any command declares.
  String unknownForTool(String name) =>
      '`${tool.name}` has no option `${dashed(name)}`.'
      '${_suggestion(name, [..._global, for (final cmd in tool.commands)
        for (final opt in cmd.options) ..._names(opt)])}'
      ' Its options: `${tool.name} --help`.';

  /// The refusal of [name], given after [command], that neither [command]
  /// nor the tool declares.
  String unknownForCommand(CommandDefinition command, String name) =>
      '`:${command.name}` has no option `${dashed(name)}`.'
      '${_suggestion(name, [..._global, for (final opt in command.options) ..._names(opt)])}'
      ' Its options: `${tool.name} :${command.name} --help`.';

  /// The refusal of [name], given before the commands, that only commands
  /// other than [runCommands] declare.
  String notForCommands(String name, List<CommandDefinition> runCommands) {
    final owners = commandsDeclaring(name).map((c) => '`:${c.name}`');
    final run = runCommands.map((c) => '`:${c.name}`').join(', ');
    return '`${dashed(name)}` is an option of ${owners.join(', ')}, not of '
        '$run. Their options: `${tool.name} :${runCommands.first.name} '
        '--help`.';
  }

  /// [name] as it is written: `-x` for a letter, `--name` otherwise.
  static String dashed(String name) => name.length == 1 ? '-$name' : '--$name';

  static Iterable<String> _names(OptionDefinition opt) sync* {
    yield opt.name;
    if (opt.abbr != null) yield opt.abbr!;
    if (opt.type == OptionType.flag && opt.negatable) yield 'no-${opt.name}';
  }

  /// ` Did you mean `--x`?` for the long name closest to [name], when one
  /// is close enough to be a typo of it; else empty.
  static String _suggestion(String name, Iterable<String> candidates) {
    if (name.length < 2) return '';
    String? best;
    var bestDistance = math.max(1, math.min(3, (name.length / 3).ceil())) + 1;
    for (final candidate in candidates.toSet()) {
      if (candidate.length < 2) continue;
      final d = _distance(name, candidate);
      if (d < bestDistance) {
        best = candidate;
        bestDistance = d;
      }
    }
    return best == null ? '' : ' Did you mean `--$best`?';
  }

  /// The Levenshtein distance of [a] and [b].
  static int _distance(String a, String b) {
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        current[j] = math.min(
          math.min(current[j - 1] + 1, previous[j] + 1),
          previous[j - 1] + cost,
        );
      }
      previous = current;
    }
    return previous[b.length];
  }
}
