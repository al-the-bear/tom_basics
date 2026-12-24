# Key file fixtures

Passphrase-protected key files for `test/key_files_test.dart`, made outside
the code under test. The passphrase of every file is `tenant key passphrase`.
`rsa_plain.der` (RSA 2048) and `ec_plain.der` (P-256) are the unencrypted
PKCS #8 `PrivateKeyInfo` every file opens to; `cert.pem` is a self-signed
certificate for the RSA key, used in the PKCS #12 files and as a file that is
no key.

| File | Made with | Holds |
| --- | --- | --- |
| `rsa_pbes2_aes256.pem` | `openssl pkcs8 -topk8 -v2 aes-256-cbc` | PBES2, PBKDF2 HMAC-SHA-1, AES-256-CBC |
| `rsa_pbes2_aes128_sha1.der` | `openssl pkcs8 -topk8 -v2 aes-128-cbc -outform DER` | The same in DER, AES-128-CBC |
| `rsa_pbes2_des3.pem` | `openssl pkcs8 -topk8 -v2 des3` | PBES2, DES-EDE3-CBC |
| `rsa_pkcs12pbe_3des.pem` | `openssl pkcs8 -topk8 -v1 PBE-SHA1-3DES` | PKCS #12 PBE inside PKCS #8 |
| `ec_pbes2_aes256.pem` | `openssl pkcs8 -topk8 -v2 aes-256-cbc` | The EC key, PBES2, AES-256-CBC |
| `rsa_pbes2_aes256_sha256.pem` | `make_pbes2.py rsa_plain.der … 1.2.840.113549.2.9 256` | PBKDF2 HMAC-SHA-256, AES-256-CBC |
| `ec_pbes2_aes256_sha512.pem` | `make_pbes2.py ec_plain.der … 1.2.840.113549.2.11 256` | PBKDF2 HMAC-SHA-512, AES-256-CBC |
| `rsa_legacy.p12` | `openssl pkcs12 -export` (LibreSSL defaults) | 3DES key bag, RC2-40 certificate bag, SHA-1 MAC |
| `rsa_aes256.p12` | `openssl pkcs12 -export -keypbe AES-256-CBC -certpbe AES-256-CBC -macalg sha256` | PBES2 AES-256, SHA-256 MAC |
| `ec_nocerts.p12` | `openssl pkcs12 -export -nocerts` | The EC key alone |
| `aes256_secret.p12` | `keytool -genseckey -keyalg AES -keysize 256 -storetype PKCS12` (Amazon Corretto 17) | One AES-256 secret key in a `secretBag` (a PKCS #8 shrouded key bag, PBES2 AES-256, SHA-256 MAC) |
| `secret_and_private.p12` | `keytool -genseckey` and `keytool -genkeypair -keyalg EC` into one store | A secret key and a private key: two keys |
| `aes256_secret.key` | Java's `KeyStore.getKey` on `aes256_secret.p12` | The 32 raw bytes of that AES key |
| `aes256_secret.jwk.json` | `aes256_secret.key` as base64url | The same key as a JSON Web Key `oct` |

The LibreSSL on macOS has no `-v2prf`, so the two files with a SHA-256 and a
SHA-512 PRF are written by `make_pbes2.py`: Python's `hashlib` derives the
key, `openssl enc` encrypts, the script writes the DER. Each file was checked
by opening it with `openssl pkcs8` and comparing the result with the plain
key.

OpenSSL cannot read a PKCS #12 `secretBag`; `aes256_secret.key` was read from
`aes256_secret.p12` with Java's own keystore (`KeyStore.getInstance("PKCS12")`,
`getKey`), so the expected key does not come from the code under test.
