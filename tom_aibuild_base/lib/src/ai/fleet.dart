/// The fleet setup of a Tom root: `.tom/fleet.yaml` (schema
/// `.tom/json-schema/fleet/fleet.schema.json`).
library;

import 'package:yaml/yaml.dart';

/// One machine the root is cloned on.
class FleetHost {
  const FleetHost({
    required this.id,
    this.hostnames = const [],
    this.ssh,
    this.root,
    this.shell,
    this.ai = false,
    this.build = false,
    this.platform,
  });

  /// The fleet id (`mbp`, `bigbeast`, ...): what `hosts:` of a `repos.yaml`
  /// entry names.
  final String id;

  /// Host-name globs that identify the machine.
  final List<String> hostnames;

  /// How the driver reaches it (`user@address`).
  final String? ssh;

  /// Where the root is cloned on it.
  final String? root;

  /// `bash` or `gitbash`.
  final String? shell;

  /// Whether it carries the AI state.
  final bool ai;

  /// Whether it builds the binaries of its platform.
  final bool build;

  /// `darwin-arm64`, `linux-x64`, `win32-x64`.
  final String? platform;
}

/// The fleet setup: the machines, the one that drives the fleet runs, the
/// names never to publish.
class FleetSetup {
  const FleetSetup({
    required this.version,
    required this.hosts,
    this.driver,
    this.privateNames = const [],
  });

  final int version;
  final String? driver;
  final List<String> privateNames;
  final List<FleetHost> hosts;

  /// The host with fleet id [id], or null.
  FleetHost? host(String id) {
    for (final h in hosts) {
      if (h.id == id) return h;
    }
    return null;
  }

  /// Reads the setup from the text of `fleet.yaml`. Throws [FormatException]
  /// when it is not the setup's shape.
  factory FleetSetup.parse(String text) {
    final doc = loadYaml(text);
    if (doc is! YamlMap) {
      throw const FormatException('fleet.yaml: not a mapping');
    }
    final hosts = doc['hosts'];
    if (hosts is! YamlList) {
      throw const FormatException('fleet.yaml: hosts: missing (a list)');
    }
    return FleetSetup(
      version: doc['version'] is int ? doc['version'] as int : 1,
      driver: doc['driver']?.toString(),
      privateNames: _strings(doc['private_names']),
      hosts: [for (final h in hosts) _host(h)],
    );
  }

  static FleetHost _host(Object? h) {
    if (h is! YamlMap || h['id'] == null) {
      throw const FormatException('fleet.yaml: a host without its id');
    }
    return FleetHost(
      id: '${h['id']}',
      hostnames: _strings(h['hostnames']),
      ssh: h['ssh']?.toString(),
      root: h['root']?.toString(),
      shell: h['shell']?.toString(),
      ai: h['ai'] == true,
      build: h['build'] == true,
      platform: h['platform']?.toString(),
    );
  }

  static List<String> _strings(Object? list) =>
      list is YamlList ? [for (final e in list) '$e'] : const [];
}
