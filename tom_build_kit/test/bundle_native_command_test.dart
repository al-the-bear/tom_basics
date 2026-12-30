/// `:bundle-native` on a fixture workspace: the files of `bundle-native:`
/// copied from the binaries layer into an app bundle, the signed ones
/// copied to a new file, signed and renamed into place. `codesign` is stood
/// in for by a recording runner that marks the file it signs.
///
/// Test IDs: BK-BNA-1..8.
@Timeout(Duration(minutes: 5))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit_base/src/v2/executors/bundle_native_executor.dart';

/// tom_forge_app's declaration (its former Xcode script's layout).
const _section = '''
bundle-native:
  files:
    - {from: "tom/{platform}/tom_office_host", to: Contents/MacOS, sign: tom_office_host}
    - {from: "tom/{platform}/libtom_office_host_lok.dylib", to: Contents/MacOS, sign: libtom_office_host_lok}
    - {from: "pdfium/{platform}/libpdfium.dylib", to: Contents/Frameworks, sign: libpdfium}
    - {from: "pdfium/{platform}/pdfium.version.json", to: Contents/Resources}
    - {from: "pdfium/{platform}/LICENSE", to: Contents/Resources/licenses/pdfium, optional: true, fresh: true}
    - {from: "pdfium/{platform}/licenses/", to: Contents/Resources/licenses/pdfium, optional: true}
''';

void main() {
  late Directory root;
  late String ws;
  late String previous;
  late List<List<String>> signed;
  late int codesignExit;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.join(root.path, rel)).readAsStringSync();
  bool exists(String rel) =>
      FileSystemEntity.typeSync(p.join(root.path, rel)) !=
      FileSystemEntityType.notFound;

  /// The binaries layer at [rel] with tom_forge_app's binaries.
  void binaries(String rel, {bool licenses = true}) {
    write('$rel/tom/darwin-arm64/tom_office_host', 'host');
    write('$rel/tom/darwin-arm64/libtom_office_host_lok.dylib', 'lok');
    write('$rel/pdfium/darwin-arm64/libpdfium.dylib', 'pdfium');
    write('$rel/pdfium/darwin-arm64/pdfium.version.json', '{"v": 1}');
    if (licenses) {
      write('$rel/pdfium/darwin-arm64/LICENSE', 'BSD');
      write('$rel/pdfium/darwin-arm64/licenses/zlib.txt', 'zlib');
    }
  }

  setUp(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_bna_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('ws/buildkit_master.yaml', 'navigation: {}\n');
    write('ws/app/pubspec.yaml', 'name: app\n');
    write('ws/app/buildkit.yaml', 'project_id: APP\n$_section');
    ws = p.join(root.path, 'ws');
    signed = [];
    codesignExit = 0;
    Directory.current = p.join(ws, 'app');
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  Future<int> codesign(
    List<String> command,
    String dir,
    Map<String, String> env,
    StringSink out,
  ) async {
    signed.add(command);
    final file = File(command.last);
    if (codesignExit == 0) {
      file.writeAsStringSync('${file.readAsStringSync()}+signed');
    }
    return codesignExit;
  }

  Future<(int, String)> buildkit(
    List<String> args, {
    Map<String, String> env = const {},
  }) async {
    final out = StringBuffer();
    exitCode = 0;
    final runOut = StringBuffer();
    await createBuildkitRunner(
      output: runOut,
      executors: {
        ...createBuildkitExecutors(),
        bundleNativeCommandName: BundleNativeExecutor(
          out: out,
          runner: codesign,
          environment: env,
          canSign: true,
        ),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, '$out$runOut');
  }

  Map<String, String> xcode(String configuration, {String? binaries}) => {
    'CONFIGURATION': configuration,
    'TARGET_BUILD_DIR': p.join(ws, 'app', 'build'),
    'WRAPPER_NAME': 'App.app',
    'TOM_BINARIES_ROOT': ?binaries,
  };

  test('BK-BNA-1: a Release build copies every file to its folder of the '
      'bundle; folders\' contents, optional files [2026-12-28]', () async {
    binaries('bins');
    final (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release', binaries: p.join(root.path, 'bins')));
    expect(code, 0, reason: out);
    const app = 'ws/app/build/App.app/Contents';
    expect(read('$app/MacOS/tom_office_host'), 'host+signed');
    expect(read('$app/MacOS/libtom_office_host_lok.dylib'), 'lok+signed');
    expect(read('$app/Frameworks/libpdfium.dylib'), 'pdfium+signed');
    expect(read('$app/Resources/pdfium.version.json'), '{"v": 1}');
    expect(read('$app/Resources/licenses/pdfium/LICENSE'), 'BSD');
    expect(read('$app/Resources/licenses/pdfium/zlib.txt'), 'zlib');
    expect(out, contains('placed 6 file(s)'));
  });

  test('BK-BNA-2: a signed file is copied to a new file, signed ad hoc with '
      'its identifier and renamed into place [2026-12-28]', () async {
    binaries('bins');
    // A signed executable already in place: replaced by rename, never
    // overwritten.
    write('ws/app/build/App.app/Contents/MacOS/tom_office_host', 'old');
    final before = File(
      p.join(ws, 'app/build/App.app/Contents/MacOS/tom_office_host'),
    ).statSync();
    final (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Profile', binaries: p.join(root.path, 'bins')));
    expect(code, 0, reason: out);
    expect(signed, hasLength(3));
    final first = signed.first;
    expect(first.sublist(0, 6), [
      'codesign',
      '--force',
      '--sign',
      '-',
      '--identifier',
      'tom_office_host',
    ]);
    expect(p.basename(first.last), startsWith('.tom_office_host.bundling.'));
    expect(exists(p.relative(first.last, from: root.path)), isFalse);
    final after = File(
      p.join(ws, 'app/build/App.app/Contents/MacOS/tom_office_host'),
    ).statSync();
    expect(after.modified, isNot(before.modified));
    expect(
      Directory(p.join(ws, 'app/build/App.app/Contents/MacOS'))
          .listSync()
          .map((e) => p.basename(e.path))
          .toSet(),
      {'tom_office_host', 'libtom_office_host_lok.dylib'},
    );
    if (!Platform.isWindows) {
      final mode = after.mode & 0x1ff;
      expect(mode, 0x1ed, reason: 'chmod 755');
    }
  });

  test('BK-BNA-3: a failing codesign leaves nothing half-placed '
      '[2026-12-28]', () async {
    binaries('bins');
    codesignExit = 1;
    final (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release', binaries: p.join(root.path, 'bins')));
    expect(code, 1, reason: out);
    expect(out, contains('codesign of tom_office_host exited 1'));
    expect(
      Directory(p.join(ws, 'app/build/App.app/Contents/MacOS')).listSync(),
      isEmpty,
    );
  });

  test('BK-BNA-4: Debug skips; TOM_BUNDLE_NATIVE_BINARIES=YES bundles it, '
      'NO skips any build; debug: true bundles Debug [2026-12-28]', () async {
    binaries('bins');
    final bins = p.join(root.path, 'bins');
    var (code, out) = await buildkit([
      ':bundle-native',
    ], env: xcode('Debug', binaries: bins));
    expect(code, 0);
    expect(out, contains('skipped for Debug'));
    expect(exists('ws/app/build/App.app'), isFalse);
    (code, out) = await buildkit(
      [':bundle-native'],
      env: {
        ...xcode('Release', binaries: bins),
        'TOM_BUNDLE_NATIVE_BINARIES': 'NO',
      },
    );
    expect(code, 0);
    expect(out, contains('skipped (TOM_BUNDLE_NATIVE_BINARIES=NO)'));
    expect(exists('ws/app/build/App.app'), isFalse);
    (code, out) = await buildkit(
      [':bundle-native', '--platform', 'darwin-arm64'],
      env: {
        ...xcode('Debug', binaries: bins),
        'TOM_BUNDLE_NATIVE_BINARIES': 'YES',
      },
    );
    expect(code, 0, reason: out);
    expect(
      exists('ws/app/build/App.app/Contents/MacOS/tom_office_host'),
      isTrue,
    );
    write(
      'ws/app/buildkit.yaml',
      'project_id: APP\n${_section.replaceFirst('bundle-native:\n', 'bundle-native:\n  debug: true\n')}',
    );
    Directory(p.join(ws, 'app/build')).deleteSync(recursive: true);
    (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Debug', binaries: bins));
    expect(code, 0, reason: out);
    expect(
      exists('ws/app/build/App.app/Contents/MacOS/tom_office_host'),
      isTrue,
    );
  });

  test('BK-BNA-5: the binaries layer: TOM_BINARIES_ROOT, else the parent of '
      'TOM_BINARY_PATH, else root:, else the workspace\'s [2026-12-28]', () {
    const env1 = {'TOM_BINARIES_ROOT': '/a', 'TOM_BINARY_PATH': '/b/tom'};
    expect(binariesRoot(env1, projectDir: '/p', configured: 'c'), '/a');
    expect(
      binariesRoot(const {'TOM_BINARY_PATH': '/b/tom'}, projectDir: '/p'),
      '/b',
    );
    expect(
      binariesRoot(const {}, projectDir: '/w/p', configured: '../bins'),
      '/w/bins',
    );
    expect(
      binariesRoot(const {}, projectDir: '/w/p', fallback: '/w/tom_binaries'),
      '/w/tom_binaries',
    );
    expect(binariesRoot(const {}, projectDir: '/w/p'), isNull);
    expect(bundleOverride('YES'), isTrue);
    expect(bundleOverride('0'), isFalse);
    expect(bundleOverride(null), isNull);
  });

  test('BK-BNA-6: root: and TOM_BINARY_PATH lead the run to the layer '
      '[2026-12-28]', () async {
    binaries('ws/bins');
    write(
      'ws/app/buildkit.yaml',
      'project_id: APP\n${_section.replaceFirst('bundle-native:\n', 'bundle-native:\n  root: ../bins\n')}',
    );
    var (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release'));
    expect(code, 0, reason: out);
    expect(out, contains('from ${p.join(ws, 'bins')} into'));
    binaries('other');
    (code, out) = await buildkit(
      [':bundle-native', '--platform', 'darwin-arm64'],
      env: {
        ...xcode('Release'),
        'TOM_BINARY_PATH': p.join(root.path, 'other', 'tom'),
      },
    );
    expect(code, 0, reason: out);
    expect(out, contains('from ${p.join(root.path, 'other')} into'));
  });

  test('BK-BNA-7: a missing binary fails before anything is copied, naming '
      'it and the remedies; an optional one is skipped [2026-12-28]', () async {
    binaries('bins', licenses: false);
    File(p.join(root.path, 'bins/pdfium/darwin-arm64/libpdfium.dylib'))
        .deleteSync();
    var (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release', binaries: p.join(root.path, 'bins')));
    expect(code, 1, reason: out);
    expect(
      out,
      contains('error: bundle-native: missing in the binaries layer'),
    );
    expect(out, contains('pdfium/darwin-arm64/libpdfium.dylib'));
    expect(out, contains('TOM_BINARIES_ROOT'));
    expect(out, contains('TOM_BUNDLE_NATIVE_BINARIES=NO'));
    expect(exists('ws/app/build/App.app/Contents/MacOS'), isFalse);
    expect(signed, isEmpty);
    write('bins/pdfium/darwin-arm64/libpdfium.dylib', 'pdfium');
    (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release', binaries: p.join(root.path, 'bins')));
    expect(code, 0, reason: out);
    expect(out, contains('not there, optional'));
  });

  test('BK-BNA-8: without a bundle or a configuration it says what is '
      'missing; --dry-run changes nothing; fresh empties the folder '
      '[2026-12-28]', () async {
    binaries('bins');
    final bins = p.join(root.path, 'bins');
    var (code, out) = await buildkit(
      [':bundle-native'],
      env: {'CONFIGURATION': 'Release', 'TOM_BINARIES_ROOT': bins},
    );
    expect(code, 2);
    expect(out, contains('no application bundle'));
    (code, out) = await buildkit(
      [':bundle-native', '--app', p.join(ws, 'app', 'build', 'App.app')],
      env: {'TOM_BINARIES_ROOT': bins},
    );
    expect(code, 2);
    expect(out, contains('no build configuration'));
    (code, out) = await buildkit([
      ':bundle-native',
      '--dry-run',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release', binaries: bins));
    expect(code, 0, reason: out);
    expect(out, contains('would place 6 file(s)'));
    expect(exists('ws/app/build/App.app'), isFalse);
    write(
      'ws/app/build/App.app/Contents/Resources/licenses/pdfium/old.txt',
      'x',
    );
    (code, out) = await buildkit([
      ':bundle-native',
      '--platform',
      'darwin-arm64',
    ], env: xcode('Release', binaries: bins));
    expect(code, 0, reason: out);
    expect(
      exists('ws/app/build/App.app/Contents/Resources/licenses/pdfium/old.txt'),
      isFalse,
    );
  });
}
