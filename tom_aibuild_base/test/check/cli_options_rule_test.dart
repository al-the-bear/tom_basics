/// `docs.cli-options` on planted faults, run as `buildkit :check` runs it (a
/// project scope, its settings), against a stand-in tool printing its
/// `--dump-definitions`: an option the README names that the command does not
/// declare, an option declared and not named, a command missing from the
/// table, a row naming no command; and how the table is read
/// (tom_specs checksplit7).
///
/// Test IDs: AIBBAS-CLO-1..9.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// The stand-in tool's definitions: `:a` with `--one` and `--two`, `:b` with
/// none.
const _definitions = '''
name: tool
version: 1.0.0
mode: multi_command
global_options: []
commands:
  a:
    description: Does a
    options:
      - { name: one, type: flag, description: The first. }
      - { name: two, type: option, description: "The second, with: a colon." }
  b:
    description: Does b
''';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_clo_');
    root = tmp.resolveSymbolicLinksSync();
    File(p.join(root, 'tool/bin/tool.dart'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        'void main(List<String> a) {\n'
        "  if (a.contains('--dump-definitions')) print(r'''$_definitions''');\n"
        '}\n',
      );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void readme(String table) =>
      File(p.join(root, 'tool/README.md')).writeAsStringSync(
        '# tool\n\n## Commands\n\n$table\n\n## Other\n\n'
        '| `:z` | Not in the section | `--zz` |\n',
      );

  const header = '| Command | What it does | Options |\n| --- | --- | --- |\n';
  const clean =
      '$header| `:a` | Does a | `--one` `--two` |\n| `:b` | Does b | — |';

  Future<List<(String, String?)>> run([Map<String, Object?>? settings]) async {
    final findings = await const CliOptionsRule().check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.project, 'tool'),
        parameters:
            settings ??
            {
              'heading': 'Commands',
              'readme': 'README.md',
              'command': [Platform.resolvedExecutable, 'bin/tool.dart'],
            },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'tool',
          files: listScopeFiles(root, p.join(root, 'tool')),
        ),
      ),
    );
    return [for (final f in findings) (f.code, f.evidence)];
  }

  test('AIBBAS-CLO-1: a table naming exactly the declared commands and '
      'options passes; without a heading the rule does nothing '
      '[2026-12-31]', () async {
    readme(clean);
    expect(await run(), isEmpty);
    expect(await run(const {}), isEmpty);
  });

  test('AIBBAS-CLO-2: an option the README names that the command does not '
      'declare [2026-12-31]', () async {
    readme(clean.replaceFirst('`--two`', '`--two` `--three`'));
    expect(await run(), [('docs.cli-options.unknown-option', 'a --three')]);
  });

  test('AIBBAS-CLO-3: an option declared and not named [2026-12-31]', () async {
    readme(clean.replaceFirst(' `--two`', ''));
    expect(await run(), [('docs.cli-options.undocumented-option', 'a --two')]);
  });

  test('AIBBAS-CLO-4: a command missing from the table [2026-12-31]', () async {
    readme('$header| `:a` | Does a | `--one` `--two` |');
    expect(await run(), [('docs.cli-options.missing-row', 'b')]);
  });

  test('AIBBAS-CLO-5: a row naming no declared command [2026-12-31]', () async {
    readme('$clean\n| `:c` | Gone | — |');
    expect(await run(), [('docs.cli-options.unknown-command', 'c')]);
  });

  test('AIBBAS-CLO-6: a tool that does not print its definitions is '
      '`.not-run`, never a pass [2026-12-31]', () async {
    readme(clean);
    expect(
      await run({
        'heading': 'Commands',
        'command': [Platform.resolvedExecutable, 'bin/absent.dart'],
      }),
      [('docs.cli-options.not-run', null)],
    );
  });

  test('AIBBAS-CLO-7: a missing heading or command is a bad setting '
      '[2026-12-31]', () async {
    readme(clean);
    expect(
      await run({
        'heading': 'No such heading',
        'command': [Platform.resolvedExecutable, 'bin/tool.dart'],
      }),
      [('docs.cli-options.bad-setting', null)],
    );
    expect(await run({'heading': 'Commands'}), [
      ('docs.cli-options.bad-setting', null),
    ]);
  });

  test('AIBBAS-CLO-8: the table reader takes rows of its section only, '
      'with or without the colon, the options from the last cell '
      '[2026-12-31]', () {
    final rows = cliTableRows(
      '### The binary\n\n$header'
          '| `:a-b` | Uses `--not-this` here | `--one <file>` `--two=x` |\n'
          '| `c` | Other | — |\n\n'
          '#### Sub-section\n\n| `:d` | Still inside | `--x` |\n\n'
          '### What each command does\n\n| `:e` | Not here | `--three` |\n',
      'The binary',
    );
    expect(rows, {
      'a-b': {'one', 'two'},
      'c': <String>{},
      'd': {'x'},
    });
    expect(cliTableRows('# x\n', 'The binary'), isNull);
  });

  test('AIBBAS-CLO-9: the definitions reader skips what precedes the '
      'definitions [2026-12-31]', () {
    expect(
      declaredCliCommands('Building package executable...\n$_definitions'),
      {
        'a': {'one', 'two'},
        'b': <String>{},
      },
    );
    expect(declaredCliCommands('no definitions'), isNull);
  });
}
