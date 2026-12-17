/// Secure links between devices and servers: SPAKE2 (RFC 9382) with an
/// ML-KEM-768 hybrid session, Noise KK and NK handshakes with the X25519 +
/// ML-KEM-768 hybrid and their transports, approval codes, word lists, and
/// the handshake cores of device pairing, invitations and offline
/// admission. Platform-neutral; the socket and WebSocket channels are in
/// `package:tom_secure_link/io.dart`.
library;

export 'src/admission.dart';
export 'src/approval_code.dart';
export 'src/bytes.dart';
export 'src/channel.dart';
export 'src/errors.dart';
export 'src/hybrid.dart';
export 'src/invitation.dart';
export 'src/key_slot_envelope.dart';
export 'src/link_session.dart';
export 'src/noise.dart';
export 'src/pairing.dart';
export 'src/signed_objects.dart';
export 'src/spake2.dart';
export 'src/words.dart';
