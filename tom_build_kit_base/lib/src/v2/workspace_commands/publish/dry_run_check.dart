/// Whether a package's `pub publish --dry-run` is clean enough to publish:
/// no error, and every warning one the package accepts on purpose (its
/// `buildkit.yaml` `publish: accepted-warnings:`). Hints never stop a
/// publish.
///
/// A list rather than "0 warnings": a package may carry a warning on
/// purpose (`tom_specs_clitool` pins `dart_style` exactly, so its generated
/// Dart matches `dart format` byte for byte, and pub warns about every exact
/// pin). An accepted entry matches by text (`contains`, a substring of the
/// warning as pub prints it); an entry matching nothing is reported as
/// stale and does not stop a publish.
///
/// The warnings are counted twice — from pub's summary line ("Package has
/// N warnings") and by reading the items under its heading — and a
/// disagreement is not clean: a change in pub's output format must not read
/// as a clean dry run.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// One accepted warning.
class AcceptedWarning {
  const AcceptedWarning(this.contains, this.reason);
  final String contains;
  final String reason;
}

/// A malformed `publish: accepted-warnings:` list.
class AcceptedWarningsException implements Exception {
  AcceptedWarningsException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The accepted warnings of the package in [packageDir] (its
/// `buildkit.yaml`); empty without one. Throws [AcceptedWarningsException]
/// for an entry without `contains` or `reason`: an acceptance without its
/// reason is a warning silenced for nobody knows what.
List<AcceptedWarning> acceptedWarningsOf(String packageDir) {
  final file = File(p.join(packageDir, 'buildkit.yaml'));
  if (!file.existsSync()) return const [];
  final doc = loadYaml(file.readAsStringSync());
  final section = doc is YamlMap ? doc['publish'] : null;
  final list = section is YamlMap ? section['accepted-warnings'] : null;
  if (list == null) return const [];
  if (list is! YamlList) {
    throw AcceptedWarningsException(
      '${file.path}: `publish: accepted-warnings:` is no list',
    );
  }
  return [
    for (final e in list)
      if (e is YamlMap &&
          e['contains'] is String &&
          '${e['contains']}'.isNotEmpty &&
          e['reason'] is String &&
          '${e['reason']}'.isNotEmpty)
        AcceptedWarning('${e['contains']}', '${e['reason']}')
      else
        throw AcceptedWarningsException(
          '${file.path}: an entry of `publish: accepted-warnings:` needs '
          '`contains` and `reason`: $e',
        ),
  ];
}

/// The dry run read: the items under each heading and the summary counts
/// (null when the summary line is missing).
class DryRunParse {
  const DryRunParse(this.warnings, this.errors, this.hints, this.summary);
  final List<String> warnings;
  final List<String> errors;
  final List<String> hints;

  /// `warning`, `error`, `hint` to their count.
  final Map<String, int>? summary;
}

final _heading = RegExp(
  r'^Package validation found the following (?:(\d+) )?'
  r'(potential issues?|warnings?|errors?|hints?):\s*$',
);
final _summaryLine = RegExp(r'^Package has (.*)\.\s*$');

int _count(String summary, String word) {
  final m = RegExp('(\\d+) $word').firstMatch(summary);
  return m == null ? 0 : int.parse(m.group(1)!);
}

/// Reads `pub publish --dry-run` output: each item is one `* ` bullet with
/// its continuation lines joined.
DryRunParse parseDryRun(String output) {
  final sections = <String, List<List<String>>>{
    'warning': [],
    'error': [],
    'hint': [],
  };
  String? current;
  List<String>? item;
  Map<String, int>? summary;
  for (final line in output.split('\n')) {
    final heading = _heading.firstMatch(line);
    if (heading != null) {
      final kind = heading.group(2)!;
      current = kind.startsWith('potential') || kind.startsWith('warning')
          ? 'warning'
          : kind.startsWith('error')
          ? 'error'
          : 'hint';
      item = null;
      continue;
    }
    final m = _summaryLine.firstMatch(line);
    if (m != null) {
      final text = m.group(1)!;
      summary = {
        'warning': _count(text, 'warning'),
        'error': _count(text, 'error'),
        'hint': _count(text, 'hint'),
      };
      current = null;
      continue;
    }
    if (current == null) continue;
    if (line.startsWith('* ')) {
      item = [line.substring(2).trim()];
      sections[current]!.add(item);
    } else if (item != null && (line.startsWith('  ') || line.trim().isEmpty)) {
      item.add(line.trim());
    } else {
      current = null;
      item = null;
    }
  }
  List<String> joined(String k) => [
    for (final i in sections[k]!) i.where((x) => x.isNotEmpty).join(' '),
  ];
  return DryRunParse(
    joined('warning'),
    joined('error'),
    joined('hint'),
    summary,
  );
}

/// The verdict on a dry run: whether it is clean, and what to print.
(bool, List<String>) checkDryRun(
  String output,
  List<AcceptedWarning> accepted,
) {
  final parse = parseDryRun(output);
  final summary = parse.summary;
  if (summary == null) {
    return (false, ['no summary line ("Package has ...") in the dry run']);
  }
  if (summary['error']! > 0 || parse.errors.isNotEmpty) {
    return (
      false,
      parse.errors.isEmpty
          ? ['${summary['error']} error(s)']
          : [for (final e in parse.errors) 'error: $e'],
    );
  }
  if (parse.warnings.length != summary['warning']) {
    return (
      false,
      [
        'pub reports ${summary['warning']} warning(s), '
            '${parse.warnings.length} read under its heading',
      ],
    );
  }
  final lines = <String>[];
  final used = <int>{};
  var clean = true;
  for (final w in parse.warnings) {
    final hit = accepted.indexWhere((a) => w.contains(a.contains));
    if (hit < 0) {
      clean = false;
      lines.add('warning: $w');
    } else {
      used.add(hit);
      lines.add(
        'accepted: ${accepted[hit].contains} (${accepted[hit].reason})',
      );
    }
  }
  for (var i = 0; i < accepted.length; i++) {
    if (!used.contains(i)) {
      lines.add(
        'stale acceptance (matches no warning): ${accepted[i].contains}',
      );
    }
  }
  return (clean, lines);
}
