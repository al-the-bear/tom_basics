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

## Key-slot envelopes

Integers are big-endian; `lp(context)` is the context's UTF-8 length
(4 bytes), then its UTF-8. A key id is the first 8 bytes of SHA-256 over the
symmetric key or the X-Wing public key. A wrapped file key is 32 bytes,
every tag 16, a nonce 12 (AES-256-GCM, cipher id 1) or 24
(XChaCha20-Poly1305, cipher id 2).

| Version | Header | Per slot | Slot's associated data | Content's associated data |
| ------- | ------ | -------- | ---------------------- | ------------------------- |
| 1 | magic (4), 1, cipher, slot count | key id, nonce, wrapped key, tag | the header before the slots, key id, `lp(context)` | the whole header (content nonce included), `lp(context)` |
| 2 | magic, 2, cipher, slot count, recovery public key (1,216) | key id, KEM ciphertext (1,120), nonce, wrapped key, tag | as version 1 | as version 1 |
| 3 | magic, 3, cipher, slot count | kind (1), flags (1), length (2) of the rest, key id, the kind's part, nonce, wrapped key, tag | magic, 3, cipher, kind, key id, `lp(context)` | magic, 3, cipher, content nonce, `lp(context)` |

After the slots: the content nonce, the ciphertext and its tag. Slot kinds:
1 symmetric (no part), 2 hybrid (the KEM ciphertext as its part); flag
`0x01` marks a recovery holder. A version-2 slot's wrap key is the X-Wing
shared secret; the recovery key is the first slot. Random bytes are drawn in
this order: the file key, each slot's nonce (in version 2 after its
encapsulation), the content nonce.

## Signed objects

Signed bytes: `lps(label)`, then `lps(text)` of each field in the type's
order. A member's text is a string itself, a number or boolean its decimal
text, a list or object its canonical JSON (members sorted, no whitespace),
an absent member empty — or what the type's `memberText` writes. A signer's
key id is the first 16 bytes, in lower-case hex, of
`SHA-256(lps(keyIdLabel) || lp(Ed25519 public) || lp(ML-DSA-65 public))`, an
absent half empty.

Each item of `signatures` is `{alg, keyId, sig}`, `sig` in base64:

| `alg` | Signature |
| ----- | --------- |
| `ed25519` | Ed25519 over the signed bytes |
| `ml-dsa-65` | ML-DSA-65 over the signed bytes, context the label |
| `ml-dsa-65-ed25519` | The composite of RFC 10073 over the signed bytes, application context the label; its key the ML-DSA-65 key then the Ed25519 key |

## Word lists

`tomKeyWords`: one word of the list per byte of the key's SHA-256, its
first `count` bytes, joined by hyphens.
