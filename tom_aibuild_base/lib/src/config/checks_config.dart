/// The typed `checks:` section (part Rules): parameters, severities, rules
/// switched off and exceptions, each off entry and exception with its
/// reason.
library;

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

/// A `checks:` section, typed. Entries that break its rules are left out
/// and reported as [ConfigProblem]s by [ChecksConfig.read].
class ChecksConfig {
  const ChecksConfig({
    this.settings = const {},
    this.severity = const {},
    this.off = const {},
    this.exceptions = const [],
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

  bool get isEmpty =>
      settings.isEmpty && severity.isEmpty && off.isEmpty && exceptions.isEmpty;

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
      if (!const {'settings', 'severity', 'off', 'exceptions'}.contains(k)) {
        problem('$key.$k', 'unknown key');
      }
    }
    return ChecksConfig(
      settings: _settings(raw['settings'], '$key.settings', problem),
      severity: _severity(raw['severity'], '$key.severity', problem),
      off: _off(raw['off'], '$key.off', problem),
      exceptions: _exceptions(raw['exceptions'], '$key.exceptions', problem),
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
