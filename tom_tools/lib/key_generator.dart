import 'package:tom_crypto/tom_crypto.dart';

/// Prints a fresh 2048-bit RSA key pair: the public key as SPKI
/// (`PUBLIC KEY`), the private key as PKCS #8 (`PRIVATE KEY`).
Future<void> main() async {
  final keypair = await RsaKeyHelper.computeRSAKeyPair(
    RsaKeyHelper.getSecureRandom(),
  );

  print('Public Key');
  print(
    RsaKeyHelper.encodePublicKeyToPemSpki(keypair.publicKey as RSAPublicKey),
  );

  print('Private Key');
  print(
    RsaKeyHelper.encodePrivateKeyToPemPKCS8(
      keypair.privateKey as RSAPrivateKey,
    ),
  );
}
