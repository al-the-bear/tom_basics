/// Shamir's secret sharing over GF(2^8): a key split into n recovery shares,
/// any k of which restore it, each share with a check code a person can type
/// and compare like a key's words.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:tom_basics/tom_basics.dart';

import 'key_words.dart';
import 'protected_value.dart';
import 'secure_bytes.dart';

/// A share or a set of shares could not be used; the key says which.
///
/// | Key | Raised when |
/// | --- | --- |
/// | `crypto.shamir.invalid_parameters` | A threshold below 2 or above the number of shares, more than 255 shares, or an empty secret. |
/// | `crypto.shamir.malformed` | A share's text is not a recovery share. |
/// | `crypto.shamir.check_code_mismatch` | A share's check code does not match it: mistyped or altered. |
/// | `crypto.shamir.too_few_shares` | Fewer shares than the threshold. |
/// | `crypto.shamir.mixed_sets` | Shares of different splits, or of different lengths. |
/// | `crypto.shamir.duplicate_share` | The same share twice. |
/// | `crypto.shamir.wrong_secret` | The restored secret is not the one expected (its digest differs). |
class TomShamirException extends TomBaseException {
  /// A failure keyed [key].
  TomShamirException(super.key, super.defaultUserMessage, {super.parameters});
}

/// One recovery share: the [index]-th of [total] shares of a split
/// identified by [setId], any [threshold] of which restore the secret.
///
/// [text] is what is handed out and typed back; [checkCode] is four words a
/// person compares to catch a typo before the share is used. The share's
/// value is held until [dispose] wipes it.
final class TomRecoveryShare {
  TomRecoveryShare._(
    this.threshold,
    this.total,
    this.index,
    this.setId,
    this._value,
  );

  /// The prefix of a share's text, naming its format.
  static const String prefix = 'tomshare1';

  /// How many words the check code has.
  static const int checkCodeWords = 4;

  /// How many shares restore the secret.
  final int threshold;

  /// How many shares were made.
  final int total;

  /// This share's index, 1 to [total] — its point on the polynomial.
  final int index;

  /// The split this share belongs to: 8 random bytes, the same in every
  /// share of one split and unrelated to the secret.
  final Uint8List setId;

  final Uint8List _value;
  bool _disposed = false;

  /// The share as text: `tomshare1-<threshold>-<total>-<index>-<set id>-<value>`,
  /// the set id in hex and the value in base32, case-insensitive.
  String get text {
    _checkReadable();
    return '$prefix-$threshold-$total-$index-${_hex(setId)}-'
        '${_base32(_value)}';
  }

  /// The share's check code: [checkCodeWords] words of the SHA-256 of its
  /// [text] ([tomKeyWords]).
  String get checkCode => tomKeyWords(utf8.encode(text), count: checkCodeWords);

  /// Whether [given] is this share's check code, in any case, separated by
  /// hyphens or spaces.
  bool checks(String given) =>
      tomKeyNamedBy(given, utf8.encode(text), count: checkCodeWords);

  /// The share [text] reads, checked against [checkCode] when given. Throws
  /// `crypto.shamir.malformed` for text that is no share and
  /// `crypto.shamir.check_code_mismatch` when the check code does not match.
  static TomRecoveryShare parse(String text, {String? checkCode}) {
    final parts = text.trim().split('-');
    if (parts.length != 6 || parts[0].toLowerCase() != prefix) {
      throw _malformed();
    }
    final threshold = int.tryParse(parts[1]);
    final total = int.tryParse(parts[2]);
    final index = int.tryParse(parts[3]);
    final setId = _unhex(parts[4]);
    final value = _unbase32(parts[5]);
    if (threshold == null ||
        total == null ||
        index == null ||
        setId == null ||
        setId.length != 8 ||
        value == null ||
        value.isEmpty ||
        threshold < 2 ||
        threshold > total ||
        total > 255 ||
        index < 1 ||
        index > total) {
      throw _malformed();
    }
    final share = TomRecoveryShare._(threshold, total, index, setId, value);
    if (checkCode != null && !share.checks(checkCode)) {
      share.dispose();
      throw TomShamirException(
        'crypto.shamir.check_code_mismatch',
        'The check code does not match the share: it was mistyped or altered.',
        parameters: {'index': index},
      );
    }
    return share;
  }

  /// Wipes the share's value; reading it afterwards throws a [StateError].
  void dispose() {
    _value.fillRange(0, _value.length, 0);
    _disposed = true;
  }

  void _checkReadable() {
    if (_disposed) throw StateError('the recovery share has been disposed');
  }

  /// Never the value.
  @override
  String toString() =>
      'TomRecoveryShare($index of $total, threshold $threshold)';

  static TomShamirException _malformed() => TomShamirException(
    'crypto.shamir.malformed',
    'The text is not a recovery share.',
  );
}

/// Shamir's secret sharing over GF(2^8) (the AES field, polynomial `0x11b`),
/// byte by byte: each byte of the secret is the constant term of a random
/// polynomial of degree `threshold - 1`, and share `x` holds its value at `x`.
///
/// Any `threshold` shares restore the secret by Lagrange interpolation at 0;
/// fewer reveal nothing about it. The field arithmetic runs in constant time:
/// no table indexed by a secret byte and no branch on one.
abstract final class TomShamir {
  /// [secret] split into [shares] shares, any [threshold] of which restore
  /// it. [secret] stays as it is (the caller disposes it); [randomBytes]
  /// draws the coefficients — [TomSecureBytes.generate] unless a test
  /// supplies known ones.
  static List<TomRecoveryShare> split(
    TomProtectedValue secret, {
    int shares = 5,
    int threshold = 3,
    Uint8List Function(int length)? randomBytes,
  }) {
    if (threshold < 2 || threshold > shares || shares > 255) {
      throw TomShamirException(
        'crypto.shamir.invalid_parameters',
        'A split needs a threshold of at least 2 and at most the number of '
            'shares, and at most 255 shares.',
        parameters: {'shares': shares, 'threshold': threshold},
      );
    }
    if (secret.isEmpty) {
      throw TomShamirException(
        'crypto.shamir.invalid_parameters',
        'There is no secret to split.',
      );
    }
    final draw = randomBytes ?? TomSecureBytes.generate;
    final setId = draw(8);
    return secret.withRevealed((bytes) {
      final values = [for (var i = 0; i < shares; i++) Uint8List(bytes.length)];
      final coefficients = Uint8List(threshold);
      try {
        for (var b = 0; b < bytes.length; b++) {
          coefficients[0] = bytes[b];
          coefficients.setRange(1, threshold, draw(threshold - 1));
          for (var s = 0; s < shares; s++) {
            values[s][b] = _evaluate(coefficients, s + 1);
          }
        }
      } finally {
        coefficients.fillRange(0, threshold, 0);
      }
      return [
        for (var s = 0; s < shares; s++)
          TomRecoveryShare._(
            threshold,
            shares,
            s + 1,
            Uint8List.fromList(setId),
            values[s],
          ),
      ];
    });
  }

  /// The secret [shares] restore — at least their threshold, all of one
  /// split. With [expectedDigest] (the SHA-256 hex of the secret, as
  /// [TomProtectedValue.digest] gives it) the result is checked against it.
  static TomProtectedValue combine(
    Iterable<TomRecoveryShare> shares, {
    String? expectedDigest,
  }) {
    final list = shares.toList();
    if (list.isEmpty) {
      throw TomShamirException(
        'crypto.shamir.too_few_shares',
        'No share was given.',
      );
    }
    final first = list.first;
    for (final share in list) {
      share._checkReadable();
      if (share.threshold != first.threshold ||
          share.total != first.total ||
          share._value.length != first._value.length ||
          !_same(share.setId, first.setId)) {
        throw TomShamirException(
          'crypto.shamir.mixed_sets',
          'The shares belong to different splits.',
        );
      }
    }
    final indices = list.map((s) => s.index).toSet();
    if (indices.length != list.length) {
      throw TomShamirException(
        'crypto.shamir.duplicate_share',
        'A share was given twice.',
      );
    }
    if (list.length < first.threshold) {
      throw TomShamirException(
        'crypto.shamir.too_few_shares',
        '${list.length} shares were given; ${first.threshold} restore the '
            'secret.',
        parameters: {'given': list.length, 'threshold': first.threshold},
      );
    }
    final used = list.take(first.threshold).toList();
    final weights = [
      for (final share in used)
        _lagrangeAtZero(share.index, [for (final s in used) s.index]),
    ];
    final secret = Uint8List(first._value.length);
    for (var b = 0; b < secret.length; b++) {
      var acc = 0;
      for (var i = 0; i < used.length; i++) {
        acc ^= _mul(used[i]._value[b], weights[i]);
      }
      secret[b] = acc;
    }
    final restored = TomProtectedValue.fromBytes(secret);
    if (expectedDigest != null && restored.digest != expectedDigest) {
      restored.dispose();
      throw TomShamirException(
        'crypto.shamir.wrong_secret',
        'The shares restore another secret than the one expected.',
      );
    }
    return restored;
  }

  /// The coefficients' polynomial at [x], by Horner's rule.
  static int _evaluate(Uint8List coefficients, int x) {
    var y = 0;
    for (var i = coefficients.length - 1; i >= 0; i--) {
      y = _mul(y, x) ^ coefficients[i];
    }
    return y;
  }

  /// The Lagrange weight of share [xi] at 0 among [xs]:
  /// the product of `xj / (xj - xi)` over the others; subtraction in GF(2^8)
  /// is XOR.
  static int _lagrangeAtZero(int xi, List<int> xs) {
    var numerator = 1, denominator = 1;
    for (final xj in xs) {
      if (xj == xi) continue;
      numerator = _mul(numerator, xj);
      denominator = _mul(denominator, xj ^ xi);
    }
    return _mul(numerator, _inverse(denominator));
  }

  /// [a] times [b] in GF(2^8) modulo `x^8 + x^4 + x^3 + x + 1`, in eight
  /// fixed steps with masks rather than branches.
  static int _mul(int a, int b) {
    var p = 0;
    for (var i = 0; i < 8; i++) {
      p ^= -(b & 1) & a;
      final carry = -((a >> 7) & 1) & 0x1b;
      a = ((a << 1) ^ carry) & 0xff;
      b >>= 1;
    }
    return p & 0xff;
  }

  /// The inverse of [a] (non-zero) in GF(2^8): `a^254`, by a fixed sequence
  /// of squarings and multiplications.
  static int _inverse(int a) {
    var result = 1;
    var power = a;
    for (var bit = 0; bit < 8; bit++) {
      // 254 = 0b11111110: every bit but the lowest.
      final factor = bit == 0 ? 1 : power;
      result = _mul(result, factor);
      power = _mul(power, power);
    }
    return result;
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }
}

const String _alphabet = 'abcdefghijklmnopqrstuvwxyz234567';

String _base32(List<int> bytes) {
  final out = StringBuffer();
  var buffer = 0, bits = 0;
  for (final b in bytes) {
    buffer = ((buffer << 8) | b) & 0xffff;
    bits += 8;
    while (bits >= 5) {
      out.write(_alphabet[(buffer >> (bits - 5)) & 31]);
      bits -= 5;
    }
  }
  if (bits > 0) out.write(_alphabet[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

Uint8List? _unbase32(String text) {
  final out = <int>[];
  var buffer = 0, bits = 0;
  for (final c in text.toLowerCase().split('')) {
    final v = _alphabet.indexOf(c);
    if (v < 0) return null;
    buffer = ((buffer << 5) | v) & 0xffff;
    bits += 5;
    if (bits >= 8) {
      out.add((buffer >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  // Why: only the canonical text of a value is a share — fewer than five
  // left-over bits, all zero — so a typo in the last character cannot read as
  // the same share and slip past its check code.
  if (bits >= 5 || buffer & ((1 << bits) - 1) != 0) return null;
  return Uint8List.fromList(out);
}

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

Uint8List? _unhex(String text) {
  if (text.length.isOdd || !RegExp(r'^[0-9a-fA-F]*$').hasMatch(text)) {
    return null;
  }
  return Uint8List.fromList([
    for (var i = 0; i < text.length; i += 2)
      int.parse(text.substring(i, i + 2), radix: 16),
  ]);
}
