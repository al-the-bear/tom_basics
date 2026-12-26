/// ECDSA verification over P-256 and P-384, held to Project Wycheproof's test
/// vectors (DER and IEEE P1363 signatures), and the EC point checks.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

Uint8List _hex(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

BigInt _int(String hex) => BigInt.parse(hex.isEmpty ? '0' : hex, radix: 16);

TomEcdsaHash _hash(String sha) => switch (sha) {
  'SHA-256' => TomEcdsaHash.sha256,
  'SHA-384' => TomEcdsaHash.sha384,
  'SHA-512' => TomEcdsaHash.sha512,
  _ => throw ArgumentError(sha),
};

TomEcCurve _curve(String name) => switch (name) {
  'secp256r1' => TomEcCurve.p256,
  'secp384r1' => TomEcCurve.p384,
  _ => throw ArgumentError(name),
};

/// Runs every vector of the Wycheproof file [name]: a `valid` signature must
/// verify, an `invalid` one must not (an `acceptable` one may do either).
void _wycheproof(String name, {required bool p1363}) {
  final file = File('test/fixtures/wycheproof/$name');
  final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  test('$name: every vector', () {
    final failures = <String>[];
    var checked = 0;
    for (final group in json['testGroups'] as List) {
      final key = group['publicKey'] as Map<String, dynamic>;
      final curve = _curve(key['curve'] as String);
      final publicKey = TomEcPublicKey.fromPoint(
        curve,
        _hex(key['uncompressed'] as String),
      );
      expect(publicKey.x, _int(key['wx'] as String));
      final hash = _hash(group['sha'] as String);
      for (final t in group['tests'] as List) {
        final message = _hex(t['msg'] as String);
        final signature = _hex(t['sig'] as String);
        final ok = p1363
            ? TomEcdsa.verifyRaw(publicKey, message, signature, hash: hash)
            : TomEcdsa.verifyDer(publicKey, message, signature, hash: hash);
        final result = t['result'] as String;
        if ((result == 'valid' && !ok) || (result == 'invalid' && ok)) {
          failures.add('tcId ${t['tcId']} (${t['comment']}): $result, got $ok');
        }
        checked++;
      }
    }
    expect(checked, json['numberOfTests']);
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}

void main() {
  group('Wycheproof', () {
    _wycheproof('ecdsa_secp256r1_sha256_test.json', p1363: false);
    _wycheproof('ecdsa_secp384r1_sha384_test.json', p1363: false);
    _wycheproof('ecdsa_secp384r1_sha256_test.json', p1363: false);
    _wycheproof('ecdsa_secp256r1_sha256_p1363_test.json', p1363: true);
    _wycheproof('ecdsa_secp384r1_sha384_p1363_test.json', p1363: true);
  });

  group('TomEcPublicKey', () {
    final generator = TomEcCurve.p256.domain.G;
    final gx = generator.x!.toBigInteger()!;
    final gy = generator.y!.toBigInteger()!;

    test('EC-1: a point on the curve is taken; uncompressed round-trips', () {
      final key = TomEcPublicKey.fromCoordinates(TomEcCurve.p256, gx, gy);
      final again = TomEcPublicKey.fromPoint(TomEcCurve.p256, key.uncompressed);
      expect(again.x, gx);
      expect(again.y, gy);
    });

    test('EC-2: a point off the curve is refused', () {
      expect(
        () => TomEcPublicKey.fromCoordinates(
          TomEcCurve.p256,
          gx,
          gy + BigInt.one,
        ),
        throwsA(
          isA<TomDerException>().having(
            (e) => e.key,
            'key',
            TomEcdsa.invalidPoint,
          ),
        ),
      );
    });

    test('EC-3: a compressed point is decompressed', () {
      final x = TomEcPublicKey.fromCoordinates(
        TomEcCurve.p256,
        gx,
        gy,
      ).uncompressed.sublist(1, 33);
      final prefix = gy.isEven ? 0x02 : 0x03;
      final key = TomEcPublicKey.fromPoint(
        TomEcCurve.p256,
        Uint8List.fromList([prefix, ...x]),
      );
      expect(key.y, gy);
    });

    test('EC-4: a point of the wrong length is refused', () {
      expect(
        () => TomEcPublicKey.fromPoint(TomEcCurve.p384, Uint8List(65)),
        throwsA(isA<TomDerException>()),
      );
    });
  });

  group('TomEcdsa', () {
    test(
      'EC-5: DER signatures encode and parse back; BER forms are refused',
      () {
        final der = TomEcdsa.encodeDerSignature(BigInt.from(0x80), BigInt.one);
        expect(der, [0x30, 0x07, 0x02, 0x02, 0x00, 0x80, 0x02, 0x01, 0x01]);
        expect(TomEcdsa.parseDerSignature(der), (
          BigInt.from(0x80),
          BigInt.one,
        ));
        // A superfluous leading zero, a long-form length, trailing bytes.
        expect(TomEcdsa.parseDerSignature(_hex('3007020200010201ff')), isNull);
        expect(TomEcdsa.parseDerSignature(_hex('308106020101020101')), isNull);
        expect(
          TomEcdsa.parseDerSignature(_hex('30060201010201010000')),
          isNull,
        );
        expect(TomEcdsa.parseDerSignature(_hex('3006020100020101')), isNull);
      },
    );

    test('EC-6: curve and hash fixed by the caller: a signature checked with '
        'another hash fails', () {
      final file = File(
        'test/fixtures/wycheproof/ecdsa_secp256r1_sha256_test.json',
      );
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final group = (json['testGroups'] as List).first as Map<String, dynamic>;
      final key = TomEcPublicKey.fromPoint(
        TomEcCurve.p256,
        _hex((group['publicKey'] as Map)['uncompressed'] as String),
      );
      final valid =
          (group['tests'] as List).firstWhere((t) => t['result'] == 'valid')
              as Map<String, dynamic>;
      final message = _hex(valid['msg'] as String);
      final signature = _hex(valid['sig'] as String);
      expect(TomEcdsa.verifyDer(key, message, signature), isTrue);
      expect(
        TomEcdsa.verifyDer(key, message, signature, hash: TomEcdsaHash.sha384),
        isFalse,
      );
    });
  });
}
