/// Shamir secret sharing over GF(2^8): a key split into recovery shares, any
/// threshold of which restore it and fewer of which do not, each share with a
/// check code. The known vectors come from `fixtures/shamir/make_vectors.py`,
/// an implementation of its own (log tables, checked against FIPS-197).
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

Matcher _shamir(String key) =>
    throwsA(isA<TomShamirException>().having((e) => e.key, 'key', key));

/// The vector's random stream: byte n is (37 n + 11) mod 256.
Uint8List Function(int) _knownStream() {
  var n = 0;
  return (length) => Uint8List.fromList([
    for (var i = 0; i < length; i++) (n++ * 37 + 11) & 0xff,
  ]);
}

const _vectorShares = [
  'tomshare1-3-5-1-0b30557a9fc4e90e-pphdsngpplwxamzggh6gp4sfhafx5ske74fb2acd2zaqyfyc6vea',
  'tomshare1-3-5-2-0b30557a9fc4e90e-bvkrv2muigbqne35yt3tzbhltbiar2rpjeomkw2vrublcyoctnpa',
  'tomshare1-3-5-3-0b30557a9fc4e90e-m2fddtspfz4gdocc54ieo25qx55voakisiz747b6ojuzmwxnia4q',
  'tomshare1-3-5-4-0b30557a9fc4e90e-fmygcgv3upogitfzvm6csx7yanmbtpi62pijsf2imwxxswq2h4dq',
  'tomshare1-3-5-5-0b30557a9fc4e90e-idxuuplazqtqgz4gqdnvfmfderzumvtzbd72embdtlcf4yjv4rqa',
];

Uint8List _vectorSecret() =>
    Uint8List.fromList([for (var i = 0x10; i < 0x30; i++) i]);

List<List<int>> _combinations(int n, int k) {
  final out = <List<int>>[];
  void walk(int start, List<int> chosen) {
    if (chosen.length == k) {
      out.add(List.of(chosen));
      return;
    }
    for (var i = start; i < n; i++) {
      walk(i + 1, [...chosen, i]);
    }
  }

  walk(0, []);
  return out;
}

void main() {
  group('known vectors', () {
    test('the split of the vector secret gives the vector shares', () {
      final secret = TomProtectedValue.fromBytes(_vectorSecret());
      final shares = TomShamir.split(secret, randomBytes: _knownStream());
      expect([for (final s in shares) s.text], _vectorShares);
    });

    test('every 3 of the vector shares restore the vector secret', () {
      for (final chosen in _combinations(5, 3)) {
        final restored = TomShamir.combine([
          for (final i in chosen) TomRecoveryShare.parse(_vectorShares[i]),
        ]);
        expect(
          restored.withRevealed(Uint8List.fromList),
          _vectorSecret(),
          reason: 'shares $chosen',
        );
      }
    });
  });

  group('a key split into 5 shares', () {
    late TomProtectedValue key;
    late List<TomRecoveryShare> shares;

    setUp(() {
      key = TomProtectedValue.fromBytes(TomSecureBytes.generate(32));
      shares = TomShamir.split(key);
    });

    test('5 shares of threshold 3, one set id, indices 1 to 5', () {
      expect(shares, hasLength(5));
      expect(shares.map((s) => s.threshold).toSet(), {3});
      expect(shares.map((s) => s.total).toSet(), {5});
      expect([for (final s in shares) s.index], [1, 2, 3, 4, 5]);
      expect(shares.map((s) => s.setId.toString()).toSet(), hasLength(1));
    });

    test('is restored from any 3 shares, read back from their text', () {
      final combinations = _combinations(5, 3);
      expect(combinations, hasLength(10));
      for (final chosen in combinations) {
        final restored = TomShamir.combine([
          for (final i in chosen)
            TomRecoveryShare.parse(
              shares[i].text,
              checkCode: shares[i].checkCode,
            ),
        ], expectedDigest: key.digest);
        expect(restored.digest, key.digest, reason: 'shares $chosen');
        restored.dispose();
      }
    });

    test('is restored from 4 or 5 shares as well', () {
      expect(TomShamir.combine(shares.take(4)).digest, key.digest);
      expect(TomShamir.combine(shares).digest, key.digest);
    });

    test('is not restored from any 2 shares', () {
      for (final chosen in _combinations(5, 2)) {
        expect(
          () => TomShamir.combine([for (final i in chosen) shares[i]]),
          _shamir('crypto.shamir.too_few_shares'),
          reason: 'shares $chosen',
        );
      }
    });

    test('2 shares passed off as a threshold-2 split restore another '
        'secret, which the expected digest catches', () {
      String asThreshold2(TomRecoveryShare s) =>
          s.text.replaceFirst('tomshare1-3-', 'tomshare1-2-');
      for (final chosen in _combinations(5, 2)) {
        final forged = [
          for (final i in chosen)
            TomRecoveryShare.parse(asThreshold2(shares[i])),
        ];
        expect(
          TomShamir.combine(forged).digest,
          isNot(key.digest),
          reason: 'shares $chosen',
        );
        expect(
          () => TomShamir.combine(forged, expectedDigest: key.digest),
          _shamir('crypto.shamir.wrong_secret'),
        );
      }
    });

    test('a last character that differs only in padding bits is no share', () {
      // 32 bytes are 52 base32 characters; the last carries one bit of the
      // value and four padding bits.
      final text = shares[0].text;
      final last = text.codeUnitAt(text.length - 1);
      final padded =
          text.substring(0, text.length - 1) + String.fromCharCode(last ^ 1);
      expect(
        () => TomRecoveryShare.parse(padded),
        _shamir('crypto.shamir.malformed'),
      );
    });

    test('a wrong check code is detected', () {
      final share = shares[1];
      final words = share.checkCode.split('-');
      final wrong = [...words.take(3), words[0]].join('-');
      expect(share.checks(share.checkCode), isTrue);
      expect(
        share.checks(share.checkCode.toUpperCase().replaceAll('-', ' ')),
        isTrue,
      );
      expect(share.checks(wrong), isFalse);
      expect(
        () => TomRecoveryShare.parse(share.text, checkCode: wrong),
        _shamir('crypto.shamir.check_code_mismatch'),
      );
    });

    test('a mistyped share fails its check code', () {
      final text = shares[0].text;
      final at = text.length - 10; // a character inside the value
      final mistyped =
          text.substring(0, at) +
          (text[at] == 'a' ? 'b' : 'a') +
          text.substring(at + 1);
      expect(
        () => TomRecoveryShare.parse(mistyped, checkCode: shares[0].checkCode),
        _shamir('crypto.shamir.check_code_mismatch'),
      );
    });

    test('the check code is 4 identity words', () {
      final words = shares[0].checkCode.split('-');
      expect(words, hasLength(TomRecoveryShare.checkCodeWords));
      expect(words.every(tomIdentityWords.contains), isTrue);
    });

    test('shares of two splits are refused together', () {
      final other = TomShamir.split(key);
      expect(
        () => TomShamir.combine([shares[0], shares[1], other[2]]),
        _shamir('crypto.shamir.mixed_sets'),
      );
    });

    test('a share given twice is refused', () {
      expect(
        () => TomShamir.combine([
          shares[0],
          shares[1],
          TomRecoveryShare.parse(shares[1].text),
        ]),
        _shamir('crypto.shamir.duplicate_share'),
      );
    });

    test(
      'the secret is left to its caller; a disposed share is unreadable',
      () {
        expect(key.isDisposed, isFalse);
        shares[0].dispose();
        expect(() => shares[0].text, throwsStateError);
        expect(() => TomShamir.combine(shares), throwsStateError);
      },
    );

    test('the share text never shows in toString', () {
      expect(shares[0].toString(), isNot(contains(shares[0].text)));
    });
  });

  group('refusals', () {
    final secret = TomProtectedValue.fromBytes(Uint8List.fromList([1, 2, 3]));

    test(
      'a threshold below 2 or above the shares, or more than 255 shares',
      () {
        for (final (shares, threshold) in [(5, 1), (3, 4), (256, 3)]) {
          expect(
            () => TomShamir.split(secret, shares: shares, threshold: threshold),
            _shamir('crypto.shamir.invalid_parameters'),
          );
        }
      },
    );

    test('an empty secret', () {
      expect(
        () => TomShamir.split(TomProtectedValue.fromBytes(Uint8List(0))),
        _shamir('crypto.shamir.invalid_parameters'),
      );
    });

    test('text that is no share', () {
      for (final text in [
        '',
        'tomshare2-3-5-1-0b30557a9fc4e90e-aaaa',
        'tomshare1-3-5-6-0b30557a9fc4e90e-aaaa',
        'tomshare1-3-5-0-0b30557a9fc4e90e-aaaa',
        'tomshare1-1-5-1-0b30557a9fc4e90e-aaaa',
        'tomshare1-3-5-1-0b30557a9fc4e9-aaaa',
        'tomshare1-3-5-1-0b30557a9fc4e90e-aa1a',
        'tomshare1-3-5-1-0b30557a9fc4e90e-',
      ]) {
        expect(
          () => TomRecoveryShare.parse(text),
          _shamir('crypto.shamir.malformed'),
          reason: text,
        );
      }
    });

    test('no share at all', () {
      expect(
        () => TomShamir.combine(const []),
        _shamir('crypto.shamir.too_few_shares'),
      );
    });
  });
}
