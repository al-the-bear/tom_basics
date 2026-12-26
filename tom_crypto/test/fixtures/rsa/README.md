# RSA fixtures

For `test/rsa_pem_test.dart`; test keys only, never used for anything real.

| File | Made with | Holds |
| --- | --- | --- |
| `openssl3_lambda_private.pem` | `openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048` (OpenSSL 3) | A 2048-bit key whose private exponent is reduced modulo λ(n) = lcm(p−1, q−1), chosen because pointycastle's `RSAPrivateKey.publicExponent` (inverting modulo φ(n)) answers a wrong exponent for it |
| `openssl3_lambda_public.pem` | `openssl pkey -pubout` | Its public key (SPKI, exponent 65537) |
