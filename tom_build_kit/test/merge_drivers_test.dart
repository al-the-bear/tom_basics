/// The `_ai` merge drivers in Dart (build_tom 04_wst3), held to the fixtures
/// of the TypeScript drivers they replace (al_the_bear
/// `.claude/skills/_lib/merge_drivers/ts/test/`: `cases.ts`, the
/// `ai-md-sections` cases and the fenced-header case of `drivers.test.ts`,
/// `golden.json`) and to the Node bundle's results on them
/// (`node_expected.json`, written by the bundle of 2026-11-25; and live, when
/// Node and the bundle are on this machine).
///
/// The five text drivers give the bundle's bytes and exit codes;
/// `ai-yaml-smart` gives its merged values and exit codes and keeps every
/// entry it does not touch byte for byte (user decision, option (c)).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_common.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_driver_probe.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_drivers.dart';
import 'package:tom_build_kit/src/v2/merge_drivers/merge_drivers_executors.dart';
import 'package:yaml/yaml.dart';

final _fixtures = p.join('test', 'fixtures', 'merge_drivers');

Map<String, dynamic> _json(String name) =>
    jsonDecode(File(p.join(_fixtures, name)).readAsStringSync())
        as Map<String, dynamic>;

final cases = _json('cases.json');
final nodeExpected = _json('node_expected.json');
final golden = _json('golden.json');

late Directory sandbox;
var _n = 0;

typedef Result = ({int code, String? out});

/// The files of a case as the TypeScript test writes them.
({String o, String a, String b, String display}) files(Map c) {
  final dir = Directory(p.join(sandbox.path, '${_n++}'))..createSync();
  String put(String name, Object? text) {
    final f = p.join(dir.path, name);
    if (text != null) File(f).writeAsStringSync(text as String);
    return f;
  }

  return (
    o: put('O', c['ancestor'] ?? ''),
    a: put('A', c['ours']),
    b: put('B', c['theirs']),
    display: (c['display'] as String?) ?? 'display.file',
  );
}

String? readOr(String f) =>
    File(f).existsSync() ? File(f).readAsStringSync() : null;

Result runDart(Map c) {
  final f = files(c);
  final r = runMergeDriverOnFiles(
    c['driver'] as String,
    f.o,
    f.a,
    f.b,
    f.display,
  );
  return (code: r.code, out: readOr(f.a));
}

/// The values a YAML text holds, keys in order, timestamps as instants (the
/// Python drivers wrote `2026-10-27 10:00:00+00:00` for `…T10:00:00.000Z`).
String yamlValues(String? text) {
  if (text == null) return 'null';
  Object? plain(Object? v) {
    if (v is Map) {
      return [
        for (final e in v.entries) [plain(e.key), plain(e.value)],
      ];
    }
    if (v is List) return [for (final i in v) plain(i)];
    if (v is String &&
        RegExp(r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}').hasMatch(v)) {
      final d = DateTime.tryParse(v);
      if (d != null) return d.toUtc().toIso8601String();
    }
    return v;
  }

  return jsonEncode(plain(text.trim().isEmpty ? null : loadYaml(text)));
}

bool isYaml(Map c) => c['driver'] == 'ai-yaml-smart';

/// Node and the bundle, or a reason why not.
({String? node, String? bundle, String? skip}) nodeAndBundle() {
  final bundle =
      Platform.environment['TOM_AI_MERGE_DRIVERS_BUNDLE'] ??
      p.normalize(
        p.absolute(
          '..',
          '..',
          '..',
          'tom_binaries',
          'merge_drivers',
          'ai_merge_drivers.cjs',
        ),
      );
  if (!File(bundle).existsSync()) {
    return (
      node: null,
      bundle: null,
      skip: 'NOT MEASURED: no bundle at $bundle',
    );
  }
  final which = Process.runSync('sh', ['-lc', 'command -v node']);
  var node = '${which.stdout}'.trim();
  if (node.isEmpty) {
    final nvm = Directory(
      p.join(Platform.environment['HOME'] ?? '', '.nvm', 'versions', 'node'),
    );
    if (nvm.existsSync()) {
      final versions = nvm.listSync().whereType<Directory>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      if (versions.isNotEmpty) node = p.join(versions.last.path, 'bin', 'node');
    }
  }
  if (node.isEmpty || !File(node).existsSync()) {
    return (
      node: null,
      bundle: null,
      skip: 'NOT MEASURED: no Node on this host',
    );
  }
  return (node: node, bundle: bundle, skip: null);
}

void main() {
  setUpAll(() {
    sandbox = Directory.systemTemp.createTempSync('bk_mrg_');
  });
  tearDownAll(() => sandbox.deleteSync(recursive: true));

  test('BK-MRG-1: the five text drivers give the Node bundle\'s bytes and '
      'exit codes on every fixture [2026-12-24]', () {
    final wrong = <String>[];
    var n = 0;
    cases.forEach((name, c) {
      if (isYaml(c as Map)) return;
      n++;
      final want = nodeExpected[name] as Map;
      final got = runDart(c);
      if (got.code != want['code'] || got.out != want['out']) {
        wrong.add(
          '$name: exit ${got.code} (want ${want['code']})\n'
          '  got  ${jsonEncode(got.out)}\n  want ${jsonEncode(want['out'])}',
        );
      }
    });
    expect(n, 43);
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('BK-MRG-2: ai-yaml-smart gives the bundle\'s exit codes and merged '
      'values [2026-12-24]', () {
    final wrong = <String>[];
    var n = 0;
    cases.forEach((name, c) {
      if (!isYaml(c as Map)) return;
      n++;
      final want = nodeExpected[name] as Map;
      final got = runDart(c);
      if (got.code != want['code']) {
        wrong.add('$name: exit ${got.code} (want ${want['code']})');
      } else if (got.code == 0 &&
          yamlValues(got.out) != yamlValues(want['out'] as String?)) {
        wrong.add(
          '$name:\n  got  ${yamlValues(got.out)}\n  want ${yamlValues(want['out'] as String?)}',
        );
      } else if (got.code != 0 && got.out != c['ours']) {
        wrong.add('$name: %A changed on a failed merge');
      }
    });
    expect(n, 9);
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('BK-MRG-3: ai-yaml-smart keeps every entry it does not touch byte for '
      'byte; a won entry is theirs\' text, a new one appended, an id-list '
      'rebuilt from its items\' texts [2026-12-24]', () {
    String out(String name) => runDart(cases[name] as Map).out!;
    expect(
      out('yaml probe'),
      'todos:\n  - {id: base, updated: x}\n  - {id: oursentry, updated: y}\n'
      '  - {id: theirsentry, updated: z}\n',
    );
    expect(
      out('yaml top-level keys by updated'),
      'a: {v: 2, updated: "2026-01-03"}\nb: {v: ours}\nkeep: 1\nnew: [1, 2]\n',
    );
    expect(
      out('yaml todo file collisions by updated'),
      'todos:\n- id: a\n  title: theirs a\n  updated: 2026-10-03\n'
      '- id: b\n  title: ours b\n  updated: 2026-10-05\n'
      '- id: c\n  title: only ours\n- id: d\n  title: only theirs\n'
      '- title: no id\n',
    );
    expect(
      out('yaml top-level list'),
      '- {id: 1, v: t, updated: z}\n- {id: 2}\n- plain\n',
    );
    expect(out('yaml ours empty'), 'a: 1\n');
  });

  test('BK-MRG-4: ai-yaml-smart keeps comments, blank lines and forms; '
      'theirs\' items are re-indented to ours\' list; a block scalar moves '
      'whole [2026-12-24]', () {
    final ours =
        '# yaml-language-server: \$schema=x\nquest: q\n\n'
        'todos:\n'
        '  # the first group\n'
        '  - id: a\n    title: ours a   # a trailing comment\n    n: 0x1F\n'
        '    updated: 2026-10-02\n'
        '  - id: b\n    note: >-\n      folded\n      text\n'
        '\n# the end\nother: {k: v}\n';
    final theirs =
        'quest: q\ntodos:\n'
        '- id: a\n  title: theirs a\n  description: |-\n    line 1\n      indented\n'
        '  updated: 2026-10-03\n'
        '- id: c\n  title: new\n';
    final r =
        mergeWith('ai-yaml-smart', MergeSides(ours: ours, theirs: theirs))
            as MergeMerged;
    final text = r.text;
    expect(
      text,
      '# yaml-language-server: \$schema=x\nquest: q\n\n'
      'todos:\n'
      '  # the first group\n'
      '  - id: a\n    title: theirs a\n    description: |-\n      line 1\n'
      '        indented\n    updated: 2026-10-03\n'
      '  - id: b\n    note: >-\n      folded\n      text\n'
      '  - id: c\n    title: new\n'
      '\n# the end\nother: {k: v}\n',
    );
    final v = loadYaml(text) as Map;
    expect((v['todos'] as List)[0]['description'], 'line 1\n  indented');
  });

  test('BK-MRG-5: aliases and flow lists are merged by value [2026-12-24]', () {
    final alias =
        mergeWith(
              'ai-yaml-smart',
              const MergeSides(ours: 'a: &x {v: 1}\nb: *x\n', theirs: 'c: 2\n'),
            )
            as MergeMerged;
    expect(loadYaml(alias.text), {
      'a': {'v': 1},
      'b': {'v': 1},
      'c': 2,
    });
    final flow =
        mergeWith(
              'ai-yaml-smart',
              const MergeSides(
                ours: 'todos: [{id: a, t: o}]\n',
                theirs: 'todos: [{id: a, t: t, updated: x}, {id: b}]\n',
              ),
            )
            as MergeMerged;
    expect(loadYaml(flow.text), {
      'todos': [
        {'id': 'a', 't': 't', 'updated': 'x'},
        {'id': 'b'},
      ],
    });
  });

  test('BK-MRG-6: ai-md-sections gives the results drivers.test.ts '
      'requires (MD-6) [2026-12-24]', () {
    var n = 0;
    cases.forEach((name, c) {
      if ((c as Map)['want'] == null) return;
      n++;
      final got = runDart(c);
      expect(got.code, c['code'], reason: name);
      expect(got.out, c['want'], reason: name);
    });
    expect(n, 11);
  });

  test('BK-MRG-7: the Python drivers\' golden results (MD-1): bytes, YAML '
      'values [2026-12-24]', () {
    final wrong = <String>[];
    golden.forEach((name, w) {
      final want = w as Map;
      final c = cases[name] as Map;
      final got = runDart(c);
      if (got.code != want['code']) {
        wrong.add('$name: exit ${got.code} (want ${want['code']})');
      } else if (isYaml(c) && want['code'] == 0) {
        if (yamlValues(got.out) != yamlValues(want['out'] as String?)) {
          wrong.add('$name: values');
        }
      } else if (got.out != want['out']) {
        wrong.add('$name: %A');
      }
    });
    expect(golden.length, 40);
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('BK-MRG-8: live, the Node bundle and the Dart drivers agree on every '
      'fixture [2026-12-24]', () {
    final nb = nodeAndBundle();
    if (nb.skip != null) {
      markTestSkipped(nb.skip!);
      return;
    }
    final wrong = <String>[];
    cases.forEach((name, c) {
      c as Map;
      final f = files(c);
      final r = Process.runSync(nb.node!, [
        nb.bundle!,
        c['driver'] as String,
        f.o,
        f.a,
        f.b,
        '7',
        f.display,
      ]);
      final node = (code: r.exitCode, out: readOr(f.a));
      final dart = runDart(c);
      if (node.code != dart.code) {
        wrong.add('$name: exit node ${node.code}, dart ${dart.code}');
      } else if (isYaml(c) && node.code == 0) {
        if (yamlValues(node.out) != yamlValues(dart.out)) {
          wrong.add('$name: values');
        }
      } else if (node.out != dart.out) {
        wrong.add('$name: bytes');
      }
    });
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('BK-MRG-9: the command line as git runs it: the driver names, the '
      'argument count, %A written through buildkit [2026-12-24]', () async {
    final lines = <String>[];
    expect(mergeDriverCliMain(['nope'], lines.add), 1);
    expect(
      lines.single,
      startsWith(
        'merge-driver: the first argument is the driver: ai-yaml-smart, ',
      ),
    );
    lines.clear();
    expect(mergeDriverCliMain(['ai-trail', 'a', 'b'], lines.add), 1);
    expect(lines.single, 'ai-trail: expected 5 args (%O %A %B %L %P)');
    final f = files(cases['md probe'] as Map);
    final err = StringBuffer();
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        ...createBuildkitExecutors(),
        'merge-driver': MergeDriverExecutor(err: err),
      },
      output: StringBuffer(),
    ).run([':merge-driver', 'ai-history-md', f.o, f.a, f.b, '7', 'history.md']);
    expect(result.exitCode, 0, reason: '$err');
    expect(readOr(f.a), nodeExpected['md probe']['out']);
  });

  group('registration', () {
    late String config;
    late Map<String, String> env;
    late String wrapper;
    late String snapshot;

    // The buildkit git runs: this package's buildkit, compiled once to a
    // kernel snapshot (`dart run` would compile it again on every merge).
    setUpAll(() {
      snapshot = p.join(sandbox.path, 'buildkit.dill');
      final r = Process.runSync('dart', [
        'compile',
        'kernel',
        p.join('bin', 'buildkit.dart'),
        '-o',
        snapshot,
      ]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });

    setUp(() {
      final dir = Directory(p.join(sandbox.path, 'reg_${_n++}'))..createSync();
      config = p.join(dir.path, 'gitconfig');
      File(config).writeAsStringSync('');
      env = {'GIT_CONFIG_GLOBAL': config, 'GIT_CONFIG_NOSYSTEM': '1'};
      // The buildkit git runs: this package's buildkit through dart run.
      wrapper = p.join(dir.path, 'buildkit');
      File(
        wrapper,
      ).writeAsStringSync('#!/bin/sh\nexec dart "$snapshot" "\$@"\n');
      Process.runSync('chmod', ['+x', wrapper]);
    });

    Future<({int exit, String out, String err})> drivers(
      List<String> args,
    ) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final result = await ToolRunner(
        tool: buildkitTool,
        executors: {
          ...createBuildkitExecutors(),
          'merge-drivers': MergeDriversExecutor(
            out: out,
            err: err,
            environment: env,
          ),
        },
        output: StringBuffer(),
      ).run(args);
      return (exit: result.exitCode, out: '$out', err: '$err');
    }

    String? get(String key) {
      final r = Process.runSync('git', [
        'config',
        '--global',
        '--get',
        key,
      ], environment: env);
      return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
    }

    test(
      'BK-MRG-10: --register writes the eight drivers (the six _ai and the '
      'two L1) run through buildkit; -n only shows them; usage errors exit 2 '
      '[2026-12-24]',
      () async {
        var r = await drivers([
          '-n',
          ':merge-drivers',
          '--register',
          '--command',
          wrapper,
        ]);
        expect(r.exit, 0, reason: r.err);
        expect(r.out.trim().split('\n'), hasLength(8));
        expect(get('merge.ai-trail.driver'), isNull);
        r = await drivers([
          ':merge-drivers',
          '--register',
          '--command',
          wrapper,
        ]);
        expect(r.exit, 0, reason: r.err);
        expect(mergeDriverNames, hasLength(8));
        for (final d in mergeDriverNames) {
          expect(
            get('merge.$d.driver'),
            '"$wrapper" :merge-driver $d %O %A %B %L %P',
          );
          expect(get('merge.$d.name'), mergeDriverTitles[d]);
        }
        expect((await drivers([':merge-drivers'])).exit, 2);
        expect(
          (await drivers([
            ':merge-drivers',
            '--register',
            '--drivers',
            'x',
          ])).exit,
          2,
        );
      },
    );

    test(
      'BK-MRG-11: --check probes every registered driver through the '
      'command line git runs; a real git merge uses them [2026-12-24]',
      () async {
        final r = await drivers([
          ':merge-drivers',
          '--check',
          '--command',
          wrapper,
        ]);
        expect(r.exit, 0, reason: '${r.out}${r.err}');
        expect(
          RegExp(r'^OK ', multiLine: true).allMatches(r.out),
          hasLength(8),
          reason: r.out,
        );
        // A todo file merged by git with the registered ai-yaml-smart.
        final repo = p.join(sandbox.path, 'repo_${_n++}');
        void git(List<String> a) {
          final x = Process.runSync(
            'git',
            a,
            workingDirectory: repo,
            environment: env,
          );
          expect(
            x.exitCode,
            0,
            reason: '${a.join(' ')}: ${x.stdout}${x.stderr}',
          );
        }

        Directory(repo).createSync();
        git(['init', '-q', '-b', 'main']);
        git(['config', 'user.email', 't@t']);
        git(['config', 'user.name', 't']);
        File(
          p.join(repo, '.gitattributes'),
        ).writeAsStringSync('*.todo.yaml merge=ai-yaml-smart\n');
        final todo = File(p.join(repo, 'todos.q.todo.yaml'));
        todo.writeAsStringSync('todos:\n  - id: base\n');
        git(['add', '-A']);
        git(['commit', '-q', '-m', 'base']);
        git(['checkout', '-q', '-b', 'other']);
        todo.writeAsStringSync('todos:\n  - id: base\n  - id: theirs\n');
        git(['commit', '-q', '-am', 'theirs']);
        git(['checkout', '-q', 'main']);
        todo.writeAsStringSync('todos:\n  - id: base\n  - id: ours\n');
        git(['commit', '-q', '-am', 'ours']);
        git(['merge', '-q', '--no-edit', 'other']);
        expect(
          todo.readAsStringSync(),
          'todos:\n  - id: base\n  - id: ours\n  - id: theirs\n',
        );
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );

    test('BK-MRG-12: the probe fails a driver that loses a side and one '
        'that is not registered [2026-12-24]', () async {
      final (ok, reason) = await probeMergeDriver(
        'ai-trail',
        'true',
        environment: env,
      );
      expect(ok, isFalse);
      expect(reason, 'the merge lost theirsentry');
      expect(registeredMergeDriver('ai-trail', environment: env), isNull);
    });

    test('BK-MRG-13: the probe splits the driver line into its words, as '
        "git's sh does, so a quoted executable with spaces runs on Windows "
        'without cmd [2026-12-28]', () {
      expect(
        splitDriverCommandLine(
          '"C:/Program Files/tom bin/buildkit.exe" :merge-driver ai-trail '
          '"C:/Temp/a b/O_x" "C:/Temp/A_x" "C:/Temp/B_x" 7 x.md',
        ),
        [
          'C:/Program Files/tom bin/buildkit.exe',
          ':merge-driver',
          'ai-trail',
          'C:/Temp/a b/O_x',
          'C:/Temp/A_x',
          'C:/Temp/B_x',
          '7',
          'x.md',
        ],
      );
      expect(
        splitDriverCommandLine("python3  'a b.py'  \"q\\\"x\" plain"),
        ['python3', 'a b.py', 'q"x', 'plain'],
      );
    });
  });
}
