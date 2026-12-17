/// The package against published and recorded vectors: RFC 9382's SPAKE2
/// vectors, and the Tom Secrets Manager's protocol vectors (its approval
/// link handshake and transport, approval codes, identity words,
/// invitations and offline admission), reproduced byte for byte with the
/// tsm labels as parameters.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_secure_link/tom_secure_link.dart';

import 'support.dart';

const _tsmLink = 'tsm-link-v1_KK-hybrid_25519+MLKEM768_ChaChaPoly_SHA256';

void main() {
  group('SPAKE2 (RFC 9382 Appendix B)', () {
    final vectors = fixture('rfc9382_vectors.json')['vectors']! as List;
    for (final v in vectors.cast<Map>()) {
      test("VEC-SPAKE-1: A='${v['A']}', B='${v['B']}'", () {
        BigInt big(String key) => BigInt.parse(v[key] as String, radix: 16);
        final a = utf8.encode(v['A'] as String);
        final b = utf8.encode(v['B'] as String);
        final sideA = TomSpake2.a(big('w'), a: a, b: b, aad: '', x: big('x'));
        final sideB = TomSpake2.b(big('w'), a: a, b: b, aad: '', y: big('y'));
        expect(hexOf(sideA.message), v['pA']);
        expect(hexOf(sideB.message), v['pB']);
        final keysA = sideA.finish(sideB.message);
        final keysB = sideB.finish(sideA.message);
        for (final keys in [keysA, keysB]) {
          expect(hexOf(keys.tt), v['TT']);
          expect(hexOf(keys.ke), v['Ke']);
          expect(hexOf(keys.confirmA), v['A conf']);
          expect(hexOf(keys.confirmB), v['B conf']);
        }
      });
    }

    test('VEC-SPAKE-2: a message that is no point of P-256 is refused', () {
      final a = TomSpake2.a(BigInt.two, a: const [], b: const [], aad: 'x');
      final valid = TomSpake2.b(
        BigInt.two,
        a: const [],
        b: const [],
        aad: 'x',
      ).message;
      for (final bad in [
        tomHex('04${'00' * 64}'),
        [...valid]..[64] ^= 1,
        valid.sublist(0, 33),
      ]) {
        expect(() => a.finish(bad), throwsFormatException);
      }
    });
  });

  group('tsm approval link (KK hybrid, link_handshake.json)', () {
    final v = fixture('tsm_link_handshake.json');
    final approver = (v['approver']! as Map).cast<String, Object?>();
    final host = (v['host']! as Map).cast<String, Object?>();
    final ar = (v['approverRandom']! as Map).cast<String, Object?>();
    final hr = (v['hostRandom']! as Map).cast<String, Object?>();

    Future<(TomKkInitiator, TomKkResponder)> sides() async {
      final a = await TomLinkKey.fromSeeds(
        b64(approver['x25519Seed']),
        b64(approver['mlKem768Seed']),
      );
      final h = await TomLinkKey.fromSeeds(
        b64(host['x25519Seed']),
        b64(host['mlKem768Seed']),
      );
      expect(base64.encode(a.publicKey.x25519), approver['x25519Public']);
      expect(base64.encode(h.publicKey.mlKem768), host['mlKem768Public']);
      return (
        TomKkInitiator(
          a,
          h.publicKey,
          protocolName: v['protocolName']! as String,
          random: FixedLinkRandom(
            x25519Seed: b64(ar['ephemeralX25519Seed']),
            mlKemSeed: b64(ar['ephemeralMlKem768Seed']),
            coins: [b64(ar['coinsToHostStatic'])],
          ),
        ),
        TomKkResponder(
          h,
          a.publicKey,
          protocolName: v['protocolName']! as String,
          random: FixedLinkRandom(
            x25519Seed: b64(hr['ephemeralX25519Seed']),
            coins: [
              b64(hr['coinsToApproverEphemeral']),
              b64(hr['coinsToApproverStatic']),
            ],
          ),
        ),
      );
    }

    test(
      'VEC-KK-1: both messages, the hashes and the transport keys',
      () async {
        expect(v['protocolName'], _tsmLink);
        final (initiator, responder) = await sides();
        final m1 = await initiator.writeMessage1(
          utf8.encode(v['payload1Text']! as String),
        );
        expect(hexOf(m1), v['message1Hex']);
        expect(hexOf(tomLinkFrame(m1)), v['message1FrameHex']);
        expect(hexOf(initiator.handshakeHash), v['handshakeHashAfterMessage1']);
        expect(
          utf8.decode(await responder.readMessage1(m1)),
          v['payload1Text'],
        );
        final (m2, hostKeys) = await responder.writeMessage2(
          utf8.encode(v['payload2Text']! as String),
        );
        expect(hexOf(m2), v['message2Hex']);
        expect(hexOf(tomLinkFrame(m2)), v['message2FrameHex']);
        final (payload, keys) = await initiator.readMessage2(m2);
        expect(utf8.decode(payload), v['payload2Text']);
        for (final k in [keys, hostKeys]) {
          expect(hexOf(k.handshakeHash), v['handshakeHash']);
          expect(hexOf(k.initiatorToResponder), v['approverToHostKey']);
          expect(hexOf(k.responderToInitiator), v['hostToApproverKey']);
        }
      },
    );

    test('VEC-KK-2: the transport frames, rekey included', () {
      final send = {
        'approver': TomLinkCipher(tomHex(v['approverToHostKey']! as String)),
        'host': TomLinkCipher(tomHex(v['hostToApproverKey']! as String)),
      };
      final receive = {
        'host': TomLinkCipher(tomHex(v['approverToHostKey']! as String)),
        'approver': TomLinkCipher(tomHex(v['hostToApproverKey']! as String)),
      };
      for (final t in (v['transport']! as List).cast<Map>()) {
        final from = t['from'] as String;
        final to = from == 'approver' ? 'host' : 'approver';
        final out = send[from]!;
        expect(out.n, t['n']);
        final c = out.encrypt(utf8.encode(t['plaintext'] as String));
        expect(hexOf(c), t['ciphertextHex']);
        expect(hexOf(tomLinkFrame(c)), t['frameHex']);
        expect(utf8.decode(receive[to]!.decrypt(c)), t['plaintext']);
        if (t['keyAfterRekeyHex'] != null) {
          out.rekey();
          receive[to]!.rekey();
          expect(hexOf(out.key), t['keyAfterRekeyHex']);
        }
      }
    });

    test('VEC-KK-3: the failures the receiver must detect', () async {
      Future<void> refused(Future<Object?> Function(Uint8List m1) read) async {
        final (initiator, _) = await sides();
        final m1 = await initiator.writeMessage1(utf8.encode('{}'));
        await expectLater(read(m1), throwsA(isA<TomSecureLinkException>()));
      }

      // Message 1 with its last byte altered.
      await refused((m1) async {
        final (_, r) = await sides();
        return r.readMessage1(Uint8List.fromList(m1)..[m1.length - 1] ^= 1);
      });
      // Message 1 with its ML-KEM ciphertext altered.
      await refused((m1) async {
        final (_, r) = await sides();
        return r.readMessage1(Uint8List.fromList(m1)..[32 + 1184 + 5] ^= 1);
      });
      // Message 1 from an initiator whose key the responder did not record.
      await refused((m1) async {
        final stranger = await TomLinkKey.generate();
        return TomKkResponder(
          await TomLinkKey.fromSeeds(
            b64(host['x25519Seed']),
            b64(host['mlKem768Seed']),
          ),
          stranger.publicKey,
          protocolName: _tsmLink,
        ).readMessage1(m1);
      });
      // Message 1 truncated.
      await refused((m1) async {
        final (_, r) = await sides();
        return r.readMessage1(m1.sublist(0, 100));
      });
      // A transport frame replayed.
      final key = tomHex(v['approverToHostKey']! as String);
      final c = TomLinkCipher(key).encrypt(utf8.encode('{"op":"ready"}'));
      final receiver = TomLinkCipher(key)..decrypt(c);
      expect(
        () => receiver.decrypt(c),
        throwsA(
          isA<TomSecureLinkException>().having(
            (e) => e.message,
            'message',
            'a frame does not decrypt',
          ),
        ),
      );
    });
  });

  group('tsm approval codes (approval_codes.json)', () {
    final v = fixture('tsm_approval_codes.json');
    const codes = TomApprovalCodes(
      codeLabel: 'tsm-approval-code-v1',
      tokenLabel: 'tsm-code-token-v1',
      decisions: ['once', 'always', 'folder', 'never'],
    );

    test('VEC-CODE-1: codes from request digests', () {
      for (final c in (v['codes']! as List).cast<Map>()) {
        expect(
          codes.code(
            c['host'] as String,
            c['approvalId'] as String,
            tomHex(c['requestDigestHex'] as String),
          ),
          c['code'],
          reason: c['name'] as String,
        );
      }
    });

    test('VEC-CODE-2: tokens and their HMAC input', () {
      for (final t in (v['tokens']! as List).cast<Map>()) {
        final host = t['host'] as String;
        final code = t['code'] as String;
        final decision = t['decision'] as String;
        expect(hexOf(codes.tokenInput(host, code, decision)), t['tagInputHex']);
        expect(
          codes.token(b64(t['tokenKey']), host, code, decision),
          t['token'],
        );
      }
    });

    test('VEC-CODE-3: redemption: only the right token answers', () {
      final r = (v['redeem']! as Map).cast<String, Object?>();
      final waiting = (r['waiting']! as Map).cast<String, String>();
      final keys = [for (final k in r['tokenKeys']! as List) b64(k)];
      for (final c in (r['cases']! as List).cast<Map>()) {
        final match = codes.redeem(
          c['token'] as String,
          waiting.keys,
          keys,
          r['host']! as String,
        );
        final outcome = c['outcome'] as List?;
        expect(
          match == null ? null : [waiting[match.code], match.decision],
          outcome,
          reason: c['name'] as String,
        );
      }
    });
  });

  test('VEC-WORDS-1: identity words (identity_words.json)', () {
    final v = fixture('tsm_identity_words.json');
    expect(tomIdentityWords, v['words']);
    for (final e in (v['examples']! as List).cast<Map>()) {
      final key = tomHex(e['publicKeyHex'] as String);
      expect(tomKeyWords(key), e['words']);
      expect(tomKeyFingerprint(key), e['fingerprint']);
      expect(tomKeyNamedBy(e['words'] as String, key), isTrue);
      expect(
        tomKeyNamedBy(
          (e['words'] as String).toUpperCase().replaceAll('-', ' '),
          key,
        ),
        isTrue,
      );
      expect(tomKeyNamedBy(e['fingerprint'] as String, key), isTrue);
    }
    expect(tomPairingWords.toSet(), hasLength(256));
  });

  group('tsm invitations (invitations.json)', () {
    final v = fixture('tsm_invitations.json');
    final protocol = TomInvitationProtocol.fromPrefix('tsm-invite');

    test('VEC-INV-1: links parse into their parts; malformed ones do not', () {
      for (final l in (v['links']! as List).cast<Map>()) {
        final link = TomInvitationLink.parse(
          l['link'] as String,
          scheme: 'tsm-invite',
        );
        final parsed = l['parsed'] as Map;
        expect(link.via.name, parsed['via']);
        expect(link.address, parsed['address']);
        expect(link.invitation, parsed['invitation']);
        expect(link.fingerprint, parsed['fingerprint']);
        expect(link.secret, parsed['secret']);
        expect(hexOf(link.secretBytes), l['secretHex']);
        expect(link.text, l['link']);
      }
      for (final l in (v['invalidLinks']! as List).cast<Map>()) {
        expect(
          () => TomInvitationLink.parse(
            l['link'] as String,
            scheme: 'tsm-invite',
          ),
          throwsA(isA<TomInvitationFormatException>()),
          reason: l['why'] as String,
        );
      }
    });

    test('VEC-INV-2: codes and their normal form', () {
      // Invitation codes in words use the identity word list.
      final words = tomIdentityWords.toSet();
      for (final c in (v['codes']! as List).cast<Map>()) {
        expect(tomInvitationCode(c['input'] as String, words), c['normal']);
      }
      for (final c in (v['invalidCodes']! as List).cast<String>()) {
        expect(tomInvitationCode(c, words), isNull, reason: c);
      }
    });

    test('VEC-INV-3: the redemption from fixed inputs', () async {
      final r = (v['redemption']! as Map).cast<String, Object?>();
      final kem = (r['mlKem']! as Map).cast<String, Object?>();
      final secret = b64(r['linkSecret']);
      final normal = tomInvitationCode(r['code']! as String, const {})!;
      expect(protocol.w(secret, normal).toRadixString(16), r['w']);
      expect(
        utf8.decode(protocol.serverIdentity(r['invitation']! as String)),
        r['identityB'],
      );
      expect(protocol.deviceIdentity, r['identityA']);
      expect(protocol.labels.aad, r['aad']);

      // The whole redemption, with an identity of the test's own: the
      // SPAKE2, ML-KEM and session values do not depend on it.
      final identity = await TestIdentity.generate();
      final link = TomInvitationLink(
        scheme: 'tsm-invite',
        via: TomInvitationVia.direct,
        address: 'https://tsm.example.org',
        invitation: r['invitation']! as String,
        fingerprint: tomKeyFingerprint(identity.publicKey),
        secret: base64Url.encode(secret).replaceAll('=', ''),
      );
      final (device, server) = MemoryFrames.pair();
      final holder = _Holder(identity, protocol, protocol.w(secret, normal));
      final served = tomInvitationServe(
        server,
        protocol: protocol,
        invitation: link.invitation,
        holder: holder,
        y: BigInt.parse(r['y']! as String, radix: 16),
        encapsulate: fixedEncapsulation(b64(kem['encapsulationCoins'])),
      );
      final redeemed = await tomInvitationRedeem(
        device,
        protocol: protocol,
        link: link,
        normalCode: normal,
        enrol: {'device': 'mbp'},
        x: BigInt.parse(r['x']! as String, radix: 16),
        kemSeed: b64(kem['mlKemSeed']),
      );
      expect((await served).enrolled, {'client': 'acme'});
      expect(hexOf(redeemed.session.transcriptHash), r['transcriptHash']);
      expect(hexOf(redeemed.session.key), r['sessionKey']);
      expect(hexOf(redeemed.session.confirmA), r['sessionConfirmA']);
      expect(hexOf(redeemed.session.confirmB), r['sessionConfirmB']);
      expect(redeemed.enrolled, {'client': 'acme', 'op': 'enrolled'});

      // The plain frames, byte for byte, in the order they crossed.
      final plain = [
        device.sent[0],
        server.sent[0],
        device.sent[1],
        device.sent[2],
        server.sent[1],
      ];
      final expected = (r['frames']! as List).take(5).toList();
      for (var i = 0; i < 5; i++) {
        expect(utf8.decode(plain[i]), jsonEncode(expected[i]), reason: '$i');
      }
      // The sealed ML-KEM frames carry the vector's key and ciphertext.
      final keys = TomSpake2.a(
        protocol.w(secret, normal),
        a: utf8.encode(protocol.deviceIdentity),
        b: protocol.serverIdentity(link.invitation),
        aad: protocol.labels.aad,
        x: BigInt.parse(r['x']! as String, radix: 16),
      ).finish(tomHex(r['pB']! as String));
      expect(hexOf(keys.tt), r['transcriptHex']);
      expect(hexOf(keys.ke), r['ke']);
      expect(hexOf(keys.confirmA), r['confirmA']);
      expect(hexOf(keys.confirmB), r['confirmB']);
      final channelKey = tomHybridDeriveKey(keys.ke, protocol.labels.channel);
      expect(hexOf(channelKey), r['channelKey']);
      final opened = TomSealedFrames();
      final kemA = opened.open(channelKey, 'A', device.sent[3]);
      expect(kemA, (r['frames']! as List)[5]);
      expect(kemA['encapsulationKey'], kem['encapsulationKey']);
      final kemB = opened.open(channelKey, 'B', server.sent[2]);
      expect(kemB['ciphertext'], kem['ciphertext']);
    });

    test('VEC-INV-4: a wrong code gives the recorded confirmation', () {
      final r = (v['redemption']! as Map).cast<String, Object?>();
      final wrong = (r['wrongCode']! as Map).cast<String, Object?>();
      final normal = tomInvitationCode(wrong['code']! as String, const {})!;
      final w = protocol.w(b64(r['linkSecret']), normal);
      expect(w.toRadixString(16), wrong['w']);
      final a = TomSpake2.a(
        w,
        a: utf8.encode(protocol.deviceIdentity),
        b: protocol.serverIdentity(r['invitation']! as String),
        aad: protocol.labels.aad,
        x: BigInt.parse(r['x']! as String, radix: 16),
      );
      expect(hexOf(a.message), wrong['pA']);
      expect(
        hexOf(a.finish(tomHex(r['pB']! as String)).confirmA),
        wrong['confirmA'],
      );
    });
  });

  group('tsm offline admission (admission.json)', () {
    final v = fixture('tsm_admission.json');
    final admission = TomAdmission.fromPrefix('tsm-admission');
    const requestMembers = [
      'invitation',
      'server',
      'device',
      'platform',
      'approverEd25519',
      'approverMlDsa65',
      'slotKey',
      'create',
      'created',
      'nonce',
    ];
    const answerMembers = [
      'invitation',
      'server',
      'device',
      'client',
      'clientName',
      'realm',
      'locator',
      'reach',
      'admins',
      'created',
    ];

    // tsm's member texts: the approver key's halves by name, an object or
    // array as canonical JSON, an absent member empty.
    List<String> texts(Map<String, Object?> object, List<String> names) => [
      for (final name in names)
        switch (name) {
          'approverEd25519' => '${(object['approverKey']! as Map)['ed25519']}',
          'approverMlDsa65' => '${(object['approverKey']! as Map)['mlDsa65']}',
          _ => switch (object[name]) {
            null => '',
            final Map m => tomCanonicalJson(m),
            final List l => tomCanonicalJson(l),
            final value => '$value',
          },
        },
    ];

    test('VEC-ADM-1: the proof key, signed bytes and proofs', () {
      final secret = b64(v['linkSecret']);
      final key = admission.proofKey(
        secret,
        tomInvitationCode(v['code']! as String, const {})!,
      );
      expect(hexOf(key), v['proofKey']);
      for (final (label, object, members, bytesHex, mac) in [
        (
          admission.requestLabel,
          v['request'],
          requestMembers,
          v['requestSignedBytesHex'],
          v['requestMac'],
        ),
        (
          admission.answerLabel,
          v['answer'],
          answerMembers,
          v['answerSignedBytesHex'],
          v['answerMac'],
        ),
      ]) {
        final o = (object! as Map).cast<String, Object?>();
        final bytes = TomAdmission.signedBytes(label, texts(o, members));
        expect(hexOf(bytes), bytesHex);
        expect(hexOf(TomAdmission.mac(key, bytes)), mac);
        expect(
          TomAdmission.macValid(key, bytes, base64.encode(tomHex('$mac'))),
          isTrue,
        );
      }
      final wrong = (v['wrongCode']! as Map).cast<String, Object?>();
      final wrongKey = admission.proofKey(
        secret,
        tomInvitationCode(wrong['code']! as String, const {})!,
      );
      final requestBytes = TomAdmission.signedBytes(
        admission.requestLabel,
        texts((v['request']! as Map).cast<String, Object?>(), requestMembers),
      );
      expect(
        hexOf(TomAdmission.mac(wrongKey, requestBytes)),
        wrong['requestMac'],
      );
      expect(
        TomAdmission.macValid(
          wrongKey,
          requestBytes,
          base64.encode(tomHex(v['requestMac']! as String)),
        ),
        isFalse,
      );
    });
  });
}

/// An open invitation held by [identity].
final class _Holder implements TomInvitationHolder {
  _Holder(this._identity, this._protocol, this._w);

  final TestIdentity _identity;
  final TomInvitationProtocol _protocol;
  final BigInt _w;

  @override
  Future<String?> closedReason() async => null;

  @override
  Future<BigInt> w() async => _w;

  @override
  Future<int> wrongCode() async => 4;

  @override
  Uint8List get identity => _identity.publicKey;

  @override
  Future<Uint8List> sign(Uint8List transcriptHash) =>
      _identity.sign(transcriptHash, _protocol.serverContext);

  @override
  Future<TomInvitationDecision> enrol(Map<String, Object?> enrol) async =>
      enrol['device'] == 'mbp'
      ? const TomInvitationDecision.enrolled({'client': 'acme'})
      : const TomInvitationDecision.refused('policy');
}
