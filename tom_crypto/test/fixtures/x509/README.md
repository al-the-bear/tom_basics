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
| `amd_milan_ask_ark.pem` | AMD `SEV-Milan` (ASK), then `ARK-Milan`, self-signed | RSA 4096, RSASSA-PSS SHA-384, MGF1 SHA-384, salt 48 |
| `amd_milan_vcek.der` | An AMD `SEV-VCEK` of a Milan processor, valid 2022-09-24 to 2029-09-24 | P-384, RSASSA-PSS SHA-384 by the ASK |
| `intel_sgx_root_ca.pem` | `Intel SGX Root CA`, self-signed | P-256, ecdsa-with-SHA256 |

## Real revocation lists

| File | List | Signature |
| --- | --- | --- |
| `amd_milan.crl` | AMD's Milan CRL by `ARK-Milan`, issued 2026-11-24, next 2027-01-09, CRL number 14, none revoked | RSASSA-PSS SHA-384, salt 48 |
| `intel_sgx_root.crl` | Intel's SGX root CRL, issued 2026-02-26, next 2027-02-26, CRL number 1, none revoked | ecdsa-with-SHA256 by the Intel SGX Root CA |
| `intel_sgx_pck_platform.crl` | Intel's `SGX PCK Platform CA` CRL, issued 2026-12-28, next 2027-01-27, 57 revoked | ecdsa-with-SHA256 |

The AMD certificates and CRL are served by AMD's Key Distribution Service
(`kdsintf.amd.com`: `vcek/v1/Milan/cert_chain`, `vcek/v1/Milan/crl`, a VCEK
by its chip id), Intel's by `api.trustedservices.intel.com` and
`certificates.trustedservices.intel.com` — public collateral of
tom_secrets_attestation's tests, copied unchanged. `openssl verify` accepts
the AMD chain with the VCEK.

The leaf and its chain were served by `letsencrypt.org:443`; the roots and
intermediates come from <https://letsencrypt.org/certificates/>. The Sigstore
root is the `trusted_root.json` of
<https://github.com/sigstore/root-signing> (Apache-2.0). `openssl verify`
accepts each chain.

## Crafted certificates

`make_crafted.sh` makes the `crafted_*.pem` files with OpenSSL 3 (macOS's
LibreSSL lacks `-addext`); its header lists each. They cover what no real
chain shows: an issuer that is no CA, a path length exceeded, an unknown
critical extension, a GeneralizedTime validity, RSA-PSS signatures (one with
SHA-1, refused) and a CRL revoking one of them. The keys are thrown away, so
running it again writes new certificates and a new CRL; the tests check only
their structure and their relations.
