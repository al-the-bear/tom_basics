/// A nested tool runs in the project's folder, but what the user typed
/// belongs to the folder the host was started in: the command's positional
/// arguments reach the nested tool, and it resolves a relative path the user
/// gave against the host's start folder (`TOM_NESTED_HOST_DIR`).
///
/// Test IDs: BLDBAS-NIF-1..4.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  test('BLDBAS-NIF-1: the command\'s positionals follow its options '
      '[2026-12-27]', () {
    final args = NestedToolExecutor.buildNestedArgs(
      hostArgs: const CliArgs(
        commandArgs: {
          'export': PerCommandArgs(
            commandName: 'export',
            options: {'languages': 'de'},
            positionalArgs: ['translations/out'],
          ),
        },
      ),
      hostCommandName: 'export',
      nestedCommand: 'export',
      isStandalone: false,
    );
    expect(args, [
      '--nested',
      ':export',
      '--languages',
      'de',
      'translations/out',
    ]);
  });

  test('BLDBAS-NIF-2: the nested tool gets the host\'s start folder and the '
      'positionals [2026-12-27]', () async {
    final tmp = Directory.systemTemp.createTempSync('nif_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final out = File(p.join(tmp.path, 'seen.txt'));
    final script = File(p.join(tmp.path, 'tool'))
      ..writeAsStringSync(
        '#!/bin/sh\necho "\$TOM_NESTED_HOST_DIR|\$*" > "${out.path}"\n',
      );
    Process.runSync('chmod', ['+x', script.path]);
    final project = Directory(p.join(tmp.path, 'project'))..createSync();
    final result =
        await NestedToolExecutor(
          binary: script.path,
          hostCommandName: 'export',
          nestedCommand: 'export',
        ).execute(
          CommandContext(
            fsFolder: FsFolder(path: project.path),
            natures: const [],
            executionRoot: tmp.path,
          ),
          const CliArgs(
            commandArgs: {
              'export': PerCommandArgs(
                commandName: 'export',
                positionalArgs: ['out'],
              ),
            },
          ),
        );
    expect(result.success, isTrue);
    expect(
      out.readAsStringSync().trim(),
      '${Directory.current.path}|--nested :export out',
    );
  }, skip: Platform.isWindows ? 'POSIX shell-script fixture' : null);

  test('BLDBAS-NIF-3: the invocation folder: the host\'s start folder when '
      'nested, else the current one [2026-12-27]', () {
    const env = {nestedHostDirVariable: '/host/start'};
    expect(const CliArgs(nested: true).invocationDirectory(env), '/host/start');
    expect(const CliArgs().invocationDirectory(env), Directory.current.path);
    expect(
      const CliArgs(nested: true).invocationDirectory(const {}),
      Directory.current.path,
    );
  });

  test('BLDBAS-NIF-4: a user path resolved against it; an absolute one kept '
      '[2026-12-27]', () {
    const env = {nestedHostDirVariable: '/host/start'};
    const args = CliArgs(nested: true);
    expect(
      args.resolveInvocationPath('a/../b/c', env),
      p.join('/host/start', 'b', 'c'),
    );
    expect(args.resolveInvocationPath('/abs/x', env), '/abs/x');
  });
}
