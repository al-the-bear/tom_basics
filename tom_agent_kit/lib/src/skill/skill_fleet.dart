/// The fleet setup of a Tom root, `<root>/.tom/fleet.yaml` (schema
/// `.tom/json-schema/fleet/fleet.schema.json`), as the fleet skills read it:
/// the port of `.claude/skills/_lib/fleet_setup.py` behind
/// `buildkit :skill-setup-workspace` (build_tom 04_wst1).
///
/// Every skill reads the machines from it: the host it runs on (by the
/// hostname patterns, or `.tom/machine_id`), how the driver reaches each
/// host, the driver, the builders. A root without it stops a skill with
/// [fleetSetupHint].
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/commands.dart';

// The setup's reading and its private-name pattern live in
// tom_build_kit_base (buildkit's :package and :release need them too).
export 'package:tom_build_kit_base/commands.dart'
    show
        FleetSetupMissing,
        fleetGlobMatches,
        fleetHostEntries,
        fleetLoad,
        fleetMachineIdFile,
        fleetPlain,
        fleetPrivateRe,
        fleetSetupFile,
        fleetSetupHint,
        fleetSetupPath;

/// This machine's short host name, lower case.
String fleetHostname() => Platform.localHostname.split('.').first.toLowerCase();

/// This host's id: `.tom/machine_id` when present, else the first host whose
/// `hostnames` match [hostname] (default this machine's).
String fleetMachine(
  String root, {
  Map<String, Object?>? data,
  String? hostname,
}) {
  final override = File(p.join(root, p.joinAll(fleetMachineIdFile.split('/'))));
  if (override.existsSync()) return override.readAsStringSync().trim();
  final setup = data ?? fleetLoad(root);
  final name = (hostname ?? fleetHostname()).toLowerCase();
  for (final h in fleetHostEntries(setup)) {
    final patterns = (h['hostnames'] as List?) ?? const [];
    if (patterns.any((pt) => fleetGlobMatches(name, '$pt'.toLowerCase()))) {
      return '${h['id']}';
    }
  }
  throw FleetSetupMissing(
    'this host (hostname `$name`) matches no `hostnames` of '
    '${fleetSetupPath(root)} - $fleetSetupHint (or write its id into '
    '${p.join(root, p.joinAll(fleetMachineIdFile.split('/')))})',
  );
}

/// The host ids of the setup, in file order.
List<String> fleetIds(Map<String, Object?> data) => [
  for (final h in fleetHostEntries(data))
    if (h.containsKey('id')) '${h['id']}',
];

String _flag(Object? v) => v == true ? 'true' : 'false';

/// One row per host: id, ssh, root, shell, ai, build, platform (the
/// `hosts` query; TBD for a destination or root not set yet).
List<List<String>> fleetRows(Map<String, Object?> data) => [
  for (final h in (data['hosts'] as List))
    if (h is Map<String, Object?>)
      [
        '${h['id'] ?? '?'}',
        _orElse(h['ssh'], 'TBD'),
        _orElse(h['root'], 'TBD'),
        _orElse(h['shell'], 'bash'),
        _flag(h['ai']),
        _flag(h['build']),
        _orElse(h['platform'], ''),
      ],
];

String _orElse(Object? v, String fallback) =>
    v == null || v == '' || v == false ? fallback : '$v';

/// Every problem of a parsed setup, one line each; empty when it is usable
/// on this host ([hostname], default this machine's).
List<String> fleetFindings(
  String root,
  Map<String, Object?> data, {
  String? hostname,
}) {
  final found = <String>[];
  found.addAll(_shape(data));
  final hosts = fleetHostEntries(data);
  final ids = [for (final h in hosts) h['id']];
  final twice = <String>{
    for (final i in ids)
      if (ids.where((x) => x == i).length > 1) '$i',
  }.toList()..sort();
  for (final i in twice) {
    found.add('host id `$i` is listed more than once');
  }
  if (!ids.contains(data['driver'])) {
    found.add(
      'driver `${_py(data['driver'])}` is none of the hosts '
      '(${ids.map(_py).join(', ')})',
    );
  }
  for (final h in hosts) {
    if (hosts.length > 1 && (h['ssh'] == null || h['ssh'] == '')) {
      found.add(
        'host `${_py(h['id'])}` has no `ssh` destination; with more than one '
        'host the driver needs it',
      );
    }
  }
  try {
    fleetMachine(root, data: data, hostname: hostname);
  } on FleetSetupMissing catch (e) {
    found.add(e.message);
  }
  return found;
}

/// A value as Python's `str` writes it (`None` for a missing one).
String _py(Object? v) => v == null ? 'None' : '$v';

/// The rules of `fleet.schema.json` as plain checks: `version` (an integer
/// from 1), `driver` and `hosts`; each host's `id` (lower case letters,
/// digits, `-`, `_`), `hostnames` (a non-empty list of patterns), `root`,
/// an `ssh` destination `user@address`, `shell`, `ai`, `build`, `platform`.
List<String> _shape(Map<String, Object?> data) {
  final out = <String>[];
  final id = RegExp(r'^[a-z0-9][a-z0-9_-]*$');
  for (final k in const ['version', 'driver', 'hosts']) {
    if (!data.containsKey(k)) {
      out.add("schema: (top): '$k' is a required property");
    }
  }
  final version = data['version'];
  if (data.containsKey('version') && (version is! int || version < 1)) {
    out.add('schema: version: $version is not an integer from 1');
  }
  final driver = data['driver'];
  if (data.containsKey('driver') &&
      (driver is! String || !id.hasMatch(driver))) {
    out.add("schema: driver: '$driver' does not match '${id.pattern}'");
  }
  final hosts = data['hosts'];
  if (hosts is! List) return out;
  for (var i = 0; i < hosts.length; i++) {
    final h = hosts[i];
    if (h is! Map<String, Object?>) {
      out.add('schema: hosts/$i: not an object');
      continue;
    }
    for (final k in const ['id', 'hostnames', 'root']) {
      if (!h.containsKey(k)) {
        out.add("schema: hosts/$i: '$k' is a required property");
      }
    }
    final hid = h['id'];
    if (h.containsKey('id') && (hid is! String || !id.hasMatch(hid))) {
      out.add("schema: hosts/$i/id: '$hid' does not match '${id.pattern}'");
    }
    final names = h['hostnames'];
    if (h.containsKey('hostnames') &&
        (names is! List ||
            names.isEmpty ||
            names.any((n) => n is! String || n.isEmpty))) {
      out.add('schema: hosts/$i/hostnames: not a non-empty list of patterns');
    }
    final root = h['root'];
    if (h.containsKey('root') && (root is! String || root.isEmpty)) {
      out.add('schema: hosts/$i/root: not a non-empty string');
    }
    final ssh = h['ssh'];
    if (ssh != null &&
        (ssh is! String || !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(ssh))) {
      out.add("schema: hosts/$i/ssh: '$ssh' is no user@address destination");
    }
    final shell = h['shell'];
    if (shell != null && shell != 'bash' && shell != 'gitbash') {
      out.add(
        "schema: hosts/$i/shell: '$shell' is not one of ['bash', 'gitbash']",
      );
    }
    for (final k in const ['ai', 'build']) {
      if (h.containsKey(k) && h[k] is! bool) {
        out.add('schema: hosts/$i/$k: ${h[k]} is not of type \'boolean\'');
      }
    }
    const platforms = [
      'darwin-arm64',
      'darwin-x64',
      'linux-x64',
      'linux-arm64',
      'win32-x64',
    ];
    final platform = h['platform'];
    if (platform != null && !platforms.contains(platform)) {
      out.add(
        "schema: hosts/$i/platform: '$platform' is not one of $platforms",
      );
    }
  }
  return out;
}

/// The header [fleetWrite] puts above the setup.
const fleetWriteHeader =
    '# yaml-language-server: \$schema=json-schema/fleet/fleet.schema.json\n'
    '#\n'
    "# fleet.yaml - this root's machines: how the driver reaches each, which one drives the fleet\n"
    '# runs, which build the binaries. Every tom_* skill reads it; /tom_setup_workspace writes and\n'
    '# checks it. Not part of the workspace template.\n';

/// Writes the setup [data] to `<root>/.tom/fleet.yaml` (version, driver,
/// hosts; each host's keys in the schema's order) and answers the file.
String fleetWrite(String root, Map<String, Object?> data) {
  final f = fleetSetupPath(root);
  Directory(p.dirname(f)).createSync(recursive: true);
  const order = [
    'id',
    'hostnames',
    'ssh',
    'root',
    'shell',
    'ai',
    'build',
    'platform',
  ];
  final out = StringBuffer(fleetWriteHeader)
    ..writeln('version: ${_scalar(data['version'] ?? 1)}')
    ..writeln('driver: ${_scalar(data['driver'])}')
    ..writeln('hosts:');
  for (final h in fleetHostEntries(data)) {
    final keys = [
      for (final k in order)
        if (h.containsKey(k)) k,
      for (final k in h.keys)
        if (!order.contains(k)) k,
    ];
    var first = true;
    for (final k in keys) {
      out.writeln('${first ? '- ' : '  '}$k: ${_scalar(h[k])}');
      first = false;
    }
  }
  File(f).writeAsStringSync(out.toString());
  return f;
}

final _plain = RegExp(r'^[A-Za-z0-9_./@:+-][A-Za-z0-9_./@:+ -]*$');
final _special = RegExp(
  r'^(true|false|yes|no|on|off|null|~|[-+]?[0-9][0-9_.eE+-]*)$',
  caseSensitive: false,
);

/// A YAML scalar or flow list, quoted where a plain one would read back as
/// something else.
String _scalar(Object? v) {
  if (v == null) return 'null';
  if (v is bool || v is num) return '$v';
  if (v is List) return '[${v.map(_scalar).join(', ')}]';
  if (v is Map) {
    return '{${v.entries.map((e) => '${e.key}: ${_scalar(e.value)}').join(', ')}}';
  }
  final s = '$v';
  if (s.isNotEmpty &&
      _plain.hasMatch(s) &&
      !_special.hasMatch(s) &&
      !s.contains(': ') &&
      !s.endsWith(':') &&
      !s.endsWith(' ')) {
    return s;
  }
  return "'${s.replaceAll("'", "''")}'";
}

/// The setup [json] (a JSON document of the setup's shape) as data; throws
/// [FormatException].
Map<String, Object?> fleetFromJson(String json) {
  final data = jsonDecode(json);
  if (data is! Map<String, Object?>) {
    throw const FormatException('not a JSON object');
  }
  return data;
}
