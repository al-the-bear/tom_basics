# X.509 fixtures

Certificates for `test/x509_test.dart`.

## Real certificates

| File | Certificate | Key, signature |
| --- | --- | --- |
| `letsencrypt_org_leaf.pem` | `CN=letsencrypt.org`, valid 2026-12-07 to 2027-03-07 | P-256, ecdsa-with-SHA384 by YE1 |
| `le_ye1.pem` | Let's Encrypt `YE1` | P-384, by Root YE |
| `isrg_root_ye_by_x2.pem` | ISRG `Root YE` | P-384, ecdsa-with-SHA384 by ISRG Root X2 |
| `isrg_root_x2_by_x1.pem` | ISRG Root X2, cross-signed | P-384, sha256WithRSAEncryption by ISRG Root X1 |
| `isrg_root_x2.pem` | ISRG Root X2, self-signed | P-384 |
| `isrg_root_x1.pem` | ISRG Root X1, self-signed | RSA 4096 |
| `le_e7.pem` | Let's Encrypt `E7` | P-384, by ISRG Root X2 |
| `le_r12.pem` | Let's Encrypt `R12` | RSA, by ISRG Root X1 |
| `sigstore_trusted_root.json` | Sigstore's trusted root: the two Fulcio CA chains | P-384 |

The leaf and its chain were served by `letsencrypt.org:443`; the roots and
intermediates come from <https://letsencrypt.org/certificates/>. The Sigstore
root is the `trusted_root.json` of
<https://github.com/sigstore/root-signing> (Apache-2.0). `openssl verify`
accepts each chain.

## Crafted certificates

`make_crafted.sh` makes the `crafted_*.pem` files with OpenSSL 3 (macOS's
LibreSSL lacks `-addext`); its header lists each. They cover what no real
chain shows: an issuer that is no CA, a path length exceeded, an unknown
critical extension, a GeneralizedTime validity and an RSA-PSS signature. The
keys are thrown away, so running it again writes new certificates; the tests
check only their structure.
