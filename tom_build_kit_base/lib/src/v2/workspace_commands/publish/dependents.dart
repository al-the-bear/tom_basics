/// Refuses a release that would break a published package that accepts it.
///
/// Workspace packages take each other with caret ranges, and their version
/// numbers are publishing counters: a minor or patch release may remove or
/// rename API, and pub then resolves combinations of published packages
/// that do not compile. pub.dev retracts a version only within 7 days, so a
/// break found later is repaired only by restoring the old API for good.
/// This check runs before the upload, while the release can still change.
///
/// For a candidate (the staged copy):
///
/// 1. the dependents: every package on pub.dev depending on it, directly or
///    transitively (a re-export breaks the same way);
/// 2. per dependent, the newest version of each minor line, retracted
///    versions and pre-releases left out;
/// 3. per version, a probe project pinning that version with the candidate
///    put in through `dependency_overrides`; every resolved package's own
///    constraint on the candidate is checked against its version: when one
///    refuses it, nobody can resolve the pair (NOT ADMITTED — how a new
///    major passes); a graph that does not use the candidate is NOT USED;
/// 4. the probe compiles every public library of the dependent
///    (`dart compile kernel`, `flutter test` for a Flutter package);
/// 5. a failing probe runs again against the version on pub.dev today: an
///    error both report was there before (BROKEN BEFORE), an error only the
///    candidate brings is a break (BREAKS).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'pub_dev_api.dart';
import 'scratch.dart';

/// Runs [command] in [cwd] (stdout and stderr together); 124 on timeout.
typedef ProbeRunner = Future<(int, String)> Function(
  List<String> command,
  String cwd,
);

/// The default [ProbeRunner]: 15 minutes per command, stdin closed.
Future<(int, String)> runProbeCommand(List<String> command, String cwd) async {
  try {
    final proc = await Process.start(
      command.first,
      command.sublist(1),
      workingDirectory: cwd,
      runInShell: Platform.isWindows,
    );
    // Nothing here answers a prompt: a command waiting for input fails.
    await proc.stdin.close();
    final out = StringBuffer();
    final a = proc.stdout.transform(utf8.decoder).forEach(out.write);
    final b = proc.stderr.transform(utf8.decoder).forEach(out.write);
    final code = await proc.exitCode.timeout(
      const Duration(minutes: 15),
      onTimeout: () {
        proc.kill();
        return 124;
      },
    );
    await Future.wait([a, b]);
    return (code, '$out');
  } on ProcessException catch (e) {
    return (127, e.message);
  }
}

/// The release line of [version]: (major, minor) — for pub's caret, the
/// unit a breaking change may cross (0.x by its minor).
(int, int) releaseLine(String version) {
  final core = version.split('+').first.split('-').first;
  final parts = core.split('.');
  return (int.parse(parts[0]), int.parse(parts.length > 1 ? parts[1] : '0'));
}

/// [versions] (oldest first) reduced to the newest non-retracted,
/// non-prerelease version of each line, newest first.
List<String> newestPerLine(List<PublishedVersion> versions) {
  final best = <(int, int), String>{};
  for (final v in versions) {
    if (v.retracted || v.version.split('+').first.contains('-')) continue;
    best[releaseLine(v.version)] = v.version;
  }
  final keys = best.keys.toList()
    ..sort((a, b) {
      final c = b.$1.compareTo(a.$1);
      return c != 0 ? c : b.$2.compareTo(a.$2);
    });
  return [for (final k in keys) best[k]!];
}

final _errorLine = RegExp(r'^(\S+\.dart):\d+:\d+: Error: (.*)$');

// A path quoted in a message: the staged copy (`publish_stage/<pkg>/lib/...`)
// in the candidate probe, the cached one (`hosted/pub.dev/<pkg>-<ver>/lib/...`)
// in the run against pub.dev; both become `<pkg>/lib/...`.
final _quotedPath = RegExp(
  r"'[^']*/(?:hosted/[^/]+/)?([A-Za-z0-9_]+?)(?:-\d[^/']*)?/(lib/[^']*)'",
);

/// A compiler error line with the pub-cache prefix and the line and column
/// taken off, so the same error in two probes compares equal; null for a
/// line that is no error.
String? normaliseCompileError(String line) {
  final m = _errorLine.firstMatch(line.trim());
  if (m == null) return null;
  final loc = m.group(1)!.replaceFirst(RegExp(r'^.*/hosted/[^/]+/'), '');
  final msg = m
      .group(2)!
      .trim()
      .replaceAllMapped(_quotedPath, (q) => "'${q.group(1)}/${q.group(2)}'");
  return '$loc: $msg';
}

/// The normalised errors of a compile's [output], sorted, once each.
List<String> compileErrors(String output) =>
    ({for (final l in output.split('\n')) ?normaliseCompileError(l)}.toList()
      ..sort());

final _webOnly = RegExp(
  r'''^\s*import\s+['"](dart:(html|js|js_util|js_interop|web_gl|indexed_db|svg|web_audio)|package:web/)''',
  multiLine: true,
);
final _flutterOnly = RegExp(
  r'''^\s*import\s+['"](dart:ui|package:flutter/)''',
  multiLine: true,
);
final _partOf = RegExp(r'^\s*part\s+of\b', multiLine: true);

/// The dependent's top-level libraries: part files and web-only entry
/// points left out, and for a Dart probe ([flutter] false) what imports
/// Flutter.
List<String> publicLibraries(String packageRoot, {required bool flutter}) {
  final lib = Directory(p.join(packageRoot, 'lib'));
  if (!lib.existsSync()) return const [];
  final names =
      lib
          .listSync()
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .where((n) => n.endsWith('.dart'))
          .toList()
        ..sort();
  return [
    for (final n in names)
      if (_keep(File(p.join(lib.path, n)), flutter)) n,
  ];
}

bool _keep(File f, bool flutter) {
  final text = utf8.decode(f.readAsBytesSync(), allowMalformed: true);
  if (_partOf.hasMatch(text)) return false;
  if (_webOnly.hasMatch(text)) return false;
  return flutter || !_flutterOnly.hasMatch(text);
}

(List<int>, String) _parseVersion(String text) {
  final core = text.split('+').first;
  final dash = core.indexOf('-');
  final base = dash < 0 ? core : core.substring(0, dash);
  final pre = dash < 0 ? '' : core.substring(dash + 1);
  final nums = [for (final x in base.split('.').take(3)) int.parse(x)];
  while (nums.length < 3) {
    nums.add(0);
  }
  return (nums, pre);
}

/// Compares two versions as pub does (a pre-release before its release).
int compareVersions(String a, String b) {
  final (an, ap) = _parseVersion(a);
  final (bn, bp) = _parseVersion(b);
  for (var i = 0; i < 3; i++) {
    if (an[i] != bn[i]) return an[i] < bn[i] ? -1 : 1;
  }
  if (ap == bp) return 0;
  if (ap.isEmpty) return 1;
  if (bp.isEmpty) return -1;
  return ap.compareTo(bp) < 0 ? -1 : 1;
}

/// Whether a pub version constraint (`^1.2.3`, `>=1.0.0 <2.0.0`, `1.2.3`,
/// `any`, a `{version: ...}` map, or none) allows [version].
bool constraintAllows(Object? constraint, String version) {
  if (constraint == null || constraint == 'any') return true;
  if (constraint is Map) {
    return constraintAllows(constraint['version'], version);
  }
  final text = '$constraint'.trim();
  if (text.startsWith('^')) {
    final low = text.substring(1);
    final (n, _) = _parseVersion(low);
    final high = n[0] > 0
        ? '${n[0] + 1}.0.0'
        : n[1] > 0
        ? '0.${n[1] + 1}.0'
        : '0.0.${n[2] + 1}';
    final (vn, vp) = _parseVersion(version);
    final (hn, _) = _parseVersion(high);
    final preOfHigh =
        vp.isNotEmpty && vn[0] == hn[0] && vn[1] == hn[1] && vn[2] == hn[2];
    return compareVersions(version, low) >= 0 &&
        compareVersions(version, high) < 0 &&
        !preOfHigh;
  }
  var ok = true;
  for (final m in RegExp(r'(>=|<=|>|<)?\s*([0-9][^\s<>=]*)').allMatches(text)) {
    final c = compareVersions(version, m.group(2)!);
    ok =
        ok &&
        switch (m.group(1)) {
          '>=' => c >= 0,
          '<=' => c <= 0,
          '>' => c > 0,
          '<' => c < 0,
          _ => c == 0,
        };
  }
  return ok;
}

/// One probe's verdict.
class ProbeResult {
  const ProbeResult(this.verdict, [this.detail = const []]);

  /// `OK`, `BREAKS`, `BROKEN BEFORE`, `NOT ADMITTED`, `NOT USED`,
  /// `NO LIBRARY` or `ERROR`.
  final String verdict;
  final List<String> detail;
}

/// The outcome of a dependents check.
class DependentsReport {
  const DependentsReport(this.code, this.lines);

  /// 0 nothing breaks, 1 a dependent breaks, 2 the check could not run.
  final int code;
  final List<String> lines;
}

/// The dependents check of one candidate.
class DependentsCheck {
  DependentsCheck({
    required this.api,
    required this.work,
    ProbeRunner? runner,
    this.jobs = 4,
    this.newestOnly = false,
    this.only,
  }) : runner = runner ?? runProbeCommand;

  final PubDevApi api;

  /// The scratch folder the probes go to (`ztmp/dependents_check/<name>`).
  final String work;
  final ProbeRunner runner;
  final int jobs;

  /// Probe only the newest line of each dependent.
  final bool newestOnly;

  /// Probe only these dependents.
  final Set<String>? only;

  /// A sibling folder of [work] (another candidate's) untouched this long is
  /// what an aborted run left; the next run removes it.
  static const staleAfter = Duration(hours: 6);

  /// The folder a failing probe's log goes to (`<work>/logs`).
  String get logs => p.join(work, logsFolder);

  /// Runs the check for the staged candidate in [stage].
  ///
  /// The probes are compiled projects of hundreds of megabytes each: every
  /// probe folder is removed once its verdict is recorded, a failing one
  /// leaving only its log in [logs]. Whatever an aborted run left (this
  /// candidate's folder, other candidates' folders older than [staleAfter])
  /// is removed when the next run starts.
  Future<DependentsReport> run(String stage) async {
    clearScratch(work, staleAfter: staleAfter);
    try {
      return await _run(stage);
    } finally {
      tidyScratch(work);
    }
  }

  Future<DependentsReport> _run(String stage) async {
    final lines = <String>[];
    final cand = loadYaml(
      File(p.join(stage, 'pubspec.yaml')).readAsStringSync(),
    ) as YamlMap;
    final name = '${cand['name']}';
    final version = '${cand['version']}';
    final flutterCand =
        (cand['dependencies'] as YamlMap?)?.containsKey('flutter') ?? false;
    Directory(work).createSync(recursive: true);

    // The candidate must resolve from pub.dev on its own, or every probe
    // would read as NOT ADMITTED.
    final alone = p.join(work, '_candidate');
    _writeSpec(alone, {
      'name': 'probe',
      'publish_to': 'none',
      'environment': {'sdk': '>=3.0.0 <4.0.0'},
      'dependencies': {
        name: {'path': stage},
        if (flutterCand) 'flutter': {'sdk': 'flutter'},
      },
    });
    final (code, out) = await runner([
      flutterCand ? 'flutter' : 'dart',
      'pub',
      'get',
    ], alone);
    if (code != 0) {
      final tail = out.trim().split('\n');
      return DependentsReport(2, [
        '$name $version: the candidate does not resolve from pub.dev - '
            'publish its dependencies first',
        ...tail.skip(tail.length > 6 ? tail.length - 6 : 0),
      ]);
    }

    final PublishedPackage? info;
    List<String> deps;
    try {
      info = await api.package(name);
      if (info == null) {
        return DependentsReport(0, [
          '$name $version: not on pub.dev yet - no published package depends '
              'on it',
        ]);
      }
      deps = await api.dependents(name);
    } on PubDevApiUnavailable catch (e) {
      return DependentsReport(2, ['pub.dev unreachable: ${e.reason}']);
    }
    final published = info.latest?.version;
    final selected = only;
    if (selected != null) {
      deps = [
        for (final d in deps)
          if (selected.contains(d)) d,
      ];
    }
    final tasks = <(String, String, bool)>[];
    for (final dep in deps) {
      final PublishedPackage? meta;
      try {
        meta = await api.package(dep);
      } on PubDevApiUnavailable catch (e) {
        return DependentsReport(2, ['pub.dev: $dep: ${e.reason}']);
      }
      if (meta == null) continue;
      final flutter = meta.latest?.flutter ?? false;
      final versions = newestPerLine(meta.versions);
      for (final v in newestOnly ? versions.take(1) : versions) {
        tasks.add((dep, v, flutter));
      }
    }
    lines.add(
      '$name $version (pub.dev: $published): ${deps.length} dependents, '
      '${tasks.length} versions to probe',
    );

    final results = <(String, String), ProbeResult>{};
    var next = 0;
    Future<void> worker() async {
      while (next < tasks.length) {
        final (dep, v, flutter) = tasks[next++];
        try {
          results[(dep, v)] = await _probe(
            name,
            stage,
            version,
            published,
            dep,
            v,
            flutter,
          );
        } on Object catch (e) {
          // _probe records its own errors; this is the last guard.
          results[(dep, v)] = ProbeResult('ERROR', ['$e']);
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < (jobs < 1 ? 1 : jobs); i++) worker(),
    ]);

    var worst = 0;
    final keys = results.keys.toList()
      ..sort((a, b) {
        final c = a.$1.compareTo(b.$1);
        return c != 0 ? c : compareVersions(a.$2, b.$2);
      });
    final counts = <String, int>{};
    for (final k in keys) {
      final r = results[k]!;
      counts[r.verdict] = (counts[r.verdict] ?? 0) + 1;
      lines.add('  ${r.verdict.padRight(13)} ${k.$1} ${k.$2}');
      if (const {'BREAKS', 'ERROR', 'BROKEN BEFORE'}.contains(r.verdict)) {
        for (final d in r.detail.take(12)) {
          lines.add('                $d');
        }
      }
      if (r.verdict == 'BREAKS' && worst < 1) worst = 1;
      if (r.verdict == 'ERROR') worst = 2;
    }
    if (counts.isNotEmpty) {
      final names = counts.keys.toList()..sort();
      lines.add('  ${[for (final n in names) '$n: ${counts[n]}'].join(', ')}');
    }
    if (worst == 1) {
      lines.add(
        '== $name $version BREAKS published dependents: restore the API, or '
        'release it as a new major',
      );
    }
    return DependentsReport(worst, lines);
  }

  /// One probe: its verdict, then its folders removed. A failing verdict
  /// keeps the commands and their output as `<logs>/<dep>-<version>.log`,
  /// never the compiled output.
  Future<ProbeResult> _probe(
    String name,
    String stage,
    String candidate,
    String? published,
    String dep,
    String version,
    bool flutter,
  ) async {
    final probe = p.join(work, '$dep-$version');
    final transcript = StringBuffer();
    Future<(int, String)> logged(List<String> command, String cwd) async {
      final r = await runner(command, cwd);
      transcript
        ..writeln('\$ ${command.join(' ')}    (in ${p.basename(cwd)})')
        ..writeln('exit ${r.$1}')
        ..writeln(r.$2.trimRight())
        ..writeln();
      return r;
    }

    ProbeResult result;
    try {
      result = await _probeIn(
        logged,
        probe,
        name,
        stage,
        candidate,
        published,
        dep,
        version,
        flutter,
      );
    } on Object catch (e) {
      result = ProbeResult('ERROR', ['$e']);
    } finally {
      for (final dir in [probe, '$probe-published']) {
        removeTree(dir);
      }
    }
    if (!probeKeepsLog(result.verdict)) return result;
    final log = File(p.join(logs, '$dep-$version.log'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        '${result.verdict} $dep $version (candidate $name $candidate)\n'
        '${result.detail.join('\n')}\n\n$transcript',
      );
    return ProbeResult(result.verdict, ['log: ${log.path}', ...result.detail]);
  }

  Future<ProbeResult> _probeIn(
    ProbeRunner runner,
    String probe,
    String name,
    String stage,
    String candidate,
    String? published,
    String dep,
    String version,
    bool flutter,
  ) async {
    final tool = flutter ? 'flutter' : 'dart';
    _writeProbe(probe, dep, version, name, {'path': stage}, flutter);
    final (code, out) = await runner([tool, 'pub', 'get'], probe);
    if (code != 0) {
      final last = _last(out, code);
      if (out.toLowerCase().contains('version solving failed')) {
        return ProbeResult('NOT ADMITTED', [
          'the probe does not resolve: $last',
        ]);
      }
      return ProbeResult('ERROR', ['pub get: $last']);
    }
    final refused = admittedBy(probe, name, candidate);
    if (refused == 'unused') return const ProbeResult('NOT USED');
    if (refused != null) return ProbeResult('NOT ADMITTED', [refused]);
    final (status, compileOut) = await _compile(runner, probe, dep, flutter);
    if (status == 'nolib') return const ProbeResult('NO LIBRARY');
    if (status == 'ok') return const ProbeResult('OK');
    final after = compileErrors(compileOut);
    if (after.isEmpty) {
      final t = compileOut.trim();
      return ProbeResult('ERROR', [
        'the compile failed without an error line: '
            '${t.length > 300 ? t.substring(t.length - 300) : t}',
      ]);
    }
    // Against the version on pub.dev today: what was broken before is not
    // this release's doing.
    var before = const <String>[];
    if (published != null) {
      final base = '$probe-published';
      _writeProbe(base, dep, version, name, published, flutter);
      if ((await runner([tool, 'pub', 'get'], base)).$1 == 0) {
        final (bs, bout) = await _compile(runner, base, dep, flutter);
        if (bs == 'fail') before = compileErrors(bout);
      }
    }
    final fresh = [
      for (final e in after)
        if (!before.contains(e)) e,
    ];
    if (fresh.isEmpty) {
      return ProbeResult('BROKEN BEFORE', after.take(3).toList());
    }
    return ProbeResult('BREAKS', fresh);
  }

  Future<(String, String)> _compile(
    ProbeRunner runner,
    String probe,
    String dep,
    bool flutter,
  ) async {
    final libs = publicLibraries(packageRootIn(probe, dep), flutter: flutter);
    if (libs.isEmpty) return ('nolib', '');
    final imports = StringBuffer();
    for (var i = 0; i < libs.length; i++) {
      imports.writeln("import 'package:$dep/${libs[i]}' as l$i;");
    }
    final (int, String) result;
    if (flutter) {
      File(p.join(probe, 'test', 'probe_test.dart'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '// ignore_for_file: unused_import\n$imports'
          "import 'package:flutter_test/flutter_test.dart';\n"
          "void main() => test('compiles', () {});\n",
        );
      result = await runner(['flutter', 'test', 'test/probe_test.dart'], probe);
    } else {
      File(p.join(probe, 'bin', 'main.dart'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '// ignore_for_file: unused_import\n${imports}void main() {}\n',
        );
      result = await runner([
        'dart',
        'compile',
        'kernel',
        'bin/main.dart',
        '-o',
        'probe.dill',
      ], probe);
    }
    return (result.$1 == 0 ? 'ok' : 'fail', result.$2);
  }
}

String _last(String out, int code) {
  final lines = out.trim().split('\n').where((l) => l.trim().isNotEmpty);
  return lines.isEmpty ? '$code' : lines.last.trim();
}

void _writeSpec(String dir, Map<String, Object?> spec) {
  final d = Directory(dir);
  if (d.existsSync()) d.deleteSync(recursive: true);
  d.createSync(recursive: true);
  File(p.join(dir, 'pubspec.yaml')).writeAsStringSync(jsonEncode(spec));
}

/// A probe pubspec pinning [dep] [version] and overriding [name] with
/// [source] (`{path: ...}`, or a version): an override, not a dependency,
/// since pub refuses a path package where the graph asks for the hosted
/// one; admission is checked afterwards ([admittedBy]).
void _writeProbe(
  String dir,
  String dep,
  String version,
  String name,
  Object source,
  bool flutter,
) {
  _writeSpec(dir, {
    'name': 'probe',
    'publish_to': 'none',
    'environment': {'sdk': '>=3.0.0 <4.0.0'},
    'dependencies': {
      dep: version,
      if (flutter) 'flutter': {'sdk': 'flutter'},
    },
    if (flutter)
      'dev_dependencies': {
        'flutter_test': {'sdk': 'flutter'},
      },
    'dependency_overrides': {name: source},
  });
}

String _rootOf(String probe, Map<Object?, Object?> entry) {
  final uri = '${entry['rootUri']}';
  if (uri.startsWith('file:')) return Uri.parse(uri).toFilePath();
  final path = Uri.decodeComponent(uri);
  return p.isAbsolute(path)
      ? path
      : p.normalize(p.join(probe, '.dart_tool', path));
}

List<Map<Object?, Object?>> _configPackages(String probe) {
  final cfg = jsonDecode(
    File(p.join(probe, '.dart_tool', 'package_config.json')).readAsStringSync(),
  );
  return [
    for (final e in (cfg as Map)['packages'] as List)
      if (e is Map) e,
  ];
}

/// The root folder of package [dep] in the probe's package config.
String packageRootIn(String probe, String dep) {
  for (final e in _configPackages(probe)) {
    if (e['name'] == dep) return _rootOf(probe, e);
  }
  throw StateError('$dep not in the probe package config');
}

/// Null when every resolved package's constraint on [name] allows
/// [version]; else the first one refusing it, as `PACKAGE VERSION takes
/// NAME CONSTRAINT`; `unused` when nothing in the graph depends on [name].
String? admittedBy(String probe, String name, String version) {
  final lockFile = File(p.join(probe, 'pubspec.lock'));
  final lock = lockFile.existsSync()
      ? loadYaml(lockFile.readAsStringSync())
      : null;
  final lockPackages = lock is YamlMap ? lock['packages'] : null;
  var used = false;
  for (final e in _configPackages(probe)) {
    final pkg = '${e['name']}';
    if (pkg == name || pkg == 'probe') continue;
    final spec = File(p.join(_rootOf(probe, e), 'pubspec.yaml'));
    if (!spec.existsSync()) continue;
    final y = loadYaml(spec.readAsStringSync());
    final deps = y is YamlMap ? y['dependencies'] : null;
    if (deps is! YamlMap || !deps.containsKey(name)) continue;
    used = true;
    if (!constraintAllows(deps[name], version)) {
      final ver = lockPackages is YamlMap && lockPackages[pkg] is YamlMap
          ? '${(lockPackages[pkg] as YamlMap)['version'] ?? '?'}'
          : '?';
      return '$pkg $ver takes $name ${deps[name]}';
    }
  }
  return used ? null : 'unused';
}
