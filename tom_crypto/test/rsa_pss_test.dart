/// RSASSA-PSS verification, held to Project Wycheproof's vectors, and the
/// `RSASSA-PSS-params` of an X.509 signature algorithm.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

Uint8List _hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

/// The hash a Wycheproof group names, or null for SHA-1 (which is refused).
TomRsaPssHash? _hash(String name) => switch (name) {
  'SHA-224' => TomRsaPssHash.sha224,
  'SHA-256' => TomRsaPssHash.sha256,
  'SHA-384' => TomRsaPssHash.sha384,
  'SHA-512' => TomRsaPssHash.sha512,
  'SHA-1' => null,
  _ => throw ArgumentError('hash $name'),
};

/// Every vector of [name]: `valid` ones verify, `invalid` ones do not
/// (`acceptable` ones may do either). A group naming SHA-1 is counted, not
/// run: SHA-1 is refused when the parameters are read.
void _wycheproof(String name, {int sha1Groups = 0}) {
  test('$name: every vector', () {
    final json =
        jsonDecode(File('test/fixtures/wycheproof/$name').readAsStringSync())
            as Map<String, dynamic>;
    final failures = <String>[];
    var checked = 0;
    var skipped = 0;
    for (final group in json['testGroups'] as List) {
      expect(group['mgf'], 'MGF1');
      final hash = _hash(group['sha'] as String);
      final mgfHash = _hash(group['mgfSha'] as String);
      if (hash == null || mgfHash == null) {
        skipped++;
        continue;
      }
      final parameters = TomRsaPssParameters(
        hash: hash,
        mgfHash: mgfHash,
        saltLength: group['sLen'] as int,
      );
      final key = TomSubjectPublicKeyInfo.fromDer(
        _hex(group['publicKeyDer'] as String),
      ).rsaPublicKey!;
      for (final t in group['tests'] as List) {
        final ok = tomVerifyRsaPss(
          key,
          _hex(t['msg'] as String),
          _hex(t['sig'] as String),
          parameters,
        );
        final result = t['result'] as String;
        if ((result == 'valid' && !ok) || (result == 'invalid' && ok)) {
          failures.add('tcId ${t['tcId']} (${t['comment']}): $result, got $ok');
        }
        checked++;
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
    expect(skipped, sha1Groups, reason: 'groups naming SHA-1');
    expect(checked, greaterThan(0));
  });
}

/// The DER of `RSASSA-PSS-params` written by hand: [hash] and [mgfHash] as
/// AlgorithmIdentifier OIDs (null leaves the field out), [salt] and
/// [trailer] (null leaves them out).
Uint8List _params({
  String? hash,
  String? mgfHash,
  String mgf = '1.2.840.113549.1.1.8',
  int? salt,
  int? trailer,
}) {
  List<int> tlv(int tag, List<int> content) => [
    tag,
    if (content.length < 128) content.length else ...[0x81, content.length],
    ...content,
  ];
  List<int> oid(String dotted) {
    final arcs = dotted.split('.').map(int.parse).toList();
    final out = <int>[arcs[0] * 40 + arcs[1]];
    for (final arc in arcs.skip(2)) {
      final bytes = <int>[arc & 0x7f];
      var v = arc >> 7;
      while (v > 0) {
        bytes.insert(0, (v & 0x7f) | 0x80);
        v >>= 7;
      }
      out.addAll(bytes);
    }
    return tlv(0x06, out);
  }

  List<int> algorithm(String o) => tlv(0x30, [...oid(o), 0x05, 0x00]);
  List<int> integer(int v) => tlv(0x02, [v]);
  return Uint8List.fromList(
    tlv(0x30, [
      if (hash != null) ...tlv(0xa0, algorithm(hash)),
      if (mgfHash != null)
        ...tlv(0xa1, tlv(0x30, [...oid(mgf), ...algorithm(mgfHash)])),
      if (salt != null) ...tlv(0xa2, integer(salt)),
      if (trailer != null) ...tlv(0xa3, integer(trailer)),
    ]),
  );
}

Matcher _refused(String key, [Object? hash]) => throwsA(
  isA<TomX509Exception>()
      .having((e) => e.key, 'key', key)
      .having(
        (e) => hash == null || e.parameters?['hash'] == hash,
        'hash',
        isTrue,
      ),
);

void main() {
  group('Wycheproof', () {
    _wycheproof('rsa_pss_2048_sha256_mgf1_0_test.json');
    _wycheproof('rsa_pss_2048_sha256_mgf1_32_test.json');
    _wycheproof('rsa_pss_2048_sha384_mgf1_48_test.json');
    _wycheproof('rsa_pss_2048_sha512_mgf1sha256_32_params_test.json');
    _wycheproof('rsa_pss_3072_sha256_mgf1_32_test.json');
    _wycheproof('rsa_pss_4096_sha384_mgf1_48_test.json');
    _wycheproof('rsa_pss_4096_sha512_mgf1_64_test.json');
    _wycheproof('rsa_pss_misc_test.json', sha1Groups: 54);
  });

  group('TomRsaPssParameters', () {
    const sha384 = '2.16.840.1.101.3.4.2.2';
    const sha256 = '2.16.840.1.101.3.4.2.1';
    const sha1 = '1.3.14.3.2.26';

    test('PSS-1: reads the hash, MGF1 hash and salt; an explicit trailer 1 '
        'is taken', () {
      final p = TomRsaPssParameters.fromDer(
        _params(hash: sha384, mgfHash: sha256, salt: 48, trailer: 1),
      );
      expect(p.hash, TomRsaPssHash.sha384);
      expect(p.mgfHash, TomRsaPssHash.sha256);
      expect(p.saltLength, 48);
    });

    test('PSS-2: SHA-1 — named, or the default of absent fields — is '
        'refused, naming it', () {
      expect(
        () => TomRsaPssParameters.fromDer(null),
        _refused(TomX509Exception.unsupportedAlgorithm, sha1),
      );
      expect(
        () => TomRsaPssParameters.fromDer(_params()),
        _refused(TomX509Exception.unsupportedAlgorithm, sha1),
      );
      expect(
        () => TomRsaPssParameters.fromDer(_params(hash: sha256, salt: 32)),
        _refused(TomX509Exception.unsupportedAlgorithm, sha1),
        reason: 'the MGF1 hash left to its default, SHA-1',
      );
      expect(
        () => TomRsaPssParameters.fromDer(_params(hash: sha1, mgfHash: sha256)),
        _refused(TomX509Exception.unsupportedAlgorithm, sha1),
      );
    });

    test('PSS-3: a salt left out is 20; another mask, a trailer other than '
        '1 and broken parameters are refused', () {
      expect(
        TomRsaPssParameters.fromDer(
          _params(hash: sha256, mgfHash: sha256),
        ).saltLength,
        20,
      );
      expect(
        () => TomRsaPssParameters.fromDer(
          _params(hash: sha256, mgfHash: sha256, mgf: '1.2.3.4'),
        ),
        _refused(TomX509Exception.unsupportedAlgorithm),
      );
      expect(
        () => TomRsaPssParameters.fromDer(
          _params(hash: sha256, mgfHash: sha256, trailer: 2),
        ),
        _refused(TomX509Exception.unsupportedAlgorithm),
      );
      expect(
        () => TomRsaPssParameters.fromDer(Uint8List.fromList([0x30, 0x05])),
        _refused(TomX509Exception.malformed),
      );
      expect(
        () => TomRsaPssParameters.fromDer(
          _params(hash: '1.2.840.113549.2.5', mgfHash: sha256),
        ),
        _refused(TomX509Exception.unsupportedAlgorithm),
        reason: 'MD5',
      );
    });
  });
}
