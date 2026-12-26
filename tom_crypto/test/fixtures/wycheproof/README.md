# Wycheproof ECDSA vectors

Test vectors of Project Wycheproof (<https://github.com/C2SP/wycheproof>,
`testvectors_v1/`, Apache License 2.0), unchanged, for `test/ecdsa_test.dart`.

| File | Signatures |
| --- | --- |
| `ecdsa_secp256r1_sha256_test.json` | P-256, SHA-256, DER `Ecdsa-Sig-Value` |
| `ecdsa_secp384r1_sha384_test.json` | P-384, SHA-384, DER |
| `ecdsa_secp384r1_sha256_test.json` | P-384, SHA-256, DER |
| `ecdsa_secp256r1_sha256_p1363_test.json` | P-256, SHA-256, `r ‖ s` (IEEE P1363, the JOSE form) |
| `ecdsa_secp384r1_sha384_p1363_test.json` | P-384, SHA-384, `r ‖ s` |

Every `valid` vector must verify and every `invalid` one must not; the
DER files' invalid vectors include the BER encodings a strict reader refuses.
