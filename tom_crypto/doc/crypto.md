# TomBase Crypto Module

Comprehensive cryptographic utilities for secure authentication and data protection.

## Table of Contents

- [Overview](#overview)
- [Quick Start](#quick-start)
- [Core Components](#core-components)
  - [JWT Tokens](#jwt-tokens)
  - [Password Hashing](#password-hashing)
  - [RSA Encryption](#rsa-encryption)
  - [RSA Key Management](#rsa-key-management)
  - [Signatures by Algorithm Name](#signatures-by-algorithm-name)
  - [Merkle Trees and Signed Tree Heads](#merkle-trees-and-signed-tree-heads)
  - [Authenticated Encryption and Key Derivation](#authenticated-encryption-and-key-derivation)
  - [Key Words](#key-words)
  - [Recovery Shares, Key Wrap and Key Files](#recovery-shares-key-wrap-and-key-files)
  - [Certificates and ECDSA](#certificates-and-ecdsa)
  - [RSA-PSS and Revocation Lists](#rsa-pss-and-revocation-lists)
- [Usage Examples](#usage-examples)
- [Best Practices](#best-practices)
- [Error Handling](#error-handling)
- [Module Structure](#module-structure)
- [Dependencies](#dependencies)

---

## Overview

The crypto module provides a complete set of cryptographic primitives for building secure applications:

| Component | Purpose | Key Features |
| --- | --- | --- |
| `jwt_token.dart` | Token-based authentication | HMAC/RSA signing, encrypted payloads |
| `password_hashing.dart` | Secure password storage | Argon2 algorithm, configurable parameters |
| `rsa_encryption.dart` | Asymmetric encryption | OAEP padding, digital signatures |
| `rsa_tools.dart` | RSA key management | Key generation, PEM parsing/encoding |
| `aead.dart`, `poly1305.dart` | Symmetric authenticated encryption | AES-256-GCM, ChaCha20-Poly1305, XChaCha20-Poly1305, fast Poly1305 |
| `hkdf.dart`, `constant_time.dart` | Key derivation, comparing secrets | HKDF-SHA-256/512, constant-time equality |

---

## Quick Start

### Hash a Password

```dart
import 'package:tom_core/tom_core.dart';

// Hash a new password
final (hash, spec) = TomPasswordHasher.hashPassword('userPassword123');

// Store both hash and spec in your database
await db.saveUser(passwordHash: hash, hashSpec: spec);

// Later, verify the password
if (TomPasswordHasher.verifyPassword('userPassword123', hash, spec)) {
  print('Login successful!');
}
```

### Create a JWT Token

```dart
import 'package:tom_core/tom_core.dart';

// Server: Create a token
final token = TomServerJwtToken(
  {'userId': '123', 'role': 'admin'},
  encryptedData: {'permissions': ['read', 'write', 'delete']},
  expiresIn: Duration(hours: 24),
);
final jwtString = token.getJWT('my-auth-server');

// Client: Parse the token
final clientToken = TomClientJwtToken(jwtString);
print('User ID: ${clientToken.payload?['userId']}');
print('Permissions: ${clientToken.secretData?['permissions']}');
```

### Encrypt Data with RSA

```dart
import 'package:tom_core/tom_core.dart';
import 'dart:convert';

// Encrypt
final plaintext = utf8.encode('Secret message');
final encrypted = rsaEncrypt(publicKey, Uint8List.fromList(plaintext));

// Decrypt
final decrypted = rsaDecrypt(privateKey, encrypted);
final message = utf8.decode(decrypted);
```

---

## Core Components

### JWT Tokens

JWT (JSON Web Token) support for stateless authentication.

#### TomJwtConfiguration

Holds cryptographic keys and algorithms for JWT operations.

```dart
// Your configuration, installed as the default
TomJwtConfiguration.defaultSignConfiguration = TomJwtConfiguration(
  SecretKey(productionSecret),
  JWTAlgorithm.HS256,
  productionPrivateKey,
  productionPublicKey,
);

// This user's development keys, generated into ~/.tom/dev_keys on first use
TomDevMode.enabled = true; // or TOM_DEV_MODE=TRUE, or a dev/test TomRuntime
TomJwtConfiguration.developmentConfiguration;
```

| Member | Description |
| --- | --- |
| `defaultSignConfiguration` | The installed configuration; before one is installed, the development configuration in development mode or a development/test runtime, else it throws `jwt_token.error.not_configured` |
| `installedSignConfiguration` | The installed configuration or null, without the fallback; assigning null removes it |
| `developmentConfiguration` | This user's development keys (HS256, `TomDevelopmentKeys.current`) |
| `isDevelopmentKey(key)` | Whether a key is one of them, however wrapped or re-parsed; false where none were generated |
| `isDummy` | Whether the configuration holds a development key |
| `sampleConfiguration`, `sampleHmacKey`, `sampleRsaPrivateKey`, `sampleRsaPublicKey`, `isSampleKey`, `hmacKey`, `rsaPrivKey`, `rsaPubKey` (deprecated) | The names of the committed sample keys, which are gone; each answers the development keys, for published packages that still use the names |
| `keyId` | Written as the `kid` header |

Signing, encrypting or decrypting with a configuration that holds a
development key throws `jwt_token.error.development_keys` outside development
mode (`TomDevMode`, `TOM_DEV_MODE=TRUE`) and outside a development or test
`TomRuntime` environment; inside them it logs one warning per operation.
`TOM_DEV_MODE` is ignored under a `TomRuntime` environment that is neither a
development nor a test one; only `TomDevMode.enabled = true` set in code
permits the development keys there.

**`TomDevelopmentKeys`** — the development keys of this user and machine. No
key is committed to tom_crypto:

| Member | Description |
| --- | --- |
| `current` | The keys, read from `jwt_keys.json` in `directory` or generated into it on first use (an HS256 secret of 32 random bytes and a 2048-bit RSA pair); throws `TomDevelopmentKeysException` (`development_keys.unavailable`, `development_keys.unreadable`) |
| `existing` | The keys when generated already, else null; never generates |
| `isDevelopmentKey(key)` | Whether a key is one of `existing`'s |
| `directory`, `globalSettingDirectory` | `~/.tom/dev_keys/` (`%USERPROFILE%\.tom\dev_keys\` on Windows), or the folder set instead; null without a home directory or on the web |
| `readOrCreate(name, create)` | Reads `name` in the folder, or writes what `create` makes, owner-only — the store tom_core_server keeps its development TLS pair in |
| `reset()` | Forgets the keys read in this process |

The folder is made owner-only (700) with a `.gitignore` ignoring everything;
each file is written owner-only (600) under a lock file, so two processes
starting at once end up with one set. A file this version does not read is
refused, never replaced: delete it to generate a new set.

**Supported Algorithms:**

- HMAC: HS256, HS384, HS512
- RSA: RS256, RS384, RS512, PS256, PS384, PS512

#### TomServerJwtToken

Creates signed JWT tokens on the server.

```dart
final token = TomServerJwtToken(
  {'userId': '123'},              // Public claims
  encryptedData: {'secret': 'x'}, // RSA-encrypted claims
  expiresIn: Duration(hours: 2),  // Token lifetime
  notBefore: Duration(seconds: 0), // Validity delay
);

final jwt = token.getJWT('issuer-name');
```

#### TomClientJwtToken

Parses and decrypts JWT tokens on the client.

```dart
final token = TomClientJwtToken(jwtString);

// Access token properties
print(token.issuer);      // iss claim
print(token.subject);     // sub claim
print(token.payload);     // All public claims
print(token.secretData);  // Decrypted private claims
```

---

### Password Hashing

Secure password hashing using the Argon2 algorithm.

#### Why Argon2?

- **Winner** of the Password Hashing Competition (2015)
- **Memory-hard**: Resists GPU/ASIC attacks
- **Configurable**: Tune for your security/performance needs

#### Hash Format

Passwords are stored in a dual-value format:

```text
hash = "salt$hash"      // e.g., "a1b2c3$d4e5f6..."
spec = "Argon2;2id,13,2,65536,1,32;utf8-nfkc"
```

The specification allows future algorithm changes without breaking existing
hashes: `TomPasswordHasher.needsRehash(spec)` is true for every specification
but the current default, and `TomPasswordHasher.verifyAndRehash` verifies and
returns the replacement hash to store, at sign-in.

Hashes are compared in constant time.

#### Configuration

Default parameters (adjustable via static fields):

```dart
TomPasswordHasher.globalSettingDefaultSaltLength = 16;  // 128-bit salt
TomPasswordHasher.globalSettingDefaultHashSpec =
    "Argon2;2id,13,2,65536,1,32;utf8-nfkc";
```

Specification format:
`Argon2;variant,version,iterations,memoryKB,lanes,keyLength;encoding`

| Parameter | Default | Description |
| --- | --- | --- |
| variant | 2id | Argon2id (RFC 9106's recommendation for passwords) |
| version | 13 | Version 1.3 |
| iterations | 2 | Time cost |
| memory | 65536 | 64 MiB memory |
| lanes | 1 | Parallelism — a native engine computes one lane only |
| keyLength | 32 | Output size in bytes |
| encoding | utf8-nfkc | The password as the UTF-8 bytes of its Unicode NFKC form |

A specification without the encoding segment was written by tom_crypto 1.6 or
earlier, which hashed the low 8 bits of each UTF-16 code unit, so passwords
differing only in characters above U+00FF collided. Such hashes still verify
under that encoding, and `needsRehash` reports them for replacement.

An option after the encoding, `pepper=<version>`, records the version of the
pepper key the hash was made with (`TomPasswordPeppers`): the password bytes
are replaced by HMAC-SHA256 under that key before Argon2. Rotating the key
keeps old hashes verifying under their own version and rehashes them under the
current one at the next sign-in.

#### Native computation

`TomPasswordHasher.globalSettingArgon2Engine` (`TomArgon2Engine`) and
`TomJws.globalSettingSigner` (`TomJwsSigner`) are the seams a native
implementation fills — package `tom_core_native_crypto` installs libsodium's
Argon2id and BoringSSL's RS256/ES256 through them. Whatever an engine or signer
declines is computed in Dart, with the same result.

---

### RSA Encryption

Asymmetric encryption for data confidentiality and digital signatures.

#### Encryption/Decryption

Uses OAEP (Optimal Asymmetric Encryption Padding) for security:

```dart
// Encrypt with public key
final encrypted = rsaEncrypt(publicKey, plaintextBytes);

// Decrypt with private key
final decrypted = rsaDecrypt(privateKey, encrypted);
```

#### Digital Signatures

Uses SHA-256 for hashing before signing:

```dart
// Sign with private key
final signature = rsaSign(privateKey, dataBytes);

// Verify with public key
final isValid = rsaVerify(publicKey, dataBytes, signature);
```

---

### RSA Key Management

Comprehensive RSA key handling via `RsaKeyHelper`.

#### Key Generation

```dart
// Generate a secure random source
final random = RsaKeyHelper.getSecureRandom();

// Generate 2048-bit key pair
final keyPair = await RsaKeyHelper.computeRSAKeyPair(random);
final publicKey = keyPair.publicKey as RSAPublicKey;
final privateKey = keyPair.privateKey as RSAPrivateKey;
```

#### PEM Parsing

Supports PKCS#1 and PKCS#8 formats:

```dart
final publicKey = RsaKeyHelper.parsePublicKeyFromPem('''
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A...
-----END PUBLIC KEY-----
''');

final privateKey = RsaKeyHelper.parsePrivateKeyFromPem('''
-----BEGIN PRIVATE KEY-----
MIIEvQIBADANBgkqhkiG9w0BAQEFAASC...
-----END PRIVATE KEY-----
''');
```

#### A Private Key's Public Half

`RsaKeyHelper.publicExponentOf(privateKey)` and `publicKeyOf(privateKey)`
compute the public exponent as `d⁻¹ mod lcm(p−1, q−1)`. Use them instead of
pointycastle's `RSAPrivateKey.publicExponent`, which inverts `d` modulo
(p−1)(q−1): for a key whose private exponent was reduced modulo λ(n), as
OpenSSL 3 writes them, it answers a wrong exponent about every second time, and
a public key built from it verifies nothing.

```dart
final publicKey = RsaKeyHelper.publicKeyOf(privateKey); // e = 65537
```

#### PEM Encoding

```dart
final pkcs1Private = RsaKeyHelper.encodePrivateKeyToPemPKCS1(privateKey); // RSA PRIVATE KEY
final pkcs8Private = RsaKeyHelper.encodePrivateKeyToPemPKCS8(privateKey); // PRIVATE KEY
final spkiPublic = RsaKeyHelper.encodePublicKeyToPemSpki(publicKey);      // PUBLIC KEY
final pkcs1Public = RsaKeyHelper.encodePublicKeyToPemPKCS1(publicKey);    // RSA PUBLIC KEY
```

Each encoder writes the structure its PEM label names, in 64-character lines,
so OpenSSL and BoringSSL read the result (a TLS `SecurityContext` takes either
private form). For a key to hand to another tool or service, prefer PKCS #8
and SPKI, the forms `openssl genpkey` and `openssl pkey -pubout` write.

---

### Signatures by Algorithm Name

`TomSignatures` is a registry of `TomSignatureAlgorithm`s by name, each
verifying a raw signature over a message with a raw public key
(`Future<bool> verify(publicKey, message, signature)`). Malformed input is an
invalid signature, never an error, and an unregistered name verifies nothing.

| Name | Constant | Provided by |
| --- | --- | --- |
| `ed25519` | `TomSignatures.ed25519` | built in: `TomEd25519Signature`, pure Dart (RFC 8032), also `generateSeed`, `publicKeyOf`, `sign` |
| `ml-dsa-65` | `TomSignatures.mlDsa65` | package `tom_core_pqc` |
| `ml-dsa-65-ed25519` | `TomSignatures.mlDsa65Ed25519` | package `tom_core_pqc`; both halves must verify |

`TomSignatures.register` adds or replaces an algorithm, `lookup` and `names`
read the registry, `reset` leaves the built-in ones (test support).

A `TomSigner` is the private side: `algorithm`, `publicKey` and
`Future<Uint8List> sign(message)`, producing what the registry verifies under
the same name. `TomEd25519Signer` (over a 32-byte seed, or `generate()`) is
built in; package `tom_core_pqc` adds `TomMlDsa65Signer` and
`TomMlDsa65Ed25519Signer`.

---

### Merkle Trees and Signed Tree Heads

`TomMerkleTree` is the append-only Merkle tree of RFC 9162 (Certificate
Transparency 2.0, section 2.1): a leaf hashes as SHA-256(0x00 || data), an
inner node as SHA-256(0x01 || left || right), the empty tree as SHA-256 of
nothing.

| Member | Does |
| --- | --- |
| `append(data)` / `appendLeafHash(hash)` | Adds a leaf; answers its index |
| `size`, `leafHashAt(index)` | The leaves held |
| `rootHash([treeSize])` | The root of the first `treeSize` leaves (default all) |
| `inclusionProof(index, [treeSize])` | The audit path of a leaf (RFC 9162 2.1.3.1) |
| `consistencyProof(first, [second])` | The proof that the tree of `first` leaves is a prefix of the tree of `second` (2.1.4.1) |
| `verifyInclusion(...)` / `verifyConsistency(...)` (static) | The client's checks (2.1.3.2, 2.1.4.2): they need only the proof and the roots |
| `leafHash`, `nodeHash`, `emptyRootHash`, `rootOf` (static) | The hashing rules; roots and proofs are compared with `tomConstantTimeBytesEquals` |

Roots and proofs are answered for every size the tree has reached, so a head
signed at size 5 stays provable after the tree grew; complete subtrees are
hashed once and kept.

A `TomTreeHead` is a log's claim about itself — `logId`, `treeSize`,
`rootHash`, `timestamp` — and a `TomSignedTreeHead` that claim signed under a
`keyId`. The signature covers `signedPayload`, canonical JSON of the head and
the key id under the label `tom-tree-head-v1`. `TomSignedTreeHead.sign` takes
any function answering a base64 signature of a payload (an audit anchor signer
is one); `signWith` takes a `TomSigner`; `verifyWith(algorithm, publicKey)`
checks one through `TomSignatures`.

`TomTreeHeadBook` is what a client keeps of the heads it verified, per log —
split-view detection. `take(sth, verifySignature:, consistencyProof:)` checks
the signature, proves the head consistent with the largest one held (asking the
log for the proof) and keeps the larger: `first`, `extended`, `unchanged` or
`older` (`TomTreeHeadCheck`). A head that contradicts what was verified throws
`TomSplitViewException` and is kept in `splitViews`: `badSignature`,
`forkedRoot` (another root at a size already verified) or `inconsistent` (the
log was rewritten, or shows this client another history).
`includes(logId, leafHash:, index:, proof:)` checks a leaf against the largest
verified head. The book is plain JSON (`toJson`, `fromJson`).

```dart
final tree = TomMerkleTree();
for (final record in records) {
  tree.append(utf8.encode(record));
}
final signer = TomEd25519Signer.generate();
final sth = await TomSignedTreeHead.signWith(
  TomTreeHead.of(tree, logId: 'audit', timestamp: DateTime.now()),
  signer,
  keyId: 'log-key-1',
);

final book = TomTreeHeadBook();
await book.take(
  sth,
  verifySignature: (s) => s.verifyWith(TomSignatures.ed25519, signer.publicKey),
  consistencyProof: (first, second) async => tree.consistencyProof(first, second),
);
book.includes(
  'audit',
  leafHash: tree.leafHashAt(3),
  index: 3,
  proof: tree.inclusionProof(3),
); // true
```

### Authenticated Encryption and Key Derivation

`TomAead` is an AEAD: `seal(key, plaintext, {nonce, aad})` answers a
`TomAeadBox` — the `nonce`, the `ciphertext` (as long as the plaintext) and the
detached `tag` — and `open(key, ciphertext, nonce:, tag:, aad:)` (or
`openBox`) answers the plaintext only when the tag matches the key, nonce,
ciphertext and associated data. `sealCombined` / `openCombined` use one byte
string, nonce ‖ ciphertext ‖ tag. Every call is synchronous.

| Algorithm | Constant | Nonce | Standard |
| --- | --- | --- | --- |
| AES-256-GCM | `TomAead.aes256Gcm` (`TomAes256Gcm`) | 12 bytes | NIST SP 800-38D |
| ChaCha20-Poly1305 | `TomAead.chaCha20Poly1305` (`TomChaCha20Poly1305`) | 12 bytes | RFC 8439 2.8 |
| XChaCha20-Poly1305 | `TomAead.xChaCha20Poly1305` (`TomXChaCha20Poly1305`) | 24 bytes | draft-irtf-cfrg-xchacha |

Keys are 32 bytes and tags 16. A nonce is chosen by `newNonce()` (a secure
random source) when `seal` is given none, and must never repeat under one key.
A key or nonce of the wrong length is an `ArgumentError`; a refused box is a
`TomAeadException`: `crypto.aead.authentication_failed` (a tag that does not
match, a truncated tag) or `crypto.aead.malformed` (a combined box shorter
than a nonce and a tag).

AES-GCM and the ChaCha20 / XChaCha20 key streams are package:cryptography's
pure Dart ciphers. The ChaCha tags are `TomPoly1305`'s: RFC 8439's Poly1305
with five 26-bit limbs in 64-bit integers, byte for byte the package's output
and about 20 times faster (16 MiB: 23 ms against 452 ms on an M-series Mac,
JIT; a whole XChaCha20-Poly1305 seal 133 ms against 615 ms).
`TomPoly1305.compute(key, parts)` and `TomPoly1305.aeadTag(key, aad,
ciphertext)` are public for constructions of their own.

`TomHkdf.sha256` and `TomHkdf.sha512` are RFC 5869's HKDF: `extract(ikm,
{salt})` (an empty salt is zeros), `expand(prk, {info, length})` (at most
255 hash lengths) and `derive`, both steps.

`tomConstantTimeBytesEquals(a, b)` compares two byte lists in time that depends on
their length only — for tags, tokens and hashes; the Merkle tree compares its
roots with it.

```dart
final key = TomHkdf.sha256.derive(secret, salt: salt, info: info, length: 32);
final box = TomAead.aes256Gcm.seal(key, plaintext, aad: recordId);
final again = TomAead.aes256Gcm.openBox(key, box, aad: recordId);
```

### Key Words

People compare a public key by its fingerprint read as words:
`tomKeyWords(publicKey)` takes the first eight bytes of the key's SHA-256 and
says each as a word of `tomIdentityWords`, a fixed list of 256 short words.
`tomKeyNamedBy(given, publicKey)` checks what someone typed or read out: the
words in any case, separated by hyphens or spaces, or the whole fingerprint
in hex.

```dart
final words = tomKeyWords(publicKey); // e.g. 'acorn-...-path'
final same = tomKeyNamedBy('ACORN ... PATH', publicKey);
```

The list is part of every format that uses it, so a word never changes its
place.

### Recovery Shares, Key Wrap and Key Files

**Recovery shares.** `TomShamir.split(key)` splits a key held as a
`TomProtectedValue` into five shares (`shares:`), any three of which
(`threshold:`) restore it with `TomShamir.combine`; fewer reveal nothing about
it. The arithmetic is Shamir's secret sharing over GF(2^8) with the AES
polynomial, in constant time: no table indexed by a secret byte and no branch
on one. A share is written as text,
`tomshare1-<threshold>-<total>-<index>-<set id>-<value>` (the set id in hex,
the value in base32), with a check code of four identity words: the first
four bytes of the SHA-256 of that text, read as `tomKeyWords` reads a key.
`TomRecoveryShare.parse(text, checkCode: words)` refuses a share whose words do
not match (`crypto.shamir.check_code_mismatch`), so a mistyped share is found
before it restores a wrong key; `combine(shares, expectedDigest: digest)`
checks the result against the key's fingerprint (`crypto.shamir.wrong_secret`).

| Key | Raised when |
| --- | --- |
| `crypto.shamir.invalid_parameters` | A threshold below 2 or above the shares, more than 255 shares, or no secret |
| `crypto.shamir.malformed` | Text that is no share |
| `crypto.shamir.check_code_mismatch` | The check code does not match the share |
| `crypto.shamir.too_few_shares` | Fewer shares than the threshold |
| `crypto.shamir.mixed_sets` | Shares of different splits |
| `crypto.shamir.duplicate_share` | A share given twice |
| `crypto.shamir.wrong_secret` | The shares restore another secret than the expected one |

**Key wrap.** `TomAesKeyWrap` wraps a key under an AES key: RFC 3394
(`wrap`, `unwrap`) and RFC 5649 with padding (`wrapWithPadding`,
`unwrapWithPadding`); a changed or foreign wrap is refused with
`crypto.key_wrap.integrity`. `TomRsaAesKeyWrap` is PKCS #11's
`CKM_RSA_AES_KEY_WRAP`: a fresh AES-256 key wrapped with RSA-OAEP (SHA-256 or
SHA-1) for the recipient's public key, then the key material wrapped with
AES-KWP under it — the form AWS KMS (`RSA_AES_KEY_WRAP_SHA_256`), Google Cloud
KMS (`RSA_OAEP_3072_SHA256_AES_256`), Vault Transit's import and Azure Key
Vault's BYOK take a key in.

```dart
final wrapped = key.withRevealed(
  (bytes) => TomRsaAesKeyWrap.wrap(importPublicKey, bytes),
);
```

**Key files.** `TomKeyFiles.open(file, passphrase)` opens a
passphrase-protected key in memory and answers its PKCS #8 `PrivateKeyInfo`
as a `TomProtectedValue`: encrypted PKCS #8 in PEM or DER (PBES2 with PBKDF2
over HMAC-SHA-1, -224, -256, -384 or -512 and AES-128/192/256-CBC or
DES-EDE3-CBC; the PKCS #12 PBE schemes with 3DES or RC2) and PKCS #12 files
(their MAC checked first; one private key). The passphrase is revealed once
and disposed when the call returns, whether it opened the file or not; the
decryption buffers are zeroed. scrypt is not supported.

**An uploaded key of either kind.** `TomKeyFiles.openKey(file, [passphrase])`
opens whatever key an upload holds and says which kind it is
(`TomOpenedKey.kind`):

- **Private keys:** a PKCS #12 file's one private key, or an encrypted
  PKCS #8 key (both need the passphrase). `TomKeyFileKind.privateKey`, the
  PKCS #8 `PrivateKeyInfo`.
- **Secret keys** (`TomKeyFileKind.secretKey`, the raw key bytes):
  - a PKCS #12 file's one secret key: a `secretBag` around a shrouded or plain
    key bag holding `SEQUENCE { INTEGER 0, AlgorithmIdentifier, OCTET STRING
    key }`, as Java's PKCS #12 keystore (`keytool -genseckey`) writes it;
  - a JSON Web Key `{"kty": "oct", "k": ...}`;
  - 16, 24 or 32 raw bytes.

A PKCS #12 file holding a secret key and a private key is two keys
(`several_keys`); `open` and `openPkcs12` still answer private keys only.

| Key | Raised when |
| --- | --- |
| `crypto.key_file.malformed` | No encrypted PKCS #8 key or PKCS #12 file, or an iteration count outside 1 to 10,000,000 |
| `crypto.key_file.not_encrypted` | A plain PKCS #8 key |
| `crypto.key_file.unsupported_algorithm` | An algorithm outside the supported set |
| `crypto.key_file.wrong_passphrase` | The passphrase does not open the file |
| `crypto.key_file.no_key` / `several_keys` | A PKCS #12 file without a private key, or with more than one (`openKey`: without a key, or with more than one key of either kind) |
| `crypto.key_file.passphrase_required` | `openKey` of an encrypted PKCS #8 key or a PKCS #12 file without a passphrase |
| `crypto.key_file.unsupported_key` | `openKey` of a JSON Web Key that is no `oct` key with its `k` |

### Certificates and ECDSA

`TomX509Certificate` reads an X.509 certificate (RFC 5280) through a strict
DER reader, `TomDerElement`: an encoding DER does not allow, or bytes after
the certificate, are refused (`TomX509Exception`, `x509.malformed`), and the
signature algorithm outside the signed part must equal the one inside it.

```dart
final leaf = TomX509Certificate.fromPem(pem);
leaf.subject.commonName;          // 'letsencrypt.org'
leaf.subjectAltNames;             // [dns:letsencrypt.org, ...]
leaf.publicKey.ecPublicKey;       // a TomEcPublicKey on P-256, or null
leaf.extension('1.3.6.1.4.1.57264.1.8')?.value; // any extension by OID

final path = TomX509Chain.verify(
  leaf: leaf,
  intermediates: TomX509Certificate.allFromPem(chainPem),
  trusted: [root],
  at: DateTime.now().toUtc(),
);
```

`isSignedBy(issuer)` checks ECDSA (P-256 and P-384, SHA-256/384/512), RSA
PKCS #1 v1.5 (SHA-256/384/512) and RSASSA-PSS signatures
([RSA-PSS and Revocation Lists](#rsa-pss-and-revocation-lists)); another
algorithm — SHA-1 in any of them, another curve — throws
`x509.unsupported_algorithm`, and a key of the other type answers false. `TomX509Chain.verify` returns the path leaf first and the
trusted certificate last. It checks every certificate's validity at `at`, each
signature, that the issuer name matches, that every issuer below the anchor is
a CA allowed to sign certificates within its path length, and that no
certificate carries a critical extension it does not process; it fails with
`x509.chain.untrusted`, `not_valid_at`, `not_ca` or `critical_extension`. A
trusted certificate is an anchor as it is (its validity is checked, its own
signature is not). Revocation (a `TomX509Crl` per issuer, below), name
constraints and policies are not checked; a caller that needs a purpose reads
`extendedKeyUsage` from the leaf.

`TomEcdsa` verifies ECDSA signatures on their own: `verifyDer` takes the DER
`Ecdsa-Sig-Value` X.509 and WebAuthn carry, `verifyRaw` the `r ‖ s` form of
JOSE (ES256, ES384). Both answer false for any signature that does not hold,
malformed ones included. A `TomEcPublicKey` is made only from a point on its
curve (`fromCoordinates`, or `fromPoint` with a SEC 1 encoding), so an
invalid-curve key cannot reach the verifier. The verifier passes every vector
of Project Wycheproof's ECDSA P-256 and P-384 suites.

| Key | When |
| --- | --- |
| `der.malformed` | `TomDerException`: bytes that are not the strict DER expected |
| `ecdsa.invalid_point` | `TomDerException`: an EC point not on its curve, or of the wrong length |
| `x509.malformed` | `TomX509Exception`: not a certificate, revocation list, extension or RSASSA-PSS parameters this reader understands |
| `x509.unsupported_algorithm` | a signature algorithm, curve or RSASSA-PSS parameter (SHA-1, another mask, a trailer other than 1) `isSignedBy` does not check |
| `x509.chain.untrusted` | no path to a trusted certificate |
| `x509.chain.not_valid_at` | a certificate of the path not valid at the time checked |
| `x509.chain.not_ca` | an issuer that may not issue certificates, or its path length exceeded |
| `x509.chain.critical_extension` | a critical extension the check does not process |

### RSA-PSS and Revocation Lists

An RSASSA-PSS signature (`id-RSASSA-PSS`, `TomX509Oid.rsassaPss`) carries its
parameters in the AlgorithmIdentifier: the hash, MGF1's hash and the salt
length. A certificate and a revocation list keep them as
`signatureAlgorithmParameters` (DER), and `isSignedBy` reads them with
`TomRsaPssParameters.fromDer`. SHA-224, SHA-256, SHA-384 and SHA-512 are
offered, as the hash and as MGF1's, in any pair; SHA-1 is not — neither when
named nor as RFC 4055's default of fields left out (so parameters naming no
hash at all are refused too) — and throws `x509.unsupported_algorithm` with the
role and the hash in its parameters, as does a mask other than MGF1 or a
trailer field other than 1. The key may be an `rsaEncryption` key or one
restricted to RSA-PSS (`id-RSASSA-PSS`, `publicKey.isRsaPss`), which checks no
PKCS #1 v1.5 signature. AMD's SEV-SNP chain is signed so: the ARK and the ASK
with RSA 4096, SHA-384, MGF1 SHA-384 and a 48-byte salt, the ASK signing the
processor's VCEK.

```dart
final ark = ...; final ask = ...; // AMD's cert_chain: ASK, then ARK
final vcek = TomX509Certificate.fromDer(vcekDer);
TomRsaPssParameters.fromDer(vcek.signatureAlgorithmParameters);
// RSASSA-PSS(sha384, MGF1 sha384, salt 48)
TomX509Chain.verify(leaf: vcek, intermediates: [ask], trusted: [ark], at: now);
```

`tomVerifyRsaPss(key, message, signature, parameters)` verifies one on its own
(RFC 8017 § 8.1.2: the signature exactly as long as the modulus, then
EMSA-PSS-VERIFY); it answers false for any signature that does not hold and
passes every vector of Project Wycheproof's RSA-PSS suites it is run against
(2048 to 4096 bits, every hash pair, salts 0 to 64).

`TomX509Crl` reads a certificate revocation list (RFC 5280 § 5, version 1 or
2) as strictly as a certificate, from DER or an `X509 CRL` PEM block: its
`issuer`, `thisUpdate`, `nextUpdate` (null when it names none), the `revoked`
entries — each a `TomX509RevokedCertificate` with its serial number,
revocation date, entry extensions and `reasonCode` — its extensions and
`crlNumber`.

```dart
final crl = TomX509Crl.fromDer(crlDer);
crl.isSignedBy(ark);            // the issuer's signature, any algorithm above
crl.isCurrentAt(now);           // thisUpdate <= now <= nextUpdate
crl.revokes(certificate);       // its issuer's certificate, by serial number
crl.revocationOf(certificate);  // the entry: date, reason; or null
```

`isSignedBy` checks the signature only; that the issuer certificate's subject
is the list's `issuer` is the caller's to check, as a chain links names.
`revokes` answers true only for a certificate whose issuer name is the list's
and whose serial number it lists. The list's extensions are read, not
processed: a delta list, an issuing distribution point or an indirect list is
the caller's to judge.

---

## Usage Examples

### Complete Authentication Flow

```dart
// 1. User Registration
Future<void> registerUser(String email, String password) async {
  final (hash, spec) = TomPasswordHasher.hashPassword(password);
  await db.createUser(
    email: email,
    passwordHash: hash,
    hashSpec: spec,
  );
}

// 2. User Login
Future<String?> login(String email, String password) async {
  final user = await db.findUserByEmail(email);
  if (user == null) return null;
  
  if (!TomPasswordHasher.verifyPassword(
    password,
    user.passwordHash,
    user.hashSpec,
  )) {
    return null;
  }
  
  // Create JWT token
  final token = TomServerJwtToken(
    {'userId': user.id, 'email': user.email},
    encryptedData: {'roles': user.roles},
    expiresIn: Duration(hours: 24),
  );
  
  return token.getJWT('my-app');
}

// 3. Token Verification (Middleware)
Future<User?> authenticateRequest(String? authHeader) async {
  if (authHeader == null || !authHeader.startsWith('Bearer ')) {
    return null;
  }
  
  final token = TomClientJwtToken(authHeader.substring(7));
  final userId = token.payload?['userId'] as String?;
  
  if (userId == null) return null;
  
  return db.findUserById(userId);
}
```

### Secure Data Exchange

```dart
// Sender: Encrypt and sign
Future<Map<String, String>> sendSecureMessage(
  String message,
  RSAPublicKey recipientPublicKey,
  RSAPrivateKey senderPrivateKey,
) async {
  final messageBytes = utf8.encode(message);
  
  // Encrypt with recipient's public key
  final encrypted = rsaEncrypt(recipientPublicKey, Uint8List.fromList(messageBytes));
  
  // Sign with sender's private key
  final signature = rsaSign(senderPrivateKey, Uint8List.fromList(messageBytes));
  
  return {
    'encrypted': base64Encode(encrypted),
    'signature': base64Encode(signature),
  };
}

// Recipient: Verify and decrypt
Future<String?> receiveSecureMessage(
  Map<String, String> data,
  RSAPrivateKey recipientPrivateKey,
  RSAPublicKey senderPublicKey,
) async {
  final encrypted = base64Decode(data['encrypted']!);
  final signature = base64Decode(data['signature']!);
  
  // Decrypt with recipient's private key
  final decrypted = rsaDecrypt(recipientPrivateKey, Uint8List.fromList(encrypted));
  
  // Verify sender's signature
  if (!rsaVerify(senderPublicKey, decrypted, Uint8List.fromList(signature))) {
    return null; // Signature invalid!
  }
  
  return utf8.decode(decrypted);
}
```

---

## Best Practices

### Key Management

1. **Never hardcode production keys** - Use environment variables or secure vaults
2. **Rotate keys regularly** - Implement key rotation policies
3. **Use separate keys** for different purposes (signing vs encryption)
4. **Protect private keys** - Store with restricted permissions

```dart
// ❌ Bad: Hardcoded key
final secretKey = SecretKey('my-secret');

// ✅ Good: Environment variable
final secretKey = SecretKey(Platform.environment['JWT_SECRET']!);
```

### Password Hashing

1. **Always store the spec** alongside the hash for future algorithm changes
2. **Tune parameters** for your hardware (target 0.5-1 second hash time)
3. **Never use** MD5, SHA-1, or plain SHA-256 for passwords

```dart
// ❌ Bad: Hash without spec
db.saveUser(passwordHash: hash);

// ✅ Good: Hash with spec
db.saveUser(passwordHash: hash, hashSpec: spec);
```

### JWT Tokens

1. **Set appropriate expiration** - Shorter for sensitive operations
2. **Use encrypted payloads** for sensitive data
3. **Validate all tokens** server-side
4. **Don't store sensitive data** in unencrypted claims

```dart
// ❌ Bad: Long-lived token with sensitive data in public claims
TomServerJwtToken(
  {'userId': '123', 'creditCard': '4111...'},
  expiresIn: Duration(days: 365),
);

// ✅ Good: Short-lived token with encrypted sensitive data
TomServerJwtToken(
  {'userId': '123'},
  encryptedData: {'creditCard': '4111...'},
  expiresIn: Duration(hours: 1),
);
```

---

## Error Handling

### TomJwtTokenException

Thrown for JWT-related errors:

```dart
try {
  final token = TomClientJwtToken(invalidJwtString);
} on TomJwtTokenException catch (e) {
  print('JWT Error: ${e.defaultUserMessage}');
  print('Error Key: ${e.key}');
}
```

Common error keys:

- `jwt_token.error.decryption_failed` - Failed to decrypt encrypted payload

### Password Hashing Errors

```dart
try {
  TomPasswordHasher.buildKeyDerivator('InvalidSpec');
} catch (e) {
  print('Invalid specification: $e');
}
```

### RSA Signature Verification

Returns `false` instead of throwing for invalid signatures:

```dart
if (!rsaVerify(publicKey, data, signature)) {
  // Handle invalid signature
  throw SecurityException('Signature verification failed');
}
```

---

## Module Structure

```text
crypto/
├── crypto.md              # This documentation
├── jwt_token.dart         # JWT token handling
├── password_hashing.dart  # Argon2 password hashing
├── rsa_encryption.dart    # RSA encrypt/decrypt/sign/verify
├── rsa_tools.dart         # RSA key generation and PEM handling
├── signatures.dart        # signature algorithms by name, signers, Ed25519
├── merkle_tree.dart       # RFC 9162 Merkle tree, proofs and their verification
├── aead.dart              # AES-256-GCM, ChaCha20-Poly1305, XChaCha20-Poly1305
├── poly1305.dart          # the fast Poly1305 of the ChaCha AEADs
├── hkdf.dart              # HKDF-SHA-256 and HKDF-SHA-512
├── constant_time.dart     # constant-time comparison
├── key_words.dart         # a key's fingerprint as words
├── shamir.dart            # recovery shares (Shamir over GF(2^8)) with check codes
├── key_wrap.dart          # AES key wrap (RFC 3394 / 5649), RSA AES key wrap
├── key_files.dart         # encrypted PKCS #8 and PKCS #12 files opened in memory
├── der.dart               # a strict DER reader, PEM blocks
├── ecdsa.dart             # ECDSA verification over P-256 and P-384
├── rsa_pss.dart           # RSASSA-PSS verification and its X.509 parameters
├── x509.dart              # X.509 certificates, CRLs, signatures and chains
└── tree_head.dart         # signed tree heads, the split-view book
```

---

## Dependencies

This module depends on:

- **Little Things Module**: `TomException` for error handling
- **External**: `pointycastle` package for cryptographic operations; `cryptography` for AES-GCM and the ChaCha20 key streams
