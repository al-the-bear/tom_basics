// Tom Crypto in one program: hash and verify a password, generate an RSA key
// pair, encrypt and sign with it, issue and read a JWT whose secret claims are
// RSA-encrypted, seal data with an AEAD under a key derived with HKDF, and
// keep a secret in memory as a protected value.
//
// Everything runs offline; the keys are generated on the spot.
//
// Run from the package folder:
//
//   dart run example/tom_crypto_example.dart

import 'dart:convert';
import 'dart:typed_data';

import 'package:tom_crypto/tom_crypto.dart';

Future<void> main() async {
  // --- Password hashing ------------------------------------------------------
  // `hashPassword` returns the hash and the spec that produced it; store both.
  final (hash, spec) = TomPasswordHasher.hashPassword('correct horse battery');
  print('password spec      : $spec'); // Argon2;2id,13,2,65536,1,32;utf8-nfkc
  print(
    'correct password   : '
    '${TomPasswordHasher.verifyPassword('correct horse battery', hash, spec)}',
  ); // true
  print(
    'wrong password     : '
    '${TomPasswordHasher.verifyPassword('wrong password', hash, spec)}',
  ); // false

  // --- RSA keys, encryption and signatures -----------------------------------
  final pair = await RsaKeyHelper.computeRSAKeyPair(
    RsaKeyHelper.getSecureRandom(),
  );
  final publicKey = pair.publicKey as RSAPublicKey;
  final privateKey = pair.privateKey as RSAPrivateKey;
  print('RSA key size       : ${publicKey.modulus!.bitLength} bits'); // 2048

  final message = Uint8List.fromList(utf8.encode('Secret message'));
  final cipher = rsaEncrypt(publicKey, message);
  print('RSA round trip     : ${utf8.decode(rsaDecrypt(privateKey, cipher))}');
  // Secret message

  final signature = rsaSign(privateKey, message);
  final tampered = Uint8List.fromList(utf8.encode('Secret massage'));
  print('signature valid    : ${rsaVerify(publicKey, message, signature)}');
  // true
  print('tampered valid     : ${rsaVerify(publicKey, tampered, signature)}');
  // false

  final pem = RsaKeyHelper.encodePublicKeyToPemPKCS1(publicKey);
  final reparsed = RsaKeyHelper.parsePublicKeyFromPem(pem);
  print(
    'PEM round trip     : ${reparsed.modulus == publicKey.modulus}',
  ); // true

  // --- JWT tokens --------------------------------------------------------------
  // A configuration with the keys generated above: not the published sample
  // keys, so tom_crypto signs with it in any runtime.
  final configuration = TomJwtConfiguration(
    SecretKey('example-hmac-secret'),
    JWTAlgorithm.HS256,
    privateKey,
    publicKey,
  );
  final jwtString = TomServerJwtToken(
    {'userId': '123', 'role': 'admin'},
    encryptedData: {'sessionSecret': 'abc123'},
    expiresIn: const Duration(hours: 1),
    signingConfiguration: configuration,
  ).getJWT('example-auth-server');

  final parsed = TomClientJwtToken(
    jwtString,
    signingConfiguration: configuration,
  );
  print('JWT issuer         : ${parsed.issuer}'); // example-auth-server
  print('JWT public claim   : ${parsed.payload?['userId']}'); // 123
  print(
    'JWT secret claim   : ${parsed.secretData?['sessionSecret']}',
  ); // abc123

  // --- Secrets in memory -------------------------------------------------------
  final apiKey = TomProtectedValue.of('sk-example-not-a-real-key');
  print('protected value    : $apiKey'); // TomProtectedValue(••••)
  print('revealed length    : ${apiKey.reveal().length}'); // 25
  apiKey.dispose();

  // --- Authenticated encryption under a derived key ---------------------------
  final contentKey = TomHkdf.sha256.derive(
    TomSecureBytes.generate(32),
    salt: TomSecureBytes.generate(16),
    info: utf8.encode('example content key'),
    length: 32,
  );
  final header = utf8.encode('record 42');
  final sealed = TomAead.xChaCha20Poly1305.sealCombined(
    contentKey,
    utf8.encode('Secret message'),
    aad: header,
  );
  print(
    'AEAD round trip    : ${utf8.decode(TomAead.xChaCha20Poly1305.openCombined(contentKey, sealed, aad: header))}',
  ); // Secret message
  try {
    TomAead.xChaCha20Poly1305.openCombined(contentKey, sealed);
  } on TomAeadException catch (e) {
    print('AEAD without aad   : ${e.key}'); // crypto.aead.authentication_failed
  }

  // --- Raw randomness ----------------------------------------------------------
  print('secure bytes       : ${TomSecureBytes.generate(16).length}'); // 16

  // --- A Merkle log and a signed tree head ---------------------------------------
  final log = TomMerkleTree();
  for (final entry in ['login alice', 'grant bob', 'logout alice']) {
    log.append(utf8.encode(entry));
  }
  final logKey = TomEd25519Signer.generate();
  final head = await TomSignedTreeHead.signWith(
    TomTreeHead.of(log, logId: 'audit', timestamp: DateTime.now()),
    logKey,
    keyId: 'log-key-1',
  );
  final book = TomTreeHeadBook();
  final check = await book.take(
    head,
    verifySignature: (s) =>
        s.verifyWith(TomSignatures.ed25519, logKey.publicKey),
    consistencyProof: (first, second) async =>
        log.consistencyProof(first, second),
  );
  print(
    'tree head          : ${check.name} at size ${head.head.treeSize}',
  ); // first at size 3
  print(
    'entry 1 in the log : ${book.includes('audit', leafHash: log.leafHashAt(1), index: 1, proof: log.inclusionProof(1))}',
  ); // true
}
