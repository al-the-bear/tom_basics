import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

/// A hash made the way tom_crypto 1.6 and earlier made one: a specification
/// without an encoding segment, the password taken as the low 8 bits of each
/// UTF-16 code unit.
String legacyHash(String password, String spec) {
  final salt = TomPasswordHasher.generateSalt(16);
  final derivator = TomPasswordHasher.buildKeyDerivator(spec, salt);
  final out = Uint8List(derivator.keySize);
  derivator.deriveKey(Uint8List.fromList(password.codeUnits), 0, out, 0);
  return '$salt\$${TomPasswordHasher.toHexString(out)}';
}

void main() {
  // Argon2 at the default's 64 MB is slow in pure Dart; the behaviour under
  // test does not depend on the cost parameters, so most tests use a cheap
  // default and one test checks the shipped default itself.
  const cheapSpec = 'Argon2;2id,13,1,1024,1,32;utf8-nfkc';
  const legacySpec = 'Argon2;2i,13,1,1024,1,32';
  late String shippedDefault;

  setUpAll(
    () => shippedDefault = TomPasswordHasher.globalSettingDefaultHashSpec,
  );
  setUp(() => TomPasswordHasher.globalSettingDefaultHashSpec = cheapSpec);
  tearDown(
    () => TomPasswordHasher.globalSettingDefaultHashSpec = shippedDefault,
  );

  group('the default specification', () {
    test('is Argon2id, version 1.3, UTF-8 of the NFKC form', () {
      expect(
        shippedDefault,
        'Argon2;2id,13,2,47104,1,32;${TomPasswordHasher.encodingUtf8Nfkc}',
      );
      final params = TomPasswordHasher.makeArgon2Params(
        shippedDefault.split(';')[1],
        TomPasswordHasher.generateSalt(16),
      );
      expect(params.type, Argon2Parameters.ARGON2_id);
      expect(params.version, Argon2Parameters.ARGON2_VERSION_13);
      // One lane: a native engine (libsodium) computes one lane only.
      expect(params.lanes, 1);
      expect(params.memory, greaterThanOrEqualTo(19 * 1024));
    });

    test('hashes and verifies with the shipped default', () {
      TomPasswordHasher.globalSettingDefaultHashSpec = shippedDefault;
      final (hash, spec) = TomPasswordHasher.hashPassword('Grüße, 世界');
      expect(spec, shippedDefault);
      expect(TomPasswordHasher.verifyPassword('Grüße, 世界', hash, spec), isTrue);
      expect(
        TomPasswordHasher.verifyPassword('Grüsse, 世界', hash, spec),
        isFalse,
      );
    });
  });

  group('characters above U+00FF', () {
    // U+0100 and U+0200 share their low 8 bits (0x00): the code-unit
    // encoding made both passwords the same bytes.
    const first = 'passĀword';
    const second = 'passȀword';

    test('two passwords differing only above U+00FF no longer collide', () {
      final (hash, spec) = TomPasswordHasher.hashPassword(first);
      expect(TomPasswordHasher.verifyPassword(first, hash, spec), isTrue);
      expect(TomPasswordHasher.verifyPassword(second, hash, spec), isFalse);
    });

    test('the legacy code-unit encoding collided, which is the defect', () {
      final hash = legacyHash(first, legacySpec);
      expect(
        TomPasswordHasher.verifyPassword(second, hash, legacySpec),
        isTrue,
      );
    });

    test('every character is hashed as its full UTF-8 bytes', () {
      expect(TomPasswordHasher.passwordBytes('Ā', cheapSpec), [0xc4, 0x80]);
      expect(TomPasswordHasher.passwordBytes('😀', cheapSpec), [
        0xf0,
        0x9f,
        0x98,
        0x80,
      ]);
    });
  });

  group('NFKC normalization', () {
    test('a composed and a decomposed é are one password', () {
      final (hash, spec) = TomPasswordHasher.hashPassword('café');
      expect(TomPasswordHasher.verifyPassword('café', hash, spec), isTrue);
    });

    test('compatibility characters fold to their canonical form', () {
      // U+FB01 (the "fi" ligature) and U+FF21 (fullwidth A) normalize to "fi"
      // and "A" under NFKC.
      final (hash, spec) = TomPasswordHasher.hashPassword('fiA');
      expect(TomPasswordHasher.verifyPassword('ﬁＡ', hash, spec), isTrue);
    });

    test('case is not folded', () {
      final (hash, spec) = TomPasswordHasher.hashPassword('Secret');
      expect(TomPasswordHasher.verifyPassword('secret', hash, spec), isFalse);
    });
  });

  group('legacy hashes', () {
    test('still verify under the encoding they were made with', () {
      final hash = legacyHash('old password', legacySpec);
      expect(
        TomPasswordHasher.encodingOf(legacySpec),
        TomPasswordHasher.encodingLegacyCodeUnits,
      );
      expect(
        TomPasswordHasher.verifyPassword('old password', hash, legacySpec),
        isTrue,
      );
      expect(
        TomPasswordHasher.verifyPassword('old passw0rd', hash, legacySpec),
        isFalse,
      );
    });

    test('are rehashed with the current default on a successful verify', () {
      final hash = legacyHash('old password', legacySpec);
      expect(TomPasswordHasher.needsRehash(legacySpec), isTrue);

      final result = TomPasswordHasher.verifyAndRehash(
        'old password',
        hash,
        legacySpec,
      );
      expect(result.verified, isTrue);
      expect(result.needsRehash, isTrue);
      expect(result.newHashSpec, cheapSpec);
      expect(
        TomPasswordHasher.verifyPassword(
          'old password',
          result.newHash!,
          result.newHashSpec!,
        ),
        isTrue,
      );
      expect(TomPasswordHasher.needsRehash(result.newHashSpec!), isFalse);
    });

    test('are not rehashed when the password is wrong', () {
      final hash = legacyHash('old password', legacySpec);
      final result = TomPasswordHasher.verifyAndRehash(
        'guess',
        hash,
        legacySpec,
      );
      expect(result.verified, isFalse);
      expect(result.needsRehash, isFalse);
      expect(result.newHash, isNull);
    });
  });

  group('needsRehash', () {
    test('is false for a hash made with the current default', () {
      final (hash, spec) = TomPasswordHasher.hashPassword('current');
      expect(TomPasswordHasher.needsRehash(spec), isFalse);
      final result = TomPasswordHasher.verifyAndRehash('current', hash, spec);
      expect(result.verified, isTrue);
      expect(result.needsRehash, isFalse);
    });

    test('is true once the default parameters change', () {
      final (hash, spec) = TomPasswordHasher.hashPassword('current');
      TomPasswordHasher.globalSettingDefaultHashSpec =
          'Argon2;2id,13,2,1024,1,32;utf8-nfkc';
      expect(TomPasswordHasher.needsRehash(spec), isTrue);
      final result = TomPasswordHasher.verifyAndRehash('current', hash, spec);
      expect(result.newHashSpec, 'Argon2;2id,13,2,1024,1,32;utf8-nfkc');
    });
  });

  group('robustness', () {
    test(
      'an unknown encoding is refused, not reported as a wrong password',
      () {
        final (hash, _) = TomPasswordHasher.hashPassword('x');
        expect(
          () => TomPasswordHasher.verifyPassword(
            'x',
            hash,
            'Argon2;2id,13,1,1024,1,32;utf16',
          ),
          throwsException,
        );
      },
    );

    test('an unknown Argon2 variant or version is refused', () {
      final salt = TomPasswordHasher.generateSalt(16);
      expect(
        () => TomPasswordHasher.makeArgon2Params('2x,13,1,1024,1,32', salt),
        throwsException,
      );
      expect(
        () => TomPasswordHasher.makeArgon2Params('2id,12,1,1024,1,32', salt),
        throwsException,
      );
    });

    test('a stored hash without a salt separator does not verify', () {
      expect(
        TomPasswordHasher.verifyPassword('x', 'deadbeef', cheapSpec),
        isFalse,
      );
    });

    test('parameterString writes every variant and version back', () {
      final salt = TomPasswordHasher.generateSalt(16);
      for (final spec in [
        '2i,13,1,1024,1,32',
        '2d,10,1,1024,1,32',
        '2id,13,4,65536,4,128',
      ]) {
        final params = TomPasswordHasher.makeArgon2Params(spec, salt);
        expect(TomPasswordHasher.parameterString(params), (spec, salt));
      }
    });
  });

  group('constantTimeEquals', () {
    test('answers equality', () {
      expect(TomPasswordHasher.constantTimeEquals('abcd', 'abcd'), isTrue);
      expect(TomPasswordHasher.constantTimeEquals('abcd', 'abce'), isFalse);
      expect(TomPasswordHasher.constantTimeEquals('abcd', 'abc'), isFalse);
      expect(TomPasswordHasher.constantTimeEquals('', ''), isTrue);
    });
  });
}
