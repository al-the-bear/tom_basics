/// The signature registry: Ed25519 built in, verified against RFC 8032's test
/// vectors; malformed input refused; algorithms registered and replaced.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

Uint8List _hex(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

class _Always implements TomSignatureAlgorithm {
  _Always(this.answer);

  final bool answer;

  @override
  String get name => 'always';

  @override
  Future<bool> verify(Uint8List publicKey, Uint8List message, Uint8List s) =>
      Future.value(answer);
}

void main() {
  tearDown(TomSignatures.reset);

  group('Ed25519', () {
    // RFC 8032 §7.1, TEST 2: a one-byte message.
    final seed = _hex(
      '4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb',
    );
    final publicKey = _hex(
      '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c',
    );
    final message = _hex('72');
    final signature = _hex(
      '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da'
      '085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00',
    );

    test('derives the public key and signs as RFC 8032 says', () {
      expect(TomEd25519Signature.publicKeyOf(seed), publicKey);
      expect(TomEd25519Signature.sign(seed, message), signature);
    });

    test(
      'verifies a signature, and refuses a changed message or signature',
      () async {
        expect(
          await TomSignatures.verify(
            TomSignatures.ed25519,
            publicKey,
            message,
            signature,
          ),
          isTrue,
        );
        expect(
          await TomSignatures.verify(
            TomSignatures.ed25519,
            publicKey,
            _hex('73'),
            signature,
          ),
          isFalse,
        );
        final flipped = Uint8List.fromList(signature)..[0] ^= 1;
        expect(
          await TomSignatures.verify(
            TomSignatures.ed25519,
            publicKey,
            message,
            flipped,
          ),
          isFalse,
        );
      },
    );

    test(
      'a key or signature of the wrong length is an invalid signature',
      () async {
        const ed = TomEd25519Signature();
        expect(await ed.verify(Uint8List(31), message, signature), isFalse);
        expect(await ed.verify(publicKey, message, Uint8List(63)), isFalse);
      },
    );

    test('signs and verifies with a fresh seed', () async {
      final fresh = TomEd25519Signature.generateSeed();
      final data = Uint8List.fromList(utf8.encode('hello'));
      final signed = TomEd25519Signature.sign(fresh, data);
      expect(
        await const TomEd25519Signature().verify(
          TomEd25519Signature.publicKeyOf(fresh),
          data,
          signed,
        ),
        isTrue,
      );
      expect(
        await const TomEd25519Signature().verify(publicKey, data, signed),
        isFalse,
        reason: 'another key',
      );
    });
  });

  group('the registry', () {
    test('holds Ed25519 and refuses an unknown name', () async {
      expect(TomSignatures.names, [TomSignatures.ed25519]);
      expect(TomSignatures.lookup(TomSignatures.mlDsa65), isNull);
      expect(
        await TomSignatures.verify(
          TomSignatures.mlDsa65,
          Uint8List(1),
          Uint8List(1),
          Uint8List(1),
        ),
        isFalse,
      );
    });

    test('registers, replaces and resets', () async {
      TomSignatures.register(_Always(true));
      expect(
        await TomSignatures.verify(
          'always',
          Uint8List(0),
          Uint8List(0),
          Uint8List(0),
        ),
        isTrue,
      );
      TomSignatures.register(_Always(false));
      expect(
        await TomSignatures.verify(
          'always',
          Uint8List(0),
          Uint8List(0),
          Uint8List(0),
        ),
        isFalse,
      );
      TomSignatures.reset();
      expect(TomSignatures.lookup('always'), isNull);
      expect(TomSignatures.lookup(TomSignatures.ed25519), isNotNull);
    });
  });
}
