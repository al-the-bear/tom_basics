/// tom_crypto's published sample keys are refused outside a development or
/// test runtime and outside development mode, and the default configuration
/// is no silent fallback to them.
library;

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:test/test.dart';
import 'package:tom_basics/tom_basics.dart';
import 'package:tom_crypto/tom_crypto.dart';

/// Collects the warnings tom_crypto logs.
class _Capture extends TomLogOutput {
  final List<String> lines = [];

  @override
  void output(
    TomLogLevel loggerLevel,
    TomLogLevel logLevel,
    String level,
    Object message,
    String isolateName,
    DateTime timeStamp, [
    String? origin,
  ]) => lines.add(convertToString(message));
}

Matcher _refused(String kind) => throwsA(
  isA<TomJwtTokenException>().having(
    (e) => e.key,
    'key',
    'jwt_token.error.$kind',
  ),
);

void main() {
  final realReader = TomDevMode.environmentReader;
  String? variable;

  setUp(() {
    // Production unless a test says otherwise: no runtime environment, no
    // development mode, nothing installed.
    variable = null;
    TomDevMode.enabled = null;
    TomDevMode.environmentReader = () => variable;
    TomRuntime.reset();
    TomJwtConfiguration.installedSignConfiguration = null;
  });
  tearDown(() {
    TomDevMode.enabled = null;
    TomDevMode.environmentReader = realReader;
    TomRuntime.reset();
    TomJwtConfiguration.installedSignConfiguration = null;
  });

  /// A token signed (and its secret part encrypted) with the sample keys,
  /// made in development mode.
  String sampleToken() {
    final before = TomDevMode.enabled;
    TomDevMode.enabled = true;
    try {
      return TomServerJwtToken(
        {'userId': 'u-1'},
        encryptedData: {'secret': 's-1'},
      ).getJWT('sample-issuer');
    } finally {
      TomDevMode.enabled = before;
    }
  }

  group('in development mode', () {
    test('SK-1: the sample keys sign, encrypt and decrypt, with one warning '
        'per operation and process', () {
      final capture = _Capture();
      final previous = tomLog.logOutput;
      tomLog.logOutput = capture;
      addTearDown(() => tomLog.logOutput = previous);
      TomDevMode.enabled = true;

      for (var round = 0; round < 2; round++) {
        final token = TomServerJwtToken(
          {'userId': 'u-1'},
          encryptedData: {'secret': 's-1'},
        ).getJWT('issuer');
        expect(TomClientJwtToken(token).secretData, {'secret': 's-1'});
      }
      final warnings = capture.lines
          .where((l) => l.contains('published sample keys'))
          .toList();
      expect(warnings, hasLength(3));
      expect(
        warnings.join('\n'),
        allOf(
          contains('signing'),
          contains('encrypting'),
          contains('decrypting'),
        ),
      );
    });

    test('SK-2: TOM_DEV_MODE=TRUE switches it on as the flag does', () {
      variable = 'TRUE,keys=sample';
      expect(
        () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
        returnsNormally,
      );
    });

    test('SK-3: a development or test TomRuntime environment permits them', () {
      for (final environment in [
        TomEnvironment('dev', isDevelopment: true),
        TomEnvironment('test', isTest: true),
      ]) {
        TomRuntime.reset();
        TomRuntime.addEnvironment(environment);
        TomRuntime.setCurrentEnvironment(environment.env);
        expect(
          TomJwtConfiguration.defaultSignConfiguration.isDummy,
          isTrue,
          reason: environment.env,
        );
        expect(
          () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
          returnsNormally,
          reason: environment.env,
        );
      }
    });
  });

  group('outside development and test', () {
    test('SK-4: the default configuration is not the sample one: reading it '
        'before one is installed throws', () {
      expect(
        () => TomJwtConfiguration.defaultSignConfiguration,
        _refused('not_configured'),
      );
      TomRuntime.addEnvironment(TomEnvironment('prod'));
      TomRuntime.setCurrentEnvironment('prod');
      expect(
        () => TomJwtConfiguration.defaultSignConfiguration,
        _refused('not_configured'),
      );
      TomDevMode.enabled = false;
      variable = 'TRUE';
      expect(
        () => TomJwtConfiguration.defaultSignConfiguration,
        _refused('not_configured'),
        reason: 'enabled = false wins over the variable',
      );
    });

    test('SK-12: TOM_DEV_MODE=TRUE is ignored under a production runtime '
        'environment, whatever its name; enabled = true in code still '
        'permits the sample keys there', () {
      TomRuntime.addEnvironment(TomEnvironment('customer-live'));
      TomRuntime.setCurrentEnvironment('customer-live');
      variable = 'TRUE,keys=sample';
      expect(
        () => TomJwtConfiguration.defaultSignConfiguration,
        _refused('not_configured'),
      );
      expect(
        () => TomServerJwtToken(
          {'a': 1},
          signingConfiguration: TomJwtConfiguration.sampleConfiguration,
        ).getJWT('issuer'),
        _refused('sample_keys'),
      );
      TomDevMode.enabled = true;
      expect(
        () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
        returnsNormally,
      );
    });

    test('SK-5: a token without a configuration is made, and refused when '
        'it is signed', () {
      final token = TomServerJwtToken({'a': 1});
      expect(() => token.getJWT('issuer'), _refused('not_configured'));
    });

    test('SK-6: signing, encrypting and decrypting with the sample keys '
        'named explicitly are refused', () {
      final sample = TomJwtConfiguration.sampleConfiguration;
      expect(
        () => TomServerJwtToken({
          'a': 1,
        }, signingConfiguration: sample).getJWT('issuer'),
        _refused('sample_keys'),
      );
      expect(() => sample.encrypt('x'), _refused('sample_keys'));
      expect(() => sample.decrypt('eA=='), _refused('sample_keys'));

      final token = sampleToken();
      expect(
        () => TomClientJwtToken(token, signingConfiguration: sample),
        _refused('sample_keys'),
        reason: 'refused as such, not reported as a decryption failure',
      );
      expect(() => TomClientJwtToken(token), _refused('not_configured'));
    });

    test('SK-7: installing the sample configuration does not make it '
        'acceptable', () {
      TomJwtConfiguration.defaultSignConfiguration =
          TomJwtConfiguration.sampleConfiguration;
      expect(
        () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
        _refused('sample_keys'),
      );
    });

    test('SK-8: a sample key mixed with own keys is still refused', () {
      final mixed = TomJwtConfiguration(
        jwt.SecretKey('an own secret'),
        jwt.JWTAlgorithm.HS256,
        TomJwtConfiguration.sampleRsaPrivateKey,
        TomJwtConfiguration.sampleRsaPublicKey,
      );
      expect(mixed.isDummy, isTrue);
      expect(
        () => TomServerJwtToken({
          'a': 1,
        }, signingConfiguration: mixed).getJWT('issuer'),
        _refused('sample_keys'),
      );
    });

    test('SK-9: own keys sign, encrypt and decrypt anywhere', () async {
      final pair = await RsaKeyHelper.computeRSAKeyPair(
        RsaKeyHelper.getSecureRandom(),
      );
      final own = TomJwtConfiguration(
        jwt.SecretKey('an own secret'),
        jwt.JWTAlgorithm.HS256,
        pair.privateKey as RSAPrivateKey,
        pair.publicKey as RSAPublicKey,
      );
      expect(own.isDummy, isFalse);
      expect(TomJwtConfiguration.installedSignConfiguration, isNull);
      TomJwtConfiguration.defaultSignConfiguration = own;
      expect(TomJwtConfiguration.defaultSignConfiguration, same(own));
      expect(TomJwtConfiguration.installedSignConfiguration, same(own));

      final token = TomServerJwtToken(
        {'userId': 'u-1'},
        encryptedData: {'secret': 's-1'},
      ).getJWT('issuer');
      expect(TomClientJwtToken(token).secretData, {'secret': 's-1'});

      TomJwtConfiguration.installedSignConfiguration = null;
      expect(
        () => TomJwtConfiguration.defaultSignConfiguration,
        _refused('not_configured'),
      );
    });

    test('SK-10: a client token that is not decrypted never reads the '
        'default', () {
      final token = sampleToken();
      final parsed = TomClientJwtToken(token, decrypt: false);
      expect(parsed.payload?['userId'], 'u-1');
    });
  });

  group('TomJwtConfiguration.isSampleKey', () {
    test('SK-11: recognises the sample keys however they are wrapped or '
        're-parsed, and nothing else', () {
      final pem = TomJwtConfiguration.sampleRsaPrivateKey;
      expect(
        TomJwtConfiguration.isSampleKey(TomJwtConfiguration.sampleHmacKey),
        isTrue,
      );
      expect(
        TomJwtConfiguration.isSampleKey(
          jwt.SecretKey('development-passphrase'),
        ),
        isTrue,
        reason: 'the same published secret in a new object',
      );
      expect(TomJwtConfiguration.isSampleKey(pem), isTrue);
      expect(
        TomJwtConfiguration.isSampleKey(jwt.RSAPrivateKey.raw(pem)),
        isTrue,
      );
      expect(
        TomJwtConfiguration.isSampleKey(
          jwt.RSAPublicKey.raw(TomJwtConfiguration.sampleRsaPublicKey),
        ),
        isTrue,
      );
      expect(
        TomJwtConfiguration.isSampleKey(
          RSAPrivateKey(pem.modulus!, pem.privateExponent!, pem.p, pem.q),
        ),
        isTrue,
        reason: 'a copy of the sample pair',
      );
      expect(TomJwtConfiguration.isSampleKey(jwt.SecretKey('other')), isFalse);
      expect(TomJwtConfiguration.isSampleKey(null), isFalse);
      expect(
        TomJwtConfiguration.isSampleKey('development-passphrase'),
        isFalse,
      );
    });
  });
}
