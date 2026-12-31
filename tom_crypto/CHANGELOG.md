# Changelog

## 1.20.0

- **Added: RSASSA-PSS certificate signatures.** `isSignedBy` and
  `TomX509Chain.verify` check `id-RSASSA-PSS` signatures, the hash, MGF1 hash
  and salt length read from the AlgorithmIdentifier
  (`TomRsaPssParameters.fromDer`; SHA-224/256/384/512 in any pair). SHA-1 —
  named, or as RFC 4055's default of fields left out — a mask other than MGF1
  and a trailer other than 1 throw `x509.unsupported_algorithm`, naming what
  was found. `tomVerifyRsaPss` verifies a signature on its own and passes
  Project Wycheproof's RSA-PSS vectors. Certificates keep
  `signatureAlgorithmParameters`; `TomSubjectPublicKeyInfo.isRsaPss` names a
  key restricted to RSA-PSS, which checks no PKCS #1 v1.5 signature. AMD's
  SEV-SNP chain (RSA-PSS SHA-384, salt 48) verifies.
- **Added: `TomX509Crl`**, a certificate revocation list (RFC 5280 § 5) from
  DER or PEM: issuer, thisUpdate, nextUpdate, revoked entries
  (`TomX509RevokedCertificate`: serial, date, extensions, `reasonCode`),
  extensions and `crlNumber`; `isSignedBy(issuer)`, `isCurrentAt(time)`,
  `revokes(certificate)` and `revocationOf(certificate)`.

## 1.19.0

- **Added: `RsaKeyHelper.publicExponentOf` and `publicKeyOf`**, a private
  key's public exponent and public key computed as `d⁻¹ mod lcm(p−1, q−1)`.
  pointycastle's `RSAPrivateKey.publicExponent` inverts `d` modulo (p−1)(q−1),
  which is wrong for about every second key whose private exponent was reduced
  modulo λ(n), as OpenSSL 3 writes them: a public key built from it verifies
  none of the key's signatures, and BoringSSL refuses to sign with the pair.
- **Fixed:** `TomDevelopmentKeys` derives its public key with `publicKeyOf`.

## 1.18.0

- **Fixed: the RSA PEM encoders write what their labels name.**
  `RsaKeyHelper.encodePrivateKeyToPemPKCS1` wrote the private exponent where
  PKCS #1 has the public one and labelled the PKCS #1 structure `PRIVATE KEY`
  (PKCS #8), so only tom_crypto itself read it back; OpenSSL and BoringSSL
  refused it. It now writes a correct `RSAPrivateKey` (its public exponent
  computed from the private one, so OpenSSL's keys keep theirs) under
  `RSA PRIVATE KEY`. `encodePublicKeyToPemPKCS1` labelled a PKCS #1
  `RSAPublicKey` `PUBLIC KEY` (SPKI); it now writes `RSA PUBLIC KEY`. Every
  encoder writes 64-character lines with LF.
- **Added:** `RsaKeyHelper.encodePrivateKeyToPemPKCS8` (`PRIVATE KEY`) and
  `encodePublicKeyToPemSpki` (`PUBLIC KEY`), the forms most tools and key
  services exchange.
- **Fixed:** `parsePrivateKeyFromPem` tells PKCS #8 from PKCS #1 by the
  structure (an `AlgorithmIdentifier` second), not by the element count, so a
  PKCS #8 key with attributes reads too. Keys written by earlier versions still
  read.

## 1.17.0

- **Added: X.509 certificates and ECDSA verification, in pure Dart.**
  `TomX509Certificate` (`fromDer`, `fromPem`, `allFromPem`) reads a
  certificate — subject and issuer (`TomX509Name`), validity, serial, the
  public key (`TomSubjectPublicKeyInfo`: `ecPublicKey`, `rsaPublicKey`),
  extensions by OID, subject alternative names (`TomX509AltName`), basic
  constraints, key usage, extended key usage, its SHA-256 fingerprint — and
  checks who signed it (`isSignedBy`, `tomVerifyX509Signature`: ECDSA over
  P-256 / P-384 and RSA PKCS #1 v1.5, each with SHA-256/384/512).
  `TomX509Chain.verify` checks a path to trusted certificates at a given
  time: validity, signatures, issuer names, CA flag, key usage, path length
  and unknown critical extensions (`TomX509Exception`, `x509.*`).
- **Added:** `TomEcdsa` (`verifyDer` for a DER `Ecdsa-Sig-Value`, `verifyRaw`
  for `r ‖ s`, `parseDerSignature`, `encodeDerSignature`), `TomEcPublicKey`
  (a point checked to lie on its curve), `TomEcCurve` (P-256, P-384) and
  `TomEcdsaHash`; held to Project Wycheproof's ECDSA vectors.
- **Added:** `TomDerElement`, a strict DER reader, `TomDerTag`,
  `TomDerException` and `tomPemBlocks`.

## 1.16.0

- **Changed: no key is committed any more.** The sample JWT keys published in
  `jwt_token.dart` are gone. A development fallback now signs with the
  development keys of this user and machine, `TomDevelopmentKeys`: an HS256
  secret and a 2048-bit RSA pair generated with a secure random source at the
  first fallback and kept in `~/.tom/dev_keys/jwt_keys.json` (folder 700 with a
  `.gitignore` ignoring everything, file 600, written under a lock so two
  processes starting at once share one set). Every later process of the user
  reads that file, so two development servers of one machine agree; every
  machine has keys of its own. On the web there are none
  (`TomDevelopmentKeysException`, `development_keys.unavailable`).
- **Added:** `TomDevelopmentKeys` (`current`, `existing`, `isDevelopmentKey`,
  `readOrCreate`, `directory`, `globalSettingDirectory`, `reset`),
  `TomDevelopmentKeysException`, `TomJwtConfiguration.developmentConfiguration`
  and `isDevelopmentKey`.
- **Changed:** the refusal of a development key outside development is
  `jwt_token.error.development_keys` (was `jwt_token.error.sample_keys`).
- **Deprecated:** `sampleConfiguration`, `sampleHmacKey`,
  `sampleRsaPrivateKey`, `sampleRsaPublicKey`, `isSampleKey` and the names
  before 1.6.0 (`hmacKey`, `rsaPrivKey`, `rsaPubKey`): kept because published
  packages still use them, each answering the development keys.

## 1.15.1

- **Changed: `TOM_DEV_MODE` no longer permits the sample keys under a
  production `TomRuntime` environment.** Requires tom_basics 3.8.0, whose
  `TomDevMode.permitsDevelopmentFallbacks` ignores the variable under an
  environment that is neither a development nor a test one; only
  `TomDevMode.enabled = true` set in code permits them there. The README and
  the crypto guide say so.

## 1.15.0

- **Uploaded secret keys** (`key_files.dart`):
  - `TomKeyFiles.openKey(file, [passphrase])` opens the one key an upload
    holds and answers a `TomOpenedKey` (the key as a `TomProtectedValue`, its
    `TomKeyFileKind`).
  - Private keys are read as `open` reads them.
  - Secret keys come from a PKCS #12 `secretBag` (a shrouded or plain key bag
    around `SEQUENCE { INTEGER 0, AlgorithmIdentifier, OCTET STRING }`, as
    Java's keystore writes it), a JSON Web Key `oct`, or 16, 24 or 32 raw
    bytes.
  - New keys `crypto.key_file.passphrase_required` and
    `crypto.key_file.unsupported_key`.
  - `open` and `openPkcs12` are unchanged: private keys only.

## 1.14.1

- **The package compiles for the browser again.** 1.14.0's `TomPoly1305`
  held a 64-bit integer literal (dart2js refuses it), wrote the AEAD lengths
  with `setUint64` (dart2js throws) and computes in 64-bit limbs (not exact
  in JavaScript numbers). Compiled to JavaScript it now computes on
  package:cryptography's 13-bit-limb Poly1305 (the same tag; the empty
  message still gives `s`, RFC 8439 2.5), and the lengths are written as
  32-bit halves; the VM keeps the fast path. `test/browser_compile_test.dart`
  runs the Poly1305 and AEAD vectors in Chrome (webwork webbuild1).

## 1.14.0

- **Recovery shares:** `TomShamir` (`split`, `combine`) — Shamir's secret
  sharing over GF(2^8) in constant time — and `TomRecoveryShare`, a share as
  text (`tomshare1-...`) with a check code of four identity words; refusals
  as `TomShamirException` (`crypto.shamir.*`). Tested against vectors from an
  independent implementation (`test/fixtures/shamir/make_vectors.py`).
- **Key wrap:** `TomAesKeyWrap` (RFC 3394 and RFC 5649, tested against their
  vectors) and `TomRsaAesKeyWrap` (`CKM_RSA_AES_KEY_WRAP`, the import form of
  AWS KMS, Google Cloud KMS, Vault Transit and Azure Key Vault BYOK);
  `TomKeyWrapException` (`crypto.key_wrap.*`).
- **Key files:** `TomKeyFiles` opens encrypted PKCS #8 (PBES2 / PBKDF2 with
  HMAC-SHA-1 to -512, AES-CBC or 3DES; PKCS #12 PBE) and PKCS #12 files in
  memory, consuming the passphrase; `TomKeyFileException`
  (`crypto.key_file.*`). Tested on files LibreSSL made.

## 1.13.0

- **Key words:** `tomIdentityWords` (256 fixed words), `tomKeyWords` (a
  key's SHA-256 fingerprint read as words) and `tomKeyNamedBy` (words or the
  hex fingerprint checked against a key), moved here from `tom_secure_link`
  so a server and its clients read identity keys without the post-quantum
  package. `tom_secure_link` re-exports them.

## 1.12.0

- **Authenticated encryption**: `TomAead` with `TomAes256Gcm`,
  `TomChaCha20Poly1305` and `TomXChaCha20Poly1305` — synchronous seal and
  open, associated data, detached tags (`TomAeadBox`) or the combined form
  nonce ‖ ciphertext ‖ tag, refusals as `TomAeadException`
  (`crypto.aead.authentication_failed`, `crypto.aead.malformed`); tested
  against RFC 8439, the XChaCha draft and NIST's GCM test cases.
- **Poly1305**: `TomPoly1305`, RFC 8439's MAC with 26-bit limbs, about 20
  times faster than package:cryptography's; the ChaCha AEADs' tags.
- **HKDF**: `TomHkdf.sha256` and `TomHkdf.sha512` (`extract`, `expand`,
  `derive`), tested against RFC 5869.
- **Constant-time comparison**: `tomConstantTimeBytesEquals` (bytes; tom_core_server's
  `tomConstantTimeEquals` compares strings).
  `TomMerkleTree.equalHashes` is removed; the tree and the tree-head book use
  `tomConstantTimeBytesEquals`.
- Depends on `cryptography` ^2.9.0.

## 1.11.0

- **Signers**: `TomSigner` (`algorithm`, `publicKey`, `sign`), the private
  side of a `TomSignatureAlgorithm`, and `TomEd25519Signer`, built in. Package
  `tom_core_pqc` adds the ML-DSA-65 and composite signers.
- **Merkle trees (RFC 9162)**: `TomMerkleTree` — append, root hashes,
  inclusion and consistency proofs for every size reached — with the static
  verifiers `verifyInclusion` and `verifyConsistency`, tested against the
  Certificate Transparency reference vectors.
- **Signed tree heads**: `TomTreeHead` and `TomSignedTreeHead` (label
  `tom-tree-head-v1`, signed by any payload signer or a `TomSigner`, verified
  through `TomSignatures`).
- **Split-view detection**: `TomTreeHeadBook` keeps the heads a client
  verified per log, proves each new one consistent and raises
  `TomSplitViewException` (`badSignature`, `forkedRoot`, `inconsistent`).

## 1.10.0

- **Signatures by algorithm name**: `TomSignatures`, a registry of
  `TomSignatureAlgorithm`s verifying a raw signature over a message with a raw
  public key (`verify`, `register`, `lookup`, `names`), and
  `TomEd25519Signature`, Ed25519 in pure Dart (`generateSeed`, `publicKeyOf`,
  `sign`), built in — what a server's device-key sign-in verifies. Package
  `tom_core_pqc` registers ML-DSA-65 and the composite ML-DSA-65 + Ed25519.

## 1.9.0

- **Tokens are minted at `TomClock.current`'s time** (tom_basics 3.7.0):
  `TomServerJwtToken.getJWT` reads the moment of issue from the clock the
  framework reads, so a test installation that sets or advances its clock
  issues tokens whose `validFrom`, `validUntil`, `nbf` and `exp` follow it.
  tom_basics ^3.7.0.

## 1.8.1

- **The default spec is `Argon2;2id,13,2,65536,1,32;utf8-nfkc`**: 64 MiB,
  2 iterations, 1 lane, 32 bytes. 1.8.0's 46 MiB measured 43 ms natively,
  below the 50–100 ms band a sign-in may spend; 64 MiB measures about 60 ms.
  Hashes made with 1.8.0's default keep verifying and are rehashed at the
  next sign-in.

## 1.8.0

- **Seams for native Argon2 and native token signing.**
  `TomPasswordHasher.globalSettingArgon2Engine` (`TomArgon2Engine`, given a
  `TomArgon2Request`) and `TomJws.globalSettingSigner` (`TomJwsSigner`):
  token minting signs through `TomJws.algorithm`, so dart_jsonwebtoken still
  builds the token while an installed signer computes the signature, and
  `TomJws.verifySignature` verifies a compact JWS through it. Whatever an engine
  or signer declines (`null`) is computed in Dart, with the same bytes. Package
  `tom_core_native_crypto` installs libsodium's Argon2id and BoringSSL's
  RS256/ES256 through them; nothing native is in this package, so web builds
  and `dart compile exe` are unaffected.
- **Versioned peppers.** `TomPasswordPeppers.install(keys, current:)`: a new
  hash is made from HMAC-SHA256 of the password under the current key and
  records its version (`…;pepper=<version>`, read back by
  `TomPasswordHasher.pepperVersionOf`); verification uses the version the hash
  names, and `needsRehash` / `verifyAndRehash` rehash it under the current one.
  `TomPasswordHasher.currentHashSpec` is the spec new hashes get.
  `TomPasswordHashException` (`password.error.unknown_pepper_version`,
  `.empty_pepper`, `.malformed_spec`).
- **The default spec is `Argon2;2id,13,2,47104,1,32;utf8-nfkc`**: 46 MiB,
  2 iterations, 1 lane, 32 bytes (was 64 MiB, 4 iterations, 4 lanes,
  128 bytes). A native engine computes one lane only. Stored hashes keep
  verifying under their own spec and are rehashed at the next sign-in.

## 1.7.0

- **Passwords are hashed as the UTF-8 bytes of their NFKC form.** Up to 1.6,
  `TomPasswordHasher` hashed `password.codeUnits` into a `Uint8List`, which
  keeps the low 8 bits of each UTF-16 code unit: every character above U+00FF
  lost its upper bits, so two passwords differing only there hashed alike (and
  verified against each other). A new hash's spec carries the encoding as a
  third segment (`...;utf8-nfkc`); a spec without one is verified under the
  old code-unit encoding (`encodingLegacyCodeUnits`) so existing hashes keep
  working. New dependency: `unorm_dart` (NFKC, pure Dart, MIT).
- **Argon2id is the default** (`Argon2;2id,13,4,65536,4,128;utf8-nfkc`),
  RFC 9106's recommendation for password hashing; it was Argon2i.
- **Hashes are compared in constant time** (`constantTimeEquals`); the
  comparison was `==`.
- **`needsRehash(spec)` and `verifyAndRehash(...)`**: a hash made with any
  spec but the current default — older parameters, or the old encoding — is
  reported, and `verifyAndRehash` returns its replacement
  (`TomPasswordVerification.newHash` / `newHashSpec`) on a successful verify,
  so it is replaced at the next sign-in.
- `makeArgon2Params` refuses an unknown variant or version instead of reading
  it as Argon2d / 1.0, and `parameterString` writes `2d`, `2id` and version
  `10` back (it wrote only `2i` and `13`).

## 1.6.2

- **The names before 1.6.0 are back, deprecated:** `hmacKey`, `rsaPrivKey`
  and `rsaPubKey` answer `sampleHmacKey`, `sampleRsaPrivateKey` and
  `sampleRsaPublicKey`, and the constructor accepts the old fifth positional
  `isDummy` argument and ignores it (`isDummy` stays derived from the keys).
  Published packages that accept tom_crypto 1.6 still use them:
  tom_core_server 1.4.0 to 1.7.0 resolved with tom_core_kernel 1.10 or later
  (which takes tom_crypto ^1.6.1) did not compile. The keys are refused like
  the sample keys they are.

## 1.6.1

- **`TomJwtConfiguration.installedSignConfiguration`** (get and set): the
  installed default or null, what `defaultSignConfiguration` answers without
  its fallback or its refusal, so code that saves and restores the default (a
  test) can do so outside development mode. Assigning null removes it; it
  replaces `clearDefaultSignConfiguration()`, which is gone.

## 1.6.0

- **The published sample keys are no longer a silent default.** tom_crypto's
  JWT keys are in its public sources, so a token signed with them can be
  forged by anyone. Outside development mode (tom_basics 3.5.0 `TomDevMode`,
  `TOM_DEV_MODE=TRUE`) and outside a development or test `TomRuntime`
  environment:
  - reading `TomJwtConfiguration.defaultSignConfiguration` before one is
    installed throws `TomJwtTokenException` `jwt_token.error.not_configured`;
    a token given no configuration reads it only when it signs or decrypts
    (a `TomClientJwtToken` with `decrypt: false` never does);
  - signing, encrypting or decrypting with a configuration that holds a
    sample key throws `jwt_token.error.sample_keys`, also when that
    configuration was installed as the default.

  Inside them the default is the sample configuration and each operation
  logs one warning per process (the old `print` on every encrypt and decrypt
  is gone).
- **Renamed:** `hmacKey`, `rsaPrivKey`, `rsaPubKey` are `sampleHmacKey`,
  `sampleRsaPrivateKey`, `sampleRsaPublicKey`. New: `sampleConfiguration`,
  `isSampleKey(key)` (the sample secret, or the sample RSA modulus, however
  wrapped or re-parsed), `clearDefaultSignConfiguration()` (replaced in 1.6.1).
- **`isDummy` is derived:** whether the configuration holds a sample key. The
  constructor's fifth positional parameter `isDummy` is gone.
- The barrel exports tom_basics' `TomDevMode`, the opt-in the documentation
  names. tom_basics constraint `^3.5.0`.
- The commented-out EC and EdDSA key block is removed.

## 1.5.0

- **Added to `TomProtectedValue`:** `fromBytes` (protects any bytes and
  zeroes the buffer it is given), `withRevealed` (the plaintext's bytes for
  the duration of a callback, zeroed afterwards, also when it throws),
  `revealInto` (the plaintext written into the caller's buffer), `dispose`
  (zeroes the masked bytes and the salt; a read afterwards throws
  `StateError`, the digest and length stay) and `isDisposed`.

## 1.4.0

- **Added: `TomProtectedValue`** — a secret held in memory, XOR-ed with a
  per-instance salt drawn from `TomSecureBytes`, read only through `reveal()`,
  identified by a SHA-256 `digest` that equality compares, shown as
  `TomProtectedValue.mask` by `toString()`, and refused by `jsonEncode`. It came
  from the Webwork app, where it was `WebworkProtectedValue`. A second entry
  point, `package:tom_crypto/protected_value.dart`, holds it alone and needs
  only `tom_basics`; the barrel exports it too.
- **Dependencies:** `dart_jsonwebtoken` ^3.4.1 and `pointycastle` ^4.0.0, so
  the package resolves beside the other shared packages that use pointycastle
  4; `tom_basics` by path, and `publish_to: none`, until the extracted
  packages are published together.

## 1.3.0

- **Added: `TomJwtConfiguration.keyId`.** When set, every token signed with the
  configuration carries it as the `kid` header, so a verifier holding several
  keys — one being retired beside its successor — picks the right one, and a
  JSON Web Key Set can publish each key under the same id.
- **Added: `TomServerJwtToken.audience`.** When given, the token carries it as
  the `aud` claim, so a verifier can refuse a token minted for another service.
- `test/jwt_key_id_audience_test.dart` covers both, and an RS256 token verified
  against the public key.

## 1.2.2

- **Changed: `TomClientJwtToken.payload` is read-only.** It returned the live
  decoded map, so a reader of a token could edit a claim with one statement and
  the token afterwards could not tell what it decoded from what somebody
  assigned. It now returns an unmodifiable view; assigning, inserting, removing
  or clearing throws `UnsupportedError`, and a refused edit leaves the next read
  unchanged. `test/jwt_payload_readonly_test.dart` pins each case.
- **Fixed: `validUntil` and `exp` are the same instant, in UTC.** A token
  carried both, written from two clock reads in two encodings: `exp` in epoch
  seconds and `validUntil` as an offset-less local ISO string, which means
  whatever the *reader's* zone says it means. A token minted in one zone and
  read in another was out by the difference. Issue now takes one clock read,
  in UTC, truncated to whole seconds; `validUntil`/`validFrom` end in `Z`, and
  `exp`/`nbf` are written into the payload from that same instant instead of
  being recomputed by `sign`. `test/jwt_validity_window_test.dart` asserts
  `exp == validUntil` and `nbf == validFrom` to the second.
- **Changed: requires `tom_basics` 3.0.0 or later.**
- **Removed: the unused `lib/src/version.versioner.dart` stamp.** Nothing
  exported or read it.

## 1.2.1

- **Fixed: a token's validity window was never quite the width it was asked
  for.** `TomServerJwtToken` wrote `validUntil` and `validFrom` as offsets from
  `DateTime.now()`, calling it once for each, so the two claims were offsets
  from two instants a few microseconds apart. The window came out marginally
  narrower than `expiresIn - notBefore`, and with the default zero `notBefore`
  the `validFrom` claim named an instant slightly after the issue it stands for.
  Both are now offsets from a single clock read. The skew was sub-millisecond
  and never wrongly expired a token, but it made the two claims impossible to
  reason about as a pair — `validUntil.difference(validFrom)` did not equal the
  duration the caller passed.
- **Added: `test/jwt_validity_window_test.dart`**, which asserts that equality
  directly, including for a one-millisecond window where the old skew could
  exceed the window itself.

## 1.2.0

- **Fixed: `TomJwtConfiguration` could not be constructed by a consumer.** All
  four positional parameters of its constructor are typed by this package's
  dependencies — `JWTKey` and `JWTAlgorithm` from `dart_jsonwebtoken`,
  `RSAPrivateKey` and `RSAPublicKey` from `pointycastle` — and none of the four
  was exported, so no code outside this package could name them. The class's own
  dartdoc documents the construction it made impossible. `TomClientJwtToken.token`
  and `.audience` had the same problem: their values could be read but their
  types could not be written down.
- **Added: the barrel now exports the types this package's public API names** —
  `Audience`, `JWT`, `JWTAlgorithm`, `JWTKey` and `SecretKey` from
  `dart_jsonwebtoken`, and `RSAPrivateKey` and `RSAPublicKey` from
  `pointycastle`. The lists are exactly the names this surface mentions. Both
  dependencies declare an `RSAPrivateKey` and an `RSAPublicKey`, so exporting
  either wholesale would give consumers an ambiguous name; the pointycastle pair
  wins because it is what `TomJwtConfiguration` holds and what
  `RsaKeyHelper.parsePrivateKeyFromPem` returns. Code needing
  `dart_jsonwebtoken`'s own RSA/EC/EdDSA signing keys, which this surface never
  names, imports that package directly.
- **Added: `test/barrel_surface_test.dart`**, a compile-time guard. It imports
  only the barrel and names each type in a declaration, so losing an export stops
  the file compiling rather than failing an assertion inside it.

## 1.1.0

- **Fixed: secure random bytes could never take the value `255`.** Both places
  that drew raw randomness used `Random.nextInt(255)`, whose bound is exclusive,
  so every generated byte fell in `0..254`. This affected the Fortuna seed in
  `RsaKeyHelper.getSecureRandom` (and therefore every RSA key pair) and the salt
  in `TomPasswordHasher.generateSalt` (which is hex-encoded into the stored
  `salt$hash`). The loss is about 0.0056 bits per byte. Existing password hashes
  remain verifiable — the salt is stored alongside the hash — so no migration is
  required.
- **Added: `TomSecureBytes.generate`**, now the single source of raw randomness
  in this package. Both call sites above previously carried their own copy of the
  same draw loop, and both copies were wrong in the same way; there is now one
  implementation for a third copy to not drift from.

## 1.0.0

- Initial version.
