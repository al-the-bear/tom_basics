/// `tom_attention`: post an item to the Q&A editor's Needs attention tab from
/// a script, and wait for the user's reaction (build_tom tomattn1). The
/// library behind it is [TomAttention].
library;

import 'dart:io';

import '../v2/core/cli_arg_parser.dart';
import '../v2/core/command_definition.dart';
import '../v2/core/command_executor.dart';
import '../v2/core/option_definition.dart';
import '../v2/core/tool_definition.dart';
import '../v2/core/tool_runner.dart';
import 'attention_store.dart';

/// The version `tom_attention` reports: the tom_build_base release it is in.
const String tomAttentionVersion = '2.70.0';

/// Exit code of `wait` / `post --wait` when the timeout passed unanswered.
const int attentionExitTimedOut = 3;

/// Exit code of `wait` / `post --wait` when the item was closed unanswered.
const int attentionExitClosed = 4;

const Map<int, String> _waitExitCodes = {
  0: 'answered: the chosen action\'s id (or `dismiss`) is printed',
  1: 'an error (no such item, the store cannot be written)',
  2: 'a usage error',
  attentionExitTimedOut: 'the timeout passed without an answer',
  attentionExitClosed: 'the item was closed without an answer',
};

const _timeoutOption = OptionDefinition.option(
  name: 'timeout',
  description:
      'Stop waiting after this long: seconds, or with a unit (`90s`, `10m`, '
      '`2h`); default: wait for ever',
  valueName: 'duration',
);

/// The `tom_attention` tool.
const ToolDefinition tomAttentionTool = ToolDefinition(
  name: 'tom_attention',
  description:
      'Post an item to the Needs attention tab of the Tom AI Q&A editor '
      '(`~/.tom/attention`) and wait for the user\'s reaction',
  version: tomAttentionVersion,
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.minimal,
  prefixlessCommands: true,
  strictCommandOptions: true,
  usageErrorExitCode: 2,
  commands: [
    CommandDefinition(
      name: 'post',
      description:
          'Post an item and print its id. With `--wait` the run is blocked '
          'until the user reacts: the chosen action\'s id is printed, the id '
          'of the item goes to stderr, and the item is closed afterwards',
      requiresTraversal: false,
      supportsProjectTraversal: false,
      options: [
        OptionDefinition.option(
          name: 'title',
          description: 'One line: what needs the user',
          valueName: 'text',
          mandatory: true,
        ),
        OptionDefinition.option(
          name: 'text',
          description: 'The details, Markdown',
          valueName: 'markdown',
        ),
        OptionDefinition.flag(
          name: 'wait',
          description:
              'Block until the user reacts (`mode: wait`) and print the '
              'chosen action; without it the item is recorded for later',
        ),
        _timeoutOption,
        OptionDefinition.multi(
          name: 'action',
          description:
              'A button, `id:label:kind[:value]`; kind `answer`, `run` / '
              '`copy` (value: the command), `queueTodo` (value: '
              '`<quest>/<todo id>`), `sendPrompt` (value: the prompt). '
              'Repeatable; Dismiss is always there',
          valueName: 'spec',
        ),
        OptionDefinition.option(
          name: 'quest',
          description:
              'The quest the item comes from (a `sendPrompt` goes there)',
          valueName: 'quest',
        ),
        OptionDefinition.option(
          name: 'run',
          description:
              'The run the item comes from (a `sendPrompt` goes there)',
          valueName: 'run',
        ),
        OptionDefinition.option(
          name: 'script',
          description:
              'The program named as the source (default: tom_attention)',
          valueName: 'name',
        ),
      ],
      examples: [
        'tom_attention post --title "Clear the stale Flutter lock" --action copy:Copy the command:copy:rm -f /opt/flutter/bin/cache/lockfile',
        'tom_attention post --wait --timeout 30m --title "Go on?" --action yes:Yes:answer --action no:No:answer',
      ],
      exitCodes: _waitExitCodes,
    ),
    CommandDefinition(
      name: 'wait',
      description:
          'Wait for the user\'s reaction to item <id> and print the chosen '
          'action\'s id; the item stays open (close it with `close`)',
      requiresTraversal: false,
      supportsProjectTraversal: false,
      options: [_timeoutOption],
      examples: ['tom_attention wait att-261215-101500-k3f9 --timeout 10m'],
      exitCodes: _waitExitCodes,
    ),
    CommandDefinition(
      name: 'close',
      description: 'Close item <id>: it leaves the Needs attention tab',
      requiresTraversal: false,
      supportsProjectTraversal: false,
      examples: ['tom_attention close att-261215-101500-k3f9'],
    ),
    CommandDefinition(
      name: 'list',
      description:
          'List the open items, newest first: id, mode, answer (or -), title, '
          'tab-separated',
      requiresTraversal: false,
      supportsProjectTraversal: false,
      options: [
        OptionDefinition.flag(
          name: 'all',
          description: 'Also the closed items',
        ),
      ],
    ),
  ],
  helpFooter:
      'The store is `~/.tom/attention` (`%USERPROFILE%\\.tom\\attention` on '
      'Windows; `TOM_ATTENTION_DIR` overrides it), the format of the Tom AI '
      'extension\'s `doc/needs_attention_store.md`. From Dart use '
      '`TomAttention` of package:tom_build_base.',
);

/// Reads `90`, `90s`, `10m`, `2h` as a duration; throws [FormatException].
Duration parseAttentionTimeout(String text) {
  final m = RegExp(r'^(\d+)([smh]?)$').firstMatch(text.trim());
  if (m == null) {
    throw FormatException(
      'a timeout is seconds or a number with s, m or h: "$text"',
    );
  }
  final n = int.parse(m[1]!);
  return switch (m[2]) {
    'm' => Duration(minutes: n),
    'h' => Duration(hours: n),
    _ => Duration(seconds: n),
  };
}

/// Reads `id:label:kind[:value]` (the value may hold colons).
AttentionAction parseAttentionActionSpec(String spec) {
  final parts = spec.split(':');
  if (parts.length < 3) {
    throw AttentionException('an action is id:label:kind[:value], not "$spec"');
  }
  final (id, label, kind) = (parts[0], parts[1], parts[2]);
  final value = parts.length > 3 ? parts.sublist(3).join(':') : '';
  final action = switch (kind) {
    'answer' => AttentionAction.answer(id, label),
    'run' => AttentionAction.run(id, label, command: value),
    'copy' => AttentionAction.copy(id, label, command: value),
    'queueTodo' => AttentionAction.queueTodo(id, label, todo: value),
    'sendPrompt' => AttentionAction.sendPrompt(id, label, prompt: value),
    _ => throw AttentionException(
      'action $id: kind is answer, run, copy, queueTodo or sendPrompt, not "$kind"',
    ),
  };
  action.validate();
  return action;
}

/// The executors of [tomAttentionTool] on [store] (default: the store of
/// this machine).
Map<String, CommandExecutor> createTomAttentionExecutors({
  TomAttention Function()? store,
}) {
  final open = store ?? () => TomAttention(script: 'tom_attention');
  CommandExecutor command(Future<ToolResult> Function(CliArgs args) body) =>
      CallbackExecutor(
        onExecute: (context, _) async =>
            ItemResult.success(path: context.path, name: context.name),
        onExecuteWithoutTraversal: (args) async {
          try {
            return await body(args);
          } on AttentionException catch (e) {
            return ToolResult.failure(e.message, exitCode: 1);
          } on FormatException catch (e) {
            return ToolResult.failure(e.message, exitCode: 2);
          } on FileSystemException catch (e) {
            return ToolResult.failure(
              'the store: ${e.message} ${e.path ?? ''}',
              exitCode: 1,
            );
          }
        },
      );

  return {
    'post': command((args) async {
      final o = args.optionsFor('post');
      final specs = switch (o['action']) {
        final List<dynamic> l => l.map((e) => '$e'),
        final String s => [s],
        _ => const <String>[],
      };
      final wait = o['wait'] == true;
      final timeout = o['timeout'] is String
          ? parseAttentionTimeout(o['timeout'] as String)
          : null;
      if (timeout != null && !wait) {
        throw const FormatException('`--timeout` goes with `--wait`');
      }
      final named = o['script'] is String ? o['script'] as String : null;
      final attention = named == null ? open() : _withScript(open(), named);
      final id = attention.post(
        title: '${o['title']}',
        text: o['text'] is String ? o['text'] as String : '',
        mode: wait ? AttentionMode.wait : AttentionMode.notify,
        actions: [for (final s in specs) parseAttentionActionSpec(s)],
        quest: o['quest'] is String ? o['quest'] as String : null,
        run: o['run'] is String ? o['run'] as String : null,
      );
      if (!wait) {
        print(id);
        return const ToolResult.success();
      }
      stderr.writeln('posted $id');
      final result = await attention.waitForAnswer(id, timeout: timeout);
      attention.close(id);
      return _waitResult(id, result);
    }),
    'wait': command((args) async {
      final id = _id(args, 'wait');
      final o = args.optionsFor('wait');
      final timeout = o['timeout'] is String
          ? parseAttentionTimeout(o['timeout'] as String)
          : null;
      return _waitResult(id, await open().waitForAnswer(id, timeout: timeout));
    }),
    'close': command((args) async {
      final id = _id(args, 'close');
      if (!open().close(id)) {
        return ToolResult.failure('item $id is not open', exitCode: 1);
      }
      return const ToolResult.success();
    }),
    'list': command((args) async {
      final all = args.optionsFor('list')['all'] == true;
      for (final e in open().list(includeClosed: all)) {
        final state = e.answer?.action ?? (e.closed ? 'closed' : '-');
        print('${e.item.id}\t${e.item.mode.name}\t$state\t${e.item.title}');
      }
      return const ToolResult.success();
    }),
  };
}

TomAttention _withScript(TomAttention store, String script) => TomAttention(
  root: store.root,
  script: script,
  host: store.host,
  pollInterval: store.pollInterval,
);

String _id(CliArgs args, String command) {
  final positional =
      args.commandArgs[command]?.positionalArgs ?? args.positionalArgs;
  if (positional.length != 1) {
    throw FormatException(
      '`$command` takes one item id, not ${positional.length}',
    );
  }
  return positional.single;
}

ToolResult _waitResult(String id, AttentionWaitResult result) {
  switch (result.outcome) {
    case AttentionWaitOutcome.answered:
      print(result.answer!.action);
      return const ToolResult.success();
    case AttentionWaitOutcome.timedOut:
      return ToolResult.failure(
        'no answer to $id in time',
        exitCode: attentionExitTimedOut,
      );
    case AttentionWaitOutcome.closed:
      return ToolResult.failure(
        'item $id was closed without an answer',
        exitCode: attentionExitClosed,
      );
  }
}
