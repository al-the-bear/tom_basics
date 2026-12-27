/// The `test-profiles:` section of a `buildkit.yaml`: named test runs with
/// what they need around them — services started from a Docker image or a
/// Docker Compose file, environment, test tags, a time-zone matrix, a
/// narrowed PATH, tokens — run by `testkit :test --profile <name>`.
library;

import 'checks_config.dart' show ConfigProblem;
import 'test_families.dart';

/// The key of the section.
const testProfilesKey = 'test-profiles';

/// A profile's name: lower case, digits, `-` and `_`.
const profileNamePattern = r'^[a-z][a-z0-9_-]*$';

/// How long a service may take to become ready when its profile says
/// nothing.
const defaultReadyTimeout = Duration(seconds: 60);

/// When a service counts as ready: an HTTP URL answering 2xx, a D4rt eval
/// callback answering true (polled), or — for a Compose file — the
/// services' own health checks (`docker compose up --wait`).
class ServiceReadiness {
  const ServiceReadiness({
    this.http,
    this.eval,
    this.timeout = defaultReadyTimeout,
  });

  /// A URL polled until it answers with a 2xx status.
  final String? http;

  /// A D4rt eval callback (one expression; `project`, `env`, `tool(name)`,
  /// `exists(path)` and `succeeds(command, args)` in scope) polled until it
  /// answers true.
  final String? eval;

  /// How long the checks may take before the profile fails.
  final Duration timeout;
}

/// A service a profile starts before its tests and removes after them.
sealed class TestService {
  const TestService({required this.ready});

  final ServiceReadiness ready;
}

/// A container started from [image].
class ImageService extends TestService {
  const ImageService({
    required this.image,
    this.name,
    this.args = const [],
    this.ports = const {},
    this.env = const {},
    super.ready = const ServiceReadiness(),
  });

  final String image;

  /// A short name for messages and the container's name; default the
  /// image's name without registry and tag.
  final String? name;

  /// The arguments after the image (the container's command).
  final List<String> args;

  /// Container port → host port, published on 127.0.0.1.
  final Map<String, int> ports;

  /// The container's environment.
  final Map<String, String> env;

  /// [name], else the image's last path segment without its tag.
  String get label =>
      name ?? image.split('/').last.split('@').first.split(':').first;
}

/// The services of a Docker Compose file, relative to the project.
class ComposeService extends TestService {
  const ComposeService({
    required this.file,
    this.services = const [],
    super.ready = const ServiceReadiness(),
  });

  final String file;

  /// The file's services to start; empty: all of them.
  final List<String> services;
}

/// The PATH the tests see: [prepend] before it, and the executables whose
/// names match one of [exclude] (globs: `git*`) unreachable — the tests get
/// a PATH of one folder holding a link to every other executable of it.
class PathSetting {
  const PathSetting({this.prepend = const [], this.exclude = const []});

  /// Folders put before the PATH, relative to the project or absolute.
  final List<String> prepend;

  /// Executable names (globs) taken off the PATH.
  final List<String> exclude;

  bool get isEmpty => prepend.isEmpty && exclude.isEmpty;
}

/// One profile of `test-profiles:`.
class TestProfile {
  const TestProfile({
    required this.name,
    this.description = '',
    this.services = const [],
    this.env = const {},
    this.tags = const [],
    this.excludeTags = const [],
    this.files = const [],
    this.concurrency,
    this.zones = const [],
    this.path = const PathSetting(),
    this.needsToken = const [],
    this.allSkippedFails = false,
    this.when,
    this.memcheck = const {},
    this.companionApp,
    this.platform,
  });

  final String name;
  final String description;
  final List<TestService> services;

  /// The tests' environment, added to the process's.
  final Map<String, String> env;

  /// Test tags the run selects (`dart test --tags`).
  final List<String> tags;

  /// Test tags the run leaves out (`dart test --exclude-tags`).
  final List<String> excludeTags;

  /// `files:`: the test files the run is given (globs, relative to the
  /// project), instead of every test of the project.
  final List<String> files;

  /// `concurrency:`: how many test files run at once
  /// (`dart test --concurrency`); null: the runner's default.
  final int? concurrency;

  /// Time zones (IANA names): the suite runs once per zone with `TZ` set,
  /// each test recorded per zone.
  final List<String> zones;
  final PathSetting path;

  /// Environment variables holding tokens the tests need; without one the
  /// profile is skipped, never failed.
  final List<String> needsToken;

  /// `all-skipped: fail`: a run in which every test skipped fails.
  final bool allSkippedFails;

  /// A D4rt eval callback: the profile runs only when it answers true, and
  /// is skipped (with the expression as the reason) otherwise.
  final String? when;

  /// `memcheck:`: native programs checked by their sanitizer build and a
  /// leak checker, by target name; the profile runs them instead of the
  /// project's tests.
  final Map<String, MemcheckTarget> memcheck;

  /// `companion-app:`: an app built and started, test files driving it;
  /// the profile runs them instead of the project's tests.
  final CompanionApp? companionApp;

  /// `platform:`: the tests in a Linux container or on Windows under Wine;
  /// the profile runs it instead of the project's tests.
  final PlatformTarget? platform;

  /// Whether the profile runs a family instead of the project's tests.
  bool get runsFamily =>
      memcheck.isNotEmpty || companionApp != null || platform != null;

  /// Reads [raw] (the section's YAML value) of [file]; what breaks the
  /// section's rules goes to [problems] and is left out.
  static Map<String, TestProfile> read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return const {};
    if (raw is! Map) {
      problems.add(ConfigProblem(file, testProfilesKey, 'not a mapping'));
      return const {};
    }
    final namePattern = RegExp(profileNamePattern);
    final out = <String, TestProfile>{};
    for (final e in raw.entries) {
      final at = '$testProfilesKey.${e.key}';
      final errors = <String>[];
      if (!namePattern.hasMatch('${e.key}')) {
        errors.add('not a profile name (lower case, digits, - and _)');
      }
      final profile = e.value is Map
          ? _profile('${e.key}', e.value as Map, errors)
          : null;
      if (e.value is! Map) errors.add('not a mapping');
      if (errors.isNotEmpty || profile == null) {
        for (final m in errors) {
          problems.add(ConfigProblem(file, at, m));
        }
        continue;
      }
      out['${e.key}'] = profile;
    }
    return out;
  }

  static const _known = {
    'description',
    'services',
    'env',
    'tags',
    'exclude-tags',
    'files',
    'concurrency',
    'zones',
    'path',
    'needs-token',
    'all-skipped',
    'when',
    'memcheck',
    'companion-app',
    'platform',
  };

  static TestProfile? _profile(
    String name,
    Map<dynamic, dynamic> raw,
    List<String> errors,
  ) {
    for (final k in raw.keys) {
      if (!_known.contains(k)) errors.add('unknown key `$k`');
    }
    final services = <TestService>[];
    final rawServices = raw['services'];
    if (rawServices != null && rawServices is! List) {
      errors.add('`services` is no list');
    }
    for (final (i, s) in ((rawServices as List?) ?? const []).indexed) {
      final service = _service(s, 'services[$i]', errors);
      if (service != null) services.add(service);
    }
    final allSkipped = raw['all-skipped'];
    if (allSkipped != null && allSkipped != 'fail' && allSkipped != 'pass') {
      errors.add('`all-skipped` is `fail` or `pass`');
    }
    final when = raw['when'];
    if (when != null && when is! String) errors.add('`when` is no string');
    final families = readProfileFamilies(raw, errors, parseDuration);
    if (families.platform != null && services.isNotEmpty) {
      errors.add('a platform profile starts no services');
    }
    final files = _list(raw['files'], 'files', errors);
    if (files.isNotEmpty &&
        (families.memcheck.isNotEmpty ||
            families.companionApp != null ||
            families.platform != null)) {
      errors.add(
        '`files` selects the project\'s tests; a profile with a family '
        '(memcheck, companion-app, platform) runs that instead',
      );
    }
    final rawConcurrency = raw['concurrency'];
    final concurrency = rawConcurrency == null
        ? null
        : rawConcurrency is int
        ? rawConcurrency
        : int.tryParse('$rawConcurrency');
    if (rawConcurrency != null && (concurrency == null || concurrency < 1)) {
      errors.add('`concurrency` is a whole number from 1');
    }
    final profile = TestProfile(
      name: name,
      description: raw['description']?.toString() ?? '',
      services: services,
      env: _stringMap(raw['env'], 'env', errors),
      tags: _list(raw['tags'], 'tags', errors),
      excludeTags: _list(raw['exclude-tags'], 'exclude-tags', errors),
      files: files,
      concurrency: concurrency,
      zones: _list(raw['zones'], 'zones', errors),
      path: _path(raw['path'], errors),
      needsToken: _list(raw['needs-token'], 'needs-token', errors),
      allSkippedFails: allSkipped == 'fail',
      when: when is String ? when : null,
      memcheck: families.memcheck,
      companionApp: families.companionApp,
      platform: families.platform,
    );
    return errors.isEmpty ? profile : null;
  }

  static TestService? _service(Object? raw, String at, List<String> errors) {
    if (raw is! Map) {
      errors.add('$at is not a mapping');
      return null;
    }
    final image = raw['image'];
    final compose = raw['compose'];
    if ((image == null) == (compose == null)) {
      errors.add('$at names either `image:` or `compose:`');
      return null;
    }
    final known = image != null
        ? const {'image', 'name', 'args', 'ports', 'env', 'ready'}
        : const {'compose', 'services', 'ready'};
    for (final k in raw.keys) {
      if (!known.contains(k)) errors.add('$at: unknown key `$k`');
    }
    final ready = _ready(raw['ready'], '$at.ready', errors);
    if (image != null) {
      final ports = <String, int>{};
      final rawPorts = raw['ports'];
      if (rawPorts != null && rawPorts is! Map) {
        errors.add('$at.ports is not a mapping (container port: host port)');
      }
      for (final p in ((rawPorts as Map?) ?? const {}).entries) {
        final host = p.value is int
            ? p.value as int
            : int.tryParse('${p.value}');
        if (host == null) {
          errors.add('$at.ports.${p.key}: the host port is no number');
        } else {
          ports['${p.key}'] = host;
        }
      }
      return ImageService(
        image: '$image',
        name: raw['name']?.toString(),
        args: _list(raw['args'], '$at.args', errors),
        ports: ports,
        env: _stringMap(raw['env'], '$at.env', errors),
        ready: ready,
      );
    }
    return ComposeService(
      file: '$compose',
      services: _list(raw['services'], '$at.services', errors),
      ready: ready,
    );
  }

  static ServiceReadiness _ready(Object? raw, String at, List<String> errors) {
    if (raw == null) return const ServiceReadiness();
    if (raw is! Map) {
      errors.add('$at is not a mapping');
      return const ServiceReadiness();
    }
    for (final k in raw.keys) {
      if (!const {'http', 'eval', 'timeout'}.contains(k)) {
        errors.add('$at: unknown key `$k`');
      }
    }
    final timeout = raw['timeout'] == null
        ? defaultReadyTimeout
        : parseDuration(raw['timeout']);
    if (timeout == null) {
      errors.add('$at.timeout is no duration (`60s`, `2m`, seconds)');
    }
    return ServiceReadiness(
      http: raw['http']?.toString(),
      eval: raw['eval']?.toString(),
      timeout: timeout ?? defaultReadyTimeout,
    );
  }

  static PathSetting _path(Object? raw, List<String> errors) {
    if (raw == null) return const PathSetting();
    if (raw is! Map) {
      errors.add('`path` is not a mapping (prepend:, exclude:)');
      return const PathSetting();
    }
    for (final k in raw.keys) {
      if (k != 'prepend' && k != 'exclude') {
        errors.add('path: unknown key `$k`');
      }
    }
    return PathSetting(
      prepend: _list(raw['prepend'], 'path.prepend', errors),
      exclude: _list(raw['exclude'], 'path.exclude', errors),
    );
  }

  static List<String> _list(Object? raw, String at, List<String> errors) {
    if (raw == null) return const [];
    if (raw is String) return [raw];
    if (raw is! List) {
      errors.add('`$at` is no list');
      return const [];
    }
    return [for (final x in raw) '$x'];
  }

  static Map<String, String> _stringMap(
    Object? raw,
    String at,
    List<String> errors,
  ) {
    if (raw == null) return const {};
    if (raw is! Map) {
      errors.add('`$at` is not a mapping');
      return const {};
    }
    return {for (final e in raw.entries) '${e.key}': '${e.value}'};
  }
}

/// A duration as a build file writes it: `500ms`, `60s`, `2m`, `1h`, or a
/// number of seconds; null when [raw] is none of these.
Duration? parseDuration(Object? raw) {
  if (raw is int) return Duration(seconds: raw);
  final m = RegExp(r'^\s*(\d+)\s*(ms|s|m|h)?\s*$').firstMatch('$raw');
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return switch (m.group(2)) {
    'ms' => Duration(milliseconds: n),
    'm' => Duration(minutes: n),
    'h' => Duration(hours: n),
    _ => Duration(seconds: n),
  };
}
