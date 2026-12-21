// A key kept by people: generate a 32-byte key, wrap it for a key service
// that imports it (RSA AES key wrap, the form AWS KMS, Google Cloud KMS, Vault
// Transit and Azure Key Vault's BYOK take), split it into five recovery shares
// with check codes, and restore it from three of them. The key exists in
// memory only, as a TomProtectedValue, and is disposed at the end.
//
// Run from the package folder:
//
//   dart run example/key_recovery_example.dart

import 'package:pointycastle/export.dart';
import 'package:tom_crypto/tom_crypto.dart';

void main() {
  // The key service's import key; in practice its public key is fetched from
  // the service (GetParametersForImport, /transit/wrapping_key, ...).
  final service =
      (RSAKeyGenerator()..init(
            ParametersWithRandom(
              RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
              RsaKeyHelper.getSecureRandom(),
            ),
          ))
          .generateKeyPair();

  final key = TomProtectedValue.fromBytes(TomSecureBytes.generate(32));
  final fingerprint = key.digest; // all that is kept of the key

  // Only the wrapped form leaves the callback.
  final wrapped = key.withRevealed(
    (bytes) => TomRsaAesKeyWrap.wrap(service.publicKey, bytes),
  );
  print('wrapped for import : ${wrapped.length} bytes'); // 296

  final shares = TomShamir.split(key); // 5 shares, any 3 restore the key
  key.dispose();
  for (final share in shares) {
    print('share ${share.index}            : ${share.checkCode}');
  }

  // Three people type their shares and check codes back in.
  final restored = TomShamir.combine([
    for (final share in [shares[0], shares[2], shares[4]])
      TomRecoveryShare.parse(share.text, checkCode: share.checkCode),
  ], expectedDigest: fingerprint);
  final imported = TomRsaAesKeyWrap.unwrap(service.privateKey, wrapped);
  final same = restored.withRevealed(
    (bytes) => tomConstantTimeBytesEquals(bytes, imported),
  );
  print('restored from 1,3,5: $same'); // true
  if (!same) throw StateError('the restored key differs');

  try {
    TomShamir.combine(shares.take(2));
  } on TomShamirException catch (e) {
    print('two shares         : ${e.key}'); // crypto.shamir.too_few_shares
  }

  restored.dispose();
  imported.fillRange(0, imported.length, 0);
  for (final share in shares) {
    share.dispose();
  }
}
