/// A strict DER reader (ITU-T X.690): the encoding X.509 certificates, keys
/// and ECDSA signatures are written in.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:tom_basics/tom_basics.dart';

/// Thrown when bytes are not the DER a reader expects.
class TomDerException extends TomBaseException {
  /// Creates the exception; [key] is [malformed] or a reader's own key.
  TomDerException(
    String what, {
    String key = malformed,
    super.parameters,
    super.rootException,
  }) : super(key, 'Malformed DER: $what.');

  /// `der.malformed`: not well-formed DER, or not the element expected.
  static const String malformed = 'der.malformed';
}

/// Universal tags of the DER elements X.509 and its keys use.
abstract final class TomDerTag {
  /// `BOOLEAN`.
  static const int boolean = 0x01;

  /// `INTEGER`.
  static const int integer = 0x02;

  /// `BIT STRING`.
  static const int bitString = 0x03;

  /// `OCTET STRING`.
  static const int octetString = 0x04;

  /// `NULL`.
  static const int nullValue = 0x05;

  /// `OBJECT IDENTIFIER`.
  static const int objectIdentifier = 0x06;

  /// `UTF8String`.
  static const int utf8String = 0x0c;

  /// `PrintableString`.
  static const int printableString = 0x13;

  /// `TeletexString` (T61String), read as Latin-1.
  static const int teletexString = 0x14;

  /// `IA5String`.
  static const int ia5String = 0x16;

  /// `UTCTime`.
  static const int utcTime = 0x17;

  /// `GeneralizedTime`.
  static const int generalizedTime = 0x18;

  /// `UniversalString` (UTF-32BE).
  static const int universalString = 0x1c;

  /// `BMPString` (UTF-16BE).
  static const int bmpString = 0x1e;

  /// `SEQUENCE` (constructed).
  static const int sequence = 0x30;

  /// `SET` (constructed).
  static const int set = 0x31;

  /// The tag of a context-specific element `[number]`, constructed or
  /// primitive.
  static int context(int number, {bool constructed = false}) =>
      (constructed ? 0xa0 : 0x80) | number;
}

/// One DER element: its [tag], where it starts in [bytes], where its content
/// starts and where it ends.
///
/// Reading is strict, as DER requires and a signature check needs: a
/// definite length in its shortest form, single-byte tags, content inside the
/// bytes, and (for [readAll] and [parseAll]) nothing left over. BER forms —
/// an indefinite or padded length, an integer with a superfluous leading
/// byte — are refused with [TomDerException].
final class TomDerElement {
  TomDerElement._(
    this.bytes,
    this.tag,
    this.start,
    this.contentStart,
    this.end,
  );

  /// The bytes the element is read from (not copied).
  final Uint8List bytes;

  /// The identifier octet: class, constructed bit and tag number.
  final int tag;

  /// Where the element starts in [bytes].
  final int start;

  /// Where its content starts.
  final int contentStart;

  /// Where it ends (exclusive).
  final int end;

  /// The element at [offset] in [bytes].
  static TomDerElement parse(Uint8List bytes, [int offset = 0]) {
    if (offset + 2 > bytes.length) throw TomDerException('truncated element');
    final tag = bytes[offset];
    if (tag & 0x1f == 0x1f) throw TomDerException('a multi-byte tag');
    var length = bytes[offset + 1];
    var at = offset + 2;
    if (length & 0x80 != 0) {
      final count = length & 0x7f;
      if (count == 0) throw TomDerException('an indefinite length');
      if (count > 4) throw TomDerException('a length of $count bytes');
      if (at + count > bytes.length) throw TomDerException('truncated length');
      if (bytes[at] == 0) throw TomDerException('a padded length');
      length = 0;
      for (var k = 0; k < count; k++) {
        length = (length << 8) | bytes[at + k];
      }
      if (length < 0x80) throw TomDerException('a long-form short length');
      at += count;
    }
    if (at + length > bytes.length) throw TomDerException('truncated content');
    return TomDerElement._(bytes, tag, offset, at, at + length);
  }

  /// The single element [bytes] hold, with nothing after it.
  static TomDerElement readAll(Uint8List bytes) {
    final element = parse(bytes);
    if (element.end != bytes.length) {
      throw TomDerException('${bytes.length - element.end} trailing bytes');
    }
    return element;
  }

  /// Whether the element is constructed (holds elements).
  bool get isConstructed => tag & 0x20 != 0;

  /// Whether the element is context-specific `[number]`.
  bool isContext(int number) => tag & 0xc0 == 0x80 && tag & 0x1f == number;

  /// Its content (a view into [bytes]).
  Uint8List get content => Uint8List.sublistView(bytes, contentStart, end);

  /// The whole element, identifier and length included (a view).
  Uint8List get encoded => Uint8List.sublistView(bytes, start, end);

  /// The elements its content holds, in order.
  List<TomDerElement> get children {
    if (!isConstructed) throw TomDerException('children of a primitive');
    final out = <TomDerElement>[];
    var i = contentStart;
    while (i < end) {
      final child = parse(bytes, i);
      if (child.end > end) throw TomDerException('a child past its parent');
      out.add(child);
      i = child.end;
    }
    return out;
  }

  /// Throws unless the element's tag is [expected]; returns the element.
  TomDerElement expect(int expected, [String? what]) {
    if (tag != expected) {
      throw TomDerException(
        '${what ?? 'an element'} with tag 0x${tag.toRadixString(16)} where '
        '0x${expected.toRadixString(16)} belongs',
      );
    }
    return this;
  }

  /// An `INTEGER`, signed, in its minimal encoding.
  BigInt get integer {
    expect(TomDerTag.integer, 'an integer');
    final v = content;
    if (v.isEmpty) throw TomDerException('an empty integer');
    if (v.length > 1 &&
        ((v[0] == 0x00 && v[1] & 0x80 == 0) ||
            (v[0] == 0xff && v[1] & 0x80 != 0))) {
      throw TomDerException('an integer with a superfluous leading byte');
    }
    var value = BigInt.zero;
    for (final b in v) {
      value = (value << 8) | BigInt.from(b);
    }
    if (v[0] & 0x80 != 0) value -= BigInt.one << (8 * v.length);
    return value;
  }

  /// An `INTEGER` that must be positive (an ECDSA `r` or `s`, a serial).
  BigInt get positiveInteger {
    final value = integer;
    if (value.sign <= 0) throw TomDerException('a non-positive integer');
    return value;
  }

  /// A `BOOLEAN` (DER: `0x00` or `0xff`).
  bool get boolean {
    expect(TomDerTag.boolean, 'a boolean');
    final v = content;
    if (v.length != 1 || (v[0] != 0 && v[0] != 0xff)) {
      throw TomDerException('a boolean that is not 0x00 or 0xff');
    }
    return v[0] == 0xff;
  }

  /// The bits of a `BIT STRING` with no unused bits, as bytes.
  Uint8List get bitStringBytes {
    expect(TomDerTag.bitString, 'a bit string');
    final v = content;
    if (v.isEmpty) throw TomDerException('an empty bit string');
    if (v[0] != 0) throw TomDerException('a bit string with unused bits');
    return Uint8List.sublistView(v, 1);
  }

  /// The bits of a `BIT STRING` as a list, bit 0 first (a key usage).
  List<bool> get bits {
    expect(TomDerTag.bitString, 'a bit string');
    final v = content;
    if (v.isEmpty || v[0] > 7 || (v.length == 1 && v[0] != 0)) {
      throw TomDerException('a malformed bit string');
    }
    final unused = v[0];
    final count = (v.length - 1) * 8 - unused;
    return [
      for (var i = 0; i < count; i++) v[1 + i ~/ 8] & (0x80 >> (i % 8)) != 0,
    ];
  }

  /// The content of an `OCTET STRING`.
  Uint8List get octets =>
      expect(TomDerTag.octetString, 'an octet string').content;

  /// An `OBJECT IDENTIFIER` in dotted form.
  String get objectIdentifier {
    expect(TomDerTag.objectIdentifier, 'an object identifier');
    final v = content;
    if (v.isEmpty || v.last & 0x80 != 0) {
      throw TomDerException('a malformed object identifier');
    }
    final arcs = <BigInt>[];
    var n = BigInt.zero;
    var first = true;
    for (final b in v) {
      if (first && b == 0x80) {
        throw TomDerException('an object identifier arc with leading zeros');
      }
      first = b & 0x80 == 0;
      n = (n << 7) | BigInt.from(b & 0x7f);
      if (b & 0x80 == 0) {
        arcs.add(n);
        n = BigInt.zero;
      }
    }
    final head = arcs.first;
    final forty = BigInt.from(40);
    final eighty = BigInt.from(80);
    final parts = head < forty
        ? [BigInt.zero, head]
        : head < eighty
        ? [BigInt.one, head - forty]
        : [BigInt.two, head - eighty];
    return [...parts, ...arcs.skip(1)].join('.');
  }

  /// A `UTCTime` or `GeneralizedTime`, in UTC, seconds given and `Z`.
  DateTime get time {
    final s = ascii.decode(content, allowInvalid: false);
    final String full;
    if (tag == TomDerTag.utcTime) {
      if (!RegExp(r'^\d{12}Z$').hasMatch(s)) {
        throw TomDerException('a UTCTime "$s"');
      }
      final yy = int.parse(s.substring(0, 2));
      full = '${yy < 50 ? 20 : 19}$s';
    } else if (tag == TomDerTag.generalizedTime) {
      if (!RegExp(r'^\d{14}Z$').hasMatch(s)) {
        throw TomDerException('a GeneralizedTime "$s"');
      }
      full = s;
    } else {
      throw TomDerException('a time with tag 0x${tag.toRadixString(16)}');
    }
    return DateTime.utc(
      int.parse(full.substring(0, 4)),
      int.parse(full.substring(4, 6)),
      int.parse(full.substring(6, 8)),
      int.parse(full.substring(8, 10)),
      int.parse(full.substring(10, 12)),
      int.parse(full.substring(12, 14)),
    );
  }

  /// A character string (UTF8String, PrintableString, IA5String,
  /// TeletexString, BMPString, UniversalString) as text.
  String get string {
    final v = content;
    switch (tag) {
      case TomDerTag.utf8String:
        return utf8.decode(v);
      case TomDerTag.printableString:
      case TomDerTag.ia5String:
        return ascii.decode(v);
      case TomDerTag.teletexString:
        return latin1.decode(v);
      case TomDerTag.bmpString:
        if (v.length.isOdd) throw TomDerException('an odd BMPString');
        return String.fromCharCodes([
          for (var i = 0; i < v.length; i += 2) (v[i] << 8) | v[i + 1],
        ]);
      case TomDerTag.universalString:
        if (v.length % 4 != 0) throw TomDerException('a short UniversalString');
        return String.fromCharCodes([
          for (var i = 0; i < v.length; i += 4)
            (v[i] << 24) | (v[i + 1] << 16) | (v[i + 2] << 8) | v[i + 3],
        ]);
      default:
        throw TomDerException('a string with tag 0x${tag.toRadixString(16)}');
    }
  }
}

/// [pem]'s blocks labelled [label] (e.g. `CERTIFICATE`), as DER, in order.
List<Uint8List> tomPemBlocks(String pem, {String label = 'CERTIFICATE'}) => [
  for (final m in RegExp(
    '-----BEGIN $label-----([A-Za-z0-9+/=\\s]+?)-----END $label-----',
  ).allMatches(pem))
    base64.decode(m.group(1)!.replaceAll(RegExp(r'\s'), '')),
];
