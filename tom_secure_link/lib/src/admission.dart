/// Offline admission by files: a device that cannot reach the server
/// redeems an invitation with a request file and gets an answer file back.
/// Both carry a proof under a key K derived from the link secret and the
/// code — only someone who holds both writes or checks it — over their
/// signed bytes. Which members each file has, and how the files travel
/// (sealed to a recipient), is the application's.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:tom_crypto/tom_crypto.dart'
    show TomHkdf, tomConstantTimeBytesEquals;

import 'bytes.dart';

/// One admission protocol's labels.
final class TomAdmission {
  /// Each label given.
  const TomAdmission({
    required this.keySalt,
    required this.requestLabel,
    required this.answerLabel,
  });

  /// The labels of [prefix] (e.g. `acme-admission`): the proof key's salt
  /// `<prefix>-v1`, the request's label `<prefix>-request-v1`, the answer's
  /// `<prefix>-answer-v1`.
  TomAdmission.fromPrefix(String prefix)
    : keySalt = '$prefix-v1',
      requestLabel = '$prefix-request-v1',
      answerLabel = '$prefix-answer-v1';

  /// The HKDF salt of the proof key.
  final String keySalt;

  /// The label a request's signed bytes start with.
  final String requestLabel;

  /// The label an answer's signed bytes start with.
  final String answerLabel;

  /// The proof key K: HKDF-SHA-256(link secret || the code's normal form,
  /// salt [keySalt], info empty, 32 bytes).
  Uint8List proofKey(List<int> linkSecret, String normalCode) =>
      TomHkdf.sha256.derive(
        [...linkSecret, ...utf8.encode(normalCode)],
        salt: utf8.encode(keySalt),
        length: 32,
      );

  /// The signed bytes of an object under [label]: `lps(label)`, then `lps`
  /// of each of its [members]' texts, in the application's fixed order (an
  /// absent member as the empty text, an object or array as
  /// [tomCanonicalJson]).
  static Uint8List signedBytes(String label, List<String> members) {
    final out = BytesBuilder()..add(tomLps(label));
    for (final member in members) {
      out.add(tomLps(member));
    }
    return out.toBytes();
  }

  /// The proof over [signedBytes]: HMAC-SHA-256 under the proof [key].
  static Uint8List mac(List<int> key, List<int> signedBytes) =>
      tomHmacSha256(key, signedBytes);

  /// Whether [mac] (base64) is the proof over [signedBytes] under [key];
  /// compared in constant time.
  static bool macValid(List<int> key, List<int> signedBytes, Object? mac) {
    if (mac is! String) return false;
    final Uint8List given;
    try {
      given = base64.decode(mac);
    } on FormatException {
      return false;
    }
    return tomConstantTimeBytesEquals(given, tomHmacSha256(key, signedBytes));
  }
}

/// [value] as canonical JSON: objects with their keys sorted, recursively.
String tomCanonicalJson(Object? value) => jsonEncode(_canonical(value));

Object? _canonical(Object? value) => switch (value) {
  final Map m => {
    for (final k in (m.keys.map((k) => '$k').toList()..sort()))
      k: _canonical(m[k]),
  },
  final List l => [for (final e in l) _canonical(e)],
  _ => value,
};
