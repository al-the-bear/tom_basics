/// `generated.fresh`: the committed generated files of a package are what
/// their generator writes from the current inputs, compared by content: the
/// D4rt bridges of a `d4rt` package (`d4rtgen --dry-run` generates in memory
/// and names each output that would change or be created), the
/// reflection files of a `reflection` package (`reflectiongenerator
/// --check`), and the outputs of the generators a package registers with the
/// parameter `generators` (each run into a scratch directory standing in for
/// the package, its outputs compared line by line with the committed files).
/// Nothing in the package is written. The verdict cache keeps a fresh verdict
/// until the package's Dart files, pubspec, lock, generator settings or a
/// registered generator's files — or a generator's version — change.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'rule_process.dart';

/// The generated files of a `d4rt` or `reflection` package, and the outputs
/// of the generators it registers, that differ from what their generator
/// writes now, or are missing.
class GeneratedFreshRule extends CheckRule {
  const GeneratedFreshRule();

  @override
  String get id => 'generated.fresh';

  @override
  int get version => 2;

  @override
  String get title => 'The generated files are what their generator writes';

  @override
  String get rationale =>
      'd4rt and reflection aspects: generated code is regenerated and '
      'committed with its change; workspace_tooling part Rules '
      '(generated.fresh)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: {'d4rt', 'reflection'});

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      '**.dart',
      'pubspec.yaml',
      'pubspec.lock',
      'buildkit.yaml',
      'build.yaml',
    ],
    tools: ['d4rtgen', 'reflectiongenerator', 'dart'],
    pathParameters: ['generators'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'd4rtgen',
      defaultValue: 'd4rtgen',
      description:
          'The D4rt bridge generator run (a name on the PATH, or a path).',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'reflectiongenerator',
      defaultValue: 'reflectiongenerator',
      description:
          'The reflection generator run (a name on the PATH, or a path).',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'generators',
      defaultValue: <Object?>[],
      description:
          'The generators the package registers, each '
          '`{script | command, outputs, workingDirectory?}`: `script` a Dart '
          'file of the package run with `dart <script>`, or `command` a list '
          '(the executable first; `{package}` stands for the package folder, '
          '`{out}` for the scratch folder); `outputs` the files it writes, '
          'relative to its working directory; `workingDirectory` that '
          'directory inside the scratch folder (default `.`). Each is run '
          'with a scratch folder standing in for the package and each output '
          'is compared with the committed file of the same path.',
      levels: {ConfigOrigin.project},
    ),
    RuleParameter(
      'flutterRoot',
      defaultValue: null,
      description:
          'The Flutter SDK the registered generators run with: its `bin/` '
          'goes first on PATH, it is FLUTTER_ROOT, and a `script` runs with '
          'its `dart`. Default: the environment as it is.',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final scope = context.scope;
    final dir = context.snapshot.absolute(scope.path);
    if (!dartPackageResolved(dir)) {
      return [
        RuleFinding(
          'generated.fresh.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): its generators cannot run',
          file: '${scope.path}/pubspec.yaml',
          repeat: 'cd ${scope.path} && dart pub get',
        ),
      ];
    }
    return [
      if (scope.natures.contains('d4rt')) ...await _d4rt(context, dir),
      if (scope.natures.contains('reflection'))
        ...await _reflection(context, dir),
      ...await _registered(context, dir),
    ];
  }

  /// The registered generators (parameter `generators`), each run into its
  /// own scratch folder under the package's `.dart_tool/` — there a
  /// formatter the generator calls finds the package's language version and
  /// analysis options, as for the committed file — which is removed after.
  Future<List<RuleFinding>> _registered(RuleContext context, String dir) async {
    final raw = context.parameters['generators'];
    if (raw == null) return const [];
    final scope = context.scope.path;
    if (raw is! List) {
      return [
        RuleFinding(
          'generated.fresh.bad-setting',
          'the setting `generators` is no list',
          file: '$scope/buildkit.yaml',
        ),
      ];
    }
    final flutterRoot = context.parameters['flutterRoot'];
    final env = <String, String>{};
    var dart = 'dart';
    if (flutterRoot is String && flutterRoot.isNotEmpty) {
      final bin = p.join(flutterRoot, 'bin');
      env['PATH'] =
          '$bin${Platform.isWindows ? ';' : ':'}'
          '${Platform.environment['PATH'] ?? ''}';
      env['FLUTTER_ROOT'] = flutterRoot;
      dart = p.join(bin, Platform.isWindows ? 'dart.bat' : 'dart');
    }
    final findings = <RuleFinding>[];
    for (final (i, entry) in raw.indexed) {
      final g = GeneratorSetting.parse(entry);
      if (g == null) {
        findings.add(
          RuleFinding(
            'generated.fresh.bad-setting',
            'generators[$i] is no `{script | command, outputs: [...], '
                'workingDirectory?}`',
            file: '$scope/buildkit.yaml',
          ),
        );
        continue;
      }
      findings.addAll(await _runGenerator(g, context, dir, dart, env));
    }
    return findings;
  }

  Future<List<RuleFinding>> _runGenerator(
    GeneratorSetting g,
    RuleContext context,
    String dir,
    String dart,
    Map<String, String> env,
  ) async {
    final scope = context.scope.path;
    final repeat = 'cd $scope && ${g.describe}';
    final base = Directory(p.join(dir, '.dart_tool', 'buildkit_generated'))
      ..createSync(recursive: true);
    final out = base.createTempSync('fresh_');
    try {
      final cwd = p.normalize(p.join(out.path, g.workingDirectory));
      Directory(cwd).createSync(recursive: true);
      for (final o in g.outputs) {
        File(p.join(cwd, o)).parent.createSync(recursive: true);
      }
      final script = g.script;
      final (executable, arguments) = script != null
          ? (dart, [p.join(dir, script)])
          : (
              g.command!.first,
              [
                for (final a in g.command!.skip(1))
                  a.replaceAll('{package}', dir).replaceAll('{out}', out.path),
              ],
            );
      ProcessResult run;
      try {
        run = await Process.run(
          executable,
          arguments,
          workingDirectory: cwd,
          environment: env.isEmpty ? null : env,
          runInShell: Platform.isWindows,
        );
      } on ProcessException catch (e) {
        return [
          RuleFinding(
            'generated.fresh.no-tool',
            '${g.describe}: ${e.message}',
            file: g.script == null ? null : '$scope/${g.script}',
            repeat: repeat,
          ),
        ];
      }
      if (run.exitCode != 0) {
        return [
          RuleFinding(
            'generated.fresh.failed',
            '${g.describe} failed (exit ${run.exitCode}): '
                '${tail('${run.stdout}\n${run.stderr}')}',
            file: g.script == null ? null : '$scope/${g.script}',
            repeat: repeat,
          ),
        ];
      }
      final findings = <RuleFinding>[];
      for (final o in g.outputs) {
        final rel = rootRelative(
          context.snapshot.tomRoot,
          p.join(dir, g.workingDirectory),
          o,
        );
        final generated = File(p.join(cwd, o));
        if (!generated.existsSync()) {
          findings.add(
            RuleFinding(
              'generated.fresh.no-output',
              '${g.describe} ran but did not write this file',
              file: rel,
              evidence: rel,
              repeat: repeat,
            ),
          );
          continue;
        }
        final committed = context.snapshot.text(rel);
        if (committed == null) {
          findings.add(
            RuleFinding(
              'generated.fresh.missing',
              '${g.describe} writes this file; it is not there',
              file: rel,
              evidence: rel,
              repeat: repeat,
            ),
          );
          continue;
        }
        final diff = lineDifference(committed, generated.readAsStringSync());
        if (diff.count == 0) continue;
        findings.add(
          RuleFinding(
            'generated.fresh.stale',
            '${diff.count} line(s) differ from what ${g.describe} writes now '
                '(the first at line ${diff.firstLine})',
            file: rel,
            line: diff.firstLine,
            evidence: rel,
            repeat: repeat,
          ),
        );
      }
      return findings;
    } finally {
      try {
        out.deleteSync(recursive: true);
        if (base.listSync().isEmpty) base.deleteSync();
      } on FileSystemException {
        // Another item's scratch folder is still there.
      }
    }
  }

  Future<List<RuleFinding>> _d4rt(RuleContext context, String dir) async {
    final repeat = 'buildkit :d4rtgen -p ${_project(context.scope)}';
    final run = await runTool(
      '${context.parameters['d4rtgen'] ?? 'd4rtgen'}',
      const ['--dry-run'],
      workingDirectory: dir,
    );
    if (run.missing) {
      return [RuleFinding('generated.fresh.no-tool', 'd4rtgen: ${run.stderr}')];
    }
    final out = '${run.stdout}\n${run.stderr}';
    final findings = <RuleFinding>[];
    for (final line in out.split('\n')) {
      final m = RegExp(r'^\s+would (change|create)\s+(\S.*)$').firstMatch(line);
      if (m == null) continue;
      final rel = rootRelative(
        context.snapshot.tomRoot,
        dir,
        m.group(2)!.trim(),
      );
      findings.add(
        m.group(1) == 'change'
            ? RuleFinding(
                'generated.fresh.stale',
                'the D4rt bridge is not what d4rtgen writes now',
                file: rel,
                evidence: rel,
                repeat: repeat,
              )
            : RuleFinding(
                'generated.fresh.missing',
                'd4rtgen would create this D4rt bridge',
                file: rel,
                evidence: rel,
                repeat: repeat,
              ),
      );
    }
    if (!out.contains('[DRY RUN]') || run.exitCode != 0) {
      findings.add(
        RuleFinding(
          'generated.fresh.failed',
          'd4rtgen --dry-run failed (exit ${run.exitCode}): ${tail(out)}',
          repeat: repeat,
        ),
      );
    }
    return findings;
  }

  Future<List<RuleFinding>> _reflection(RuleContext context, String dir) async {
    final repeat =
        'buildkit :reflectiongenerator -p ${_project(context.scope)}';
    final run = await runTool(
      '${context.parameters['reflectiongenerator'] ?? 'reflectiongenerator'}',
      const ['--check'],
      workingDirectory: dir,
    );
    if (run.missing) {
      return [
        RuleFinding(
          'generated.fresh.no-tool',
          'reflectiongenerator: ${run.stderr}',
        ),
      ];
    }
    final out = '${run.stdout}\n${run.stderr}';
    final findings = <RuleFinding>[];
    final seen = <String>{};
    for (final line in out.split('\n')) {
      final m = RegExp(
        r'^\s+(?:STALE \((missing|differs)\)|(FAILED)): (\S.*)$',
      ).firstMatch(line);
      if (m == null) continue;
      final rel = rootRelative(
        context.snapshot.tomRoot,
        dir,
        m.group(3)!.trim(),
      );
      if (!seen.add(rel)) continue;
      final kind = m.group(2) != null ? 'failed-target' : m.group(1)!;
      findings.add(
        RuleFinding(
          switch (kind) {
            'missing' => 'generated.fresh.missing',
            'differs' => 'generated.fresh.stale',
            _ => 'generated.fresh.failed',
          },
          switch (kind) {
            'missing' => 'the reflection file is missing',
            'differs' =>
              'the reflection file is not what the generator writes now',
            _ => 'the reflection generator failed on this target',
          },
          file: rel,
          evidence: rel,
          repeat: repeat,
        ),
      );
    }
    if (findings.isEmpty && run.exitCode != 0) {
      findings.add(
        RuleFinding(
          'generated.fresh.failed',
          'reflectiongenerator --check failed (exit ${run.exitCode}): '
              '${tail(out)}',
          repeat: repeat,
        ),
      );
    }
    return findings;
  }

  static String _project(RuleScope scope) =>
      scope.projectId ?? scope.path.split('/').last;
}

/// One registered generator of the parameter `generators`.
class GeneratorSetting {
  const GeneratorSetting({
    this.script,
    this.command,
    required this.outputs,
    this.workingDirectory = '.',
  });

  /// A Dart file of the package, relative to it, run with `dart <script>`.
  final String? script;

  /// Instead: the executable and its arguments.
  final List<String>? command;

  /// The files it writes, relative to [workingDirectory].
  final List<String> outputs;

  /// Where it runs, relative to the scratch folder standing in for the
  /// package.
  final String workingDirectory;

  /// How it is run, as a person would type it in the package.
  String get describe => script != null
      ? 'dart $script'
      : command!.map((a) => a.contains(' ') ? "'$a'" : a).join(' ');

  /// [raw] as a setting; null when it is none (no script and no command, both,
  /// no outputs, or a path leaving the scratch folder).
  static GeneratorSetting? parse(Object? raw) {
    if (raw is! Map) return null;
    final script = raw['script'];
    final command = raw['command'];
    final outputs = raw['outputs'];
    final wd = raw['workingDirectory'] ?? '.';
    if ((script == null) == (command == null)) return null;
    if (script != null && (script is! String || script.isEmpty)) return null;
    if (command != null &&
        (command is! List ||
            command.isEmpty ||
            command.any((x) => x is! String))) {
      return null;
    }
    if (outputs is! List ||
        outputs.isEmpty ||
        outputs.any((x) => x is! String || x.isEmpty)) {
      return null;
    }
    if (wd is! String) return null;
    bool inside(String path) {
      if (p.isAbsolute(path)) return false;
      final n = p.normalize(path);
      return n != '..' &&
          !n.startsWith('..${p.separator}') &&
          !n.startsWith('../');
    }

    final outs = [for (final o in outputs) o as String];
    if (!inside(wd) || !outs.every((o) => inside(p.join(wd, o)))) return null;
    return GeneratorSetting(
      script: script as String?,
      command: command == null
          ? null
          : [for (final c in command as List) c as String],
      outputs: outs,
      workingDirectory: wd,
    );
  }
}

/// How many lines differ between [committed] and [generated] — removed plus
/// added in a shortest edit script (Myers) — and the first differing line
/// of [committed] (1-based; one past its end when lines were only added).
({int count, int firstLine}) lineDifference(
  String committed,
  String generated,
) {
  final a = const LineSplitter().convert(committed);
  final b = const LineSplitter().convert(generated);
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final n = endA - start, m = endB - start;
  if (n == 0 && m == 0) return (count: 0, firstLine: 0);
  if (n == 0 || m == 0) return (count: n + m, firstLine: start + 1);
  final max = n + m;
  final v = List<int>.filled(2 * max + 2, 0);
  for (var d = 0; d <= max; d++) {
    for (var k = -d; k <= d; k += 2) {
      var x = (k == -d || (k != d && v[max + k - 1] < v[max + k + 1]))
          ? v[max + k + 1]
          : v[max + k - 1] + 1;
      var y = x - k;
      while (x < n && y < m && a[start + x] == b[start + y]) {
        x++;
        y++;
      }
      v[max + k] = x;
      if (x >= n && y >= m) return (count: d, firstLine: start + 1);
    }
  }
  return (count: n + m, firstLine: start + 1);
}
