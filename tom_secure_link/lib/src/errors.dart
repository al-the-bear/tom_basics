/// The one exception of the package's handshakes and channels.
library;

/// Why a handshake or a channel failed.
enum TomSecureLinkFailure {
  /// The code (or the password behind SPAKE2) is wrong.
  wrongCode,

  /// The other side speaks another version of the protocol.
  version,

  /// The other side is closed for this exchange (an invitation burnt, used,
  /// revoked, expired or unknown).
  closed,

  /// The other side did not prove the key it should hold.
  impostor,

  /// The other side refused what was asked of it; the reason says why.
  refused,

  /// A frame that does not decrypt, does not fit, or a channel that ended.
  protocol,
}

/// A handshake or a channel failed; nothing is trusted from it.
final class TomSecureLinkException implements Exception {
  /// [failure] with [message], the other side's [reason] and, after a wrong
  /// code, the tries [left].
  const TomSecureLinkException(
    this.failure,
    this.message, {
    this.reason,
    this.left,
  });

  /// A [TomSecureLinkFailure.protocol] failure.
  const TomSecureLinkException.protocol(this.message)
    : failure = TomSecureLinkFailure.protocol,
      reason = null,
      left = null;

  /// What failed.
  final TomSecureLinkFailure failure;

  /// For people.
  final String message;

  /// The other side's reason, as it sent it (`wrong_code`, `burnt`, ...).
  final String? reason;

  /// With [TomSecureLinkFailure.wrongCode]: the tries left, when the other
  /// side counts them.
  final int? left;

  @override
  String toString() => 'TomSecureLinkException(${failure.name}): $message';
}
