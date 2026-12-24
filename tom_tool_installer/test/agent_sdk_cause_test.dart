// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The Agent SDK side's values as a run error's cause (webwork
/// agentsdkreasons3): an [AgentSdkMessage] and the gate's [LlmUnavailability]
/// become an [LlmCause] that crosses an isolate and the trail file, and come
/// back as the same values for the view to word.
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:tom_llm/tom_llm.dart';
import 'package:tom_tool_installer/tom_tool_installer.dart';

LlmCause _wire(LlmCause cause) => LlmCause.fromMap(
  (jsonDecode(jsonEncode(cause.toMap())) as Map).cast<String, Object?>(),
);

void main() {
  test('AGENTCAUSE-1: every code round-trips as a cause', () {
    for (final code in AgentSdkMessageCode.values) {
      final message = AgentSdkMessage(code, {'n': 1, 'session': 'chat'});
      final cause = agentSdkRunCause(message)!;
      expect(cause.code, 'agentSdk.${code.name}');
      expect(agentSdkFromRunCause(_wire(cause)), message, reason: code.name);
    }
  });

  test(
    'AGENTCAUSE-2: findings, nested messages and sets keep their values',
    () {
      const findings = [LlmNodePathEmpty(), LlmNodeGiven('/x/node')];
      final message = AgentSdkMessage(AgentSdkMessageCode.nodeMissing, {
        'floor': 20,
        'findings': findings,
        'inner': const AgentSdkMessage(AgentSdkMessageCode.noServerReachable),
        'ports': {19900, 19901},
      });
      final back =
          agentSdkFromRunCause(_wire(agentSdkRunCause(message)!))!
              as AgentSdkMessage;
      expect(back.code, AgentSdkMessageCode.nodeMissing);
      expect(back.params['floor'], 20);
      final list = back.params['findings']! as List;
      expect(list.first, isA<LlmNodePathEmpty>());
      expect((list.last as LlmNodeGiven).path, '/x/node');
      expect(
        back.params['inner'],
        const AgentSdkMessage(AgentSdkMessageCode.noServerReachable),
      );
      expect(back.params['ports'], [19900, 19901]);
    },
  );

  test('AGENTCAUSE-3: the gate\'s account round-trips, each transport with '
      'its message or its own sentence', () {
    const unavailability = LlmUnavailability([
      LlmUnavailableTransport(
        transportId: 'hosted',
        cause: AgentSdkMessage(AgentSdkMessageCode.vsCodeNotServing, {
          'host': 'localhost',
          'minPort': 19900,
          'maxPort': 19909,
        }),
      ),
      LlmUnavailableTransport(transportId: 'standalone', reason: 'gone.'),
      LlmUnavailableTransport(transportId: 'third'),
    ]);
    final cause = agentSdkRunCause(unavailability)!;
    expect(cause.code, 'llm.unavailable');
    expect(agentSdkFromRunCause(_wire(cause)), unavailability);
  });

  test('AGENTCAUSE-4: a cause of another vocabulary, or an unknown code, is '
      'no value of this side', () {
    expect(agentSdkFromRunCause(const LlmCause('other.thing')), isNull);
    expect(agentSdkFromRunCause(const LlmCause('agentSdk.noSuchCode')), isNull);
    expect(agentSdkRunCause('a sentence'), isNull);
    expect(agentSdkRunCause(null), isNull);
  });
}
