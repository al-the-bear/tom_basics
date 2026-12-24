/// The provider contract.
library;

import 'dart:async';

import '../trail/account.dart';
import '../trail/error.dart';
import '../trail/event.dart';
import '../trail/sessions.dart';
import 'request.dart';
import 'wire.dart';

/// What a provider can do. A surface reads this before offering a feature,
/// and hides what the provider cannot serve rather than failing when pressed.
final class LlmCapabilities {
  /// Whether [LlmProvider.run] answers.
  final bool canComplete;

  /// Whether [LlmProvider.embed] answers.
  final bool canEmbed;

  /// Whether the provider runs an [LlmRequest.toolBinding]. False when
  /// omitted: tool use is a capability a provider claims.
  final bool canUseTools;

  /// The soft budget, in approximate tokens, for a request's context; zero
  /// when the provider states none.
  final int maxContextTokens;

  const LlmCapabilities({
    required this.canComplete,
    this.canEmbed = false,
    this.canUseTools = false,
    this.maxContextTokens = 0,
  });

  /// A provider that completes text and nothing else.
  static const completion = LlmCapabilities(canComplete: true);

  /// A provider that can do nothing — an unavailable one.
  static const none = LlmCapabilities(canComplete: false);
}

/// One model backend.
///
/// **One call.** [run] streams what the run does — from [LlmRunStarted] to
/// [LlmRunEnded], with the text, thinking, tool calls and their results,
/// retries and usage in between. A run that fails once started says so in
/// the stream ([LlmRunError], then [LlmRunEnded]) and does not error.
/// [complete] reduces a run to its report, and a provider whose backend is
/// not streaming may implement it natively; [llmAnswerText] reduces a run to
/// its text. Neither is a second request path.
///
/// **Stamps.** A run's [LlmRunStarted] names this provider's [id] and the
/// model; its [LlmRunEnded] carries the [LlmCallReport] with the same ids,
/// the prompt's anchor hash and the hash of its combined body.
///
/// **No prompt mutation.** A provider translates the prompt into its
/// backend's wire shape and adds nothing to the body.
///
/// **Availability is a gate, the reason an answer.** [isAvailable] is read on
/// every rebuild of every surface that offers a model, so it costs nothing;
/// [unavailableReason] says why it is false, in the far end's own words with
/// no credential and no content. [isConfigured] tells a build that wired no
/// model apart from one whose model is unreachable: a value, worded "not
/// configured" by the view that shows it, never "could not be reached",
/// which would accuse a backend nobody asked for. [unavailability] is the
/// same answer as values: why each transport failed, for the shell to word.
abstract class LlmProvider {
  const LlmProvider();

  /// Stable identifier of this provider instance.
  String get id;

  /// What this provider can do.
  LlmCapabilities get capabilities => LlmCapabilities.completion;

  /// Whether any request can be served now.
  bool get isAvailable => true;

  /// Why [isAvailable] is false, in the far end's words, or null when it is
  /// true or when there is no far end to speak of (see [isConfigured]).
  String? get unavailableReason => null;

  /// Why [isAvailable] is false, as values the shell words: one
  /// [LlmUnavailableTransport] per transport that was tried, each with the
  /// value its view words ([LlmUnavailableTransport.cause]) where it has one.
  /// Null when the provider hands out no such account (it then has only
  /// [unavailableReason], a far end's own words) or when it is available.
  LlmUnavailability? get unavailability => null;

  /// Whether the build wired a model at all. False means [isAvailable] is
  /// false because nothing was configured; the caller words that itself.
  bool get isConfigured => true;

  /// The trails of the sessions this provider runs, or null for one that
  /// keeps none.
  LlmTrails? get trails => null;

  /// Runs [request] and streams what the run does. Cancelling the
  /// subscription cancels the run.
  Stream<LlmEvent> run(LlmRequest request);

  /// The report of [request]'s run. Throws an [LlmTransportException] when
  /// the run failed, carrying the provider's sentence.
  Future<LlmCallReport> complete(LlmRequest request) =>
      llmReportOf(run(request), providerId: id);

  /// An embedding vector for [text]. Throws [UnsupportedError] when
  /// [LlmCapabilities.canEmbed] is false.
  Future<List<double>> embed(String text) async =>
      throw UnsupportedError('$id offers no embeddings.');
}

/// A provider that is never available.
///
/// By default it stands for a build that wired no model: [isConfigured] is
/// false and there is no [unavailableReason]. A provider standing for a far
/// end that cannot serve passes the far end's reason, and is configured.
class LlmUnavailableProvider extends LlmProvider {
  const LlmUnavailableProvider({
    this.id = 'unavailable',
    this.unavailableReason,
  });

  @override
  final String id;

  @override
  final String? unavailableReason;

  @override
  bool get isConfigured => unavailableReason != null;

  @override
  bool get isAvailable => false;

  @override
  LlmCapabilities get capabilities => LlmCapabilities.none;

  @override
  Stream<LlmEvent> run(LlmRequest request) =>
      throw UnsupportedError('No AI provider is configured.');
}

/// Why a provider is unavailable, as values ([LlmProvider.unavailability]):
/// the transports that were tried and why each failed. The shell words it;
/// the package says nothing to a user.
final class LlmUnavailability {
  /// The transports tried, in the order tried; empty when there was none to
  /// try.
  final List<LlmUnavailableTransport> failures;

  const LlmUnavailability(this.failures);

  @override
  bool operator ==(Object other) =>
      other is LlmUnavailability &&
      other.failures.length == failures.length &&
      Iterable<int>.generate(
        failures.length,
      ).every((i) => other.failures[i] == failures[i]);

  @override
  int get hashCode => Object.hashAll(failures);

  @override
  String toString() => 'LlmUnavailability($failures)';
}

/// One transport a provider tried, and why it could not serve.
final class LlmUnavailableTransport {
  /// The transport's id.
  final String transportId;

  /// A value the view that shows the failure words (a transport's own value
  /// type, for instance an installer's message code with its parameters), or
  /// null when the transport has none for this failure.
  final Object? cause;

  /// The transport's own sentence where it has no value yet (a far end's
  /// words, an exception's message), or null when it recorded none.
  final String? reason;

  const LlmUnavailableTransport({
    required this.transportId,
    this.cause,
    this.reason,
  });

  @override
  bool operator ==(Object other) =>
      other is LlmUnavailableTransport &&
      other.transportId == transportId &&
      other.cause == cause &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(transportId, cause, reason);

  @override
  String toString() =>
      'LlmUnavailableTransport($transportId'
      '${cause == null ? '' : ', cause: $cause'}'
      '${reason == null ? '' : ', reason: $reason'})';
}

/// The report a run ends with.
///
/// Throws an [LlmTransportException] for a run that reported an
/// [LlmRunError], or ended failed, cancelled or timed out; the exception's
/// message is the run's own sentence.
Future<LlmCallReport> llmReportOf(
  Stream<LlmEvent> run, {
  required String providerId,
}) async {
  LlmRunError? error;
  LlmRunEnded? ended;
  await for (final event in run) {
    if (event is LlmRunError) error ??= event;
    if (event is LlmRunEnded) ended = event;
  }
  final report = ended?.report;
  if (error == null &&
      ended?.outcome == LlmRunOutcome.completed &&
      report != null) {
    return report;
  }
  final failure = ended?.failure;
  throw LlmTransportException(
    error?.errorKind ??
        (failure == null ? null : llmErrorKindOf(failure)) ??
        switch (ended?.outcome) {
          LlmRunOutcome.cancelled => LlmErrorKind.cancelled,
          LlmRunOutcome.timeout => LlmErrorKind.timeout,
          _ => LlmErrorKind.remote,
        },
    // The far end's own sentence when it stated one; else none, and a view
    // words the failure from its kind.
    error?.message ?? failure?.message ?? '',
    transportId: providerId,
    cause: failure?.cause,
  );
}
