/// AES key wrap against the RFC 3394 and RFC 5649 test vectors, and the RSA
/// AES key wrap (PKCS #11 `CKM_RSA_AES_KEY_WRAP`) the key services import in.
library;

import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

Uint8List _h(String text) => Uint8List.fromList([
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
]);

Matcher _wrapError(String key) =>
    throwsA(isA<TomKeyWrapException>().having((e) => e.key, 'key', key));

AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey> _rsa(int bits) {
  final random = FortunaRandom()
    ..seed(KeyParameter(TomSecureBytes.generate(32)));
  final generator = RSAKeyGenerator()
    ..init(
      ParametersWithRandom(
        RSAKeyGeneratorParameters(BigInt.from(65537), bits, 64),
        random,
      ),
    );
  return generator.generateKeyPair();
}

void main() {
  group('RFC 3394', () {
    final kek128 = _h('000102030405060708090A0B0C0D0E0F');
    final kek256 = _h(
      '000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F',
    );

    test('4.1: 128 bits of key data with a 128-bit KEK', () {
      final key = _h('00112233445566778899AABBCCDDEEFF');
      final wrapped = _h('1FA68B0A8112B447AEF34BD8FB5A7B829D3E862371D2CFE5');
      expect(TomAesKeyWrap.wrap(kek128, key), wrapped);
      expect(TomAesKeyWrap.unwrap(kek128, wrapped), key);
    });

    test('4.6: 256 bits of key data with a 256-bit KEK', () {
      final key = _h(
        '00112233445566778899AABBCCDDEEFF000102030405060708090A0B0C0D0E0F',
      );
      final wrapped = _h(
        '28C9F404C4B810F4CBCCB35CFB87F8263F5786E2D80ED326'
        'CBC7F0E71A99F43BFB988B9B7A02DD21',
      );
      expect(TomAesKeyWrap.wrap(kek256, key), wrapped);
      expect(TomAesKeyWrap.unwrap(kek256, wrapped), key);
    });

    test('a changed byte, another KEK or a cut wrap does not unwrap', () {
      final wrapped = TomAesKeyWrap.wrap(kek128, Uint8List(16));
      final changed = Uint8List.fromList(wrapped)..[5] ^= 1;
      expect(
        () => TomAesKeyWrap.unwrap(kek128, changed),
        _wrapError('crypto.key_wrap.integrity'),
      );
      expect(
        () => TomAesKeyWrap.unwrap(kek256, wrapped),
        _wrapError('crypto.key_wrap.integrity'),
      );
      expect(
        () => TomAesKeyWrap.unwrap(kek128, wrapped.sublist(0, 16)),
        _wrapError('crypto.key_wrap.integrity'),
      );
    });

    test('key data of 8 bytes, or not a multiple of 8, is refused', () {
      for (final length in [8, 17]) {
        expect(
          () => TomAesKeyWrap.wrap(kek128, Uint8List(length)),
          _wrapError('crypto.key_wrap.invalid_input'),
        );
      }
    });

    test('a KEK of another length than 16, 24 or 32 bytes is refused', () {
      expect(
        () => TomAesKeyWrap.wrap(Uint8List(20), Uint8List(16)),
        _wrapError('crypto.key_wrap.invalid_key'),
      );
    });
  });

  group('RFC 5649', () {
    final kek = _h('5840df6e29b02af1ab493b705bf16ea1ae8338f4dcc176a8');

    test('6: 20 octets of key', () {
      final key = _h('c37b7e6492584340bed12207808941155068f738');
      final wrapped = _h(
        '138bdeaa9b8fa7fc61f97742e72248ee5ae6ae5360d1ae6a5f54f373fa543b6a',
      );
      expect(TomAesKeyWrap.wrapWithPadding(kek, key), wrapped);
      expect(TomAesKeyWrap.unwrapWithPadding(kek, wrapped), key);
    });

    test('6: 7 octets of key, one block', () {
      final key = _h('466f7250617369');
      final wrapped = _h('afbeb0f07dfbf5419200f2ccb50bb24f');
      expect(TomAesKeyWrap.wrapWithPadding(kek, key), wrapped);
      expect(TomAesKeyWrap.unwrapWithPadding(kek, wrapped), key);
    });

    test('every length from 1 to 40 bytes round-trips', () {
      for (var length = 1; length <= 40; length++) {
        final key = TomSecureBytes.generate(length);
        final wrapped = TomAesKeyWrap.wrapWithPadding(kek, key);
        expect(wrapped.length, (length + 7) ~/ 8 * 8 + 8, reason: '$length');
        expect(TomAesKeyWrap.unwrapWithPadding(kek, wrapped), key);
      }
    });

    test('a changed byte or a changed length does not unwrap', () {
      final wrapped = TomAesKeyWrap.wrapWithPadding(kek, Uint8List(20));
      for (var i = 0; i < wrapped.length; i++) {
        final changed = Uint8List.fromList(wrapped)..[i] ^= 0x80;
        expect(
          () => TomAesKeyWrap.unwrapWithPadding(kek, changed),
          _wrapError('crypto.key_wrap.integrity'),
          reason: 'byte $i',
        );
      }
    });

    test('nothing to wrap is refused', () {
      expect(
        () => TomAesKeyWrap.wrapWithPadding(kek, const []),
        _wrapError('crypto.key_wrap.invalid_input'),
      );
    });
  });

  group('RSA AES key wrap', () {
    final pair = _rsa(2048);

    test('the material comes back for the private key, with either hash', () {
      final material = TomSecureBytes.generate(32);
      for (final hash in TomOaepHash.values) {
        final wrapped = TomRsaAesKeyWrap.wrap(
          pair.publicKey,
          material,
          hash: hash,
        );
        // 256 bytes of RSA-OAEP, then 40 of AES-KWP around 32.
        expect(wrapped, hasLength(256 + 40));
        expect(
          TomRsaAesKeyWrap.unwrap(pair.privateKey, wrapped, hash: hash),
          material,
        );
      }
    });

    test('each wrap draws a fresh AES key', () {
      final material = TomSecureBytes.generate(32);
      expect(
        TomRsaAesKeyWrap.wrap(pair.publicKey, material),
        isNot(TomRsaAesKeyWrap.wrap(pair.publicKey, material)),
      );
    });

    test('another RSA key, another hash or a changed byte is refused', () {
      final wrapped = TomRsaAesKeyWrap.wrap(
        pair.publicKey,
        TomSecureBytes.generate(32),
      );
      expect(
        () => TomRsaAesKeyWrap.unwrap(_rsa(2048).privateKey, wrapped),
        _wrapError('crypto.key_wrap.integrity'),
      );
      expect(
        () => TomRsaAesKeyWrap.unwrap(
          pair.privateKey,
          wrapped,
          hash: TomOaepHash.sha1,
        ),
        _wrapError('crypto.key_wrap.integrity'),
      );
      final changed = Uint8List.fromList(wrapped)..[wrapped.length - 3] ^= 1;
      expect(
        () => TomRsaAesKeyWrap.unwrap(pair.privateKey, changed),
        _wrapError('crypto.key_wrap.integrity'),
      );
      expect(
        () => TomRsaAesKeyWrap.unwrap(pair.privateKey, wrapped.sublist(0, 256)),
        _wrapError('crypto.key_wrap.integrity'),
      );
    });
  });
}
