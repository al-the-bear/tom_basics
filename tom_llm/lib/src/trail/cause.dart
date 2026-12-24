/// A failure's cause as a value: a code and its parameters, which the view
/// that shows the failure words (webwork agentsdkreasons3).
///
/// tom_llm hands out no sentences of its own and knows no transport's
/// vocabulary, so a cause is neutral: the transport that raises it names the
/// code (`agentSdk.credentialRejected`) and converts to and from its own
/// value type; the view looks the code up. Like every trail event field it
/// converts to and from a map of primitives, because a session's events cross
/// to the main isolate as messages and the trail is kept in files.
library;

import '../node/node_discovery.dart';

/// A failure's cause: [code] and the values its wording takes, by name.
///
/// A parameter is null, a bool, a number, a string, a list or a string-keyed
/// map of parameters, another [LlmCause], or an [LlmNodeFinding] (what a Node
/// search found, which a gate's reason carries). Anything else has no
/// primitive form, and [toMap] refuses it.
final class LlmCause {
  /// What is said, namespaced by the transport that says it
  /// (`agentSdk.<code>`, `llm.unavailable`).
  final String code;

  /// The values its wording takes, by name.
  final Map<String, Object?> params;

  const LlmCause(this.code, [this.params = const {}]);

  /// The cause as a map of primitives.
  Map<String, Object?> toMap() => {
    'code': code,
    if (params.isNotEmpty)
      'params': {for (final e in params.entries) e.key: _encode(e.value)},
  };

  /// The cause [map] describes. Throws [FormatException] for a map that is not
  /// one.
  factory LlmCause.fromMap(Map<String, Object?> map) {
    final code = map['code'];
    if (code is! String) {
      throw const FormatException('a cause has no string "code"');
    }
    final params = map['params'];
    return LlmCause(code, {
      if (params is Map)
        for (final e in params.entries) '${e.key}': _decode(e.value),
    });
  }

  @override
  bool operator ==(Object other) =>
      other is LlmCause &&
      other.code == code &&
      _deepEquals(other.params, params);

  @override
  int get hashCode => Object.hash(code, _deepHash(params));

  /// The developer's form, for logs: the code and its parameters, never a
  /// sentence.
  @override
  String toString() => params.isEmpty
      ? code
      : '$code '
            '(${params.entries.map((e) => '${e.key}: ${e.value}').join(', ')})';
}

// A typed parameter is a one-key map whose key cannot be a parameter name.
const String _causeKey = r'$cause';
const String _findingKey = r'$nodeFinding';

Object? _encode(Object? value) => switch (value) {
  null || bool() || num() || String() => value,
  LlmCause() => {_causeKey: value.toMap()},
  LlmNodeFinding() => {_findingKey: _findingToMap(value)},
  List() => [for (final v in value) _encode(v)],
  Map() => {for (final e in value.entries) '${e.key}': _encode(e.value)},
  _ => throw ArgumentError.value(
    value,
    'value',
    'a cause parameter has no primitive form (${value.runtimeType})',
  ),
};

Object? _decode(Object? value) {
  if (value is List) return [for (final v in value) _decode(v)];
  if (value is! Map) return value;
  if (value.length == 1) {
    final cause = value[_causeKey];
    if (cause is Map) return LlmCause.fromMap(cause.cast<String, Object?>());
    final finding = value[_findingKey];
    if (finding is Map) return _findingFromMap(finding.cast<String, Object?>());
  }
  return {for (final e in value.entries) '${e.key}': _decode(e.value)};
}

Map<String, Object?> _findingToMap(LlmNodeFinding finding) => switch (finding) {
  LlmNodeFoundAt(:final candidate) => {
    'kind': 'foundAt',
    'path': candidate.path,
    'source': candidate.source.name,
    'outcome': candidate.outcome.name,
    'version': ?candidate.version,
    'major': ?candidate.major,
  },
  LlmNodePathEmpty() => {'kind': 'pathEmpty'},
  LlmNodeNotOnPath(:final path) => {'kind': 'notOnPath', 'path': path},
  LlmNodeNvmEmpty() => {'kind': 'nvmEmpty'},
  LlmNodeFixedPlacesEmpty(:final places) => {
    'kind': 'fixedPlacesEmpty',
    'places': places,
  },
  LlmNodeGiven(:final path) => {'kind': 'given', 'path': path},
  LlmNodeNothingLooked() => {'kind': 'nothingLooked'},
};

LlmNodeFinding _findingFromMap(Map<String, Object?> map) {
  List<String> strings(String key) => [
    for (final v in (map[key] as List? ?? const [])) '$v',
  ];
  return switch (map['kind']) {
    'foundAt' => LlmNodeFoundAt(
      LlmNodeCandidate(
        path: map['path']! as String,
        source: LlmNodeSource.values.byName(map['source']! as String),
        outcome: LlmNodeLookOutcome.values.byName(map['outcome']! as String),
        version: map['version'] as String?,
        major: (map['major'] as num?)?.toInt(),
      ),
    ),
    'pathEmpty' => const LlmNodePathEmpty(),
    'notOnPath' => LlmNodeNotOnPath(strings('path')),
    'nvmEmpty' => const LlmNodeNvmEmpty(),
    'fixedPlacesEmpty' => LlmNodeFixedPlacesEmpty(strings('places')),
    'given' => LlmNodeGiven(map['path']! as String),
    'nothingLooked' => const LlmNodeNothingLooked(),
    final kind => throw FormatException('unknown Node finding "$kind"'),
  };
}

bool _deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  // Findings have no value equality of their own: compare their forms.
  if (a is LlmNodeFinding && b is LlmNodeFinding) {
    return _deepEquals(_findingToMap(a), _findingToMap(b));
  }
  return a == b;
}

int _deepHash(Object? value) => switch (value) {
  List() => Object.hashAll(value.map(_deepHash)),
  Map() => Object.hashAllUnordered(
    value.entries.map((e) => Object.hash(e.key, _deepHash(e.value))),
  ),
  LlmNodeFinding() => _deepHash(_findingToMap(value)),
  _ => value.hashCode,
};
