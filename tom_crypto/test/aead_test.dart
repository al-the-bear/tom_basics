/// The AEADs, HKDF, Poly1305 and the constant-time comparison against their
/// published test vectors (RFC 5869, RFC 8439, draft-irtf-cfrg-xchacha,
/// NIST's GCM test cases), against package:cryptography for random inputs,
/// and refusing a changed tag, ciphertext, nonce or associated data.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as pkg;
import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

Uint8List _hex(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s'), '');
  return Uint8List.fromList([
    for (var i = 0; i < clean.length; i += 2)
      int.parse(clean.substring(i, i + 2), radix: 16),
  ]);
}

String _toHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _range(int from, int to) =>
    Uint8List.fromList([for (var i = from; i <= to; i++) i]);

const _sunscreen =
    "Ladies and Gentlemen of the class of '99: If I could offer you only "
    'one tip for the future, sunscreen would be it.';

Matcher _refused(String key) =>
    throwsA(isA<TomAeadException>().having((e) => e.key, 'key', key));

void main() {
  group('tomConstantTimeBytesEquals', () {
    test('CTE-01: equal, different and differently long', () {
      expect(tomConstantTimeBytesEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(tomConstantTimeBytesEquals([], []), isTrue);
      expect(tomConstantTimeBytesEquals([1, 2, 3], [1, 2, 4]), isFalse);
      expect(tomConstantTimeBytesEquals([1, 2, 3], [1, 2]), isFalse);
      expect(
        tomConstantTimeBytesEquals([0x101], [0x01]),
        isTrue,
        reason: 'bytes',
      );
    });
  });

  group('TomHkdf (RFC 5869)', () {
    test('HKDF-01: A.1, basic SHA-256', () {
      final ikm = Uint8List(22)..fillRange(0, 22, 0x0b);
      final salt = _range(0x00, 0x0c);
      final info = _range(0xf0, 0xf9);
      final prk = TomHkdf.sha256.extract(ikm, salt: salt);
      expect(
        _toHex(prk),
        '077709362c2e32df0ddc3f0dc47bba63'
        '90b6c73bb50f9c3122ec844ad7c2b3e5',
      );
      expect(
        _toHex(TomHkdf.sha256.expand(prk, info: info, length: 42)),
        '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf'
        '34007208d5b887185865',
      );
    });

    test('HKDF-02: A.2, longer inputs and outputs', () {
      final okm = TomHkdf.sha256.derive(
        _range(0x00, 0x4f),
        salt: _range(0x60, 0xaf),
        info: _range(0xb0, 0xff),
        length: 82,
      );
      expect(
        _toHex(okm),
        'b11e398dc80327a1c8e7f78c596a49344f012eda2d4efad8a050cc4c19afa97c'
        '59045a99cac7827271cb41c65e590e09da3275600c2f09b8367793a9aca3db71'
        'cc30c58179ec3e87c14c01d5c1f3434f1d87',
      );
    });

    test('HKDF-03: A.3, empty salt and info', () {
      final ikm = Uint8List(22)..fillRange(0, 22, 0x0b);
      expect(
        _toHex(TomHkdf.sha256.extract(ikm)),
        '19ef24a32c717b167f33a91d6f648bdf96596776afdb6377ac434c1c293ccb04',
      );
      expect(
        _toHex(TomHkdf.sha256.derive(ikm, salt: const [], length: 42)),
        '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d'
        '9d201395faa4b61a96c8',
      );
    });

    test(
      'HKDF-04: SHA-256 and SHA-512 agree with package:cryptography',
      () async {
        final random = Random(5869);
        List<int> bytes(int n) => [
          for (var i = 0; i < n; i++) random.nextInt(256),
        ];
        for (final (ours, theirs) in [
          (TomHkdf.sha256, pkg.Hmac.sha256()),
          (TomHkdf.sha512, pkg.Hmac.sha512()),
        ]) {
          for (final length in [1, 32, 64, 100, ours.maxLength]) {
            final ikm = bytes(40);
            final salt = bytes(17);
            final info = bytes(9);
            final expected = await pkg.Hkdf(
              hmac: theirs,
              outputLength: length,
            ).deriveKey(secretKey: pkg.SecretKey(ikm), nonce: salt, info: info);
            expect(
              ours.derive(ikm, salt: salt, info: info, length: length),
              await expected.extractBytes(),
              reason: '${ours.name}, $length bytes',
            );
          }
        }
      },
    );

    test('HKDF-05: lengths outside the bounds are refused', () {
      final prk = Uint8List(32);
      expect(() => TomHkdf.sha256.expand(prk, length: 8161), throwsRangeError);
      expect(TomHkdf.sha256.expand(prk, length: 8160), hasLength(8160));
      expect(TomHkdf.sha512.maxLength, 16320);
      expect(
        () => TomHkdf.sha512.expand(prk, length: 16),
        throwsArgumentError,
        reason: 'a SHA-512 pseudorandom key has 64 bytes',
      );
      expect(TomHkdf.sha256.expand(prk, length: 0), isEmpty);
    });
  });

  group('TomPoly1305', () {
    test('P1305-01: RFC 8439 2.5.2', () {
      final key = _hex(
        '85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b',
      );
      final tag = TomPoly1305.compute(key, [
        utf8.encode('Cryptographic Forum Research Group'),
      ]);
      expect(_toHex(tag), 'a8061dc1305136c6c22b8baf0c0127a9');
    });

    test('P1305-02: parts of any length give the tag of the whole', () async {
      final random = Random(8439);
      for (final length in [0, 1, 15, 16, 17, 63, 64, 65, 1000, 4099]) {
        final key = [for (var i = 0; i < 32; i++) random.nextInt(256)];
        final message = Uint8List.fromList([
          for (var i = 0; i < length; i++) random.nextInt(256),
        ]);
        final whole = TomPoly1305.compute(key, [message]);
        final cut = length ~/ 3;
        final split = TomPoly1305.compute(key, [
          message.sublist(0, cut),
          message.sublist(cut, cut + 1 > length ? length : cut + 1),
          if (cut + 1 < length) message.sublist(cut + 1),
        ]);
        expect(split, whole, reason: '$length bytes');
        if (length == 0) {
          // RFC 8439 2.5: no block is added, so the tag is s, the key's
          // second half. package:cryptography's Poly1305 answers another
          // tag for the empty message only; its AEADs never ask for one.
          expect(whole, key.sublist(16));
          continue;
        }
        final expected = await pkg.Poly1305().calculateMac(
          message,
          secretKey: pkg.SecretKey(key),
        );
        expect(whole, expected.bytes, reason: '$length bytes');
      }
    });

    test('P1305-03: a finished computation refuses more', () {
      final mac = TomPoly1305(Uint8List(32))..add([1]);
      mac.finish();
      expect(() => mac.add([2]), throwsStateError);
      expect(mac.finish, throwsStateError);
      expect(() => TomPoly1305(Uint8List(16)), throwsArgumentError);
    });
  });

  group('TomAead vectors', () {
    test('AEAD-01: ChaCha20-Poly1305, RFC 8439 2.8.2', () {
      final key = _range(0x80, 0x9f);
      final nonce = _hex('070000004041424344454647');
      final aad = _hex('50515253c0c1c2c3c4c5c6c7');
      final box = TomAead.chaCha20Poly1305.seal(
        key,
        utf8.encode(_sunscreen),
        nonce: nonce,
        aad: aad,
      );
      expect(
        _toHex(box.ciphertext),
        'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6'
        '3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36'
        '92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc'
        '3ff4def08e4b7a9de576d26586cec64b6116',
      );
      expect(_toHex(box.tag), '1ae10b594f09e26a7e902ecbd0600691');
      expect(
        utf8.decode(TomAead.chaCha20Poly1305.openBox(key, box, aad: aad)),
        _sunscreen,
      );
    });

    test('AEAD-02: XChaCha20-Poly1305, draft-irtf-cfrg-xchacha A.3.1', () {
      final key = _range(0x80, 0x9f);
      final nonce = _range(0x40, 0x57);
      final aad = _hex('50515253c0c1c2c3c4c5c6c7');
      final box = TomAead.xChaCha20Poly1305.seal(
        key,
        utf8.encode(_sunscreen),
        nonce: nonce,
        aad: aad,
      );
      expect(
        _toHex(box.ciphertext),
        'bd6d179d3e83d43b9576579493c0e939572a1700252bfaccbed2902c21396cbb'
        '731c7f1b0b4aa6440bf3a82f4eda7e39ae64c6708c54c216cb96b72e1213b452'
        '2f8c9ba40db5d945b11b69b982c1bb9e3f3fac2bc369488f76b2383565d3fff9'
        '21f9664c97637da9768812f615c68b13b52e',
      );
      expect(_toHex(box.tag), 'c0875924c1c7987947deafd8780acf49');
      expect(
        utf8.decode(TomAead.xChaCha20Poly1305.openBox(key, box, aad: aad)),
        _sunscreen,
      );
    });

    test('AEAD-03: AES-256-GCM, NIST GCM test cases 13, 14 and 16', () {
      final gcm = TomAead.aes256Gcm;
      final zero = Uint8List(32);
      final empty = gcm.seal(zero, const [], nonce: Uint8List(12));
      expect(empty.ciphertext, isEmpty);
      expect(_toHex(empty.tag), '530f8afbc74536b9a963b4f1c4cb738b');

      final block = gcm.seal(zero, Uint8List(16), nonce: Uint8List(12));
      expect(_toHex(block.ciphertext), 'cea7403d4d606b6e074ec5d3baf39d18');
      expect(_toHex(block.tag), 'd0d1c8a799996bf0265b98b5d48ab919');

      final key = _hex(
        'feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308',
      );
      final plaintext = _hex(
        'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
        '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39',
      );
      final aad = _hex('feedfacedeadbeeffeedfacedeadbeefabaddad2');
      final box = gcm.seal(
        key,
        plaintext,
        nonce: _hex('cafebabefacedbaddecaf888'),
        aad: aad,
      );
      expect(
        _toHex(box.ciphertext),
        '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
        '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662',
      );
      expect(_toHex(box.tag), '76fc6ece0f4e1768cddf8853bb2d551b');
      expect(gcm.openBox(key, box, aad: aad), plaintext);
    });
  });

  for (final aead in [
    TomAead.aes256Gcm,
    TomAead.chaCha20Poly1305,
    TomAead.xChaCha20Poly1305,
  ]) {
    group(aead.name, () {
      final random = Random(aead.nonceLength);
      Uint8List bytes(int n) =>
          Uint8List.fromList([for (var i = 0; i < n; i++) random.nextInt(256)]);

      test('AEAD-10: the same bytes as package:cryptography', () async {
        final reference = switch (aead.name) {
          'aes-256-gcm' => pkg.AesGcm.with256bits(),
          'chacha20-poly1305' => pkg.Chacha20.poly1305Aead(),
          _ => pkg.Xchacha20.poly1305Aead(),
        };
        for (final length in [0, 1, 63, 64, 65, 1000, 70001]) {
          final key = bytes(32);
          final nonce = bytes(aead.nonceLength);
          final aad = bytes(length % 23);
          final plaintext = bytes(length);
          final ours = aead.seal(key, plaintext, nonce: nonce, aad: aad);
          final theirs = await reference.encrypt(
            plaintext,
            secretKey: pkg.SecretKey(key),
            nonce: nonce,
            aad: aad,
          );
          expect(ours.ciphertext, theirs.cipherText, reason: '$length');
          expect(ours.tag, theirs.mac.bytes, reason: '$length');
          expect(aead.openBox(key, ours, aad: aad), plaintext);
        }
      });

      test('AEAD-11: a changed tag, ciphertext, nonce or aad is refused', () {
        final key = bytes(32);
        final aad = utf8.encode('header');
        final sealed = aead.sealCombined(key, utf8.encode('secret'), aad: aad);
        expect(utf8.decode(aead.openCombined(key, sealed, aad: aad)), 'secret');
        final failed = _refused(TomAeadException.authenticationFailedKey);
        for (final at in [
          0,
          aead.nonceLength,
          sealed.length - aead.tagLength,
          sealed.length - 1,
        ]) {
          final changed = Uint8List.fromList(sealed)..[at] ^= 1;
          expect(
            () => aead.openCombined(key, changed, aad: aad),
            failed,
            reason: 'byte $at changed',
          );
        }
        expect(
          () => aead.openCombined(key, sealed, aad: utf8.encode('Header')),
          failed,
        );
        expect(() => aead.openCombined(key, sealed), failed);
        expect(() => aead.openCombined(bytes(32), sealed, aad: aad), failed);
        final box = aead.seal(key, [1, 2, 3]);
        expect(
          () => aead.open(
            key,
            box.ciphertext,
            nonce: box.nonce,
            tag: box.tag.sublist(0, 12),
          ),
          failed,
          reason: 'a truncated tag',
        );
      });

      test('AEAD-12: lengths: combined form, too short, wrong key', () {
        final key = bytes(32);
        final sealed = aead.sealCombined(key, bytes(10));
        expect(sealed, hasLength(aead.nonceLength + 10 + aead.tagLength));
        expect(
          () => aead.openCombined(
            key,
            Uint8List(aead.nonceLength + aead.tagLength - 1),
          ),
          _refused(TomAeadException.malformedKey),
        );
        expect(() => aead.seal(bytes(16), [1]), throwsArgumentError);
        expect(
          () => aead.seal(key, [1], nonce: bytes(aead.nonceLength + 1)),
          throwsArgumentError,
        );
        expect(aead.newNonce(), hasLength(aead.nonceLength));
        expect(aead.newNonce(), isNot(aead.newNonce()));
      });
    });
  }
}
