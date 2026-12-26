// Published packages that accept this tom_crypto still name the committed
// sample keys: tom_core_server up to 1.46.3 calls `sampleHmacKey`,
// `sampleRsaPrivateKey` and `sampleRsaPublicKey`, and 1.3.0 to 1.7.0 call
// `hmacKey`, `rsaPrivKey` and `rsaPubKey`. pub resolves those together with
// this tom_crypto, so the names stay — each answering this user's generated
// development key, since no key is committed any more.
// ignore_for_file: deprecated_member_use_from_same_package
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

import 'support/test_keys.dart';

void main() {
  useTemporaryDevelopmentKeys();

  group('the names of the committed sample keys', () {
    test('LN-1: answer this user\'s development keys', () {
      final keys = TomDevelopmentKeys.current;
      expect(TomJwtConfiguration.sampleHmacKey.key, keys.hmacSecret);
      expect(TomJwtConfiguration.hmacKey.key, keys.hmacSecret);
      expect(
        TomJwtConfiguration.sampleRsaPrivateKey.modulus,
        keys.rsaPrivateKey.modulus,
      );
      expect(
        TomJwtConfiguration.rsaPrivKey.modulus,
        keys.rsaPrivateKey.modulus,
      );
      expect(
        TomJwtConfiguration.sampleRsaPublicKey.modulus,
        keys.rsaPublicKey.modulus,
      );
      expect(TomJwtConfiguration.rsaPubKey.modulus, keys.rsaPublicKey.modulus);
    });

    test('LN-2: isSampleKey and sampleConfiguration are the development key '
        'check and configuration', () {
      expect(
        TomJwtConfiguration.isSampleKey(TomJwtConfiguration.hmacKey),
        isTrue,
      );
      expect(
        TomJwtConfiguration.isSampleKey(
          jwt.SecretKey('development-passphrase'),
        ),
        isFalse,
        reason: 'the secret that was committed is no development key now',
      );
      expect(TomJwtConfiguration.sampleConfiguration.isDummy, isTrue);
    });

    test('LN-3: a fifth positional argument is accepted and does not set '
        'isDummy', () {
      final own = TomJwtConfiguration(
        jwt.SecretKey('a secret of the application'),
        jwt.JWTAlgorithm.HS256,
        testRsaPrivateKey,
        testRsaPublicKey,
        true,
      );
      // isDummy is derived from the keys: own keys make it false whatever the
      // caller passed.
      expect(own.isDummy, isFalse);

      final development = TomJwtConfiguration(
        jwt.SecretKey('a secret of the application'),
        jwt.JWTAlgorithm.HS256,
        TomDevelopmentKeys.current.rsaPrivateKey,
        TomDevelopmentKeys.current.rsaPublicKey,
        false,
      );
      expect(development.isDummy, isTrue);
    });
  });
}
