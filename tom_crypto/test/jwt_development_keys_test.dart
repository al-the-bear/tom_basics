/// tom_crypto's development keys: generated per user and machine into an
/// owner-only file, shared by the user's processes, refused outside a
/// development or test runtime and outside development mode; the default
/// configuration is no silent fallback to them.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:test/test.dart';
import 'package:tom_basics/tom_basics.dart';
import 'package:tom_crypto/tom_crypto.dart';

import 'support/test_keys.dart';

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

String _mode(String path) =>
    (Process.runSync('stat', [
              if (Platform.isMacOS) ...['-f', '%Lp'] else ...['-c', '%a'],
              path,
            ]).stdout
            as String)
        .trim();

void main() {
  final realReader = TomDevMode.environmentReader;
  String? variable;
  late Directory directory;

  setUp(() {
    // Production unless a test says otherwise: no runtime environment, no
    // development mode, nothing installed, no development keys yet.
    variable = null;
    TomDevMode.enabled = null;
    TomDevMode.environmentReader = () => variable;
    TomRuntime.reset();
    TomJwtConfiguration.installedSignConfiguration = null;
    directory = Directory.systemTemp.createTempSync('tom_crypto_dev_keys_');
    TomDevelopmentKeys.globalSettingDirectory = '${directory.path}/dev_keys';
    TomDevelopmentKeys.reset();
  });
  tearDown(() {
    TomDevMode.enabled = null;
    TomDevMode.environmentReader = realReader;
    TomRuntime.reset();
    TomJwtConfiguration.installedSignConfiguration = null;
    TomDevelopmentKeys.globalSettingDirectory = null;
    TomDevelopmentKeys.reset();
    directory.deleteSync(recursive: true);
  });

  File keysFile() =>
      File('${TomDevelopmentKeys.directory}/${TomDevelopmentKeys.fileName}');

  /// A token signed (and its secret part encrypted) with the development
  /// keys, made in development mode.
  String developmentToken() {
    final before = TomDevMode.enabled;
    TomDevMode.enabled = true;
    try {
      return TomServerJwtToken(
        {'userId': 'u-1'},
        encryptedData: {'secret': 's-1'},
      ).getJWT('development-issuer');
    } finally {
      TomDevMode.enabled = before;
    }
  }

  group('the generated set', () {
    test('DK-1: generated on first use into an owner-only file in an '
        'owner-only folder that ignores everything', () {
      expect(keysFile().existsSync(), isFalse);
      final keys = TomDevelopmentKeys.current;
      expect(keysFile().existsSync(), isTrue);
      expect(keys.hmacSecret.length, greaterThanOrEqualTo(43));
      expect(keys.rsaPrivateKey.modulus!.bitLength, 2048);
      expect(keys.rsaPublicKey.modulus, keys.rsaPrivateKey.modulus);
      final gitignore = File('${TomDevelopmentKeys.directory}/.gitignore');
      expect(gitignore.readAsLinesSync(), contains('*'));
      if (!Platform.isWindows) {
        expect(_mode(keysFile().path), '600');
        expect(_mode(TomDevelopmentKeys.directory!), '700');
      }
    });

    test('DK-2: read back by the next process, so two servers of the user '
        'agree', () {
      final first = TomDevelopmentKeys.current;
      TomDevelopmentKeys.reset();
      final second = TomDevelopmentKeys.current;
      expect(second.hmacSecret, first.hmacSecret);
      expect(second.rsaPrivateKey.modulus, first.rsaPrivateKey.modulus);
    });

    test('DK-3: another folder (another user or machine) gets other keys', () {
      final first = TomDevelopmentKeys.current;
      TomDevelopmentKeys.globalSettingDirectory = '${directory.path}/other';
      TomDevelopmentKeys.reset();
      final other = TomDevelopmentKeys.current;
      expect(other.hmacSecret, isNot(first.hmacSecret));
      expect(other.rsaPrivateKey.modulus, isNot(first.rsaPrivateKey.modulus));
    });

    test('DK-4: existing and isDevelopmentKey never generate', () {
      expect(TomDevelopmentKeys.existing, isNull);
      expect(TomDevelopmentKeys.isDevelopmentKey(jwt.SecretKey('x')), isFalse);
      expect(keysFile().existsSync(), isFalse);
    });

    test('DK-5: recognises its keys however they are wrapped, and nothing '
        'else', () {
      final keys = TomDevelopmentKeys.current;
      final private = keys.rsaPrivateKey;
      bool isDev(Object? k) => TomJwtConfiguration.isDevelopmentKey(k);
      expect(isDev(keys.hmacKey), isTrue);
      expect(isDev(jwt.SecretKey(keys.hmacSecret)), isTrue);
      expect(isDev(private), isTrue);
      expect(isDev(jwt.RSAPrivateKey.raw(private)), isTrue);
      expect(isDev(jwt.RSAPublicKey.raw(keys.rsaPublicKey)), isTrue);
      expect(
        isDev(
          RSAPrivateKey(
            private.modulus!,
            private.privateExponent!,
            private.p,
            private.q,
          ),
        ),
        isTrue,
        reason: 'a copy of the development pair',
      );
      expect(isDev(jwt.SecretKey('other')), isFalse);
      expect(isDev(testRsaPrivateKey), isFalse);
      expect(isDev(null), isFalse);
      expect(isDev(keys.hmacSecret), isFalse, reason: 'a bare string');
    });

    test(
      'DK-6: a file this version does not read is refused, not replaced',
      () {
        Directory(TomDevelopmentKeys.directory!).createSync(recursive: true);
        keysFile().writeAsStringSync('{"format": 99}');
        expect(
          () => TomDevelopmentKeys.current,
          throwsA(
            isA<TomDevelopmentKeysException>().having(
              (e) => e.key,
              'key',
              TomDevelopmentKeysException.unreadable,
            ),
          ),
        );
        expect(keysFile().readAsStringSync(), '{"format": 99}');
      },
    );

    test('DK-7: a process that finds the lock held waits for the file the '
        'holder writes, and uses it', () async {
      final dir = Directory(TomDevelopmentKeys.directory!)
        ..createSync(recursive: true);
      final path = keysFile().path;
      // The set the holder — another process of the user — will write.
      final holderDir = '${directory.path}/holder';
      TomDevelopmentKeys.globalSettingDirectory = holderDir;
      TomDevelopmentKeys.reset();
      final holder = TomDevelopmentKeys.current;
      final content = File(
        '$holderDir/${TomDevelopmentKeys.fileName}',
      ).readAsStringSync();
      TomDevelopmentKeys.globalSettingDirectory = dir.path;
      TomDevelopmentKeys.reset();

      File('$path.lock').createSync();
      await Isolate.spawn(_holdThenWrite, [path, content]);
      // Blocks until the holder isolate has written the file.
      final read = TomDevelopmentKeys.current;
      expect(read.hmacSecret, holder.hmacSecret);
      expect(File('$path.lock').existsSync(), isFalse);
    });

    test('DK-8: readOrCreate keeps other development material in the same '
        'owner-only store', () {
      var made = 0;
      String create() {
        made++;
        return 'material';
      }

      expect(TomDevelopmentKeys.readOrCreate('other.txt', create), 'material');
      expect(TomDevelopmentKeys.readOrCreate('other.txt', create), 'material');
      expect(made, 1);
      if (!Platform.isWindows) {
        expect(_mode('${TomDevelopmentKeys.directory}/other.txt'), '600');
      }
    });
  });

  group('in development mode', () {
    test('DK-10: the development keys sign, encrypt and decrypt, with one '
        'warning per operation and process', () {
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
          .where((l) => l.contains('development keys of this machine'))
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

    test('DK-11: TOM_DEV_MODE=TRUE switches it on as the flag does', () {
      variable = 'TRUE,keys=development';
      expect(
        () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
        returnsNormally,
      );
    });

    test(
      'DK-12: a development or test TomRuntime environment permits them',
      () {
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
      },
    );
  });

  group('outside development and test', () {
    test('DK-13: the default configuration is not the development one: '
        'reading it before one is installed throws', () {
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
      expect(keysFile().existsSync(), isFalse, reason: 'nothing generated');
    });

    test('DK-14: TOM_DEV_MODE=TRUE is ignored under a production runtime '
        'environment, whatever its name; enabled = true in code still '
        'permits the development keys there', () {
      TomRuntime.addEnvironment(TomEnvironment('customer-live'));
      TomRuntime.setCurrentEnvironment('customer-live');
      variable = 'TRUE,keys=development';
      expect(
        () => TomJwtConfiguration.defaultSignConfiguration,
        _refused('not_configured'),
      );
      expect(
        () => TomServerJwtToken(
          {'a': 1},
          signingConfiguration: TomJwtConfiguration.developmentConfiguration,
        ).getJWT('issuer'),
        _refused('development_keys'),
      );
      TomDevMode.enabled = true;
      expect(
        () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
        returnsNormally,
      );
    });

    test('DK-15: a token without a configuration is made, and refused when '
        'it is signed', () {
      final token = TomServerJwtToken({'a': 1});
      expect(() => token.getJWT('issuer'), _refused('not_configured'));
    });

    test('DK-16: signing, encrypting and decrypting with the development keys '
        'named explicitly are refused', () {
      final development = TomJwtConfiguration.developmentConfiguration;
      expect(
        () => TomServerJwtToken({
          'a': 1,
        }, signingConfiguration: development).getJWT('issuer'),
        _refused('development_keys'),
      );
      expect(() => development.encrypt('x'), _refused('development_keys'));
      expect(() => development.decrypt('eA=='), _refused('development_keys'));

      final token = developmentToken();
      expect(
        () => TomClientJwtToken(token, signingConfiguration: development),
        _refused('development_keys'),
        reason: 'refused as such, not reported as a decryption failure',
      );
      expect(() => TomClientJwtToken(token), _refused('not_configured'));
    });

    test('DK-17: installing the development configuration does not make it '
        'acceptable', () {
      TomJwtConfiguration.defaultSignConfiguration =
          TomJwtConfiguration.developmentConfiguration;
      expect(
        () => TomServerJwtToken({'a': 1}).getJWT('issuer'),
        _refused('development_keys'),
      );
    });

    test('DK-18: a development key mixed with own keys is still refused', () {
      final mixed = TomJwtConfiguration(
        jwt.SecretKey('an own secret'),
        jwt.JWTAlgorithm.HS256,
        TomDevelopmentKeys.current.rsaPrivateKey,
        TomDevelopmentKeys.current.rsaPublicKey,
      );
      expect(mixed.isDummy, isTrue);
      expect(
        () => TomServerJwtToken({
          'a': 1,
        }, signingConfiguration: mixed).getJWT('issuer'),
        _refused('development_keys'),
      );
    });

    test('DK-19: own keys sign, encrypt and decrypt anywhere', () {
      final own = TomJwtConfiguration(
        jwt.SecretKey('an own secret'),
        jwt.JWTAlgorithm.HS256,
        testRsaPrivateKey,
        testRsaPublicKey,
      );
      expect(own.isDummy, isFalse);
      expect(TomJwtConfiguration.installedSignConfiguration, isNull);
      TomJwtConfiguration.defaultSignConfiguration = own;
      expect(TomJwtConfiguration.defaultSignConfiguration, same(own));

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

    test('DK-20: a client token that is not decrypted never reads the '
        'default', () {
      final token = developmentToken();
      final parsed = TomClientJwtToken(token, decrypt: false);
      expect(parsed.payload?['userId'], 'u-1');
    });
  });
}

/// The other process of DK-7: writes the keys file after a while and gives
/// the lock back.
void _holdThenWrite(List<String> args) {
  sleep(const Duration(milliseconds: 500));
  File(args[0]).writeAsStringSync(args[1]);
  File('${args[0]}.lock').deleteSync();
}
