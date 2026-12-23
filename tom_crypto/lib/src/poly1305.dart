/// Poly1305 (RFC 8439 2.5), the one-time authenticator of the ChaCha20 and
/// XChaCha20 AEADs, with five 26-bit limbs in 64-bit integers: several times
/// faster than package:cryptography's general implementation on large
/// messages, with the same output byte for byte (the tests compare the two).
///
/// On the web integers are JavaScript numbers: 53 exact bits, bit operations
/// on 32. The 64-bit limb arithmetic is not exact there, so a computation in
/// a browser runs on package:cryptography's 13-bit-limb implementation
/// instead (the same tag); the code below never runs there.
library;

import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKeyData;
import 'package:cryptography/dart.dart' show DartPoly1305, DartPoly1305Sink;

const int _mask = 0x3ffffff;

/// Whether integers are JavaScript numbers (code compiled to JavaScript).
const bool _jsNumbers = identical(0, 0.0);

/// A Poly1305 computation under one one-time key: feed the message with
/// [add], in parts of any length, and read the 16-byte tag with [finish].
///
/// A key authenticates one message only; the AEADs derive a fresh one per
/// nonce. [finish] wipes the key's secret half; the object is spent then.
///
/// ```dart
/// final tag = TomPoly1305.compute(oneTimeKey, [message]);
/// ```
final class TomPoly1305 {
  /// A computation under the one-time [key] (32 bytes: r, then s). Throws
  /// [ArgumentError] for another length.
  TomPoly1305(List<int> key) {
    if (key.length != keyLength) {
      throw ArgumentError.value(key.length, 'key', 'must be 32 bytes');
    }
    final bytes = Uint8List.fromList(key);
    if (_jsNumbers) {
      _web = const DartPoly1305().newMacSinkSync(
        secretKeyData: SecretKeyData(bytes),
      );
      // Kept for the empty message, whose tag is s (see [finish]).
      _s = Uint8List.fromList(bytes.sublist(16));
      return;
    }
    final k = ByteData.sublistView(bytes);
    // r, clamped (RFC 8439 2.5.1), as five 26-bit limbs.
    _r0 = k.getUint32(0, Endian.little) & 0x3ffffff;
    _r1 = (k.getUint32(3, Endian.little) >> 2) & 0x3ffff03;
    _r2 = (k.getUint32(6, Endian.little) >> 4) & 0x3ffc0ff;
    _r3 = (k.getUint32(9, Endian.little) >> 6) & 0x3f03fff;
    _r4 = (k.getUint32(12, Endian.little) >> 8) & 0x00fffff;
    _s = Uint8List.sublistView(bytes, 16, 32);
    bytes.fillRange(0, 16, 0);
  }

  /// The key length: 32 bytes.
  static const int keyLength = 32;

  /// The tag length: 16 bytes.
  static const int tagLength = 16;

  /// The tag under the one-time [key] of [parts], taken as one message.
  static Uint8List compute(List<int> key, Iterable<List<int>> parts) {
    final mac = TomPoly1305(key);
    for (final part in parts) {
      mac.add(part);
    }
    return mac.finish();
  }

  /// The tag of the ChaCha20-Poly1305 construction (RFC 8439 2.8) under the
  /// one-time [key]: over [aad] and [ciphertext], each padded with zeros to
  /// 16 bytes, then their lengths as 8 bytes little-endian each.
  static Uint8List aeadTag(List<int> key, List<int> aad, List<int> ciphertext) {
    // Each length as two 32-bit halves: dart2js has no 64-bit accessor.
    final lengths = ByteData(16)
      ..setUint32(0, aad.length & 0xffffffff, Endian.little)
      ..setUint32(4, aad.length ~/ 0x100000000, Endian.little)
      ..setUint32(8, ciphertext.length & 0xffffffff, Endian.little)
      ..setUint32(12, ciphertext.length ~/ 0x100000000, Endian.little);
    return compute(key, [
      aad,
      Uint8List((16 - aad.length % 16) % 16),
      ciphertext,
      Uint8List((16 - ciphertext.length % 16) % 16),
      lengths.buffer.asUint8List(),
    ]);
  }

  // The computation on the web (see the library comment); null natively.
  DartPoly1305Sink? _web;

  late final int _r0, _r1, _r2, _r3, _r4;
  late final Uint8List _s;
  int _h0 = 0, _h1 = 0, _h2 = 0, _h3 = 0, _h4 = 0;
  bool _finished = false;

  // A block not yet complete (a part that does not end on 16 bytes).
  final Uint8List _buffer = Uint8List(16);
  int _buffered = 0;

  /// Adds [data] to the message. Throws [StateError] after [finish].
  void add(List<int> data) {
    if (_finished) throw StateError('Poly1305 computation already finished');
    if (_web case final web?) {
      web.add(data);
      return;
    }
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    var at = 0;
    if (_buffered > 0) {
      final room = 16 - _buffered;
      final take = room < bytes.length ? room : bytes.length;
      _buffer.setRange(_buffered, _buffered + take, bytes);
      _buffered += take;
      at = take;
      if (_buffered < 16) return;
      _blocks(_buffer, 0, 16, 1 << 24);
      _buffered = 0;
    }
    final whole = (bytes.length - at) & ~15;
    if (whole > 0) _blocks(bytes, at, whole, 1 << 24);
    at += whole;
    if (at < bytes.length) {
      _buffer.setRange(0, bytes.length - at, bytes, at);
      _buffered = bytes.length - at;
    }
  }

  /// [length] bytes (a multiple of 16) of [data] from [offset]; [hibit] is
  /// the bit above a full block, 0 for the padded last one.
  void _blocks(Uint8List data, int offset, int length, int hibit) {
    final m = ByteData.sublistView(data, offset, offset + length);
    final r0 = _r0, r1 = _r1, r2 = _r2, r3 = _r3, r4 = _r4;
    final s1 = r1 * 5, s2 = r2 * 5, s3 = r3 * 5, s4 = r4 * 5;
    var h0 = _h0, h1 = _h1, h2 = _h2, h3 = _h3, h4 = _h4;
    for (var i = 0; i < length; i += 16) {
      h0 += m.getUint32(i, Endian.little) & _mask;
      h1 += (m.getUint32(i + 3, Endian.little) >> 2) & _mask;
      h2 += (m.getUint32(i + 6, Endian.little) >> 4) & _mask;
      h3 += (m.getUint32(i + 9, Endian.little) >> 6) & _mask;
      h4 += (m.getUint32(i + 12, Endian.little) >> 8) | hibit;
      // h *= r, modulo 2^130 - 5: every product stays below 2^58.
      final d0 = h0 * r0 + h1 * s4 + h2 * s3 + h3 * s2 + h4 * s1;
      var d1 = h0 * r1 + h1 * r0 + h2 * s4 + h3 * s3 + h4 * s2;
      var d2 = h0 * r2 + h1 * r1 + h2 * r0 + h3 * s4 + h4 * s3;
      var d3 = h0 * r3 + h1 * r2 + h2 * r1 + h3 * r0 + h4 * s4;
      var d4 = h0 * r4 + h1 * r3 + h2 * r2 + h3 * r1 + h4 * r0;
      var c = d0 >>> 26;
      h0 = d0 & _mask;
      d1 += c;
      c = d1 >>> 26;
      h1 = d1 & _mask;
      d2 += c;
      c = d2 >>> 26;
      h2 = d2 & _mask;
      d3 += c;
      c = d3 >>> 26;
      h3 = d3 & _mask;
      d4 += c;
      c = d4 >>> 26;
      h4 = d4 & _mask;
      h0 += c * 5;
      c = h0 >>> 26;
      h0 &= _mask;
      h1 += c;
    }
    _h0 = h0;
    _h1 = h1;
    _h2 = h2;
    _h3 = h3;
    _h4 = h4;
  }

  /// The 16-byte tag of everything added. Throws [StateError] when called
  /// twice.
  Uint8List finish() {
    if (_finished) throw StateError('Poly1305 computation already finished');
    _finished = true;
    if (_web case final web?) {
      web.close();
      // RFC 8439 2.5: with no block the tag is s; package:cryptography
      // answers another tag for the empty message only.
      final tag = web.length == 0
          ? Uint8List.fromList(_s)
          : Uint8List.fromList(web.macSync().bytes);
      _s.fillRange(0, 16, 0);
      return tag;
    }
    if (_buffered > 0) {
      // The last block: a 1 after its bytes, zeros to 16.
      _buffer[_buffered] = 1;
      _buffer.fillRange(_buffered + 1, 16, 0);
      _blocks(_buffer, 0, 16, 0);
    }
    var h0 = _h0, h1 = _h1, h2 = _h2, h3 = _h3, h4 = _h4;
    // Carry fully.
    var c = h1 >>> 26;
    h1 &= _mask;
    h2 += c;
    c = h2 >>> 26;
    h2 &= _mask;
    h3 += c;
    c = h3 >>> 26;
    h3 &= _mask;
    h4 += c;
    c = h4 >>> 26;
    h4 &= _mask;
    h0 += c * 5;
    c = h0 >>> 26;
    h0 &= _mask;
    h1 += c;
    // g = h + 5 - 2^130; taken when h >= 2^130 - 5.
    var g0 = h0 + 5;
    c = g0 >>> 26;
    g0 &= _mask;
    var g1 = h1 + c;
    c = g1 >>> 26;
    g1 &= _mask;
    var g2 = h2 + c;
    c = g2 >>> 26;
    g2 &= _mask;
    var g3 = h3 + c;
    c = g3 >>> 26;
    g3 &= _mask;
    final g4 = h4 + c - (1 << 26);
    // All ones when g is not negative (h >= p), else zero; no branch: the
    // sign bit is 0 or 1, and one less is -1 (all 64 bits) or 0. No 64-bit
    // literal: dart2js refuses one even in code the web never runs.
    final take = (g4 >>> 63) - 1;
    final keep = ~take;
    h0 = (h0 & keep) | (g0 & take);
    h1 = (h1 & keep) | (g1 & take);
    h2 = (h2 & keep) | (g2 & take);
    h3 = (h3 & keep) | (g3 & take);
    h4 = (h4 & keep) | (g4 & take & _mask);
    // h as four 32-bit words, plus s, modulo 2^128.
    final w0 = (h0 | (h1 << 26)) & 0xffffffff;
    final w1 = ((h1 >>> 6) | (h2 << 20)) & 0xffffffff;
    final w2 = ((h2 >>> 12) | (h3 << 14)) & 0xffffffff;
    final w3 = ((h3 >>> 18) | (h4 << 8)) & 0xffffffff;
    final s = ByteData.sublistView(_s);
    final out = ByteData(16);
    var f = w0 + s.getUint32(0, Endian.little);
    out.setUint32(0, f & 0xffffffff, Endian.little);
    f = w1 + s.getUint32(4, Endian.little) + (f >>> 32);
    out.setUint32(4, f & 0xffffffff, Endian.little);
    f = w2 + s.getUint32(8, Endian.little) + (f >>> 32);
    out.setUint32(8, f & 0xffffffff, Endian.little);
    f = w3 + s.getUint32(12, Endian.little) + (f >>> 32);
    out.setUint32(12, f & 0xffffffff, Endian.little);
    _s.fillRange(0, 16, 0);
    _buffer.fillRange(0, 16, 0);
    return out.buffer.asUint8List();
  }
}
