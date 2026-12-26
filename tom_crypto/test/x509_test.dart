/// X.509 certificates and chains, held to real certificates: the Let's Encrypt
/// chain of letsencrypt.org (ECDSA P-256 / P-384 up to ISRG Root X2, cross-
/// signed with RSA by ISRG Root X1) and Sigstore's Fulcio roots.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

TomX509Certificate _cert(String name) => TomX509Certificate.fromPem(
  File('test/fixtures/x509/$name.pem').readAsStringSync(),
);

void main() {
  final leaf = _cert('letsencrypt_org_leaf');
  final ye1 = _cert('le_ye1');
  final rootYe = _cert('isrg_root_ye_by_x2');
  final x2ByX1 = _cert('isrg_root_x2_by_x1');
  final x2 = _cert('isrg_root_x2');
  final x1 = _cert('isrg_root_x1');
  final at = DateTime.utc(2027, 1, 15);

  group('TomX509Certificate', () {
    test('X5-1: reads the fields of a leaf certificate', () {
      expect(leaf.version, 3);
      expect(leaf.subject.commonName, 'letsencrypt.org');
      expect(leaf.issuer.toString(), "C=US, O=Let's Encrypt, CN=YE1");
      expect(leaf.signatureAlgorithm, TomX509Oid.ecdsaWithSha384);
      expect(leaf.publicKey.isEc, isTrue);
      expect(leaf.publicKey.ecPublicKey!.curve, TomEcCurve.p256);
      expect(leaf.notBefore, DateTime.utc(2026, 12, 7, 18, 53, 16));
      expect(leaf.notAfter, DateTime.utc(2027, 3, 7, 18, 53, 15));
      expect(leaf.isCa, isFalse);
      expect(
        leaf.subjectAltNames.map((n) => '$n'),
        contains('dns:letsencrypt.org'),
      );
      expect(leaf.extendedKeyUsage, contains('1.3.6.1.5.5.7.3.1'));
      expect(leaf.serialNumber.sign, 1);
      expect(leaf.sha256Fingerprint, hasLength(32));
    });

    test('X5-2: reads a CA certificate: basic constraints, key usage', () {
      expect(ye1.isCa, isTrue);
      expect(ye1.pathLength, 0);
      expect(ye1.mayIssueCertificates, isTrue);
      expect(x1.publicKey.isRsa, isTrue);
      expect(x1.publicKey.rsaPublicKey!.modulus!.bitLength, 4096);
      expect(x2.publicKey.ecPublicKey!.curve, TomEcCurve.p384);
      expect(x2.isSelfIssued, isTrue);
    });

    test('X5-3: checks ECDSA and RSA signatures', () {
      expect(leaf.isSignedBy(ye1), isTrue);
      expect(ye1.isSignedBy(rootYe), isTrue);
      expect(rootYe.isSignedBy(x2), isTrue);
      expect(x2.isSignedBy(x2), isTrue);
      expect(x2ByX1.isSignedBy(x1), isTrue);
      expect(x1.isSignedBy(x1), isTrue);
      expect(_cert('le_e7').isSignedBy(x2), isTrue);
      expect(_cert('le_r12').isSignedBy(x1), isTrue);
      expect(leaf.isSignedBy(rootYe), isFalse);
      expect(ye1.isSignedBy(x1), isFalse);
    });

    test('X5-4: a changed byte of the signed part fails the signature', () {
      final der = Uint8List.fromList(leaf.encoded);
      final at = der.length ~/ 3;
      der[at] ^= 0x01;
      final bool signed;
      try {
        signed = TomX509Certificate.fromDer(der).isSignedBy(ye1);
      } on TomX509Exception {
        return; // The change broke the structure instead: refused either way.
      }
      expect(signed, isFalse);
    });

    test('X5-5: what is no certificate is refused as malformed', () {
      expect(
        () => TomX509Certificate.fromDer(Uint8List.fromList([0x30, 0x00])),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.malformed,
          ),
        ),
      );
      final trailing = Uint8List.fromList([...leaf.encoded, 0]);
      expect(
        () => TomX509Certificate.fromDer(trailing),
        throwsA(isA<TomX509Exception>()),
      );
      expect(
        () => TomX509Certificate.fromPem('no certificate'),
        throwsA(isA<TomX509Exception>()),
      );
    });

    test('X5-6: reads every certificate of a PEM bundle in order', () {
      final bundle = [
        for (final n in ['letsencrypt_org_leaf', 'le_ye1'])
          File('test/fixtures/x509/$n.pem').readAsStringSync(),
      ].join('\n');
      final all = TomX509Certificate.allFromPem(bundle);
      expect(all.map((c) => c.subject.commonName), ['letsencrypt.org', 'YE1']);
    });
  });

  group('TomX509Chain.verify', () {
    test('X5-7: a path to an ECDSA root', () {
      final path = TomX509Chain.verify(
        leaf: leaf,
        intermediates: [ye1, rootYe],
        trusted: [x2],
        at: at,
      );
      expect(path.map((c) => c.subject.commonName), [
        'letsencrypt.org',
        'YE1',
        'Root YE',
        'ISRG Root X2',
      ]);
    });

    test('X5-8: a path through an RSA cross-signature to an RSA root', () {
      final path = TomX509Chain.verify(
        leaf: leaf,
        intermediates: [x2ByX1, rootYe, ye1],
        trusted: [x1],
        at: at,
      );
      expect(path.last.sameAs(x1), isTrue);
      expect(path[3].sameAs(x2ByX1), isTrue);
    });

    test('X5-9: no path without the intermediate', () {
      expect(
        () => TomX509Chain.verify(
          leaf: leaf,
          intermediates: [rootYe],
          trusted: [x2],
          at: at,
        ),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.untrusted,
          ),
        ),
      );
    });

    test('X5-10: an expired or not yet valid leaf fails', () {
      for (final time in [
        DateTime.utc(2027, 3, 8),
        DateTime.utc(2026, 12, 1),
      ]) {
        expect(
          () => TomX509Chain.verify(
            leaf: leaf,
            intermediates: [ye1, rootYe],
            trusted: [x2],
            at: time,
          ),
          throwsA(
            isA<TomX509Exception>().having(
              (e) => e.key,
              'key',
              TomX509Exception.notValidAt,
            ),
          ),
        );
      }
    });

    test('X5-11: a certificate whose issuer is not trusted is refused', () {
      expect(
        () => TomX509Chain.verify(leaf: ye1, trusted: [leaf], at: at),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.untrusted,
          ),
        ),
      );
    });

    test('X5-12: a trusted leaf is its own path', () {
      expect(
        TomX509Chain.verify(leaf: leaf, trusted: [leaf], at: at),
        hasLength(1),
      );
    });
  });

  group('crafted certificates', () {
    final root = _cert('crafted_root');
    final now = DateTime.utc(2030);

    test('X5-14: an issuer that is no CA is refused', () {
      expect(
        () => TomX509Chain.verify(
          leaf: _cert('crafted_by_not_ca'),
          intermediates: [_cert('crafted_not_ca')],
          trusted: [root],
          at: now,
        ),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.notCa,
          ),
        ),
      );
    });

    test('X5-15: a path longer than a CA\'s path length is refused', () {
      final sub = _cert('crafted_sub_ca');
      final len0 = _cert('crafted_ca_len0');
      expect(len0.pathLength, 0);
      // The sub CA itself is fine below the pathlen-0 CA ...
      expect(
        TomX509Chain.verify(
          leaf: sub,
          intermediates: [len0],
          trusted: [root],
          at: now,
        ),
        hasLength(3),
      );
      // ... a certificate it issued is one CA too many.
      expect(
        () => TomX509Chain.verify(
          leaf: _cert('crafted_by_sub_ca'),
          intermediates: [sub, len0],
          trusted: [root],
          at: now,
        ),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.notCa,
          ),
        ),
      );
    });

    test('X5-16: an unknown critical extension fails the path', () {
      final critical = _cert('crafted_critical');
      expect(critical.extension('1.3.6.1.4.1.99999.1')!.critical, isTrue);
      expect(critical.isSignedBy(root), isTrue);
      expect(
        () => TomX509Chain.verify(leaf: critical, trusted: [root], at: now),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.criticalExtension,
          ),
        ),
      );
    });

    test('X5-17: a validity end past 2049 is read from a GeneralizedTime', () {
      expect(root.notAfter.year, greaterThan(2049));
    });

    test('X5-18: an unsupported signature algorithm throws; a key of the '
        'other type answers false', () {
      final pss = _cert('crafted_rsa_pss');
      expect(
        () => pss.isSignedBy(pss),
        throwsA(
          isA<TomX509Exception>().having(
            (e) => e.key,
            'key',
            TomX509Exception.unsupportedAlgorithm,
          ),
        ),
      );
      expect(
        tomVerifyX509Signature(
          x1.publicKey,
          TomX509Oid.ecdsaWithSha256,
          Uint8List(1),
          Uint8List(8),
        ),
        isFalse,
      );
      expect(
        tomVerifyX509Signature(
          root.publicKey,
          TomX509Oid.sha256WithRsa,
          Uint8List(1),
          Uint8List(8),
        ),
        isFalse,
      );
    });
  });

  group('Sigstore', () {
    test('X5-13: the Fulcio chains of the trusted root read and verify', () {
      final root =
          jsonDecode(
                File(
                  'test/fixtures/x509/sigstore_trusted_root.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      for (final ca in root['certificateAuthorities'] as List) {
        final certificates = [
          for (final c in (ca['certChain'] as Map)['certificates'] as List)
            TomX509Certificate.fromDer(base64.decode(c['rawBytes'] as String)),
        ];
        final anchor = certificates.last;
        expect(anchor.subject.toString(), 'O=sigstore.dev, CN=sigstore');
        expect(anchor.isSignedBy(anchor), isTrue);
        final start = DateTime.parse(
          (ca['validFor'] as Map)['start'] as String,
        ).add(const Duration(days: 1));
        final path = TomX509Chain.verify(
          leaf: certificates.first,
          intermediates: certificates,
          trusted: [anchor],
          at: start,
        );
        expect(path.last.sameAs(anchor), isTrue);
      }
    });
  });
}
