/// The release binaries (buildkit_ws_commands.md § 1.9):
/// `:skill-build-binaries`, `:skill-build-all-binaries`,
/// `:skill-push-binaries`, on a workspace and a tom_binaries clone made by
/// each test in a temporary folder (never the live workspace). The buildkit
/// subprocess and the self-compile are fakes that write what the real ones
/// write, so the declarations, the moves, the swap, the short names and the
/// ignored folder are checked in seconds; the real build is run by hand on
/// each platform.
///
/// Test IDs: BK-BIN-1..29.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/binaries/binaries_build.dart';
import 'package:tom_build_kit/src/v2/binaries/binaries_pubget.dart';
import 'package:tom_build_kit/src/v2/binaries/binaries_executors.dart';
import 'package:tom_build_kit/src/v2/binaries/binaries_messages.dart';
import 'package:tom_build_kit/src/v2/binaries/release_set.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit/src/v2/incremental/generator_lock.dart';
import 'package:tom_build_kit/src/v2/pub_get_runner.dart';

late Directory base;
late String ws;
late String bin;
final env = <String, String>{};
const plat = 'darwin-arm64';

void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

ProcessResult git(String dir, List<String> args) {
  final r = Process.runSync(
    'git',
    args,
    workingDirectory: dir,
    environment: env,
  );
  if (r.exitCode != 0) throw StateError('git $args in $dir: ${r.stderr}');
  return r;
}

String out(String dir, List<String> args) => '${git(dir, args).stdout}'.trim();

void project(String rel, String yaml) =>
    write(p.join(ws, rel, 'buildkit.yaml'), yaml);

/// A workspace: a self-built project (buildkit), a project with a release and
/// a non-release executable, the generators, and a master list naming a
/// project's executable, an external, a bundled folder and short names.
void workspace() {
  project('tools/tom_build_kit', '''
compiler:
  skip-compile-with-buildkit: true
  executables:
    buildkit: {release: true}
    findproject: {release: true}
''');
  project('tools/tom_test_kit', '''
compiler:
  executables:
    testkit: {release: true}
    testkit_debug: {release: false}
''');
  project('gen/tom_d4rt_generator', 'compiler:\n  compiles: []\n');
  project('gen/tom_reflection_generator', '''
compiler:
  executables:
    reflectiongenerator: {release: true}
''');
  project('apps/tom_office_host', 'compiler:\n  compiles: []\n');
  project('tools/tom_test_kit/test/fixture', '''
compiler:
  executables:
    fixture_tool: {release: true}
''');
  write(p.join(ws, 'buildkit_master.yaml'), '''
binaries:
  - name: buildkit
    project: tom_build_kit
    short: [bk]
    windows-hard-link: true
  - name: testkit
    project: tools/tom_test_kit
    short: [tk]
  - name: d4rtgen
    project: tom_d4rt_generator
  - name: tom_office_host
    project: tom_office_host
    files: [libtom_office_host_lok.dylib]
    platforms: [darwin-arm64]
  - name: tomspecs
    built-by: the extension
  - name: pdfium
    bundled: true
    path: pdfium
  - name: suite
    built-by: another tool
    short:
      - {name: st, target: suite/bin/st}
''');
}

/// A tom_binaries clone with a bare remote; [ignoreAll] puts /all/ in its
/// .gitignore.
void binaries({bool ignoreAll = true}) {
  final remote = p.join(base.path, 'bin.git');
  git(base.path, ['init', '-q', '--bare', '-b', 'main', remote]);
  git(base.path, ['clone', '-q', remote, bin]);
  write(
    p.join(bin, '.gitignore'),
    '${ignoreAll ? '/all/\n' : ''}tom/*/*.old\ntom/*/*.old.*\ntom/*/*.new\n',
  );
  write(p.join(bin, 'tom', plat, 'buildkit'), 'old buildkit');
  write(p.join(bin, 'tom', plat, 'testkit'), 'old testkit');
  write(p.join(bin, 'pdfium', plat, 'libpdfium.dylib'), 'pdf');
  // From an earlier build: older than any run of the test.
  for (final f in ['buildkit', 'testkit']) {
    File(p.join(bin, 'tom', plat, f)).setLastModifiedSync(DateTime(2026, 1, 1));
  }
  git(bin, ['add', '-A']);
  git(bin, ['commit', '-qm', 'seed']);
  git(bin, ['push', '-q', 'origin', 'main']);
}

/// What the buildkit subprocess was asked, and a fake that writes every
/// executable the projects compile into `TOM_BINARY_PATH/<platform>`.
final calls = <List<String>>[];
final callEnvironments = <Map<String, String>>[];

/// The folder each call ran in.
final callDirs = <String>[];

/// What the fake answers to a `:pubget` run (the `>>> <path>` lines of the
/// projects it reached).
var pubgetOutput = 'ok';

/// Run inside the fake build, after it wrote the binaries: what a step
/// writes into the projects (version stamps, bridges, locks).
void Function(List<String> args)? onBuild;

/// What the installed d4rtgen answers to `--version`.
var generatorAnswer = '?';

/// What the host's SDK probe answers; how often it was asked.
BinSdkVersions sdkAnswer = (dart: '3.14.3', flutter: '3.50.3');
var sdkAsked = 0;
BinSdkVersions fakeSdk() {
  sdkAsked++;
  return sdkAnswer;
}

final outputs = {
  'tom_d4rt_generator': ['d4rtgen'],
  'tom_reflection_generator': ['reflectiongenerator'],
  'tom_test_kit': ['testkit', 'testkit_debug'],
  'tom_office_host': ['tom_office_host', 'libtom_office_host_lok.dylib'],
  'other_app': ['other_tool'],
};
Set<String> skip = {};
var failStep = -1;

/// Whether the fake `:regenerate --check` reports a stale generated file.
var staleCheck = false;

Future<BinStepResult> fakeBuildkit(
  List<String> args, {
  required Map<String, String> environment,
  required String workingDirectory,
}) async {
  calls.add(args);
  callEnvironments.add(environment);
  callDirs.add(workingDirectory);
  final named = [
    for (var i = 0; i < args.length - 1; i++)
      if (args[i] == '-p') args[i + 1],
  ];
  final dir = p.join(environment['TOM_BINARY_PATH']!, plat);
  for (final e in outputs.entries) {
    if (named.isNotEmpty && !named.contains(e.key)) continue;
    for (final f in e.value) {
      if (skip.contains(f)) continue;
      write(p.join(dir, f), 'new $f');
      if (!f.startsWith('lib')) write(p.join(dir, '$f.buildkit.json'), '{}');
    }
  }
  onBuild?.call(args);
  if (args.contains(':regenerate') && staleCheck) {
    return (exitCode: 1, output: 'tom_test_kit: bridges NOT CURRENT');
  }
  if (calls.length - 1 == failStep) {
    return (exitCode: 1, output: 'boom\nerror: it broke');
  }
  if (args.contains(':pubget')) return (exitCode: 0, output: pubgetOutput);
  return (exitCode: 0, output: 'ok');
}

final selfBuilt = <String>[];
Future<BinStepResult> fakeSelf(
  String projectDir,
  String dartFile,
  String output,
) async {
  selfBuilt.add('${p.basename(projectDir)}:$dartFile');
  write(output, 'new ${p.basenameWithoutExtension(dartFile)}');
  return (exitCode: 0, output: '');
}

Future<({int exit, String text, Map<String, dynamic>? json})> bk(
  String command,
  List<String> args, {
  bool json = true,
  String platform = plat,
}) async {
  final buffer = StringBuffer();
  final previous = Directory.current;
  Directory.current = ws;
  try {
    final result =
        await ToolRunner(
          tool: buildkitTool,
          executors: {
            ...createBuildkitExecutors(),
            'skill-build-binaries': SkillBuildBinariesExecutor(
              all: false,
              out: buffer,
              buildkit: fakeBuildkit,
              compileSelf: fakeSelf,
              progress: StringBuffer(),
              platform: platform,
              generatorVersionOf: (_) => generatorAnswer,
              sdkVersions: fakeSdk,
            ),
            'skill-build-all-binaries': SkillBuildBinariesExecutor(
              all: true,
              out: buffer,
              buildkit: fakeBuildkit,
              compileSelf: fakeSelf,
              progress: StringBuffer(),
              platform: platform,
              sdkVersions: fakeSdk,
            ),
            'skill-build-core-binaries': SkillBuildBinariesExecutor(
              all: false,
              core: true,
              out: buffer,
              buildkit: fakeBuildkit,
              compileSelf: fakeSelf,
              progress: StringBuffer(),
              platform: platform,
              sdkVersions: fakeSdk,
            ),
            'skill-push-binaries': SkillPushBinariesExecutor(
              out: buffer,
              gitEnvironment: env,
            ),
          },
          output: StringBuffer(),
        ).run([
          '-R',
          ws,
          ':$command',
          if (json) '--json',
          '--binaries',
          bin,
          ...args,
        ]);
    final text = '$buffer';
    Map<String, dynamic>? doc;
    if (json) {
      final start = text.indexOf('{');
      doc = start < 0
          ? null
          : jsonDecode(text.substring(start)) as Map<String, dynamic>;
    }
    return (exit: result.exitCode, text: text, json: doc);
  } finally {
    Directory.current = previous;
  }
}

List<Map<String, dynamic>> messages(Map<String, dynamic>? json, String code) =>
    [
      for (final m in (json!['messages'] as List).cast<Map<String, dynamic>>())
        if (m['code'] == code) m,
    ];

Map<String, List<String>> doneOf(Map<String, dynamic>? json) => {
  for (final d in (json!['done'] as List).cast<Map>())
    d['repository'] as String: [for (final a in d['actions'] as List) '$a'],
};

List<String> codes(Map<String, dynamic>? json) => [
  for (final m in (json!['messages'] as List).cast<Map>()) m['code'] as String,
];

String tom(String f) => p.join(bin, 'tom', plat, f);
String allDir(String f) => p.join(bin, 'all', plat, f);

void main() {
  setUp(() {
    base = Directory(
      Directory.systemTemp.createTempSync('bk_bin_').resolveSymbolicLinksSync(),
    );
    ws = p.join(base.path, 'ws');
    bin = p.join(ws, 'tom_binaries');
    final config = File(p.join(base.path, 'gitconfig'))
      ..writeAsStringSync(
        '[user]\n\tname = t\n\temail = t@t\n[init]\n\tdefaultBranch = main\n',
      );
    env
      ..clear()
      ..addAll({'GIT_CONFIG_GLOBAL': config.path, 'GIT_CONFIG_NOSYSTEM': '1'});
    calls.clear();
    callEnvironments.clear();
    callDirs.clear();
    pubgetOutput = 'ok';
    onBuild = null;
    generatorAnswer = '?';
    selfBuilt.clear();
    skip = {};
    failStep = -1;
    staleCheck = false;
    sdkAnswer = (dart: '3.14.3', flutter: '3.50.3');
    sdkAsked = 0;
    workspace();
  });
  tearDown(() => base.deleteSync(recursive: true));

  test('BK-BIN-1: the set is the sum of both declarations; an entry in both '
      'is one, declared in both [2026-11-25]', () {
    final set = ReleaseSet.load(ws);
    expect(set.problems, isEmpty);
    final byName = {for (final b in set.binaries) b.name: b};
    expect(
      byName.keys,
      containsAll([
        'buildkit',
        'findproject',
        'testkit',
        'reflectiongenerator',
        'd4rtgen',
        'tom_office_host',
        'tomspecs',
        'pdfium',
        'suite',
      ]),
    );
    expect(
      byName.keys,
      isNot(contains('testkit_debug')),
      reason: 'release: false',
    );
    expect(
      byName.keys,
      isNot(contains('fixture_tool')),
      reason: 'test/ fixtures are no projects',
    );
    expect(byName['buildkit']!.declaredIn, [
      'tools/tom_build_kit/buildkit.yaml',
      'buildkit_master.yaml',
    ]);
    expect(byName['buildkit']!.selfBuilt, isTrue);
    expect(byName['buildkit']!.shortNames.single.name, 'bk');
    expect(byName['d4rtgen']!.declaredIn, ['buildkit_master.yaml']);
    expect(byName['d4rtgen']!.project, 'gen/tom_d4rt_generator');
    expect(
      byName['testkit']!.project,
      'tools/tom_test_kit',
      reason: 'a project named by its path',
    );
    expect(byName['tomspecs']!.kind, ReleaseKind.external);
    expect(byName['pdfium']!.kind, ReleaseKind.bundled);
    expect(byName['suite']!.shortNames.single.target, 'suite/bin/st');
    expect(
      set.forPlatform('linux-x64').map((b) => b.name),
      isNot(contains('tom_office_host')),
    );
  });

  test(
    'BK-BIN-2: an entry naming no project, or saying nothing of how it is '
    'built, is a problem; --list shows it, the build refuses [2026-11-25]',
    () async {
      File(p.join(ws, 'buildkit_master.yaml')).writeAsStringSync(
        '${File(p.join(ws, 'buildkit_master.yaml')).readAsStringSync()}'
        '  - name: ghost\n    project: tom_nowhere\n  - name: lonely\n',
      );
      final set = ReleaseSet.load(ws);
      expect(set.problems, hasLength(2));
      binaries();
      var r = await bk('skill-build-binaries', ['--list'], json: false);
      expect(r.exit, 2);
      expect(r.text, contains('no project tom_nowhere'));
      r = await bk('skill-build-binaries', []);
      expect(r.exit, 2);
      expect(codes(r.json), ['bin-set']);
      expect(calls, isEmpty);
    },
  );

  test('BK-BIN-3: --list prints every entry with where it is declared '
      '[2026-11-25]', () async {
    binaries();
    final r = await bk('skill-build-binaries', ['--list']);
    expect(r.exit, 0, reason: r.text);
    final list = {
      for (final b in (r.json!['binaries'] as List).cast<Map>()) b['name']: b,
    };
    expect(list['buildkit']!['declaredIn'], [
      'tools/tom_build_kit/buildkit.yaml',
      'buildkit_master.yaml',
    ]);
    expect(list['tomspecs']!['builtBy'], 'the extension');
    final text = await bk('skill-build-binaries', ['--list'], json: false);
    expect(text.text, contains('compiled by tools/tom_build_kit (swapped in)'));
    expect(text.text, contains('short: bk (hard link on Windows)'));
  });

  test(
    'BK-BIN-4: :skill-build-binaries: the generators first, then only the '
    'release projects; release files into tom/<platform>/, the rest stays '
    'in the ignored all/; git status shows only release files [2026-11-25]',
    () async {
      binaries();
      // Untracked, from before the run: left where it is.
      write(tom('legacy_tool'), 'legacy');
      File(tom('legacy_tool')).setLastModifiedSync(DateTime(2026, 1, 1));
      final r = await bk('skill-build-binaries', []);
      expect(r.exit, 0, reason: r.text);
      expect(File(tom('legacy_tool')).existsSync(), isTrue);
      expect(
        File(allDir('testkit_debug.buildkit.json')).existsSync(),
        isTrue,
        reason: 'its stamp goes with it',
      );
      expect(calls.first, [
        '-p',
        'tom_d4rt_generator',
        '-p',
        'tom_reflection_generator',
        ':versioner',
        ':pubget',
        ':compiler',
      ]);
      expect(calls[1], [
        '-p',
        'tom_office_host',
        '-p',
        'tom_test_kit',
        ...binBuildCommands,
      ]);
      expect(File(tom('testkit')).readAsStringSync(), 'new testkit');
      expect(
        File(tom('testkit.buildkit.json')).existsSync(),
        isTrue,
        reason: 'its stamp moves with it',
      );
      expect(File(tom('d4rtgen')).readAsStringSync(), 'new d4rtgen');
      expect(File(tom('reflectiongenerator')).existsSync(), isTrue);
      expect(
        File(tom('libtom_office_host_lok.dylib')).existsSync(),
        isTrue,
        reason: 'an entry\'s other files',
      );
      expect(File(tom('testkit_debug')).existsSync(), isFalse);
      expect(
        File(allDir('testkit_debug')).existsSync(),
        isTrue,
        reason: 'the non-release binary stays in all/',
      );
      expect(selfBuilt, [
        'tom_build_kit:bin/buildkit.dart',
        'tom_build_kit:bin/findproject.dart',
      ]);
      expect(calls[2], [
        '-p',
        'tom_build_kit',
        ':versioner',
        ':pubget',
      ], reason: 'buildkit gets its version stamp before it is compiled');
      expect(
        r.json!['summary']['repositories'],
        6,
        reason: 'the compiled release binaries',
      );
      expect(File(tom('buildkit')).readAsStringSync(), 'new buildkit');
      expect(
        File(tom('buildkit.old')).readAsStringSync(),
        'old buildkit',
        reason: 'set aside, not overwritten',
      );
      expect(Link(tom('bk')).targetSync(), 'buildkit');
      expect(Link(tom('tk')).targetSync(), 'testkit');
      final status = '${git(bin, ['status', '--porcelain', '-uall']).stdout}'
          .split('\n')
          .where((l) => l.isNotEmpty)
          .map((l) => l.substring(3))
          .toSet();
      expect(
        status.every((f) => f.startsWith('tom/$plat/')),
        isTrue,
        reason: '$status',
      );
      expect(
        status,
        containsAll([
          'tom/$plat/testkit',
          'tom/$plat/buildkit',
          'tom/$plat/bk',
          'tom/$plat/d4rtgen',
        ]),
      );
      expect(status, isNot(contains('tom/$plat/testkit_debug')));
      expect(
        status,
        isNot(contains('tom/$plat/buildkit.old')),
        reason: 'ignored',
      );
      expect(codes(r.json), ['bin-not-built']);
      final notBuilt =
          (r.json!['messages'] as List).single['evidence']['binaries'] as List;
      expect(
        notBuilt,
        containsAll([
          'tomspecs: built by the extension (missing on $plat)',
          'pdfium: bundled',
          'suite: built by another tool (missing on $plat)',
        ]),
      );
    },
  );

  test('BK-BIN-5: the next run deletes the .old files [2026-11-25]', () async {
    binaries();
    await bk('skill-build-binaries', []);
    expect(File(tom('buildkit.old')).existsSync(), isTrue);
    final r = await bk('skill-build-binaries', []);
    expect(r.exit, 0, reason: r.text);
    expect(
      File(tom('testkit.old')).existsSync(),
      isFalse,
      reason: 'only buildkit\'s own binaries are swapped',
    );
    expect(
      File(tom('buildkit.old')).readAsStringSync(),
      'new buildkit',
      reason: 'the previous run\'s old one is gone',
    );
  });

  test('BK-BIN-6: the self-swap replaces a RUNNING executable; the running '
      'process goes on; the next run deletes what was set aside [2026-11-25]', () async {
    final dir = p.join(base.path, 'swap');
    Directory(dir).createSync();
    final target = p.join(dir, Platform.isWindows ? 'tool.exe' : 'tool');
    final Process running;
    if (Platform.isWindows) {
      // A copy of the Dart VM, running: Windows refuses to overwrite or
      // delete a running executable, but lets it be renamed.
      File(Platform.resolvedExecutable).copySync(target);
      final script = p.join(dir, 'sleep.dart');
      write(
        script,
        'import "dart:io"; void main() => sleep(const Duration(seconds: 20));',
      );
      running = await Process.start(target, [script]);
    } else {
      write(target, '#!/bin/sh\nsleep 20\n');
      Process.runSync('chmod', ['+x', target]);
      running = await Process.start(target, const []);
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    write('$target.new', 'replacement');
    binSwapIn('$target.new', target);
    expect(File(target).readAsStringSync(), 'replacement');
    expect(File('$target.old').existsSync(), isTrue);
    expect(File('$target.new').existsSync(), isFalse);
    // Set aside a second time while the first is still in use.
    write('$target.new', 'second');
    binSwapIn('$target.new', target);
    expect(File(target).readAsStringSync(), 'second');
    running.kill();
    await running.exitCode;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(binDeleteOld(dir), greaterThanOrEqualTo(1));
    expect(
      Directory(dir).listSync().map((f) => p.basename(f.path)).where(binIsOld),
      isEmpty,
    );
    expect(binIsOld('buildkit.exe.old'), isTrue);
    expect(binIsOld('buildkit.exe.old.1732'), isTrue);
    expect(binIsOld('buildkit.exe'), isFalse);
  });

  test(
    'BK-BIN-7: :skill-build-all-binaries builds every project; only release '
    'binaries reach tom/, the others are in the ignored all/ [2026-11-25]',
    () async {
      binaries();
      final r = await bk('skill-build-all-binaries', []);
      expect(r.exit, 0, reason: r.text);
      expect(calls[1], [':versioner'], reason: 'the version stamps');
      expect(
        calls[2],
        binFullBuildAfterPubget(asCommitted: false),
        reason:
            'no -p: every project; no project of the fixture needs '
            'pub get (none has a pubspec.yaml)',
      );
      expect(File(allDir('other_tool')).existsSync(), isTrue);
      expect(File(tom('other_tool')).existsSync(), isFalse);
      expect(
        Process.runSync('git', [
          'check-ignore',
          '-q',
          'all/$plat/other_tool',
        ], workingDirectory: bin).exitCode,
        0,
      );
      final status = out(bin, ['status', '--porcelain', '-uall']);
      expect(status, isNot(contains('all/')));
      expect(status, isNot(contains('other_tool')));
      final done = {
        for (final d in (r.json!['done'] as List).cast<Map>())
          d['repository']: d['actions'],
      };
      expect(
        done['all/$plat']!.single,
        contains('other binaries (no release binary; ignored by git)'),
      );
    },
  );

  test('BK-BIN-8: refused without an ignored all/ and without a clone; '
      'nothing is built [2026-11-25]', () async {
    var r = await bk('skill-build-binaries', []);
    expect(r.exit, 2);
    expect(codes(r.json), ['bin-no-clone']);
    binaries(ignoreAll: false);
    r = await bk('skill-build-all-binaries', []);
    expect(r.exit, 2);
    expect(codes(r.json), ['bin-not-ignored']);
    expect(calls, isEmpty);
  });

  test('BK-BIN-9: a failing step and a release binary not written: exit 1, '
      'the rest in place [2026-11-25]', () async {
    binaries();
    skip = {'d4rtgen', 'testkit'};
    failStep = 1;
    final r = await bk('skill-build-binaries', []);
    expect(r.exit, 1, reason: r.text);
    expect(codes(r.json), containsAll(['bin-build-failed', 'bin-missing']));
    expect(
      messages(r.json, 'bin-missing').single['finding'],
      startsWith('d4rtgen (gen/tom_d4rt_generator) was not written'),
    );
    expect(
      File(tom('testkit')).readAsStringSync(),
      'old testkit',
      reason: 'kept: not built this time, still there',
    );
    expect(doneOf(r.json)['tom/$plat/testkit'], [
      'up to date (tools/tom_test_kit: its :compiler had nothing to do)',
    ]);
    expect(File(tom('reflectiongenerator')).existsSync(), isTrue);
  });

  test('BK-BIN-10: on Windows the binaries are .exe and a short name is a Git '
      'Bash script and a .cmd [2026-11-25]', () async {
    binaries();
    outputs['tom_test_kit'] = ['testkit.exe', 'testkit_debug.exe'];
    try {
      final win = p.join(bin, 'tom', 'win32-x64');
      Directory(win).createSync(recursive: true);
      Future<BinStepResult> winBuildkit(
        List<String> args, {
        required Map<String, String> environment,
        required String workingDirectory,
      }) async {
        final dir = p.join(environment['TOM_BINARY_PATH']!, 'win32-x64');
        for (final f in [
          'd4rtgen.exe',
          'reflectiongenerator.exe',
          'testkit.exe',
        ]) {
          write(p.join(dir, f), 'new $f');
        }
        return (exitCode: 0, output: '');
      }

      final run = SkillBinariesBuild(
        set: ReleaseSet.load(ws),
        binaries: bin,
        all: false,
        platform: 'win32-x64',
        buildkit: winBuildkit,
        compileSelf: fakeSelf,
        progress: StringBuffer(),
      );
      await run.run();
      expect(File(p.join(win, 'testkit.exe')).existsSync(), isTrue);
      expect(
        File(p.join(win, 'buildkit.exe')).readAsStringSync(),
        'new buildkit',
      );
      expect(
        File(p.join(win, 'tk')).readAsStringSync(),
        contains('exec "\$(dirname "\$0")/testkit.exe" "\$@"'),
      );
      expect(
        File(p.join(win, 'tk.cmd')).readAsStringSync(),
        '@"%~dp0testkit.exe" %*\r\n',
      );
      expect(
        File(p.join(win, 'bk.cmd')).readAsStringSync(),
        '@"%~dp0buildkit.exe" %*\r\n',
      );
    } finally {
      outputs['tom_test_kit'] = ['testkit', 'testkit_debug'];
    }
  });

  test('BK-BIN-11: :skill-push-binaries commits by platform, rebases onto the '
      'other platforms, this build wins a path both changed; never forced; '
      'an unrelated history is refused [2026-11-25]', () async {
    binaries();
    final other = p.join(base.path, 'other');
    git(base.path, ['clone', '-q', p.join(base.path, 'bin.git'), other]);
    write(p.join(other, 'tom', 'linux-x64', 'testkit'), 'linux build');
    write(p.join(other, 'tom', plat, 'testkit'), 'mac built elsewhere');
    git(other, ['add', '-A']);
    git(other, ['commit', '-qm', 'linux']);
    git(other, ['push', '-q', 'origin', 'main']);

    write(tom('testkit'), 'mac built here');
    var r = await bk('skill-push-binaries', ['-n']);
    expect(r.json!['push']['outcome'], 'would push');
    r = await bk('skill-push-binaries', []);
    expect(r.exit, 0, reason: r.text);
    expect(r.json!['push']['outcome'], 'pushed');
    final remote = p.join(base.path, 'bin.git');
    expect(
      out(base.path, ['--git-dir', remote, 'log', '-1', '--format=%s', 'main']),
      matches(
        RegExp(
          r'^chore: refresh binaries \(darwin-arm64\) at \d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$',
        ),
      ),
    );
    expect(
      out(base.path, ['--git-dir', remote, 'show', 'main:tom/$plat/testkit']),
      'mac built here',
    );
    expect(
      out(base.path, [
        '--git-dir',
        remote,
        'show',
        'main:tom/linux-x64/testkit',
      ]),
      'linux build',
    );

    r = await bk('skill-push-binaries', []);
    expect(r.json!['push']['outcome'], 'no-op');

    final fresh = p.join(base.path, 'fresh');
    git(base.path, ['init', '-q', '-b', 'main', fresh]);
    write(p.join(fresh, 'x'), 'x');
    git(fresh, ['add', '-A']);
    git(fresh, ['commit', '-qm', 'new history']);
    git(fresh, ['push', '-q', '--force', remote, 'main']);
    write(tom('testkit'), 'again');
    r = await bk('skill-push-binaries', []);
    expect(r.exit, 1);
    expect(codes(r.json), ['bin-unrelated']);
    expect(
      out(base.path, ['--git-dir', remote, 'log', '--format=%s', 'main']),
      'new history',
    );
  });

  test('BK-BIN-12: -n plans and changes nothing; the help pages; every '
      'message a topic [2026-11-25]', () async {
    binaries();
    final r = await bk('skill-build-binaries', ['-n'], json: false);
    expect(r.exit, 0, reason: r.text);
    expect(calls, isEmpty);
    expect(
      r.text,
      contains(
        'buildkit -p tom_d4rt_generator -p tom_reflection_generator :versioner :pubget :compiler',
      ),
    );
    expect(r.text, contains('dart compile exe bin/buildkit.dart'));
    expect(File(tom('buildkit')).readAsStringSync(), 'old buildkit');
    for (final c in [
      skillbuildbinariesCommand,
      skillbuildallbinariesCommand,
      skillpushbinariesCommand,
    ]) {
      final help = HelpGenerator.generateCommandHelp(c, tool: buildkitTool);
      for (final o in c.options) {
        expect(help, contains('--${o.name}'));
      }
      expect(help, contains('**Exit Codes**'));
    }
    final topics = buildkitTool.helpTopics.map((t) => t.name).toList();
    for (final d in binAllMessages.definitions) {
      expect(topics.where((t) => t == d.code), hasLength(1), reason: d.code);
    }
  });

  test('BK-BIN-13: the release projects leave out a feature worktree '
      '(<clone>@<branch>) and hidden folders [2026-12-02]', () {
    final root = Directory(
      Directory.systemTemp
          .createTempSync('bk_bin13_')
          .resolveSymbolicLinksSync(),
    );
    addTearDown(() => root.deleteSync(recursive: true));
    for (final rel in ['app', 'app@feature-x', '.hidden/tool']) {
      File(p.join(root.path, rel, 'buildkit.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('compiler: {}\n');
    }
    expect(releaseProjects(root.path), [p.join(root.path, 'app')]);
  });

  test('BK-BIN-14: the build tells its buildkit subprocess to move the '
      'generator locks (binstamps2) [2026-12-10]', () async {
    binaries();
    final r = await bk('skill-build-binaries', []);
    expect(r.exit, 0, reason: r.text);
    expect(callEnvironments, isNotEmpty);
    for (final e in callEnvironments) {
      expect(e[generatorLockEnv], '1');
    }
  });

  test('BK-BIN-15: what the build wrote (stamps, bridges, locks) is committed '
      'by path; a file changed before the run is held; other files stay '
      '[2026-12-10]', () async {
    binaries();
    final tk = p.join(ws, 'tools', 'tom_test_kit');
    final gen = p.join(ws, 'gen', 'tom_d4rt_generator');
    write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v1');
    write(p.join(tk, 'pubspec.lock'), 'lock 1');
    write(p.join(tk, 'lib', 'other.dart'), 'other 1');
    write(p.join(gen, 'lib', 'src', 'version.versioner.dart'), 'g1');
    write(p.join(ws, '.gitignore'), 'tom_binaries/\n');
    git(ws, ['init', '-q', '-b', 'main']);
    git(ws, ['add', '-A']);
    git(ws, ['commit', '-qm', 'seed']);
    // Another session's change, before the run.
    write(p.join(gen, 'lib', 'src', 'version.versioner.dart'), 'g2 (theirs)');
    onBuild = (args) {
      if (!args.contains('tom_test_kit')) return;
      write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v2');
      write(p.join(tk, 'pubspec.lock'), 'lock 2');
      write(p.join(tk, 'lib', 'src', 'bridges', 'tk_bridges.b.dart'), 'new');
      write(p.join(tk, 'lib', 'other.dart'), 'other 2 (not a build output)');
      write(p.join(gen, 'lib', 'src', 'version.versioner.dart'), 'g3');
    };

    final r = await bk('skill-build-binaries', []);
    expect(r.exit, 0, reason: r.text);

    final committed = out(ws, [
      'show',
      '--name-only',
      '--format=',
      'HEAD',
    ]).split('\n')..sort();
    expect(committed, [
      'tools/tom_test_kit/lib/src/bridges/tk_bridges.b.dart',
      'tools/tom_test_kit/lib/src/version.versioner.dart',
      'tools/tom_test_kit/pubspec.lock',
    ]);
    expect(out(ws, ['log', '-1', '--format=%s']), contains('binaries build'));
    final status = out(ws, ['status', '--porcelain']);
    expect(status, contains('tools/tom_test_kit/lib/other.dart'));
    expect(
      status,
      contains('gen/tom_d4rt_generator/lib/src/version.versioner.dart'),
    );
    final held = messages(r.json, 'bin-held');
    expect(held, hasLength(1));
    expect(
      '$held',
      contains('gen/tom_d4rt_generator/lib/src/version.versioner.dart'),
    );
    expect(
      doneOf(r.json)[p.basename(ws)],
      contains('committed 3 file(s) the build wrote'),
    );
  });

  test(
    'BK-BIN-16: a consumer whose generator lock is not on the installed '
    'generator after the build is reported, not regenerated [2026-12-10]',
    () async {
      binaries();
      final tk = p.join(ws, 'tools', 'tom_test_kit');
      File(p.join(tk, 'buildkit.yaml')).writeAsStringSync(
        '${File(p.join(tk, 'buildkit.yaml')).readAsStringSync()}'
        'd4rtgen:\n  name: tk\n',
      );
      write(
        p.join(tk, 'pubspec.yaml'),
        'name: tom_test_kit\ndev_dependencies:\n  tom_d4rt_generator: "<1.73.0"\n',
      );
      write(
        p.join(tk, 'pubspec.lock'),
        'packages:\n  tom_d4rt_generator:\n    source: hosted\n    version: "1.72.1"\n',
      );
      generatorAnswer = 'D4rt Bridge Generator 1.77.0+42.abc (now) [Dart 3]';

      final r = await bk('skill-build-binaries', []);

      final warning = messages(r.json, 'bin-not-regenerated');
      expect(warning, hasLength(1), reason: r.text);
      expect('$warning', contains('tools/tom_test_kit: locks 1.72.1'));
      expect('$warning', contains('<1.73.0'));
      expect('$warning', contains('1.77.0'));

      // On the installed generator: nothing to report.
      write(
        p.join(tk, 'pubspec.lock'),
        'packages:\n  tom_d4rt_generator:\n    source: hosted\n    version: "1.77.0"\n',
      );
      final again = await bk('skill-build-binaries', []);
      expect(messages(again.json, 'bin-not-regenerated'), isEmpty);
    },
  );

  test('BK-BIN-17: a consumer whose lock was changed before the run keeps its '
      'regenerated bridges uncommitted too: lock and bridges stay one pair '
      '[2026-12-10]', () async {
    binaries();
    final tk = p.join(ws, 'tools', 'tom_test_kit');
    write(p.join(tk, 'pubspec.yaml'), 'name: tom_test_kit\n');
    write(p.join(tk, 'pubspec.lock'), 'lock 1');
    write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v1');
    write(p.join(ws, '.gitignore'), 'tom_binaries/\n');
    git(ws, ['init', '-q', '-b', 'main']);
    git(ws, ['add', '-A']);
    git(ws, ['commit', '-qm', 'seed']);
    write(p.join(tk, 'pubspec.lock'), 'lock 1 (theirs)');
    onBuild = (args) {
      if (!args.contains('tom_test_kit')) return;
      write(p.join(tk, 'pubspec.lock'), 'lock 2');
      write(p.join(tk, 'lib', 'src', 'bridges', 'tk_bridges.b.dart'), 'new');
      write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v2');
    };

    final r = await bk('skill-build-binaries', []);
    expect(r.exit, 0, reason: r.text);

    expect(
      out(ws, ['show', '--name-only', '--format=', 'HEAD']),
      'tools/tom_test_kit/lib/src/version.versioner.dart',
    );
    final held = '${messages(r.json, 'bin-held')}';
    expect(held, contains('tools/tom_test_kit/pubspec.lock'));
    expect(
      held,
      contains('tools/tom_test_kit/lib/src/bridges/tk_bridges.b.dart'),
    );
  });

  /// The workspace as one committed git repository (tom_binaries ignored),
  /// with a version stamp, a tracked lock, a tracked Flutter plugin registrant
  /// and a tracked bridge.
  String committedWorkspace() {
    final tk = p.join(ws, 'tools', 'tom_test_kit');
    write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v1');
    write(p.join(tk, 'pubspec.lock'), 'lock 1');
    write(p.join(tk, 'lib', 'src', 'tk.b.dart'), 'bridges 1');
    write(
      p.join(tk, 'macos', 'Flutter', 'GeneratedPluginRegistrant.swift'),
      'registrant 1',
    );
    write(p.join(ws, '.gitignore'), 'tom_binaries/\n');
    git(ws, ['init', '-q', '-b', 'main']);
    git(ws, ['add', '-A']);
    git(ws, ['commit', '-qm', 'seed']);
    return tk;
  }

  test('BK-BIN-18: --as-committed: no :versioner, no regeneration, the '
      'tracked locks enforced, no lock moves; what the build touched is put '
      'back byte for byte and nothing is committed [2026-12-25]', () async {
    binaries();
    final tk = committedWorkspace();
    // Another session's change, before the run: it keeps its content.
    write(p.join(tk, 'lib', 'other.dart'), 'theirs');
    final head = out(ws, ['rev-parse', 'HEAD']);
    final statusBefore = out(ws, ['status', '--porcelain', '-uall']);
    onBuild = (args) {
      // What a build of a Flutter project writes back, and more.
      write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v2');
      write(p.join(tk, 'pubspec.lock'), 'lock 2');
      write(
        p.join(tk, 'macos', 'Flutter', 'GeneratedPluginRegistrant.swift'),
        'registrant 2',
      );
      write(p.join(tk, 'lib', 'src', 'new_from_build.dart'), 'added');
      write(p.join(tk, 'lib', 'other.dart'), 'overwritten by the build');
    };

    final r = await bk('skill-build-binaries', ['--as-committed']);
    expect(r.exit, 0, reason: r.text);

    expect(out(ws, ['rev-parse', 'HEAD']), head, reason: 'no commit');
    expect(
      out(ws, ['status', '--porcelain', '-uall']),
      isNot(equals(statusBefore)),
      reason: 'the files left differ',
    );
    expect(
      File(p.join(tk, 'lib', 'src', 'version.versioner.dart'))
          .readAsStringSync(),
      'v1',
    );
    expect(File(p.join(tk, 'pubspec.lock')).readAsStringSync(), 'lock 1');
    expect(
      File(p.join(tk, 'macos', 'Flutter', 'GeneratedPluginRegistrant.swift'))
          .readAsStringSync(),
      'registrant 1',
    );
    // A file the build wrote that is no build artefact is left as it is
    // and named: the restore cannot tell it from a session's edit during
    // the same step. Its content from before the run is kept beside.
    expect(
      File(p.join(tk, 'lib', 'other.dart')).readAsStringSync(),
      'overwritten by the build',
    );
    expect(
      File(p.join(tk, 'lib', 'src', 'new_from_build.dart')).existsSync(),
      isTrue,
    );
    final restored = '${messages(r.json, 'bin-restored')}';
    expect(restored, contains('tools/tom_test_kit/pubspec.lock (put back)'));
    final left = messages(r.json, 'bin-left');
    expect('$left', contains('lib/src/new_from_build.dart'));
    expect('$left', contains('lib/other.dart'));
    final saved = Directory(p.join(ws, 'ztmp'))
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith(p.join('lib', 'other.dart')))
        .single;
    expect(saved.readAsStringSync(), 'theirs');
    expect('$left', contains(p.relative(saved.path, from: ws)));
    expect(messages(r.json, 'bin-not-restored'), isEmpty);

    final all = [for (final c in calls) ...c];
    expect(all, isNot(contains(':versioner')));
    expect(all, isNot(contains(':d4rtgen')));
    expect(all, isNot(contains(':reflectiongenerator')));
    expect(calls.first, [
      '-p',
      'tom_d4rt_generator',
      '-p',
      'tom_reflection_generator',
      ...binAsCommittedCommands,
    ]);
    expect(calls[1], [
      '-p',
      'tom_office_host',
      '-p',
      'tom_test_kit',
      ...binAsCommittedCommands,
    ]);
    expect(calls[2], containsAllInOrder(binFreshnessCheck));
    expect(calls, hasLength(3), reason: 'no version-stamp step for buildkit');
    for (final e in callEnvironments) {
      expect(e.containsKey(generatorLockEnv), isFalse);
    }
    expect(selfBuilt, [
      'tom_build_kit:bin/buildkit.dart',
      'tom_build_kit:bin/findproject.dart',
    ]);
    expect(File(tom('testkit')).readAsStringSync(), 'new testkit');
  });

  /// The full build's Dart projects: tom_test_kit compiles, tom_bridged is
  /// checked only (its bridges), tom_plain is a library that neither
  /// compiles nor is checked, and tom_hidden is checked but the navigation
  /// keeps it from the build commands.
  void pubgetWorkspace() {
    for (final d in [
      'tools/tom_test_kit',
      'libs/tom_bridged',
      'libs/tom_plain',
      'hidden/tom_hidden',
    ]) {
      write(p.join(ws, d, 'pubspec.yaml'), 'name: ${p.basename(d)}\n');
    }
    project('tools/tom_test_kit', '''
compiler:
  compiles:
    - files: [bin/testkit.dart]
      commandline: ['dart compile exe \${file} -o \${output}']
  executables:
    testkit: {release: true}
    testkit_debug: {release: false}
''');
    project('libs/tom_bridged', 'd4rtgen:\n  name: bridged\n');
    project('libs/tom_plain', 'project_id: PLAIN\n');
    project('hidden/tom_hidden', 'd4rtgen:\n  name: hidden\n');
    final master = File(p.join(ws, 'buildkit_master.yaml'));
    master.writeAsStringSync(
      '${master.readAsStringSync()}\nnavigation:\n  exclude: [hidden/**]\n',
    );
    // What the traversal reaches of the -p list (not the hidden project).
    pubgetOutput = '>>> libs/tom_bridged\n>>> tools/tom_test_kit\n';
  }

  test('BK-BIN-26: the full build runs :pubget only for the projects that '
      'compile here and those the freshness check reads, the rest of its '
      'commands over every project; a checked project the traversal does '
      'not reach is resolved from its own folder; the plan names how many '
      'were left out [2027-01-01]', () async {
    binaries();
    pubgetWorkspace();
    final r = await bk('skill-build-all-binaries', []);
    expect(r.exit, 0, reason: r.text);
    // The full build's :pubget (the generators and buildkit's own version
    // stamp have theirs, as before): the -p list, then the hidden project
    // from its own folder.
    final first = calls.indexWhere(
      (c) => c.contains(':pubget') && c.contains('tom_test_kit'),
    );
    expect(first, greaterThan(0), reason: '$calls');
    final pubgets = [first, first + 1];
    expect(calls[pubgets[0]], [
      '-p',
      'tom_hidden',
      '-p',
      'tom_bridged',
      '-p',
      'tom_test_kit',
      ':pubget',
    ]);
    expect(callDirs[pubgets[0]], ws);
    expect(calls[pubgets[1]], [':pubget']);
    expect(callDirs[pubgets[1]], p.join(ws, 'hidden', 'tom_hidden'));
    expect(calls[pubgets[0] - 1], [':versioner']);
    expect(calls[pubgets[1] + 1], binFullBuildAfterPubget(asCommitted: false));
    final commands = '${(r.json!['result'] as Map?)?['commands'] ?? r.json}';
    expect(
      commands,
      contains(
        ':pubget for 3 project(s) (1 compile, 2 checked only); 1 left out '
        '(no compile, not checked)',
      ),
    );
    expect(commands, isNot(contains('tom_plain')));
  });

  test('BK-BIN-28: --as-committed: a file another session edits or adds '
      'while the build runs keeps that edit and is named (LEFT); a build '
      'artefact only the build changed is put back [2027-01-02]', () async {
    binaries();
    final tk = committedWorkspace();
    write(p.join(tk, 'lib', 'a.dart'), 'committed');
    git(ws, ['add', 'tools/tom_test_kit/lib/a.dart']);
    git(ws, ['commit', '-qm', 'a']);
    onBuild = (args) {
      // The build's write: a lock.
      write(p.join(tk, 'pubspec.lock'), 'lock 2');
      // Another session, during the run: an edit and a new file.
      write(p.join(tk, 'lib', 'a.dart'), 'edited during the run');
      write(p.join(tk, 'lib', 'new_by_them.dart'), 'theirs');
    };

    final r = await bk('skill-build-binaries', ['--as-committed']);
    expect(r.exit, 0, reason: r.text);

    expect(File(p.join(tk, 'pubspec.lock')).readAsStringSync(), 'lock 1');
    expect(
      File(p.join(tk, 'lib', 'a.dart')).readAsStringSync(),
      'edited during the run',
    );
    expect(
      File(p.join(tk, 'lib', 'new_by_them.dart')).readAsStringSync(),
      'theirs',
    );
    final left = '${messages(r.json, 'bin-left')}';
    expect(left, contains('tools/tom_test_kit/lib/a.dart'));
    expect(left, contains('tools/tom_test_kit/lib/new_by_them.dart'));
    expect(
      '${messages(r.json, 'bin-restored')}',
      contains('tools/tom_test_kit/pubspec.lock (put back)'),
    );
    expect(messages(r.json, 'bin-not-restored'), isEmpty);
  });

  test('BK-BIN-29: the restore decision: a file no build step changed, or '
      'one changed since the step that wrote it, or no build artefact, is '
      'left; a build artefact a step changed and nobody touched since is '
      'restored [2027-01-02]', () {
    expect(
      binRestoreDecision(wrote: false, unchangedSince: false, artefact: true),
      BinRestoreDecision.notByTheBuild,
    );
    expect(
      binRestoreDecision(wrote: true, unchangedSince: false, artefact: true),
      BinRestoreDecision.changedSince,
    );
    expect(
      binRestoreDecision(wrote: true, unchangedSince: true, artefact: false),
      BinRestoreDecision.notAnArtefact,
    );
    expect(
      binRestoreDecision(wrote: true, unchangedSince: true, artefact: true),
      BinRestoreDecision.restore,
    );
  });

  test('BK-BIN-27: --as-committed: the :pubget of the full build enforces '
      'the tracked locks and resolves an untracked one anew, for the '
      'compiled and the checked projects only [2027-01-01]', () async {
    binaries();
    pubgetWorkspace();
    final selection = await binPubgetSelection(ws, platform: plat);
    expect(
      {for (final x in selection.projects) x.name: (x.compiles, x.checked)},
      {
        'tom_hidden': (false, true),
        'tom_bridged': (false, true),
        'tom_test_kit': (true, false),
      },
    );
    expect(selection.leftOut, 1);
    final r = await bk('skill-build-all-binaries', ['--as-committed']);
    expect(r.exit, 0, reason: r.text);
    final pubget = calls.firstWhere(
      (c) => c.contains(':pubget') && c.contains('tom_test_kit'),
    );
    expect(pubget, [
      '-p',
      'tom_hidden',
      '-p',
      'tom_bridged',
      '-p',
      'tom_test_kit',
      ':pubget',
      '--enforce-lockfile',
      '--upgrade-untracked',
    ]);
    expect(calls.where((c) => c.contains(':versioner')), isEmpty);
    expect(calls[calls.indexOf(pubget) + 1], [
      ':pubget',
      '--enforce-lockfile',
      '--upgrade-untracked',
    ]);
    expect(
      calls[calls.indexOf(pubget) + 2],
      binFullBuildAfterPubget(asCommitted: true),
      reason: 'after the hidden project\'s own :pubget',
    );
  });

  test('BK-BIN-19: --as-committed: a stale generated file is reported '
      '(not-current), never rewritten [2026-12-25]', () async {
    binaries();
    final tk = committedWorkspace();
    staleCheck = true;
    final r = await bk('skill-build-all-binaries', ['--as-committed']);
    expect(r.exit, 0, reason: r.text);
    final stale = messages(r.json, 'bin-not-current');
    expect(stale, hasLength(1));
    expect('$stale', contains('bridges NOT CURRENT'));
    // After the build's :pubget, so every locked package is in the pub cache.
    expect(calls[1], binFullBuildAfterPubget(asCommitted: true));
    expect(calls[2], binFreshnessCheck, reason: 'the full build checks all');
    expect(
      File(p.join(tk, 'lib', 'src', 'tk.b.dart')).readAsStringSync(),
      'bridges 1',
    );
    expect(out(ws, ['status', '--porcelain']), isEmpty);
  });

  test('BK-BIN-20: without --as-committed the build is unchanged: '
      ':versioner, regeneration, lock moves and the commit of what it wrote '
      '[2026-12-25]', () async {
    binaries();
    final tk = committedWorkspace();
    onBuild = (args) {
      if (!args.contains('tom_test_kit')) return;
      write(p.join(tk, 'lib', 'src', 'version.versioner.dart'), 'v2');
    };
    final r = await bk('skill-build-binaries', []);
    expect(r.exit, 0, reason: r.text);
    expect(calls[1], [
      '-p',
      'tom_office_host',
      '-p',
      'tom_test_kit',
      ...binBuildCommands,
    ]);
    expect([for (final c in calls) ...c], isNot(contains(':regenerate')));
    expect([
      for (final c in calls) ...c,
    ], isNot(contains('--enforce-lockfile')));
    expect(calls.last, ['-p', 'tom_build_kit', ':versioner', ':pubget']);
    for (final e in callEnvironments) {
      expect(e[generatorLockEnv], '1');
    }
    expect(
      out(ws, ['show', '--name-only', '--format=', 'HEAD']),
      'tools/tom_test_kit/lib/src/version.versioner.dart',
    );
    expect(messages(r.json, 'bin-restored'), isEmpty);
  });

  test('BK-BIN-21: :skill-build-core-binaries builds exactly the core '
      'binaries of the release set, their short names, nothing else '
      '[2026-12-25]', () async {
    binaries();
    final r = await bk('skill-build-core-binaries', []);
    expect(r.exit, 0, reason: r.text);
    expect(calls.first, [
      '-p',
      'tom_d4rt_generator',
      '-p',
      'tom_reflection_generator',
      ':versioner',
      ':pubget',
      ':compiler',
    ]);
    expect(calls[1], ['-p', 'tom_test_kit', ...binBuildCommands]);
    expect([for (final c in calls) ...c], isNot(contains('tom_office_host')));
    expect(selfBuilt, [
      'tom_build_kit:bin/buildkit.dart',
      'tom_build_kit:bin/findproject.dart',
    ]);
    expect(
      r.json!['summary']['repositories'],
      5,
      reason: 'buildkit, findproject, testkit, d4rtgen, reflectiongenerator',
    );
    final done = doneOf(r.json).keys.toSet();
    expect(
      done,
      containsAll([
        'tom/$plat/buildkit',
        'tom/$plat/findproject',
        'tom/$plat/testkit',
        'tom/$plat/d4rtgen',
        'tom/$plat/reflectiongenerator',
      ]),
    );
    expect(done.where((d) => d.contains('tom_office_host')), isEmpty);
    expect(Link(tom('bk')).targetSync(), 'buildkit');
    expect(Link(tom('tk')).targetSync(), 'testkit');
    expect(File(tom('tom_office_host')).existsSync(), isFalse);
    expect(messages(r.json, 'bin-not-built'), isEmpty);
    expect(binCoreBinaries, {
      'buildkit',
      'findproject',
      'wssetup',
      'testkit',
      'issuekit',
      'd4rtgen',
      'reflectiongenerator',
      'astgen',
      'tom_bs',
    });
    // The same --as-committed.
    calls.clear();
    final c = await bk('skill-build-core-binaries', ['--as-committed', '-n']);
    expect(c.exit, 0, reason: c.text);
    expect(c.json!['build']['core'], isTrue);
    expect(c.json!['build']['asCommitted'], isTrue);
    final commands = (c.json!['build']['commands'] as List).cast<String>();
    expect(commands.every((x) => !x.contains(':versioner')), isTrue);
    // 1.115.2: a library's untracked lock is resolved anew (BK-PUBGIT-4).
    expect(
      commands[1],
      contains(':pubget --enforce-lockfile --upgrade-untracked :compiler'),
    );
    expect(commands[2], contains(':regenerate --check'));
  });

  test('BK-BIN-22: :pubget --enforce-lockfile enforces a tracked lock and '
      'resolves an untracked one as always [2026-12-25]', () async {
    final a = p.join(base.path, 'pkg_a');
    final b = p.join(base.path, 'pkg_b');
    write(
      p.join(b, 'pubspec.yaml'),
      'name: pkg_b\nenvironment:\n  sdk: ^3.0.0\n',
    );
    write(
      p.join(a, 'pubspec.yaml'),
      'name: pkg_a\nenvironment:\n  sdk: ^3.0.0\n',
    );
    final first = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: a);
    expect(first.exitCode, 0, reason: '${first.stderr}');
    git(a, ['init', '-q', '-b', 'main']);
    git(a, ['add', '-A']);
    git(a, ['commit', '-qm', 'seed']);
    final lock = File(p.join(a, 'pubspec.lock')).readAsStringSync();
    // A dependency the committed lock does not hold.
    write(
      p.join(a, 'pubspec.yaml'),
      'name: pkg_a\nenvironment:\n  sdk: ^3.0.0\ndependencies:\n'
      '  pkg_b:\n    path: ../pkg_b\n',
    );
    final enforced = await runPubGet(a, 'dart', enforceLockfile: true);
    expect(enforced.exitCode, isNot(0), reason: 'the lock is enforced');
    expect(File(p.join(a, 'pubspec.lock')).readAsStringSync(), lock);
    // Untracked: resolved as always.
    git(a, ['rm', '-q', '--cached', 'pubspec.lock']);
    final plain = await runPubGet(a, 'dart', enforceLockfile: true);
    expect(plain.exitCode, 0);
    expect(
      File(p.join(a, 'pubspec.lock')).readAsStringSync(),
      contains('pkg_b'),
    );
  });

  group('the build baseline', () {
    void baseline(String yaml) {
      final f = File(p.join(ws, 'buildkit_master.yaml'));
      f.writeAsStringSync('${f.readAsStringSync()}\nbuild-baseline:\n$yaml');
    }

    test('BK-BIN-23: a host whose Dart or Flutter differs from the baseline, '
        'in either direction or not there, builds nothing and regenerates '
        'nothing; every build command refuses [2026-12-26]', () async {
      binaries();
      baseline('  dart: 3.14.3\n  flutter: 3.50.3\n');
      for (final (answer, named) in [
        (
          (dart: '3.15.0', flutter: '3.50.3'),
          'Dart 3.15.0, the baseline is 3.14.3',
        ),
        (
          (dart: '3.14.3', flutter: '3.47.9'),
          'Flutter 3.47.9, the baseline is 3.50.3',
        ),
        (
          (dart: '3.14.3', flutter: null),
          'Flutter not found, the baseline is 3.50.3',
        ),
      ]) {
        sdkAnswer = answer;
        for (final cmd in [
          'skill-build-all-binaries',
          'skill-build-binaries',
          'skill-build-core-binaries',
        ]) {
          calls.clear();
          selfBuilt.clear();
          final r = await bk(cmd, []);
          expect(r.exit, 2, reason: '$cmd ${r.text}');
          final m = messages(r.json, 'bin-baseline');
          expect(m, hasLength(1), reason: cmd);
          expect('${m.single['evidence']}', contains(named));
          expect(calls, isEmpty, reason: '$cmd: no step ran (no :d4rtgen)');
          expect(selfBuilt, isEmpty);
        }
      }
    });

    test('BK-BIN-24: on the baseline the build runs; a workspace without a '
        'baseline is not checked [2026-12-26]', () async {
      binaries();
      final master = File(p.join(ws, 'buildkit_master.yaml'));
      final original = master.readAsStringSync();
      baseline('  dart: 3.14.3\n  flutter: 3.50.3\n');
      var r = await bk('skill-build-binaries', []);
      expect(r.exit, 0, reason: r.text);
      expect(messages(r.json, 'bin-baseline'), isEmpty);
      expect(calls, isNotEmpty);
      expect(sdkAsked, 1);
      master.writeAsStringSync(original);
      sdkAsked = 0;
      sdkAnswer = (dart: '1.0.0', flutter: null);
      r = await bk('skill-build-binaries', []);
      expect(r.exit, 0, reason: r.text);
      expect(sdkAsked, 0, reason: 'no baseline: the SDKs are not asked');
    });

    test('BK-BIN-25: the baseline is read from buildkit_master.yaml; one '
        'SDK alone is checked alone [2026-12-26]', () {
      expect(binBuildBaseline(ws), isNull);
      baseline('  flutter: 3.50.3\n');
      expect(binBuildBaseline(ws), (dart: null, flutter: '3.50.3'));
    });
  });
}
