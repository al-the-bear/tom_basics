/// A run error's cause: a value the view words (webwork agentsdkreasons3),
/// carried beside the run error's own message, and crossing an isolate and
/// the trail file as primitives like every other event field.
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:tom_llm/tom_llm.dart';

/// A map that survives JSON as it is (what crossing a port or a file does).
Map<String, Object?> _wire(Map<String, Object?> map) =>
    (jsonDecode(jsonEncode(map)) as Map).cast<String, Object?>();

void main() {
  group('LlmCause', () {
    test('RUNCAUSE-1: code and plain parameters round-trip through JSON', () {
      const cause = LlmCause('agentSdk.credentialRejected', {
        'status': 401,
        'host': 'localhost',
        'missing': null,
        'flag': true,
        'list': [1, 'two'],
        'map': {'k': 'v'},
      });
      final back = LlmCause.fromMap(_wire(cause.toMap()));
      expect(back, cause);
      expect(back.hashCode, cause.hashCode);
    });

    test('RUNCAUSE-2: a nested cause and Node findings keep their types', () {
      const candidate = LlmNodeCandidate(
        path: '/usr/bin/node',
        source: LlmNodeSource.path,
        outcome: LlmNodeLookOutcome.tooOld,
        version: 'v18.2.0',
        major: 18,
      );
      const cause = LlmCause('llm.unavailable', {
        'failures': [
          LlmCause('llm.unavailableTransport', {
            'transport': 'standalone',
            'cause': LlmCause('agentSdk.nodeMissing', {
              'floor': 20,
              'findings': [
                LlmNodeFoundAt(candidate),
                LlmNodePathEmpty(),
                LlmNodeNotOnPath(['/bin', '/usr/bin']),
                LlmNodeNvmEmpty(),
                LlmNodeFixedPlacesEmpty(['/opt/homebrew/bin/node']),
                LlmNodeGiven('/x/node'),
                LlmNodeNothingLooked(),
              ],
            }),
            'reason': null,
          }),
        ],
      });
      final back = LlmCause.fromMap(_wire(cause.toMap()));
      final failure = (back.params['failures']! as List).single as LlmCause;
      final inner = failure.params['cause']! as LlmCause;
      expect(inner.code, 'agentSdk.nodeMissing');
      final findings = inner.params['findings']! as List;
      expect(findings, hasLength(7));
      final foundAt = findings.first as LlmNodeFoundAt;
      expect(foundAt.candidate.path, '/usr/bin/node');
      expect(foundAt.candidate.source, LlmNodeSource.path);
      expect(foundAt.candidate.outcome, LlmNodeLookOutcome.tooOld);
      expect(foundAt.candidate.version, 'v18.2.0');
      expect(foundAt.candidate.major, 18);
      expect(findings[1], isA<LlmNodePathEmpty>());
      expect((findings[2] as LlmNodeNotOnPath).path, ['/bin', '/usr/bin']);
      expect(findings[3], isA<LlmNodeNvmEmpty>());
      expect((findings[4] as LlmNodeFixedPlacesEmpty).places, [
        '/opt/homebrew/bin/node',
      ]);
      expect((findings[5] as LlmNodeGiven).path, '/x/node');
      expect(findings[6], isA<LlmNodeNothingLooked>());
      expect(back, cause);
    });

    test('RUNCAUSE-3: a parameter no primitive form holds is refused', () {
      expect(
        () => LlmCause('x', {'bad': Object()}).toMap(),
        throwsArgumentError,
      );
    });

    test('RUNCAUSE-4: the developer form names the code, never a sentence', () {
      expect(
        const LlmCause('agentSdk.sessionStopped').toString(),
        'agentSdk.sessionStopped',
      );
      expect(
        const LlmCause('agentSdk.sessionStopped', {
          'session': 'chat',
        }).toString(),
        'agentSdk.sessionStopped (session: chat)',
      );
    });
  });

  group('LlmRunError.cause', () {
    test(
      'RUNCAUSE-5: the cause crosses toMap / fromMap beside the message',
      () {
        const error = LlmRunError(
          LlmErrorKind.remote,
          'agentSdk.credentialRejected (status: 401)',
          cause: LlmCause('agentSdk.credentialRejected', {'status': 401}),
        );
        final back = LlmEvent.fromMap(_wire(error.toMap())) as LlmRunError;
        expect(back.errorKind, LlmErrorKind.remote);
        expect(back.message, error.message);
        expect(back.cause, error.cause);
      },
    );

    test('RUNCAUSE-6: without a cause the map has no cause key and reads back '
        'without one (the far end\'s own text)', () {
      const error = LlmRunError(LlmErrorKind.remote, 'Overloaded.');
      expect(error.toMap().containsKey('cause'), isFalse);
      final back = LlmEvent.fromMap(_wire(error.toMap())) as LlmRunError;
      expect(back.cause, isNull);
      expect(back.message, 'Overloaded.');
    });
  });
}
