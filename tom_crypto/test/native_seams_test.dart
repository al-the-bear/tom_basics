import 'dart:typed_data';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:pointycastle/export.dart';
import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

/// An engine that computes Argon2 with pointycastle and records what it was
/// asked — so a test sees the request the hasher builds and that the result
/// is used.
class _RecordingEngine implements TomArgon2Engine {
  _RecordingEngine({this.handles = true});

  final bool handles;
  final List<TomArgon2Request> requests = [];

  @override
  Uint8List? derive(TomArgon2Request request) {
    requests.add(request);
    if (!handles) return null;
    final generator = Argon2BytesGenerator()
      ..init(
        Argon2Parameters(
          switch (request.variant) {
            TomArgon2Variant.argon2d => Argon2Parameters.ARGON2_d,
            TomArgon2Variant.argon2i => Argon2Parameters.ARGON2_i,
            TomArgon2Variant.argon2id => Argon2Parameters.ARGON2_id,
          },
          request.salt,
          version: request.version,
          iterations: request.iterations,
          memory: request.memoryKiB,
          lanes: request.lanes,
          desiredKeyLength: request.keyLength,
        ),
      );
    final out = Uint8List(request.keyLength);
    generator.deriveKey(request.password, 0, out, 0);
    return out;
  }
}

/// A signer that signs and verifies with dart_jsonwebtoken's own algorithm and
/// records the calls, or declines them all.
class _RecordingSigner implements TomJwsSigner {
  _RecordingSigner({this.handles = true});

  final bool handles;
  final List<String> calls = [];

  @override
  Uint8List? sign(String algorithm, jwt.JWTKey key, Uint8List body) {
    calls.add('sign $algorithm');
    if (!handles) return null;
    return jwt.JWTAlgorithm.fromName(algorithm).sign(key, body);
  }

  @override
  bool? verify(
    String algorithm,
    jwt.JWTKey key,
    Uint8List body,
    Uint8List signature,
  ) {
    calls.add('verify $algorithm');
    if (!handles) return null;
    return jwt.JWTAlgorithm.fromName(algorithm).verify(key, body, signature);
  }
}

void main() {
  const cheapSpec = 'Argon2;2id,13,1,1024,1,32;utf8-nfkc';
  late String shippedDefault;

  setUpAll(() {
    shippedDefault = TomPasswordHasher.globalSettingDefaultHashSpec;
    TomDevMode.enabled = true;
  });
  setUp(() => TomPasswordHasher.globalSettingDefaultHashSpec = cheapSpec);
  tearDown(() {
    TomPasswordHasher.globalSettingDefaultHashSpec = shippedDefault;
    TomPasswordHasher.globalSettingArgon2Engine = null;
    TomPasswordPeppers.clear();
    TomJws.globalSettingSigner = null;
  });
  tearDownAll(() => TomDevMode.enabled = null);

  group('the Argon2 engine', () {
    test('computes a hash with the parameters of its specification', () {
      final engine = _RecordingEngine();
      TomPasswordHasher.globalSettingArgon2Engine = engine;

      final (hash, spec) = TomPasswordHasher.hashPassword('café');

      final request = engine.requests.single;
      expect(request.variant, TomArgon2Variant.argon2id);
      expect(request.version, 0x13);
      expect(request.iterations, 1);
      expect(request.memoryKiB, 1024);
      expect(request.lanes, 1);
      expect(request.keyLength, 32);
      expect(request.salt, TomPasswordHasher.toUint8List(hash.split(r'$')[0]));
      expect(request.password, TomPasswordHasher.passwordBytes('café', spec));
      // The engine's bytes are the stored hash: the Dart path agrees with it.
      TomPasswordHasher.globalSettingArgon2Engine = null;
      expect(TomPasswordHasher.verifyPassword('café', hash, spec), isTrue);
    });

    test('a request the engine declines is computed in Dart', () {
      final engine = _RecordingEngine(handles: false);
      TomPasswordHasher.globalSettingArgon2Engine = engine;
      final (hash, spec) = TomPasswordHasher.hashPassword('x');
      expect(engine.requests, hasLength(1));
      expect(TomPasswordHasher.verifyPassword('x', hash, spec), isTrue);
      expect(engine.requests, hasLength(2));
    });

    test('a hash made in Dart verifies through the engine', () {
      final (hash, spec) = TomPasswordHasher.hashPassword('y');
      TomPasswordHasher.globalSettingArgon2Engine = _RecordingEngine();
      expect(TomPasswordHasher.verifyPassword('y', hash, spec), isTrue);
      expect(TomPasswordHasher.verifyPassword('z', hash, spec), isFalse);
    });
  });

  group('versioned peppers', () {
    final v1 = Uint8List.fromList(List.generate(32, (i) => i));
    final v2 = Uint8List.fromList(List.generate(32, (i) => 255 - i));

    test('a new hash records the current pepper version', () {
      TomPasswordPeppers.install({1: v1}, current: 1);
      final (hash, spec) = TomPasswordHasher.hashPassword('secret');
      expect(spec, '$cheapSpec;pepper=1');
      expect(TomPasswordHasher.currentHashSpec, spec);
      expect(TomPasswordHasher.pepperVersionOf(spec), 1);
      expect(TomPasswordHasher.verifyPassword('secret', hash, spec), isTrue);
      expect(TomPasswordHasher.verifyPassword('Secret', hash, spec), isFalse);
    });

    test('the pepper changes the hash: the key is part of the secret', () {
      TomPasswordPeppers.install({1: v1, 2: v2}, current: 1);
      final plain = TomPasswordHasher.passwordBytes('secret', cheapSpec);
      final peppered1 = TomPasswordHasher.passwordBytes(
        'secret',
        '$cheapSpec;pepper=1',
      );
      final peppered2 = TomPasswordHasher.passwordBytes(
        'secret',
        '$cheapSpec;pepper=2',
      );
      expect(peppered1, isNot(plain));
      expect(peppered1, isNot(peppered2));
      expect(peppered1, hasLength(32));
    });

    test('rotating the key keeps old hashes verifying and rehashes them', () {
      TomPasswordPeppers.install({1: v1}, current: 1);
      final (hash, spec) = TomPasswordHasher.hashPassword('secret');

      TomPasswordPeppers.install({1: v1, 2: v2}, current: 2);
      expect(TomPasswordHasher.needsRehash(spec), isTrue);
      final result = TomPasswordHasher.verifyAndRehash('secret', hash, spec);
      expect(result.verified, isTrue);
      expect(result.newHashSpec, '$cheapSpec;pepper=2');
      expect(
        TomPasswordHasher.verifyPassword(
          'secret',
          result.newHash!,
          result.newHashSpec!,
        ),
        isTrue,
      );
      expect(TomPasswordHasher.needsRehash(result.newHashSpec!), isFalse);
    });

    test('a hash made without a pepper is rehashed under the current one', () {
      final (hash, spec) = TomPasswordHasher.hashPassword('secret');
      TomPasswordPeppers.install({1: v1}, current: 1);
      expect(TomPasswordHasher.verifyPassword('secret', hash, spec), isTrue);
      final result = TomPasswordHasher.verifyAndRehash('secret', hash, spec);
      expect(result.newHashSpec, '$cheapSpec;pepper=1');
    });

    test('a version whose key is gone is refused, not a wrong password', () {
      TomPasswordPeppers.install({1: v1}, current: 1);
      final (hash, spec) = TomPasswordHasher.hashPassword('secret');
      TomPasswordPeppers.install({2: v2}, current: 2);
      expect(
        () => TomPasswordHasher.verifyPassword('secret', hash, spec),
        throwsA(
          isA<TomPasswordHashException>().having(
            (e) => e.key,
            'key',
            'password.error.unknown_pepper_version',
          ),
        ),
      );
    });

    test('install refuses a current version without a key, and empty keys', () {
      expect(
        () => TomPasswordPeppers.install({1: v1}, current: 2),
        throwsA(isA<TomPasswordHashException>()),
      );
      expect(
        () => TomPasswordPeppers.install({1: <int>[]}, current: 1),
        throwsA(
          isA<TomPasswordHashException>().having(
            (e) => e.key,
            'key',
            'password.error.empty_pepper',
          ),
        ),
      );
      expect(TomPasswordPeppers.currentVersion, isNull);
    });

    test('a malformed pepper option is refused', () {
      expect(
        () => TomPasswordHasher.pepperVersionOf('$cheapSpec;pepper=x'),
        throwsA(isA<TomPasswordHashException>()),
      );
    });
  });

  group('the JWS signer', () {
    TomServerJwtToken token() => TomServerJwtToken({'sub': 'alice'});

    test('mints the signature of every token', () {
      final signer = _RecordingSigner();
      TomJws.globalSettingSigner = signer;
      final rs256 = TomJwtConfiguration(
        jwt.RSAPrivateKey.raw(TomJwtConfiguration.sampleRsaPrivateKey),
        jwt.JWTAlgorithm.RS256,
        TomJwtConfiguration.sampleRsaPrivateKey,
        TomJwtConfiguration.sampleRsaPublicKey,
      );
      final minted = TomServerJwtToken({
        'sub': 'alice',
      }, signingConfiguration: rs256).getJWT('tom');
      expect(signer.calls, ['sign RS256']);
      // A token minted through the signer verifies in Dart as ever.
      final publicKey = jwt.RSAPublicKey.raw(
        TomJwtConfiguration.sampleRsaPublicKey,
      );
      jwt.JWT.verify(minted, publicKey, checkExpiresIn: false, issuer: 'tom');
      expect(
        TomJws.verifySignature(minted, publicKey, jwt.JWTAlgorithm.RS256),
        isTrue,
      );
      expect(signer.calls.last, 'verify RS256');
    });

    test('a declining signer leaves the signature to Dart', () {
      final signer = _RecordingSigner(handles: false);
      TomJws.globalSettingSigner = signer;
      final minted = token().getJWT('tom');
      expect(signer.calls, hasLength(1));
      expect(
        TomJws.verifySignature(
          minted,
          TomJwtConfiguration.defaultSignConfiguration.key,
          TomJwtConfiguration.defaultSignConfiguration.algorithm,
        ),
        isNull,
      );
    });

    test('without a signer, verification is the caller\'s', () {
      final minted = token().getJWT('tom');
      expect(
        TomJws.verifySignature(
          minted,
          TomJwtConfiguration.defaultSignConfiguration.key,
          TomJwtConfiguration.defaultSignConfiguration.algorithm,
        ),
        isNull,
      );
    });

    test('verifySignature refuses another algorithm, a bad signature and '
        'garbage', () {
      TomJws.globalSettingSigner = _RecordingSigner();
      final minted = token().getJWT('tom');
      final key = TomJwtConfiguration.defaultSignConfiguration.key;
      final algorithm = TomJwtConfiguration.defaultSignConfiguration.algorithm;
      expect(TomJws.verifySignature(minted, key, algorithm), isTrue);
      expect(
        TomJws.verifySignature(minted, key, jwt.JWTAlgorithm.HS512),
        isFalse,
      );
      final parts = minted.split('.');
      final forged =
          '${parts[0]}.${parts[1]}.${parts[2].replaceRange(0, 4, 'AAAA')}';
      expect(TomJws.verifySignature(forged, key, algorithm), isFalse);
      expect(TomJws.verifySignature('not.a', key, algorithm), isFalse);
      expect(TomJws.verifySignature('a.b.c', key, algorithm), isFalse);
    });
  });
}
