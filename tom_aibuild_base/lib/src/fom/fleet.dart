/// The fleet setup of a Tom root: `.tom/fleet.yaml` (schema
/// `.tom/json-schema/fleet/fleet.schema.json`), read into the generated FOM
/// class `FleetFile` of `tom_aiom_dart`.
library;

import 'package:tom_aiom_dart/tom_aiom_dart.dart' as aiom;
import 'package:yaml/yaml.dart';

import 'fom_yaml.dart';

/// One machine the root is cloned on: a host of the generated
/// `aiom.FleetHost` record, its optional fields with their defaults.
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

  /// The host of the generated record [host].
  factory FleetHost.of(aiom.FleetHost host) => FleetHost(
    id: host.id,
    hostnames: host.hostnames,
    ssh: host.ssh,
    root: host.root,
    shell: host.shell?.name,
    ai: host.ai ?? false,
    build: host.build ?? false,
    platform: host.platform,
  );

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
    this.record,
  });

  /// The setup of the generated record [file].
  factory FleetSetup.of(aiom.FleetFile file) => FleetSetup(
    version: file.version,
    driver: file.driver,
    privateNames: file.privateNames ?? const [],
    hosts: [for (final h in file.hosts) FleetHost.of(h)],
    record: file,
  );

  final int version;
  final String? driver;
  final List<String> privateNames;
  final List<FleetHost> hosts;

  /// The generated record the setup was read into; null for a setup built
  /// by hand.
  final aiom.FleetFile? record;

  /// The host with fleet id [id], or null.
  FleetHost? host(String id) {
    for (final h in hosts) {
      if (h.id == id) return h;
    }
    return null;
  }

  /// Reads the setup from the text of `fleet.yaml` through the generated
  /// `FleetFile`: its reader's refusal (a missing `driver`, `hosts` or a
  /// host's `id` or `root`, a value of the wrong type) and the rules its
  /// definition states (the driver one of the hosts, ...) throw a
  /// [FormatException] naming the field.
  factory FleetSetup.parse(String text) {
    final Object? doc;
    doc = loadYaml(text);
    if (doc is! YamlMap) {
      throw const FormatException('fleet.yaml: not a mapping');
    }
    final file = readFomRecord(
      fomPlain(doc) as Map<String, Object?>,
      aiom.FleetFile.fromJson,
      (r) => r.validate(),
      'fleet.yaml',
    );
    return FleetSetup.of(file);
  }
}
