# Tom Crypto

Published on pub.dev as [`tom_crypto` 1.13.0](https://pub.dev/packages/tom_crypto).

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).
> Portions of the RSA key handling are adapted from public examples (see
> [Attribution](#attribution)); those parts retain their original licences.

Cryptographic utilities for secure authentication and data protection including
JWT tokens, password hashing, and RSA encryption.

---

## Overview

`tom_crypto` collects the small set of cryptographic primitives the Tom
framework needs for **authentication** and **confidentiality**, wrapped in a
task-oriented API so callers do not have to assemble PointyCastle engines by
hand. It covers four jobs:

- **Store passwords safely** with Argon2 — the winner of the Password Hashing
  Competition — including salt generation and a self-describing parameter
  string so you can rotate cost factors without invalidating old hashes.
- **Issue and verify JWTs** with HMAC or RSA signing, plus an optional
  RSA-encrypted payload section for claims that must stay secret from the
  bearer.
- **Encrypt and sign arbitrary bytes** with RSA-OAEP and RSA-SHA-256,
  block-chunked so payloads larger than one RSA block just work.
- **Generate and (de)serialise RSA keys** to and from PEM (PKCS#1 and PKCS#8),
  with 2048-bit key generation backed by a Fortuna CSPRNG.
- **Encrypt bulk data and derive keys** with the AEADs AES-256-GCM,
  ChaCha20-Poly1305 and XChaCha20-Poly1305, HKDF, and a constant-time
  comparison for tags and tokens.

Everything is plain Dart (no Flutter dependency), runs on the server and in
command-line tools, and builds on [`pointycastle`](https://pub.dev/packages/pointycastle),
[`asn1lib`](https://pub.dev/packages/asn1lib),
[`cryptography`](https://pub.dev/packages/cryptography) and
[`dart_jsonwebtoken`](https://pub.dev/packages/dart_jsonwebtoken).

> **Read the [Security notes](#security-notes) before shipping.** This package
> gives you correct primitives, but using them safely (key storage, dummy-key
> replacement, cost tuning) is the caller's responsibility, and the defaults
> are tuned for development, not production secrets.

---

## Installation

```yaml
dependencies:
  tom_crypto: ^1.20.0
```

or from the command line:

```bash
dart pub add tom_crypto
```

Requires the Dart SDK `^3.10.0` (records and patterns are used in the password
API). Pure Dart — works in server apps, CLI tools, and Flutter alike.

When you work directly with RSA key objects (`RSAPublicKey`, `RSAPrivateKey`,
`AsymmetricKeyPair`) you also import the types from PointyCastle, which
`tom_crypto` does not re-export:

```dart
import 'package:tom_crypto/tom_crypto.dart';
import 'package:pointycastle/export.dart';
```

---

## Features

### Password hashing — `TomPasswordHasher`

| Capability | API | Notes |
| --- | --- | --- |
| Hash a password | `hashPassword(password)` → `(hash, spec)` | Random per-password salt; returns a record |
| Verify a password | `verifyPassword(password, hash, spec)` | Re-derives with the stored spec/salt |
| Generate a salt | `generateSalt(length)` | Hex string over `TomSecureBytes` |
| Build a derivator | `buildKeyDerivator([spec, salt])` | Lower-level Argon2 access |
| Tune defaults | `globalSettingDefaultHashSpec`, `globalSettingDefaultSaltLength` | Process-wide cost factors |

### JWT tokens — `TomServerJwtToken` / `TomClientJwtToken`

| Capability | API | Notes |
| --- | --- | --- |
| Issue a signed token | `TomServerJwtToken(public, …).getJWT(issuer)` | HMAC (default) or RSA signing |
| Encrypt sensitive claims | `encryptedData:` constructor argument | RSA-OAEP encrypted `encrypted` claim |
| Parse a token | `TomClientJwtToken(jwt)` | Decodes claims, auto-decrypts secrets |
| Read public claims | `.payload`, `.issuer`, `.subject`, `.audience`, `.jwtId` | Standard JWT accessors |
| Read decrypted claims | `.secretData` | Populated when `decrypt: true` |
| Configure keys/algorithm | `TomJwtConfiguration(...)`, `defaultSignConfiguration`, `installedSignConfiguration` | Install your keys; there is no usable default outside development and test. `installedSignConfiguration` is the installed one or null, for saving and restoring it |
| Development keys | `TomDevelopmentKeys` (`current`, `existing`, `isDevelopmentKey`, `readOrCreate`, `directory`), `developmentConfiguration`, `isDevelopmentKey`, `isDummy` | Generated per user and machine into `~/.tom/dev_keys/` (owner-only); refused outside development mode or a development/test runtime. The names of the committed sample keys that are gone (`sampleConfiguration`, `sampleHmacKey`, `sampleRsaPrivateKey`, `sampleRsaPublicKey`, `isSampleKey`, `hmacKey`, `rsaPrivKey`, `rsaPubKey`) are deprecated and answer the development keys |
| Name the signing key | `TomJwtConfiguration.keyId` | Written as the `kid` header, for verifiers holding several keys |
| Name the audience | `audience:` constructor argument | Written as the `aud` claim |

### RSA encryption & signatures — top-level functions

| Capability | API | Notes |
| --- | --- | --- |
| Encrypt bytes | `rsaEncrypt(publicKey, bytes)` | OAEP padding, block-chunked |
| Decrypt bytes | `rsaDecrypt(privateKey, cipher)` | OAEP padding, block-chunked |
| Sign bytes | `rsaSign(privateKey, bytes)` | SHA-256 digest |
| Verify a signature | `rsaVerify(publicKey, data, sig)` | Returns `false` on tampered input |

### RSA key management — `RsaKeyHelper`

| Capability | API | Notes |
| --- | --- | --- |
| Seed a CSPRNG | `getSecureRandom()` | Fortuna, seeded from `TomSecureBytes` |
| Generate a key pair | `computeRSAKeyPair(random)` | 2048-bit, exponent 65537 |
| Parse a public key | `parsePublicKeyFromPem(pem)` | PKCS#1 and PKCS#8 auto-detected |
| Parse a private key | `parsePrivateKeyFromPem(pem)` | PKCS#1 and PKCS#8 auto-detected |
| Encode a public key | `encodePublicKeyToPemSpki(key)`, `encodePublicKeyToPemPKCS1(key)` | `PUBLIC KEY` (SPKI) or `RSA PUBLIC KEY` (PKCS #1) |
| Encode a private key | `encodePrivateKeyToPemPKCS8(key)`, `encodePrivateKeyToPemPKCS1(key)` | `PRIVATE KEY` (PKCS #8) or `RSA PRIVATE KEY` (PKCS #1); OpenSSL and BoringSSL read both |
| A private key's public half | `publicExponentOf(key)`, `publicKeyOf(key)` | `d⁻¹ mod λ(n)`: right also for OpenSSL 3's keys, where pointycastle's `publicExponent` can be wrong |
| Sign a string | `sign(plainText, privateKey)` | Base64 SHA-256 signature |

### Raw randomness — `TomSecureBytes`

| Capability | API | Notes |
| --- | --- | --- |
| Draw secure bytes | `TomSecureBytes.generate(length)` | Uniform over the full `0..255` range |

This is the package's single source of raw randomness — the Fortuna seed and
the password salt both draw from it. Use it directly when you need secret bytes
of your own (a TOTP shared secret, an API key) rather than reaching for
`Random.secure()` at the call site.

### Device signatures — `TomSignatures`

| Capability | API | Notes |
| --- | --- | --- |
| Verify a signature by algorithm name | `TomSignatures.verify(name, publicKey, message, signature)` | `false` for an unknown algorithm or malformed input |
| Ed25519, built in | `TomEd25519Signature` (`generateSeed`, `publicKeyOf`, `sign`, `verify`) | Pure Dart, every platform |
| Add an algorithm | `TomSignatures.register(algorithm)` | Package `tom_core_pqc` registers ML-DSA-65 and composite ML-DSA-65 + Ed25519 |
| Sign | `TomSigner` (`algorithm`, `publicKey`, `sign`), `TomEd25519Signer` | `tom_core_pqc` adds `TomMlDsa65Signer`, `TomMlDsa65Ed25519Signer` |

### Merkle logs — `TomMerkleTree`, `TomSignedTreeHead`, `TomTreeHeadBook`

| Capability | API | Notes |
| --- | --- | --- |
| An append-only Merkle tree (RFC 9162) | `TomMerkleTree` (`append`, `rootHash`, `inclusionProof`, `consistencyProof`) | Proofs for every size reached |
| Check a proof without the log | `TomMerkleTree.verifyInclusion`, `verifyConsistency` | RFC 9162 2.1.3.2 and 2.1.4.2 |
| Sign a tree head | `TomTreeHead`, `TomSignedTreeHead.sign` / `signWith`, `verifyWith` | Label `tom-tree-head-v1` |
| Detect a split view | `TomTreeHeadBook.take`, `includes` | Raises `TomSplitViewException`: bad signature, forked root, inconsistent |

What a device signs a challenge or a request with, verified against its public
key — the raw signatures of a server's device-key sign-in, not JWTs.

### Authenticated encryption — `TomAead`, `TomHkdf`, `tomConstantTimeBytesEquals`

| Capability | API | Notes |
| --- | --- | --- |
| Encrypt and authenticate | `TomAead.aes256Gcm`, `TomAead.chaCha20Poly1305`, `TomAead.xChaCha20Poly1305` (`seal`, `open`, `openBox`) | 32-byte key, 16-byte tag; nonce 12 bytes, 24 for XChaCha20; associated data; detached tags |
| One byte string | `sealCombined`, `openCombined` | nonce ‖ ciphertext ‖ tag |
| A refused message | `TomAeadException` | `crypto.aead.authentication_failed`, `crypto.aead.malformed`; nothing is decrypted |
| Derive keys | `TomHkdf.sha256`, `TomHkdf.sha512` (`extract`, `expand`, `derive`) | RFC 5869 |
| Compare secrets | `tomConstantTimeBytesEquals(a, b)` | Time independent of where they differ |
| Poly1305 | `TomPoly1305` (`compute`, `aeadTag`, `add`, `finish`) | RFC 8439 2.5; about 20 times faster than package:cryptography's on 16 MiB (on the VM; compiled to JavaScript it computes on package:cryptography's) |

All synchronous and pure Dart: AES-GCM and the ChaCha20 key streams are
package:cryptography's, the ChaCha tags this package's `TomPoly1305`.

### Key words — `tomKeyWords`, `tomKeyNamedBy`, `tomIdentityWords`

| Capability | API | Notes |
| --- | --- | --- |
| A key's fingerprint as words | `tomKeyWords(publicKey, count: 8)` | Words of `tomIdentityWords` (256 fixed words), one per byte of the key's SHA-256, joined by hyphens |
| Check words someone read out | `tomKeyNamedBy(given, publicKey)` | The words in any case, hyphens or spaces, or the whole SHA-256 in hex |

The list is part of every format that uses it (a server identity's words,
the Tom Secrets Manager's pins): a word never changes its place.

### Key recovery shares, key wrap and key files — `TomShamir`, `TomAesKeyWrap`, `TomRsaAesKeyWrap`, `TomKeyFiles`

| Capability | API | Notes |
| --- | --- | --- |
| Split a key among people | `TomShamir.split(key, shares: 5, threshold: 3)` | Shamir's secret sharing over GF(2^8), constant time; fewer than the threshold reveal nothing |
| A share as text | `TomRecoveryShare.text`, `TomRecoveryShare.parse(text, checkCode:)` | `tomshare1-<k>-<n>-<x>-<set id>-<base32 value>` |
| Catch a mistyped share | `TomRecoveryShare.checkCode`, `checks(given)` | Four identity words of the share text's SHA-256 |
| Restore the key | `TomShamir.combine(shares, expectedDigest:)` | Any threshold shares of one split; the digest checks the result |
| Wrap a key under a key | `TomAesKeyWrap.wrap` / `unwrap` (RFC 3394), `wrapWithPadding` / `unwrapWithPadding` (RFC 5649) | Integrity checked on unwrap |
| Wrap a key for a key service | `TomRsaAesKeyWrap.wrap(publicKey, material, hash:)` | PKCS #11 `CKM_RSA_AES_KEY_WRAP`: RSA-OAEP of a fresh AES-256 key, then AES-KWP; what the key services import |
| Open a key file | `TomKeyFiles.open(file, passphrase)`, `openPkcs8`, `openPkcs12` | Encrypted PKCS #8 (PBES2 / PBKDF2, PKCS #12 PBE) and PKCS #12; the passphrase is disposed after the call |
| Open an uploaded key of either kind | `TomKeyFiles.openKey(file, [passphrase])` → `TomOpenedKey` (`key`, `kind`) | A private key as `open` reads it, or a secret key: a PKCS #12 `secretBag` (Java's keystore), a JWK `oct`, 16/24/32 raw bytes |

The key, the shares and the opened file stay in memory as `TomProtectedValue`s
and buffers that are zeroed after use; only wrapped forms leave.

### Certificates and ECDSA — `TomX509Certificate`, `TomX509Chain`, `TomEcdsa`, `TomDerElement`

| Capability | API | Notes |
| --- | --- | --- |
| Read a certificate | `TomX509Certificate.fromDer`, `fromPem`, `allFromPem` | Subject, issuer, validity, serial, the public key (`TomSubjectPublicKeyInfo`), extensions by OID, subject alternative names, basic constraints, key usage, extended key usage, SHA-256 fingerprint |
| Check who signed it | `certificate.isSignedBy(issuer)`, `tomVerifyX509Signature` | ECDSA over P-256 / P-384 with SHA-256/384/512, RSA PKCS #1 v1.5 with SHA-256/384/512, RSASSA-PSS with SHA-224/256/384/512 and its MGF1 hash and salt from the parameters (`TomRsaPssParameters`, `tomVerifyRsaPss`); SHA-1 refused |
| Check a path to trusted certificates | `TomX509Chain.verify(leaf:, intermediates:, trusted:, at:)` | Validity at the given time, each signature, issuer names, CA flag, key usage and path length, unknown critical extensions; no revocation |
| Check revocation | `TomX509Crl.fromDer`, `fromPem`; `crl.isSignedBy(issuer)`, `isCurrentAt`, `revokes`, `revocationOf` | Issuer, thisUpdate, nextUpdate, revoked serials with dates and reasons, CRL number |
| Verify an ECDSA signature | `TomEcdsa.verifyDer` (DER `Ecdsa-Sig-Value`), `TomEcdsa.verifyRaw` (`r ‖ s`, JOSE) | Held to Wycheproof's vectors; a key's point is checked to lie on its curve (`TomEcPublicKey`) |
| Read DER | `TomDerElement.parse` / `readAll`, `tomPemBlocks` | Strict DER: BER forms are refused |

### Secrets in memory — `TomProtectedValue`

| Capability | API | Notes |
| --- | --- | --- |
| Hold a secret | `TomProtectedValue.of(secret)`, `TomProtectedValue.fromBytes(bytes)` | XOR-ed with a per-instance salt from `TomSecureBytes`; `fromBytes` zeroes the buffer it is given |
| Read it as text | `reveal()` | A `String`, which cannot be wiped afterwards |
| Read its bytes | `withRevealed((bytes) => ...)`, `revealInto(buffer)` | `withRevealed` zeroes the bytes when the callback returns; `revealInto` writes into the caller's buffer |
| Drop it | `dispose()` | Zeroes the masked bytes and the salt; a read afterwards throws `StateError` |
| Compare it | `digest`, `==` | SHA-256 of the plaintext; two values of one secret are equal |
| Show it | `toString()`, `TomProtectedValue.mask` | Always the mask, never the secret |

`jsonEncode` refuses a protected value rather than writing it. The class has
an entry point of its own, `package:tom_crypto/protected_value.dart`, which
needs only `tom_basics`, so a package holding secrets in memory need not link
the JWT and RSA libraries; the `tom_crypto.dart` barrel exports it too.

---

## Quick start

Hash a password, then verify it — the single most common use of this package:

```dart
import 'package:tom_crypto/tom_crypto.dart';

void main() {
  // Hash a new password. You get back the hash and the spec that produced it.
  final (hash, spec) = TomPasswordHasher.hashPassword('correct horse battery');

  print('spec : $spec');
  print('hash : ${hash.substring(0, 24)}…'); // salt$hash, hex-encoded

  // Store BOTH `hash` and `spec` in your database, then later:
  final good = TomPasswordHasher.verifyPassword('correct horse battery', hash, spec);
  final bad = TomPasswordHasher.verifyPassword('wrong password', hash, spec);

  print('correct password valid? $good');
  print('wrong   password valid? $bad');
}
```

Output (the hash differs every run because the salt is random):

```text
spec : Argon2;2id,13,2,65536,1,32;utf8-nfkc
hash : 7f3c…$a91b…
correct password valid? true
wrong   password valid? false
```

The `spec` string is self-describing
(`Argon2;variant,version,iterations,memory,lanes,keyLength;encoding`), so
verification needs nothing but the values you already stored.

---

## Example projects

| Example | What it shows |
| --- | --- |
| [`example/tom_crypto_example.dart`](example/tom_crypto_example.dart) | One offline program over the whole surface: hash and verify a password, generate RSA keys, encrypt, sign and verify, issue and read a JWT with an encrypted claim, hold a secret as a protected value. Run it with `dart run example/tom_crypto_example.dart`. |
| [`example/key_recovery_example.dart`](example/key_recovery_example.dart) | A generated key wrapped for a key service's import, split into five recovery shares with check codes, and restored from three. Run it with `dart run example/key_recovery_example.dart`. |
| [`tom_crypto_sample`](../tom_basics_samples/tom_crypto_sample/) | The full article-grade walkthrough — password hashing, JWT issue/verify/encrypt, and RSA encryption/signing/keygen — as seven runnable, offline examples with inline expected output. |
| [Quick start](#quick-start) | Hash and verify a password |
| [Password hashing](#password-hashing) | Storage format and cost tuning |
| [JWT tokens](#jwt-tokens) | Issue, encrypt, parse, and read claims |
| [RSA encryption](#rsa-encryption) | Generate keys, encrypt, decrypt |
| [Digital signatures](#digital-signatures) | Sign data and verify integrity |
| [Working with PEM keys](#working-with-pem-keys) | Parse and encode PEM |

> For a self-contained runnable project, see the
> [`tom_crypto_sample`](../tom_basics_samples/tom_crypto_sample/); the snippets
> below are each copy-paste runnable too.

---

## Usage

### Password hashing

`hashPassword` returns a `(hash, spec)` record. **Persist both.** The `hash` is
`salt$hash` (both hex), and the `spec` carries every parameter `verifyPassword`
needs to re-derive the key — so you can change the global defaults later without
breaking existing accounts.

```dart
final (hash, spec) = TomPasswordHasher.hashPassword('userPassword123');
// user.passwordHash = hash;
// user.hashSpec     = spec;

final ok = TomPasswordHasher.verifyPassword('userPassword123', hash, spec);
```

The default spec is `Argon2;2id,13,2,65536,1,32;utf8-nfkc` — Argon2id,
version 1.3, 2 iterations, 64 MiB of memory, 1 lane, 32-byte output, and the
password hashed as the UTF-8 bytes of its Unicode NFKC form: every character
counts in full, and `é` typed as one code point or as `e` plus a combining
accent is one password. Hashes are compared in constant time.

To raise the cost for new hashes (existing hashes keep verifying against their
own stored spec):

```dart
// 3 iterations, 64 MiB memory — slower, stronger.
TomPasswordHasher.globalSettingDefaultHashSpec =
    'Argon2;2id,13,3,65536,1,32;utf8-nfkc';
```

Keep the lanes at 1: a native engine (libsodium) computes one lane only, and
the pure-Dart implementation computes lanes one after another, so more lanes
buy no speed in either — a hash with more lanes is always computed in Dart.

#### Native Argon2 and native token signing

`TomPasswordHasher.globalSettingArgon2Engine` (a `TomArgon2Engine`) and
`TomJws.globalSettingSigner` (a `TomJwsSigner`) let a server compute Argon2,
RS256 and ES256 natively. Package `tom_core_native_crypto` installs both
(`await TomNativeCrypto.install()`): libsodium for Argon2id, BoringSSL for the
signatures. Measured on an Apple Silicon core: the default Argon2id costs
about 60 ms natively instead of about 600 ms in Dart; an RS256 signature with a
3072-bit key 1.5 ms instead of 4.7 ms; an ES256 signature 0.04 ms instead of
4.3 ms. An engine or signer answers `null` for what it cannot compute, and
that is computed in Dart; the bytes and the tokens are the same either way.
Without one installed — on the web, or in any program that installs none —
everything runs in Dart.

#### Peppers

`TomPasswordPeppers.install({1: key1, 2: key2}, current: 2)` installs pepper
keys by version. A new hash is made from HMAC-SHA256 of the password under the
current key and records its version (`…;utf8-nfkc;pepper=2`); verification
uses the version the hash names, and `verifyAndRehash` rehashes it under the
current key at the next sign-in, so rotating the key invalidates no stored
password. A hash naming a version with no installed key fails with
`TomPasswordHashException` (`password.error.unknown_pepper_version`) rather
than as a wrong password. tom_core_server installs the keys from its
configuration (`passwordPeppers`, `passwordPepperVersion`).

#### Replacing out-of-date hashes at sign-in

`needsRehash(spec)` is true for every spec other than `currentHashSpec` (the
default, with the current pepper version when one is installed).
`verifyAndRehash` verifies and, when the stored hash is out of date, hashes the
password again with the default — at sign-in, the one moment the plaintext is
at hand — so stronger parameters reach existing accounts without a reset:

```dart
final result = TomPasswordHasher.verifyAndRehash(password, user.passwordHash, user.hashSpec);
if (!result.verified) throw InvalidCredentials();
if (result.needsRehash) {
  user.passwordHash = result.newHash!;
  user.hashSpec = result.newHashSpec!;
  // save the user
}
```

A spec without the third (encoding) segment was written by tom_crypto 1.6 or
earlier, which hashed the low 8 bits of each UTF-16 code unit: characters above
U+00FF lost their upper bits, so passwords differing only there collided. Such
hashes still verify under the encoding they were made with, and `needsRehash`
reports them, so `verifyAndRehash` replaces them at the user's next sign-in.

Tune these on the hardware that will run the verification so a login stays
comfortably under your latency budget.

### JWT tokens

The **server** issues a token; the **client** parses it. Public claims live in
the payload visible to anyone holding the token. Anything you pass via
`encryptedData` is RSA-encrypted into a single `encrypted` claim and only
recovers on a holder that owns the matching private key.

```dart
// --- Server side ---
final token = TomServerJwtToken(
  {'userId': '123', 'role': 'admin'},        // public claims
  encryptedData: {'sessionSecret': 'abc123'}, // RSA-encrypted claim
  expiresIn: const Duration(hours: 24),
);
final jwtString = token.getJWT('my-auth-server');

// --- Client side ---
final parsed = TomClientJwtToken(jwtString);
print(parsed.issuer);                       // my-auth-server
print(parsed.payload?['userId']);           // 123
print(parsed.secretData?['sessionSecret']); // abc123  (decrypted)
```

Skip decryption when you only need the public claims (and have no private key):

```dart
final parsed = TomClientJwtToken(jwtString, decrypt: false);
```

Signing and encryption keys come from a `TomJwtConfiguration`. Install yours
once, at startup; a token given no configuration uses this one:

```dart
TomJwtConfiguration.defaultSignConfiguration = TomJwtConfiguration(
  SecretKey(myHmacSecret),     // from package:dart_jsonwebtoken
  JWTAlgorithm.HS256,
  myRsaPrivateKey,
  myRsaPublicKey,
);
```

**There is no usable default, and no key is committed.** A development
fallback signs with this user's development keys (`TomDevelopmentKeys`): an
HS256 secret and a 2048-bit RSA pair generated with a secure random source the
first time a process of the user needs one, written to
`~/.tom/dev_keys/jwt_keys.json` — the folder owner-only (700) with a
`.gitignore` ignoring everything, the file owner-only (600) — and read back by
every later process of the user. Two development servers of one machine (one
signing, one verifying) therefore agree without configuration, while every
machine has keys of its own. `TomDevelopmentKeys.globalSettingDirectory`
moves the folder (a test that must not touch the home directory); on the web
there are no development keys. They are still a fallback, so, unless
development mode is on (`TomDevMode.enabled = true`, or `TOM_DEV_MODE=TRUE`
where no production `TomRuntime` environment is set) or the `TomRuntime`
environment is a development or test one:

- reading `defaultSignConfiguration` before one is installed throws a
  `TomJwtTokenException` (`jwt_token.error.not_configured`), so does signing or
  decrypting a token that was given no configuration;
- signing, encrypting or decrypting with a configuration that holds a
  development key (`isDummy`, `TomJwtConfiguration.isDevelopmentKey`) throws
  `jwt_token.error.development_keys`, installed as the default or not.

In development mode or a development/test runtime the default is the
development configuration, and using the development keys logs one warning per
operation and process. Tests that need fixed tokens use keys of their own;
tests that reach the fallback say so, and keep the keys out of the home
directory:

```dart
setUpAll(() {
  TomDevMode.enabled = true;
  TomDevelopmentKeys.globalSettingDirectory = temporaryFolder.path;
});
tearDownAll(() {
  TomDevMode.enabled = null;
  TomDevelopmentKeys.globalSettingDirectory = null;
  TomDevelopmentKeys.reset();
});
```

For asymmetric signing, pass the private key and an RS/ES algorithm, and name
the key so a verifier holding several keys — during a rotation — can pick it.
A token meant for one service names it as its audience:

```dart
final configuration = TomJwtConfiguration(
  RSAPrivateKey.raw(mySigningKey), // from package:dart_jsonwebtoken
  JWTAlgorithm.RS256,
  myRsaPrivateKey,
  myRsaPublicKey,
  false,
)..keyId = 'signing-2026-10';
final jwtString = TomServerJwtToken(
  {'userId': '123'},
  audience: 'orders-api',
  signingConfiguration: configuration,
).getJWT('my-auth-server'); // header carries kid, payload carries aud
```

### RSA encryption

Generate a 2048-bit key pair, then encrypt and decrypt bytes with OAEP padding.
Inputs larger than one RSA block are chunked automatically.

```dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:tom_crypto/tom_crypto.dart';
import 'package:pointycastle/export.dart';

Future<void> main() async {
  final random = RsaKeyHelper.getSecureRandom();
  final pair = await RsaKeyHelper.computeRSAKeyPair(random);
  final publicKey = pair.publicKey as RSAPublicKey;
  final privateKey = pair.privateKey as RSAPrivateKey;

  final plaintext = Uint8List.fromList(utf8.encode('Secret message'));
  final cipher = rsaEncrypt(publicKey, plaintext);
  final recovered = rsaDecrypt(privateKey, cipher);

  print(utf8.decode(recovered)); // Secret message
}
```

> RSA is for small payloads (keys, tokens, short secrets). For bulk data,
> encrypt the data with a symmetric cipher and use RSA only to wrap the
> symmetric key.

### Digital signatures

Sign bytes with the private key; verify with the public key. `rsaVerify`
returns `false` for tampered data rather than throwing.

```dart
final data = Uint8List.fromList(utf8.encode('Important message'));
final signature = rsaSign(privateKey, data);

final ok = rsaVerify(publicKey, data, signature);          // true
final tampered = rsaVerify(publicKey, otherData, signature); // false
```

For a string convenience that returns a base64 signature, use
`RsaKeyHelper.sign(plainText, privateKey)`.

### Device signatures by algorithm name

`TomSignatures` verifies a raw signature by the name of its algorithm, the way
a server checks what a device signed with its own key. Ed25519 is built in and
computed in pure Dart; an algorithm that needs native code registers itself
(package `tom_core_pqc`'s `TomPqcSignatures.install()` adds `ml-dsa-65` and
`ml-dsa-65-ed25519`), so its build hook stays out of programs that never use it.

```dart
final seed = TomEd25519Signature.generateSeed();
final publicKey = TomEd25519Signature.publicKeyOf(seed);
final message = Uint8List.fromList(utf8.encode('challenge'));
final signature = TomEd25519Signature.sign(seed, message);

await TomSignatures.verify(TomSignatures.ed25519, publicKey, message, signature); // true
await TomSignatures.verify(TomSignatures.mlDsa65, publicKey, message, signature); // false: not registered
```

### Merkle trees and signed tree heads

`TomMerkleTree` is RFC 9162's tree: a client that holds a signed root checks an
inclusion proof (a record is in the log) and a consistency proof (the log only
grew) without the log. `TomTreeHeadBook` remembers the heads a client verified
and raises `TomSplitViewException` when a log contradicts them.

```dart
final tree = TomMerkleTree()..append(utf8.encode('first'))..append(utf8.encode('second'));
final sth = await TomSignedTreeHead.signWith(
  TomTreeHead.of(tree, logId: 'audit', timestamp: DateTime.now()),
  TomEd25519Signer.generate(),
  keyId: 'log-key-1',
);
TomMerkleTree.verifyInclusion(
  leafHash: tree.leafHashAt(1),
  index: 1,
  treeSize: sth.head.treeSize,
  proof: tree.inclusionProof(1),
  rootHash: sth.head.rootHash,
); // true
```

### Authenticated encryption and key derivation

`TomAead` seals bytes under a 32-byte key: the ciphertext and a tag that
authenticates it together with associated data, which is not encrypted. Opening
anything else — another key, a changed byte, other associated data — throws
`TomAeadException` and decrypts nothing. XChaCha20-Poly1305's 24-byte nonce is
safe to choose at random for any number of messages; with a 12-byte nonce, keep
below about 2^32 messages per key.

```dart
final key = TomHkdf.sha256.derive(
  masterSecret,
  salt: salt,
  info: utf8.encode('vault v1 content key'),
  length: 32,
);
final aead = TomAead.xChaCha20Poly1305;
final sealed = aead.sealCombined(key, utf8.encode('secret'), aad: header);
final opened = aead.openCombined(key, sealed, aad: header); // 'secret'
```

`seal` answers a `TomAeadBox` (`nonce`, `ciphertext`, `tag`) for formats that
keep the tag apart; `toBytes()` is the combined form.

### Recovery shares and key import

A key that people keep is split into shares, each typed back with its check
code; a key that a key service keeps is wrapped for the service's import key.
The key itself is a `TomProtectedValue` and is read only inside
`withRevealed`.

```dart
final key = TomProtectedValue.fromBytes(TomSecureBytes.generate(32));
final wrapped = key.withRevealed(
  (bytes) => TomRsaAesKeyWrap.wrap(importPublicKey, bytes),
);
final shares = TomShamir.split(key); // five, any three restore it
final fingerprint = key.digest;
key.dispose();

final restored = TomShamir.combine([
  TomRecoveryShare.parse(text1, checkCode: words1),
  TomRecoveryShare.parse(text3, checkCode: words3),
  TomRecoveryShare.parse(text5, checkCode: words5),
], expectedDigest: fingerprint);
```

A key that arrives as a passphrase-protected file is opened in memory; the
passphrase is used once and disposed:

```dart
final privateKeyInfo = TomKeyFiles.open(
  fileBytes,
  TomProtectedValue.of(passphrase),
); // the PKCS #8 PrivateKeyInfo, as a TomProtectedValue
```

`example/key_recovery_example.dart` runs the whole flow.

### Working with PEM keys

Parse keys from PEM (PKCS#1 or PKCS#8 — the format is auto-detected) and encode
them back out:

```dart
final publicKey = RsaKeyHelper.parsePublicKeyFromPem(pemPublicString);
final privateKey = RsaKeyHelper.parsePrivateKeyFromPem(pemPrivateString);

final spkiPublic = RsaKeyHelper.encodePublicKeyToPemSpki(publicKey);      // PUBLIC KEY
final pkcs8Private = RsaKeyHelper.encodePrivateKeyToPemPKCS8(privateKey); // PRIVATE KEY
final pkcs1Private = RsaKeyHelper.encodePrivateKeyToPemPKCS1(privateKey); // RSA PRIVATE KEY
```

Each encoder writes the structure its PEM label names, in 64-character lines,
so OpenSSL and BoringSSL read the result.

---

## Architecture

```text
package:tom_crypto/tom_crypto.dart   (the barrel; protected_value.dart is a second entry point)
│
├── password_hashing.dart   TomPasswordHasher          → Argon2 (pointycastle)
│
├── jwt_token.dart          TomServerJwtToken          → dart_jsonwebtoken
│                           TomClientJwtToken            + rsa_encryption
│                           TomJwtConfiguration
│                           TomJwtTokenException        → tom_basics
│
├── rsa_encryption.dart     rsaEncrypt / rsaDecrypt     → pointycastle
│                           rsaSign   / rsaVerify          (OAEP, RSA-SHA256)
│
├── rsa_tools.dart          RsaKeyHelper                → pointycastle + asn1lib
│                           getRsaKeyPair (top-level)      (key gen, PEM I/O)
│
├── shamir.dart             TomShamir, TomRecoveryShare → key_words + secure_bytes
├── key_wrap.dart           TomAesKeyWrap               → pointycastle (AES, RSA-OAEP)
│                           TomRsaAesKeyWrap
├── key_files.dart          TomKeyFiles                 → pointycastle (PBKDF2, PKCS #12 KDF,
│                                                          AES, 3DES, RC2)
│
├── der.dart                TomDerElement               → tom_basics
├── ecdsa.dart              TomEcdsa, TomEcPublicKey    → der + pointycastle (EC)
├── rsa_pss.dart            TomRsaPssParameters         → der + pointycastle (SHA-2)
│                           tomVerifyRsaPss
├── x509.dart               TomX509Certificate          → der + ecdsa + rsa_pss
│                           TomX509Crl, TomX509Chain       + pointycastle (RSA)
│
├── protected_value.dart    TomProtectedValue           → secure_bytes + tom_basics
│                                                          (tomSha256Hex)
│
└── secure_bytes.dart       TomSecureBytes              → dart:math
                                                           (Random.secure)
```

| Type / function | Role |
| --- | --- |
| `TomPasswordHasher` | Argon2 password hashing and verification |
| `TomServerJwtToken` | Issues signed (and optionally encrypted) JWTs |
| `TomClientJwtToken` | Decodes and decrypts JWTs, exposes claims |
| `TomJwtConfiguration` | Holds signing/encryption keys and algorithm |
| `TomJwtTokenException` | `TomBaseException` raised on JWT failures |
| `rsaEncrypt` / `rsaDecrypt` | RSA-OAEP byte encryption |
| `rsaSign` / `rsaVerify` | RSA-SHA-256 signatures |
| `RsaKeyHelper` | Key generation and PEM parse/encode |
| `TomSecureBytes` | The package's only draw of raw random bytes |
| `TomProtectedValue` | A secret in memory, read only through `reveal()`, `withRevealed()` or `revealInto()` |
| `TomShamir` / `TomRecoveryShare` | A key split into recovery shares with check codes, and restored |
| `TomAesKeyWrap` / `TomRsaAesKeyWrap` | Key wrap (RFC 3394, RFC 5649, `CKM_RSA_AES_KEY_WRAP`) |
| `TomKeyFiles` | Passphrase-protected PKCS #8 and PKCS #12 files opened in memory |
| `TomDerElement` | A strict DER reader |
| `TomEcdsa` / `TomEcPublicKey` | ECDSA verification over P-256 and P-384, DER and `r ‖ s` signatures |
| `TomX509Certificate` / `TomX509Chain` | X.509 certificates read, their signatures and a path to trusted certificates checked |
| `TomX509Crl` | X.509 revocation lists read, their signatures checked, a certificate looked up |
| `TomRsaPssParameters` / `tomVerifyRsaPss` | RSASSA-PSS parameters read from an AlgorithmIdentifier, a signature verified |

The JWT layer and the protected value are the parts that reach into
`tom_basics` (for `TomBaseException` and `tomLog`, and for `tomSha256Hex`); the password and RSA layers depend only on
`pointycastle` and `asn1lib`.

`secure_bytes.dart` is the one internal edge in the diagram above: both
`TomPasswordHasher.generateSalt` and `RsaKeyHelper.getSecureRandom` route
through it rather than calling `Random.secure()` themselves. One implementation
means a bound cannot go stale in a copy that nobody is reading.

---

## Security notes

This package provides correct primitives. Using them safely is on you — these
are the caveats that matter most:

- **Install your own keys.** The development keys (`TomDevelopmentKeys`,
  generated per machine into `~/.tom/dev_keys/`) exist so a development server
  runs without configuration; they are a fallback nobody chose, and tom_crypto
  refuses them outside development mode and development/test runtimes.
  Install your own configuration as `defaultSignConfiguration` before issuing
  real tokens.
  Never set `TOM_DEV_MODE` on a production host; under a `TomRuntime`
  environment that is neither a development nor a test one it is ignored, with
  a warning.
- **Store the hash *and* the spec together.** `verifyPassword` cannot work
  without the spec that produced the hash. Tune cost factors
  (`globalSettingDefaultHashSpec`) on production hardware; the defaults target
  development convenience, not a hostile attacker.
- **Don't log token contents in production.** `TomClientJwtToken.toString()`
  includes the full payload and decrypted secrets by default. Set
  `TomClientJwtToken.globalSettingShowContentInToString = false` in production.
- **Public claims are not secret.** Anything in `publicData` is base64 — readable
  by anyone holding the token. Only `encryptedData` is confidential, and only
  while the RSA private key stays private.
- **Use RSA for small payloads.** Encrypt bulk data with a `TomAead` and
  wrap only the symmetric key with RSA. Keys are generated at 2048 bits with
  public exponent 65537 — the industry-standard minimum.
- **Never reuse a nonce under one key.** A repeated nonce breaks an AEAD's
  confidentiality and lets its tags be forged. Let `seal` choose one, or use
  XChaCha20-Poly1305 when nonces are random and messages many.
- **Keep shares apart.** Any threshold of a key's recovery shares restore it;
  give each share to another person and keep the key's fingerprint
  (`TomProtectedValue.digest`) to check a restore with `expectedDigest`.
- **Verify, then trust.** `rsaVerify` returns `false` (it does not throw) on a
  modified signature; always check the boolean before acting on signed data.

---

## Ecosystem

`tom_crypto` is one of the foundational packages under
[`tom_ai/basics/`](../). It pairs naturally with:

- **[tom_basics](../tom_basics/)** — exceptions (`TomBaseException`) and logging
  (`tomLog`) used by the JWT layer (direct dependency).
- **[tom_basics_network](../tom_basics_network/)** — HTTP/transport helpers that
  carry the JWTs this package issues.

All `tom_ai/basics/` packages share a single repository,
[`tom_basics`](https://github.com/al-the-bear/tom_basics).

---

## Attribution

The RSA key generation and PEM parsing in `rsa_tools.dart` are adapted from the
public example at
[flutter_rsa_generator_example](https://github.com/Vanethos/flutter_rsa_generator_example/);
those portions retain their original licensing. The remainder of the package is
BSD-3-Clause as in [LICENSE](LICENSE).

---

## Further documentation

- [`doc/crypto.md`](doc/crypto.md) — the module guide, with examples for each area.
- [`example/tom_crypto_example.dart`](example/tom_crypto_example.dart) — a runnable, offline tour of the package.
- [LICENSE](LICENSE) — BSD-3-Clause licence text.
- Source library docs — every public type and function in `lib/src/` carries
  dartdoc comments with usage examples.
- [`pointycastle`](https://pub.dev/packages/pointycastle),
  [`asn1lib`](https://pub.dev/packages/asn1lib),
  [`dart_jsonwebtoken`](https://pub.dev/packages/dart_jsonwebtoken) — the
  underlying cryptographic libraries.

---

## Status

Stable (`1.20.0`). Public API covers password hashing, JWT issuance/parsing, RSA
encryption/signatures, RSA key management, X.509 certificates and ECDSA
verification, and secure random bytes.
`dart analyze` is clean. A
runnable, article-grade project lives in the
[`tom_crypto_sample`](../tom_basics_samples/tom_crypto_sample/).
