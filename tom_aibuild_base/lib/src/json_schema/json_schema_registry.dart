/// The schemas a [JsonSchemaValidator] resolves references against, offline:
/// every resource by its URI (its `$id`, or the URI it was added under) and
/// every anchor in it, found by walking the schema keywords as Python's
/// `referencing` (the library under python-jsonschema) walks them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'meta_schemas.dart';

/// A JSON Schema dialect the validator evaluates.
enum JsonSchemaDialect {
  draft7('http://json-schema.org/draft-07/schema'),
  draft2020_12('https://json-schema.org/draft/2020-12/schema');

  const JsonSchemaDialect(this.metaSchemaId);

  /// The dialect's meta-schema URI, without the empty fragment.
  final String metaSchemaId;

  /// The meta-schema URIs python-jsonschema knows but this validator does
  /// not evaluate.
  static const unsupported = {
    'http://json-schema.org/draft-03/schema',
    'http://json-schema.org/draft-04/schema',
    'http://json-schema.org/draft-06/schema',
    'https://json-schema.org/draft/2019-09/schema',
  };

  /// The dialect a `$schema` value names, or null for an unknown URI.
  /// Throws an [UnsupportedError] for a draft this validator does not
  /// evaluate.
  static JsonSchemaDialect? named(Object? uri) {
    if (uri is! String) return null;
    final normal = uri.endsWith('#') ? uri.substring(0, uri.length - 1) : uri;
    for (final d in values) {
      if (d.metaSchemaId == normal) return d;
    }
    if (unsupported.contains(normal)) {
      throw UnsupportedError('JSON Schema $normal is not evaluated');
    }
    return null;
  }

  /// The dialect [schema]'s own `$schema` names, or null.
  static JsonSchemaDialect? declaredBy(Object? schema) =>
      schema is Map ? named(schema[r'$schema']) : null;

  /// `validator_for(schema, default=current)`.
  static JsonSchemaDialect forSchema(
    Object? schema,
    JsonSchemaDialect current,
  ) => declaredBy(schema) ?? current;

  /// The URI [contents] declares as its own (`$id`; in Draft 7 not beside a
  /// `$ref` and not a bare `#anchor`), or null.
  String? idOf(Object? contents) {
    if (contents is! Map) return null;
    final id = contents[r'$id'];
    if (id is! String) return null;
    if (this == draft7 &&
        (contents.containsKey(r'$ref') || id.startsWith('#'))) {
      return null;
    }
    return id;
  }

  /// The anchors [contents] declares: `(name, dynamic)`.
  Iterable<(String, bool)> anchorsIn(Object? contents) sync* {
    if (contents is! Map) return;
    if (this == draft7) {
      final id = contents[r'$id'];
      if (id is String && id.startsWith('#')) yield (id.substring(1), false);
      return;
    }
    final anchor = contents[r'$anchor'];
    if (anchor is String) yield (anchor, false);
    final dynamicAnchor = contents[r'$dynamicAnchor'];
    if (dynamicAnchor is String) yield (dynamicAnchor, true);
  }

  Set<String> get _inValue => this == draft7
      ? const {
          'additionalItems',
          'additionalProperties',
          'contains',
          'else',
          'if',
          'not',
          'propertyNames',
          'then',
        }
      : const {
          'additionalProperties',
          'contains',
          'contentSchema',
          'else',
          'if',
          'items',
          'not',
          'propertyNames',
          'then',
          'unevaluatedItems',
          'unevaluatedProperties',
        };

  Set<String> get _inSubarray => this == draft7
      ? const {'allOf', 'anyOf', 'oneOf'}
      : const {'allOf', 'anyOf', 'oneOf', 'prefixItems'};

  Set<String> get _inSubvalues => this == draft7
      ? const {'definitions', 'patternProperties', 'properties'}
      : const {
          r'$defs',
          'definitions',
          'dependentSchemas',
          'patternProperties',
          'properties',
        };

  /// The subschemas of [contents] a registry walks into.
  Iterable<Object?> subresourcesOf(Object? contents) sync* {
    if (contents is! Map) return;
    for (final k in _inValue) {
      if (contents.containsKey(k)) yield contents[k];
    }
    for (final k in _inSubarray) {
      final v = contents[k];
      if (v is List) yield* v;
    }
    for (final k in _inSubvalues) {
      final v = contents[k];
      if (v is Map) yield* v.values;
    }
    if (this != draft7) return;
    final items = contents['items'];
    if (items is List) {
      yield* items;
    } else if (items != null) {
      yield items;
    }
    final dependencies = contents['dependencies'];
    if (dependencies is Map && dependencies.isNotEmpty) {
      final values = dependencies.values.toList();
      if (values.first is Map) yield* values;
    }
  }

  /// Whether reaching [subresource] by the pointer [segments] (from the
  /// last resource boundary) enters it as a schema of its own.
  bool _entersSubresource(List<Object> segments, Object? subresource) {
    final inChild = {..._inSubarray, ..._inSubvalues};
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      if (this == draft7 &&
          (segment == 'items' || segment == 'dependencies') &&
          subresource is Map) {
        return true;
      }
      if (_inValue.contains(segment)) continue;
      if (!inChild.contains(segment)) return false;
      // The next segment is the child's key or index.
      if (++i >= segments.length) return false;
    }
    return true;
  }
}

/// A reference that does not resolve.
class JsonSchemaReferenceError implements Exception {
  const JsonSchemaReferenceError(this.ref, this.reason);

  /// The reference as written.
  final String ref;

  /// Why it does not resolve.
  final String reason;

  @override
  String toString() => 'unresolvable reference $ref: $reason';
}

/// Python's `urljoin(base, ref)` for the URIs schemas use: an empty base
/// leaves [ref] as it is, an empty fragment is dropped.
String resolveUri(String base, String ref) {
  String joined;
  if (ref.isEmpty) {
    joined = base;
  } else if (base.isEmpty) {
    joined = ref;
  } else {
    try {
      joined = Uri.parse(base).resolve(ref).toString();
    } on FormatException {
      joined = ref;
    }
  }
  return joined.endsWith('#') ? joined.substring(0, joined.length - 1) : joined;
}

/// Where an evaluation stands for references: the base URI relative
/// references resolve against, and the dynamic scope — the base URIs
/// references were followed from, newest first.
class JsonSchemaScope {
  const JsonSchemaScope(this.base, [this.previous = const []]);

  final String base;
  final List<String> previous;

  /// `Resolver._evolve`: moving to [newBase] by a reference records the
  /// current base in the dynamic scope.
  JsonSchemaScope follow(String newBase) {
    var prev = previous;
    if (base.isNotEmpty && (prev.isEmpty || newBase != base)) {
      prev = [base, ...prev];
    }
    return JsonSchemaScope(newBase, prev);
  }

  /// `Resolver.in_subresource`: [contents]'s own `$id` (read by [dialect])
  /// moves the base; the dynamic scope stays.
  JsonSchemaScope inSubresource(Object? contents, JsonSchemaDialect dialect) {
    final id = dialect.idOf(contents);
    return id == null ? this : JsonSchemaScope(resolveUri(base, id), previous);
  }
}

class _Resource {
  const _Resource(this.contents, this.dialect);
  final Object? contents;
  final JsonSchemaDialect dialect;
}

class _Anchor {
  const _Anchor(this.resource, {required this.dynamic});
  final _Resource resource;
  final bool dynamic;
}

/// The schemas references resolve against.
class JsonSchemaRegistry {
  /// An empty registry. [retrieve] loads a schema no resource is held
  /// for (e.g. a `file:` URI from disk); null or a null result leaves the
  /// reference unresolved.
  JsonSchemaRegistry({this.retrieve});

  /// Loads the schema at a URI the registry does not hold, or null.
  final Object? Function(String uri)? retrieve;

  /// The Draft 7 and Draft 2020-12 meta-schemas (with the 2020-12
  /// vocabularies), as python-jsonschema bundles them.
  factory JsonSchemaRegistry.withMetaSchemas({
    Object? Function(String uri)? retrieve,
  }) {
    final r = JsonSchemaRegistry(retrieve: retrieve);
    for (final text in bundledMetaSchemas) {
      r.add(jsonDecode(text));
    }
    return r;
  }

  final _resources = <String, _Resource>{};
  final _anchors = <String, _Anchor>{};

  /// A registry holding what this one holds; adding to it leaves this one
  /// as it is.
  JsonSchemaRegistry copy() => JsonSchemaRegistry(retrieve: retrieve)
    .._resources.addAll(_resources)
    .._anchors.addAll(_anchors);

  /// The URIs of the resources held.
  Iterable<String> get uris => _resources.keys;

  /// Whether a resource is held under [uri].
  bool contains(String uri) => _resources.containsKey(resolveUri('', uri));

  /// Adds [contents] under [uri] (default: its `$id`), read as [dialect]
  /// (default: the dialect its `$schema` names, else 2020-12), with every
  /// subschema that declares an `$id` or an anchor.
  void add(Object? contents, {String? uri, JsonSchemaDialect? dialect}) {
    final d =
        JsonSchemaDialect.declaredBy(contents) ??
        dialect ??
        JsonSchemaDialect.draft2020_12;
    final at = uri ?? d.idOf(contents);
    if (at == null) {
      throw ArgumentError('a schema without \$id needs a uri');
    }
    final resource = _Resource(contents, d);
    final pending = [(resolveUri('', at), resource)];
    _resources[pending.first.$1] = resource;
    while (pending.isNotEmpty) {
      var (base, r) = pending.removeLast();
      final id = r.dialect.idOf(r.contents);
      if (id != null) {
        base = resolveUri(base, id);
        _resources[base] = r;
      }
      for (final (name, dynamic) in r.dialect.anchorsIn(r.contents)) {
        _anchors['$base#$name'] = _Anchor(r, dynamic: dynamic);
      }
      for (final sub in r.dialect.subresourcesOf(r.contents)) {
        pending.add((base, _Resource(sub, r.dialect)));
      }
    }
  }

  /// Adds every `*.json` file below [directory] that declares a string
  /// `$id`, by that `$id`; returns the files added (absolute, sorted).
  List<String> addDirectory(String directory) {
    final dir = Directory(directory);
    if (!dir.existsSync()) return const [];
    final files =
        dir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => p.extension(f.path) == '.json')
            .map((f) => f.path)
            .toList()
          ..sort();
    final added = <String>[];
    for (final f in files) {
      final Object? contents;
      try {
        contents = jsonDecode(File(f).readAsStringSync());
      } on FormatException {
        continue;
      }
      if (contents is! Map || contents[r'$id'] is! String) continue;
      add(contents);
      added.add(f);
    }
    return added;
  }

  _Resource _resource(String uri, String ref) {
    final held = _resources[uri];
    if (held != null) return held;
    final loaded = retrieve?.call(uri);
    if (loaded != null) {
      add(loaded, uri: uri);
      return _resources[uri]!;
    }
    throw JsonSchemaReferenceError(ref, 'no schema is registered as $uri');
  }

  _Anchor? _anchorOrNull(String uri, String name, String ref) {
    final direct = _anchors['$uri#$name'];
    if (direct != null) return direct;
    final resource = _resource(uri, ref);
    final canonical = resource.dialect.idOf(resource.contents);
    return canonical == null ? null : _anchors['$canonical#$name'];
  }

  /// `Resolver.lookup(ref)` from [scope]: the schema [ref] names and the
  /// scope it is evaluated in.
  (Object?, JsonSchemaScope) lookup(String ref, JsonSchemaScope scope) {
    String uri, fragment;
    if (ref.startsWith('#')) {
      uri = scope.base;
      fragment = ref.substring(1);
    } else {
      final full = resolveUri(scope.base, ref);
      final hash = full.indexOf('#');
      uri = hash < 0 ? full : full.substring(0, hash);
      fragment = hash < 0 ? '' : full.substring(hash + 1);
    }
    final resource = _resource(uri, ref);
    final next = scope.follow(uri);
    if (fragment.startsWith('/')) {
      return _pointer(resource, fragment, next, ref);
    }
    if (fragment.isEmpty) return (resource.contents, next);
    final anchor =
        _anchorOrNull(uri, fragment, ref) ??
        (throw JsonSchemaReferenceError(ref, 'no anchor $fragment in $uri'));
    if (!anchor.dynamic) return (anchor.resource.contents, next);
    // The outermost dynamic anchor of the same name in the dynamic scope.
    var last = anchor.resource;
    for (final outer in next.previous) {
      final found = _anchorOrNull(outer, fragment, ref);
      if (found != null && found.dynamic) last = found.resource;
    }
    return (last.contents, next.inSubresource(last.contents, last.dialect));
  }

  (Object?, JsonSchemaScope) _pointer(
    _Resource resource,
    String pointer,
    JsonSchemaScope scope,
    String ref,
  ) {
    Object? contents = resource.contents;
    var segments = <Object>[];
    for (final raw in Uri.decodeComponent(pointer.substring(1)).split('/')) {
      Object segment;
      if (contents is List) {
        final i = int.tryParse(raw);
        if (i == null || i < 0 || i >= contents.length) {
          throw JsonSchemaReferenceError(ref, 'the pointer leads nowhere');
        }
        segment = i;
        contents = contents[i];
      } else if (contents is Map) {
        final key = raw.replaceAll('~1', '/').replaceAll('~0', '~');
        if (!contents.containsKey(key)) {
          throw JsonSchemaReferenceError(ref, 'the pointer leads nowhere');
        }
        segment = key;
        contents = contents[key];
      } else {
        throw JsonSchemaReferenceError(ref, 'the pointer leads nowhere');
      }
      segments.add(segment);
      if (resource.dialect._entersSubresource(segments, contents)) {
        final moved = scope.inSubresource(contents, resource.dialect);
        if (!identical(moved, scope)) segments = [];
        scope = moved;
      }
    }
    return (contents, scope);
  }
}
