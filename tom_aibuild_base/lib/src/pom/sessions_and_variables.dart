/// The named sessions and the machine-local state of the windows — the Dart
/// side of the TypeScript API's `sessions` and `chatVariables` modules, in
/// the extension's formats (`services/agentSdkSessionStore.ts`,
/// `managers/chatVariablesStore.ts`, `utils/panelYamlStore.ts`,
/// `utils/timedStore.ts`, `utils/windowHeartbeat.ts`). Every write is a
/// [lockedRewrite]: the lock, the revision stamp, a stale writer refused
/// (decision DP-part-ts-api-4), so two windows, or a window and agentkit,
/// never lose each other's change.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

import 'locked_write.dart';
import 'record_files.dart';

// ── Sessions ─────────────────────────────────────────────────────────────────

/// The suffix of a session file.
const sessionSuffix = '.session.json';

/// A session name: letters, digits, `_` and `-`, starting with a letter or
/// digit; a run's session adds `@<run>`.
final RegExp sessionNamePattern = RegExp(
  r'^[A-Za-z0-9][A-Za-z0-9_-]*(?:@[A-Za-z0-9][A-Za-z0-9_-]*)?$',
);

final _sessionCodec = RecordCodec<Session>(
  Session.fromJson,
  (r) => r.validate(),
);

/// The named sessions of the quests on one host:
/// `_ai/quests/<quest>/history/<host>/<session>.session.json`.
class PomSessions {
  /// The sessions below the `_ai` folder [aiFolder] of [host].
  PomSessions(this.aiFolder, {required this.host});

  final String aiFolder;

  /// This machine: whose sessions are read and written, and the lock holder.
  final String host;

  /// The folder of [forHost]'s sessions of [quest] (default this machine's).
  String folder(String quest, {String? forHost}) =>
      p.join(aiFolder, 'quests', quest, 'history', forHost ?? host);

  /// The file of session [session]; a name that is no session name is
  /// refused.
  String file(String quest, String session, {String? forHost}) {
    if (!sessionNamePattern.hasMatch(session)) {
      throw ArgumentError.value(session, 'session', 'no session name');
    }
    return p.join(folder(quest, forHost: forHost), '$session$sessionSuffix');
  }

  /// The session names of [quest] on [forHost] (default this machine's),
  /// sorted.
  List<String> list(String quest, {String? forHost}) {
    final dir = Directory(folder(quest, forHost: forHost));
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync().whereType<File>())
        if (p.basename(f.path) case final n
            when n.endsWith(sessionSuffix) && !n.startsWith('.'))
          n.substring(0, n.length - sessionSuffix.length),
    ].where(sessionNamePattern.hasMatch).toList()..sort();
  }

  /// Session [session] of [quest] on this host, read.
  RecordRead<Session> read(String quest, String session) =>
      readRecordFile(file(quest, session), _sessionCodec);

  static Map<String, Object?> _stamped(
    Map<String, Object?> json,
    DateTime now, {
    required bool created,
  }) {
    final at = now.toUtc().toIso8601String();
    return {
      ...json,
      if (created && !json.containsKey('createdAt')) 'createdAt': at,
      'updatedAt': at,
    };
  }

  /// Writes session [session] of [quest] on this host as [record] (the whole
  /// file, `updatedAt` stamped, `createdAt` on a new one). [createOnly]
  /// creates a new session only.
  RecordWriteResult write(
    String quest,
    String session,
    Map<String, Object?> record, {
    String? expectedRevision,
    bool createOnly = false,
    DateTime? now,
    Duration? lockWait,
  }) => lockedRewrite(
    file(quest, session),
    _sessionCodec,
    (current) =>
        _stamped(record, now ?? DateTime.now(), created: current == null),
    format: RunningStateFormat.json,
    lockHost: host,
    expectedRevision: expectedRevision,
    createOnly: createOnly,
    lockWait: lockWait,
  );

  /// Changes session [session] under the lock: [change] gets it as it is now
  /// and answers the new record (null: no change); `missing` when there is
  /// no such session.
  RecordWriteResult update(
    String quest,
    String session,
    Map<String, Object?>? Function(Map<String, Object?> current) change, {
    String? expectedRevision,
    DateTime? now,
    Duration? lockWait,
  }) {
    final path = file(quest, session);
    var missing = false;
    final result = lockedRewrite(
      path,
      _sessionCodec,
      (current) {
        if (current == null) {
          missing = true;
          return keepRunningState;
        }
        final next = change(current);
        return next == null
            ? keepRunningState
            : _stamped(next, now ?? DateTime.now(), created: false);
      },
      format: RunningStateFormat.json,
      lockHost: host,
      expectedRevision: expectedRevision,
      lockWait: lockWait,
    );
    return missing
        ? RecordWriteResult(
            ok: false,
            path: path,
            code: 'missing',
            error: '$path does not exist',
          )
        : result;
  }

  /// Deletes session [session]'s file under the lock (only the
  /// `.session.json`; a history folder beside it stays).
  RecordWriteResult delete(
    String quest,
    String session, {
    String? expectedRevision,
  }) => lockedRewrite(
    file(quest, session),
    _sessionCodec,
    (_) => null,
    format: RunningStateFormat.json,
    lockHost: host,
    expectedRevision: expectedRevision,
  );
}

// ── Chat variables ───────────────────────────────────────────────────────────

/// The chat variables every window keeps, beside the custom ones.
const builtInChatVariables = [
  'quest',
  'role',
  'activeProjects',
  'todo',
  'todoFile',
];

/// The change log keeps this many entries.
const chatVariableChangeLogMax = 100;

/// The run whose custom variables live in the window's own file.
const defaultChatRun = 'default';

/// Who set a chat variable.
enum ChatVariableSource { user, localLlm, agent, anthropic, mcp }

final _windowSetCodec = RecordCodec<ChatVariablesWindowSet>(
  ChatVariablesWindowSet.fromJson,
  (r) => r.validate(),
);
final _runSetCodec = RecordCodec<ChatVariablesRunSet>(
  ChatVariablesRunSet.fromJson,
  (r) => r.validate(),
);

const Map<String, Object?> _emptyWindowSet = {
  'quest': '',
  'role': '',
  'activeProjects': <Object?>[],
  'todo': '',
  'todoFile': 'all',
  'custom': <String, Object?>{},
  'changeLog': <Object?>[],
};

/// A file of the machine-local state in `_ai/local/`: where it is, the
/// class it reads into and how it is written.
class LocalStateKind<T> {
  const LocalStateKind._(this.codec, this.format, this._file);

  /// `<workspace>.<section>.prompt-panel.yaml`; names: workspace, section.
  static final promptPanel = LocalStateKind<PromptPanelState>._(
    RecordCodec(PromptPanelState.fromJson, (r) => r.validate()),
    RunningStateFormat.yaml,
    (names, host) => '${names[0]}.${names[1]}.prompt-panel.yaml',
  );

  /// `<workspace>.chatvars.yaml`; names: workspace.
  static final chatVariablesPanel = LocalStateKind<ChatVariablesPanelState>._(
    RecordCodec(ChatVariablesPanelState.fromJson, (r) => r.validate()),
    RunningStateFormat.yaml,
    (names, host) => '${names[0]}.chatvars.yaml',
  );

  /// `<host>_<workspace>.timed.yaml`; names: workspace (and a host).
  static final timedRequests = LocalStateKind<TimedRequestStore>._(
    RecordCodec(TimedRequestStore.fromJson, (r) => r.validate()),
    RunningStateFormat.yaml,
    (names, host) =>
        '${names.length > 1 ? names[1] : host}_${names[0]}.timed.yaml',
  );

  /// `<window>.window-state.json`; names: window.
  static final windowState = LocalStateKind<WindowState>._(
    RecordCodec(WindowState.fromJson, (r) => r.validate()),
    RunningStateFormat.json,
    (names, host) => '${names[0]}.window-state.json',
  );

  final RecordCodec<T> codec;
  final RunningStateFormat format;
  final String Function(List<String> names, String host) _file;

  /// The file's name for [names] on [host].
  String fileName(List<String> names, String host) => _file(names, host);
}

/// The chat variables (`_ai/chat_variables/`) and the panel state
/// (`_ai/local/`) of one host's windows: machine-local, not tracked.
class PomMachineState {
  /// The machine-local state below [aiFolder] of [host].
  PomMachineState(this.aiFolder, {required this.host});

  final String aiFolder;

  /// This machine: whose files are read and written, and the lock holder.
  final String host;

  /// `_ai/chat_variables`.
  String get chatVariablesFolder => p.join(aiFolder, 'chat_variables');

  /// `_ai/local`.
  String get localFolder => p.join(aiFolder, 'local');

  /// The window's chat variables file of [workspace] on [forHost] (default
  /// this machine's).
  String chatVariablesFile(String workspace, {String? forHost}) => p.join(
    chatVariablesFolder,
    '$workspace.${forHost ?? host}.chatvariable.yaml',
  );

  /// A run's custom chat variables file; the default run's are in the
  /// window's own file.
  String chatVariablesRunFile(
    String workspace,
    String run, {
    String? forHost,
  }) => run == defaultChatRun
      ? chatVariablesFile(workspace, forHost: forHost)
      : p.join(
          chatVariablesFolder,
          '$workspace.${forHost ?? host}.$run.chatvariable.yaml',
        );

  /// The window's chat variables of [workspace] on this host.
  RecordRead<ChatVariablesWindowSet> readChatVariables(String workspace) =>
      readRecordFile(chatVariablesFile(workspace), _windowSetCodec);

  /// Run [run]'s custom chat variables (not the default run: its are in the
  /// window's file).
  RecordRead<ChatVariablesRunSet> readRunChatVariables(
    String workspace,
    String run,
  ) => readRecordFile(chatVariablesRunFile(workspace, run), _runSetCodec);

  /// Sets chat variables of [workspace] on this host under the lock: each
  /// key of [changes] to its value (null or `''` removes a custom one);
  /// built-in keys in the window's file, custom keys in [run]'s set (the
  /// default run: the window's file). Each change is logged in the window's
  /// change log (the last [chatVariableChangeLogMax] kept).
  RecordWriteResult setChatVariables(
    String workspace,
    Map<String, Object?> changes, {
    required ChatVariableSource source,
    String run = defaultChatRun,
    String? requestId,
    DateTime? now,
    String? expectedRevision,
    Duration? lockWait,
  }) {
    final at = (now ?? DateTime.now()).toUtc().toIso8601String();
    final custom = [
      for (final e in changes.entries)
        if (!builtInChatVariables.contains(e.key)) e,
    ];
    final log = <Map<String, Object?>>[];
    Map<String, Object?> entry(String key, Object? old, Object? value) => {
      'timestamp': at,
      'key': key,
      'oldValue': old,
      'newValue': value,
      'source': source.name,
      'requestId': ?requestId,
      if (run != defaultChatRun && !builtInChatVariables.contains(key))
        'run': run,
    };
    String? asValue(Object? v) => v == null || v == '' ? null : '$v';
    // A run's custom set first (its own file), then the window's file with
    // the built-ins and the log.
    if (run != defaultChatRun && custom.isNotEmpty) {
      final runResult = lockedRewrite(
        chatVariablesRunFile(workspace, run),
        _runSetCodec,
        (current) {
          final set = Map<String, Object?>.of(
            (current?['custom'] as Map?)?.cast<String, Object?>() ?? const {},
          );
          for (final e in custom) {
            final old = set[e.key] ?? '';
            final value = asValue(e.value);
            value == null ? set.remove(e.key) : set[e.key] = value;
            log.add(entry(e.key, old, set[e.key] ?? ''));
          }
          return {'run': run, 'custom': set};
        },
        format: RunningStateFormat.chatVariablesYaml,
        lockHost: host,
        lockWait: lockWait,
      );
      if (!runResult.ok) return runResult;
    }
    return lockedRewrite(
      chatVariablesFile(workspace),
      _windowSetCodec,
      (current) {
        final set = {..._emptyWindowSet, ...?current};
        final customSet = Map<String, Object?>.of(
          (set['custom'] as Map?)?.cast<String, Object?>() ?? const {},
        );
        for (final e in changes.entries) {
          if (builtInChatVariables.contains(e.key)) {
            final old = set[e.key];
            set[e.key] = switch (e.key) {
              'activeProjects' =>
                e.value is List
                    ? [for (final x in e.value as List) '$x']
                    : <String>[],
              'todoFile' => '${e.value ?? 'all'}',
              _ => '${e.value ?? ''}',
            };
            log.add(entry(e.key, old, set[e.key]));
          } else if (run == defaultChatRun) {
            final old = customSet[e.key] ?? '';
            final value = asValue(e.value);
            value == null ? customSet.remove(e.key) : customSet[e.key] = value;
            log.add(entry(e.key, old, customSet[e.key] ?? ''));
          }
        }
        set['custom'] = customSet;
        final all = [...(set['changeLog'] as List?) ?? const [], ...log];
        set['changeLog'] = all.length > chatVariableChangeLogMax
            ? all.sublist(all.length - chatVariableChangeLogMax)
            : all;
        return set;
      },
      format: RunningStateFormat.chatVariablesYaml,
      lockHost: host,
      expectedRevision: expectedRevision,
      lockWait: lockWait,
    );
  }

  /// The file of a machine-local state [kind] for [names] (see each kind).
  String localStateFile<T>(LocalStateKind<T> kind, List<String> names) =>
      p.join(localFolder, kind.fileName(names, host));

  /// A machine-local state file, read.
  RecordRead<T> readLocalState<T>(LocalStateKind<T> kind, List<String> names) =>
      readRecordFile(localStateFile(kind, names), kind.codec);

  /// Changes a machine-local state file under the lock: [change] gets it as
  /// it is now (null without a file) and answers the new state
  /// ([keepRunningState]: no change; null deletes the file).
  RecordWriteResult updateLocalState<T>(
    LocalStateKind<T> kind,
    List<String> names,
    RunningStateChange change, {
    String? expectedRevision,
    Duration? lockWait,
  }) => lockedRewrite(
    localStateFile(kind, names),
    kind.codec,
    change,
    format: kind.format,
    lockHost: host,
    expectedRevision: expectedRevision,
    lockWait: lockWait,
  );
}
