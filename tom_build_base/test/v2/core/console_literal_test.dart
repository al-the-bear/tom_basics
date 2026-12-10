/// Literal text through the console-markdown rendering (build_tom
/// aft_kit_aljg-console-markdown-mangles-paths): console_markdown reads
/// `__x__` as underline, `*x*` as italic, `~x~` as subscript, so a path, glob
/// or id holding those characters came out changed (`src/__tests__/a.ts`
/// printed as `src/tests/a.ts`). Text marked literal ([consoleLiteral],
/// [markConsoleLiteral]) is written as it is, and the runner marks every item
/// message and error itself.
///
/// Test IDs: BLDBAS-LIT-1..6.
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
}
