/// The typed configuration of the build files: `buildkit_master.yaml`
/// ([WorkspaceConfig], with its repository scopes) and `buildkit.yaml`
/// ([ProjectConfig]). The sections the model knows are typed; every other
/// section is kept raw ([WorkspaceConfig.rawSections],
/// [ProjectConfig.rawSections]), so no file loses anything.
library;

import '../model/config_file.dart';
import 'bundle_native_config.dart';
import 'checks_config.dart';
import 'package_release_config.dart';
import 'profiles_config.dart';
import 'project_tools.dart';
import 'regenerate_config.dart';
import 'schema_node.dart';
import 'test_families.dart';
import 'test_profiles.dart';
import 'schemas/buildkit_master_schema.dart';
import 'schemas/buildkit_schema.dart';
import 'schemas/checks_schema.dart';

/// Where a setting's value comes from, lowest first.
enum ConfigOrigin {
  /// The model's declaration (the schema's `default`).
  modelDefault,

  /// `buildkit_master.yaml`.
  workspace,

  /// A repository scope of `buildkit_master.yaml` (`scopes:`).
  repository,

  /// `buildkit.yaml`.
  project,
}

/// A setting's value with where it comes from.
class Setting<T> {
  const Setting(this.value, this.origin, {this.file});

  final T value;
  final ConfigOrigin origin;

  /// The file the value is written in (relative to the root), null for a
  /// model default.
  final String? file;

  @override
  String toString() => '$value (${origin.name}${file == null ? '' : ' $file'})';
}

/// The navigation keys both files share (traversal defaults).
class NavigationConfig {
  const NavigationConfig({
    this.scan,
    this.recursive,
    this.exclude = const [],
    this.excludeProjects = const [],
    this.recursionExclude = const [],
  });

  final String? scan;
  final bool? recursive;
  final List<String> exclude;
  final List<String> excludeProjects;
  final List<String> recursionExclude;

  static NavigationConfig read(Object? raw) {
    if (raw is! Map) return const NavigationConfig();
    List<String> list(String a, String b) {
      final v = raw[a] ?? raw[b];
      if (v is List) return [for (final x in v) '$x'];
      if (v is String) return [v];
      return const [];
    }

    final recursive = raw['recursive'];
    return NavigationConfig(
      scan: raw['scan']?.toString(),
      recursive: recursive is bool ? recursive : null,
      exclude: list('exclude', 'exclude'),
      excludeProjects: list('exclude-projects', 'excludeProjects'),
      recursionExclude: list('recursion-exclude', 'recursionExclude'),
    );
  }
}

/// The keys of `buildkit_master.yaml` the model types.
const workspaceTypedKeys = {'navigation', checksKey, scopesKey, releaseKey};

/// The keys of `buildkit.yaml` the model types.
const projectTypedKeys = {
  'project_id',
  'name',
  'natures',
  'description',
  'license',
  'recursive',
  'navigation',
  checksKey,
  toolsKey,
  regenerateKey,
  testProfilesKey,
  buildProfilesKey,
  applicationKey,
  runProfilesKey,
  benchKey,
  packageKey,
  bundleNativeKey,
  conformanceKey,
  goldenKey,
  examplesKey,
};

/// A repository scope of `buildkit_master.yaml`: the repository's path
/// (relative to the file's folder), its `checks:` and its `release:`.
class RepositoryScope {
  const RepositoryScope(this.scope, this.checks, {this.release = const {}});

  final String scope;
  final ChecksConfig checks;

  /// The repository's release entries, by name.
  final Map<String, ReleaseEntry> release;
}

/// A `buildkit_master.yaml`, typed.
class WorkspaceConfig {
  WorkspaceConfig._(
    this.file,
    this.navigation,
    this.checks,
    this.scopes,
    this.release,
  );

  /// The file as read (path, raw YAML, schema reference).
  final ConfigFile file;
  final NavigationConfig navigation;
  final ChecksConfig checks;
  final List<RepositoryScope> scopes;

  /// The release entries of the repository holding the file (`release:`),
  /// by name.
  final Map<String, ReleaseEntry> release;

  /// The sections the model does not type, as read.
  Map<String, Object?> get rawSections => {
    for (final e in file.raw.entries)
      if (!workspaceTypedKeys.contains(e.key)) e.key: e.value,
  };

  /// Reads [file]; what breaks the typed sections' rules goes to
  /// [problems].
  static WorkspaceConfig read(
    ConfigFile file, {
    required List<ConfigProblem> problems,
  }) {
    final scopes = <RepositoryScope>[];
    final raw = file.raw[scopesKey];
    if (raw is List) {
      for (var i = 0; i < raw.length; i++) {
        final s = raw[i];
        final at = '$scopesKey[$i]';
        if (s is! Map || s['scope'] is! String || '${s['scope']}'.isEmpty) {
          problems.add(
            ConfigProblem(file.path, at, 'a scope without `scope:`'),
          );
          continue;
        }
        scopes.add(
          RepositoryScope(
            '${s['scope']}',
            ChecksConfig.read(
              s[checksKey],
              file: file.path,
              key: '$at.$checksKey',
              problems: problems,
            ),
            release: ReleaseEntry.read(
              s[releaseKey],
              file: file.path,
              key: '$at.$releaseKey',
              problems: problems,
            ),
          ),
        );
      }
    } else if (raw != null) {
      problems.add(ConfigProblem(file.path, scopesKey, 'not a list'));
    }
    return WorkspaceConfig._(
      file,
      NavigationConfig.read(file.raw['navigation']),
      ChecksConfig.read(
        file.raw[checksKey],
        file: file.path,
        problems: problems,
      ),
      scopes,
      ReleaseEntry.read(
        file.raw[releaseKey],
        file: file.path,
        key: releaseKey,
        problems: problems,
      ),
    );
  }
}

/// A `buildkit.yaml`, typed.
class ProjectConfig {
  ProjectConfig._(
    this.file,
    this.navigation,
    this.checks,
    this.tools,
    this.testProfiles,
    this.regenerate,
    this.buildProfiles,
    this.application,
    this.runProfiles,
    this.bench,
    this.package,
    this.bundleNative,
    this.conformance,
    this.golden,
    this.examples,
  );

  final ConfigFile file;
  final NavigationConfig navigation;
  final ChecksConfig checks;

  /// The project's own programs (`tools:`), by name.
  final Map<String, ProjectTool> tools;

  /// The project's generated artefacts (`regenerate:`), by name.
  final Map<String, RegenerateEntry> regenerate;

  /// The project's named builds (`build-profiles:`), by name.
  final Map<String, BuildProfile> buildProfiles;

  /// The project's application (`application:`); null without one.
  final ApplicationConfig? application;

  /// The project's named runs (`run:`), by name.
  final Map<String, RunProfile> runProfiles;

  /// The project's benchmarks (`bench:`), by name.
  final Map<String, BenchEntry> bench;

  /// How the project is packaged (`package:`); null without it.
  final PackageConfig? package;

  /// The native binaries placed in its macOS application bundle
  /// (`bundle-native:`); null without it.
  final BundleNativeConfig? bundleNative;

  /// The corpus and its runner per language (`conformance:`); null without.
  final ConformanceConfig? conformance;

  /// The golden writers and their comparison (`golden:`); null without.
  final GoldenConfig? golden;

  /// The examples and their expected output (`examples:`); null without.
  final ExamplesConfig? examples;

  /// The project's test profiles (`test-profiles:`), by name.
  final Map<String, TestProfile> testProfiles;

  String? get projectId => file.raw['project_id']?.toString();
  String? get name => file.raw['name']?.toString();
  String? get description => file.raw['description']?.toString();
  String? get license => file.raw['license']?.toString();

  /// The custom natures (`natures:`), as written.
  List<String> get natures => switch (file.raw['natures']) {
    final List<Object?> l => [for (final n in l) '$n'],
    final String s => [s],
    _ => const [],
  };

  /// `recursive:` with its origin (the model's default: true).
  Setting<bool> get recursive {
    final v = file.raw['recursive'];
    return v is bool
        ? Setting(v, ConfigOrigin.project, file: file.path)
        : Setting(
            schemaDefault(buildkitSchema.root, ['recursive']) as bool? ?? true,
            ConfigOrigin.modelDefault,
          );
  }

  /// The sections the model does not type, as read.
  Map<String, Object?> get rawSections => {
    for (final e in file.raw.entries)
      if (!projectTypedKeys.contains(e.key)) e.key: e.value,
  };

  static ProjectConfig read(
    ConfigFile file, {
    required List<ConfigProblem> problems,
  }) => ProjectConfig._(
    file,
    NavigationConfig.read(file.raw['navigation']),
    ChecksConfig.read(file.raw[checksKey], file: file.path, problems: problems),
    ProjectTool.read(file.raw[toolsKey], file: file.path, problems: problems),
    TestProfile.read(
      file.raw[testProfilesKey],
      file: file.path,
      problems: problems,
    ),
    RegenerateEntry.read(
      file.raw[regenerateKey],
      file: file.path,
      problems: problems,
    ),
    BuildProfile.read(
      file.raw[buildProfilesKey],
      file: file.path,
      problems: problems,
    ),
    ApplicationConfig.read(
      file.raw[applicationKey],
      file: file.path,
      problems: problems,
    ),
    RunProfile.read(
      file.raw[runProfilesKey],
      file: file.path,
      problems: problems,
    ),
    BenchEntry.read(file.raw[benchKey], file: file.path, problems: problems),
    PackageConfig.read(
      file.raw[packageKey],
      file: file.path,
      problems: problems,
    ),
    BundleNativeConfig.read(
      file.raw[bundleNativeKey],
      file: file.path,
      problems: problems,
    ),
    ConformanceConfig.read(
      file.raw[conformanceKey],
      file: file.path,
      problems: problems,
    ),
    GoldenConfig.read(file.raw[goldenKey], file: file.path, problems: problems),
    ExamplesConfig.read(
      file.raw[examplesKey],
      file: file.path,
      problems: problems,
    ),
  );
}

/// The `default` the declaration [node] gives the key at [path] (property
/// names, from [node]), or null.
Object? schemaDefault(SchemaNode node, List<String> path) {
  SchemaNode? at = node;
  for (final key in path) {
    at = at?.properties?[key];
  }
  return at?.defaultValue;
}

/// The navigation settings of a project, each with its origin: the
/// project's `navigation:` over its workspace's, over the model's defaults
/// (`buildkit_master.yaml`'s declaration).
class NavigationSettings {
  NavigationSettings({
    required this.scan,
    required this.recursive,
    required this.exclude,
    required this.excludeProjects,
    required this.recursionExclude,
  });

  final Setting<String> scan;
  final Setting<bool> recursive;
  final Setting<List<String>> exclude;
  final Setting<List<String>> excludeProjects;
  final Setting<List<String>> recursionExclude;

  /// The layered settings of [project] under [workspace] (either may be
  /// null).
  static NavigationSettings resolve({
    WorkspaceConfig? workspace,
    ProjectConfig? project,
  }) {
    final nav = buildkitMasterSchema.root.properties!['navigation']!;
    Setting<T> pick<T>(
      String key,
      T? Function(NavigationConfig n) read,
      T fallback,
    ) {
      final p = project == null ? null : read(project.navigation);
      if (p != null) {
        return Setting(p, ConfigOrigin.project, file: project!.file.path);
      }
      final w = workspace == null ? null : read(workspace.navigation);
      if (w != null) {
        return Setting(w, ConfigOrigin.workspace, file: workspace!.file.path);
      }
      final d = schemaDefault(nav, [key]);
      return Setting(d is T ? d : fallback, ConfigOrigin.modelDefault);
    }

    List<String>? list(List<String> l) => l.isEmpty ? null : l;
    return NavigationSettings(
      scan: pick('scan', (n) => n.scan, '.'),
      recursive: pick('recursive', (n) => n.recursive, false),
      exclude: pick('exclude', (n) => list(n.exclude), const []),
      excludeProjects: pick(
        'exclude-projects',
        (n) => list(n.excludeProjects),
        const [],
      ),
      recursionExclude: pick(
        'recursion-exclude',
        (n) => list(n.recursionExclude),
        const [],
      ),
    );
  }
}

/// A rule's configuration at a place: its parameters (each with its
/// origin), its severity, whether it is switched off (with the reason), and
/// the exceptions of every level that holds the place.
class RuleSettings {
  const RuleSettings({
    required this.rule,
    required this.parameters,
    this.severity,
    this.off,
    this.exceptions = const [],
    this.when,
  });

  final String rule;

  /// The condition (an eval callback) under which the rule runs here, with
  /// where it is written; null when there is none (the deepest level wins).
  final Setting<String>? when;
  final Map<String, Setting<Object?>> parameters;
  final Setting<CheckSeverity>? severity;

  /// The reason it is switched off, with where; null when it is on.
  final Setting<String>? off;
  final List<({CheckException exception, ConfigOrigin origin, String file})>
  exceptions;

  /// Layers [rule]'s configuration: [defaults] (the rule's declared
  /// parameters and severity), then each level of [levels], lowest first.
  static RuleSettings layer(
    String rule, {
    Map<String, Object?> defaults = const {},
    CheckSeverity? defaultSeverity,
    required List<({ChecksConfig checks, ConfigOrigin origin, String file})>
    levels,
  }) {
    final parameters = <String, Setting<Object?>>{
      for (final e in defaults.entries)
        e.key: Setting<Object?>(e.value, ConfigOrigin.modelDefault),
    };
    Setting<CheckSeverity>? severity = defaultSeverity == null
        ? null
        : Setting(defaultSeverity, ConfigOrigin.modelDefault);
    Setting<String>? off;
    Setting<String>? when;
    final exceptions =
        <({CheckException exception, ConfigOrigin origin, String file})>[];
    for (final level in levels) {
      for (final e in (level.checks.settings[rule] ?? const {}).entries) {
        parameters[e.key] = Setting(e.value, level.origin, file: level.file);
      }
      final s = level.checks.severity[rule];
      if (s != null) severity = Setting(s, level.origin, file: level.file);
      final reason = level.checks.off[rule];
      if (reason != null) off = Setting(reason, level.origin, file: level.file);
      final condition = level.checks.when[rule];
      if (condition != null) {
        when = Setting(condition, level.origin, file: level.file);
      }
      for (final x in level.checks.exceptions) {
        if (x.rule == rule) {
          exceptions.add((
            exception: x,
            origin: level.origin,
            file: level.file,
          ));
        }
      }
    }
    return RuleSettings(
      rule: rule,
      parameters: parameters,
      severity: severity,
      off: off,
      exceptions: exceptions,
      when: when,
    );
  }
}
