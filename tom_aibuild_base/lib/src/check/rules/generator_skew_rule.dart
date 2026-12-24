/// `code.generator-skew` (workspace, warning): every package holding
/// generated D4rt bridges (`*.b.dart`) resolves the newest bridge generator
/// any of them resolves, and its committed bridges were written by one
/// generator. A regeneration sweep is a baseline only when one generator
/// produced it: once three consumers resolved three generators and the
/// sweep looked like a success. Ported from the agent container's
/// `_bin/check_generator_skew.py`, whose table becomes findings.
///
/// Per package: the generator its `.dart_tool/package_config.json` resolves
/// (what a regeneration would use today), and the versions on the bridges'
/// `// Generated: ... by tom_d4rt_generator X` lines (what is committed;
/// a file without one is unstamped). `.behind`: it resolves an older
/// generator than the newest resolved one; `.mixed-writers` (with
/// `mixedWriters: true`): its files were written by more than one. The
/// generator leaves unchanged output untouched, so a file keeps the stamp
/// of the run that last changed it: mixed writers are the normal state of a
/// package regenerated with a newer generator, and are reported only when
/// asked for (before a sweep meant to restamp everything). A package that does not depend on the
/// generator is no finding: some keep bridges their owning package
/// regenerates, or no longer regenerate them at all. Skew is legitimate
/// while a migration is in flight, hence a warning.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../config/checks_config.dart' show CheckSeverity;
import '../../config/typed_config.dart' show ConfigOrigin;
import '../rule.dart';

const _generator = 'tom_d4rt_generator';
const _skipped = {'.git', 'node_modules', 'build', '.dart_tool', 'ztmp', '_ai'};
final _stamp = RegExp(
  r'^// Generated:\s*\S+(?:\s+by tom_d4rt_generator\s+(\S+))?\s*$',
  multiLine: true,
);
final _pubspecVersion = RegExp(r'^version:\s*(\S+)', multiLine: true);

/// The packages under [root] holding `*.b.dart` files: package folder
/// (absolute) to its bridges. The owner is the nearest folder at or above a
/// bridge holding a `pubspec.yaml`.
Map<String, List<String>> bridgeConsumers(String root) {
  final out = <String, List<String>>{};
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (!_skipped.contains(name)) walk(e);
      } else if (e is File && name.endsWith('.b.dart')) {
        var owner = p.dirname(e.path);
        while (!File(p.join(owner, 'pubspec.yaml')).existsSync()) {
          if (p.equals(owner, root) || p.dirname(owner) == owner) {
            owner = '';
            break;
          }
          owner = p.dirname(owner);
        }
        if (owner.isNotEmpty) (out[owner] ??= []).add(e.path);
      }
    }
  }

  walk(Directory(root));
  return out;
}

/// The generator version on each of [files]' stamp lines (null: unstamped).
Map<String?, int> bridgeWriters(List<String> files) {
  final out = <String?, int>{};
  for (final f in files) {
    String head;
    try {
      head = File(f).readAsLinesSync().take(20).join('\n');
    } on FileSystemException {
      continue;
    } on FormatException {
      continue;
    }
    final v = _stamp.firstMatch(head)?.group(1);
    out[v] = (out[v] ?? 0) + 1;
  }
  return out;
}

/// The generator version [package] resolves, or null when it does not
/// depend on it (or has not resolved).
String? resolvedGenerator(String package) {
  final config = File(p.join(package, '.dart_tool', 'package_config.json'));
  if (!config.existsSync()) return null;
  Object? json;
  try {
    json = jsonDecode(config.readAsStringSync());
  } on FormatException {
    return null;
  }
  final packages = json is Map ? json['packages'] : null;
  if (packages is! List) return null;
  final entry = packages.whereType<Map<String, Object?>>().where(
    (e) => e['name'] == _generator,
  );
  if (entry.isEmpty) return null;
  final uri = '${entry.first['rootUri'] ?? ''}';
  final location = uri.startsWith('file:')
      ? Uri.parse(uri).toFilePath()
      : p.normalize(p.join(p.dirname(config.path), Uri.decodeComponent(uri)));
  final pubspec = File(p.join(location, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return null;
  return _pubspecVersion.firstMatch(pubspec.readAsStringSync())?.group(1);
}

/// Orders versions: numeric release, a pre-release below its release.
int compareGeneratorVersions(String a, String b) {
  (List<int>, int, String) key(String v) {
    final core = v.split('+').first;
    final dash = core.indexOf('-');
    final release = dash < 0 ? core : core.substring(0, dash);
    final pre = dash < 0 ? '' : core.substring(dash + 1);
    return (
      [for (final n in release.split('.')) int.tryParse(n) ?? 0],
      pre.isEmpty ? 1 : 0,
      pre,
    );
  }

  final (ra, fa, pa) = key(a);
  final (rb, fb, pb) = key(b);
  for (var i = 0; i < ra.length || i < rb.length; i++) {
    final x = i < ra.length ? ra[i] : 0;
    final y = i < rb.length ? rb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  if (fa != fb) return fa.compareTo(fb);
  return pa.compareTo(pb);
}

/// The findings over the consumers: `(code, package, message, evidence)`.
/// [resolved] maps each package to the generator it resolves (null: none),
/// [writers] to its bridges' writers.
List<(String, String, String, String)> generatorSkew(
  Map<String, String?> resolved,
  Map<String, Map<String?, int>> writers, {
  bool mixedWriters = true,
}) {
  final versions = [...resolved.values.whereType<String>()]
    ..sort(compareGeneratorVersions);
  final newest = versions.isEmpty ? null : versions.last;
  final out = <(String, String, String, String)>[];
  for (final package in resolved.keys.toList()..sort()) {
    final v = resolved[package];
    if (newest != null && v != null && v != newest) {
      out.add((
        'behind',
        package,
        'resolves $_generator $v, behind the newest a bridge consumer '
            'resolves ($newest): raise its constraint and `dart pub upgrade '
            '$_generator` before a sweep, or hold it back on purpose',
        v,
      ));
    }
    final w = writers[package] ?? const {};
    final stamped = [...w.keys.whereType<String>()]
      ..sort(compareGeneratorVersions);
    if (mixedWriters && stamped.length > 1) {
      out.add((
        'mixed-writers',
        package,
        'its bridges were written by ${stamped.length} generators '
            '(${[for (final s in stamped) '$s x${w[s]}'].join(', ')}): '
            'regenerate them with one',
        stamped.join(', '),
      ));
    }
  }
  return out;
}

/// `code.generator-skew`.
class GeneratorSkewRule extends CheckRule {
  const GeneratorSkewRule();

  @override
  String get id => 'code.generator-skew';

  @override
  int get version => 1;

  @override
  String get title =>
      'The bridge consumers resolve one generator, and each '
      'package\'s bridges come from one';

  @override
  String get rationale =>
      'a regeneration sweep is a baseline only when one generator produced '
      'it (_bin/check_generator_skew.py)';

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  /// It reads resolved package configs and walks the tree: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'mixedWriters',
      defaultValue: false,
      description:
          'Also report a package whose bridges carry more than one '
          'generator\'s stamp (unchanged files keep the stamp of the run '
          'that last changed them).',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final root = s.absolute(context.scope.path);
    final consumers = bridgeConsumers(root);
    final resolved = {
      for (final pkg in consumers.keys) pkg: resolvedGenerator(pkg),
    };
    final writers = {
      for (final e in consumers.entries) e.key: bridgeWriters(e.value),
    };
    return [
      for (final (code, pkg, message, evidence) in generatorSkew(
        resolved,
        writers,
        mixedWriters: context.parameters['mixedWriters'] == true,
      ))
        RuleFinding(
          'code.generator-skew.$code',
          message,
          file: p
              .split(p.relative(p.join(pkg, 'pubspec.yaml'), from: s.tomRoot))
              .join('/'),
          evidence: evidence,
        ),
    ];
  }
}
