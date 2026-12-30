/// The typed `checks:` section (part Rules): parameters, severities, rules
/// switched off and exceptions, each off entry and exception with its
/// reason.
library;

import 'project_tools.dart' show toolNamePattern;
import 'schemas/checks_schema.dart';

/// What reading a build file found wrong: the entry is left out, the rest
/// of the file is read.
class ConfigProblem {
  const ConfigProblem(this.file, this.key, this.message);

  /// The file, relative to the root with `/`.
  final String file;

  /// Where in the file (`checks.exceptions[2]`).
  final String key;
  final String message;

  @override
  String toString() => '$file: $key: $message';
}

/// The severity of a rule's findings.
enum CheckSeverity { error, warning, note }

/// One exception of `checks: exceptions:`.
class CheckException {
  const CheckException({
    required this.rule,
    required this.reason,
    this.path,
    this.match,
    this.count,
    this.until,
    this.todo,
  });

  /// The rule whose findings are exempted.
  final String rule;

  /// Why.
  final String reason;

  /// A glob of the paths exempted (relative to the file's level).
  final String? path;

  /// The finding's subject exempted.
  final String? match;

  /// The exact number of findings exempted in [path].
  final int? count;

  /// The date the exception ends.
  final DateTime? until;

  /// The todo that ends it (`<quest>/<id>`).
  final String? todo;
}

/// A rule of `checks: scripts:`: a D4rt script with its declaration.
class ScriptRuleDeclaration {
  const ScriptRuleDeclaration({
    required this.rule,
    required this.script,
    required this.title,
    this.rationale = '',
    this.version = 1,
    this.inputs = const [],
    this.deterministic = true,
    this.severity,
    this.applies,
    this.parameters = const {},
  });

  final String rule;

  /// The script, relative to the declaring file's folder (in a scope, to
  /// the repository).
  final String script;
  final String title;
  final String rationale;
  final int version;

  /// Globs relative to the scope.
  final List<String> inputs;
  final bool deterministic;
  final CheckSeverity? severity;

  /// The eval callback that says where the rule applies.
  final String? applies;

  /// Parameter defaults.
  final Map<String, Object?> parameters;
}

/// A rule of `checks: tools:`: a program of a project's `tools:` section
/// run as a check, with its declaration. It passes when the program exits 0;
/// any other exit is a finding carrying the program's last lines.
class ToolRuleDeclaration {
  const ToolRuleDeclaration({
    required this.rule,
    required this.tool,
    required this.title,
    this.project,
    this.args = const [],
    this.rationale = '',
    this.version = 1,
    this.inputs = const [],
    this.deterministic = true,
    this.severity,
    this.applies,
  });

  final String rule;

  /// The program: a name of the `tools:` section of [project]'s
  /// `buildkit.yaml` (in a `buildkit.yaml`, its own project's).
  final String tool;

  /// The project declaring [tool] (its id, or its path relative to the
  /// declaring scope); null in a `buildkit.yaml`: that project.
  final String? project;

  /// The arguments that make the program check (e.g. `--check`).
  final List<String> args;
  final String title;
  final String rationale;
  final int version;

  /// Globs relative to the scope: the cache key covers them and the
  /// program's sources.
  final List<String> inputs;
  final bool deterministic;
  final CheckSeverity? severity;

  /// The eval callback that says where the rule applies.
  final String? applies;
}

/// A `checks:` section, typed. Entries that break its rules are left out
/// and reported as [ConfigProblem]s by [ChecksConfig.read].
class ChecksConfig {
  const ChecksConfig({
    this.settings = const {},
    this.severity = const {},
    this.off = const {},
    this.exceptions = const [],
    this.when = const {},
    this.scripts = const {},
    this.tools = const {},
  });

  /// No section.
  static const empty = ChecksConfig();

  /// Parameters per rule.
  final Map<String, Map<String, Object?>> settings;

  /// Severities per rule.
  final Map<String, CheckSeverity> severity;

  /// Rules switched off, each with its reason.
  final Map<String, String> off;
  final List<CheckException> exceptions;

  /// Conditions per rule (eval callbacks): where false, the rule is skipped.
  final Map<String, String> when;

  /// Rules of this level written as D4rt scripts.
  final Map<String, ScriptRuleDeclaration> scripts;

  /// Rules of this level that run a program of a project's `tools:`.
  final Map<String, ToolRuleDeclaration> tools;

  bool get isEmpty =>
      settings.isEmpty &&
      severity.isEmpty &&
      off.isEmpty &&
      exceptions.isEmpty &&
      when.isEmpty &&
      scripts.isEmpty &&
      tools.isEmpty;

  /// Reads [raw] (the section's YAML value) of [file]; [key] is where the
  /// section is (`checks`, `scopes[1].checks`). What breaks the section's
  /// rules goes to [problems] and is left out.
  static ChecksConfig read(
    Object? raw, {
    required String file,
    String key = checksKey,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return empty;
    void problem(String at, String message) =>
        problems.add(ConfigProblem(file, at, message));
    if (raw is! Map) {
      problem(key, 'not a mapping');
      return empty;
    }
    for (final k in raw.keys) {
      if (!const {
        'settings',
        'severity',
        'off',
        'exceptions',
        'when',
        'scripts',
        'tools',
      }.contains(k)) {
        problem('$key.$k', 'unknown key');
      }
    }
    return ChecksConfig(
      settings: _settings(raw['settings'], '$key.settings', problem),
      severity: _severity(raw['severity'], '$key.severity', problem),
      off: _off(raw['off'], '$key.off', problem),
      exceptions: _exceptions(raw['exceptions'], '$key.exceptions', problem),
      when: _byRule(raw['when'], '$key.when', problem, (v, at) {
        if (v is String && v.trim().isNotEmpty) return v;
        problem(at, 'a condition is a D4rt expression');
        return null;
      }),
      scripts: _byRule(
        raw['scripts'],
        '$key.scripts',
        problem,
        (v, at) => _script(v, at, problem),
      ),
      tools: _byRule(
        raw['tools'],
        '$key.tools',
        problem,
        (v, at) => _tool(v, at, problem),
      ),
    );
  }

  static ToolRuleDeclaration? _tool(
    Object? raw,
    String at,
    void Function(String, String) problem,
  ) {
    if (raw is! Map) {
      problem(at, 'not a mapping');
      return null;
    }
    const known = {
      'tool',
      'project',
      'args',
      'title',
      'rationale',
      'version',
      'inputs',
      'deterministic',
      'severity',
      'applies',
    };
    final tool = raw['tool'];
    final title = raw['title'];
    final version = raw['version'] ?? 1;
    final inputs = raw['inputs'] ?? const <Object?>[];
    final args = raw['args'] ?? const <Object?>[];
    final severity = raw['severity'];
    final project = raw['project'];
    final errors = [
      for (final k in raw.keys)
        if (!known.contains(k)) 'unknown key `$k`',
      if (tool is! String || !RegExp(toolNamePattern).hasMatch(tool))
        '`tool` is no tool name (lower case, digits, - and _)',
      if (project != null && (project is! String || project.trim().isEmpty))
        '`project` is no project id or path',
      if (title is! String || title.trim().isEmpty) 'a tool rule has a title',
      if (version is! int || version < 1) '`version` is no whole number from 1',
      if (inputs is! List) '`inputs` is no list',
      if (args is! List) '`args` is no list',
      if (severity != null && !severityNames.contains(severity))
        '`severity` is not one of ${severityNames.join(', ')}',
    ];
    if (errors.isNotEmpty) {
      for (final message in errors) {
        problem(at, message);
      }
      return null;
    }
    return ToolRuleDeclaration(
      rule: at.split('.tools.').last,
      tool: tool as String,
      project: project as String?,
      args: [for (final a in args as List) '$a'],
      title: title as String,
      rationale: raw['rationale']?.toString() ?? '',
      version: version as int,
      inputs: [for (final i in inputs as List) '$i'],
      deterministic: raw['deterministic'] != false,
      severity: severity == null
          ? null
          : CheckSeverity.values.byName(severity as String),
      applies: raw['applies']?.toString(),
    );
  }

  static ScriptRuleDeclaration? _script(
    Object? raw,
    String at,
    void Function(String, String) problem,
  ) {
    if (raw is! Map) {
      problem(at, 'not a mapping');
      return null;
    }
    const known = {
      'script',
      'title',
      'rationale',
      'version',
      'inputs',
      'deterministic',
      'severity',
      'applies',
      'parameters',
    };
    final script = raw['script'];
    final title = raw['title'];
    final version = raw['version'] ?? 1;
    final inputs = raw['inputs'] ?? const <Object?>[];
    final severity = raw['severity'];
    final parameters = raw['parameters'] ?? const <Object?, Object?>{};
    final errors = [
      for (final k in raw.keys)
        if (!known.contains(k)) 'unknown key `$k`',
      if (script is! String || !script.endsWith('.dart'))
        '`script` is no .dart path',
      if (title is! String || title.trim().isEmpty) 'a script rule has a title',
      if (version is! int || version < 1) '`version` is no whole number from 1',
      if (inputs is! List) '`inputs` is no list',
      if (severity != null && !severityNames.contains(severity))
        '`severity` is not one of ${severityNames.join(', ')}',
      if (parameters is! Map) '`parameters` is no mapping',
    ];
    if (errors.isNotEmpty) {
      for (final message in errors) {
        problem(at, message);
      }
      return null;
    }
    return ScriptRuleDeclaration(
      rule: at.split('.scripts.').last,
      script: script as String,
      title: title as String,
      rationale: raw['rationale']?.toString() ?? '',
      version: version as int,
      inputs: [for (final i in inputs as List) '$i'],
      deterministic: raw['deterministic'] != false,
      severity: severity == null
          ? null
          : CheckSeverity.values.byName(severity as String),
      applies: raw['applies']?.toString(),
      parameters: {
        for (final e in (parameters as Map).entries) '${e.key}': e.value,
      },
    );
  }

  static final _ruleId = RegExp(ruleIdPattern);
  static final _date = RegExp(datePattern);
  static final _todo = RegExp(todoRefPattern);

  static Map<String, V> _byRule<V>(
    Object? raw,
    String key,
    void Function(String, String) problem,
    V? Function(Object? value, String at) value,
  ) {
    if (raw == null) return const {};
    if (raw is! Map) {
      problem(key, 'not a mapping');
      return const {};
    }
    final out = <String, V>{};
    for (final e in raw.entries) {
      final rule = '${e.key}';
      final at = '$key.$rule';
      if (!_ruleId.hasMatch(rule)) {
        problem(at, 'not a rule id (<group>.<name>)');
        continue;
      }
      final v = value(e.value, at);
      if (v != null) out[rule] = v;
    }
    return out;
  }

  static Map<String, Map<String, Object?>> _settings(
    Object? raw,
    String key,
    void Function(String, String) problem,
  ) => _byRule(raw, key, problem, (v, at) {
    if (v is Map) return {for (final e in v.entries) '${e.key}': e.value};
    problem(at, 'the parameters are a mapping');
    return null;
  });

  static Map<String, CheckSeverity> _severity(
    Object? raw,
    String key,
    void Function(String, String) problem,
  ) => _byRule(raw, key, problem, (v, at) {
    for (final s in CheckSeverity.values) {
      if (s.name == v) return s;
    }
    problem(at, 'not one of ${severityNames.join(', ')}');
    return null;
  });

  static Map<String, String> _off(
    Object? raw,
    String key,
    void Function(String, String) problem,
  ) => _byRule(raw, key, problem, (v, at) {
    if (v is String && v.trim().isNotEmpty) return v;
    problem(at, 'switched off without a reason: refused');
    return null;
  });

  static List<CheckException> _exceptions(
    Object? raw,
    String key,
    void Function(String, String) problem,
  ) {
    if (raw == null) return const [];
    if (raw is! List) {
      problem(key, 'not a list');
      return const [];
    }
    final out = <CheckException>[];
    for (var i = 0; i < raw.length; i++) {
      final e = _exception(raw[i], '$key[$i]', problem);
      if (e != null) out.add(e);
    }
    return out;
  }

  static CheckException? _exception(
    Object? raw,
    String at,
    void Function(String, String) problem,
  ) {
    if (raw is! Map) {
      problem(at, 'not a mapping');
      return null;
    }
    const known = {'rule', 'path', 'match', 'count', 'reason', 'until', 'todo'};
    final unknown = raw.keys.where((k) => !known.contains(k)).toList();
    final rule = raw['rule'];
    final reason = raw['reason'];
    final until = raw['until'];
    final todo = raw['todo'];
    final count = raw['count'];
    final errors = [
      for (final k in unknown) 'unknown key `$k`',
      if (rule is! String || !_ruleId.hasMatch(rule)) '`rule` is no rule id',
      if (reason is! String || reason.trim().isEmpty)
        'an exception without a reason: refused',
      if (until != null && !_date.hasMatch('$until'))
        '`until` is no date (YYYY-MM-DD)',
      if (todo != null && (todo is! String || !_todo.hasMatch(todo)))
        '`todo` is no <quest>/<id>',
      if (count != null && (count is! int || count < 0))
        '`count` is no whole number from 0',
    ];
    if (errors.isNotEmpty) {
      for (final message in errors) {
        problem(at, message);
      }
      return null;
    }
    return CheckException(
      rule: rule as String,
      reason: reason as String,
      path: raw['path']?.toString(),
      match: raw['match']?.toString(),
      count: count as int?,
      until: until == null ? null : DateTime.parse('$until'),
      todo: todo as String?,
    );
  }
}
