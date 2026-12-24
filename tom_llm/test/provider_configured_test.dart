// webwork 05d_woneb22 — a build that wired no model is a value, not a
// sentence: the view words "not configured" in its own texts.
import 'package:test/test.dart';
import 'package:tom_llm/tom_llm.dart';

class _Reachable extends LlmProvider {
  @override
  String get id => 'reachable';

  @override
  Stream<LlmEvent> run(LlmRequest request) => const Stream.empty();
}

void main() {
  group('LlmProvider.isConfigured', () {
    test('WONEB22-1: a provider is configured by default', () {
      expect(_Reachable().isConfigured, isTrue);
      expect(_Reachable().unavailableReason, isNull);
    });

    test('WONEB22-2: the provider of a build without AI is not configured '
        'and gives no reason', () {
      const none = LlmUnavailableProvider();
      expect(none.isAvailable, isFalse);
      expect(none.isConfigured, isFalse);
      expect(none.unavailableReason, isNull);
    });

    test('WONEB22-3: an unavailable provider with a far end\'s reason is '
        'configured and passes the reason on', () {
      const down = LlmUnavailableProvider(unavailableReason: 'far end down');
      expect(down.isAvailable, isFalse);
      expect(down.isConfigured, isTrue);
      expect(down.unavailableReason, 'far end down');
    });
  });

  group('LlmProvider.unavailability', () {
    test('AGENTSDKREASONS1-1: a provider hands out no unavailability by '
        'default', () {
      expect(_Reachable().unavailability, isNull);
      expect(const LlmUnavailableProvider().unavailability, isNull);
    });

    test('AGENTSDKREASONS1-2: the values compare by what they hold', () {
      const a = LlmUnavailability([
        LlmUnavailableTransport(transportId: 'hosted', reason: 'down'),
        LlmUnavailableTransport(transportId: 'standalone', cause: 42),
      ]);
      const b = LlmUnavailability([
        LlmUnavailableTransport(transportId: 'hosted', reason: 'down'),
        LlmUnavailableTransport(transportId: 'standalone', cause: 42),
      ]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          const LlmUnavailability([
            LlmUnavailableTransport(transportId: 'hosted', reason: 'down'),
          ]),
        ),
      );
      expect(a.toString(), contains('standalone, cause: 42'));
    });
  });
}
