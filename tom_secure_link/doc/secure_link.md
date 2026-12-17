# Tom Secure Link: wire formats

What each piece sends, byte for byte, and which parameter every label comes
from. `lp(x)` is x's length as 4 bytes big-endian, then x; `lps(t)` is
`lp` of t's UTF-8; `‖` concatenates.

## Framing

On a byte channel (`TomLinkChannel`) a frame is `lp(frame)`
(`tomLinkFrame`); `TomLinkFrameReader` ends the channel on a frame over
1 MiB. A message-oriented transport carries one frame per message
(`TomWebSocketFrames`). `TomFramedChannel` gives a byte channel the frame
interface a handshake reads (`TomHandshakeFrames`).

## SPAKE2

RFC 9382, P256-SHA256-HKDF-HMAC, M and N as in the RFC. A message is an
uncompressed point (65 bytes). The transcript TT is each of A, B, pA, pB,
K and w (32 bytes big-endian) with its length as 8 bytes little-endian
before it; Ke and Ka are SHA-256(TT)'s halves; KcA ‖ KcB = HKDF(Ka, info
`ConfirmationKeys` ‖ aad, 32 bytes); cA = HMAC(KcA, TT), cB = HMAC(KcB, TT).

A code's password scalar: HKDF-SHA-256(code, salt codeSalt, info empty,
40 bytes) as a big-endian integer, mod the group order.

## The hybrid session

| Value | Definition |
| ----- | ---------- |
| channel key | HKDF-SHA-256(Ke, no salt, info `channel`, 32 bytes) |
| transcript hash th | SHA-256(TT ‖ ek ‖ ciphertext) |
| session key | HKDF-SHA-256(Ke ‖ ML-KEM secret, salt th, info `session`, 32 bytes) |
| A's confirmation | HMAC-SHA-256(session key, `confirmA` ‖ th) |
| B's confirmation | HMAC-SHA-256(session key, `confirmB` ‖ th) |

`TomHybridLabels.fromPrefix(p)`: aad `p-v1`, codeSalt `p-code-v1`, channel
`p-channel-v1`, session `p-session-v1`, confirmA `p-confirm-A`, confirmB
`p-confirm-B`.

Frames before the keys stand are JSON objects in UTF-8. A sealed frame is
XChaCha20-Poly1305 of a JSON object: nonce (24) ‖ ciphertext ‖ tag (16), the
associated data the sender's role and its counter (`A0`, `B0`, `A1`, ...).

Under the channel key: A `{op: kem, encapsulationKey}`, B `{op: kem,
ciphertext}` (base64). Under the session key: A `{op: confirm, mac}`, then
B `{op: confirm, mac}`.

## Pairing

| # | From | Frame |
| - | ---- | ----- |
| 1 | receiver (A) | `{op: hello, version, device, purpose?, role?}` |
| 2 | giver (B) | `{op: hello, version, device, purpose?, message}` (pB) |
| 3 | A | `{op: message, message}` (pA) |
| 4 | A | `{op: confirm, mac}` (cA) |
| 5 | B | `{op: confirm, mac}` (cB), or `{op: error, reason: wrong_code}` |
| 6 | | the hybrid session's sealed frames |

A's SPAKE2 identity is its device name, followed by a newline and its role
when it pairs in one; B's is its device name. A refusal is `{op: error,
reason}`: `version`, `purpose`, `role`, `wrong_code`.

A code is `<number>[<ticket>]-<word>-<word>[-<word>]`; its scalar is
derived from that text.

## Invitations

| # | From | Frame |
| - | ---- | ----- |
| 1 | device (A) | `{op: hello, version}` |
| 2 | server (B) | `{op: hello, version, message}`, or `{op: error, reason}` |
| 3 | A | `{op: message, message}` |
| 4 | A | `{op: confirm, mac}` |
| 5 | B | `{op: confirm, mac}`, or `{op: error, reason: wrong_code, left}` |
| 6 | | the hybrid session's sealed frames |
| 7 | B, sealed | `{op: server, identity, signature}` |
| 8 | A, sealed | `{..enrol, op: enrol}` |
| 9 | B, sealed | `{..enrolled, op: enrolled}`, or `{op: refused, reason, message?}` |

`TomInvitationProtocol.fromPrefix(p)`: the hybrid labels of p, identity A
`p-device`, identity B `p-server` ‖ newline ‖ the invitation id, the
signature context `p-server-v1`. The scalar is derived from link secret ‖
the code's normal form. The signature is the composite ML-DSA-65 + Ed25519
over th; the identity key's SHA-256 in hex must be the link's `k`.

## Offline admission

`TomAdmission.fromPrefix(p)`: proof key K = HKDF-SHA-256(link secret ‖ the
code's normal form, salt `p-v1`, info empty, 32 bytes); signed bytes
`lps(label) ‖ lps(member)…` with label `p-request-v1` or `p-answer-v1`; the
proof HMAC-SHA-256(K, signed bytes).

## Noise KK and NK

The protocol name starts the handshake hash (padded to 32 bytes when
shorter, hashed when longer). The static keys are mixed in first: KK the
initiator's X25519 and ML-KEM key, then the responder's; NK the responder's.

| Message | KK | NK |
| ------- | -- | -- |
| 1 | e (32) ‖ ephemeral ML-KEM key (1,184) ‖ ciphertext to the responder's static ML-KEM key (1,088) ‖ payload | the same |
| 2 | e (32) ‖ ciphertext to the initiator's ephemeral key (1,088) ‖ ciphertext to its static key (1,088) ‖ payload | e (32) ‖ ciphertext to the initiator's ephemeral key (1,088) ‖ payload |

Mixed keys, in order:

- **KK message 1:** es, ss, then the KEM to the static key.
- **KK message 2:** ee, se, then the KEM to the ephemeral key and the KEM to the static key.
- **NK:** es and the KEM to the static key (message 1), then ee and the KEM to the ephemeral key (message 2).

Noise's HKDF is HMAC-SHA-256. Split gives the initiator-to-responder key,
then the responder-to-initiator key.

**Transport:** ChaCha20-Poly1305, nonce 4 zero bytes ‖ the counter as
8 bytes little-endian, empty associated data. REKEY is the first 32 bytes
of the encryption of 32 zero bytes at counter 2^64 − 1.

- **`TomKkLink`:** a plaintext's first byte is its type: 0 data, 1 rekey,
  2 ready. The initiator sends ready first.
- **`TomNkStream`:** a frame's plaintext is the stream's next piece, at most
  64 KiB.

## Approval codes

- **Code:** the first `codeLength` characters of base32(SHA-256(lps(code
  label) ‖ lps(host) ‖ lps(request id) ‖ request digest)).
- **Token:** base32 of the first 16 bytes of HMAC-SHA-256(token key,
  lps(token label) ‖ lps(host) ‖ lps(code in upper case) ‖ lps(decision)).

## Word lists

`tomKeyWords`: one word of the list per byte of the key's SHA-256, its
first `count` bytes, joined by hyphens.
