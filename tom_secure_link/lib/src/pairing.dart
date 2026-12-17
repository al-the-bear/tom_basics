/// Pairing two devices by a short code one of them shows and the other's
/// user types: SPAKE2 over the code, the ML-KEM-768 exchange inside it, and
/// the session key mixing both ([TomHybridSession]). What the two devices
/// then exchange under the session key — keys, a bundle — is the
/// application's: it continues on the returned [TomPairing.io].
///
/// The receiving side connects and is SPAKE2's A; the giving side, which
/// shows the code, is B. Each side's SPAKE2 identity is the device name it
/// sends first (the receiver's with its role, when it pairs in one).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:tom_crypto/tom_crypto.dart' show tomConstantTimeBytesEquals;
import 'package:tom_pqc/tom_pqc.dart' show MlKem768Encapsulation;

import 'channel.dart';
import 'errors.dart';
import 'hybrid.dart';
import 'spake2.dart';
import 'words.dart';

/// The letters of a relay's join ticket in a pairing code: the alphabet
/// without i, l and o, which read like 1 and 0.
const String tomPairingTicketLetters = 'abcdefghjkmnpqrstuvwxyz';

/// A pairing code: `<number>[<ticket>]-<word>-<word>[-<word>]` (e.g.
/// `7-guitar-orbit`): the number 1..999 finds the giving side (e.g. in its
/// mDNS record); the words come from [wordList]. Three words (24 bits)
/// where a stranger can reach the exchange first, e.g. through a relay; a
/// relay's join ticket — four letters it checks before it lets a device
/// onto the nameplate — follows the number.
final class TomPairingCode {
  /// The code of [number], [words] (two or three) and [ticket], if any.
  TomPairingCode(
    this.number,
    this.words, {
    this.ticket,
    this.wordList = tomPairingWords,
  }) {
    if (number < 1 || number > 999) {
      throw ArgumentError.value(number, 'number', '1..999');
    }
    if (words.length < 2 || words.length > 3) {
      throw ArgumentError.value(words, 'words', 'two or three');
    }
    if (ticket != null && !_ticketPattern.hasMatch(ticket!)) {
      throw ArgumentError.value(ticket, 'ticket', 'four ticket letters');
    }
  }

  /// A fresh random code: [wordCount] words (2, or 3 for a code a stranger
  /// may try first), the relay's [ticket] when there is one.
  factory TomPairingCode.generate({
    int wordCount = 2,
    String? ticket,
    List<String> wordList = tomPairingWords,
    Random? random,
  }) {
    final r = random ?? Random.secure();
    return TomPairingCode(
      1 + r.nextInt(999),
      [
        for (var i = 0; i < wordCount; i++)
          wordList[r.nextInt(wordList.length)],
      ],
      ticket: ticket,
      wordList: wordList,
    );
  }

  /// A fresh three-word code for the relay [nameplate] (the number, and the
  /// join ticket after it). Throws [FormatException] for anything else.
  factory TomPairingCode.relayed(
    String nameplate, {
    List<String> wordList = tomPairingWords,
    Random? random,
  }) {
    final m = _nameplatePattern.firstMatch(nameplate);
    final number = m == null ? null : int.parse(m[1]!);
    if (number == null || number < 1 || number > 999) {
      throw FormatException('not a pairing nameplate: $nameplate');
    }
    final r = random ?? Random.secure();
    return TomPairingCode(
      number,
      [for (var i = 0; i < 3; i++) wordList[r.nextInt(wordList.length)]],
      ticket: m![2],
      wordList: wordList,
    );
  }

  /// The code typed as [text]: spaces and case do not matter. Throws
  /// [FormatException] for anything else.
  factory TomPairingCode.parse(
    String text, {
    List<String> wordList = tomPairingWords,
  }) {
    final parts = text
        .trim()
        .toLowerCase()
        .split(RegExp(r'[\s-]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final m = parts.isEmpty ? null : _nameplatePattern.firstMatch(parts.first);
    final number = m == null ? null : int.parse(m[1]!);
    final words = parts.skip(1).toList();
    if (number == null ||
        number < 1 ||
        number > 999 ||
        words.length < 2 ||
        words.length > 3 ||
        !words.every(wordList.contains)) {
      throw FormatException('not a pairing code: $text');
    }
    return TomPairingCode(number, words, ticket: m![2], wordList: wordList);
  }

  static final _nameplatePattern = RegExp(
    '^([0-9]{1,3})([$tomPairingTicketLetters]{4})?\$',
  );
  static final _ticketPattern = RegExp('^[$tomPairingTicketLetters]{4}\$');

  /// The number.
  final int number;

  /// The words.
  final List<String> words;

  /// The relay's join ticket, or null.
  final String? ticket;

  /// The word list the words come from.
  final List<String> wordList;

  /// The nameplate a relay knows the pairing by: the number and the ticket.
  String get relayNameplate => '$number${ticket ?? ''}';

  /// The code as text.
  String get text => '$relayNameplate-${words.join('-')}';

  /// SPAKE2's password scalar of the code under [labels]
  /// ([tomSpake2PasswordScalar] of [text], salt [TomHybridLabels.codeSalt]).
  BigInt w(TomHybridLabels labels) =>
      tomSpake2PasswordScalar(utf8.encode(text), labels.codeSalt);

  @override
  String toString() => text;
}

/// A pairing's protocol: its [labels] and [version].
final class TomPairingProtocol {
  /// The protocol of [labels] at [version].
  const TomPairingProtocol({required this.labels, this.version = 1});

  /// The labels (e.g. `TomHybridLabels.fromPrefix('acme-pair')`).
  final TomHybridLabels labels;

  /// The version each side's `hello` carries.
  final int version;
}

/// A finished pairing handshake: the other device, the session key, and the
/// exchange to go on with under it ([io], sealed frames, the receiver
/// sealing as `A`, the giver as `B`).
final class TomPairing {
  TomPairing._(this.peer, this.role, this.session, this.io);

  /// The other device's name.
  final String peer;

  /// On the giving side: the role the receiver paired in, or null.
  final String? role;

  /// The confirmed session.
  final TomHybridSession session;

  /// The exchange, for the application's payload.
  final TomHandshakeIo io;
}

TomSecureLinkException _pairingRefusal(Map<String, Object?> m) =>
    switch (m['reason']) {
      'wrong_code' => const TomSecureLinkException(
        TomSecureLinkFailure.wrongCode,
        'wrong code: a new one is needed',
        reason: 'wrong_code',
      ),
      'version' => const TomSecureLinkException(
        TomSecureLinkFailure.version,
        'the other device refused: version',
        reason: 'version',
      ),
      final reason => TomSecureLinkException(
        TomSecureLinkFailure.protocol,
        'the other device refused: $reason',
        reason: '$reason',
      ),
    };

/// The receiving side's SPAKE2 identity: its name, and its role after a
/// newline, so a role changed on the way fails the key confirmation.
List<int> _identityOf(String device, String? role) =>
    utf8.encode(role == null ? device : '$device\n$role');

/// The receiving side (SPAKE2's A) of a pairing over [frames]: sends
/// `hello` with its [device] name, the [purpose] and [role] it pairs for,
/// runs SPAKE2 over [code], the ML-KEM exchange and the session
/// confirmation. [x] and [kemSeed] fix the random values (tests only).
/// Throws [TomSecureLinkException].
Future<TomPairing> tomPairingReceive(
  TomHandshakeFrames frames, {
  required TomPairingProtocol protocol,
  required TomPairingCode code,
  required String device,
  String? purpose,
  String? role,
  Duration timeout = const Duration(seconds: 30),
  BigInt? x,
  Uint8List? kemSeed,
}) async {
  final io = TomHandshakeIo(frames, timeout: timeout, refusal: _pairingRefusal);
  // The giving side's name is known only from its answer: A's SPAKE2
  // message depends on both identities, so A sends its name first.
  io.sendPlain({
    'op': 'hello',
    'version': protocol.version,
    'device': device,
    'purpose': ?purpose,
    'role': ?role,
  });
  final hello = await io.plain('hello');
  if (hello['version'] != protocol.version) {
    throw const TomSecureLinkException(
      TomSecureLinkFailure.version,
      'the other device speaks another pairing version',
    );
  }
  if (hello['purpose'] != purpose) {
    throw const TomSecureLinkException.protocol(
      'the other side pairs for another purpose',
    );
  }
  final giver = hello['device'];
  if (giver is! String || giver.isEmpty) {
    throw const TomSecureLinkException.protocol('no device name');
  }
  final spake = TomSpake2.a(
    code.w(protocol.labels),
    aad: protocol.labels.aad,
    a: _identityOf(device, role),
    b: utf8.encode(giver),
    x: x,
  );
  io.sendPlain({'op': 'message', 'message': base64.encode(spake.message)});
  final keys = tomSpake2Finish(spake, hello['message']);
  io.sendPlain({'op': 'confirm', 'mac': base64.encode(keys.confirmA)});
  final confirm = await io.plain('confirm');
  if (!tomConstantTimeBytesEquals(
    tomBase64Member(confirm['mac']),
    keys.confirmB,
  )) {
    throw const TomSecureLinkException(
      TomSecureLinkFailure.wrongCode,
      'the other device did not prove the code',
    );
  }
  final session = await tomHybridSideA(
    io,
    keys,
    protocol.labels,
    kemSeed: kemSeed,
  );
  return TomPairing._(giver, role, session, io);
}

/// The giving side (SPAKE2's B, which shows [code]) of a pairing over
/// [frames]: reads the receiver's `hello` — refusing another version,
/// another [purpose] or a role not in [roles] with an `error` frame — and
/// answers with its [device] name and SPAKE2 message; checks the
/// receiver's confirmation (a wrong one: `error` `wrong_code`), runs the
/// ML-KEM exchange and the session confirmation. [y] and [encapsulate] fix
/// the random values (tests only). Throws [TomSecureLinkException].
Future<TomPairing> tomPairingGive(
  TomHandshakeFrames frames, {
  required TomPairingProtocol protocol,
  required TomPairingCode code,
  required String device,
  String? purpose,
  Set<String> roles = const {},
  Duration timeout = const Duration(seconds: 30),
  BigInt? y,
  MlKem768Encapsulation Function(Uint8List ek)? encapsulate,
}) async {
  final io = TomHandshakeIo(frames, timeout: timeout, refusal: _pairingRefusal);
  final hello = await io.plain('hello');
  if (hello['version'] != protocol.version) {
    io.sendPlain({'op': 'error', 'reason': 'version'});
    throw const TomSecureLinkException(
      TomSecureLinkFailure.version,
      'the other device speaks another pairing version',
    );
  }
  if (hello['purpose'] != purpose) {
    io.sendPlain({'op': 'error', 'reason': 'purpose'});
    throw const TomSecureLinkException.protocol(
      'the other side pairs for another purpose',
    );
  }
  final receiver = hello['device'];
  if (receiver is! String || receiver.isEmpty) {
    throw const TomSecureLinkException.protocol('no device name');
  }
  final role = hello['role'];
  if (role != null && (role is! String || !roles.contains(role))) {
    io.sendPlain({'op': 'error', 'reason': 'role'});
    throw const TomSecureLinkException.protocol(
      'the other side pairs in a role this device does not know',
    );
  }
  final spake = TomSpake2.b(
    code.w(protocol.labels),
    aad: protocol.labels.aad,
    a: _identityOf(receiver, role as String?),
    b: utf8.encode(device),
    y: y,
  );
  io.sendPlain({
    'op': 'hello',
    'version': protocol.version,
    'device': device,
    'purpose': ?purpose,
    'message': base64.encode(spake.message),
  });
  final keys = tomSpake2Finish(spake, (await io.plain('message'))['message']);
  final confirm = await io.plain('confirm');
  if (!tomConstantTimeBytesEquals(
    tomBase64Member(confirm['mac']),
    keys.confirmA,
  )) {
    io.sendPlain({'op': 'error', 'reason': 'wrong_code'});
    throw const TomSecureLinkException(
      TomSecureLinkFailure.wrongCode,
      'wrong code: a new one is needed',
      reason: 'wrong_code',
    );
  }
  io.sendPlain({'op': 'confirm', 'mac': base64.encode(keys.confirmB)});
  final session = await tomHybridSideB(
    io,
    keys,
    protocol.labels,
    encapsulate: encapsulate,
  );
  return TomPairing._(receiver, role, session, io);
}
