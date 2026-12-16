/// An append-only Merkle tree as RFC 9162 (Certificate Transparency 2.0,
/// section 2.1) defines it: its root hash, the inclusion proof of a leaf, the
/// consistency proof between two sizes, and the verification of both.
///
/// - a leaf's hash: SHA-256(0x00 || the leaf's data);
/// - an inner node's hash: SHA-256(0x01 || left || right);
/// - the empty tree's root: SHA-256 of nothing.
///
/// [TomMerkleTree] holds the leaf hashes and answers proofs for any size it
/// has reached; the static verifiers need nothing but the proof, so a client
/// that holds a root checks what a log tells it without the log.
library;

import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';

/// The length of every hash in the tree.
const int tomMerkleHashLength = 32;

/// An append-only Merkle tree of leaf hashes (RFC 9162 2.1).
///
/// Proofs and roots are answered for every size from 0 to [size]: a tree
/// head signed at size 5 stays provable after the tree has grown. The hashes
/// of complete subtrees are kept once computed, so a root or a proof of a
/// large tree costs a few dozen hashes after the first.
class TomMerkleTree {
  /// A tree of [leafHashes], in order.
  TomMerkleTree([Iterable<Uint8List> leafHashes = const []]) {
    leafHashes.forEach(appendLeafHash);
  }

  final List<Uint8List> _leaves = [];

  /// Complete subtrees by `from << 6 | log2(width)`; leaves are not kept twice.
  final Map<int, Uint8List> _complete = {};

  /// How many leaves the tree holds.
  int get size => _leaves.length;

  /// The hash of leaf [index].
  Uint8List leafHashAt(int index) {
    RangeError.checkValidIndex(index, _leaves, 'index');
    return _leaves[index];
  }

  /// Appends the leaf with [data], returning its index.
  int append(List<int> data) => appendLeafHash(leafHash(data));

  /// Appends a leaf by its hash, returning its index; throws [ArgumentError]
  /// for a hash that is not [tomMerkleHashLength] bytes.
  int appendLeafHash(Uint8List hash) {
    if (hash.length != tomMerkleHashLength) {
      throw ArgumentError.value(
        hash.length,
        'hash',
        'a leaf hash has $tomMerkleHashLength bytes',
      );
    }
    _leaves.add(Uint8List.fromList(hash));
    return _leaves.length - 1;
  }

  /// The root hash of the tree of its first [treeSize] leaves (default all).
  Uint8List rootHash([int? treeSize]) {
    final n = _checkSize(treeSize ?? size, 'treeSize');
    return n == 0 ? emptyRootHash : _hash(0, n);
  }

  /// The inclusion proof (audit path, RFC 9162 2.1.3.1) of leaf [index] in the
  /// tree of [treeSize] leaves (default all).
  List<Uint8List> inclusionProof(int index, [int? treeSize]) {
    final n = _checkSize(treeSize ?? size, 'treeSize');
    if (index < 0 || index >= n) {
      throw RangeError.range(index, 0, n - 1, 'index');
    }
    return _path(index, 0, n);
  }

  /// The consistency proof (RFC 9162 2.1.4.1) between the tree of [first]
  /// leaves and the tree of [second] leaves (default all); empty when [first]
  /// is 0 or equals [second].
  List<Uint8List> consistencyProof(int first, [int? second]) {
    final m = _checkSize(second ?? size, 'second');
    if (first < 0 || first > m) {
      throw RangeError.range(first, 0, m, 'first');
    }
    if (first == 0 || first == m) return const [];
    return _subproof(first, 0, m, true);
  }

  int _checkSize(int treeSize, String name) {
    if (treeSize < 0 || treeSize > size) {
      throw RangeError.range(treeSize, 0, size, name);
    }
    return treeSize;
  }

  /// MTH of the leaves `from .. from + width`.
  Uint8List _hash(int from, int width) {
    if (width == 1) return _leaves[from];
    final isComplete = width & (width - 1) == 0;
    final key = isComplete ? from << 6 | width.bitLength - 1 : -1;
    if (isComplete) {
      final known = _complete[key];
      if (known != null) return known;
    }
    final k = _split(width);
    final hash = nodeHash(_hash(from, k), _hash(from + k, width - k));
    if (isComplete) _complete[key] = hash;
    return hash;
  }

  List<Uint8List> _path(int m, int from, int width) {
    if (width == 1) return [];
    final k = _split(width);
    return m < k
        ? [..._path(m, from, k), _hash(from + k, width - k)]
        : [..._path(m - k, from + k, width - k), _hash(from, k)];
  }

  List<Uint8List> _subproof(int m, int from, int width, bool complete) {
    if (m == width) return complete ? [] : [_hash(from, width)];
    final k = _split(width);
    return m <= k
        ? [..._subproof(m, from, k, complete), _hash(from + k, width - k)]
        : [..._subproof(m - k, from + k, width - k, false), _hash(from, k)];
  }

  /// The largest power of two below [n] (n > 1).
  static int _split(int n) {
    var k = 1;
    while (k << 1 < n) {
      k <<= 1;
    }
    return k;
  }

  static Uint8List _sha256(List<int> bytes) =>
      SHA256Digest().process(Uint8List.fromList(bytes));

  /// SHA-256 of nothing: the root of the empty tree.
  static final Uint8List emptyRootHash = _sha256(const []);

  /// SHA-256(0x00 || [data]): a leaf's hash.
  static Uint8List leafHash(List<int> data) => _sha256([0, ...data]);

  /// SHA-256(0x01 || [left] || [right]): an inner node's hash.
  static Uint8List nodeHash(List<int> left, List<int> right) =>
      _sha256([1, ...left, ...right]);

  /// The root hash of a tree of [leafHashes].
  static Uint8List rootOf(Iterable<Uint8List> leafHashes) =>
      TomMerkleTree(leafHashes).rootHash();

  /// Whether [proof] shows leaf [leafHash] at [index] in the tree of
  /// [treeSize] leaves whose root is [rootHash] (RFC 9162 2.1.3.2).
  static bool verifyInclusion({
    required List<int> leafHash,
    required int index,
    required int treeSize,
    required List<List<int>> proof,
    required List<int> rootHash,
  }) {
    if (index < 0 || index >= treeSize) return false;
    var fn = index;
    var sn = treeSize - 1;
    var r = Uint8List.fromList(leafHash);
    for (final p in proof) {
      if (sn == 0) return false;
      if (fn & 1 == 1 || fn == sn) {
        r = nodeHash(p, r);
        while (fn & 1 == 0 && fn != 0) {
          fn >>= 1;
          sn >>= 1;
        }
      } else {
        r = nodeHash(r, p);
      }
      fn >>= 1;
      sn >>= 1;
    }
    return sn == 0 && equalHashes(r, rootHash);
  }

  /// Whether [proof] shows that the tree of [first] leaves with root
  /// [firstRoot] is a prefix of the tree of [second] leaves with root
  /// [secondRoot] (RFC 9162 2.1.4.2).
  static bool verifyConsistency({
    required int first,
    required int second,
    required List<int> firstRoot,
    required List<int> secondRoot,
    required List<List<int>> proof,
  }) {
    if (first < 0 || second < first) return false;
    if (first == second) {
      return proof.isEmpty && equalHashes(firstRoot, secondRoot);
    }
    if (first == 0) return proof.isEmpty;
    if (proof.isEmpty) return false;
    final path = [if (first & (first - 1) == 0) firstRoot, ...proof];
    var fn = first - 1;
    var sn = second - 1;
    while (fn & 1 == 1) {
      fn >>= 1;
      sn >>= 1;
    }
    var fr = Uint8List.fromList(path.first);
    var sr = Uint8List.fromList(path.first);
    for (final c in path.skip(1)) {
      if (sn == 0) return false;
      if (fn & 1 == 1 || fn == sn) {
        fr = nodeHash(c, fr);
        sr = nodeHash(c, sr);
        while (fn & 1 == 0 && fn != 0) {
          fn >>= 1;
          sn >>= 1;
        }
      } else {
        sr = nodeHash(sr, c);
      }
      fn >>= 1;
      sn >>= 1;
    }
    return sn == 0 && equalHashes(fr, firstRoot) && equalHashes(sr, secondRoot);
  }

  /// Whether [a] and [b] are the same bytes, compared in constant time for
  /// equal lengths.
  static bool equalHashes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }
}
