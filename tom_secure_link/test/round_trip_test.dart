/// The handshakes and links end to end over real channels: pairing and the
/// KK link over a TCP socket, the NK stream and an invitation over
/// WebSockets; a wrong code or key refused, rekeying, frames that are
/// replayed or reflected.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_secure_link/io.dart';
import 'package:tom_secure_link/tom_secure_link.dart';

import 'support.dart';

final _pairing = TomPairingProtocol(
  labels: TomHybridLabels.fromPrefix('demo-pair'),
);
const _kkName = 'demo-link-v1_KK-hybrid_25519+MLKEM768_ChaChaPoly_SHA256';
const _nkName = 'demo-tunnel-v1_NK-hybrid_25519+MLKEM768_ChaChaPoly_SHA256';

/// [future]'s value or error, caught at once: a side that fails before the
/// test awaits it is no uncaught error.
Future<Object?> _settle(Future<Object?> future) =>
    future.then<Object?>((v) => v, onError: (Object e) => e);

TypeMatcher<TomSecureLinkException> _failed(TomSecureLinkFailure failure) =>
    isA<TomSecureLinkException>().having((e) => e.failure, 'f', failure);

Matcher _failure(TomSecureLinkFailure failure) => throwsA(
  isA<TomSecureLinkException>().having((e) => e.failure, 'f', failure),
);

void main() {
  group('pairing over a socket', () {
    test(
      'RT-PAIR-1: both sides agree and go on under the session key',
      () async {
        final (receiver, giver) = await socketPair();
        final code = TomPairingCode.generate();
        final typed = TomPairingCode.parse(code.text.toUpperCase());
        final given = tomPairingGive(
          TomFramedChannel(giver),
          protocol: _pairing,
          code: code,
          device: 'desk',
          roles: {'server'},
        );
        final received = await tomPairingReceive(
          TomFramedChannel(receiver),
          protocol: _pairing,
          code: typed,
          device: 'laptop',
          role: 'server',
        );
        final gave = await given;
        expect(received.peer, 'desk');
        expect(gave.peer, 'laptop');
        expect(gave.role, 'server');
        expect(received.session.key, gave.session.key);
        // The application's payload continues on the same sealed frames.
        gave.io.seal(gave.session.key, 'B', {'op': 'bundle', 'n': 1});
        final bundle = await received.io.sealed(
          received.session.key,
          'B',
          'bundle',
        );
        expect(bundle['n'], 1);
        await receiver.close();
        await giver.close();
      },
    );

    test('RT-PAIR-2: a wrong code fails both sides as wrongCode', () async {
      final (receiver, giver) = await socketPair();
      final code = TomPairingCode(7, ['guitar', 'orbit']);
      final given = tomPairingGive(
        TomFramedChannel(giver),
        protocol: _pairing,
        code: code,
        device: 'desk',
      );
      final received = tomPairingReceive(
        TomFramedChannel(receiver),
        protocol: _pairing,
        code: TomPairingCode(7, ['guitar', 'otter']),
        device: 'laptop',
      );
      final results = await Future.wait([_settle(given), _settle(received)]);
      expect(results[0], _failed(TomSecureLinkFailure.wrongCode));
      expect(results[1], _failed(TomSecureLinkFailure.wrongCode));
      await receiver.close();
      await giver.close();
    });

    test('RT-PAIR-3: another purpose, role or protocol is refused', () async {
      Future<void> refused({
        String? purpose,
        String? role,
        TomPairingProtocol? receiverProtocol,
        required TomSecureLinkFailure failure,
      }) async {
        final (a, b) = MemoryFrames.pair();
        final code = TomPairingCode(3, ['acid', 'acorn']);
        final given = tomPairingGive(
          b,
          protocol: _pairing,
          code: code,
          device: 'desk',
          timeout: const Duration(seconds: 2),
        );
        final received = tomPairingReceive(
          a,
          protocol: receiverProtocol ?? _pairing,
          code: code,
          device: 'laptop',
          purpose: purpose,
          role: role,
          timeout: const Duration(seconds: 2),
        );
        final results = await Future.wait([_settle(given), _settle(received)]);
        expect(results[0], isA<TomSecureLinkException>());
        expect(results[1], _failed(failure));
      }

      await refused(
        purpose: 'remote-admin',
        failure: TomSecureLinkFailure.protocol,
      );
      await refused(role: 'server', failure: TomSecureLinkFailure.protocol);
      // Another protocol's labels fail the key confirmation.
      await refused(
        receiverProtocol: TomPairingProtocol(
          labels: TomHybridLabels.fromPrefix('other-pair'),
        ),
        failure: TomSecureLinkFailure.wrongCode,
      );
      await refused(
        receiverProtocol: TomPairingProtocol(
          labels: _pairing.labels,
          version: 2,
        ),
        failure: TomSecureLinkFailure.version,
      );
    });

    test('RT-PAIR-4: codes parse, format and refuse what is no code', () {
      final code = TomPairingCode.parse(' 7KQFM Guitar orbit-MAPLE ');
      expect(code.text, '7kqfm-guitar-orbit-maple');
      expect(code.relayNameplate, '7kqfm');
      expect(TomPairingCode.relayed('12abcd').words, hasLength(3));
      for (final bad in [
        '0-acid-acorn',
        '7-acid',
        '7-acid-notaword',
        '7il-a-b',
      ]) {
        expect(() => TomPairingCode.parse(bad), throwsFormatException);
      }
    });
  });

  group('the KK link over a socket', () {
    test('RT-KK-1: messages both ways, rekeyed every three frames', () async {
      final a = await TomLinkKey.generate();
      final b = await TomLinkKey.generate();
      final (left, right) = await socketPair();
      final accepted = TomKkLink.accept(
        right,
        me: b,
        candidates: [(await TomLinkKey.generate()).publicKey, a.publicKey],
        protocolName: _kkName,
        answer: (index, payload) {
          expect(utf8.decode(payload), 'from a');
          return utf8.encode('from b');
        },
      );
      final connected = await TomKkLink.connect(
        left,
        me: a,
        peer: b.publicKey,
        protocolName: _kkName,
        payload: utf8.encode('from a'),
      );
      final responder = await accepted;
      expect(responder.peerIndex, 1);
      expect(utf8.decode(connected.peerPayload), 'from b');
      expect(connected.keys.handshakeHash, responder.keys.handshakeHash);
      connected.rekeyFrames = 3;
      responder.rekeyFrames = 3;
      final atB = StreamIterator(responder.messages);
      final atA = StreamIterator(connected.messages);
      for (var i = 0; i < 10; i++) {
        unawaited(connected.send(utf8.encode('a$i')));
        unawaited(responder.send(utf8.encode('b$i')));
        expect(await atB.moveNext(), isTrue);
        expect(utf8.decode(atB.current), 'a$i');
        expect(await atA.moveNext(), isTrue);
        expect(utf8.decode(atA.current), 'b$i');
      }
      await connected.close();
      expect(await atB.moveNext(), isFalse, reason: 'the link ends');
    });

    test('RT-KK-P: a prologue both sides hash completes; another, or one '
        'side without it, is refused', () async {
      final a = await TomLinkKey.generate();
      final b = await TomLinkKey.generate();
      Future<(Object?, Object?)> run(List<int>? mine, List<int>? theirs) async {
        final (left, right) = await socketPair();
        final accepted = _settle(
          TomKkLink.accept(
            right,
            me: b,
            candidates: [a.publicKey],
            protocolName: _kkName,
            answer: (_, _) => const [],
            prologue: theirs,
          ),
        );
        final connected = _settle(
          TomKkLink.connect(
            left,
            me: a,
            peer: b.publicKey,
            protocolName: _kkName,
            payload: const [],
            prologue: mine,
          ),
        );
        return (await connected, await accepted);
      }

      final same = await run(utf8.encode('realm-a'), utf8.encode('realm-a'));
      expect(same.$1, isA<TomKkLink>());
      expect(same.$2, isA<TomKkLink>());
      await (same.$1! as TomKkLink).close();
      for (final (mine, theirs) in [
        (utf8.encode('realm-a'), utf8.encode('realm-b')),
        (utf8.encode('realm-a'), null),
        (null, utf8.encode('realm-a')),
      ]) {
        final r = await run(mine, theirs);
        expect(r.$1, _failed(TomSecureLinkFailure.protocol));
        expect(r.$2, _failed(TomSecureLinkFailure.protocol));
      }
    });

    test('RT-KK-2: an initiator with an unrecorded key is refused', () async {
      final a = await TomLinkKey.generate();
      final b = await TomLinkKey.generate();
      final (left, right) = await socketPair();
      final accepted = _settle(
        TomKkLink.accept(
          right,
          me: b,
          candidates: [(await TomLinkKey.generate()).publicKey],
          protocolName: _kkName,
          answer: (_, _) => const [],
        ),
      );
      final connected = TomKkLink.connect(
        left,
        me: a,
        peer: b.publicKey,
        protocolName: _kkName,
        payload: const [],
      );
      await expectLater(connected, _failure(TomSecureLinkFailure.protocol));
      expect(await accepted, _failed(TomSecureLinkFailure.protocol));
    });

    test('RT-KK-3: a responder that does not hold the key is caught', () async {
      final a = await TomLinkKey.generate();
      final b = await TomLinkKey.generate();
      final impostor = await TomLinkKey.generate();
      final (left, right) = await socketPair();
      final accepted = _settle(
        TomKkLink.accept(
          right,
          me: impostor,
          candidates: [a.publicKey],
          protocolName: _kkName,
          answer: (_, _) => const [],
        ),
      );
      final connected = TomKkLink.connect(
        left,
        me: a,
        peer: b.publicKey,
        protocolName: _kkName,
        payload: const [],
      );
      await expectLater(connected, throwsA(isA<TomSecureLinkException>()));
      expect(await accepted, isA<TomSecureLinkException>());
    });

    test('RT-KK-4: an initiator under the previous key is answered', () async {
      final a = await TomLinkKey.generate();
      final old = await TomLinkKey.generate();
      final fresh = await TomLinkKey.generate();
      final (left, right) = await socketPair();
      final accepted = TomKkLink.accept(
        right,
        me: fresh,
        previousMe: old,
        candidates: [a.publicKey],
        protocolName: _kkName,
        answer: (_, _) => const [],
      );
      final connected = await TomKkLink.connect(
        left,
        me: a,
        peer: old.publicKey,
        protocolName: _kkName,
        payload: const [],
      );
      expect((await accepted).underPreviousKey, isTrue);
      await connected.close();
    });

    test('RT-KK-5: another protocol name never completes', () async {
      final a = await TomLinkKey.generate();
      final b = await TomLinkKey.generate();
      final m1 = await TomKkInitiator(
        a,
        b.publicKey,
        protocolName: _kkName,
      ).writeMessage1(const []);
      await expectLater(
        TomKkResponder(
          b,
          a.publicKey,
          protocolName: 'other-v1_KK',
        ).readMessage1(m1),
        _failure(TomSecureLinkFailure.protocol),
      );
    });
  });

  group('the NK stream over a WebSocket', () {
    test('RT-NK-1: plaintext both ways, large writes in pieces', () async {
      final server = await TomLinkKey.fromXWingSeed(Uint8List(32)..[0] = 9);
      expect(server.publicKey.toXWing(), hasLength(1216));
      expect(
        TomLinkPublicKey.fromXWing(
          server.publicKey.toXWing(),
        ).sameAs(server.publicKey),
        isTrue,
      );
      final (client, other) = await webSocketPair();
      final accepted = TomNkStream.accept(
        TomWebSocketChannel(other),
        me: server,
        protocolName: _nkName,
        answer: (payload) => utf8.encode('{"server":"s1"}'),
      );
      final stream = await TomNkStream.connect(
        TomWebSocketChannel(client),
        responder: server.publicKey,
        protocolName: _nkName,
        payload: utf8.encode('{"protocol":1}'),
        check: (p) {
          if (jsonDecode(utf8.decode(p))['server'] != 's1') {
            throw const TomSecureLinkException.protocol('another server');
          }
        },
      );
      final at = await accepted;
      expect(utf8.decode(at.peerPayload), '{"protocol":1}');
      final big = Uint8List.fromList([
        for (var i = 0; i < 200000; i++) i % 251,
      ]);
      final got = BytesBuilder();
      final done = Completer<void>();
      at.plaintext.listen((chunk) {
        got.add(chunk);
        if (got.length == big.length) done.complete();
      });
      await stream.write(big);
      await done.future;
      expect(got.toBytes(), big);
      final back = StreamIterator(stream.plaintext);
      await at.write(utf8.encode('pong'));
      expect(await back.moveNext(), isTrue);
      expect(utf8.decode(back.current), 'pong');
      await stream.close();
      await at.close();
    });

    test('RT-NK-2: a server without the key is caught', () async {
      final server = await TomLinkKey.generate();
      final impostor = await TomLinkKey.generate();
      final (client, other) = await webSocketPair();
      final accepted = _settle(
        TomNkStream.accept(
          TomWebSocketChannel(other),
          me: impostor,
          protocolName: _nkName,
          answer: (_) => const [],
        ),
      );
      await expectLater(
        TomNkStream.connect(
          TomWebSocketChannel(client),
          responder: server.publicKey,
          protocolName: _nkName,
          payload: const [],
          timeout: const Duration(seconds: 3),
        ),
        throwsA(isA<TomSecureLinkException>()),
      );
      expect(await accepted, isA<TomSecureLinkException>());
    });
  });

  group('an invitation over WebSocket messages', () {
    final protocol = TomInvitationProtocol.fromPrefix('demo-invite');

    Future<(TomInvitationLink, String, _Holder)> invitation() async {
      final identity = await TestIdentity.generate();
      final secret = tomInvitationNewSecret();
      final link = TomInvitationLink(
        scheme: protocol.scheme,
        via: TomInvitationVia.direct,
        address: 'https://demo.example.org',
        invitation: tomInvitationNewId(),
        fingerprint: tomKeyFingerprint(identity.publicKey),
        secret: secret,
      );
      final code = tomInvitationCode(tomInvitationNewCode(), const {})!;
      return (
        TomInvitationLink.parse(link.text, scheme: protocol.scheme),
        code,
        _Holder(identity, protocol, protocol.w(link.secretBytes, code)),
      );
    }

    Future<(Future<Object?>, Future<Object?>)> run(
      TomInvitationLink link,
      String code,
      TomInvitationHolder holder,
    ) async {
      final (client, other) = await webSocketPair();
      final served = _settle(
        tomInvitationServe(
          TomWebSocketFrames(other),
          protocol: protocol,
          invitation: link.invitation,
          holder: holder,
          timeout: const Duration(seconds: 5),
        ),
      );
      final redeemed = _settle(
        tomInvitationRedeem(
          TomWebSocketFrames(client),
          protocol: protocol,
          link: link,
          normalCode: code,
          enrol: {'device': 'mbp'},
          timeout: const Duration(seconds: 5),
        ),
      );
      return (served, redeemed);
    }

    test('RT-INV-1: redeemed: the server proved its identity key', () async {
      final (link, code, holder) = await invitation();
      final (served, redeemed) = await run(link, code, holder);
      final got = (await redeemed)! as TomInvitationRedeemed;
      expect(((await served)! as TomInvitationDecision).enrolled, {
        'client': 'acme',
      });
      expect(got.serverIdentity, holder.identity);
      expect(got.enrolled['op'], 'enrolled');
    });

    test('RT-INV-2: a wrong code counts down the tries', () async {
      final (link, code, holder) = await invitation();
      final wrong = code == '11111111' ? '22222222' : '11111111';
      final (served, redeemed) = await run(link, wrong, holder);
      expect(
        await redeemed,
        _failed(
          TomSecureLinkFailure.wrongCode,
        ).having((e) => e.left, 'left', 4),
      );
      expect(await served, _failed(TomSecureLinkFailure.wrongCode));
    });

    test('RT-INV-3: a closed invitation, a refusal, an impostor', () async {
      final (link, code, holder) = await invitation();
      holder.closed = 'used';
      var (served, redeemed) = await run(link, code, holder);
      expect(await redeemed, _failed(TomSecureLinkFailure.closed));
      expect(await served, _failed(TomSecureLinkFailure.closed));

      holder
        ..closed = null
        ..refuse = true;
      (served, redeemed) = await run(link, code, holder);
      expect(await redeemed, _failed(TomSecureLinkFailure.refused));
      expect(((await served)! as TomInvitationDecision).reason, 'policy');

      // The link names another identity key than the server proves.
      final (other, _, _) = await invitation();
      final misnamed = TomInvitationLink(
        scheme: link.scheme,
        via: link.via,
        address: link.address,
        invitation: link.invitation,
        fingerprint: other.fingerprint,
        secret: link.secret,
      );
      holder.refuse = false;
      (served, redeemed) = await run(misnamed, code, holder);
      expect(await redeemed, _failed(TomSecureLinkFailure.impostor));
      expect(await served, isA<TomSecureLinkException>());
    });
  });

  test('RT-SEAL-1: sealed frames replayed, reordered or reflected stay '
      'shut', () {
    final key = Uint8List(32)..[1] = 7;
    final out = TomSealedFrames();
    final f0 = out.seal(key, 'A', {'op': 'x', 'n': 0});
    final f1 = out.seal(key, 'A', {'op': 'x', 'n': 1});
    expect(() => TomSealedFrames().open(key, 'A', f1), throwsFormatException);
    expect(() => TomSealedFrames().open(key, 'B', f0), throwsFormatException);
    final reader = TomSealedFrames();
    expect(reader.open(key, 'A', f0)['n'], 0);
    expect(() => reader.open(key, 'A', f0), throwsFormatException);
  });
}

/// An invitation held by [identity]; [closed] and [refuse] steer it.
final class _Holder implements TomInvitationHolder {
  _Holder(this._identity, this._protocol, this._w);

  final TestIdentity _identity;
  final TomInvitationProtocol _protocol;
  final BigInt _w;
  String? closed;
  bool refuse = false;
  int _tries = 5;

  @override
  Future<String?> closedReason() async => closed;

  @override
  Future<BigInt> w() async => _w;

  @override
  Future<int> wrongCode() async => --_tries;

  @override
  Uint8List get identity => _identity.publicKey;

  @override
  Future<Uint8List> sign(Uint8List transcriptHash) =>
      _identity.sign(transcriptHash, _protocol.serverContext);

  @override
  Future<TomInvitationDecision> enrol(Map<String, Object?> enrol) async =>
      refuse
      ? const TomInvitationDecision.refused('policy')
      : const TomInvitationDecision.enrolled({'client': 'acme'});
}
