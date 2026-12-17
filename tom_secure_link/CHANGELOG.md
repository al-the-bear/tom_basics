# Changelog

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
