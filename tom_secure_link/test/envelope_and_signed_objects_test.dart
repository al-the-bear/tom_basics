/// Key-slot envelopes and signed objects: the Tom Secrets Manager's `.tsmx`
/// fixtures opened and written again byte for byte, every slot kind, slots
/// added and removed in version 3 with the body unchanged, a missing slot
/// refused, tampering detected; tsm's signed-object vectors, the composite
/// signature, a composite with one half wrong refused.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_secure_link/tom_secure_link.dart';

import 'support.dart';

/// tsm's deterministic generator of its fixtures: byte i is
/// (37 * i + 11) mod 256.
final class _CountingRandom implements Random {
  int _i = 0;

  @override
  int nextInt(int max) => (37 * _i++ + 11) % max;

  @override
  bool nextBool() => nextInt(2) == 1;

  @override
  double nextDouble() => nextInt(1 << 30) / (1 << 30);
}

final _tsmx = TomKeySlotEnvelope(ascii.encode('TSMX'));
const _fixedPath = 'vaults/fixed.kdbx.tsmx';

Matcher _refused<T>() => throwsA(isA<T>());

/// A slot kind of the test's own: the wrap key is the key XORed with a
/// 5-byte part (an application's kind above 127).
final class _ToyKey implements TomSlotRecipient, TomSlotOpener {
  _ToyKey(this.key);
  final Uint8List key;

  @override
  int get kind => 200;

  @override
  Uint8List get keyId => tomSha256([...key, 9]).sublist(0, 8);

  @override
  int get partLength => 5;

  @override
  Future<(Uint8List, Uint8List)> encapsulate() async {
    final part = Uint8List.fromList([1, 2, 3, 4, 5]);
    return (part, _mix(part));
  }

  @override
  Future<Uint8List> decapsulate(Uint8List part) async => _mix(part);

  Uint8List _mix(Uint8List part) =>
      Uint8List.fromList([for (var i = 0; i < 32; i++) key[i] ^ part[i % 5]]);
}

void main() {
  group('envelopes: tsm\'s .tsmx files (version 1)', () {
    final key = TomSymmetricSlotKey(List.generate(32, (i) => i));

    test('ENV-01: tsm\'s committed fixtures open, and write again byte for '
        'byte from tsm\'s deterministic generator', () async {
      for (final cipher in TomEnvelopeCipher.values) {
        final file = File(
          'test/fixtures/tsm_outer/${cipher.name}.tsmx',
        ).readAsBytesSync();
        final info = _tsmx.inspect(file);
        expect(info.version, 1);
        expect(info.cipher, cipher);
        expect(info.keyIds, [key.keyIdHex]);
        expect(
          utf8.decode(
            await _tsmx.open(file, context: _fixedPath, openers: [key]),
          ),
          'fixed content',
        );
        final again = await _tsmx.sealSymmetric(
          utf8.encode('fixed content'),
          context: _fixedPath,
          keys: [key],
          cipher: cipher,
          random: _CountingRandom(),
        );
        expect(again, file, reason: cipher.name);
      }
    });

    test('ENV-02: another path, a changed byte or a truncated file is '
        'refused; a missing key is told apart', () async {
      final file = File(
        'test/fixtures/tsm_outer/xchacha20Poly1305.tsmx',
      ).readAsBytesSync();
      await expectLater(
        _tsmx.open(file, context: 'vaults/other.kdbx.tsmx', openers: [key]),
        _refused<TomKeySlotEnvelopeException>(),
      );
      for (final at in [7 + 8 + 2, file.length - 20, file.length - 1]) {
        await expectLater(
          _tsmx.open(
            Uint8List.fromList(file)..[at] ^= 1,
            context: _fixedPath,
            openers: [key],
          ),
          _refused<TomKeySlotEnvelopeException>(),
          reason: 'byte $at',
        );
      }
      expect(
        () => _tsmx.inspect(file.sublist(0, 50)),
        _refused<TomKeySlotEnvelopeException>(),
      );
      expect(
        () => TomKeySlotEnvelope(ascii.encode('ABCD')).inspect(file),
        _refused<TomKeySlotEnvelopeException>(),
      );
      await expectLater(
        _tsmx.open(
          file,
          context: _fixedPath,
          openers: [TomSymmetricSlotKey.generate()],
        ),
        _refused<TomKeySlotMissingException>(),
      );
      // Version 1 changes slots only by sealing again.
      expect(
        () => _tsmx.removeSlots(file, [key.keyIdHex]),
        _refused<TomKeySlotEnvelopeException>(),
      );
    });
  });

  group('envelopes: hybrid slots with a recovery key (version 2)', () {
    test('ENV-03: every device and the recovery key open; a device without a '
        'slot is refused; repeats are left out', () async {
      final recovery = await TomHybridSlotKeyPair.generate();
      final a = await TomHybridSlotKeyPair.generate();
      final b = await TomHybridSlotKeyPair.generate();
      final stranger = await TomHybridSlotKeyPair.generate();
      for (final cipher in TomEnvelopeCipher.values) {
        final file = await _tsmx.sealHybrid(
          utf8.encode('vault bytes'),
          context: 'vaults/v.kdbx.tsmx',
          recovery: recovery.publicKey,
          recipients: [a.publicKey, b.publicKey, a.publicKey],
          cipher: cipher,
        );
        final info = _tsmx.inspect(file);
        expect(info.version, 2);
        expect(info.recovery, recovery.publicKey);
        expect(info.keyIds, [
          recovery.publicKey.keyIdHex,
          a.publicKey.keyIdHex,
          b.publicKey.keyIdHex,
        ]);
        for (final holder in [recovery, a, b]) {
          expect(
            utf8.decode(
              await _tsmx.open(
                file,
                context: 'vaults/v.kdbx.tsmx',
                openers: [holder],
              ),
            ),
            'vault bytes',
          );
        }
        await expectLater(
          _tsmx.open(file, context: 'vaults/v.kdbx.tsmx', openers: [stranger]),
          _refused<TomKeySlotMissingException>(),
        );
        // A changed KEM ciphertext: the slot's wrap key is another
        // (ML-KEM's implicit rejection), so the slot does not open.
        await expectLater(
          _tsmx.open(
            Uint8List.fromList(file)..[7 + 1216 + 8 + 10] ^= 1,
            context: 'vaults/v.kdbx.tsmx',
            openers: [recovery],
          ),
          _refused<TomKeySlotEnvelopeException>(),
        );
      }
    });
  });

  group('envelopes: any slot kind, added and removed (version 3)', () {
    test('ENV-04: symmetric, hybrid and an application\'s own kind; the '
        'recovery flag', () async {
      final shared = TomSymmetricSlotKey.generate();
      final device = await TomHybridSlotKeyPair.generate();
      final sheet = await TomHybridSlotKeyPair.generate();
      final toy = _ToyKey(Uint8List.fromList(List.filled(32, 7)));
      final env = TomKeySlotEnvelope(ascii.encode('TKSE'));
      for (final cipher in TomEnvelopeCipher.values) {
        final file = await env.seal(
          utf8.encode('policy'),
          context: 'config/policy.json',
          cipher: cipher,
          slots: [
            (recipient: shared, flags: 0),
            (recipient: device.publicKey, flags: 0),
            (recipient: sheet.publicKey, flags: tomKeySlotRecoveryFlag),
            (recipient: toy, flags: 0),
          ],
        );
        final info = env.inspect(file);
        expect(info.version, 3);
        expect([for (final s in info.slots) s.kind], [1, 2, 2, 200]);
        expect(
          [for (final s in info.slots) s.isRecovery],
          [false, false, true, false],
        );
        for (final opener in <TomSlotOpener>[shared, device, sheet, toy]) {
          expect(
            utf8.decode(
              await env.open(
                file,
                context: 'config/policy.json',
                openers: [opener],
              ),
            ),
            'policy',
          );
        }
        await expectLater(
          env.open(file, context: 'config/other.json', openers: [shared]),
          _refused<TomKeySlotEnvelopeException>(),
        );
      }
    });

    test(
      'ENV-05: slots added and removed; the body stays byte for byte',
      () async {
        final env = TomKeySlotEnvelope(ascii.encode('TKSE'));
        final first = TomSymmetricSlotKey.generate();
        final second = await TomHybridSlotKeyPair.generate();
        final third = TomSymmetricSlotKey.generate();
        const context = 'files/report.pdf';
        final content = Uint8List.fromList(List.generate(5000, (i) => i % 251));
        final file = await env.seal(
          content,
          context: context,
          slots: [(recipient: first, flags: 0)],
        );
        final bodyLength = 24 + content.length + 16;
        Uint8List body(Uint8List f) => f.sublist(f.length - bodyLength);

        final added = await env.addSlots(
          file,
          context: context,
          openers: [first],
          slots: [
            (recipient: second.publicKey, flags: 0),
            (recipient: third, flags: 0),
            (recipient: first, flags: 0), // has a slot already: skipped
          ],
        );
        expect(body(added), body(file), reason: 'the body is not re-encrypted');
        expect(env.inspect(added).keyIds, [
          first.keyIdHex,
          second.publicKey.keyIdHex,
          third.keyIdHex,
        ]);
        for (final opener in <TomSlotOpener>[first, second, third]) {
          expect(
            await env.open(added, context: context, openers: [opener]),
            content,
          );
        }

        final removed = env.removeSlots(added, [first.keyIdHex]);
        expect(body(removed), body(file));
        expect(env.inspect(removed).keyIds, [
          second.publicKey.keyIdHex,
          third.keyIdHex,
        ]);
        await expectLater(
          env.open(removed, context: context, openers: [first]),
          _refused<TomKeySlotMissingException>(),
        );
        expect(
          await env.open(removed, context: context, openers: [third]),
          content,
        );
        expect(
          () => env.removeSlots(removed, [
            second.publicKey.keyIdHex,
            third.keyIdHex,
          ]),
          _refused<TomKeySlotEnvelopeException>(),
          reason: 'one slot stays',
        );
        // Adding needs a key that opens it.
        await expectLater(
          env.addSlots(
            removed,
            context: context,
            openers: [first],
            slots: [(recipient: first, flags: 0)],
          ),
          _refused<TomKeySlotMissingException>(),
        );
      },
    );

    test('ENV-06: tampering detected: the body, a slot, the context; a slot '
        'of an unknown kind is skipped', () async {
      final env = TomKeySlotEnvelope(ascii.encode('TKSE'));
      final key = TomSymmetricSlotKey.generate();
      final toy = _ToyKey(Uint8List.fromList(List.filled(32, 3)));
      final file = await env.seal(
        utf8.encode('secret'),
        context: 'a',
        slots: [(recipient: toy, flags: 0), (recipient: key, flags: 0)],
      );
      // The toy slot is unknown to an opener list without it: skipped, and
      // the symmetric slot after it opens.
      expect(
        utf8.decode(await env.open(file, context: 'a', openers: [key])),
        'secret',
      );
      final symmetricSlotAt = 7 + 4 + 8 + 5 + 24 + 32 + 16;
      for (final at in [
        file.length - 1, // the tag
        file.length - 10, // the ciphertext
        symmetricSlotAt + 4 + 8 + 30, // the symmetric slot's wrapped key
      ]) {
        await expectLater(
          env.open(
            Uint8List.fromList(file)..[at] ^= 1,
            context: 'a',
            openers: [key],
          ),
          _refused<TomKeySlotEnvelopeException>(),
          reason: 'byte $at',
        );
      }
      await expectLater(
        env.open(file, context: 'b', openers: [key]),
        _refused<TomKeySlotEnvelopeException>(),
      );
    });
  });

  group('signed objects: tsm\'s vectors (signatures.json)', () {
    final v = fixture('tsm_signatures.json');
    const keyIdLabel = 'tsm-approver-key-v1';
    // tsm's object types; the grant's pin is signed as tsm writes it.
    String tsmMember(String name, Object? value) => name == 'pin'
        ? switch (value) {
            null => '',
            final String s => s,
            final Map m => 'relaxed:${m['relaxedUntil']}',
            _ => throw ArgumentError.value(value, 'pin'),
          }
        : (value as String?) ?? '';
    final types = {
      for (final (label, fields) in [
        (
          'tsm-grant-v1',
          [
            'id',
            'host',
            'subject',
            'secret',
            'decision',
            'created',
            'pin',
            'approver',
          ],
        ),
        ('tsm-revoke-v1', ['host', 'grantId', 'revoked', 'approver']),
        (
          'tsm-approval-v1',
          ['host', 'code', 'decision', 'approver', 'created'],
        ),
        (
          'tsm-keychange-v1',
          [
            'device',
            'oldKeyId',
            'newKeyId',
            'newEd25519',
            'newMlDsa65',
            'time',
          ],
        ),
      ])
        label: TomSignedObjectType(
          label: label,
          fields: fields,
          memberText: tsmMember,
        ),
    };

    Future<Map<String, TomObjectSigner>> keys() async => {
      for (final e in (v['keys']! as Map).entries)
        e.key as String: await TomObjectSigner.fromSeeds(
          ed25519Seed: b64((e.value as Map)['ed25519Seed']),
          mlDsa65Seed: b64((e.value as Map)['mlDsa65Seed']),
          keyIdLabel: keyIdLabel,
        ),
    };

    test('SIG-01: the keys and their ids', () async {
      final k = await keys();
      for (final e in (v['keys']! as Map).entries) {
        final key = k[e.key]!.publicKey;
        expect(base64.encode(key.ed25519!), (e.value as Map)['ed25519Public']);
        expect(base64.encode(key.mlDsa65!), (e.value as Map)['mlDsa65Public']);
      }
      expect(v['recorded'], [k['approver']!.keyId]);
    });

    test('SIG-02: every accepted object: its signed bytes, and accepted by '
        'the recorded key (both items)', () async {
      final k = await keys();
      final recorded = [k['approver']!.publicKey];
      for (final a in (v['accepted']! as List).cast<Map>()) {
        final type = types[a['label']]!;
        final object = (a['object']! as Map).cast<String, Object?>();
        expect(hexOf(type.signedBytes(object)), a['signedBytesHex']);
        if (a['label'] == 'tsm-keychange-v1') {
          // A key change is signed by the old key and the new one.
          final newKey = TomObjectSignerPublicKey(
            ed25519: b64(object['newEd25519']),
            mlDsa65: b64(object['newMlDsa65']),
            keyIdLabel: keyIdLabel,
          );
          expect(newKey.keyId, object['newKeyId']);
          for (final key in [k['approver']!.publicKey, newKey]) {
            expect(
              await tomSignedBy(
                key,
                type.label,
                type.signedBytes(object),
                tomSignaturesOf(object),
                policy: TomSignaturePolicy.bothItems,
              ),
              isTrue,
            );
          }
          continue;
        }
        expect(
          (await tomSignedObjectAcceptedBy(
            type,
            object,
            recorded,
            policy: TomSignaturePolicy.bothItems,
          ))?.keyId,
          k['approver']!.keyId,
          reason: a['name'] as String,
        );
      }
    });

    test('SIG-03: every rejected object is refused', () async {
      final k = await keys();
      final recorded = [k['approver']!.publicKey];
      for (final r in (v['rejected']! as List).cast<Map>()) {
        final type = types[r['label']]!;
        final object = (r['object']! as Map).cast<String, Object?>();
        if (r['label'] == 'tsm-keychange-v1') {
          final signatures = tomSignaturesOf(object);
          final bytes = type.signedBytes(object);
          TomObjectSignerPublicKey? newKey;
          try {
            newKey = TomObjectSignerPublicKey(
              ed25519: b64(object['newEd25519']),
              mlDsa65: b64(object['newMlDsa65']),
              keyIdLabel: keyIdLabel,
            );
          } on Object {
            newKey = null;
          }
          final accepted =
              newKey != null &&
              newKey.keyId == object['newKeyId'] &&
              await tomSignedBy(
                k['approver']!.publicKey,
                type.label,
                bytes,
                signatures,
              ) &&
              await tomSignedBy(newKey, type.label, bytes, signatures);
          expect(accepted, isFalse, reason: r['name'] as String);
          continue;
        }
        expect(
          await tomSignedObjectAcceptedBy(type, object, recorded),
          isNull,
          reason: r['name'] as String,
        );
      }
    });
  });

  group('signed objects: algorithms and policies', () {
    const type = TomSignedObjectType(
      label: 'demo-config-v1',
      fields: ['name', 'limit', 'tags', 'nested'],
    );
    final object = <String, Object?>{
      'name': 'gateway',
      'limit': 10,
      'tags': ['b', 'a'],
      'nested': {'z': 1, 'a': true},
      'unsigned': 'not signed',
    };

    test('SIG-04: canonical encoding: numbers, lists and objects', () {
      final bytes = type.signedBytes(object);
      expect(bytes, [
        ...tomLps('demo-config-v1'),
        ...tomLps('gateway'),
        ...tomLps('10'),
        ...tomLps('["b","a"]'),
        ...tomLps('{"a":true,"z":1}'),
      ]);
      expect(
        type.signedBytes({...object, 'unsigned': 'changed'}),
        bytes,
        reason: 'a member not in the fields is not signed',
      );
    });

    test(
      'SIG-05: the composite alone, both items, either half wrong',
      () async {
        final signer = await TomObjectSigner.fromSeeds(
          ed25519Seed: List.filled(32, 1),
          mlDsa65Seed: List.filled(32, 2),
          keyIdLabel: 'demo-key-v1',
        );
        final trusted = [signer.publicKey];
        final composite = await signer.signObject(
          type,
          object,
          algorithms: const [TomObjectSignatureAlgorithm.composite],
        );
        expect(
          await tomSignedObjectAcceptedBy(type, composite, trusted),
          isNotNull,
        );
        expect(
          await tomSignedObjectAcceptedBy(
            type,
            composite,
            trusted,
            policy: TomSignaturePolicy.bothItems,
          ),
          isNull,
          reason: 'a policy without the composite',
        );
        // One half wrong: the ML-DSA-65 half (its first byte) or the Ed25519
        // half (its last byte).
        final sig = base64.decode(
          (composite['signatures']! as List).single['sig'] as String,
        );
        for (final at in [0, sig.length - 1]) {
          final broken = Uint8List.fromList(sig)..[at] ^= 1;
          expect(
            await tomSignedObjectAcceptedBy(type, {
              ...composite,
              'signatures': [
                {
                  'alg': 'ml-dsa-65-ed25519',
                  'keyId': signer.keyId,
                  'sig': base64.encode(broken),
                },
              ],
            }, trusted),
            isNull,
            reason: 'byte $at of the composite changed',
          );
        }
        // A changed signed member.
        expect(
          await tomSignedObjectAcceptedBy(type, {
            ...composite,
            'limit': 11,
          }, trusted),
          isNull,
        );

        final both = await signer.signObject(type, object);
        expect(
          await tomSignedObjectAcceptedBy(
            type,
            both,
            trusted,
            policy: TomSignaturePolicy.bothItems,
          ),
          isNotNull,
        );
        // Only one of the two items: refused.
        expect(
          await tomSignedObjectAcceptedBy(type, {
            ...both,
            'signatures': [(both['signatures']! as List).first],
          }, trusted),
          isNull,
        );
        // Another label: refused (the label is signed and is ML-DSA's context).
        expect(
          await tomSignedObjectAcceptedBy(
            const TomSignedObjectType(
              label: 'demo-other-v1',
              fields: ['name', 'limit', 'tags', 'nested'],
            ),
            both,
            trusted,
          ),
          isNull,
        );
        // An untrusted key.
        final other = await TomObjectSigner.fromSeeds(
          ed25519Seed: List.filled(32, 3),
          mlDsa65Seed: List.filled(32, 4),
          keyIdLabel: 'demo-key-v1',
        );
        expect(
          await tomSignedObjectAcceptedBy(type, both, [other.publicKey]),
          isNull,
        );
      },
    );

    test('SIG-06: a key of one algorithm and a policy of its own', () async {
      final ed = await TomObjectSigner.fromSeeds(
        ed25519Seed: List.filled(32, 5),
        keyIdLabel: 'demo-key-v1',
      );
      final signed = await ed.signObject(
        type,
        object,
        algorithms: const [TomObjectSignatureAlgorithm.ed25519],
      );
      const edOnly = TomSignaturePolicy([
        {TomObjectSignatureAlgorithm.ed25519},
      ]);
      expect(
        await tomSignedObjectAcceptedBy(type, signed, [
          ed.publicKey,
        ], policy: edOnly),
        isNotNull,
      );
      expect(
        await tomSignedObjectAcceptedBy(type, signed, [ed.publicKey]),
        isNull,
        reason: 'the default policy wants post-quantum too',
      );
      expect(
        () => ed.sign(
          'x',
          Uint8List(1),
          algorithms: const [TomObjectSignatureAlgorithm.mlDsa65],
        ),
        throwsArgumentError,
      );
    });
  });
}
