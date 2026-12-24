// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The Agent SDK side's values as a run error's cause (tom_llm's
/// [LlmCause]): what crosses from a session's isolate and stays in the trail
/// file, and what `tom_tool_installer_ui` words back into the reader's
/// language (webwork agentsdkreasons3).
///
/// An [AgentSdkMessage] is the cause `agentSdk.<code>` with its parameters;
/// the gate's [LlmUnavailability] is `llm.unavailable`, each transport an
/// `llm.unavailableTransport` with its own cause or sentence.
library;

import 'package:tom_llm/tom_llm.dart';

import 'agent_sdk_message.dart';

const String _agentSdkPrefix = 'agentSdk.';
const String _unavailableCode = 'llm.unavailable';
const String _transportCode = 'llm.unavailableTransport';

/// [value] as a run error's cause: an [AgentSdkMessage], an
/// [LlmUnavailability] whose transports' causes are messages, or an
/// [LlmCause] as it is. Null for anything else (a sentence has no cause).
LlmCause? agentSdkRunCause(Object? value) => switch (value) {
  AgentSdkMessage() => LlmCause('$_agentSdkPrefix${value.code.name}', {
    for (final e in value.params.entries) e.key: _toCauseParam(e.value),
  }),
  LlmUnavailability(:final failures) => LlmCause(_unavailableCode, {
    'failures': [
      for (final f in failures)
        LlmCause(_transportCode, {
          'transport': f.transportId,
          'cause': agentSdkRunCause(f.cause),
          'reason': f.reason,
        }),
    ],
  }),
  LlmCause() => value,
  _ => null,
};

/// The value [cause] stands for: an [AgentSdkMessage] or an
/// [LlmUnavailability]. Null for a cause of another vocabulary, or a code
/// this version does not know (a newer side's).
Object? agentSdkFromRunCause(LlmCause cause) {
  if (cause.code == _unavailableCode) return _unavailability(cause);
  if (!cause.code.startsWith(_agentSdkPrefix)) return null;
  final name = cause.code.substring(_agentSdkPrefix.length);
  final code = AgentSdkMessageCode.values
      .where((c) => c.name == name)
      .firstOrNull;
  if (code == null) return null;
  return AgentSdkMessage(code, {
    for (final e in cause.params.entries) e.key: _fromCauseParam(e.value),
  });
}

Object? _toCauseParam(Object? value) => switch (value) {
  AgentSdkMessage() => agentSdkRunCause(value),
  Set() => [for (final v in value) _toCauseParam(v)],
  List() => [for (final v in value) _toCauseParam(v)],
  Map() => {for (final e in value.entries) '${e.key}': _toCauseParam(e.value)},
  _ => value,
};

Object? _fromCauseParam(Object? value) => switch (value) {
  LlmCause() => agentSdkFromRunCause(value) ?? value,
  List() => [for (final v in value) _fromCauseParam(v)],
  Map() => {for (final e in value.entries) e.key: _fromCauseParam(e.value)},
  _ => value,
};

LlmUnavailability _unavailability(LlmCause cause) => LlmUnavailability([
  for (final f in (cause.params['failures'] as List? ?? const []))
    if (f is LlmCause && f.code == _transportCode)
      LlmUnavailableTransport(
        transportId: '${f.params['transport']}',
        cause: switch (f.params['cause']) {
          final LlmCause inner => agentSdkFromRunCause(inner) ?? inner,
          _ => null,
        },
        reason: f.params['reason'] as String?,
      ),
]);
