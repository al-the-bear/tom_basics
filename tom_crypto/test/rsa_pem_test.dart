/// The RSA PEM encoders write what their labels name, so other readers take
/// them: BoringSSL (dart:io's `SecurityContext`), OpenSSL (`openssl pkey`,
/// when installed) and this package's own X.509 reader.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

String? _openssl() {
  for (final candidate in [
    '/opt/homebrew/opt/openssl@3/bin/openssl',
    '/usr/local/opt/openssl@3/bin/openssl',
    '/usr/bin/openssl',
  ]) {
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

/// Runs `openssl <command> -in <pem> [args]`; its stdout, or a failure.
String _openSsl(
  String openssl,
  String pem,
  List<String> args, {
  String command = 'pkey',
}) {
  final file = File(
    '${Directory.systemTemp.createTempSync('tom_crypto_pem').path}/key.pem',
  )..writeAsStringSync(pem);
  try {
    final result = Process.runSync(openssl, [
      command,
      '-in',
      file.path,
      ...args,
    ]);
    if (result.exitCode != 0) {
      fail('openssl $command ${args.join(' ')} refused it: ${result.stderr}');
    }
    return result.stdout as String;
  } finally {
    file.parent.deleteSync(recursive: true);
  }
}

void main() {
  final pair = getRsaKeyPair(RsaKeyHelper.getSecureRandom());
  final private = pair.privateKey as RSAPrivateKey;
  final public = pair.publicKey as RSAPublicKey;
  final openssl = _openssl();

  group('encodePrivateKeyToPemPKCS1', () {
    final pem = RsaKeyHelper.encodePrivateKeyToPemPKCS1(private);

    test('PEM-1: is labelled RSA PRIVATE KEY, in 64-character lines', () {
      final lines = pem.trim().split('\n');
      expect(lines.first, '-----BEGIN RSA PRIVATE KEY-----');
      expect(lines.last, '-----END RSA PRIVATE KEY-----');
      final body = lines.sublist(1, lines.length - 1);
      expect(body.take(body.length - 1).every((l) => l.length == 64), isTrue);
      expect(pem, isNot(contains('\r')));
    });

    test('PEM-2: holds the public exponent 65537, not the private one', () {
      final der = TomDerElement.readAll(
        tomPemBlocks(pem, label: 'RSA PRIVATE KEY').single,
      );
      final fields = der.children;
      expect(fields[1].integer, private.modulus);
      expect(fields[2].integer, BigInt.from(65537));
      expect(fields[3].integer, private.privateExponent);
    });

    test('PEM-3: BoringSSL takes it as a TLS key', () {
      expect(
        () => SecurityContext().usePrivateKeyBytes(pem.codeUnits),
        returnsNormally,
      );
    });

    test('PEM-4: OpenSSL reads and checks it', () {
      final text = _openSsl(openssl!, pem, [
        '-check',
        '-noout',
        '-text',
      ], command: 'rsa');
      expect(text, contains('65537'));
    }, skip: openssl == null ? 'no openssl on this machine' : false);

    test('PEM-5: reads back to the same key', () {
      final read = RsaKeyHelper.parsePrivateKeyFromPem(pem);
      expect(read.modulus, private.modulus);
      expect(read.privateExponent, private.privateExponent);
      expect(read.publicExponent, BigInt.from(65537));
    });
  });

  group('encodePrivateKeyToPemPKCS8', () {
    final pem = RsaKeyHelper.encodePrivateKeyToPemPKCS8(private);

    test('PEM-6: is labelled PRIVATE KEY; BoringSSL and OpenSSL take it', () {
      expect(pem, startsWith('-----BEGIN PRIVATE KEY-----\n'));
      expect(
        () => SecurityContext().usePrivateKeyBytes(pem.codeUnits),
        returnsNormally,
      );
      if (openssl != null) {
        expect(
          _openSsl(openssl, pem, ['-check', '-noout', '-text'], command: 'rsa'),
          contains('65537'),
        );
      }
    });

    test('PEM-7: reads back to the same key', () {
      final read = RsaKeyHelper.parsePrivateKeyFromPem(pem);
      expect(read.modulus, private.modulus);
      expect(read.privateExponent, private.privateExponent);
    });

    test('PEM-8: OpenSSL derives the same public key as the SPKI encoder', () {
      final derived = _openSsl(openssl!, pem, ['-pubout']);
      expect(
        derived.trim(),
        RsaKeyHelper.encodePublicKeyToPemSpki(public).trim(),
      );
    }, skip: openssl == null ? 'no openssl on this machine' : false);
  });

  group('public key encoders', () {
    test('PEM-9: SPKI is labelled PUBLIC KEY and reads as an X.509 key', () {
      final pem = RsaKeyHelper.encodePublicKeyToPemSpki(public);
      expect(pem, startsWith('-----BEGIN PUBLIC KEY-----\n'));
      final spki = TomSubjectPublicKeyInfo.fromDer(
        tomPemBlocks(pem, label: 'PUBLIC KEY').single,
      );
      expect(spki.isRsa, isTrue);
      expect(spki.rsaPublicKey!.modulus, public.modulus);
      expect(RsaKeyHelper.parsePublicKeyFromPem(pem).modulus, public.modulus);
    });

    test('PEM-10: PKCS #1 is labelled RSA PUBLIC KEY and reads back', () {
      final pem = RsaKeyHelper.encodePublicKeyToPemPKCS1(public);
      expect(pem, startsWith('-----BEGIN RSA PUBLIC KEY-----\n'));
      final read = RsaKeyHelper.parsePublicKeyFromPem(pem);
      expect(read.modulus, public.modulus);
      expect(read.exponent, BigInt.from(65537));
    });
  });

  group('publicExponentOf / publicKeyOf', () {
    final lambdaKey = RsaKeyHelper.parsePrivateKeyFromPem(
      File('test/fixtures/rsa/openssl3_lambda_private.pem').readAsStringSync(),
    );
    final lambdaPublic = RsaKeyHelper.parsePublicKeyFromPem(
      File('test/fixtures/rsa/openssl3_lambda_public.pem').readAsStringSync(),
    );

    test('PEM-12: an OpenSSL 3 key: pointycastle\'s exponent is wrong, '
        'publicExponentOf is right', () {
      expect(lambdaKey.publicExponent, isNot(BigInt.from(65537)));
      expect(RsaKeyHelper.publicExponentOf(lambdaKey), BigInt.from(65537));
      final public = RsaKeyHelper.publicKeyOf(lambdaKey);
      expect(public.modulus, lambdaPublic.modulus);
      expect(public.exponent, lambdaPublic.exponent);
    });

    test('PEM-13: the derived public key verifies the key\'s signature', () {
      final message = Uint8List.fromList(utf8.encode('probe'));
      final signature = rsaSign(lambdaKey, message);
      expect(
        rsaVerify(RsaKeyHelper.publicKeyOf(lambdaKey), message, signature),
        isTrue,
      );
    });

    test('PEM-14: a pointycastle key: both agree', () {
      expect(RsaKeyHelper.publicExponentOf(private), private.publicExponent);
    });

    test('PEM-15: the PKCS #1 encoding of an OpenSSL 3 key holds 65537', () {
      final pem = RsaKeyHelper.encodePrivateKeyToPemPKCS1(lambdaKey);
      final fields = TomDerElement.readAll(
        tomPemBlocks(pem, label: 'RSA PRIVATE KEY').single,
      ).children;
      expect(fields[2].integer, BigInt.from(65537));
      expect(
        () => SecurityContext().usePrivateKeyBytes(pem.codeUnits),
        returnsNormally,
      );
    });
  });

  test(
    'PEM-11: a key made by OpenSSL is written back with its own exponent',
    () {
      final dir = Directory.systemTemp.createTempSync('tom_crypto_pem');
      try {
        final file = '${dir.path}/k.pem';
        final made = Process.runSync(openssl!, [
          'genpkey',
          '-algorithm',
          'RSA',
          '-pkeyopt',
          'rsa_keygen_bits:2048',
          '-out',
          file,
        ]);
        expect(made.exitCode, 0, reason: '${made.stderr}');
        final key = RsaKeyHelper.parsePrivateKeyFromPem(
          File(file).readAsStringSync(),
        );
        final again = RsaKeyHelper.encodePrivateKeyToPemPKCS8(key);
        expect(
          _openSsl(openssl, again, ['-pubout']).trim(),
          _openSsl(openssl, File(file).readAsStringSync(), ['-pubout']).trim(),
        );
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
    skip: _openssl() == null ? 'no openssl on this machine' : false,
  );
}
