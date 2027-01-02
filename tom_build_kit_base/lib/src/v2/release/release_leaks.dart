/// What a release snapshot must not publish: the gitleaks findings it
/// refuses (`:package`, `:release`, the workspace release skill).
library;

import 'dart:convert';

import '../buildkit_hooks.dart' show BuildKitHooks;
import '../executors/package_release_executors.dart' show defaultPrivatePattern;
import '../fleet/fleet_setup.dart';

/// Whether [path] matches [pattern]: literally, as a folder (a pattern
/// ending in `/`), or as an `fnmatchcase` glob.
bool skillReleaseMatches(String path, String pattern) =>
    path == pattern ||
    (pattern.endsWith('/') && '$path/'.startsWith(pattern)) ||
    fleetGlobMatches(path, pattern);

/// The gitleaks findings the release refuses: `<rule> <file>:<line>` each,
/// or `gitleaks wrote no readable report`.
List<String> skillReleaseLeaks(
  String? reportText,
  String treeSlash,
  String allow,
  List<String> allowGitleaks,
) {
  final rules = [
    for (final l in allowGitleaks)
      if (l.split('\t').first.isNotEmpty)
        (
          pat: l.split('\t').first,
          rule: l.contains('\t') ? l.substring(l.indexOf('\t') + 1) : '',
        ),
  ];
  bool allowed(String rel, String ruleId) => rules.any(
    (r) =>
        skillReleaseMatches(rel, r.pat) && (r.rule.isEmpty || r.rule == ruleId),
  );
  Object? found;
  try {
    found = reportText == null
        ? throw const FormatException()
        : jsonDecode(reportText);
  } on FormatException {
    return const ['gitleaks wrote no readable report'];
  }
  final allowRe = allow.isEmpty ? null : RegExp(allow);
  return [
    for (final f in found is List ? found : const [])
      if (f is Map)
        if (!'${f['File'] ?? ''}'.contains('/.git/') &&
            !(allowRe != null && allowRe.hasMatch('${f['Match'] ?? ''}')) &&
            !allowed(
              '${f['File']}'.replaceAll(treeSlash, ''),
              '${f['RuleID'] ?? ''}',
            ))
          '${f['RuleID']} ${'${f['File']}'.replaceAll(treeSlash, '')}:${f['StartLine']}',
  ];
}

/// The private-name pattern of the tree at [root] (the
/// [BuildKitHooks.privatePattern] of buildkit and agentkit): the fleet's
/// names ([fleetPrivateRe]), or [defaultPrivatePattern] for a root without
/// a fleet setup.
String releasePrivatePattern(String root) {
  try {
    return fleetPrivateRe(fleetLoad(root));
  } on FleetSetupMissing {
    return defaultPrivatePattern;
  }
}
