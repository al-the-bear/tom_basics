// BK-DCLI: `buildkit :dcli` runs its script in the buildkit process on the
// embedded D4rt interpreter (tom_aibuild_base `ScriptEngine.runScript`),
// not by starting the `dcli` binary: a script that writes
// `Platform.resolvedExecutable` writes this process's
// executable: the test's own Dart, never a `dcli` binary.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/tom_build_kit.dart';
import 'package:tom_build_kit_base/commands.dart';

void main() {
  // The generic commands read buildkit's hooks (BuildKitHooks).
  setUpAll(installBuildkitHooks);

  late Directory root;
  late Directory project;

  setUp(() {
    root = Directory.systemTemp.createTempSync('bk_dcli_');
    project = Directory(p.join(root.path, 'pkg'))..createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  BuiltinCommands commands({bool dryRun = false}) => BuiltinCommands(
    projectPath: project.path,
    rootPath: root.path,
    verbose: false,
    dryRun: dryRun,
  );

  String read(String name) =>
      File(p.join(project.path, name)).readAsStringSync().trim();

  test('BK-DCLI-1: a script file runs in this process, in the project '
      'folder, with BUILDKIT_PROJECT and BUILDKIT_ROOT in DCli env '
      '[2026-12-22]', () async {
    File(p.join(project.path, 'hook.dart')).writeAsStringSync('''
import 'dart:io';
import 'package:tom_dcli/dcli.dart';

void main() {
  'out.txt'.write('\${Platform.resolvedExecutable}|\${env['BUILDKIT_PROJECT']}|\${env['BUILDKIT_ROOT']}');
}
''');
    final cwd = Directory.current.path;
    expect(await commands().execute('dcli hook'), isTrue);
    expect(
      read('out.txt'),
      '${Platform.resolvedExecutable}|${project.path}|${root.path}',
    );
    expect(Directory.current.path, cwd);
  });

  test('BK-DCLI-2: an expression runs in this process; an init source is '
      'put before the script [2026-12-22]', () async {
    expect(
      await commands().execute(
        '''dcli "'expr.txt'.write(Platform.resolvedExecutable)"''',
      ),
      isTrue,
    );
    expect(read('expr.txt'), Platform.resolvedExecutable);
    File(
      p.join(project.path, 'init.dart'),
    ).writeAsStringSync("String greeting() => 'hi';\n");
    File(p.join(project.path, 'greet.dart')).writeAsStringSync('''
import 'package:tom_dcli/dcli.dart';

void main() { 'greet.txt'.write(greeting()); }
''');
    expect(
      await commands().execute('dcli greet -init-source init.dart'),
      isTrue,
    );
    expect(read('greet.txt'), 'hi');
  });

  test('BK-DCLI-3: a missing script is skipped; a failing script or a '
      'refused import fails the command; a dry run runs nothing '
      '[2026-12-22]', () async {
    expect(await commands().execute('dcli absent'), isTrue);
    File(
      p.join(project.path, 'bad.dart'),
    ).writeAsStringSync("void main() { throw StateError('boom'); }\n");
    expect(await commands().execute('dcli bad'), isFalse);
    File(
      p.join(project.path, 'other.dart'),
    ).writeAsStringSync("import 'package:yaml/yaml.dart';\nvoid main() {}\n");
    expect(await commands().execute('dcli other'), isFalse);
    File(p.join(project.path, 'dry.dart')).writeAsStringSync(
      "import 'package:tom_dcli/dcli.dart';\nvoid main() { 'dry.txt'.write('x'); }\n",
    );
    expect(await commands(dryRun: true).execute('dcli dry'), isTrue);
    expect(File(p.join(project.path, 'dry.txt')).existsSync(), isFalse);
  });

  test('BK-DCLI-4: the :dcli command runs a script or a bare expression in '
      'this process, in the folder buildkit runs in; a missing script is '
      'skipped '
      '[2026-12-22]', () async {
    File(p.join(project.path, 'cmd.dart')).writeAsStringSync('''
import 'dart:io';
import 'package:tom_dcli/dcli.dart';

void main() { 'cmd.txt'.write(Platform.resolvedExecutable); }
''');
    Future<ToolResult> dcli(List<String> argv) =>
        DcliExecutor().executeWithoutTraversal(
          CliArgParser(toolDefinition: buildkitTool).parse([':dcli', ...argv]),
        );
    final cwd = Directory.current;
    Directory.current = project;
    try {
      expect((await dcli(['cmd'])).success, isTrue);
      expect(read('cmd.txt'), Platform.resolvedExecutable);
      expect(
        (await dcli(["'bare.txt'.write(Platform.resolvedExecutable)"])).success,
        isTrue,
      );
      expect(read('bare.txt'), Platform.resolvedExecutable);
      expect((await dcli(['absent'])).success, isTrue);
    } finally {
      Directory.current = cwd;
    }
  });
}
