/// The RFC 9162 Merkle tree: the reference vectors of Certificate
/// Transparency (RFC 6962's tree, as the CT test suites state it), proofs of
/// every leaf and every pair of sizes checked against the verifiers for trees
/// up to a few thousand leaves, and a rewritten tree caught by both proofs.
library;

import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _unhex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);

/// The eight leaves of the Certificate Transparency reference tree.
final _leaves = [
  '',
  '00',
  '10',
  '2021',
  '3031',
  '40414243',
  '5051525354555657',
  '606162636465666768696a6b6c6d6e6f',
].map(_unhex).toList();

/// Its roots at sizes 1 to 8.
const _roots = [
  '6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d',
  'fac54203e7cc696cf0dfcb42c92a1d9dbaf70ad9e621f4bd8d98662f00e3c125',
  'aeb6bcfe274b70a14fb067a5e5578264db0fa9b51af5e0ba159158f329e06e77',
  'd37ee418976dd95753c1c73862b9398fa2a2cf9b4ff0fdfe8b30cd95209614b7',
  '4e3bbb1f7b478dcfe71fb631631519a3bca12c9aefca1612bfce4c13a86264d4',
  '76e67dadbcdf1e10e1b74ddc608abd2f98dfb16fbce75277b5232a127f2087ef',
  'ddb89be403809e325750d3d263cd78929c2942b7942a34b77e122c9594a74c8c',
  '5dc9da79a70659a9ad559cb701ded9a2ab9d823aad2f4960cfe370eff4604328',
];

TomMerkleTree _treeOf(int n) {
  final tree = TomMerkleTree();
  for (var i = 0; i < n; i++) {
    tree.append([i & 0xff, i >> 8 & 0xff, i >> 16 & 0xff, 7]);
  }
  return tree;
}

void main() {
  group('reference vectors', () {
    final tree = TomMerkleTree();
    for (final leaf in _leaves) {
      tree.append(leaf);
    }

    test('MT-01: the empty root is SHA-256 of nothing', () {
      expect(
        _hex(TomMerkleTree.emptyRootHash),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        _hex(TomMerkleTree().rootHash()),
        _hex(TomMerkleTree.emptyRootHash),
      );
    });

    test('MT-02: the roots at sizes 1 to 8', () {
      for (var n = 1; n <= 8; n++) {
        expect(_hex(tree.rootHash(n)), _roots[n - 1], reason: 'size $n');
      }
    });

    test('MT-03: the inclusion proofs of the reference suite', () {
      final cases = <(int, int, List<String>)>[
        (0, 1, []),
        (
          0,
          8,
          [
            '96a296d224f285c67bee93c30f8a309157f0daa35dc5b87e410b78630a09cfc7',
            '5f083f0a1a33ca076a95279832580db3e0ef4584bdff1f54c8a360f50de3031e',
            '6b47aaf29ee3c2af9af889bc1fb9254dabd31177f16232dd6aab035ca39bf6e4',
          ],
        ),
        (
          5,
          8,
          [
            'bc1a0643b12e4d2d7c77918f44e0f4f79a838b6cf9ec5b5c283e1f4d88599e6b',
            'ca854ea128ed050b41b35ffc1b87b8eb2bde461e9e3b5596ece6b9d5975a0ae0',
            'd37ee418976dd95753c1c73862b9398fa2a2cf9b4ff0fdfe8b30cd95209614b7',
          ],
        ),
        (
          2,
          3,
          ['fac54203e7cc696cf0dfcb42c92a1d9dbaf70ad9e621f4bd8d98662f00e3c125'],
        ),
        (
          1,
          5,
          [
            '6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d',
            '5f083f0a1a33ca076a95279832580db3e0ef4584bdff1f54c8a360f50de3031e',
            'bc1a0643b12e4d2d7c77918f44e0f4f79a838b6cf9ec5b5c283e1f4d88599e6b',
          ],
        ),
      ];
      for (final (index, size, path) in cases) {
        final proof = tree.inclusionProof(index, size);
        expect(proof.map(_hex).toList(), path, reason: '$index of $size');
        expect(
          TomMerkleTree.verifyInclusion(
            leafHash: tree.leafHashAt(index),
            index: index,
            treeSize: size,
            proof: proof,
            rootHash: tree.rootHash(size),
          ),
          isTrue,
        );
      }
    });

    test('MT-04: the consistency proofs of the reference suite', () {
      final cases = <(int, int, List<String>)>[
        (1, 1, []),
        (
          1,
          8,
          [
            '96a296d224f285c67bee93c30f8a309157f0daa35dc5b87e410b78630a09cfc7',
            '5f083f0a1a33ca076a95279832580db3e0ef4584bdff1f54c8a360f50de3031e',
            '6b47aaf29ee3c2af9af889bc1fb9254dabd31177f16232dd6aab035ca39bf6e4',
          ],
        ),
        (
          6,
          8,
          [
            '0ebc5d3437fbe2db158b9f126a1d118e308181031d0a949f8dededebc558ef6a',
            'ca854ea128ed050b41b35ffc1b87b8eb2bde461e9e3b5596ece6b9d5975a0ae0',
            'd37ee418976dd95753c1c73862b9398fa2a2cf9b4ff0fdfe8b30cd95209614b7',
          ],
        ),
        (
          2,
          5,
          [
            '5f083f0a1a33ca076a95279832580db3e0ef4584bdff1f54c8a360f50de3031e',
            'bc1a0643b12e4d2d7c77918f44e0f4f79a838b6cf9ec5b5c283e1f4d88599e6b',
          ],
        ),
      ];
      for (final (first, second, path) in cases) {
        final proof = tree.consistencyProof(first, second);
        expect(proof.map(_hex).toList(), path, reason: '$first → $second');
        expect(
          TomMerkleTree.verifyConsistency(
            first: first,
            second: second,
            firstRoot: tree.rootHash(first),
            secondRoot: tree.rootHash(second),
            proof: proof,
          ),
          isTrue,
        );
      }
    });
  });

  group('every proof', () {
    test('MT-05: every leaf of every size up to 64, every size pair', () {
      final tree = _treeOf(64);
      for (var n = 1; n <= 64; n++) {
        final root = tree.rootHash(n);
        for (var i = 0; i < n; i++) {
          expect(
            TomMerkleTree.verifyInclusion(
              leafHash: tree.leafHashAt(i),
              index: i,
              treeSize: n,
              proof: tree.inclusionProof(i, n),
              rootHash: root,
            ),
            isTrue,
            reason: 'leaf $i of $n',
          );
        }
        for (var m = 0; m <= n; m++) {
          expect(
            TomMerkleTree.verifyConsistency(
              first: m,
              second: n,
              firstRoot: tree.rootHash(m),
              secondRoot: root,
              proof: tree.consistencyProof(m, n),
            ),
            isTrue,
            reason: '$m → $n',
          );
        }
      }
    });

    test('MT-06: a tree of 3000 leaves: sampled leaves and sizes', () {
      final tree = _treeOf(3000);
      final reference = TomMerkleTree.rootOf([
        for (var i = 0; i < 3000; i++) tree.leafHashAt(i),
      ]);
      expect(tree.rootHash(), reference);
      for (final n in [1, 2, 3, 7, 1024, 1025, 2047, 2999, 3000]) {
        final root = tree.rootHash(n);
        for (final i in {0, n ~/ 3, n ~/ 2, n - 1}) {
          expect(
            TomMerkleTree.verifyInclusion(
              leafHash: tree.leafHashAt(i),
              index: i,
              treeSize: n,
              proof: tree.inclusionProof(i, n),
              rootHash: root,
            ),
            isTrue,
            reason: 'leaf $i of $n',
          );
        }
        for (final m in {1, n ~/ 2, n - 1}) {
          expect(
            TomMerkleTree.verifyConsistency(
              first: m,
              second: 3000,
              firstRoot: tree.rootHash(m),
              secondRoot: tree.rootHash(),
              proof: tree.consistencyProof(m),
            ),
            isTrue,
            reason: '$m → 3000',
          );
        }
      }
    });
  });

  group('a rewritten tree', () {
    test('MT-07: a changed leaf fails inclusion and consistency', () {
      final honest = _treeOf(20);
      final head = honest.rootHash(12);
      final forged = TomMerkleTree([
        for (var i = 0; i < 20; i++)
          i == 5 ? TomMerkleTree.leafHash([9, 9]) : honest.leafHashAt(i),
      ]);
      expect(
        TomMerkleTree.verifyConsistency(
          first: 12,
          second: 20,
          firstRoot: head,
          secondRoot: forged.rootHash(),
          proof: forged.consistencyProof(12),
        ),
        isFalse,
      );
      expect(
        TomMerkleTree.verifyInclusion(
          leafHash: honest.leafHashAt(5),
          index: 5,
          treeSize: 20,
          proof: forged.inclusionProof(5),
          rootHash: forged.rootHash(),
        ),
        isFalse,
      );
    });

    test('MT-08: a truncated or wrongly sized proof is refused', () {
      final tree = _treeOf(9);
      final proof = tree.inclusionProof(4);
      bool incl(List<List<int>> p, {int index = 4, int size = 9}) =>
          TomMerkleTree.verifyInclusion(
            leafHash: tree.leafHashAt(4),
            index: index,
            treeSize: size,
            proof: p,
            rootHash: tree.rootHash(),
          );
      expect(incl(proof), isTrue);
      expect(incl(proof.sublist(1)), isFalse);
      expect(incl([...proof, proof.first]), isFalse);
      expect(incl(proof, index: 5), isFalse);
      expect(incl(proof, size: 6), isFalse);
      expect(incl(proof, index: 9), isFalse);
      expect(
        TomMerkleTree.verifyConsistency(
          first: 3,
          second: 9,
          firstRoot: tree.rootHash(3),
          secondRoot: tree.rootHash(),
          proof: const [],
        ),
        isFalse,
      );
    });

    test(
      'MT-09: out-of-range requests and malformed leaf hashes are refused',
      () {
        final tree = _treeOf(4);
        expect(() => tree.rootHash(5), throwsRangeError);
        expect(() => tree.inclusionProof(4), throwsRangeError);
        expect(() => tree.consistencyProof(5), throwsRangeError);
        expect(() => tree.appendLeafHash(Uint8List(31)), throwsArgumentError);
      },
    );
  });
}
