/// The fleet setup of a Tom root, `<root>/.tom/fleet.yaml` (schema
/// `.tom/json-schema/fleet/fleet.schema.json`): where it is, how it reads,
/// and the pattern of the names it holds that a release must not publish.
/// The fleet skills (agentkit) build on it; `:package` and `:release` read
/// the private-name pattern through it.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Where the setup is, relative to the root.
const fleetSetupFile = '.tom/fleet.yaml';

/// The file that names this host's id, overriding the hostname patterns.
const fleetMachineIdFile = '.tom/machine_id';

/// What every refusal for a missing or broken setup ends with.
const fleetSetupHint =
    "run /tom_setup_workspace to set up this workspace's machines";

/// The setup a skill needs is not there; the message names what and ends
/// with [fleetSetupHint].
class FleetSetupMissing implements Exception {
  const FleetSetupMissing(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The setup file of [root].
String fleetSetupPath(String root) =>
    p.join(root, p.joinAll(fleetSetupFile.split('/')));

/// [node] as plain Dart values (maps keep their order).
Object? fleetPlain(Object? node) => switch (node) {
  final YamlMap m => {
    for (final e in m.entries) '${e.key}': fleetPlain(e.value),
  },
  final YamlList l => [for (final v in l) fleetPlain(v)],
  final Map<Object?, Object?> m => {
    for (final e in m.entries) '${e.key}': fleetPlain(e.value),
  },
  final List<Object?> l => [for (final v in l) fleetPlain(v)],
  _ => node,
};

/// The parsed setup of [root]; [FleetSetupMissing] when it is absent, does
/// not read, or names no hosts.
Map<String, Object?> fleetLoad(String root) {
  final f = fleetSetupPath(root);
  final file = File(f);
  if (!file.existsSync()) {
    throw FleetSetupMissing('$f is missing - $fleetSetupHint');
  }
  Object? data;
  try {
    data = fleetPlain(loadYaml(file.readAsStringSync()));
  } on YamlException catch (e) {
    throw FleetSetupMissing(
      '$f does not read as YAML (${e.message}) - $fleetSetupHint',
    );
  }
  if (data is! Map<String, Object?> ||
      data['hosts'] is! List ||
      (data['hosts'] as List).isEmpty) {
    throw FleetSetupMissing('$f names no hosts - $fleetSetupHint');
  }
  return data;
}

/// Whether [name] matches the shell glob [pattern] (`*`, `?`, `[...]`), as
/// Python's `fnmatchcase`.
bool fleetGlobMatches(String name, String pattern) {
  final re = StringBuffer('^');
  for (var i = 0; i < pattern.length; i++) {
    final c = pattern[i];
    if (c == '*') {
      re.write('.*');
    } else if (c == '?') {
      re.write('.');
    } else if (c == '[') {
      final end = pattern.indexOf(']', i + 1);
      if (end < 0) {
        re.write(r'\[');
      } else {
        var set = pattern.substring(i + 1, end);
        if (set.startsWith('!')) set = '^${set.substring(1)}';
        re.write('[${set.replaceAll(r'\', r'\\')}]');
        i = end;
      }
    } else {
      re.write(RegExp.escape(c));
    }
  }
  re.write(r'$');
  return RegExp(re.toString()).hasMatch(name);
}

/// The host entries of [data], in file order.
List<Map<String, Object?>> fleetHostEntries(Map<String, Object?> data) => [
  for (final h in (data['hosts'] as List?) ?? const [])
    if (h is Map<String, Object?>) h,
];

String _ere(String text) =>
    text.replaceAllMapped(RegExp(r'[.^$|()\[\]{}+?\\]'), (m) => '\\${m[0]}');

/// An extended regular expression matching what names this fleet: the host
/// ids, the SSH users (`user@` and their home folders) and the networks of
/// their addresses, the roots, any macOS home folder path, and the file's
/// own `private_names` (`tom_release` refuses a published file matching it).
String fleetPrivateRe(Map<String, Object?> data) {
  final alts = <String>[r'/Users/[a-z]+/'];
  for (final h in fleetHostEntries(data)) {
    alts.add('\\b${_ere('${h['id']}')}\\b');
    final dest = '${h['ssh'] ?? ''}';
    if (dest.contains('@')) {
      final at = dest.indexOf('@');
      final user = dest.substring(0, at);
      final addr = dest.substring(at + 1);
      alts
        ..add('\\b${_ere(user)}@')
        ..add('/home/${_ere(user)}\\b');
      final m = RegExp(r'^(\d+\.\d+\.\d+)\.\d+$').firstMatch(addr);
      alts.add(m != null ? '${_ere(m[1]!)}\\.[0-9]' : '\\b${_ere(addr)}\\b');
    }
    final root = h['root'];
    if (root != null && root != '') alts.add(_ere('$root'));
  }
  for (final n in (data['private_names'] as List?) ?? const []) {
    alts.add('$n');
  }
  final seen = <String>[];
  for (final a in alts) {
    if (!seen.contains(a)) seen.add(a);
  }
  return seen.join('|');
}
