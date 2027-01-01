/// `:package` and `:release` on a fixture workspace. The external programs
/// (vsce, code, dpkg-deb, docker, makeappx, signtool, codesign, ditto,
/// xcrun, gitleaks, gh) are stood in for by a recording runner; git and the
/// shell run for real, the public repositories are local bare ones.
///
/// Test IDs: BK-PKR-1..23.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/executors/package_release_executors.dart';

/// Records every command; runs git and the shell, stands in for the rest.
class _Recorder {
  final commands = <List<String>>[];

  /// What each stand-in saw when it ran (e.g. the binaries vsce found).
  final seen = <String>[];

  /// Exit codes by program, for the stand-ins (default 0).
  final codes = <String, int>{};

  /// What a stand-in prints, by its first two words (`security
  /// find-identity`, `xcrun notarytool`).
  final outputs = <String, String>{};

  Future<int> call(
    List<String> command,
    String dir,
    Map<String, String> env,
    StringSink out,
  ) async {
    commands.add(command);
    final program = command.first;
    final printed = outputs[command.take(2).join(' ')];
    if (printed != null) out.write(printed);
    if (program == 'git' || program == 'sh' || program == 'tar') {
      return defaultCommandRunner(command, dir, env, out);
    }
    switch (program) {
      case 'npx':
        final o = command[command.indexOf('-o') + 1];
        final bins = Directory(p.join(dir, 'bin'));
        seen.add(
          'vsce ${p.basename(o)}: ${bins.existsSync() ? (bins.listSync(recursive: true).whereType<File>().map((f) => p.relative(f.path, from: dir)).toList()..sort()).join(',') : '-'}',
        );
        File(p.join(dir, o))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('vsix');
      case 'gitleaks':
        File(command[command.indexOf('--report-path') + 1])
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('[]');
      case 'docker':
        if (command.contains('dpkg-deb')) {
          final mount = command[command.indexOf('-v') + 1];
          final staging = p.join(
            mount.substring(0, mount.lastIndexOf(':')),
            command[command.length - 2],
          );
          seen.add(
            File(p.join(staging, 'DEBIAN', 'control')).readAsStringSync(),
          );
        }
    }
    return codes[program] ?? 0;
  }

  /// The commands of [program], each joined.
  List<String> of(String program) => [
    for (final c in commands)
      if (c.first == program) c.join(' '),
  ];
}

void main() {
  late Directory root;
  late String ws;
  late String app;
  late String previous;
  late _Recorder recorder;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<String> git(String dir, List<String> args) async {
    final r = await Process.run('git', args, workingDirectory: dir);
    if (r.exitCode != 0) fail('git ${args.join(' ')}: ${r.stderr}');
    return '${r.stdout}'.trim();
  }

  /// A repository at [rel] with its files committed.
  Future<String> repo(String rel, Map<String, String> files) async {
    final dir = p.join(root.path, rel);
    for (final f in files.entries) {
      write(p.join(rel, f.key), f.value);
    }
    await git(dir, ['init', '-q', '-b', 'main']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await git(dir, ['add', '.']);
    await git(dir, ['commit', '-q', '-m', 'init']);
    return dir;
  }

  /// A bare repository at [rel].
  Future<String> bare(String rel) async {
    final dir = p.join(root.path, rel);
    Directory(dir).createSync(recursive: true);
    await git(dir, ['init', '-q', '--bare', '-b', 'main']);
    return dir;
  }

  setUp(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_pkr_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('ws/buildkit_master.yaml', 'navigation: {}\n');
    write(
      'ws/app/package.json',
      '{"name": "demo", "version": "1.4.2", "publisher": "tom"}\n',
    );
    write('ws/app/pubspec.yaml', 'name: app\nversion: 2.1.0+7\n');
    ws = p.join(root.path, 'ws');
    app = p.join(ws, 'app');
    recorder = _Recorder();
    Directory.current = app;
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  void buildkitYaml(String body) =>
      write('ws/app/buildkit.yaml', 'project_id: APP\n$body');
  void masterYaml(String body) => write('ws/buildkit_master.yaml', body);

  Future<(int, String)> buildkit(
    List<String> args, {
    Map<String, String> env = const {},
  }) async {
    final out = StringBuffer();
    exitCode = 0;
    final runOut = StringBuffer();
    final environment = {'HOME': p.join(root.path, 'home'), ...env};
    await createBuildkitRunner(
      output: runOut,
      executors: {
        ...createBuildkitExecutors(),
        packageCommandName: PackageExecutor(
          out: out,
          runner: recorder.call,
          environment: environment,
          now: () => DateTime.utc(2026, 12, 25, 10),
        ),
        releaseCommandName: ReleaseExecutor(
          out: out,
          runner: recorder.call,
          environment: environment,
          now: () => DateTime.utc(2026, 12, 25, 10),
        ),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, '$out$runOut');
  }

  group(':package', () {
    test('BK-PKR-1: vsix runs prepare, then per platform copies the '
        'binaries in, packages and removes them [2026-12-25]', () async {
      write('ws/bins/darwin-arm64/tool', 'mac');
      write('ws/bins/linux-x64/tool', 'linux');
      buildkitYaml('''
package:
  vsix:
    platforms: [darwin-arm64, linux-x64]
    prepare: [echo prepared > prepared.txt]
    binaries:
      - {from: "../bins/{platform}/tool", to: "bin/{platform}/tool"}
''');
      final (code, out) = await buildkit([':package']);
      expect(code, 0, reason: out);
      expect(File(p.join(app, 'prepared.txt')).existsSync(), isTrue);
      expect(recorder.of('npx'), [
        'npx --yes @vscode/vsce package --target darwin-arm64 -o build/vsix/demo-darwin-arm64.vsix',
        'npx --yes @vscode/vsce package --target linux-x64 -o build/vsix/demo-linux-x64.vsix',
      ]);
      expect(recorder.seen, [
        'vsce demo-darwin-arm64.vsix: bin/darwin-arm64/tool',
        'vsce demo-linux-x64.vsix: bin/linux-x64/tool',
      ]);
      expect(File(p.join(app, 'bin/darwin-arm64/tool')).existsSync(), isFalse);
      expect(recorder.of('code'), isEmpty);
    });

    test('BK-PKR-2: --platform narrows the VSIX; --reinstall-for-testing '
        'writes the marker, then installs it [2026-12-25]', () async {
      buildkitYaml('''
package:
  vsix:
    platforms: [darwin-arm64, linux-x64]
    reinstall-marker: ~/.marker
''');
      final (code, out) = await buildkit([
        ':package',
        '--platform',
        'linux-x64',
        '--reinstall-for-testing',
      ]);
      expect(code, 0, reason: out);
      expect(recorder.of('npx'), hasLength(1));
      expect(
        File(p.join(root.path, 'home', '.marker')).readAsStringSync(),
        '${DateTime.utc(2026, 12, 25, 10).millisecondsSinceEpoch ~/ 1000}\n',
      );
      expect(recorder.of('code'), [
        'code --install-extension build/vsix/demo-linux-x64.vsix --force',
      ]);
      final (bad, badOut) = await buildkit([
        ':package',
        '--platform',
        'win32-x64',
      ]);
      expect(bad, 1);
      expect(badOut, contains('not win32-x64'));
    });

    test('BK-PKR-3: deb writes DEBIAN/control and the files per '
        'architecture and builds in the container [2026-12-25]', () async {
      write('ws/app/build/linux/amd64/bundle/app', 'binary');
      write('ws/app/build/linux/arm64/bundle/app', 'binary');
      buildkitYaml('''
package:
  deb:
    name: tom-demo
    maintainer: Tom <tom@example.com>
    description: A demo.
    architectures: [amd64, arm64]
    depends: [libsecret-1-0]
    files:
      - {from: "build/linux/{arch}/bundle", to: "/opt/tom-demo"}
    container: ubuntu:24.04
''');
      final dpkg = await Process.run('which', ['dpkg-deb']);
      final (code, out) = await buildkit([':package', '--only', 'deb']);
      expect(code, 0, reason: out);
      final built = dpkg.exitCode == 0
          ? recorder.of('dpkg-deb')
          : recorder.of('docker');
      expect(built, hasLength(2));
      expect(
        File(p.join(app, 'build/deb/tom-demo_2.1.0_arm64/opt/tom-demo/app'))
            .existsSync(),
        isTrue,
      );
      expect(
        File(p.join(app, 'build/deb/tom-demo_2.1.0_amd64/DEBIAN/control'))
            .readAsStringSync(),
        'Package: tom-demo\nVersion: 2.1.0\nSection: utils\n'
        'Priority: optional\nArchitecture: amd64\n'
        'Maintainer: Tom <tom@example.com>\nDepends: libsecret-1-0\n'
        'Description: A demo.\n',
      );
    });

    test('BK-PKR-4: msix writes its manifest and packs; --sign needs the '
        'password and never prints it [2026-12-25]', () async {
      write('ws/app/build/windows/runner/demo.exe', 'exe');
      buildkitYaml('''
package:
  msix:
    identity: Tom.Demo
    publisher: CN=Tom
    display-name: Tom Demo
    executable: demo.exe
    files: [{from: build/windows/runner/demo.exe, to: demo.exe}]
    certificate: signing.pfx
''');
      final (refused, refusedOut) = await buildkit([':package', '--sign']);
      expect(refused, 1);
      expect(refusedOut, contains('TOM_MSIX_CERT_PASSWORD'));
      final (code, out) = await buildkit(
        [':package', '--sign'],
        env: {'TOM_MSIX_CERT_PASSWORD': 's3cret'},
      );
      expect(code, 0, reason: out);
      final manifest = File(p.join(app, 'build/msix/staging/AppxManifest.xml'))
          .readAsStringSync();
      expect(manifest, contains('Name="Tom.Demo"'));
      expect(manifest, contains('Version="2.1.0.0"'));
      expect(manifest, contains('Executable="demo.exe"'));
      expect(
        File(p.join(app, 'build/msix/staging/demo.exe')).existsSync(),
        isTrue,
      );
      expect(
        recorder.of('makeappx').single,
        contains('Tom.Demo_2.1.0.0_x64.msix'),
      );
      expect(recorder.of('signtool').single, contains('/p s3cret'));
      expect(out, isNot(contains('s3cret')));
    });

    /// A Mach-O file's first bytes (64-bit, little-endian).
    const machO = [0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0x00, 0x00, 0x01];

    /// A Demo.app with a main executable, a framework (its `Current`
    /// version a link) holding a helper app, a plain resource and a Java
    /// class file (`0xcafebabe` like a universal binary); returns the app.
    String macApp() {
      final a = p.join(app, 'build/Demo.app/Contents');
      void bytes(String rel, List<int> b) => (File(
        p.join(a, rel),
      )..parent.createSync(recursive: true)).writeAsBytesSync(b);
      write(
        'ws/app/build/Demo.app/Contents/Info.plist',
        '<plist><dict><key>CFBundleExecutable</key>\n'
            '<string>Demo</string></dict></plist>',
      );
      bytes('MacOS/Demo', machO);
      bytes('Frameworks/Lib.framework/Versions/A/Lib', machO);
      bytes(
        'Frameworks/Lib.framework/Versions/A/Resources/Helper.app/Contents/MacOS/Helper',
        machO,
      );
      Link(p.join(a, 'Frameworks/Lib.framework/Versions/Current'))
          .createSync('A');
      bytes('Resources/data.bin', [1, 2, 3, 4, 5, 6, 7, 8, 9]);
      bytes('Resources/Old.class', [0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 52]);
      return p.join(app, 'build/Demo.app');
    }

    const accepted =
        'Conducting pre-submission checks...\n'
        '{"id":"sub-1","status":"Accepted","message":"ok"}\n';
    const keychain =
        '  1) AAAA "Apple Development: Tom (X9)"\n'
        '  2) BBBB "Developer ID Application: Tom (T1)"\n'
        '  3) CCCC "Developer ID Application: Other (T2)"\n'
        '     3 valid identities found\n';

    /// The commands run, each shortened to its program (two words for
    /// xcrun, codesign's last argument relative to the app).
    List<String> steps(String demo) => [
      for (final c in recorder.commands)
        switch (c.first) {
          'xcrun' => '${c[0]} ${c[1]} ${c[2]}',
          'codesign' when c.contains('--verify') => 'codesign --verify',
          'codesign' => 'codesign ${p.relative(c.last, from: p.dirname(demo))}',
          _ => c.first,
        },
    ];

    test('BK-PKR-5: macos --sign signs inside out (every Mach-O file but '
        'the main executable, the nested bundles deepest first, then the '
        'app with its entitlements), verifies, notarises, staples, assesses '
        'and zips; without --sign only zips [2026-12-25]', () async {
      final demo = macApp();
      buildkitYaml('''
package:
  macos:
    app: build/Demo.app
    identity: "Developer ID Application: Tom (T1)"
    entitlements: macos/Release.entitlements
    notarize-profile: tom-notary
''');
      expect((await buildkit([':package'])).$1, 0);
      expect(recorder.commands.map((c) => c.first), ['ditto']);
      recorder.commands.clear();
      recorder.outputs['xcrun notarytool'] = accepted;
      final (code, out) = await buildkit([':package', '--sign']);
      expect(code, 0, reason: out);
      expect(steps(demo), [
        'codesign Demo.app/Contents/Frameworks/Lib.framework/Versions/A/Lib',
        'codesign Demo.app/Contents/Frameworks/Lib.framework/Versions/A/Resources/Helper.app/Contents/MacOS/Helper',
        'codesign Demo.app/Contents/Frameworks/Lib.framework/Versions/A/Resources/Helper.app',
        'codesign Demo.app/Contents/Frameworks/Lib.framework',
        'codesign Demo.app',
        'codesign --verify',
        'ditto',
        'xcrun notarytool submit',
        'xcrun stapler staple',
        'spctl',
        'ditto',
      ]);
      final signs = recorder.of('codesign');
      expect(signs.where((c) => c.contains('--deep')), hasLength(1));
      expect(signs.last, contains('--verify --deep --strict'));
      for (final c in signs.take(5)) {
        expect(c, contains('--timestamp --options runtime'));
        expect(c, contains('--sign Developer ID Application: Tom (T1)'));
      }
      expect(
        signs.where((c) => c.contains('--entitlements')).single,
        endsWith(
          'macos/Release.entitlements --sign '
          'Developer ID Application: Tom (T1) $demo',
        ),
      );
      expect(
        recorder.of('xcrun').first,
        contains('--keychain-profile tom-notary --wait --output-format json'),
      );
      expect(recorder.of('spctl').single, contains('--assess --type execute'));
      expect(out, contains('written: ${p.join(app, 'build/macos/Demo.zip')}'));
    });

    test('BK-PKR-20: the identity is the team\'s Developer ID Application '
        'identity in the keychain (--team); --identity names one instead; '
        '--output writes the zip there [2027-01-01]', () async {
      macApp();
      buildkitYaml('package:\n  macos:\n    app: build/Demo.app\n');
      recorder.outputs['security find-identity'] = keychain;
      var (code, out) = await buildkit([
        ':package',
        '--sign',
        '--team',
        'T1',
        '--output',
        'release/1.2.0/Demo.zip',
      ]);
      expect(code, 0, reason: out);
      expect(
        recorder.of('security').single,
        'security find-identity -v -p codesigning',
      );
      expect(out, contains('signing with: Developer ID Application: Tom (T1)'));
      expect(recorder.of('xcrun'), isEmpty, reason: 'no notarize-profile');
      expect(
        recorder.of('ditto').last,
        endsWith(p.join(app, 'release/1.2.0/Demo.zip')),
      );
      expect(Directory(p.join(app, 'release/1.2.0')).existsSync(), isTrue);
      recorder.commands.clear();
      (code, out) = await buildkit([
        ':package',
        '--sign',
        '--team',
        'T1',
        '--identity',
        'Developer ID Application: Chosen (C1)',
      ]);
      expect(code, 0, reason: out);
      expect(recorder.of('security'), isEmpty);
      expect(
        recorder.of('codesign').first,
        contains('--sign Developer ID Application: Chosen (C1)'),
      );
    });

    test('BK-PKR-21: without an identity (none named, the team\'s not in '
        'the keychain) the app is signed ad hoc, not notarised, with a '
        'warning [2027-01-01]', () async {
      macApp();
      buildkitYaml('''
package:
  macos:
    app: build/Demo.app
    notarize-profile: tom-notary
''');
      recorder.outputs['security find-identity'] = keychain;
      final (code, out) = await buildkit([
        ':package',
        '--sign',
        '--team',
        'T9',
      ]);
      expect(code, 0, reason: out);
      expect(
        out,
        contains(
          'warning: no signing identity of team T9 in the keychain: '
          'signed ad hoc, not notarised',
        ),
      );
      for (final c
          in recorder.of('codesign').where((c) => !c.contains('--verify'))) {
        expect(c, contains('--timestamp=none --options runtime'));
        expect(c, contains('--sign -'));
      }
      expect(recorder.of('xcrun'), isEmpty);
      expect(recorder.of('spctl'), isEmpty);
      expect(recorder.commands.last.first, 'ditto');
    });

    test('BK-PKR-22: a rejected notarisation prints the notary log and '
        'fails before stapling [2027-01-01]', () async {
      macApp();
      buildkitYaml('''
package:
  macos:
    app: build/Demo.app
    identity: "Developer ID Application: Tom (T1)"
    notarize-profile: tom-notary
''');
      recorder.outputs['xcrun notarytool'] =
          '{"id":"sub-9","status":"Invalid","message":"rejected"}\n';
      final (code, out) = await buildkit([':package', '--sign']);
      expect(code, isNot(0));
      expect(out, contains('notarisation: Invalid'));
      expect(
        recorder.of('xcrun').last,
        'xcrun notarytool log sub-9 --keychain-profile tom-notary',
      );
      expect(recorder.of('xcrun'), hasLength(2));
      expect(recorder.of('spctl'), isEmpty);
    });

    test('BK-PKR-23: isMachO, developerIdOfTeam and notaryResult '
        '[2027-01-01]', () {
      expect(isMachO(machO), isTrue);
      expect(isMachO([0xfe, 0xed, 0xfa, 0xce, 0, 0, 0, 7]), isTrue);
      expect(isMachO([0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 2]), isTrue);
      expect(isMachO([0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 52]), isFalse);
      expect(isMachO([1, 2, 3]), isFalse);
      expect(
        developerIdOfTeam(keychain, 'T2'),
        'Developer ID Application: Other (T2)',
      );
      expect(developerIdOfTeam(keychain, 'X9'), isNull);
      expect(notaryResult(accepted), (status: 'Accepted', id: 'sub-1'));
      expect(notaryResult('Error: no network'), (status: null, id: null));
    });

    test('BK-PKR-6: a dry run of each package kind prints its steps and '
        'runs and writes nothing [2026-12-25]', () async {
      write('ws/bins/tool', 'x');
      write('ws/app/out/app', 'binary');
      buildkitYaml('''
package:
  vsix:
    binaries: [{from: ../bins/tool, to: bin/tool}]
  deb:
    name: tom-demo
    maintainer: Tom <tom@example.com>
    description: A demo.
    files: [{from: out, to: /opt/demo}]
  msix:
    identity: Tom.Demo
    publisher: CN=Tom
    display-name: Tom Demo
    executable: demo.exe
  macos:
    app: build/Demo.app
''');
      final (code, out) = await buildkit([':package', '--dry-run']);
      expect(code, 0, reason: out);
      expect(recorder.commands, isEmpty);
      expect(
        out,
        contains(
          'npx --yes @vscode/vsce package -o build/vsix/demo-universal.vsix',
        ),
      );
      expect(out, contains('dpkg-deb --build --root-owner-group'));
      expect(out, contains('makeappx pack'));
      expect(out, contains('ditto -c -k --keepParent'));
      expect(Directory(p.join(app, 'build')).existsSync(), isFalse);
      expect(File(p.join(app, 'bin/tool')).existsSync(), isFalse);
    });

    test(
      'BK-PKR-7: no project with the package is exit 2 [2026-12-25]',
      () async {
        buildkitYaml('package:\n  macos: {app: x.app}\n');
        final (code, out) = await buildkit([':package', '--only', 'vsix']);
        expect(code, 2);
      },
    );
  });

  group(':release', () {
    Future<(String, String)> snapshotFixture({String allow = ''}) async {
      final source = await repo('ws/pub', {
        'README.md': '# Public\n',
        'lib/a.dart': 'const a = 1;\n',
      });
      final public = await bare('remote/pub_public.git');
      masterYaml('''
release:
  pub-public:
    kind: snapshot
    source: pub
    url: $public
$allow''');
      return (source, public);
    }

    test('BK-PKR-8: a snapshot publishes the committed tree as one commit, '
        'and nothing when the public tree is the same [2026-12-25]', () async {
      final (source, public) = await snapshotFixture();
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'snapshot',
        'pub-public',
      ]);
      expect(code, 0, reason: out);
      expect(out, contains('no fleet-private names'));
      expect(out, contains('gitleaks: no findings'));
      expect(
        await git(public, ['rev-parse', 'main^{tree}']),
        await git(source, ['rev-parse', 'HEAD^{tree}']),
      );
      expect(await git(public, ['rev-list', '--count', 'main']), '1');
      expect(
        await git(public, ['log', '-1', '--format=%B', 'main']),
        startsWith('Publish pub at '),
      );
      write('ws/pub/lib/b.dart', 'const b = 2;\n');
      await git(source, ['add', '.']);
      await git(source, ['commit', '-q', '-m', 'b']);
      expect(
        (await buildkit([':release', '--kind', 'snapshot', 'pub-public'])).$1,
        0,
      );
      expect(await git(public, ['rev-list', '--count', 'main']), '2');
      final (again, againOut) = await buildkit([
        ':release',
        '--kind',
        'snapshot',
        'pub-public',
      ]);
      expect(again, 0);
      expect(againOut, contains('nothing to publish'));
      expect(await git(public, ['rev-list', '--count', 'main']), '2');
    });

    test(
      'BK-PKR-9: a snapshot is refused with uncommitted changes or a '
      'fleet-private name; allow: lets a line through [2026-12-25]',
      () async {
        final (source, public) = await snapshotFixture();
        write('ws/pub/README.md', '# changed\n');
        final (dirty, dirtyOut) = await buildkit([
          ':release',
          '--kind',
          'snapshot',
          'pub-public',
        ]);
        expect(dirty, 1);
        expect(dirtyOut, contains('uncommitted changes'));
        write('ws/pub/README.md', 'see /Users/someone/x\n');
        await git(source, ['commit', '-q', '-am', 'leak']);
        final (leak, leakOut) = await buildkit([
          ':release',
          '--kind',
          'snapshot',
          'pub-public',
        ]);
        expect(leak, 1);
        expect(leakOut, contains('README.md:1: /Users/someone/'));
        expect(await git(public, ['branch', '--list']), isEmpty);
        masterYaml(
          '${File(p.join(ws, 'buildkit_master.yaml')).readAsStringSync()}'
          '    allow: "see /Users"\n',
        );
        expect(
          (await buildkit([':release', '--kind', 'snapshot', 'pub-public'])).$1,
          0,
        );
      },
    );

    test(
      'BK-PKR-10: a snapshot dry run checks everything and pushes '
      'nothing; a workspace snapshot runs :skill-release [2026-12-25]',
      () async {
        final (_, public) = await snapshotFixture();
        final (code, out) = await buildkit([
          ':release',
          '--kind',
          'snapshot',
          'pub-public',
          '--dry-run',
        ]);
        expect(code, 0, reason: out);
        expect(out, contains('snapshot commit'));
        expect(out, contains('dry run: nothing pushed'));
        expect(await git(public, ['branch', '--list']), isEmpty);
        masterYaml('''
release:
  container:
    kind: snapshot
    workspace: tom_agent_container
    allow: "UAM-"
''');
        expect(
          (await buildkit([':release', '--kind', 'snapshot', '--dry-run'])).$1,
          0,
        );
        expect(recorder.of('buildkit'), [
          'buildkit :skill-release tom_agent_container --dry-run --allow UAM-',
        ]);
      },
    );

    Future<String> aptFixture() async {
      write('ws/out/tom-demo_1.0.0_amd64.deb', 'deb');
      write('ws/tool/index.html', '<html/>');
      Directory(p.join(root.path, 'gnupg')).createSync();
      final public = await bare('remote/apt.git');
      final seed = await repo('seed', {'README.md': 'apt\n'});
      await git(seed, ['push', '-q', public, 'main']);
      masterYaml('''
release:
  apt:
    kind: apt
    url: $public
    origin: tom
    suites: [stable, testing]
    key: ABCD1234
    debs: [out/*.deb]
    extra-files: [{from: tool/index.html, to: index.html}]
''');
      return public;
    }

    test('BK-PKR-11: an apt release includes the packages per suite in the '
        'container and pushes one orphan commit [2026-12-25]', () async {
      final public = await aptFixture();
      final (code, out) = await buildkit(
        [':release', '--kind', 'apt'],
        env: {'TSM_APT_GNUPGHOME': p.join(root.path, 'gnupg')},
      );
      expect(code, 0, reason: out);
      final docker = recorder.commands.singleWhere((c) => c.first == 'docker');
      expect(
        docker.last,
        contains('reprepro -b /repo includedeb stable /debs/*.deb'),
      );
      expect(
        docker.last,
        contains('reprepro -b /repo includedeb testing /debs/*.deb'),
      );
      expect(
        docker.last,
        contains("gpg --batch --armor --export ABCD1234 > '/repo/tom.asc'"),
      );
      expect(await git(public, ['rev-list', '--count', 'main']), '1');
      final files = await git(public, ['ls-tree', '--name-only', '-r', 'main']);
      expect(
        files.split('\n'),
        containsAll([
          '.nojekyll',
          'conf/distributions',
          'index.html',
          'README.md',
        ]),
      );
      expect(
        await git(public, ['show', 'main:conf/distributions']),
        contains(
          'Suite: testing\nCodename: testing\nArchitectures: amd64 arm64',
        ),
      );
    });

    test('BK-PKR-12: an apt dry run checks packages and keyring and '
        'publishes nothing [2026-12-25]', () async {
      final public = await aptFixture();
      final (missing, missingOut) = await buildkit([
        ':release',
        '--kind',
        'apt',
        '--dry-run',
      ]);
      expect(missing, 1);
      expect(missingOut, contains('the signing keyring'));
      final (code, out) = await buildkit(
        [':release', '--kind', 'apt', '--dry-run'],
        env: {'TSM_APT_GNUPGHOME': p.join(root.path, 'gnupg')},
      );
      expect(code, 0, reason: out);
      expect(out, contains('package out/tom-demo_1.0.0_amd64.deb'));
      expect(out, contains('SignWith: ABCD1234'));
      expect(recorder.of('docker'), isEmpty);
      expect(await git(public, ['rev-list', '--count', 'main']), '1');
      expect(out, contains('dry run: nothing published'));
    });

    test('BK-PKR-17: --suite includes into the suites named only while '
        'conf/distributions keeps every suite; key-name names the key files, '
        '{suite} fills each Description, sockets stay out of the keyring '
        'copy; a suite not in the entry is refused [2027-01-01]', () async {
      final public = await aptFixture();
      masterYaml('''
release:
  apt:
    kind: apt
    url: $public
    origin: Tom Demo
    description: 'Tom Demo ({suite}; in development)'
    key-name: tom-demo
    suites: [stable, testing]
    key: ABCD1234
    debs: [out/*.deb]
    extra-files: [{from: tool/index.html, to: index.html}]
''');
      final env = {'TSM_APT_GNUPGHOME': p.join(root.path, 'gnupg')};
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'apt',
        '--suite',
        'testing',
      ], env: env);
      expect(code, 0, reason: out);
      expect(out, contains('into testing'));
      final script = recorder.commands
          .singleWhere((c) => c.first == 'docker')
          .last;
      expect(script, contains('includedeb testing /debs/*.deb'));
      expect(script, isNot(contains('includedeb stable')));
      expect(
        script,
        contains("gpg --batch --export ABCD1234 > '/repo/tom-demo.gpg'"),
      );
      expect(script, contains("> '/repo/tom-demo.asc'"));
      expect(script, contains("--exclude='S.*'"));
      expect(script, contains('--no-same-owner'));
      expect(script, isNot(contains('cp -a')));
      final conf = await git(public, ['show', 'main:conf/distributions']);
      expect(conf, contains('Suite: stable'));
      expect(conf, contains('Suite: testing'));
      expect(conf, contains('Origin: Tom Demo\nLabel: Tom Demo'));
      expect(conf, contains('Description: Tom Demo (stable; in development)'));
      expect(conf, contains('Description: Tom Demo (testing; in development)'));
      expect(
        await git(public, ['log', '-1', '--format=%s', 'main']),
        startsWith('Publish testing ('),
      );

      final (refused, refusedOut) = await buildkit([
        ':release',
        '--kind',
        'apt',
        '--suite',
        'unstable',
        '--dry-run',
      ], env: env);
      expect(refused, 1);
      expect(refusedOut, contains('no suite unstable in the entry'));
      final (wrongKind, _) = await buildkit([
        ':release',
        '--kind',
        'vsix',
        '--suite',
        'testing',
      ]);
      expect(wrongKind, 2, reason: '--suite with another kind is refused');
    });

    test('BK-PKR-19: {version} in debs: takes the packages of the version '
        'version-file: names; without version-file: the entry is refused '
        '[2027-01-01]', () async {
      final public = await aptFixture();
      write('ws/rel/1.0.0/tom-demo_1.0.0_amd64.deb', 'old');
      write('ws/rel/1.1.0/tom-demo_1.1.0_amd64.deb', 'new');
      write('ws/app/pubspec.yaml', 'name: app\nversion: 1.1.0+7\n');
      masterYaml('''
release:
  apt:
    kind: apt
    url: $public
    suites: [stable, testing]
    key: ABCD1234
    debs: ['rel/{version}/*.deb']
    version-file: app/pubspec.yaml
''');
      final env = {'TSM_APT_GNUPGHOME': p.join(root.path, 'gnupg')};
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'apt',
        '--dry-run',
      ], env: env);
      expect(code, 0, reason: out);
      expect(out, contains('version 1.1.0 (app/pubspec.yaml)'));
      expect(out, contains('package rel/1.1.0/tom-demo_1.1.0_amd64.deb'));
      expect(out, isNot(contains('1.0.0')));
      masterYaml('''
release:
  apt:
    kind: apt
    url: $public
    suites: [stable, testing]
    key: ABCD1234
    debs: ['rel/{version}/*.deb']
''');
      final (refused, refusedOut) = await buildkit([
        ':release',
        '--kind',
        'apt',
        '--dry-run',
      ], env: env);
      expect(refused, 1);
      expect(refusedOut, contains('names {version}, but the entry has no'));
    });

    test('BK-PKR-18: aptSuitesOption reads comma-separated and repeated '
        'values [2027-01-01]', () {
      expect(aptSuitesOption(null), isNull);
      expect(aptSuitesOption('testing'), ['testing']);
      expect(aptSuitesOption('stable, testing'), ['stable', 'testing']);
      expect(aptSuitesOption(['stable', 'testing,x']), [
        'stable',
        'testing',
        'x',
      ]);
      expect(aptSuitesOption(' , '), isNull);
    });

    Future<String> vsixFixture() async {
      final remote = await bare('remote/ext.git');
      final ext = await repo('ws/ext', {
        'package.json': '{"version": "3.2.1"}\n',
        '.gitignore': 'build/\n',
      });
      await git(ext, ['remote', 'add', 'origin', remote]);
      await git(ext, ['push', '-q', '-u', 'origin', 'main']);
      write('ws/ext/build/demo-darwin-arm64.vsix', 'vsix');
      masterYaml('''
scopes:
  - scope: ext
    release:
      extension:
        kind: vsix
        repository: al-the-bear/tom_binaries
        tag: vscode-extension-latest
        files: [build/*.vsix]
        version-tag: vscode-extension-v{version}
        version-file: package.json
''');
      return ext;
    }

    test('BK-PKR-13: a vsix release needs a pushed tree, then creates or '
        'uploads to the latest and the version release [2026-12-25]', () async {
      final ext = await vsixFixture();
      recorder.codes['gh'] = 1;
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'vsix',
        '--repo',
        ext,
      ]);
      expect(code, 1, reason: out);
      expect(out, contains('`gh release create'));
      recorder.codes.remove('gh');
      recorder.commands.clear();
      final (ok, okOut) = await buildkit([
        ':release',
        '--kind',
        'vsix',
        'extension',
      ]);
      expect(ok, 0, reason: okOut);
      expect(recorder.of('gh'), [
        'gh release view vscode-extension-latest -R al-the-bear/tom_binaries',
        'gh release upload vscode-extension-latest ${p.join(ext, 'build/demo-darwin-arm64.vsix')} -R al-the-bear/tom_binaries --clobber',
        'gh release view vscode-extension-v3.2.1 -R al-the-bear/tom_binaries',
        'gh release upload vscode-extension-v3.2.1 ${p.join(ext, 'build/demo-darwin-arm64.vsix')} -R al-the-bear/tom_binaries --clobber',
      ]);
      write('ws/ext/NOTES.md', 'n\n');
      await git(ext, ['add', '.']);
      await git(ext, ['commit', '-q', '-m', 'unpushed']);
      final (unpushed, unpushedOut) = await buildkit([
        ':release',
        '--kind',
        'vsix',
        'extension',
        '--dry-run',
      ]);
      expect(unpushed, 1);
      expect(unpushedOut, contains('1 unpushed commit(s)'));
    });

    test('BK-PKR-14: a vsix dry run checks the tree and the files and '
        'uploads nothing [2026-12-25]', () async {
      await vsixFixture();
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'vsix',
        'extension',
        '--dry-run',
      ]);
      expect(code, 0, reason: out);
      expect(recorder.of('gh'), isEmpty);
      expect(out, contains('gh release create vscode-extension-v3.2.1'));
      expect(out, contains('dry run: nothing uploaded'));
    });

    Future<String> websiteFixture() async {
      final deploy = await bare('remote/site.git');
      final seed = await repo('seed_site', {
        'CNAME': 'example.com\n',
        'old.html': 'old\n',
      });
      await git(seed, ['push', '-q', deploy, 'main']);
      await repo('ws/site', {'README.md': 'site\n', '.gitignore': 'out/\n'});
      masterYaml('''
scopes:
  - scope: site
    release:
      web:
        kind: website
        build: [mkdir -p out, echo hello > out/index.html]
        test: [test -f out/index.html]
        dir: out
        url: $deploy
        keep: [CNAME]
''');
      return deploy;
    }

    test('BK-PKR-15: a website release builds, tests and pushes the built '
        'tree, keeping keep:, refusing secret files [2026-12-25]', () async {
      final deploy = await websiteFixture();
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'website',
        'web',
      ]);
      expect(code, 0, reason: out);
      final files = await git(deploy, ['ls-tree', '--name-only', 'main']);
      expect(files.split('\n')..sort(), ['CNAME', 'index.html']);
      expect(await git(deploy, ['show', 'main:index.html']), 'hello');
      final (same, sameOut) = await buildkit([
        ':release',
        '--kind',
        'website',
        'web',
      ]);
      expect(same, 0);
      expect(sameOut, contains('nothing to publish'));
      masterYaml(
        File(p.join(ws, 'buildkit_master.yaml'))
            .readAsStringSync()
            .replaceFirst('test: [', 'test: [touch out/.env, '),
      );
      final (secret, secretOut) = await buildkit([
        ':release',
        '--kind',
        'website',
        'web',
      ]);
      expect(secret, 1);
      expect(secretOut, contains('secret files: .env'));
    });

    test('BK-PKR-16: a website dry run runs no build and pushes nothing; '
        'an unknown kind or name is exit 2 [2026-12-25]', () async {
      final deploy = await websiteFixture();
      final (code, out) = await buildkit([
        ':release',
        '--kind',
        'website',
        'web',
        '--dry-run',
      ]);
      expect(code, 0, reason: out);
      expect(File(p.join(ws, 'site/out/index.html')).existsSync(), isFalse);
      expect(out, contains('out is not built yet'));
      expect(await git(deploy, ['show', 'main:old.html']), 'old');
      expect((await buildkit([':release', '--kind', 'ftp'])).$1, 2);
      final (none, noneOut) = await buildkit([
        ':release',
        '--kind',
        'website',
        'nope',
      ]);
      expect(none, 2);
    });
  });
}
