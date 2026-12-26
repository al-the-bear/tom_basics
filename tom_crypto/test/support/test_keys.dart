/// Keys of the test process's own, generated once: tests never sign with the
/// development keys of the machine they run on.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

final _pair = getRsaKeyPair(RsaKeyHelper.getSecureRandom());

/// An RSA private key of this test process (2048 bits).
final RSAPrivateKey testRsaPrivateKey = _pair.privateKey as RSAPrivateKey;

/// The public key of [testRsaPrivateKey].
final RSAPublicKey testRsaPublicKey = _pair.publicKey as RSAPublicKey;

/// Points [TomDevelopmentKeys] at a temporary folder for the tests of the
/// calling file, so a test that reaches a development fallback never writes
/// into the user's `~/.tom/dev_keys`. Call it at the top of `main`.
void useTemporaryDevelopmentKeys() {
  late Directory directory;
  setUpAll(() {
    directory = Directory.systemTemp.createTempSync('tom_crypto_dev_keys_');
    TomDevelopmentKeys.globalSettingDirectory = directory.path;
    TomDevelopmentKeys.reset();
  });
  tearDownAll(() {
    TomDevelopmentKeys.globalSettingDirectory = null;
    TomDevelopmentKeys.reset();
    directory.deleteSync(recursive: true);
  });
}
