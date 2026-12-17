/// Invitations to a server: a link carrying a secret and the server identity
/// key's fingerprint, and a separate verification code, given to a person
/// on two paths. Redeeming them runs SPAKE2 over the link secret and the
/// code, the hybrid session inside it, and the server's proof of the
/// identity key the link names; then the device's enrolment, whose payload
/// is the application's.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:tom_crypto/tom_crypto.dart' show tomConstantTimeBytesEquals;
import 'package:tom_pqc/tom_pqc.dart';

import 'bytes.dart';
import 'channel.dart';
import 'errors.dart';
import 'hybrid.dart';
import 'spake2.dart';

/// One invitation protocol: its labels, link scheme and identities.
final class TomInvitationProtocol {
  /// Each part given.
  const TomInvitationProtocol({
    required this.labels,
    required this.scheme,
    required this.deviceIdentity,
    required this.serverIdentityPrefix,
    required this.serverContext,
    this.version = 1,
    this.socketPath = '/v1/invite/',
  });

  /// The protocol of [prefix] (e.g. `acme-invite`) with links of [scheme]
  /// (default the prefix): [TomHybridLabels.fromPrefix], SPAKE2's identity
  /// A `<prefix>-device`, identity B `<prefix>-server` and the invitation
  /// id on a new line, the server's signature context `<prefix>-server-v1`.
  TomInvitationProtocol.fromPrefix(
    String prefix, {
    String? scheme,
    this.version = 1,
    this.socketPath = '/v1/invite/',
  }) : labels = TomHybridLabels.fromPrefix(prefix),
       scheme = scheme ?? prefix,
       deviceIdentity = '$prefix-device',
       serverIdentityPrefix = '$prefix-server',
       serverContext = '$prefix-server-v1';

  /// The hybrid session's labels.
  final TomHybridLabels labels;

  /// The link's scheme, before `:`.
  final String scheme;

  /// SPAKE2's identity A: the device.
  final String deviceIdentity;

  /// SPAKE2's identity B before the invitation id.
  final String serverIdentityPrefix;

  /// The context of the server's composite signature over the transcript
  /// hash.
  final String serverContext;

  /// The version of the redemption's `hello`.
  final int version;

  /// The redemption WebSocket's path before the invitation id.
  final String socketPath;

  /// SPAKE2's identity B for [invitation].
  List<int> serverIdentity(String invitation) =>
      utf8.encode('$serverIdentityPrefix\n$invitation');

  /// SPAKE2's password scalar of [linkSecret] and the code in its normal
  /// form ([tomInvitationCode]): [tomSpake2PasswordScalar] over secret ||
  /// code, salt [TomHybridLabels.codeSalt].
  BigInt w(List<int> linkSecret, String normalCode) => tomSpake2PasswordScalar([
    ...linkSecret,
    ...utf8.encode(normalCode),
  ], labels.codeSalt);
}

/// How a device reaches the server: directly, through a tunnel at a relay,
/// or a third-party tunnel end to end.
enum TomInvitationVia {
  /// `<scheme>:https://`.
  direct(''),

  /// `<scheme>:tunnel+https://<relay>`.
  tunnel('tunnel+'),

  /// `<scheme>:e2e+https://<host>`.
  e2e('e2e+');

  const TomInvitationVia(this.prefix);

  /// What precedes `https://` in the link.
  final String prefix;
}

/// A link or code that is no invitation's; [part] names what is wrong:
/// `scheme`, `parts`, `host`, `port`, `invitation`, `fingerprint` or
/// `secret`.
final class TomInvitationFormatException implements Exception {
  /// [part] of the link is wrong.
  const TomInvitationFormatException(this.part);

  /// What is wrong.
  final String part;

  @override
  String toString() => 'not an invitation ($part)';
}

final RegExp _inviteId = RegExp(r'^[a-z2-7]{16}$');
final RegExp _fingerprint = RegExp(r'^[0-9a-f]{64}$');
final RegExp _secret = RegExp(r'^[A-Za-z0-9_-]{22}$');
final RegExp _host = RegExp(
  r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)*'
  r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$',
);

/// An invitation link:
/// `<scheme>:[tunnel+|e2e+]https://<host>[:<port>]/<invitation>?k=<fingerprint>#<secret>`.
final class TomInvitationLink {
  /// The link's parts.
  TomInvitationLink({
    required this.scheme,
    required this.via,
    required this.address,
    required this.invitation,
    required this.fingerprint,
    required this.secret,
  });

  /// Parses [text] as a link of [scheme]. Throws
  /// [TomInvitationFormatException].
  factory TomInvitationLink.parse(String text, {required String scheme}) {
    TomInvitationVia? via;
    var rest = '';
    for (final v in TomInvitationVia.values) {
      final head = '$scheme:${v.prefix}https://';
      if (text.startsWith(head)) {
        via = v;
        rest = text.substring(head.length);
        break;
      }
    }
    if (via == null) throw const TomInvitationFormatException('scheme');
    final hash = rest.indexOf('#');
    if (hash < 0) throw const TomInvitationFormatException('parts');
    final secret = rest.substring(hash + 1);
    rest = rest.substring(0, hash);
    final question = rest.indexOf('?');
    if (question < 0) throw const TomInvitationFormatException('parts');
    final query = rest.substring(question + 1);
    rest = rest.substring(0, question);
    final slash = rest.indexOf('/');
    if (slash < 0) throw const TomInvitationFormatException('parts');
    final hostPort = rest.substring(0, slash);
    final invitation = rest.substring(slash + 1);
    final colon = hostPort.indexOf(':');
    final host = colon < 0 ? hostPort : hostPort.substring(0, colon);
    if (!_host.hasMatch(host)) {
      throw const TomInvitationFormatException('host');
    }
    if (colon >= 0) {
      final port = hostPort.substring(colon + 1);
      final n = int.tryParse(port);
      if (!RegExp(r'^[1-9][0-9]{0,4}$').hasMatch(port) ||
          n! > 65535 ||
          port == '443') {
        throw const TomInvitationFormatException('port');
      }
    }
    if (!_inviteId.hasMatch(invitation)) {
      throw const TomInvitationFormatException('invitation');
    }
    if (!query.startsWith('k=') || !_fingerprint.hasMatch(query.substring(2))) {
      throw const TomInvitationFormatException('fingerprint');
    }
    if (!_secret.hasMatch(secret) || !_canonicalSecret(secret)) {
      throw const TomInvitationFormatException('secret');
    }
    return TomInvitationLink(
      scheme: scheme,
      via: via,
      address: 'https://$hostPort',
      invitation: invitation,
      fingerprint: query.substring(2),
      secret: secret,
    );
  }

  /// The scheme.
  final String scheme;

  /// How the device reaches the server.
  final TomInvitationVia via;

  /// `https://<host>[:<port>]`: the server's, or the relay's for a tunnel.
  final String address;

  /// The invitation id: 16 characters of lower-case base32.
  final String invitation;

  /// The server identity key's fingerprint, 64 lower-case hex digits.
  final String fingerprint;

  /// The link secret, base64url without padding.
  final String secret;

  /// The link secret's 16 bytes.
  Uint8List get secretBytes => base64Url.decode('$secret==');

  /// The link as text.
  String get text =>
      '$scheme:${via.prefix}$address/$invitation?k=$fingerprint#$secret';

  /// The redemption's WebSocket at [address] (default the link's) under
  /// [path]: `wss://<host>[:<port>]<path><invitation>`.
  Uri socketUri({String? address, String path = '/v1/invite/'}) {
    final base = Uri.parse(address ?? this.address);
    return base.replace(
      scheme: base.scheme == 'http' ? 'ws' : 'wss',
      path: '$path$invitation',
    );
  }

  /// The link without its secret.
  @override
  String toString() =>
      '$scheme:${via.prefix}$address/$invitation?k=$fingerprint#…';
}

/// Whether [secret] is the canonical base64url of 16 bytes (its last
/// character's unused bits zero).
bool _canonicalSecret(String secret) {
  try {
    return _base64UrlNoPad(base64Url.decode('$secret==')) == secret;
  } on FormatException {
    return false;
  }
}

String _base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// The verification code [input] in its normal form — 8 digits without the
/// hyphen, or 4 words of [words] joined by `-` in lower case — read with
/// spaces, hyphens and case ignored; null when it is no code.
String? tomInvitationCode(String input, Set<String> words) {
  final parts = [
    for (final p in input.trim().toLowerCase().split(RegExp(r'[\s-]+')))
      if (p.isNotEmpty) p,
  ];
  final joined = parts.join();
  if (RegExp(r'^[0-9]{8}$').hasMatch(joined)) return joined;
  if (parts.length == 4 && parts.every(words.contains)) return parts.join('-');
  return null;
}

/// A new verification code: 8 random digits `1234-5678`, or with [words] 4
/// random words of that list `word-word-word-word`.
String tomInvitationNewCode({List<String>? words, Random? random}) {
  final r = random ?? Random.secure();
  if (words != null) {
    return [
      for (var i = 0; i < 4; i++) words[r.nextInt(words.length)],
    ].join('-');
  }
  final digits = [for (var i = 0; i < 8; i++) r.nextInt(10)].join();
  return '${digits.substring(0, 4)}-${digits.substring(4)}';
}

/// A new invitation id: 10 random bytes in lower-case base32 (16
/// characters).
String tomInvitationNewId({Random? random}) {
  final r = random ?? Random.secure();
  return tomBase32([for (var i = 0; i < 10; i++) r.nextInt(256)], lower: true);
}

/// A new link secret: 16 random bytes, base64url without padding.
String tomInvitationNewSecret({Random? random}) {
  final r = random ?? Random.secure();
  return _base64UrlNoPad([for (var i = 0; i < 16; i++) r.nextInt(256)]);
}

TomSecureLinkException _refusal(Map<String, Object?> m) {
  final reason = '${m['reason']}';
  final left = m['left'] is int ? m['left']! as int : null;
  return switch (reason) {
    'wrong_code' => TomSecureLinkException(
      TomSecureLinkFailure.wrongCode,
      left == 0
          ? 'the link or the code is wrong; the invitation is burnt now'
          : 'the link or the code is wrong; $left tries are left',
      reason: reason,
      left: left,
    ),
    'burnt' || 'used' || 'revoked' || 'expired' || 'unknown' =>
      TomSecureLinkException(TomSecureLinkFailure.closed, switch (reason) {
        'burnt' => 'the invitation is burnt (too many wrong codes)',
        'used' => 'the invitation was used already',
        'revoked' => 'the invitation was revoked',
        'expired' => 'the invitation expired',
        _ => 'the server does not know the invitation',
      }, reason: reason),
    'version' => TomSecureLinkException(
      TomSecureLinkFailure.version,
      'the server speaks another invitation version',
      reason: reason,
    ),
    _ => TomSecureLinkException(
      TomSecureLinkFailure.protocol,
      'the server refused: $reason',
      reason: reason,
    ),
  };
}

/// What the device got from a redemption.
final class TomInvitationRedeemed {
  TomInvitationRedeemed._(this.serverIdentity, this.session, this.enrolled);

  /// The server's public identity key (ML-DSA-65 + Ed25519), proven under
  /// the link's fingerprint.
  final Uint8List serverIdentity;

  /// The confirmed session.
  final TomHybridSession session;

  /// The server's `enrolled` answer (its members, `op` included).
  final Map<String, Object?> enrolled;
}

/// The device's side (SPAKE2's A): redeems [link] with the code in its
/// normal form [normalCode] over [frames], and once the server proved the
/// link's identity key sends [enrol] (the application's members) as
/// `{...enrol, op: enrol}`. Throws [TomSecureLinkException]: `wrongCode`
/// (with the tries left), `closed`, `impostor` (a server that does not
/// hold the invitation, or not the identity key the link names),
/// `refused` (the enrolment), `protocol`. [x] and [kemSeed] fix the random
/// values (tests only).
Future<TomInvitationRedeemed> tomInvitationRedeem(
  TomHandshakeFrames frames, {
  required TomInvitationProtocol protocol,
  required TomInvitationLink link,
  required String normalCode,
  required Map<String, Object?> enrol,
  Duration timeout = const Duration(seconds: 30),
  BigInt? x,
  Uint8List? kemSeed,
}) async {
  final io = TomHandshakeIo(frames, timeout: timeout, refusal: _refusal);
  io.sendPlain({'op': 'hello', 'version': protocol.version});
  final hello = await io.plain('hello');
  if (hello['version'] != protocol.version) {
    throw const TomSecureLinkException(
      TomSecureLinkFailure.version,
      'the server speaks another invitation version',
    );
  }
  final spake = TomSpake2.a(
    protocol.w(link.secretBytes, normalCode),
    a: utf8.encode(protocol.deviceIdentity),
    b: protocol.serverIdentity(link.invitation),
    aad: protocol.labels.aad,
    x: x,
  );
  final keys = tomSpake2Finish(spake, hello['message']);
  io
    ..sendPlain({'op': 'message', 'message': base64.encode(spake.message)})
    ..sendPlain({'op': 'confirm', 'mac': base64.encode(keys.confirmA)});
  final confirm = await io.plain('confirm');
  if (!tomConstantTimeBytesEquals(
    tomBase64Member(confirm['mac']),
    keys.confirmB,
  )) {
    // Only the holder of w answers cB: a server that does not hold the
    // invitation (or holds another) is caught here.
    throw const TomSecureLinkException(
      TomSecureLinkFailure.impostor,
      'the server did not prove the invitation',
      reason: 'service_impostor',
    );
  }
  final session = await tomHybridSideA(
    io,
    keys,
    protocol.labels,
    kemSeed: kemSeed,
  );
  final server = await io.sealed(session.key, 'B', 'server');
  final identity = tomBase64Member(server['identity']);
  final signature = tomBase64Member(server['signature']);
  if (tomKeyFingerprint(identity) != link.fingerprint ||
      identity.length != MlDsa65Ed25519.publicKeyLength ||
      !await MlDsa65Ed25519.verify(
        session.transcriptHash,
        signature,
        identity,
        context: Uint8List.fromList(utf8.encode(protocol.serverContext)),
      )) {
    throw const TomSecureLinkException(
      TomSecureLinkFailure.impostor,
      'the server did not prove the identity key the link names',
      reason: 'service_impostor',
    );
  }
  io.seal(session.key, 'A', {...enrol, 'op': 'enrol'});
  final answer = await io.sealed(session.key, 'B', null);
  if (answer['op'] == 'refused') {
    throw TomSecureLinkException(
      TomSecureLinkFailure.refused,
      'the server refused the enrolment: ${answer['reason']}'
      '${answer['message'] == null ? '' : ' (${answer['message']})'}',
      reason: '${answer['reason']}',
    );
  }
  if (answer['op'] != 'enrolled') {
    throw TomSecureLinkException.protocol(
      'expected enrolled, got ${answer['op']}',
    );
  }
  return TomInvitationRedeemed._(identity, session, answer);
}

/// What the server decided on an enrolment: [enrolled] (the answer's
/// members) or a refusal [reason] with a [message].
final class TomInvitationDecision {
  /// The device was admitted.
  const TomInvitationDecision.enrolled(Map<String, Object?> this.enrolled)
    : reason = null,
      message = null;

  /// The device was not admitted; the invitation stays open.
  const TomInvitationDecision.refused(String this.reason, [this.message])
    : enrolled = null;

  /// The answer, without `op`.
  final Map<String, Object?>? enrolled;

  /// The refusal's reason.
  final String? reason;

  /// For people.
  final String? message;
}

/// What the server's side needs from the invitation's holder.
abstract interface class TomInvitationHolder {
  /// Why the invitation cannot be redeemed now (`burnt`, `used`,
  /// `revoked`, `expired`, `unknown`), or null when it is open.
  Future<String?> closedReason();

  /// The password scalar the server keeps ([TomInvitationProtocol.w]).
  Future<BigInt> w();

  /// Counts a wrong confirmation; answers the tries left (0: burnt now).
  Future<int> wrongCode();

  /// The server's public identity key (ML-DSA-65 + Ed25519).
  Uint8List get identity;

  /// The composite signature of [transcriptHash] under the protocol's
  /// [TomInvitationProtocol.serverContext].
  Future<Uint8List> sign(Uint8List transcriptHash);

  /// Decides the device's `enrol` message.
  Future<TomInvitationDecision> enrol(Map<String, Object?> enrol);
}

/// The server's side (SPAKE2's B) of one redemption of [invitation], held
/// by [holder], over [frames]. Answers the decision once the device reached
/// the enrolment; throws [TomSecureLinkException] when it did not. [y] and
/// [encapsulate] fix the random values (tests only).
Future<TomInvitationDecision> tomInvitationServe(
  TomHandshakeFrames frames, {
  required TomInvitationProtocol protocol,
  required String invitation,
  required TomInvitationHolder holder,
  Duration timeout = const Duration(seconds: 30),
  BigInt? y,
  MlKem768Encapsulation Function(Uint8List ek)? encapsulate,
}) async {
  final io = TomHandshakeIo(frames, timeout: timeout, refusal: _refusal);
  final hello = await io.plain('hello');
  if (hello['version'] != protocol.version) {
    io.sendPlain({'op': 'error', 'reason': 'version'});
    throw const TomSecureLinkException(
      TomSecureLinkFailure.version,
      'the device speaks another invitation version',
    );
  }
  final closed = await holder.closedReason();
  if (closed != null) {
    io.sendPlain({'op': 'error', 'reason': closed});
    throw TomSecureLinkException(
      TomSecureLinkFailure.closed,
      'the invitation is not open ($closed)',
      reason: closed,
    );
  }
  final spake = TomSpake2.b(
    await holder.w(),
    a: utf8.encode(protocol.deviceIdentity),
    b: protocol.serverIdentity(invitation),
    aad: protocol.labels.aad,
    y: y,
  );
  io.sendPlain({
    'op': 'hello',
    'version': protocol.version,
    'message': base64.encode(spake.message),
  });
  final keys = tomSpake2Finish(spake, (await io.plain('message'))['message']);
  final confirm = await io.plain('confirm');
  if (!tomConstantTimeBytesEquals(
    tomBase64Member(confirm['mac']),
    keys.confirmA,
  )) {
    final left = await holder.wrongCode();
    io.sendPlain({'op': 'error', 'reason': 'wrong_code', 'left': left});
    throw TomSecureLinkException(
      TomSecureLinkFailure.wrongCode,
      'the device did not prove the code',
      reason: 'wrong_code',
      left: left,
    );
  }
  io.sendPlain({'op': 'confirm', 'mac': base64.encode(keys.confirmB)});
  final session = await tomHybridSideB(
    io,
    keys,
    protocol.labels,
    encapsulate: encapsulate,
  );
  io.seal(session.key, 'B', {
    'op': 'server',
    'identity': base64.encode(holder.identity),
    'signature': base64.encode(await holder.sign(session.transcriptHash)),
  });
  final enrol = await io.sealed(session.key, 'A', 'enrol');
  final decision = await holder.enrol(enrol);
  final enrolled = decision.enrolled;
  io.seal(
    session.key,
    'B',
    enrolled != null
        ? {...enrolled, 'op': 'enrolled'}
        : {
            'op': 'refused',
            'reason': decision.reason,
            'message': ?decision.message,
          },
  );
  return decision;
}
