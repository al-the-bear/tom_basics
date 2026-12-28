/// A JSON Schema validator with python-jsonschema's semantics, for Draft 7
/// and Draft 2020-12 (`$dynamicRef` / `$dynamicAnchor` included), resolving
/// every reference offline through a [JsonSchemaRegistry].
///
/// **Why its own validator.** The workspace's schema checks began as Python
/// scripts on `jsonschema` (4.18 or later, with `referencing`); their Dart
/// ports have to report the same errors at the same instance paths in the
/// same words. `package:json_schema` folds every error under an applicator
/// (`allOf`, `if` / `then` / `else`, `anyOf`) into one wrapper error and
/// drops the nested ones, so no count and no path could match. This
/// evaluator follows `jsonschema`'s keyword functions one by one:
///
/// - **Errors** are yielded where they occur, in the schema's keyword order;
///   `anyOf` / `oneOf` give one error whose [JsonSchemaError.context] holds
///   the failing branches' errors; `allOf`, `if` / `then` / `else`,
///   `dependentSchemas`, `$ref` and `$dynamicRef` pass their subschema's
///   errors through.
/// - **References** resolve as `referencing` resolves them: the base URI
///   moves at each `$id`, a reference into a JSON pointer moves it along the
///   pointer, and a reference that reaches a `$dynamicAnchor` (through
///   `$dynamicRef` or plain `$ref`) takes the outermost schema of the
///   dynamic scope — the base URIs references were followed from — that
///   declares the same dynamic anchor.
/// - **Dialects.** The validator's dialect is chosen for the root (by its
///   `$schema`, else [JsonSchemaValidator.new]'s `dialect`); a subschema
///   with its own known `$schema` switches it below itself. Draft 7 ignores
///   the siblings of `$ref`; 2020-12 evaluates them.
/// - **`format`** is an annotation, as without a format checker; pass
///   [JsonSchemaValidator.new]'s `formats` to assert some.
/// - **Patterns** are Python's `re.search` ([pythonRegExp]); messages use
///   Python's `repr()` ([pyRepr]).
library;

import 'json_schema_registry.dart';
import 'python_semantics.dart';

export 'json_schema_registry.dart';

/// One violation, as python-jsonschema reports it.
class JsonSchemaError {
  const JsonSchemaError(
    this.keyword,
    this.message,
    this.path, {
    this.keys = const [],
    this.againstPatterns = false,
    this.context = const [],
  });

  /// The keyword that fired (`required`, `enum`, `minContains`, ...;
  /// `false` for a false schema).
  final String keyword;

  /// python-jsonschema's wording of it.
  final String message;

  /// The instance path (keys and indices) of the value it concerns, from
  /// the validated document's root.
  final List<Object> path;

  /// The keys it names: the missing one of `required`, the extra ones of
  /// `additionalProperties`.
  final List<String> keys;

  /// An `additionalProperties: false` beside `patternProperties`, whose
  /// message is "... do not match any of the regexes".
  final bool againstPatterns;

  /// The errors of the failing branches of an `anyOf` / `oneOf`.
  final List<JsonSchemaError> context;

  /// The path's segments joined with `/` (empty at the root).
  String get location => path.map((e) => '$e').join('/');

  /// `<location>: <message>`.
  String get formatted => '$location: $message';

  @override
  String toString() => formatted;
}

/// [errors] ordered as `sorted(errors, key=lambda e: list(e.absolute_path))`
/// orders them: by path, a list index before a key at the same depth only
/// as Python compares them (an int with an int, a string with a string);
/// stable otherwise.
List<JsonSchemaError> sortedByPath(Iterable<JsonSchemaError> errors) {
  final indexed = errors.indexed.toList()
    ..sort((a, b) {
      final c = comparePaths(a.$2.path, b.$2.path);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, e) in indexed) e];
}

/// Python's comparison of two instance paths as lists.
int comparePaths(List<Object> a, List<Object> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final x = a[i], y = b[i];
    final c = x is int && y is int
        ? x.compareTo(y)
        : x.toString().compareTo(y.toString());
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

/// Whether [v] is the JSON type [type] (`integer` takes a whole double, as
/// Python's `float.is_integer()`; a bool is no number).
bool isJsonType(Object? v, Object? type) => switch (type) {
  'array' => v is List,
  'boolean' => v is bool,
  'integer' => v is int || (v is double && v.isFinite && v == v.truncate()),
  'null' => v == null,
  'number' => v is num,
  'object' => v is Map,
  'string' => v is String,
  _ => false,
};

/// python-jsonschema's `equal`: bools are no numbers, lists and maps
/// compare by content.
bool pyEqual(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String || b is String) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!pyEqual(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !pyEqual(e.value, b[e.key])) return false;
    }
    return true;
  }
  if (a is bool || b is bool) return a == b;
  return a == b;
}

/// Python's truth value of a JSON value.
bool pyTruthy(Object? v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0;
  if (v is String) return v.isNotEmpty;
  if (v is List) return v.isNotEmpty;
  if (v is Map) return v.isNotEmpty;
  return true;
}

int _pyLen(Object? v) => switch (v) {
  String() => v.runes.length,
  List() => v.length,
  Map() => v.length,
  _ => 0,
};

String _extrasMsg(List<Object?> extras) =>
    '${extras.map(pyRepr).join(', ')} ${extras.length == 1 ? 'was' : 'were'}';

/// Where an evaluation puts a violation: collected, or (a validity probe)
/// the end of the probe.
abstract class _Sink {
  const _Sink();
  bool get probing;
  void add(JsonSchemaError e);
}

class _Collect extends _Sink {
  final errors = <JsonSchemaError>[];
  @override
  bool get probing => false;
  @override
  void add(JsonSchemaError e) => errors.add(e);
}

class _Stop implements Exception {
  const _Stop();
}

class _FailFast extends _Sink {
  const _FailFast();
  @override
  bool get probing => true;
  @override
  void add(JsonSchemaError e) => throw const _Stop();
}

/// Validates instances against one schema.
class JsonSchemaValidator {
  /// [schema], decoded JSON (or plain YAML). [registry] resolves the
  /// references that leave it (default: the bundled meta-schemas only);
  /// the schema itself is added to a copy of it under its `$id` (else the
  /// empty URI). [dialect]: the root's dialect when its `$schema` names
  /// none (default 2020-12). [formats]: the `format` names asserted, each
  /// with its check (a value it does not apply to passes). [baseUri]: the
  /// URI a root without `$id` is held under (default the empty URI), e.g.
  /// its file, so that its relative references resolve beside it.
  JsonSchemaValidator(
    this.schema, {
    JsonSchemaRegistry? registry,
    JsonSchemaDialect? dialect,
    String baseUri = '',
    Map<String, bool Function(Object?)> formats = const {},
  }) : dialect =
           JsonSchemaDialect.declaredBy(schema) ??
           dialect ??
           JsonSchemaDialect.draft2020_12,
       _formats = formats,
       _registry = (registry ?? JsonSchemaRegistry.withMetaSchemas()).copy() {
    final id = this.dialect.idOf(schema);
    final uri = id == null ? baseUri : resolveUri(baseUri, id);
    _registry.add(schema, uri: uri, dialect: this.dialect);
    _root = JsonSchemaScope(uri);
  }

  /// The root schema.
  final Object? schema;

  /// The root's dialect.
  final JsonSchemaDialect dialect;

  final Map<String, bool Function(Object?)> _formats;
  final JsonSchemaRegistry _registry;
  late final JsonSchemaScope _root;

  final _regexes = <String, RegExp>{};

  RegExp _re(String pattern) =>
      _regexes.putIfAbsent(pattern, () => pythonRegExp(pattern));

  /// Every violation of [instance], in the order python-jsonschema yields
  /// them. Throws a [JsonSchemaReferenceError] for a reference that does
  /// not resolve.
  List<JsonSchemaError> errors(Object? instance) {
    final out = _Collect();
    _evaluate(instance, schema, const [], _root, dialect, out);
    return out.errors;
  }

  /// Whether [instance] has no violation.
  bool isValid(Object? instance) => _probe(instance, schema, _root, dialect);

  // --- descending ----------------------------------------------------------

  /// `validator.descend`: the subschema's own base URI (under the current
  /// dialect's reading of `$id`), its own dialect; its errors at [path]
  /// extended by [segment]. A false subschema's error stays at [path]:
  /// `descend` yields it before it prefixes the segment.
  void _descend(
    Object? inst,
    Object? sub,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out, {
    Object? segment,
    JsonSchemaScope? resolved,
  }) {
    if (sub == false) {
      _evaluate(inst, sub, path, scope, d, out);
      return;
    }
    final next = resolved ?? scope.inSubresource(sub, d);
    _evaluate(
      inst,
      sub,
      segment == null ? path : [...path, segment],
      next,
      JsonSchemaDialect.forSchema(sub, d),
      out,
    );
  }

  /// `validator.evolve(schema=sub).is_valid(inst)`: the scope stays, the
  /// dialect follows the subschema's `$schema`.
  bool _probe(
    Object? inst,
    Object? sub,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
  ) {
    try {
      _evaluate(
        inst,
        sub,
        const [],
        scope,
        JsonSchemaDialect.forSchema(sub, d),
        const _FailFast(),
      );
      return true;
    } on _Stop {
      return false;
    }
  }

  /// `is_valid(validator.descend(inst, sub))`.
  bool _descendValid(
    Object? inst,
    Object? sub,
    JsonSchemaScope scope,
    JsonSchemaDialect d, {
    JsonSchemaScope? resolved,
  }) {
    try {
      _descend(
        inst,
        sub,
        const [],
        scope,
        d,
        const _FailFast(),
        resolved: resolved,
      );
      return true;
    } on _Stop {
      return false;
    }
  }

  /// The errors of `validator.descend(inst, sub)`, collected in full.
  List<JsonSchemaError> _descendAll(
    Object? inst,
    Object? sub,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d, {
    Object? segment,
  }) {
    final c = _Collect();
    _descend(inst, sub, path, scope, d, c, segment: segment);
    return c.errors;
  }

  void _evaluate(
    Object? inst,
    Object? s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    if (s == true) return;
    if (s == false) {
      out.add(
        JsonSchemaError(
          'false',
          'False schema does not allow ${pyRepr(inst)}',
          path,
        ),
      );
      return;
    }
    if (s is! Map) return;
    final ref = s[r'$ref'];
    final keywords = d == JsonSchemaDialect.draft7 && ref != null
        ? {r'$ref': ref}
        : s;
    for (final e in keywords.entries) {
      _keyword('${e.key}', e.value, inst, s, path, scope, d, out);
    }
  }

  void _err(
    _Sink out,
    String keyword,
    String message,
    List<Object> path, {
    List<String> keys = const [],
    bool againstPatterns = false,
    List<JsonSchemaError> context = const [],
  }) => out.add(
    JsonSchemaError(
      keyword,
      message,
      path,
      keys: keys,
      againstPatterns: againstPatterns,
      context: context,
    ),
  );

  // --- the keywords --------------------------------------------------------

  void _keyword(
    String k,
    Object? v,
    Object? inst,
    Map<Object?, Object?> s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    final is2020 = d == JsonSchemaDialect.draft2020_12;
    // Lazily: the instance may be a whole document.
    late final r = pyRepr(inst);
    switch (k) {
      case r'$ref':
        final (sub, next) = _registry.lookup('$v', scope);
        _descend(inst, sub, path, scope, d, out, resolved: next);
      case r'$dynamicRef' when is2020:
        final (sub, next) = _registry.lookup('$v', scope);
        _descend(inst, sub, path, scope, d, out, resolved: next);
      case 'additionalItems' when !is2020:
        _additionalItems(v, inst, s, path, scope, d, out);
      case 'additionalProperties':
        _additionalProperties(v, inst, s, path, scope, d, out);
      case 'allOf':
        if (v is! List) return;
        for (final sub in v) {
          _descend(inst, sub, path, scope, d, out);
        }
      case 'anyOf':
        if (v is! List) return;
        if (out.probing) {
          if (v.any((sub) => _descendValid(inst, sub, scope, d))) return;
          _err(out, k, '$r is not valid under any of the given schemas', path);
          return;
        }
        final all = <JsonSchemaError>[];
        for (final sub in v) {
          final errs = _descendAll(inst, sub, path, scope, d);
          if (errs.isEmpty) return;
          all.addAll(errs);
        }
        _err(
          out,
          k,
          '$r is not valid under any of the given schemas',
          path,
          context: all,
        );
      case 'oneOf':
        _oneOf(v, inst, path, scope, d, out);
      case 'const':
        if (!pyEqual(inst, v)) _err(out, k, '${pyRepr(v)} was expected', path);
      case 'contains':
        if (inst is! List) return;
        if (is2020) {
          _contains2020(v, inst, s, path, scope, d, out);
        } else if (!inst.any((e) => _probe(e, v, scope, d))) {
          _err(out, k, 'None of $r are valid under the given schema', path);
        }
      case 'dependencies' when !is2020:
        if (inst is! Map || v is! Map) return;
        for (final dep in v.entries) {
          if (!inst.containsKey(dep.key)) continue;
          final value = dep.value;
          if (value is List) {
            for (final each in value) {
              if (!inst.containsKey(each)) {
                _err(
                  out,
                  k,
                  '${pyRepr(each)} is a dependency of ${pyRepr(dep.key)}',
                  path,
                );
              }
            }
          } else {
            _descend(inst, value, path, scope, d, out);
          }
        }
      case 'dependentRequired' when is2020:
        if (inst is! Map || v is! Map) return;
        for (final dep in v.entries) {
          if (!inst.containsKey(dep.key)) continue;
          for (final each in dep.value as List) {
            if (!inst.containsKey(each)) {
              _err(
                out,
                k,
                '${pyRepr(each)} is a dependency of ${pyRepr(dep.key)}',
                path,
              );
            }
          }
        }
      case 'dependentSchemas' when is2020:
        if (inst is! Map || v is! Map) return;
        for (final dep in v.entries) {
          if (!inst.containsKey(dep.key)) continue;
          _descend(inst, dep.value, path, scope, d, out);
        }
      case 'enum':
        if (v is! List) return;
        if (v.every((each) => !pyEqual(each, inst))) {
          _err(out, k, '$r is not one of ${pyRepr(v)}', path);
        }
      case 'exclusiveMaximum':
        if (inst is num && v is num && inst >= v) {
          _err(
            out,
            k,
            '$r is greater than or equal to the maximum of ${pyRepr(v)}',
            path,
          );
        }
      case 'exclusiveMinimum':
        if (inst is num && v is num && inst <= v) {
          _err(
            out,
            k,
            '$r is less than or equal to the minimum of ${pyRepr(v)}',
            path,
          );
        }
      case 'format':
        final check = _formats['$v'];
        if (check != null && !check(inst)) {
          _err(out, k, '$r is not a ${pyRepr(v)}', path);
        }
      case 'if':
        if (_probe(inst, v, scope, d)) {
          if (s.containsKey('then')) {
            _descend(inst, s['then'], path, scope, d, out);
          }
        } else if (s.containsKey('else')) {
          _descend(inst, s['else'], path, scope, d, out);
        }
      case 'items':
        if (inst is! List) return;
        if (is2020) {
          _items2020(v, inst, s, path, scope, d, out);
        } else if (v is List) {
          for (var i = 0; i < inst.length && i < v.length; i++) {
            _descend(inst[i], v[i], path, scope, d, out, segment: i);
          }
        } else {
          for (var i = 0; i < inst.length; i++) {
            _descend(inst[i], v, path, scope, d, out, segment: i);
          }
        }
      case 'maxItems' || 'maxLength' || 'maxProperties':
        final applies = switch (k) {
          'maxItems' => inst is List,
          'maxLength' => inst is String,
          _ => inst is Map,
        };
        if (applies && v is num && _pyLen(inst) > v) {
          final word = k == 'maxProperties'
              ? 'has too many properties'
              : 'is too long';
          _err(out, k, '$r ${v == 0 ? 'is expected to be empty' : word}', path);
        }
      case 'minItems' || 'minLength' || 'minProperties':
        final applies = switch (k) {
          'minItems' => inst is List,
          'minLength' => inst is String,
          _ => inst is Map,
        };
        if (applies && v is num && _pyLen(inst) < v) {
          final word = k == 'minProperties'
              ? 'does not have enough properties'
              : 'is too short';
          _err(out, k, '$r ${v == 1 ? 'should be non-empty' : word}', path);
        }
      case 'maximum':
        if (inst is num && v is num && inst > v) {
          _err(out, k, '$r is greater than the maximum of ${pyRepr(v)}', path);
        }
      case 'minimum':
        if (inst is num && v is num && inst < v) {
          _err(out, k, '$r is less than the minimum of ${pyRepr(v)}', path);
        }
      case 'multipleOf':
        if (inst is! num || v is! num) return;
        final bool failed;
        if (v is double) {
          final q = inst / v;
          failed = q.isFinite && q != q.truncateToDouble();
        } else {
          failed = inst % v != 0;
        }
        if (failed) _err(out, k, '$r is not a multiple of ${pyStr(v)}', path);
      case 'not':
        if (_probe(inst, v, scope, d)) {
          _err(out, k, '$r should not be valid under ${pyRepr(v)}', path);
        }
      case 'pattern':
        if (inst is String && !_re('$v').hasMatch(inst)) {
          _err(out, k, '$r does not match ${pyRepr(v)}', path);
        }
      case 'patternProperties':
        if (inst is! Map || v is! Map) return;
        for (final pe in v.entries) {
          for (final ie in inst.entries) {
            if (_re('${pe.key}').hasMatch('${ie.key}')) {
              _descend(
                ie.value,
                pe.value,
                path,
                scope,
                d,
                out,
                segment: '${ie.key}',
              );
            }
          }
        }
      case 'prefixItems' when is2020:
        if (inst is! List || v is! List) return;
        for (var i = 0; i < inst.length && i < v.length; i++) {
          _descend(inst[i], v[i], path, scope, d, out, segment: i);
        }
      case 'properties':
        if (inst is! Map || v is! Map) return;
        for (final pe in v.entries) {
          if (inst.containsKey(pe.key)) {
            _descend(
              inst[pe.key],
              pe.value,
              path,
              scope,
              d,
              out,
              segment: '${pe.key}',
            );
          }
        }
      case 'propertyNames':
        if (inst is! Map) return;
        for (final key in inst.keys) {
          _descend(key, v, path, scope, d, out);
        }
      case 'required':
        if (inst is! Map || v is! List) return;
        for (final prop in v) {
          if (!inst.containsKey(prop)) {
            _err(
              out,
              k,
              '${pyRepr(prop)} is a required property',
              path,
              keys: ['$prop'],
            );
          }
        }
      case 'type':
        final types = v is List ? v : [v];
        if (!types.any((t) => isJsonType(inst, t))) {
          _err(
            out,
            k,
            '$r is not of type ${types.map(pyRepr).join(', ')}',
            path,
          );
        }
      case 'unevaluatedItems' when is2020:
        if (inst is! List) return;
        final evaluated = _evaluatedIndexes(inst, s, scope, d).toSet();
        final rest = [
          for (var i = 0; i < inst.length; i++)
            if (!evaluated.contains(i)) inst[i],
        ];
        if (rest.isNotEmpty) {
          _err(
            out,
            k,
            'Unevaluated items are not allowed (${_extrasMsg(rest)} '
            'unexpected)',
            path,
          );
        }
      case 'unevaluatedProperties' when is2020:
        _unevaluatedProperties(v, inst, s, path, scope, d, out);
      case 'uniqueItems':
        if (!pyTruthy(v) || inst is! List) return;
        for (var i = 0; i < inst.length; i++) {
          for (var j = i + 1; j < inst.length; j++) {
            if (pyEqual(inst[i], inst[j])) {
              _err(out, k, '$r has non-unique elements', path);
              return;
            }
          }
        }
    }
  }

  void _additionalItems(
    Object? v,
    Object? inst,
    Map<Object?, Object?> s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    if (inst is! List || s['items'] is Map) return;
    final items = s['items'];
    final n = items is List ? items.length : 0;
    if (v is Map) {
      for (var i = n; i < inst.length; i++) {
        _descend(inst[i], v, path, scope, d, out, segment: i);
      }
    } else if (!pyTruthy(v) && inst.length > n) {
      _err(
        out,
        'additionalItems',
        'Additional items are not allowed '
            '(${_extrasMsg(inst.sublist(n))} unexpected)',
        path,
      );
    }
  }

  /// `find_additional_properties`: the keys neither `properties` nor (one
  /// alternation of) `patternProperties` names, in the instance's order.
  List<String> _additional(
    Map<Object?, Object?> inst,
    Map<Object?, Object?> s,
  ) {
    final props = s['properties'] is Map
        ? s['properties'] as Map
        : const <Object?, Object?>{};
    final pp = s['patternProperties'] is Map
        ? (s['patternProperties'] as Map).keys.join('|')
        : '';
    return [
      for (final key in inst.keys)
        if (!props.containsKey(key) &&
            !(pp.isNotEmpty && _re(pp).hasMatch('$key')))
          '$key',
    ];
  }

  void _additionalProperties(
    Object? v,
    Object? inst,
    Map<Object?, Object?> s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    if (inst is! Map) return;
    final extras = _additional(inst, s).toSet();
    if (v is Map) {
      for (final x in extras) {
        _descend(inst[x], v, path, scope, d, out, segment: x);
      }
    } else if (!pyTruthy(v) && extras.isNotEmpty) {
      final sorted = extras.toList()..sort();
      if (s.containsKey('patternProperties')) {
        final verb = extras.length == 1 ? 'does' : 'do';
        final pats =
            ((s['patternProperties'] as Map).keys.map((e) => '$e').toList()
                  ..sort())
                .map(pyRepr)
                .join(', ');
        _err(
          out,
          'additionalProperties',
          '${sorted.map(pyRepr).join(', ')} $verb not match any of the '
              'regexes: $pats',
          path,
          keys: sorted,
          againstPatterns: true,
        );
      } else {
        _err(
          out,
          'additionalProperties',
          'Additional properties are not allowed '
              '(${_extrasMsg(sorted)} unexpected)',
          path,
          keys: sorted,
        );
      }
    }
  }

  void _oneOf(
    Object? v,
    Object? inst,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    if (v is! List) return;
    final r = pyRepr(inst);
    var first = -1;
    final all = <JsonSchemaError>[];
    for (var i = 0; i < v.length; i++) {
      if (out.probing) {
        if (_descendValid(inst, v[i], scope, d)) {
          first = i;
          break;
        }
        continue;
      }
      final errs = _descendAll(inst, v[i], path, scope, d);
      if (errs.isEmpty) {
        first = i;
        break;
      }
      all.addAll(errs);
    }
    if (first < 0) {
      _err(
        out,
        'oneOf',
        '$r is not valid under any of the given schemas',
        path,
        context: all,
      );
      return;
    }
    final more = [
      for (var i = first + 1; i < v.length; i++)
        if (_probe(inst, v[i], scope, d)) v[i],
    ];
    if (more.isNotEmpty) {
      more.add(v[first]);
      _err(
        out,
        'oneOf',
        '$r is valid under each of ${more.map(pyRepr).join(', ')}',
        path,
      );
    }
  }

  void _contains2020(
    Object? v,
    List<Object?> inst,
    Map<Object?, Object?> s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    var matches = 0;
    final minContains = s.containsKey('minContains') ? s['minContains'] : 1;
    final maxContains = s.containsKey('maxContains')
        ? s['maxContains']
        : inst.length;
    for (final each in inst) {
      if (!_probe(each, v, scope, d)) continue;
      matches++;
      if (maxContains is num && matches > maxContains) {
        _err(
          out,
          'maxContains',
          'Too many items match the given schema '
              '(expected at most ${pyRepr(maxContains)})',
          path,
        );
        return;
      }
    }
    if (minContains is num && matches < minContains) {
      if (matches == 0) {
        _err(
          out,
          'contains',
          '${pyRepr(inst)} does not contain items matching the given schema',
          path,
        );
      } else {
        _err(
          out,
          'minContains',
          'Too few items match the given schema (expected at least '
              '${pyRepr(minContains)} but only $matches matched)',
          path,
        );
      }
    }
  }

  void _items2020(
    Object? v,
    List<Object?> inst,
    Map<Object?, Object?> s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    final prefixItems = s['prefixItems'];
    final prefix = prefixItems is List ? prefixItems.length : 0;
    final extra = inst.length - prefix;
    if (extra <= 0) return;
    if (v == false) {
      final rest = extra != 1 ? inst.sublist(prefix) : inst[prefix];
      final item = prefix != 1 ? 'items' : 'item';
      _err(
        out,
        'items',
        'Expected at most $prefix $item but found $extra extra: '
            '${pyRepr(rest)}',
        path,
      );
      return;
    }
    for (var i = prefix; i < inst.length; i++) {
      _descend(inst[i], v, path, scope, d, out, segment: i);
    }
  }

  void _unevaluatedProperties(
    Object? v,
    Object? inst,
    Map<Object?, Object?> s,
    List<Object> path,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
    _Sink out,
  ) {
    if (inst is! Map) return;
    final evaluated = _evaluatedKeys(inst, s, scope, d).toSet();
    // One entry per error of the property, as jsonschema appends them.
    final unevaluated = <String>[];
    for (final key in inst.keys) {
      if (evaluated.contains(key)) continue;
      final value = inst[key];
      if (out.probing && v != false) {
        if (!_descendValid(value, v, scope, d)) unevaluated.add('$key');
        continue;
      }
      final n = v == false
          ? 1
          : _descendAll(value, v, path, scope, d, segment: '$key').length;
      for (var i = 0; i < n; i++) {
        unevaluated.add('$key');
      }
    }
    if (unevaluated.isEmpty) return;
    if (v == false) {
      final extras = unevaluated.toList()..sort();
      _err(
        out,
        'unevaluatedProperties',
        'Unevaluated properties are not allowed (${_extrasMsg(extras)} '
            'unexpected)',
        path,
        keys: extras,
      );
    } else {
      _err(
        out,
        'unevaluatedProperties',
        'Unevaluated properties are not valid under the given schema '
            '(${_extrasMsg(unevaluated)} unevaluated and invalid)',
        path,
        keys: unevaluated,
      );
    }
  }

  // --- what an applicator evaluated -----------------------------------------

  /// `find_evaluated_property_keys_by_schema`: the keys [s] evaluates on
  /// [inst], with repetitions.
  List<Object?> _evaluatedKeys(
    Map<Object?, Object?> inst,
    Object? s,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
  ) {
    if (s is! Map) return const [];
    final keys = <Object?>[];
    for (final kw in const [r'$ref', r'$dynamicRef']) {
      final ref = s[kw];
      if (ref == null) continue;
      final (sub, next) = _registry.lookup('$ref', scope);
      keys.addAll(
        _evaluatedKeys(inst, sub, next, JsonSchemaDialect.forSchema(sub, d)),
      );
    }
    final properties = s['properties'];
    if (properties is Map) {
      keys.addAll(properties.keys.where(inst.containsKey));
    }
    for (final kw in const ['additionalProperties', 'unevaluatedProperties']) {
      if (!s.containsKey(kw) || s[kw] == null) continue;
      for (final e in inst.entries) {
        if (_descendValid(e.value, s[kw], scope, d)) keys.add(e.key);
      }
    }
    final pp = s['patternProperties'];
    if (pp is Map) {
      for (final key in inst.keys) {
        for (final pattern in pp.keys) {
          if (_re('$pattern').hasMatch('$key')) keys.add(key);
        }
      }
    }
    final ds = s['dependentSchemas'];
    if (ds is Map) {
      for (final e in ds.entries) {
        if (!inst.containsKey(e.key)) continue;
        keys.addAll(_evaluatedKeys(inst, e.value, scope, d));
      }
    }
    for (final kw in const ['allOf', 'oneOf', 'anyOf']) {
      final subs = s[kw];
      if (subs is! List) continue;
      for (final sub in subs) {
        if (!_descendValid(inst, sub, scope, d)) continue;
        keys.addAll(_evaluatedKeys(inst, sub, scope, d));
      }
    }
    if (s.containsKey('if')) {
      if (_probe(inst, s['if'], scope, d)) {
        keys.addAll(_evaluatedKeys(inst, s['if'], scope, d));
        if (s.containsKey('then')) {
          keys.addAll(_evaluatedKeys(inst, s['then'], scope, d));
        }
      } else if (s.containsKey('else')) {
        keys.addAll(_evaluatedKeys(inst, s['else'], scope, d));
      }
    }
    return keys;
  }

  /// `find_evaluated_item_indexes_by_schema`: the indexes [s] evaluates on
  /// [inst].
  List<int> _evaluatedIndexes(
    List<Object?> inst,
    Object? s,
    JsonSchemaScope scope,
    JsonSchemaDialect d,
  ) {
    if (s is! Map) return const [];
    if (s.containsKey('items')) {
      return [for (var i = 0; i < inst.length; i++) i];
    }
    final out = <int>[];
    for (final kw in const [r'$ref', r'$dynamicRef']) {
      final ref = s[kw];
      if (ref == null) continue;
      final (sub, next) = _registry.lookup('$ref', scope);
      out.addAll(
        _evaluatedIndexes(inst, sub, next, JsonSchemaDialect.forSchema(sub, d)),
      );
    }
    final prefixItems = s['prefixItems'];
    if (prefixItems is List) {
      out.addAll([for (var i = 0; i < prefixItems.length; i++) i]);
    }
    if (s.containsKey('if')) {
      if (_probe(inst, s['if'], scope, d)) {
        out.addAll(_evaluatedIndexes(inst, s['if'], scope, d));
        if (s.containsKey('then')) {
          out.addAll(_evaluatedIndexes(inst, s['then'], scope, d));
        }
      } else if (s.containsKey('else')) {
        out.addAll(_evaluatedIndexes(inst, s['else'], scope, d));
      }
    }
    for (final kw in const ['contains', 'unevaluatedItems']) {
      if (!s.containsKey(kw)) continue;
      for (var i = 0; i < inst.length; i++) {
        if (_probe(inst[i], s[kw], scope, d)) out.add(i);
      }
    }
    for (final kw in const ['allOf', 'oneOf', 'anyOf']) {
      final subs = s[kw];
      if (subs is! List) continue;
      for (final sub in subs) {
        if (!_descendValid(inst, sub, scope, d)) continue;
        out.addAll(_evaluatedIndexes(inst, sub, scope, d));
      }
    }
    return out;
  }
}
