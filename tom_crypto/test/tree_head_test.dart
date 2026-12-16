/// Signed tree heads and the split-view book: a head signed and verified with
/// a [TomSigner], a head re-attributed or altered refused, and the book
/// accepting a log that grows honestly while catching one that forks or is
/// rewritten.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tom_crypto/tom_crypto.dart';

TomMerkleTree _treeOf(int n, {int salt = 0}) {
  final tree = TomMerkleTree();
  for (var i = 0; i < n; i++) {
    tree.append([i, salt]);
  }
  return tree;
}

void main() {
  final signer = TomEd25519Signer.generate();
  final at = DateTime.utc(2030, 1, 2, 3, 4, 5);

  Future<TomSignedTreeHead> sth(TomMerkleTree tree, [int? size]) =>
      TomSignedTreeHead.signWith(
        TomTreeHead(
          logId: 'audit',
          treeSize: size ?? tree.size,
          rootHash: tree.rootHash(size),
          timestamp: at,
        ),
        signer,
        keyId: 'k1',
      );

  Future<bool> verify(TomSignedTreeHead s) =>
      s.verifyWith(TomSignatures.ed25519, signer.publicKey);

  test('TH-01: the Ed25519 signer signs what the registry verifies', () async {
    final message = Uint8List.fromList(utf8.encode('hello'));
    final signature = await signer.sign(message);
    expect(signer.algorithm, TomSignatures.ed25519);
    expect(
      await TomSignatures.verify(
        TomSignatures.ed25519,
        signer.publicKey,
        message,
        signature,
      ),
      isTrue,
    );
    expect(() => TomEd25519Signer(Uint8List(31)), throwsArgumentError);
  });

  test('TH-02: a signed head verifies; altered, re-attributed or under '
      'another key it does not', () async {
    final s = await sth(_treeOf(5));
    expect(await verify(s), isTrue);
    expect(s.signedPayload, contains('tom-tree-head-v1'));
    final altered = TomSignedTreeHead(
      head: TomTreeHead(
        logId: 'audit',
        treeSize: 6,
        rootHash: s.head.rootHash,
        timestamp: at,
      ),
      keyId: 'k1',
      signature: s.signature,
    );
    expect(await verify(altered), isFalse);
    final reattributed = TomSignedTreeHead(
      head: s.head,
      keyId: 'k2',
      signature: s.signature,
    );
    expect(await verify(reattributed), isFalse);
    expect(
      await s.verifyWith(
        TomSignatures.ed25519,
        TomEd25519Signer.generate().publicKey,
      ),
      isFalse,
    );
    expect(
      await TomSignedTreeHead(
        head: s.head,
        keyId: 'k1',
        signature: '%%',
      ).verifyWith(TomSignatures.ed25519, signer.publicKey),
      isFalse,
    );
    final back = TomSignedTreeHead.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>,
    );
    expect(back.head, s.head);
    expect(await verify(back), isTrue);
    expect(
      () => TomSignedTreeHead.fromJson({'logId': 'x'}),
      throwsFormatException,
    );
  });

  group('the book', () {
    test('TH-03: an honest log: first, extended, unchanged, older', () async {
      final tree = _treeOf(40);
      final book = TomTreeHeadBook();
      Future<List<List<int>>> proof(int a, int b) async =>
          tree.consistencyProof(a, b);
      expect(
        await book.take(
          await sth(tree, 10),
          verifySignature: verify,
          consistencyProof: proof,
        ),
        TomTreeHeadCheck.first,
      );
      expect(
        await book.take(
          await sth(tree, 33),
          verifySignature: verify,
          consistencyProof: proof,
        ),
        TomTreeHeadCheck.extended,
      );
      expect(
        await book.take(
          await sth(tree, 33),
          verifySignature: verify,
          consistencyProof: proof,
        ),
        TomTreeHeadCheck.unchanged,
      );
      expect(
        await book.take(
          await sth(tree, 20),
          verifySignature: verify,
          consistencyProof: proof,
        ),
        TomTreeHeadCheck.older,
      );
      expect(book.headOf('audit')!.head.treeSize, 33);
      expect(
        book.includes(
          'audit',
          leafHash: tree.leafHashAt(17),
          index: 17,
          proof: tree.inclusionProof(17, 33),
        ),
        isTrue,
      );
      expect(
        book.includes(
          'audit',
          leafHash: tree.leafHashAt(35),
          index: 35,
          proof: tree.inclusionProof(35),
        ),
        isFalse,
      );
      expect(book.splitViews, isEmpty);
    });

    test('TH-04: a rewritten log and a forked root are split views', () async {
      final honest = _treeOf(30);
      final rewritten = _treeOf(30, salt: 1);
      final book = TomTreeHeadBook();
      await book.take(
        await sth(honest, 12),
        verifySignature: verify,
        consistencyProof: (a, b) async => honest.consistencyProof(a, b),
      );
      await expectLater(
        book.take(
          await sth(rewritten),
          verifySignature: verify,
          consistencyProof: (a, b) async => rewritten.consistencyProof(a, b),
        ),
        throwsA(
          isA<TomSplitViewException>().having(
            (e) => e.reason,
            'reason',
            TomSplitViewReason.inconsistent,
          ),
        ),
      );
      await expectLater(
        book.take(
          await sth(rewritten, 12),
          verifySignature: verify,
          consistencyProof: (a, b) async => const [],
        ),
        throwsA(
          isA<TomSplitViewException>().having(
            (e) => e.reason,
            'reason',
            TomSplitViewReason.forkedRoot,
          ),
        ),
      );
      final forged = TomSignedTreeHead(
        head: (await sth(honest)).head,
        keyId: 'k1',
        signature: base64.encode(Uint8List(64)),
      );
      await expectLater(
        book.take(
          forged,
          verifySignature: verify,
          consistencyProof: (a, b) async => honest.consistencyProof(a, b),
        ),
        throwsA(
          isA<TomSplitViewException>().having(
            (e) => e.reason,
            'reason',
            TomSplitViewReason.badSignature,
          ),
        ),
      );
      expect(book.splitViews, hasLength(3));
      expect(book.headOf('audit')!.head.treeSize, 12, reason: 'kept');

      final restored = TomTreeHeadBook.fromJson(
        jsonDecode(jsonEncode(book.toJson())) as Map<String, Object?>,
      );
      expect(restored.headOf('audit')!.head, book.headOf('audit')!.head);
      expect(
        restored.splitViews.map((s) => s.reason),
        book.splitViews.map((s) => s.reason),
      );
    });
  });
}
