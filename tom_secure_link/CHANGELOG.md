# Changelog

## 0.2.2

- The KK handshake takes a `prologue` (`TomKkInitiator`, `TomKkResponder`,
  `TomKkLink.connect` / `accept`): bytes both sides hash after the static
  keys, binding the session to a context only they know (the Tom Secrets
  Manager's realm). Without one the handshake is as before; two sides with
  different prologues, or one without, never complete.

## 0.2.1

- `tomIdentityWords`, `tomKeyWords` and `tomKeyNamedBy` are `tom_crypto`'s
  (1.13.0) and re-exported from here: the same list and the same words.

## 0.2.0

- **Key-slot envelopes** (`TomKeySlotEnvelope`, the magic a parameter): a
  file encrypted once under a random file key wrapped in slots — symmetric
  keys (`TomSymmetricSlotKey`), hybrid ML-KEM-768 + X25519 keys
  (`TomHybridSlotPublicKey`, `TomHybridSlotKeyPair`) or an application's own
  kind (`TomSlotRecipient`, `TomSlotOpener`) — a context bound in. Versions
  1 and 2 are the Tom Secrets Manager's `.tsmx` formats, byte for byte;
  version 3 holds slots of any kind with flags and adds and removes slots
  without re-encrypting the body (`addSlots`, `removeSlots`). `inspect`
  reads the header.
- **Signed objects** (`TomSignedObjectType`, `TomObjectSigner`,
  `TomObjectSignerPublicKey`, `TomSignaturePolicy`,
  `tomSignedObjectAcceptedBy`, `tomSignedBy`, `tomVerifiedAlgorithms`): a
  canonical length-prefixed encoding with type labels as parameters,
  signatures with Ed25519, ML-DSA-65 or the composite ML-DSA-65 + Ed25519,
  accepted against trusted keys by policy. tsm's signed-object vectors are
  tests.

## 0.1.0

- First release: SPAKE2 (RFC 9382) and the ML-KEM-768 hybrid session
  (`TomSpake2`, `TomHybridSession`, `TomSealedFrames`, `TomHandshakeIo`);
  Noise KK and NK with the X25519 + ML-KEM-768 hybrid (`TomKkInitiator`,
  `TomKkResponder`, `TomNkInitiator`, `TomNkResponder`, `TomLinkKey`,
  `TomLinkCipher` with REKEY) and their links (`TomKkLink`, `TomNkStream`);
  framing (`tomLinkFrame`, `TomLinkFrameReader`, `TomFramedChannel`) and the
  socket and WebSocket channels (`io.dart`); approval codes
  (`TomApprovalCodes`); word lists (`tomPairingWords`, `tomIdentityWords`,
  `tomKeyWords`); the handshake cores of pairing (`TomPairingCode`,
  `tomPairingReceive`, `tomPairingGive`), invitations (`TomInvitationLink`,
  `tomInvitationRedeem`, `tomInvitationServe`) and offline admission
  (`TomAdmission`). Every label a parameter; with the Tom Secrets Manager's
  labels its formats byte for byte, tested against its protocol vectors.
