/// The strict DER reader: the forms DER allows read, the BER forms refused.
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

TomDerElement _der(String hex) => TomDerElement.readAll(
  Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]),
);

Matcher get _malformed => throwsA(isA<TomDerException>());

void main() {
  group('TomDerElement', () {
    test('DER-1: integers, signed and minimal', () {
      expect(_der('020100').integer, BigInt.zero);
      expect(_der('02020080').integer, BigInt.from(128));
      expect(_der('0201ff').integer, BigInt.from(-1));
      expect(() => _der('02020001').integer, _malformed);
      expect(() => _der('0202ff80').integer, _malformed);
      expect(() => _der('0200').integer, _malformed);
      expect(() => _der('020100').positiveInteger, _malformed);
    });

    test('DER-2: lengths in their shortest form only', () {
      expect(() => _der('3080'), _malformed); // indefinite
      expect(() => _der('04810100'), _malformed); // long form for 1
      expect(() => _der('0482000100'), _malformed); // padded
      expect(() => _der('040201'), _malformed); // truncated
      expect(() => _der('04010000'), _malformed); // trailing byte
      expect(() => _der('1f0100'), _malformed); // multi-byte tag
    });

    test('DER-3: object identifiers', () {
      expect(
        _der('06082a8648ce3d030107').objectIdentifier,
        '1.2.840.10045.3.1.7',
      );
      expect(_der('06052b81040022').objectIdentifier, '1.3.132.0.34');
      expect(() => _der('0603808001').objectIdentifier, _malformed);
      expect(() => _der('060182').objectIdentifier, _malformed);
    });

    test('DER-4: times', () {
      // 491231235959Z is 2049, 500101000000Z is 1950 (RFC 5280).
      expect(
        _der('170d3439313233313233353935395a').time,
        DateTime.utc(2049, 12, 31, 23, 59, 59),
      );
      expect(_der('170d3530303130313030303030305a').time.year, 1950);
      expect(
        _der('180f32303530303130313030303030305a').time,
        DateTime.utc(2050),
      );
      expect(() => _der('170b3439313233313233355a').time, _malformed);
    });

    test('DER-5: booleans, bit strings, strings', () {
      expect(_der('0101ff').boolean, isTrue);
      expect(() => _der('010101').boolean, _malformed);
      expect(_der('03020186').bits, [
        true,
        false,
        false,
        false,
        false,
        true,
        true,
      ]);
      expect(_der('030300abcd').bitStringBytes, [0xab, 0xcd]);
      expect(() => _der('03020186').bitStringBytes, _malformed);
      expect(_der('0c03c3a46b').string, 'äk');
      expect(_der('1e0400e4006b').string, 'äk');
    });

    test('DER-6: children of a constructed element', () {
      final sequence = _der('3006020101020102');
      expect(sequence.children.map((c) => c.integer.toInt()), [1, 2]);
      expect(() => _der('020101').children, _malformed);
    });
  });

  test('DER-7: tomPemBlocks reads the blocks of a label in order', () {
    const pem =
        '-----BEGIN CERTIFICATE-----\nAQI=\n-----END CERTIFICATE-----\n'
        '-----BEGIN KEY-----\nAw==\n-----END KEY-----\n'
        '-----BEGIN CERTIFICATE-----\nBA==\n-----END CERTIFICATE-----';
    expect(tomPemBlocks(pem), [
      [1, 2],
      [4],
    ]);
    expect(tomPemBlocks(pem, label: 'KEY'), [
      [3],
    ]);
  });
}
