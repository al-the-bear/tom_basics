/// Literal text through the console-markdown rendering (build_tom
/// aft_kit_aljg-console-markdown-mangles-paths): console_markdown reads
/// `__x__` as underline, `*x*` as italic, `~x~` as subscript, so a path, glob
/// or id holding those characters came out changed (`src/__tests__/a.ts`
/// printed as `src/tests/a.ts`). Text marked literal ([consoleLiteral],
/// [markConsoleLiteral]) is written as it is, and the runner marks every item
/// message and error itself.
///
/// A code span is literal too (build_tom codespanlit1): its content as
/// written, without the backticks, dim when styled.
///
/// Test IDs: BLDBAS-LIT-1..11.
@TestOn('!browser')
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

const literalText = 'src/__tests__/a.ts lib/*.dart ~/x ^1^ x_y_z';

class _Fails extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Duplicate X-1: src/__tests__/a.ts:3 AND lib/*.dart:4',
      );
}

void main() {
  test('BLDBAS-LIT-1: the rendering changes unmarked text, the problem this '
      'exists for [2026-12-10]', () {
    expect(
      renderConsoleMarkdown('src/__tests__/a.ts', styled: false),
      isNot('src/__tests__/a.ts'),
    );
  });

  test('BLDBAS-LIT-2: marked text comes out as written, plain and styled, '
      'while the markup around it still renders [2026-12-10]', () {
    final marked = '**File:** ${markConsoleLiteral(literalText)} done';
    expect(
      renderConsoleMarkdown(marked, styled: false),
      'File: $literalText done',
    );
    final styled = renderConsoleMarkdown(marked, styled: true);
    expect(styled, contains(literalText));
    expect(styled, isNot(contains('**')));
    expect(styled, contains('\x1B['));
  });

  test('BLDBAS-LIT-3: consoleLiteral marks only where print is rendered; '
      'outside a zone the text is returned as it is [2026-12-10]', () {
    expect(consoleLiteral(literalText), literalText);
    final printed = <String>[];
    runZoned(
      () =>
          runWithConsoleMarkdownSync(() => print(consoleLiteral(literalText))),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    expect(printed, [literalText]);
  });

  test('BLDBAS-LIT-4: the console-markdown sink writes marked text as it is '
      '[2026-12-10]', () {
    final out = StringBuffer();
    ConsoleMarkdownSink(out, styled: false)
      ..writeln(markConsoleLiteral(literalText))
      ..write('*${markConsoleLiteral('a_b_c')}*');
    expect(out.toString(), '$literalText\na_b_c');
  });

  test('BLDBAS-LIT-5: the runner prints an item error as written, in its '
      'status line and in the summary [2026-12-10]', () async {
    final root = Directory.systemTemp.createTempSync('lit_runner_');
    addTearDown(() => root.deleteSync(recursive: true));
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    File(p.join(root.path, 'alpha', 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: alpha\n');
    final buffer = StringBuffer();
    await ToolRunner(
      tool: const ToolDefinition(
        name: 'lit',
        description: 'Fails with a path',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
        features: NavigationFeatures.all,
        commands: [
          CommandDefinition(
            name: 'check',
            description: 'Reports a path',
            requiresTraversal: true,
            supportsProjectTraversal: true,
            worksWithNatures: {DartProjectFolder},
          ),
        ],
      ),
      output: ConsoleMarkdownSink(buffer, styled: false),
      executors: {'check': _Fails()},
    ).runToCompletion(['-R', root.path, '-s', root.path, '-r', ':check']);
    final text = buffer.toString();
    expect(
      RegExp(
        RegExp.escape('src/__tests__/a.ts:3 AND lib/*.dart:4'),
      ).allMatches(text).length,
      2,
      reason: text,
    );
  });

  test('BLDBAS-LIT-6: a runner writing to a plain sink (a test buffer) gets '
      'no markers in its text [2026-12-10]', () async {
    final root = Directory.systemTemp.createTempSync('lit_plain_');
    addTearDown(() => root.deleteSync(recursive: true));
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    File(p.join(root.path, 'alpha', 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: alpha\n');
    final buffer = StringBuffer();
    await ToolRunner(
      tool: const ToolDefinition(
        name: 'lit',
        description: 'Fails with a path',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
        features: NavigationFeatures.all,
        commands: [
          CommandDefinition(
            name: 'check',
            description: 'Reports a path',
            requiresTraversal: true,
            supportsProjectTraversal: true,
            worksWithNatures: {DartProjectFolder},
          ),
        ],
      ),
      output: buffer,
      executors: {'check': _Fails()},
    ).runToCompletion(['-R', root.path, '-s', root.path, '-r', ':check']);
    expect(buffer.toString(), contains('src/__tests__/a.ts:3'));
    expect(buffer.toString(), isNot(contains('')));
  });
  test('BLDBAS-LIT-7: a code span is written as it is, without its '
      'backticks: no escape, no emphasis inside it [2026-12-13]', () {
    expect(
      renderConsoleMarkdown(
        r'path `C:\a\b` glob `lib/**/*.dart` test `src/__tests__/a.ts`',
        styled: false,
      ),
      r'path C:\a\b glob lib/**/*.dart test src/__tests__/a.ts',
    );
  });

  test('BLDBAS-LIT-8: styled, a code span keeps console_markdown\'s dim style '
      'around its literal content; the markup around it still renders '
      '[2026-12-13]', () {
    final out = renderConsoleMarkdown('**bold** `lib/**/*.dart`', styled: true);
    expect(out, contains('\x1B[2mlib/**/*.dart\x1B[22m'));
    expect(out, isNot(contains('**bold**')));
  });

  test('BLDBAS-LIT-9: an escaped backtick stays a backtick, a lone backtick '
      'stays as it is, and a literal marker inside a code span is still '
      'literal [2026-12-13]', () {
    expect(renderConsoleMarkdown(r'esc \`x\` y', styled: false), 'esc `x` y');
    expect(renderConsoleMarkdown("it`s fine", styled: false), "it`s fine");
    expect(
      renderConsoleMarkdown(
        'a `${markConsoleLiteral('x__y__z')}` b',
        styled: false,
      ),
      'a x__y__z b',
    );
  });

  test('BLDBAS-LIT-10: print inside runWithConsoleMarkdown writes a code span '
      'as it is [2026-12-13]', () async {
    final printed = <String>[];
    await runZoned(
      () => runWithConsoleMarkdown(() async {
        print(r'path `C:\a\b` glob `lib/**/*.dart`');
      }),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    expect(printed.map((l) => l.replaceAll(RegExp('\x1B\\[[0-9;]*m'), '')), [
      r'path C:\a\b glob lib/**/*.dart',
    ]);
  });

  test('BLDBAS-LIT-11: a backslash is an escape only before a character '
      'console markdown gives a meaning; a Windows path keeps its separators, '
      'also printed inside runWithConsoleMarkdown (build_tom genfresh1) '
      '[2026-12-29]', () async {
    String plain(String s) => renderConsoleMarkdown(s, styled: false);
    expect(
      plain(r'    stale  lib\src\bridges\cli_api_bridges.b.dart'),
      r'    stale  lib\src\bridges\cli_api_bridges.b.dart',
    );
    expect(
      plain(r"path = 'C:\Code\al_the_bear\tom_som_dart_scripting\pubspec.lock'"),
      r"path = 'C:\Code\al_the_bear\tom_som_dart_scripting\pubspec.lock'",
    );
    expect(plain(r'C:\'), r'C:\');
    expect(plain(r'**bold** at C:\x'), r'bold at C:\x');
    // The escapes still escape; an escaped backslash is one backslash.
    expect(plain(r'\*not italic\*'), '*not italic*');
    expect(plain(r'a\_b'), 'a_b');
    expect(plain(r'a\\b'), r'a\b');
    expect(plain(r'a\`b`'), 'a`b`');
    final printed = <String>[];
    await runZoned(
      () => runWithConsoleMarkdown(() async {
        print(r'  would change  lib\src\d4rt_bridges\x.b.dart');
      }),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    expect(printed.map((l) => l.replaceAll(RegExp('\x1B\\[[0-9;]*m'), '')), [
      r'  would change  lib\src\d4rt_bridges\x.b.dart',
    ]);
  });
}
