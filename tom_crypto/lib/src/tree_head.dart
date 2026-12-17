/// Signed tree heads of a Merkle log (RFC 9162 4.10 in spirit): the claim
/// *log `logId` had `treeSize` leaves with root `rootHash` at `timestamp`*,
/// signed by a key the client knows; and [TomTreeHeadBook], what a client
/// keeps of the heads it verified so that a log showing it one history and
/// another client a different one — a split view — or rewriting its own past
/// is detected.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'constant_time.dart';
import 'merkle_tree.dart';
import 'signatures.dart';

/// The claim a log makes about itself at a moment.
class TomTreeHead {
  /// A head of [logId] with [treeSize] leaves and [rootHash] at [timestamp].
  TomTreeHead({
    required this.logId,
    required this.treeSize,
    required List<int> rootHash,
    required DateTime timestamp,
  }) : rootHash = Uint8List.fromList(rootHash),
       timestamp = timestamp.toUtc() {
    if (treeSize < 0) {
      throw ArgumentError.value(treeSize, 'treeSize', 'negative');
    }
    if (rootHash.length != tomMerkleHashLength) {
      throw ArgumentError.value(
        rootHash.length,
        'rootHash',
        'a root hash has $tomMerkleHashLength bytes',
      );
    }
  }

  /// The head of [tree] as it stands now.
  factory TomTreeHead.of(
    TomMerkleTree tree, {
    required String logId,
    required DateTime timestamp,
  }) => TomTreeHead(
    logId: logId,
    treeSize: tree.size,
    rootHash: tree.rootHash(),
    timestamp: timestamp,
  );

  /// The log the head belongs to.
  final String logId;

  /// How many leaves the tree held.
  final int treeSize;

  /// The tree's root hash.
  final Uint8List rootHash;

  /// When the head was taken, in UTC.
  final DateTime timestamp;

  /// The head as JSON: the root hash in base64.
  Map<String, Object?> toJson() => {
    'logId': logId,
    'treeSize': treeSize,
    'rootHash': base64.encode(rootHash),
    'timestamp': timestamp.toIso8601String(),
  };

  /// The head in [json]; throws [FormatException] for any other shape.
  factory TomTreeHead.fromJson(Map<String, Object?> json) {
    final logId = json['logId'];
    final treeSize = json['treeSize'];
    final rootHash = json['rootHash'];
    final timestamp = json['timestamp'];
    if (logId is! String ||
        treeSize is! int ||
        rootHash is! String ||
        timestamp is! String) {
      throw const FormatException('not a tree head');
    }
    try {
      return TomTreeHead(
        logId: logId,
        treeSize: treeSize,
        rootHash: base64.decode(rootHash),
        timestamp: DateTime.parse(timestamp),
      );
    } on ArgumentError catch (e) {
      throw FormatException('not a tree head: ${e.message}');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TomTreeHead &&
      other.logId == logId &&
      other.treeSize == treeSize &&
      tomConstantTimeBytesEquals(other.rootHash, rootHash) &&
      other.timestamp == timestamp;

  @override
  int get hashCode => Object.hash(logId, treeSize, timestamp);
}

/// A [TomTreeHead] signed by the key [keyId].
///
/// The signature covers [signedPayload]: canonical JSON of the head and the
/// key id, fixed key order, under the label `tom-tree-head-v1`, so a head
/// cannot be re-attributed to another key or mistaken for another signed
/// object.
class TomSignedTreeHead {
  /// [head] with [signature] (base64) by [keyId].
  const TomSignedTreeHead({
    required this.head,
    required this.keyId,
    required this.signature,
  });

  /// The label every signed payload carries.
  static const String label = 'tom-tree-head-v1';

  /// The head.
  final TomTreeHead head;

  /// The key that signed it.
  final String keyId;

  /// The base64 signature over [signedPayload].
  final String signature;

  /// The string a signature over [head] by [keyId] covers.
  static String payloadOf(TomTreeHead head, String keyId) => jsonEncode({
    'label': label,
    'logId': head.logId,
    'treeSize': head.treeSize,
    'rootHash': base64.encode(head.rootHash),
    'timestamp': head.timestamp.toIso8601String(),
    'keyId': keyId,
  });

  /// The string [signature] covers.
  String get signedPayload => payloadOf(head, keyId);

  /// [head] signed by [signer] — a function answering the base64 signature of
  /// a payload, as an audit anchor signer does — under [keyId].
  static Future<TomSignedTreeHead> sign(
    TomTreeHead head, {
    required String keyId,
    required Future<String> Function(String payload) signer,
  }) async => TomSignedTreeHead(
    head: head,
    keyId: keyId,
    signature: await signer(payloadOf(head, keyId)),
  );

  /// [head] signed by the [TomSigner] [signer] under [keyId].
  static Future<TomSignedTreeHead> signWith(
    TomTreeHead head,
    TomSigner signer, {
    required String keyId,
  }) => sign(
    head,
    keyId: keyId,
    signer: (payload) async => base64.encode(
      await signer.sign(Uint8List.fromList(utf8.encode(payload))),
    ),
  );

  /// Whether [signature] is a valid [algorithm] signature (a [TomSignatures]
  /// name) of [signedPayload] under [publicKey]. Malformed input is `false`.
  Future<bool> verifyWith(String algorithm, Uint8List publicKey) async {
    final Uint8List bytes;
    try {
      bytes = base64.decode(signature);
    } on FormatException {
      return false;
    }
    return TomSignatures.verify(
      algorithm,
      publicKey,
      Uint8List.fromList(utf8.encode(signedPayload)),
      bytes,
    );
  }

  /// The signed head as JSON.
  Map<String, Object?> toJson() => {
    ...head.toJson(),
    'keyId': keyId,
    'signature': signature,
  };

  /// The signed head in [json]; throws [FormatException] for any other shape.
  factory TomSignedTreeHead.fromJson(Map<String, Object?> json) {
    final keyId = json['keyId'];
    final signature = json['signature'];
    if (keyId is! String || signature is! String) {
      throw const FormatException('not a signed tree head');
    }
    return TomSignedTreeHead(
      head: TomTreeHead.fromJson(json),
      keyId: keyId,
      signature: signature,
    );
  }
}

/// Why [TomTreeHeadBook.take] refused a head.
enum TomSplitViewReason {
  /// The head's signature does not verify.
  badSignature,

  /// A head of the same size as one verified before, with another root.
  forkedRoot,

  /// The consistency proof between the head verified before and this one
  /// does not verify: the log was rewritten, or shows another history.
  inconsistent,
}

/// What [TomTreeHeadBook.take] found.
enum TomTreeHeadCheck {
  /// The first head of its log, now remembered.
  first,

  /// A larger head, proven to extend the one remembered; now remembered.
  extended,

  /// The head remembered, again.
  unchanged,

  /// A smaller head, proven a prefix of the one remembered; the larger one is
  /// kept.
  older,
}

/// A head a log showed that contradicts what the client verified before.
class TomSplitViewException implements Exception {
  /// The contradiction [reason] between [remembered] and [presented].
  const TomSplitViewException({
    required this.reason,
    required this.presented,
    this.remembered,
  });

  /// Why the head was refused.
  final TomSplitViewReason reason;

  /// The head the log showed.
  final TomSignedTreeHead presented;

  /// The head the client had verified before, when one is concerned.
  final TomSignedTreeHead? remembered;

  @override
  String toString() =>
      'TomSplitViewException(${reason.name}: log ${presented.head.logId} '
      'size ${presented.head.treeSize}'
      '${remembered == null ? '' : ' vs remembered size ${remembered!.head.treeSize}'})';
}

/// The heads a client verified, per log: the generic half of split-view
/// detection.
///
/// A client [take]s every signed head a log shows it. The book checks the
/// signature, then proves the head consistent with the largest head it holds
/// for that log — asking the log for the consistency proof — and remembers the
/// larger. A head that contradicts what was verified before raises
/// [TomSplitViewException], and the book keeps the contradiction in
/// [splitViews]. Two clients exchanging the heads they hold (gossip) and
/// [take]ing each other's find a log that shows them different histories.
///
/// The book is plain data ([toJson], [TomTreeHeadBook.fromJson]) so a client
/// keeps it beside its own state; nothing in it is secret.
class TomTreeHeadBook {
  /// An empty book.
  TomTreeHeadBook();

  final Map<String, TomSignedTreeHead> _heads = {};

  /// Every contradiction found, oldest first.
  final List<TomSplitViewException> splitViews = [];

  /// The largest verified head of [logId], or `null`.
  TomSignedTreeHead? headOf(String logId) => _heads[logId];

  /// The logs the book holds heads of.
  Iterable<String> get logIds => _heads.keys;

  /// Checks [sth] and remembers it when it is the largest verified head of its
  /// log.
  ///
  /// [verifySignature] answers whether its signature is good (for a key the
  /// client knows: [TomSignedTreeHead.verifyWith] for a [TomSignatures]
  /// algorithm); [consistencyProof] asks the log for the proof between two
  /// sizes. Throws [TomSplitViewException] — recorded in [splitViews] — for a
  /// bad signature, a second root at one size, or a proof that fails.
  Future<TomTreeHeadCheck> take(
    TomSignedTreeHead sth, {
    required Future<bool> Function(TomSignedTreeHead sth) verifySignature,
    required Future<List<List<int>>> Function(int first, int second)
    consistencyProof,
  }) async {
    if (!await verifySignature(sth)) {
      _raise(TomSplitViewReason.badSignature, sth, null);
    }
    final known = _heads[sth.head.logId];
    if (known == null) {
      _heads[sth.head.logId] = sth;
      return TomTreeHeadCheck.first;
    }
    final a = known.head;
    final b = sth.head;
    if (a.treeSize == b.treeSize) {
      if (!tomConstantTimeBytesEquals(a.rootHash, b.rootHash)) {
        _raise(TomSplitViewReason.forkedRoot, sth, known);
      }
      return TomTreeHeadCheck.unchanged;
    }
    final (smaller, larger) = a.treeSize < b.treeSize ? (a, b) : (b, a);
    final proof = await consistencyProof(smaller.treeSize, larger.treeSize);
    final consistent = TomMerkleTree.verifyConsistency(
      first: smaller.treeSize,
      second: larger.treeSize,
      firstRoot: smaller.rootHash,
      secondRoot: larger.rootHash,
      proof: proof,
    );
    if (!consistent) _raise(TomSplitViewReason.inconsistent, sth, known);
    if (b.treeSize < a.treeSize) return TomTreeHeadCheck.older;
    _heads[b.logId] = sth;
    return TomTreeHeadCheck.extended;
  }

  /// Whether [proof] shows the leaf [leafHash] at [index] in the tree of the
  /// largest verified head of [logId]; `false` without one, or for an index
  /// beyond it.
  bool includes(
    String logId, {
    required List<int> leafHash,
    required int index,
    required List<List<int>> proof,
  }) {
    final head = _heads[logId]?.head;
    return head != null &&
        TomMerkleTree.verifyInclusion(
          leafHash: leafHash,
          index: index,
          treeSize: head.treeSize,
          proof: proof,
          rootHash: head.rootHash,
        );
  }

  Never _raise(
    TomSplitViewReason reason,
    TomSignedTreeHead presented,
    TomSignedTreeHead? remembered,
  ) {
    final split = TomSplitViewException(
      reason: reason,
      presented: presented,
      remembered: remembered,
    );
    splitViews.add(split);
    throw split;
  }

  /// The book as JSON: the heads, and the split views found.
  Map<String, Object?> toJson() => {
    'heads': [for (final h in _heads.values) h.toJson()],
    'splitViews': [
      for (final s in splitViews)
        {
          'reason': s.reason.name,
          'presented': s.presented.toJson(),
          if (s.remembered != null) 'remembered': s.remembered!.toJson(),
        },
    ],
  };

  /// The book [json] holds; throws [FormatException] for any other shape.
  factory TomTreeHeadBook.fromJson(Map<String, Object?> json) {
    final book = TomTreeHeadBook();
    final heads = json['heads'];
    final splits = json['splitViews'] ?? const <Object?>[];
    if (heads is! List || splits is! List) {
      throw const FormatException('not a tree head book');
    }
    for (final h in heads) {
      if (h is! Map) throw const FormatException('not a tree head book');
      final sth = TomSignedTreeHead.fromJson(h.cast<String, Object?>());
      book._heads[sth.head.logId] = sth;
    }
    for (final s in splits) {
      if (s is! Map) throw const FormatException('not a tree head book');
      final remembered = s['remembered'];
      book.splitViews.add(
        TomSplitViewException(
          reason: TomSplitViewReason.values.byName('${s['reason']}'),
          presented: TomSignedTreeHead.fromJson(
            (s['presented'] as Map).cast<String, Object?>(),
          ),
          remembered: remembered is Map
              ? TomSignedTreeHead.fromJson(remembered.cast<String, Object?>())
              : null,
        ),
      );
    }
    return book;
  }
}
