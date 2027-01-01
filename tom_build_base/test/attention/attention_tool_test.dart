import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/src/attention/attention_store.dart';
import 'package:tom_build_base/src/attention/attention_tool.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../fixtures/compiled_tool.dart';

/// `tom_attention`: the command line of the Needs-attention store (build_tom
/// tomattn1).
///
/// Test IDs: BLDBAS-ATTCMD-1..9.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('bb_attcmd_'));
  tearDown(() => root.deleteSync(recursive: true));

  TomAttention store() => TomAttention(
    root: root.path,
    script: 'tom_attention',
    pollInterval: const Duration(milliseconds: 20),
  );

  /// Runs `tom_attention <args>`; answers the result and what it printed.
  Future<(ToolResult, List<String>, String)> run(List<String> args) async {
    final printed = <String>[];
    final errors = StringBuffer();
    final result = await runZoned(
      () => ToolRunner(
        tool: tomAttentionTool,
        executors: createTomAttentionExecutors(store: store),
        output: StringBuffer(),
        errorOutput: errors,
      ).run(args),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    return (result, printed, errors.toString());
  }

  void answer(String id, String action) =>
      File(p.join(root.path, 'answers', '$id.json'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'id': id,
            'action': action,
            'at': DateTime.now().toUtc().toIso8601String(),
            'by': {'window': 'w', 'host': 'h'},
          }),
        );

  test('BLDBAS-ATTCMD-1: post writes the item and prints its id; an action '
      'spec\'s value may hold colons [2026-12-15]', () async {
    final (result, printed, _) = await run([
      'post',
      '--title',
      'Clear the lock',
      '--text',
      'It is **stale**.',
      '--quest',
      'tom_secrets_manager',
      '--action',
      'keep:Keep waiting:answer',
      '--action',
      'clear:Clear it:run:rm -f C:/x:y',
      '--action',
      'todo:Queue the fix:queueTodo:build_tom/fix1_x',
    ]);
    expect(result.success, isTrue, reason: '${result.errorMessage}');
    final id = printed.single;
    final item = store().item(id)!;
    expect(item.title, 'Clear the lock');
    expect(item.text, 'It is **stale**.');
    expect(item.mode, AttentionMode.notify);
    expect(item.source.script, 'tom_attention');
    expect(item.source.quest, 'tom_secrets_manager');
    expect(item.actions.map((a) => a.kind.name), [
      'answer',
      'run',
      'queueTodo',
    ]);
    expect(item.actions[1].command, 'rm -f C:/x:y');
    expect(item.actions[2].todo, 'build_tom/fix1_x');
  });

  test('BLDBAS-ATTCMD-2: post --wait blocks until the user reacts, prints the '
      'chosen action and closes the item [2026-12-15]', () async {
    final posting = run([
      'post',
      '--wait',
      '--title',
      'Go on?',
      '--action',
      'yes:Yes:answer',
    ]);
    // The item appears; answer it as a window would.
    String? id;
    for (var i = 0; i < 100 && id == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      id = store().list().firstOrNull?.item.id;
    }
    expect(id, isNotNull);
    expect(store().item(id!)!.mode, AttentionMode.wait);
    answer(id, 'yes');
    final (result, printed, _) = await posting;
    expect(result.success, isTrue, reason: '${result.errorMessage}');
    expect(printed, ['yes']);
    expect(store().item(id)!.closed, isTrue);
  });

  test('BLDBAS-ATTCMD-3: post --wait --timeout ends with exit 3 and closes the '
      'item; --timeout without --wait is a usage error [2026-12-15]', () async {
    final (result, printed, _) = await run([
      'post',
      '--wait',
      '--timeout',
      '1s',
      '--title',
      'Nobody answers',
    ]);
    expect(result.exitCode, attentionExitTimedOut);
    expect(printed, isEmpty);
    expect(store().list(), isEmpty, reason: 'closed after the timeout');

    final (usage, _, _) = await run([
      'post',
      '--timeout',
      '1s',
      '--title',
      'T',
    ]);
    expect(usage.exitCode, 2);
  });

  test('BLDBAS-ATTCMD-4: wait <id> prints the action and leaves the item open '
      '(exit 0); a timeout exits 3, a closed item 4, an unknown id 1 '
      '[2026-12-15]', () async {
    final id = store().post(title: 'Choose', mode: AttentionMode.wait);
    final waiting = run(['wait', id]);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    answer(id, 'dismiss');
    final (answered, printed, _) = await waiting;
    expect(answered.success, isTrue);
    expect(printed, ['dismiss']);
    expect(store().item(id)!.closed, isFalse, reason: '`wait` does not close');

    final other = store().post(title: 'Silent', mode: AttentionMode.wait);
    expect(
      (await run(['wait', other, '--timeout', '1'])).$1.exitCode,
      attentionExitTimedOut,
    );
    store().close(other);
    expect((await run(['wait', other])).$1.exitCode, attentionExitClosed);
    expect((await run(['wait', 'att-000000-000000-none'])).$1.exitCode, 1);
  });

  test('BLDBAS-ATTCMD-5: close <id> closes an open item; a second close fails '
      '[2026-12-15]', () async {
    final id = store().post(title: 'Done');
    expect((await run(['close', id])).$1.success, isTrue);
    expect(store().item(id)!.closed, isTrue);
    expect((await run(['close', id])).$1.exitCode, 1);
  });

  test('BLDBAS-ATTCMD-6: list prints the open items tab-separated, newest '
      'first; --all adds the closed ones [2026-12-15]', () async {
    final a = store().post(title: 'First', id: 'att-261215-090000-aaaa');
    final b = store().post(
      title: 'Second',
      id: 'att-261215-090001-bbbb',
      mode: AttentionMode.wait,
    );
    answer(b, 'yes');
    store().close(a);
    final (_, open, _) = await run(['list']);
    expect(open, ['$b\twait\tyes\tSecond']);
    final (_, all, _) = await run(['list', '--all']);
    expect(all.toSet(), {'$b\twait\tyes\tSecond', '$a\tnotify\tclosed\tFirst'});
  });

  test(
    'BLDBAS-ATTCMD-7: usage errors exit 2: post without --title, an option '
    'of another command, a bad action spec or timeout [2026-12-15]',
    () async {
      expect((await run(['post'])).$1.exitCode, 2);
      expect((await run(['post', '--title', 'T', '--all'])).$1.exitCode, 2);
      expect((await run(['wait', 'x', '--timeout', 'soon'])).$1.exitCode, 2);
      expect((await run(['wait'])).$1.exitCode, 2);
      // A malformed action is refused by the format (exit 1), nothing written.
      expect(
        (await run([
          'post',
          '--title',
          'T',
          '--action',
          'a:A:run',
        ])).$1.exitCode,
        1,
      );
      expect(store().list(), isEmpty);
    },
  );

  group('the compiled command', () {
    late CompiledTool tool;
    setUpAll(
      () async => tool = await CompiledTool.compile('bin/tom_attention.dart'),
    );
    tearDownAll(() => tool.delete());

    test('BLDBAS-ATTCMD-8: as a process: post prints the id on stdout, wait '
        'prints the answer, exit codes as documented; the store follows '
        'TOM_ATTENTION_DIR; --version names the tom_build_base release '
        '[2026-12-15]', () async {
      final env = {'TOM_ATTENTION_DIR': root.path, 'NO_COLOR': '1'};
      final posted = await Process.run(tool.path, [
        'post',
        '--title',
        'From a script',
        '--action',
        'ok:OK:answer',
      ], environment: env);
      expect(posted.exitCode, 0, reason: '${posted.stderr}');
      final id = '${posted.stdout}'.trim();
      expect(File(p.join(root.path, 'items', '$id.json')).existsSync(), isTrue);

      answer(id, 'ok');
      final waited = await Process.run(tool.path, [
        'wait',
        id,
        '--timeout',
        '5',
      ], environment: env);
      expect(waited.exitCode, 0, reason: '${waited.stderr}');
      expect('${waited.stdout}'.trim(), 'ok');

      final silent = store().post(title: 'Silent', mode: AttentionMode.wait);
      final timedOut = await Process.run(tool.path, [
        'wait',
        silent,
        '--timeout',
        '1',
      ], environment: env);
      expect(timedOut.exitCode, attentionExitTimedOut);

      final usage = await Process.run(tool.path, ['post'], environment: env);
      expect(usage.exitCode, 2);

      final version = await Process.run(tool.path, [
        '--version',
      ], environment: env);
      expect('${version.stdout}', contains(tomAttentionVersion));
    }, timeout: const Timeout(Duration(minutes: 3)));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('BLDBAS-ATTCMD-9: tom_attention reports the tom_build_base version of '
      'the pubspec [2026-12-15]', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*(\S+)',
      multiLine: true,
    ).firstMatch(pubspec)![1];
    expect(tomAttentionVersion, version);
  });
}
