/// Approval codes: a request waiting on one machine shows a short code; a
/// trusted device that shares a token key with it answers with a
/// single-use token, an HMAC tag over the code and the decision. The code
/// names the request (its digest is the application's); the token proves
/// the key without sending it.
library;

import 'package:tom_crypto/tom_crypto.dart' show tomConstantTimeBytesEquals;

import 'bytes.dart';

/// What a token answers: the waiting request's [code] and the [decision].
typedef TomApprovalMatch = ({String code, String decision});

/// One protocol's approval codes: its labels, its decisions, the code's
/// length.
final class TomApprovalCodes {
  /// The codes under [codeLabel] and the tokens under [tokenLabel], a token
  /// carrying one of [decisions].
  const TomApprovalCodes({
    required this.codeLabel,
    required this.tokenLabel,
    required this.decisions,
    this.codeLength = 10,
  });

  /// The label a code's hash starts with.
  final String codeLabel;

  /// The label a token's HMAC input starts with.
  final String tokenLabel;

  /// The decisions a token may carry.
  final List<String> decisions;

  /// The code's length in base32 characters.
  final int codeLength;

  /// The code of the request [requestId] waiting on [host] with the
  /// application's [requestDigest]: the first [codeLength] base32
  /// characters of SHA-256(lps(codeLabel) || lps(host) || lps(requestId) ||
  /// requestDigest).
  String code(String host, String requestId, List<int> requestDigest) =>
      tomBase32(
        tomSha256([
          ...tomLps(codeLabel),
          ...tomLps(host),
          ...tomLps(requestId),
          ...requestDigest,
        ]),
      ).substring(0, codeLength);

  /// The HMAC input of a token: lps(tokenLabel) || lps(host) ||
  /// lps(code in upper case) || lps(decision).
  List<int> tokenInput(String host, String code, String decision) => [
    ...tomLps(tokenLabel),
    ...tomLps(host),
    ...tomLps(code.toUpperCase()),
    ...tomLps(decision),
  ];

  /// The token a trusted device computes under the 32-byte [tokenKey] for
  /// [code] shown on [host]: base32 of the first 16 bytes of the HMAC
  /// (26 characters). Throws [ArgumentError] for another key length or an
  /// unknown decision.
  String token(List<int> tokenKey, String host, String code, String decision) {
    if (tokenKey.length != 32 || !decisions.contains(decision)) {
      throw ArgumentError('a 32-byte key and a known decision');
    }
    return tomBase32(
      tomHmacSha256(tokenKey, tokenInput(host, code, decision)).sublist(0, 16),
    );
  }

  /// A token or code as typed: upper case, without spaces.
  static String normalize(String text) =>
      text.replaceAll(RegExp(r'\s'), '').toUpperCase();

  /// Whether [token] is 26 base32 characters (after [normalize]).
  static bool isToken(String token) =>
      RegExp(r'^[A-Z2-7]{26}$').hasMatch(token);

  /// The request the token [typed] answers among the [codes] waiting on
  /// [host], under one of [tokenKeys]; null when it matches nothing or is
  /// malformed. Every candidate is computed and compared, in constant time
  /// each.
  TomApprovalMatch? redeem(
    String typed,
    Iterable<String> codes,
    Iterable<List<int>> tokenKeys,
    String host,
  ) {
    final normal = normalize(typed);
    if (!isToken(normal)) return null;
    TomApprovalMatch? found;
    for (final code in codes) {
      for (final key in tokenKeys) {
        for (final decision in decisions) {
          if (tomConstantTimeBytesEquals(
            token(key, host, code, decision).codeUnits,
            normal.codeUnits,
          )) {
            found ??= (code: code, decision: decision);
          }
        }
      }
    }
    return found;
  }
}
