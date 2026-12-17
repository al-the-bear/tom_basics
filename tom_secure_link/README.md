# Tom Secure Link

Published on pub.dev as [`tom_secure_link` 0.2.1](https://pub.dev/packages/tom_secure_link).

> Tom Secure Link is part of the **Tom framework** by al-the-bear.
> Distributed under the terms in this package's license — see
> [LICENSE](LICENSE).

Secure links between devices and servers, post-quantum by construction.

## Features

- **SPAKE2** (RFC 9382): a short code turns into a strong key.
- **The hybrid session:** SPAKE2, then an ML-KEM-768 exchange inside it.
- **Noise KK and NK channels** with the X25519 + ML-KEM-768 hybrid, and
  their transport with rekey.
- **Approval codes**, answered with single-use tokens.
- **Word lists** for reading keys and codes aloud.
- **Handshake cores** of device pairing, invitations and offline admission,
  with the payload left to the application.
- **Key-slot envelopes:** a file encrypted once, its key wrapped in slots for
  symmetric keys or hybrid ML-KEM-768 + X25519 public keys.
- **Signed objects:** a canonical encoding signed with Ed25519, ML-DSA-65 or
  the composite of both, verified against the keys a receiver trusts.

> **Status:** the API is unstable. Version numbers are publishing counters;
> any release may break you.

The package is pure Dart over `tom_crypto` (HKDF, the AEADs, constant-time
comparison) and `tom_pqc` (ML-KEM-768, SHA-3, the composite ML-DSA-65 +
Ed25519 signature). `package:tom_secure_link/tom_secure_link.dart` needs no
`dart:io`; the socket and WebSocket channels are in
`package:tom_secure_link/io.dart`.

Every label a protocol hashes or signs under is a parameter. A protocol
names its own (`TomHybridLabels.fromPrefix('acme-pair')`,
`TomInvitationProtocol.fromPrefix('acme-invite')`, a Noise protocol name of
its own), so two protocols never accept each other's messages. With the
Tom Secrets Manager's labels the package writes and reads that product's
formats byte for byte; its recorded protocol vectors are this package's
tests.

## Installation

```yaml
dependencies:
  tom_secure_link: ^0.2.0
```

`tom_pqc` compiles its C code with a build hook, so a program using this
package is built with `dart build cli` (`dart compile exe` refuses build
hooks) and needs a C toolchain at build time.

## The pieces and what each protects against

### SPAKE2 — `TomSpake2`, `tomSpake2PasswordScalar`

P256-SHA256-HKDF-HMAC with the RFC's M and N points and key confirmation.
`tomSpake2PasswordScalar` derives the password scalar from a code (HKDF,
40 bytes reduced mod the group order).

- **Protects against:** a passive eavesdropper, who learns nothing that
  narrows the code down. An active attacker gets **one guess per exchange**:
  a wrong code shows only as a failed confirmation.
- **Rejects:** a peer message that is no point of P-256, or is the
  identity. This guards against invalid-curve attacks.
- **Does not protect against:** a code someone sees or hears. It also
  cannot stop many guesses unless the application ends the exchange (and
  counts tries) after a failed confirmation. A short code is safe only
  because each exchange allows one guess and the code is used once.

### The hybrid session — `TomHybridSession`, `tomHybridSideA` / `tomHybridSideB`

1. SPAKE2's key derives a channel key.
2. Under it, A sends an ML-KEM-768 encapsulation key and B answers the
   ciphertext.
3. The session key is HKDF over Ke ‖ the ML-KEM secret, salted with the hash
   of the whole exchange (SPAKE2's transcript, the encapsulation key, the
   ciphertext).
4. Both sides confirm the session key with a MAC, A first.

`TomSealedFrames` seals each later frame with XChaCha20-Poly1305. The
associated data is the sender's role and a counter per role, so a frame
that is replayed, reordered or reflected does not open.

- **Protects against:** a quantum adversary who records the exchange today.
  The session key holds if *either* SPAKE2 or ML-KEM holds.
- **Does not protect against:** a wrong code. That is caught one step
  earlier, by SPAKE2's confirmation.

### Noise KK and NK — `TomKkInitiator` / `TomKkResponder`, `TomNkInitiator` / `TomNkResponder`, `TomKkLink`, `TomNkStream`

The patterns follow Noise, with every Diffie-Hellman paired with an
ML-KEM-768 encapsulation, under ChaCha20-Poly1305 and SHA-256. The protocol
name is the caller's: a name of at most 32 bytes is padded, a longer one
hashed.

- **KK:** both sides know each other's static key (`TomLinkKey`, X25519 +
  ML-KEM-768).
  - **Protects against** anyone who holds neither key: the initiator's
    message 1 decrypts only for the responder it names, and message 2 only
    for that initiator.
  - `TomKkLink.accept` tries each recorded candidate, and optionally a
    previous key of its own during a key rotation.
  - The initiator sends `ready` first. That proves it holds its static
    ML-KEM key before the responder sends anything.
- **NK:** an anonymous initiator knows the responder's key (for example a
  server's X-Wing key, `TomLinkKey.fromXWingSeed`).
  - **Protects against** a man in the middle and anything that terminates
    the connection on the way (a relay, a proxy, a tunnel provider): only
    the holder of the static key completes the handshake.
  - **Does not authenticate the initiator.** The application does that
    inside the stream.
- **Transport:** each direction has its own key, a counter nonce and empty
  associated data. A frame that is replayed, reordered or altered does not
  decrypt and ends the link.
  - `TomKkLink` messages carry a type byte (data, rekey, ready). A side
    rekeys its direction with Noise's REKEY after `rekeyFrames` frames or
    `rekeyAge`, which limits what one key ever protects.
  - `TomNkStream` cuts plaintext into pieces of at most 64 KiB.
- **Framing:** on a byte channel each frame is its length as 4 bytes
  big-endian, then the frame (`tomLinkFrame`, `TomLinkFrameReader`). A
  frame over 1 MiB ends the channel.

There are no published Noise test vectors for the hybrid patterns. The KK
handshake and its transport are tested against the Tom Secrets Manager's
recorded vectors; NK shares the same symmetric state and is tested end to
end.

### Approval codes — `TomApprovalCodes`

1. A request waiting on a machine shows a short code: base32 of a SHA-256
   over the code label, the host, the request id and the application's
   request digest.
2. A trusted device that shares a 32-byte token key with the machine
   answers with a 26-character token: the HMAC of the code and a decision.

- **Protects against:** a forged approval. Without the token key no one
  computes a token, and a token names one code on one host with one
  decision. `redeem` compares every candidate in constant time.
- **Does not protect against:** a token key that has leaked. It also does
  not make a token single-use on its own; the waiting request is.

### Word lists — `tomPairingWords`, `tomIdentityWords`, `tomKeyWords`, `tomKeyNamedBy`

Two fixed lists of 256 short, distinct English words, one word per byte.
`tomKeyWords` reads a key's SHA-256 fingerprint as words people compare
aloud (8 words, 64 bits, by default).

- **Protects against:** a substituted key, when two people compare the
  words over a channel the attacker does not control.
- **Note:** the lists are part of every protocol that uses them. Changing
  a list changes which codes are valid.
- `tomIdentityWords`, `tomKeyWords` and `tomKeyNamedBy` are `tom_crypto`'s,
  re-exported here, so a program that only reads key words needs no
  post-quantum code.

### Pairing — `TomPairingCode`, `tomPairingReceive`, `tomPairingGive`

The giving device shows a code: a number (which finds the device) and two
words, or three where a stranger may reach the exchange first, plus a
relay's join ticket. The receiving device's user types it.

1. Both sides exchange names in `hello` frames.
2. SPAKE2 runs over the code.
3. Then the hybrid session.
4. The application continues on the returned `TomPairing.io` (sealed frames
   under the session key): its keys, its bundle.

The receiving side's role and purpose are part of the exchange (the role is
mixed into its SPAKE2 identity), so a role changed on the way fails the
confirmation.

- **Protects against:** a device that does not know the code. It fails as
  `wrongCode`, and the giving side should end its window then.
- **Does not protect against:** someone who reads the code off the screen.

### Invitations — `TomInvitationLink`, `tomInvitationRedeem`, `tomInvitationServe`

The two paths are given separately:

- **The link:** `<scheme>:[tunnel+|e2e+]https://<host>/<id>?k=<fingerprint>#<secret>`,
  carrying a 16-byte secret and the server identity key's fingerprint.
- **The verification code:** 8 digits or 4 words.

Redeeming runs SPAKE2 over the secret and the code, then the hybrid
session. The server then proves its composite ML-DSA-65 + Ed25519 identity
key: it signs the transcript hash, and the key's fingerprint must be the
one the link names. Only then does the device send its enrolment (the
application's members). `TomInvitationHolder` is what the server side
needs: whether the invitation is open, its scalar, its signature, the count
of wrong codes, the enrolment decision.

- **Protects against:**
  - someone who has only one of the two (link or code);
  - a server that does not hold the invitation, or holds another
    (`impostor`);
  - a server that does not hold the identity key the link names
    (`impostor`);
  - guessing, through the holder's count of wrong codes (`wrongCode` with
    the tries left; the last burns the invitation).
- **Does not protect against:** a person who receives both the link and the
  code.

### Offline admission — `TomAdmission`

A device that cannot reach the server writes a request file and receives an
answer file. Each carries a MAC under the proof key K, which is HKDF over
the link secret and the code. The MAC covers the file's signed bytes:
`lps(label)` and `lps` of each member, in the application's order.

- **Protects against:** a request or answer written by someone without both
  the link and the code.
- **The application** chooses the members, and seals the files to their
  recipients.

### Key-slot envelopes — `TomKeySlotEnvelope`

A file is encrypted once under a fresh random file key (AES-256-GCM or
XChaCha20-Poly1305); the file key is wrapped in a slot for each holder. The
four-byte magic is the application's, and a context (the file's path) is
bound into every slot and the content.

- **Slot kinds:**
  - `TomSymmetricSlotKey`: a 32-byte key every holder shares;
  - `TomHybridSlotPublicKey` / `TomHybridSlotKeyPair`: an X-Wing
    (ML-KEM-768 + X25519) key pair per device, so a writer needs only the
    public keys;
  - an application's own kind, implementing `TomSlotRecipient` and
    `TomSlotOpener`.
- **Versions:**
  - 1 holds symmetric slots;
  - 2 holds hybrid slots and a recovery public key in the header, so every
    rewrite keeps the recovery slot;
  - 3 holds slots of any kind, each with a flag for a recovery holder.
- **Changing slots:** in version 3, `addSlots` and `removeSlots` rewrite
  only the header and leave the body byte for byte. In versions 1 and 2 the
  content's tag covers the slots, so their slots change only by sealing
  again.
- **Protects against:**
  - anyone without a slot;
  - a changed byte anywhere (header, slots, body);
  - a file or a slot moved to another context.
- **Does not revoke by removing:** a removed holder may still hold the file
  key from an earlier read. Revoking is sealing again under a new file key.
- **Why a retagged body is not offered:** recomputing the content tag under
  the same file key and nonce would hand out a second Poly1305 or GHASH tag
  under one one-time key, which lets the tag key be solved for (the forbidden
  attack). Version 3 leaves the slots out of the content's tag instead.

### Signed objects — `TomSignedObjectType`, `TomObjectSigner`, `tomSignedObjectAcceptedBy`

`TomSignedObjectType(label:, fields:)` encodes an object canonically:
`lps(label)`, then each signed member length-prefixed, in order (a string
itself, a number its text, a list or object its canonical JSON, an absent
member empty, or the application's `memberText`). A signer key
(`TomObjectSigner.fromSeeds`) has an Ed25519 seed, an ML-DSA-65 seed or both;
its id is a SHA-256 over a key-id label and both public keys. It signs with
any of:

- Ed25519;
- ML-DSA-65, with the label as its context;
- the composite ML-DSA-65 + Ed25519 (RFC 10073).

Each signature is a `{alg, keyId, sig}` item in the object's `signatures`.

- **Accepted only by policy:** `tomSignedObjectAcceptedBy` accepts an object
  when one trusted key's signatures satisfy the `TomSignaturePolicy`. By
  default that is both Ed25519 and ML-DSA-65, or the composite, so a break of
  either algorithm alone forges nothing.
- **Protects against:**
  - a changed signed member;
  - a signature moved to another type (the label is signed, and is
    ML-DSA-65's context);
  - an untrusted key;
  - a composite with either half wrong.
- **The application** names its types, labels and fields.

## Quick start

### Pairing two devices

```dart
final protocol = TomPairingProtocol(
  labels: TomHybridLabels.fromPrefix('acme-pair'),
);
// The giving device shows the code and waits.
final code = TomPairingCode.generate();
final given = await tomPairingGive(
  TomFramedChannel(channel),
  protocol: protocol,
  code: code,
  device: 'desk',
);
given.io.seal(given.session.key, 'B', {'op': 'keys', 'link': myKey.toJson()});

// The receiving device, with the code its user typed.
final received = await tomPairingReceive(
  TomFramedChannel(channel),
  protocol: protocol,
  code: TomPairingCode.parse(typed),
  device: 'laptop',
);
final keys = await received.io.sealed(received.session.key, 'B', 'keys');
```

### A KK channel

```dart
const name = 'acme-link-v1_KK-hybrid_25519+MLKEM768_ChaChaPoly_SHA256';
// The responder accepts the devices it paired with.
final link = await TomKkLink.accept(
  TomSocketChannel(socket),
  me: deskKey,
  candidates: pairedDevices,
  protocolName: name,
  answer: (index, payload) => utf8.encode('desk'),
);
// The initiator connects to the device it paired with.
final other = await TomKkLink.connect(
  await tomConnectSocket(host, port),
  me: laptopKey,
  peer: deskPublicKey,
  protocolName: name,
  payload: utf8.encode('laptop'),
);
await other.send(utf8.encode('hello'));
await for (final message in link.messages) { /* ... */ }
```

[`example/tom_secure_link_example.dart`](example/tom_secure_link_example.dart)
runs both over TCP on the loopback interface.

## Documentation

- [doc/secure_link.md](doc/secure_link.md): the wire formats: every message,
  frame and label, and which parameter each comes from.
- The API's dartdoc: each class says what it protects and what it refuses.

## Tests

`testkit :test` runs:

- **RFC 9382's vectors.**
- **The Tom Secrets Manager's protocol vectors:**
  - the KK handshake and its transport with rekey, from fixed keys and
    randomness;
  - approval codes and tokens;
  - identity words;
  - invitation links, codes and a redemption from fixed inputs;
  - offline admission;
  - its `.tsmx` files, opened and written again byte for byte;
  - its signed objects (grants, revocations, approval records, key changes),
    accepted and rejected.
- **Envelopes:** every slot kind in each version, slots added and removed
  with the body unchanged, a missing slot and tampering refused.
- **Signed objects:** canonical encoding, the composite, either half wrong
  refused, policies.
- **Round trips over TCP sockets and WebSockets,** with wrong codes and keys
  refused.

## License

BSD-3-Clause, see [LICENSE](LICENSE).
