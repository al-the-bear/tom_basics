/// Passphrase-protected key files opened in memory: encrypted PKCS #8 and
/// PKCS #12, made by LibreSSL (and, for the SHA-256 and SHA-512 PRFs, by
/// `fixtures/key_files/make_pbes2.py`), each opening to the PKCS #8 key the
/// fixtures `rsa_plain.der` / `ec_plain.der` hold.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

const _passphrase = 'tenant key passphrase';

Uint8List _fixture(String name) =>
    File('test/fixtures/key_files/$name').readAsBytesSync();

TomProtectedValue _pass([String text = _passphrase]) =>
    TomProtectedValue.of(text);

Matcher _keyFile(String key) =>
    throwsA(isA<TomKeyFileException>().having((e) => e.key, 'key', key));

void main() {
  final rsa = _fixture('rsa_plain.der');
  final ec = _fixture('ec_plain.der');

  group('encrypted PKCS #8', () {
    for (final (name, plain) in [
      ('rsa_pbes2_aes256.pem', 'rsa'), // PBES2, PBKDF2 HMAC-SHA-1, AES-256
      ('rsa_pbes2_aes128_sha1.der', 'rsa'), // DER, AES-128
      ('rsa_pbes2_des3.pem', 'rsa'), // PBES2, DES-EDE3-CBC
      ('rsa_pkcs12pbe_3des.pem', 'rsa'), // PKCS #12 PBE inside PKCS #8
      ('rsa_pbes2_aes256_sha256.pem', 'rsa'), // PBKDF2 HMAC-SHA-256
      ('ec_pbes2_aes256.pem', 'ec'),
      ('ec_pbes2_aes256_sha512.pem', 'ec'), // PBKDF2 HMAC-SHA-512
    ]) {
      test('$name opens to the $plain key', () {
        final key = TomKeyFiles.openPkcs8(_fixture(name), _pass());
        expect(key.withRevealed(Uint8List.fromList), plain == 'rsa' ? rsa : ec);
        final detected = TomKeyFiles.open(_fixture(name), _pass());
        expect(detected.digest, key.digest);
      });
    }

    test('a wrong passphrase is refused', () {
      for (final name in [
        'rsa_pbes2_aes256.pem',
        'rsa_pbes2_des3.pem',
        'rsa_pkcs12pbe_3des.pem',
      ]) {
        expect(
          () => TomKeyFiles.openPkcs8(_fixture(name), _pass('wrong')),
          _keyFile('crypto.key_file.wrong_passphrase'),
          reason: name,
        );
      }
    });
  });

  group('PKCS #12', () {
    for (final (name, plain) in [
      ('rsa_legacy.p12', 'rsa'), // 3DES key bag, RC2-40 certificates, SHA-1 MAC
      ('rsa_aes256.p12', 'rsa'), // PBES2 AES-256, SHA-256 MAC
      ('ec_nocerts.p12', 'ec'),
    ]) {
      test('$name opens to the $plain key', () {
        final key = TomKeyFiles.openPkcs12(_fixture(name), _pass());
        expect(key.withRevealed(Uint8List.fromList), plain == 'rsa' ? rsa : ec);
        expect(TomKeyFiles.open(_fixture(name), _pass()).digest, key.digest);
      });
    }

    test('a wrong passphrase fails the MAC', () {
      for (final name in ['rsa_legacy.p12', 'rsa_aes256.p12']) {
        expect(
          () => TomKeyFiles.openPkcs12(_fixture(name), _pass('wrong')),
          _keyFile('crypto.key_file.wrong_passphrase'),
          reason: name,
        );
      }
    });

    test('a changed byte fails the MAC', () {
      final file = _fixture('rsa_aes256.p12');
      file[file.length ~/ 2] ^= 1;
      expect(
        () => TomKeyFiles.openPkcs12(file, _pass()),
        throwsA(isA<TomKeyFileException>()),
      );
    });
  });

  group('the passphrase', () {
    test('is disposed after a successful open', () {
      final passphrase = _pass();
      TomKeyFiles.open(_fixture('rsa_aes256.p12'), passphrase);
      expect(passphrase.isDisposed, isTrue);
    });

    test('is disposed after a failed open', () {
      for (final file in [
        _fixture('rsa_pbes2_aes256.pem'),
        _fixture('rsa_plain.der'),
        Uint8List.fromList([1, 2, 3]),
      ]) {
        final passphrase = _pass('wrong');
        expect(
          () => TomKeyFiles.open(file, passphrase),
          throwsA(isA<TomKeyFileException>()),
        );
        expect(passphrase.isDisposed, isTrue);
      }
    });
  });

  group('refusals', () {
    test('a plain PKCS #8 key, DER or PEM, is not encrypted', () {
      final pem =
          '-----BEGIN PRIVATE KEY-----\n'
          '${base64.encode(rsa)}\n-----END PRIVATE KEY-----\n';
      for (final file in [rsa, Uint8List.fromList(pem.codeUnits)]) {
        expect(
          () => TomKeyFiles.open(file, _pass()),
          _keyFile('crypto.key_file.not_encrypted'),
        );
      }
    });

    test('bytes that are no key file are malformed', () {
      for (final file in [
        Uint8List(0),
        Uint8List.fromList([0x30, 0x03, 0x02, 0x01]),
        Uint8List.fromList([0x30, 0x03, 0x30, 0x01, 0x00]),
        _fixture('cert.pem'),
      ]) {
        expect(
          () => TomKeyFiles.open(file, _pass()),
          _keyFile('crypto.key_file.malformed'),
        );
      }
    });

    test('an iteration count of 0 is malformed', () {
      // The SHA-256 fixture's 4096 iterations, INTEGER 0x1000, set to 0.
      final file = _fixture('rsa_pbes2_aes256_sha256.pem');
      final der = _derOfPem(file);
      final at = _indexOf(der, [0x02, 0x02, 0x10, 0x00]);
      expect(at, isNonNegative);
      der
        ..[at + 2] = 0
        ..[at + 3] = 0;
      expect(
        () => TomKeyFiles.openPkcs8(der, _pass()),
        _keyFile('crypto.key_file.malformed'),
      );
    });
  });

  group('a secret key (openKey)', () {
    final expected = _fixture('aes256_secret.key');

    void isTheSecret(TomOpenedKey opened) {
      expect(opened.kind, TomKeyFileKind.secretKey);
      opened.key.withRevealed((bytes) => expect(bytes, expected));
      opened.key.dispose();
    }

    test('the secretBag of a PKCS #12 file keytool wrote opens to the key '
        'Java reads from it', () {
      isTheSecret(TomKeyFiles.openKey(_fixture('aes256_secret.p12'), _pass()));
    });

    test('a JSON Web Key `oct` and the raw bytes open to the same key', () {
      isTheSecret(TomKeyFiles.openKey(_fixture('aes256_secret.jwk.json')));
      isTheSecret(TomKeyFiles.openKey(_fixture('aes256_secret.key')));
      final passphrase = _pass();
      isTheSecret(
        TomKeyFiles.openKey(_fixture('aes256_secret.key'), passphrase),
      );
      expect(passphrase.isDisposed, isTrue, reason: 'consumed all the same');
    });

    test('a private key file opens as a private key, as open does', () {
      for (final name in [
        'rsa_pbes2_aes256.pem',
        'rsa_aes256.p12',
        'ec_nocerts.p12',
      ]) {
        final opened = TomKeyFiles.openKey(_fixture(name), _pass());
        expect(opened.kind, TomKeyFileKind.privateKey, reason: name);
        expect(
          opened.key.digest,
          TomKeyFiles.open(_fixture(name), _pass()).digest,
          reason: name,
        );
      }
    });

    test('refusals: a wrong passphrase, no passphrase, two keys, a JWK of '
        'another kind; openPkcs12 still finds no private key in a secret '
        'store', () {
      expect(
        () => TomKeyFiles.openKey(_fixture('aes256_secret.p12'), _pass('no')),
        _keyFile('crypto.key_file.wrong_passphrase'),
      );
      expect(
        () => TomKeyFiles.openKey(_fixture('aes256_secret.p12')),
        _keyFile('crypto.key_file.passphrase_required'),
      );
      expect(
        () => TomKeyFiles.openKey(_fixture('rsa_pbes2_aes256.pem')),
        _keyFile('crypto.key_file.passphrase_required'),
      );
      expect(
        () => TomKeyFiles.openKey(_fixture('secret_and_private.p12'), _pass()),
        _keyFile('crypto.key_file.several_keys'),
      );
      expect(
        () => TomKeyFiles.openKey(
          Uint8List.fromList(
            utf8.encode('{"kty":"RSA","n":"AQAB","e":"AQAB"}'),
          ),
        ),
        _keyFile('crypto.key_file.unsupported_key'),
      );
      expect(
        () => TomKeyFiles.openPkcs12(_fixture('aes256_secret.p12'), _pass()),
        _keyFile('crypto.key_file.no_key'),
      );
    });
  });
}

Uint8List _derOfPem(Uint8List pem) => base64.decode(
  String.fromCharCodes(
    pem,
  ).split('\n').where((l) => l.isNotEmpty && !l.startsWith('-----')).join(),
);

int _indexOf(List<int> haystack, List<int> needle) {
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}
