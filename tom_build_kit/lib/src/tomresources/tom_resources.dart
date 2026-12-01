/// `buildkit :tom-resources`: an application's resource files assembled from
/// the packages it uses, each package's block placed under the scope the
/// application mounts it with:
///
/// - the **texts**, one file per language, from the packages'
///   `lib/resources/<package>_<language>.json` (the workspace guideline
///   `_agent_guidelines/i18n.md`, section 8);
/// - the **authorization file** (`{app}_auth.json`), from the packages'
///   `lib/resources/<package>_auth.json` and the application's policy
///   (`auth_policy.yaml`), checked with Tom Core's own parser (the workspace
///   guideline `_agent_guidelines/ui_authorization.md`, section 6).
///
/// The application's `buildkit.yaml` says what to assemble:
///
/// ```yaml
/// tom-resources:
///   languages: [en, de]          # the first is the reference language
///   output: assets/resources/{app}_{language}.json   # the default
///   dart: lib/generated/{app}_texts.g.dart           # optional
///   overrides: lib/resources/overrides_{language}.json # optional
///   auth-output: assets/resources/{app}_auth.json      # the default
///   auth-policy: auth_policy.yaml                      # the default; optional
///   functions: [dealerLine]        # text functions the application registers
///   script-evaluator: false        # whether it installs a !{ } evaluator
///   mounts:
///     - scope: app
///       package: my_app
///     - scope: workbench.explorer
///       package: rename_demo
/// ```
///
/// The packages' files are found through the application's package
/// configuration (`.dart_tool/package_config.json`). The output has the
/// mounts' scopes at its top level, the mounts in their order and each block
/// in its file's order, so an unchanged input gives an unchanged file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_core_kernel/tom_core_kernel.dart'
    show TomCatalogueAuthorization, TomCatalogueAuthorizationException;
import 'package:yaml/yaml.dart';

import 'tom_resources_check.dart';
import 'tom_resources_resolve.dart';

/// The key of the section in a project's `buildkit.yaml`.
const String tomResourcesKey = 'tom-resources';

/// The default output path; `{app}` is the pubspec name, `{language}` the
/// language code.
const String defaultTextResourcesOutput =
    'assets/resources/{app}_{language}.json';

/// The default path of the authorization file; `{app}` is the pubspec name.
const String defaultAuthOutput = 'assets/resources/{app}_auth.json';

/// The default path of the application's policy, beside its `buildkit.yaml`.
const String defaultAuthPolicy = 'auth_policy.yaml';

/// The top-level sections of an overrides file that may add entries the
/// packages do not have: Tom Core's global captions (`TomFormLabels`,
/// `TomFileLabels`).
const Set<String> tomCoreGlobalSections = {'form', 'file'};

/// Something that stops the assembly; the message names the package, the
/// scope and the entry.
class TomResourcesException implements Exception {
  TomResourcesException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => message;
}

/// One package mounted under a scope.
class ResourceMount {
  const ResourceMount({required this.scope, required this.package});

  /// The scope path (`workbench.explorer`).
  final String scope;

  /// The package whose block is placed there.
  final String package;

  @override
  String toString() => '$package at "$scope"';
}

/// The `tom-resources:` section of a project's `buildkit.yaml`.
class TomResourcesConfig {
  const TomResourcesConfig({
    required this.languages,
    required this.mounts,
    this.output = defaultTextResourcesOutput,
    this.dart,
    this.overrides,
    this.authOutput = defaultAuthOutput,
    this.authPolicy = defaultAuthPolicy,
    this.functions = const [],
    this.scriptEvaluator = false,
  });

  /// The text functions the application registers itself
  /// (`TomTextFunctions.register`), besides Tom Core's.
  final List<String> functions;

  /// Whether the application installs a `TomTextScriptEvaluator`, so a text
  /// may hold `!{ … }` scripts.
  final bool scriptEvaluator;

  /// Where the authorization file is written (`{app}`).
  final String authOutput;

  /// The application's policy (YAML), relative to the project; optional.
  final String authPolicy;

  /// The languages, the reference language first.
  final List<String> languages;

  /// The packages and their scopes, in order.
  final List<ResourceMount> mounts;

  /// Where each language's JSON file is written (`{app}`, `{language}`).
  final String output;

  /// Where the Dart source with every language's map is written (for a
  /// headless program that cannot read a file at start), or null.
  final String? dart;

  /// The overrides file per language (`{language}`), or null.
  final String? overrides;

  /// The reference language: the first.
  String get referenceLanguage => languages.first;

  /// The section of the `buildkit.yaml` in [projectDir], or null when it
  /// has none. Throws a [TomResourcesException] for a section that is not
  /// well formed.
  static TomResourcesConfig? load(String projectDir) {
    final file = File(p.join(projectDir, 'buildkit.yaml'));
    if (!file.existsSync()) return null;
    final Object? yaml;
    try {
      yaml = loadYaml(file.readAsStringSync());
    } on YamlException catch (e) {
      throw TomResourcesException('${file.path}: ${e.message}');
    }
    if (yaml is! YamlMap || !yaml.containsKey(tomResourcesKey)) return null;
    return parse(yaml[tomResourcesKey], where: file.path);
  }

  /// [section] read as a `tom-resources:` section ([where] names it in
  /// messages).
  static TomResourcesConfig parse(
    Object? section, {
    String where = tomResourcesKey,
  }) {
    TomResourcesException bad(String message) =>
        TomResourcesException('$where: $tomResourcesKey: $message');
    if (section is! Map) throw bad('must be a map');
    for (final key in section.keys) {
      if (!const {
        'languages',
        'output',
        'dart',
        'overrides',
        'auth-output',
        'auth-policy',
        'functions',
        'script-evaluator',
        'mounts',
      }.contains(key)) {
        throw bad('unknown key "$key"');
      }
    }
    final languagesValue = section['languages'] ?? const ['en'];
    if (languagesValue is! List || languagesValue.isEmpty) {
      throw bad('languages must be a non-empty list, the reference first');
    }
    final languages = [for (final l in languagesValue) '$l'];
    for (final language in languages) {
      if (!RegExp(r'^[a-z]{2,3}(_[A-Za-z0-9]+)?$').hasMatch(language)) {
        throw bad('"$language" is no language code (en, de, pt_BR)');
      }
    }
    final mountsValue = section['mounts'];
    if (mountsValue is! List || mountsValue.isEmpty) {
      throw bad('mounts must be a non-empty list of scope + package');
    }
    final mounts = <ResourceMount>[];
    for (final entry in mountsValue) {
      if (entry is! Map ||
          entry['scope'] is! String ||
          entry['package'] is! String) {
        throw bad('each mount needs a scope and a package (found $entry)');
      }
      final scope = entry['scope'] as String;
      final package = entry['package'] as String;
      final problem = scopeProblem(scope);
      if (problem != null) {
        throw bad('the scope "$scope" of the mount of $package $problem');
      }
      mounts.add(ResourceMount(scope: scope, package: package));
    }
    String? path(String key) {
      final value = section[key];
      if (value == null) return null;
      if (value is! String || value.isEmpty) throw bad('$key must be a path');
      return value;
    }

    final functionsValue = section['functions'] ?? const <Object?>[];
    if (functionsValue is! List ||
        functionsValue.any(
          (f) => f is! String || !RegExp(r'^[A-Za-z_]\w*$').hasMatch(f),
        )) {
      throw bad('functions must be a list of function names');
    }
    final evaluator = section['script-evaluator'] ?? false;
    if (evaluator is! bool) throw bad('script-evaluator must be true or false');
    return TomResourcesConfig(
      functions: [for (final f in functionsValue) '$f'],
      scriptEvaluator: evaluator,
      languages: languages,
      mounts: mounts,
      output: path('output') ?? defaultTextResourcesOutput,
      dart: path('dart'),
      overrides: path('overrides'),
      authOutput: path('auth-output') ?? defaultAuthOutput,
      authPolicy: path('auth-policy') ?? defaultAuthPolicy,
    );
  }
}

/// Why [scope] cannot be a scope path, or null: Tom Core's scopes refuse an
/// empty id and an id holding `.` (the separator), so every segment of the
/// path must be non-empty; and a segment must be a JSON-safe identifier.
String? scopeProblem(String scope) {
  if (scope.isEmpty) return 'is empty';
  for (final segment in scope.split('.')) {
    if (segment.isEmpty) {
      return 'has an empty segment (Tom Core refuses an empty scope id)';
    }
    if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(segment)) {
      return 'has the segment "$segment", which is no identifier '
          '(letters, digits, _)';
    }
  }
  return null;
}

/// The resource files of the packages an application uses, found through
/// its package configuration.
class ResourceSources {
  ResourceSources(this.packageRoots);

  /// Reads `.dart_tool/package_config.json` of [projectDir].
  factory ResourceSources.ofProject(String projectDir) {
    final file = File(p.join(projectDir, '.dart_tool', 'package_config.json'));
    if (!file.existsSync()) {
      throw TomResourcesException('${file.path} is missing: run pub get first');
    }
    final json = jsonDecode(file.readAsStringSync());
    final roots = <String, String>{};
    for (final package in (json as Map)['packages'] as List) {
      final entry = package as Map;
      final rootUri = Uri.parse(entry['rootUri'] as String);
      final root = rootUri.hasScheme
          ? rootUri.toFilePath()
          : p.normalize(p.join(p.dirname(file.path), rootUri.toFilePath()));
      roots[entry['name'] as String] = root;
    }
    return ResourceSources(roots);
  }

  /// Each package's root folder, by name.
  final Map<String, String> packageRoots;

  /// The path of [package]'s file for [language].
  String fileOf(String package, String language) {
    final root = packageRoots[package];
    if (root == null) {
      throw TomResourcesException(
        'the package $package is mounted but not among the application\'s '
        'dependencies (its package configuration)',
      );
    }
    return p.join(root, 'lib', 'resources', '${package}_$language.json');
  }

  /// [package]'s block for [language] (the map under its name), or null when
  /// it has no such file.
  Map<String, Object?>? blockOf(String package, String language) {
    final path = fileOf(package, language);
    final file = File(path);
    if (!file.existsSync()) return null;
    final Object? json;
    try {
      json = jsonDecode(file.readAsStringSync());
    } on FormatException catch (e) {
      throw TomResourcesException('$path is not JSON: ${e.message}');
    }
    if (json is! Map<String, Object?> ||
        json.length != 1 ||
        json[package] is! Map<String, Object?>) {
      throw TomResourcesException(
        '$path: its top level must be the one key "$package" holding an '
        'object',
      );
    }
    return json[package] as Map<String, Object?>;
  }
}

/// The result of an assembly: each language's map, and the warnings.
class TextResourcesResult {
  TextResourcesResult(this.byLanguage, this.warnings, {this.contract});

  /// The reference language assembled from the packages alone (no
  /// overrides), resolved: the texts the code passes its parameters to.
  /// Null for an assembly that was not resolved.
  final Map<String, Object?>? contract;

  /// The assembled map per language, in the configured order.
  final Map<String, Map<String, Object?>> byLanguage;

  /// What was filled from the reference language, and the like.
  final List<String> warnings;
}

/// Assembles every language of [config] from [sources].
///
/// Throws a [TomResourcesException] naming package, scope and entry for: a
/// mounted package without a file for the reference language; two mounts
/// whose blocks would overwrite each other (an entry both place, or a scope
/// that is an entry of a package mounted before it); an override for an
/// entry that does not exist. A language a package lacks is filled from the
/// reference language, entry by entry, with a warning. [readOverrides]
/// answers the overrides map of a language (null: none).
TextResourcesResult assembleTextResources(
  TomResourcesConfig config,
  ResourceSources sources, {
  Map<String, Object?>? Function(String language)? readOverrides,
}) {
  final warnings = <String>[];
  final references = <String, Map<String, Object?>>{};
  for (final mount in config.mounts) {
    final block =
        references[mount.package] ??
        sources.blockOf(mount.package, config.referenceLanguage);
    if (block == null) {
      throw TomResourcesException(
        'the package ${mount.package} (mounted at "${mount.scope}") has no '
        '${p.basename(sources.fileOf(mount.package, config.referenceLanguage))} '
        '(${sources.fileOf(mount.package, config.referenceLanguage)})',
      );
    }
    references[mount.package] = block;
  }
  final byLanguage = <String, Map<String, Object?>>{};
  for (final language in config.languages) {
    final result = <String, Object?>{};
    final owners = <String, ResourceMount>{};
    for (final mount in config.mounts) {
      final reference = references[mount.package]!;
      Map<String, Object?> block;
      if (language == config.referenceLanguage) {
        block = reference;
      } else {
        final own = sources.blockOf(mount.package, language);
        if (own == null) {
          warnings.add(
            '${mount.package} has no ${mount.package}_$language.json: its '
            '${config.referenceLanguage} texts are used for $language',
          );
          block = reference;
        } else {
          final filled = <String>[];
          block = _fill(own, reference, '', filled);
          if (filled.isNotEmpty) {
            warnings.add(
              '${mount.package}_$language.json lacks ${filled.length} '
              'entr${filled.length == 1 ? 'y' : 'ies'} its '
              '${config.referenceLanguage} file has, filled from it: '
              '${filled.take(5).join(', ')}${filled.length > 5 ? ', ...' : ''}',
            );
          }
        }
      }
      _place(result, owners, mount, block);
    }
    final overrides = readOverrides?.call(language);
    if (overrides != null) _override(result, overrides, '', language);
    byLanguage[language] = result;
  }
  return TextResourcesResult(byLanguage, warnings);
}

/// Assembles every language of [config] from [sources] as
/// [assembleTextResources] does, then resolves each with Tom Core's
/// structural resolver: `@ref:`, `@file:`, `@tree:`, `...` and `@remove`
/// are carried out, so the result holds none. The packages' blocks are the
/// stems, under their scopes, and a language's overrides the last stem
/// ([readOverrides]; [overridesFileOf] names its file, which `@file:` and
/// `@tree:` start from). Context stems are not assembled.
///
/// The checks of [assembleTextResources] (collisions, an override naming an
/// entry that does not exist) run on the packages' files and the resolved
/// texts; a directive that cannot be resolved (a missing target or file, a
/// cycle) throws a [TomResourcesException] naming the language, the key and
/// the file.
Future<TextResourcesResult> assembleResolvedTextResources(
  TomResourcesConfig config,
  ResourceSources sources, {
  Map<String, Object?>? Function(String language)? readOverrides,
  String? Function(String language)? overridesFileOf,
}) async {
  final checked = assembleTextResources(config, sources);
  final byLanguage = <String, Map<String, Object?>>{};
  Map<String, Object?>? contract;
  for (final language in config.languages) {
    final base = await resolveTexts(config, sources, language);
    if (language == config.referenceLanguage) contract = base;
    final overrides = readOverrides?.call(language);
    if (overrides == null) {
      byLanguage[language] = base;
      continue;
    }
    // The override rules, on the resolved texts: an entry must exist (or be
    // in one of Tom Core's global sections).
    _override(_copy(base), overrides, '', language);
    byLanguage[language] = await resolveTexts(
      config,
      sources,
      language,
      overrides: overrides,
      overridesFile: overridesFileOf?.call(language),
    );
  }
  return TextResourcesResult(byLanguage, checked.warnings, contract: contract);
}

/// [own] with every entry of [reference] it lacks added (in [reference]'s
/// order, then [own]'s extra entries); the dotted paths added go to
/// [filled].
Map<String, Object?> _fill(
  Map<String, Object?> own,
  Map<String, Object?> reference,
  String path,
  List<String> filled,
) {
  final out = <String, Object?>{};
  for (final entry in reference.entries) {
    final at = path.isEmpty ? entry.key : '$path.${entry.key}';
    final mine = own[entry.key];
    if (mine == null) {
      out[entry.key] = entry.value;
      filled.add(at);
    } else if (mine is Map<String, Object?> &&
        entry.value is Map<String, Object?>) {
      out[entry.key] = _fill(
        mine,
        entry.value as Map<String, Object?>,
        at,
        filled,
      );
    } else {
      out[entry.key] = mine;
    }
  }
  for (final entry in own.entries) {
    out.putIfAbsent(entry.key, () => entry.value);
  }
  return out;
}

/// Places [block] under [mount]'s scope in [result]. [owners] records the
/// mount that placed each entry (dotted path), so a collision names both.
void _place(
  Map<String, Object?> result,
  Map<String, ResourceMount> owners,
  ResourceMount mount,
  Map<String, Object?> block,
) {
  final segments = mount.scope.split('.');
  var node = result;
  var path = '';
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    path = path.isEmpty ? segment : '$path.$segment';
    final last = i == segments.length - 1;
    final existing = node[segment];
    final owner = owners[path];
    if (last && existing != null && owner != null) {
      throw TomResourcesException(
        'the mount of ${mount.package} at "${mount.scope}" would overwrite '
        '${owner.scope == mount.scope ? 'the mount of ${owner.package} at the same scope' : 'the entry "$path" of ${owner.package} (mounted at "${owner.scope}")'}',
      );
    }
    if (existing == null) {
      final created = <String, Object?>{};
      node[segment] = created;
      node = created;
    } else if (existing is Map<String, Object?>) {
      node = existing;
    } else {
      throw TomResourcesException(
        'the mount of ${mount.package} at "${mount.scope}" runs into the '
        'text "$path" of ${owner?.package ?? 'another mount'}',
      );
    }
  }
  _merge(node, block, path, mount, owners);
}

void _merge(
  Map<String, Object?> into,
  Map<String, Object?> block,
  String path,
  ResourceMount mount,
  Map<String, ResourceMount> owners,
) {
  owners.putIfAbsent(path, () => mount);
  for (final entry in block.entries) {
    final at = '$path.${entry.key}';
    final existing = into[entry.key];
    final value = entry.value;
    if (existing == null) {
      into[entry.key] = value is Map<String, Object?> ? _copy(value) : value;
      _own(at, value, mount, owners);
    } else if (existing is Map<String, Object?> &&
        value is Map<String, Object?> &&
        owners[at] == null) {
      // A junction only: the path of a mount further down.
      _merge(existing, value, at, mount, owners);
    } else {
      final owner = owners[at];
      throw TomResourcesException(
        'the mounts of ${mount.package} at "${mount.scope}" and '
        '${owner == null ? 'another package' : '${owner.package} at "${owner.scope}"'} '
        'both place the entry "$at"',
      );
    }
  }
}

void _own(
  String path,
  Object? value,
  ResourceMount mount,
  Map<String, ResourceMount> owners,
) {
  owners[path] = mount;
  if (value is Map<String, Object?>) {
    for (final entry in value.entries) {
      _own('$path.${entry.key}', entry.value, mount, owners);
    }
  }
}

Map<String, Object?> _copy(Map<String, Object?> map) => {
  for (final entry in map.entries)
    entry.key: entry.value is Map<String, Object?>
        ? _copy(entry.value as Map<String, Object?>)
        : entry.value,
};

/// Lays [overrides] over [result]: every text must replace one that exists,
/// except in a top-level section of Tom Core's global captions
/// ([tomCoreGlobalSections]) that no mount placed, whose entries are added.
void _override(
  Map<String, Object?> result,
  Map<String, Object?> overrides,
  String path,
  String language, {
  bool adding = false,
}) {
  for (final entry in overrides.entries) {
    final at = path.isEmpty ? entry.key : '$path.${entry.key}';
    final value = entry.value;
    final existing = result[entry.key];
    final adds =
        adding ||
        (path.isEmpty &&
            existing == null &&
            tomCoreGlobalSections.contains(entry.key));
    if (value is Map<String, Object?>) {
      if (existing is Map<String, Object?>) {
        _override(existing, value, at, language, adding: adding);
      } else if (existing == null && adds) {
        result[entry.key] = _copy(value);
      } else {
        throw TomResourcesException(
          'the overrides for $language name "$at", which the assembled file '
          'does not have',
        );
      }
    } else if (value is String) {
      if (existing is String || (existing == null && adds)) {
        result[entry.key] = value;
      } else {
        throw TomResourcesException(
          'the overrides for $language name "$at", which the assembled file '
          'does not have as a text',
        );
      }
    } else {
      throw TomResourcesException(
        'the overrides for $language hold "$at" as ${value.runtimeType}; '
        'texts and maps only',
      );
    }
  }
}

/// The language slot of a package's authorization file:
/// `lib/resources/<package>_auth.json`.
const String authFileSlot = 'auth';

/// The assembled authorization file: the [catalogue] (every mount's block
/// under its scope) and the application's [policy] as it was read.
class AuthResourcesResult {
  AuthResourcesResult(this.catalogue, this.policy);

  /// The packages' declarations under their scopes, in mount order.
  final Map<String, Object?> catalogue;

  /// The policy, or null when the application has none.
  final Map<String, Object?>? policy;

  /// The file's content: `catalogue`, then `policy` when there is one.
  Map<String, Object?> toJson() => {
    'catalogue': catalogue,
    if (policy != null) 'policy': policy,
  };
}

/// Assembles the authorization file of [config] from [sources] and the
/// application's [policy] (read from [policyFile]), or answers null when no
/// mounted package has an authorization file and there is no policy.
///
/// Each mounted package's `lib/resources/<package>_auth.json` (optional) is
/// checked with Tom Core's parser ([TomCatalogueAuthorization]) and placed
/// under the mount's scope with the texts' collision rules. The policy is
/// checked with the same parser against the assembled catalogue, and every
/// path pattern must match at least one element. Throws a
/// [TomResourcesException] naming the file and the entry for: an unknown
/// grade, tag or fallback, a role without a fallback, an invalid pattern, a
/// pattern that matches no element, two mounts placing the same entry.
AuthResourcesResult? assembleAuthorization(
  TomResourcesConfig config,
  ResourceSources sources, {
  Map<String, Object?>? policy,
  String policyFile = defaultAuthPolicy,
}) {
  final catalogue = <String, Object?>{};
  final owners = <String, ResourceMount>{};
  final checked = <String>{};
  for (final mount in config.mounts) {
    final block = sources.blockOf(mount.package, authFileSlot);
    if (block == null) continue;
    final file = sources.fileOf(mount.package, authFileSlot);
    if (checked.add(mount.package)) {
      try {
        TomCatalogueAuthorization.fromJson({
          'catalogue': {mount.package: block},
        });
      } on TomCatalogueAuthorizationException catch (e) {
        throw TomResourcesException(
          '$file: ${_withoutPrefix(e.path, 'catalogue')}: ${e.message}',
        );
      }
    }
    _place(catalogue, owners, mount, block);
  }
  if (catalogue.isEmpty && policy == null) return null;
  final TomCatalogueAuthorization parsed;
  try {
    parsed = TomCatalogueAuthorization.fromJson({
      'catalogue': catalogue,
      'policy': ?policy,
    });
  } on TomCatalogueAuthorizationException catch (e) {
    throw TomResourcesException(
      '$policyFile: ${_withoutPrefix(e.path, 'policy')}: ${e.message}',
    );
  }
  final rules = parsed.policy;
  if (rules != null) {
    final elements = parsed.elementPaths;
    void requireMatch(String where, String pattern, bool Function(String) m) {
      if (!elements.any(m)) {
        throw TomResourcesException(
          '$policyFile: $where: the pattern "$pattern" matches no element of '
          'the assembled catalogue',
        );
      }
    }

    for (final rule in rules.globalPaths) {
      requireMatch(
        'global.paths.${rule.pattern}',
        '${rule.pattern}',
        rule.pattern.matches,
      );
    }
    for (final role in rules.roles.entries) {
      for (final rule in role.value.paths) {
        requireMatch(
          'roles.${role.key}.paths.${rule.pattern}',
          '${rule.pattern}',
          rule.pattern.matches,
        );
      }
    }
  }
  return AuthResourcesResult(catalogue, policy);
}

/// Assembles the authorization file as [assembleAuthorization] does, from
/// the packages' files and [policy] resolved with Tom Core's structural
/// resolver (without a locale chain): the packages' blocks are stems under
/// their scopes, the policy the last stem.
Future<AuthResourcesResult?> assembleResolvedAuthorization(
  TomResourcesConfig config,
  ResourceSources sources, {
  Map<String, Object?>? policy,
  String policyFile = defaultAuthPolicy,
  String? policyPath,
}) async {
  final resolved = await resolveAuthorization(
    config,
    sources,
    policy: policy,
    policyFile: policyPath ?? policyFile,
  );
  final catalogue = resolved['catalogue'];
  return assembleAuthorization(
    config,
    _ResolvedAuthSources(
      sources,
      config,
      catalogue is Map<String, Object?> ? catalogue : const {},
    ),
    policy: resolved['policy'] as Map<String, Object?>?,
    policyFile: policyFile,
  );
}

/// [sources] whose authorization blocks are the resolved catalogue's, each
/// read at the scope its package is first mounted at.
class _ResolvedAuthSources extends ResourceSources {
  _ResolvedAuthSources(this.files, this.config, this.catalogue)
    : super(files.packageRoots);

  final ResourceSources files;
  final TomResourcesConfig config;
  final Map<String, Object?> catalogue;

  @override
  Map<String, Object?>? blockOf(String package, String language) {
    final own = files.blockOf(package, language);
    if (language != authFileSlot || own == null) return own;
    final mount = config.mounts.firstWhere((m) => m.package == package);
    Object? node = catalogue;
    for (final segment in mount.scope.split('.')) {
      node = node is Map<String, Object?> ? node[segment] : null;
    }
    if (node is! Map<String, Object?>) return own;
    // The resolved catalogue holds, below this scope, the blocks of the
    // packages mounted further down (a component and the core it carries):
    // they are placed by their own mounts, so they are left out here.
    final below = [
      for (final other in config.mounts)
        if (other.scope.startsWith('${mount.scope}.'))
          other.scope.substring(mount.scope.length + 1).split('.'),
    ];
    return below.isEmpty ? node : _without(node, below);
  }

  /// [block] without the entries at the relative [paths].
  static Map<String, Object?> _without(
    Map<String, Object?> block,
    List<List<String>> paths,
  ) {
    final out = <String, Object?>{};
    for (final entry in block.entries) {
      final matching = [
        for (final path in paths)
          if (path.first == entry.key) path,
      ];
      if (matching.isEmpty) {
        out[entry.key] = entry.value;
      } else if (matching.any((path) => path.length == 1)) {
        continue;
      } else if (entry.value is Map<String, Object?>) {
        out[entry.key] = _without(entry.value as Map<String, Object?>, [
          for (final path in matching) path.sublist(1),
        ]);
      } else {
        out[entry.key] = entry.value;
      }
    }
    return out;
  }
}

String _withoutPrefix(String path, String prefix) {
  if (path == prefix) return '(top)';
  return path.startsWith('$prefix.') ? path.substring(prefix.length + 1) : path;
}

/// Reads the application's policy ([TomResourcesConfig.authPolicy]) in
/// [projectDir] as plain JSON data, or null when there is no such file.
Map<String, Object?>? readAuthPolicy(
  String projectDir,
  TomResourcesConfig config,
) {
  final path = p.join(projectDir, config.authPolicy);
  final file = File(path);
  if (!file.existsSync()) return null;
  final Object? yaml;
  try {
    yaml = loadYaml(file.readAsStringSync());
  } on YamlException catch (e) {
    throw TomResourcesException('$path: ${e.message}');
  }
  final plain = _plain(yaml);
  if (plain is! Map<String, Object?>) {
    throw TomResourcesException('$path must hold a map (global, roles)');
  }
  return plain;
}

/// [yaml] as plain JSON data: maps with string keys, lists, scalars.
Object? _plain(Object? yaml) {
  if (yaml is Map) {
    return <String, Object?>{
      for (final entry in yaml.entries) '${entry.key}': _plain(entry.value),
    };
  }
  if (yaml is List) return [for (final item in yaml) _plain(item)];
  return yaml;
}

/// [map] as the JSON a file holds: two-space indent, a final line break.
String encodeTextResources(Map<String, Object?> map) =>
    '${const JsonEncoder.withIndent('  ').convert(map)}\n';

/// Every language's map as a Dart source file: a `const` map from the
/// language code to its texts, for a program that cannot read a file at
/// start (a compiled executable without its assets).
String dartTextResources(
  Map<String, Map<String, Object?>> byLanguage, {
  required String app,
}) {
  final out = StringBuffer()
    ..writeln('// GENERATED by `buildkit :tom-resources` from the')
    ..writeln("// `tom-resources:` section of $app's buildkit.yaml: do not")
    ..writeln('// edit, change the packages\' resource files and run it again.')
    ..writeln()
    ..writeln("/// $app's texts per language code, assembled from the")
    ..writeln('/// resource files of the packages it mounts (install one with')
    ..writeln('/// `TomTextResourceProvider.from`).')
    ..write('const Map<String, Map<String, Object?>> textResources = ');
  _dartMap(out, byLanguage, 0);
  out.writeln(';');
  return out.toString();
}

void _dartMap(StringBuffer out, Map<String, Object?> map, int depth) {
  final indent = '  ' * (depth + 1);
  out.writeln('<String, Object?>{');
  for (final entry in map.entries) {
    out.write('$indent${_dartString(entry.key)}: ');
    final value = entry.value;
    if (value is Map<String, Object?>) {
      _dartMap(out, value, depth + 1);
    } else {
      out.write(_dartString('$value'));
    }
    out.writeln(',');
  }
  out.write('${'  ' * depth}}');
}

String _dartString(String text) {
  final escaped = text
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r')
      .replaceAll('\t', r'\t');
  return "'$escaped'";
}

/// The files an assembly of the project in [projectDir] writes, by path
/// relative to it, with their contents: each language's JSON file and, when
/// configured, the Dart source.
Map<String, String> tomResourceFiles(
  String projectDir,
  TomResourcesConfig config,
  TextResourcesResult result, {
  AuthResourcesResult? authorization,
}) {
  final app = _pubspecName(projectDir);
  String expand(String template, [String? language]) => template
      .replaceAll('{app}', app)
      .replaceAll('{language}', language ?? '');
  final files = <String, String>{
    for (final language in config.languages)
      expand(config.output, language): encodeTextResources(
        result.byLanguage[language]!,
      ),
  };
  final dart = config.dart;
  if (dart != null) {
    files[expand(dart)] = dartTextResources(result.byLanguage, app: app);
  }
  if (authorization != null) {
    files[expand(config.authOutput)] = encodeTextResources(
      authorization.toJson(),
    );
  }
  return files;
}

/// Reads the overrides file of [language] in [projectDir], or null.
Map<String, Object?>? readTextOverrides(
  String projectDir,
  TomResourcesConfig config,
  String language,
) {
  final template = config.overrides;
  if (template == null) return null;
  final path = p.join(projectDir, template.replaceAll('{language}', language));
  final file = File(path);
  if (!file.existsSync()) return null;
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw TomResourcesException('$path is not JSON: ${e.message}');
  }
  if (json is! Map<String, Object?>) {
    throw TomResourcesException('$path must hold a JSON object');
  }
  return json;
}

String _pubspecName(String projectDir) {
  final file = File(p.join(projectDir, 'pubspec.yaml'));
  final yaml = file.existsSync() ? loadYaml(file.readAsStringSync()) : null;
  final name = yaml is YamlMap ? yaml['name'] : null;
  return name is String ? name : p.basename(p.normalize(projectDir));
}

/// What [runTomResources] did.
class TomResourcesRun {
  TomResourcesRun({
    required this.written,
    required this.unchanged,
    required this.differing,
    required this.warnings,
    this.findings = const [],
  });

  /// What the resource check found. With an error among them nothing is
  /// written.
  final List<ResourceFinding> findings;

  /// Whether the check found an error.
  bool get hasErrors => findings.any((f) => f.isError);

  /// Files written (relative paths).
  final List<String> written;

  /// Files already up to date.
  final List<String> unchanged;

  /// With `check`: files missing or differing from a fresh assembly.
  final List<String> differing;

  /// The assembly's warnings.
  final List<String> warnings;
}

/// Assembles the resource files of the project in [projectDir] (resolved,
/// [assembleResolvedTextResources], [assembleResolvedAuthorization]), runs
/// the resource check ([checkTomResources]) and writes them; with [check],
/// writes nothing and reports the files that differ from a fresh assembly.
/// A check that finds an error writes nothing either. Null when the project
/// has no `tom-resources:` section.
Future<TomResourcesRun?> runTomResources(
  String projectDir, {
  bool check = false,
}) async {
  final config = TomResourcesConfig.load(projectDir);
  if (config == null) return null;
  final sources = ResourceSources.ofProject(projectDir);
  final overrides = config.overrides;
  final result = await assembleResolvedTextResources(
    config,
    sources,
    readOverrides: (language) =>
        readTextOverrides(projectDir, config, language),
    overridesFileOf: overrides == null
        ? null
        : (language) =>
              p.join(projectDir, overrides.replaceAll('{language}', language)),
  );
  final authorization = await assembleResolvedAuthorization(
    config,
    sources,
    policy: readAuthPolicy(projectDir, config),
    policyFile: config.authPolicy,
    policyPath: p.join(projectDir, config.authPolicy),
  );
  final findings = checkTomResources(
    config,
    byLanguage: result.byLanguage,
    contract: result.contract ?? const {},
    packageRoots: sources.packageRoots,
  );
  if (findings.any((f) => f.isError)) {
    return TomResourcesRun(
      written: const [],
      unchanged: const [],
      differing: const [],
      warnings: result.warnings,
      findings: findings,
    );
  }
  final files = tomResourceFiles(
    projectDir,
    config,
    result,
    authorization: authorization,
  );
  final written = <String>[];
  final unchanged = <String>[];
  final differing = <String>[];
  for (final entry in files.entries) {
    final file = File(p.join(projectDir, entry.key));
    final current = file.existsSync() ? file.readAsStringSync() : null;
    if (current == entry.value) {
      unchanged.add(entry.key);
    } else if (check) {
      differing.add(entry.key);
    } else {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(entry.value);
      written.add(entry.key);
    }
  }
  return TomResourcesRun(
    written: written,
    unchanged: unchanged,
    differing: differing,
    warnings: result.warnings,
    findings: findings,
  );
}
