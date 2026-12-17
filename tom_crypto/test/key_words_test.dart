/// The identity word list and a key's fingerprint read in it: the list is
/// part of the formats that use it (the Tom Secrets Manager's pins and
/// identity words among them), so its words and their places are fixed.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

void main() {
  test('256 different words, one per byte; the first and the last are '
      'fixed', () {
    expect(tomIdentityWords, hasLength(256));
    expect(tomIdentityWords.toSet(), hasLength(256));
    expect(tomIdentityWords.first, 'acorn');
    expect(tomIdentityWords.last, 'path');
  });

  test(
    'eight words of the SHA-256 of the key, in hyphens; fewer on request',
    () {
      final key = Uint8List.fromList(utf8.encode('demo public key'));
      final words = tomKeyWords(key);
      expect(words.split('-'), hasLength(8));
      expect(tomKeyWords(key, count: 4), words.split('-').take(4).join('-'));
      // The empty key's SHA-256 starts e3 b0 c4 42 98 fc 1c 14.
      expect(
        tomKeyWords(const []),
        [
          0xe3,
          0xb0,
          0xc4,
          0x42,
          0x98,
          0xfc,
          0x1c,
          0x14,
        ].map((b) => tomIdentityWords[b]).join('-'),
      );
    },
  );

  test('named by its words in any case and separator, or by the whole '
      'fingerprint in hex; not by another key\'s', () {
    final key = Uint8List.fromList(utf8.encode('demo public key'));
    final words = tomKeyWords(key);
    expect(tomKeyNamedBy(words, key), isTrue);
    expect(
      tomKeyNamedBy(words.toUpperCase().replaceAll('-', ' '), key),
      isTrue,
    );
    expect(
      tomKeyNamedBy(
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        const [],
      ),
      isTrue,
    );
    expect(tomKeyNamedBy(words, utf8.encode('another key')), isFalse);
  });
}
