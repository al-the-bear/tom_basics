# Wycheproof vectors

Test vectors of Project Wycheproof (<https://github.com/C2SP/wycheproof>,
`testvectors_v1/`, Apache License 2.0), unchanged, for `test/ecdsa_test.dart`
and `test/rsa_pss_test.dart`.

| File | Signatures |
| --- | --- |
| `ecdsa_secp256r1_sha256_test.json` | P-256, SHA-256, DER `Ecdsa-Sig-Value` |
| `ecdsa_secp384r1_sha384_test.json` | P-384, SHA-384, DER |
| `ecdsa_secp384r1_sha256_test.json` | P-384, SHA-256, DER |
| `ecdsa_secp256r1_sha256_p1363_test.json` | P-256, SHA-256, `r ‖ s` (IEEE P1363, the JOSE form) |
| `ecdsa_secp384r1_sha384_p1363_test.json` | P-384, SHA-384, `r ‖ s` |

Every `valid` vector must verify and every `invalid` one must not; the
DER files' invalid vectors include the BER encodings a strict reader refuses.

## RSASSA-PSS

| File | Signatures |
| --- | --- |
| `rsa_pss_2048_sha256_mgf1_0_test.json` | RSA 2048, SHA-256, MGF1 SHA-256, no salt |
| `rsa_pss_2048_sha256_mgf1_32_test.json` | RSA 2048, SHA-256, MGF1 SHA-256, salt 32 |
| `rsa_pss_2048_sha384_mgf1_48_test.json` | RSA 2048, SHA-384, MGF1 SHA-384, salt 48 |
| `rsa_pss_2048_sha512_mgf1sha256_32_params_test.json` | RSA 2048 (an `id-RSASSA-PSS` key), SHA-512, MGF1 SHA-256, salt 32 |
| `rsa_pss_3072_sha256_mgf1_32_test.json` | RSA 3072, SHA-256, MGF1 SHA-256, salt 32 |
| `rsa_pss_4096_sha384_mgf1_48_test.json` | RSA 4096, SHA-384, MGF1 SHA-384, salt 48 (AMD's ARK and ASK) |
| `rsa_pss_4096_sha512_mgf1_64_test.json` | RSA 4096, SHA-512, MGF1 SHA-512, salt 64 |
| `rsa_pss_misc_test.json` | 150 groups mixing SHA-1/224/256/384/512 hashes, MGF1 hashes and salts |

Every `valid` vector must verify and every `invalid` one must not
(`acceptable` ones may do either). The 54 groups of `rsa_pss_misc_test.json`
naming SHA-1 are counted and not run: tom_crypto refuses SHA-1 in RSASSA-PSS
when it reads the parameters.
