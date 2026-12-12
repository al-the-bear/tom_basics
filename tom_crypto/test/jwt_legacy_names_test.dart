// The names tom_crypto 1.6.0 renamed, kept as deprecated aliases because
// published packages that accept tom_crypto 1.6 still use them:
// tom_core_server 1.3.0 to 1.7.0 call `hmacKey`, `rsaPrivKey`, `rsaPubKey`
// and the five-argument constructor.
// ignore_for_file: deprecated_member_use_from_same_package

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

void main() {
  group('TomJwtConfiguration legacy names', () {
    test('hmacKey, rsaPrivKey and rsaPubKey are the sample keys', () {
      expect(
        identical(
          TomJwtConfiguration.hmacKey,
          TomJwtConfiguration.sampleHmacKey,
        ),
        isTrue,
      );
      expect(
        identical(
          TomJwtConfiguration.rsaPrivKey,
          TomJwtConfiguration.sampleRsaPrivateKey,
        ),
        isTrue,
      );
      expect(
        identical(
          TomJwtConfiguration.rsaPubKey,
          TomJwtConfiguration.sampleRsaPublicKey,
        ),
        isTrue,
      );
    });

    test('the legacy keys are recognised as sample keys', () {
      expect(
        TomJwtConfiguration.isSampleKey(TomJwtConfiguration.hmacKey),
        isTrue,
      );
      expect(
        TomJwtConfiguration.isSampleKey(TomJwtConfiguration.rsaPrivKey),
        isTrue,
      );
    });

    test(
      'a fifth positional argument is accepted and does not set isDummy',
      () {
        final own = TomJwtConfiguration(
          jwt.SecretKey('a secret of the application'),
          jwt.JWTAlgorithm.HS256,
          TomJwtConfiguration.sampleRsaPrivateKey,
          TomJwtConfiguration.sampleRsaPublicKey,
          false,
        );
        // isDummy is derived from the keys: the sample RSA pair makes it true
        // whatever the caller passed.
        expect(own.isDummy, isTrue);

        final claimed = TomJwtConfiguration(
          jwt.SecretKey('a secret of the application'),
          jwt.JWTAlgorithm.HS256,
          TomJwtConfiguration.sampleRsaPrivateKey,
          TomJwtConfiguration.sampleRsaPublicKey,
          true,
        );
        expect(claimed.isDummy, isTrue);
      },
    );
  });
}
