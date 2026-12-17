/// Signed objects: a JSON object's members encoded canonically — the type's
/// label, then each signed member length-prefixed, in the type's order — and
/// a list of signatures by signer keys over those bytes, with Ed25519,
/// ML-DSA-65 (the label as its context) or the composite ML-DSA-65 +
/// Ed25519 (RFC 10073). A receiver accepts an object only when one of the
/// keys it trusts signed it as its policy requires — by default both
/// Ed25519 and ML-DSA-65, or the composite.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart'
    show Ed25519, KeyPairType, Signature, SimpleKeyPair, SimplePublicKey;
import 'package:tom_pqc/tom_pqc.dart';

import 'admission.dart' show tomCanonicalJson;
import 'bytes.dart';

/// A signature algorithm of a signed object, as its `alg` names it.
enum TomObjectSignatureAlgorithm {
  /// Ed25519 over the signed bytes.
  ed25519('ed25519'),

  /// ML-DSA-65 over the signed bytes, the label as its context.
  mlDsa65('ml-dsa-65'),

  /// The composite ML-DSA-65 + Ed25519 (RFC 10073) over the signed bytes,
  /// the label as its application context: valid only when both halves
  /// verify.
  composite('ml-dsa-65-ed25519');

  const TomObjectSignatureAlgorithm(this.wireName);

  /// The `alg` of a signature item.
  final String wireName;

  /// The algorithm of [name], or null.
  static TomObjectSignatureAlgorithm? ofWireName(Object? name) =>
      values.where((a) => a.wireName == name).firstOrNull;
}

/// The text a member is signed as: a string itself, a number or boolean its
/// decimal text, an object or array its canonical JSON ([tomCanonicalJson]),
/// an absent member empty.
String tomSignedMemberText(String name, Object? value) => switch (value) {
  null => '',
  final String s => s,
  final num n => '$n',
  final bool b => '$b',
  _ => tomCanonicalJson(value),
};

/// One type of signed object: its [label] (a domain label, e.g.
/// `acme-grant-v1`, the first thing signed and ML-DSA-65's context) and its
/// signed [fields], in order. Members not in [fields] — `signatures`, and
/// anything unsigned — are not signed.
final class TomSignedObjectType {
  /// The type of [label] signing [fields] in order, each written as
  /// [memberText] says (default [tomSignedMemberText]).
  const TomSignedObjectType({
    required this.label,
    required this.fields,
    this.memberText = tomSignedMemberText,
  });

  /// The domain label.
  final String label;

  /// The signed members, in order.
  final List<String> fields;

  /// How a member's value is written.
  final String Function(String name, Object? value) memberText;

  /// The signed bytes of [object]: `lps(label)`, then `lps` of each of
  /// [fields] as [memberText] writes it.
  Uint8List signedBytes(Map<String, Object?> object) {
    final out = BytesBuilder()..add(tomLps(label));
    for (final name in fields) {
      out.add(tomLps(memberText(name, object[name])));
    }
    return out.toBytes();
  }
}

/// The public half of a signer key: an Ed25519 key, an ML-DSA-65 key, or
/// both (which together are also the composite key), and its id.
final class TomObjectSignerPublicKey {
  /// The key of [ed25519] (32 bytes) and [mlDsa65] (1,952 bytes), either
  /// may be absent; its id is derived under [keyIdLabel].
  TomObjectSignerPublicKey({
    this.ed25519,
    this.mlDsa65,
    required this.keyIdLabel,
  }) : keyId = tomObjectSignerKeyId(keyIdLabel, ed25519, mlDsa65) {
    if (ed25519 == null && mlDsa65 == null) {
      throw ArgumentError('a signer key has an Ed25519 or ML-DSA-65 key');
    }
  }

  /// From `{ed25519, mlDsa65}` in base64.
  factory TomObjectSignerPublicKey.fromJson(
    Map<String, Object?> json, {
    required String keyIdLabel,
  }) => TomObjectSignerPublicKey(
    ed25519: json['ed25519'] == null
        ? null
        : base64.decode(json['ed25519']! as String),
    mlDsa65: json['mlDsa65'] == null
        ? null
        : base64.decode(json['mlDsa65']! as String),
    keyIdLabel: keyIdLabel,
  );

  /// The Ed25519 public key, or null.
  final Uint8List? ed25519;

  /// The ML-DSA-65 public key, or null.
  final Uint8List? mlDsa65;

  /// The label the id is derived under.
  final String keyIdLabel;

  /// The key id ([tomObjectSignerKeyId]).
  final String keyId;

  /// The composite public key (ML-DSA-65, then Ed25519), or null without
  /// both halves.
  Uint8List? get composite => ed25519 == null || mlDsa65 == null
      ? null
      : Uint8List.fromList([...mlDsa65!, ...ed25519!]);

  /// `{ed25519, mlDsa65}` in base64 (the halves it has).
  Map<String, Object?> toJson() => {
    if (ed25519 != null) 'ed25519': base64.encode(ed25519!),
    if (mlDsa65 != null) 'mlDsa65': base64.encode(mlDsa65!),
  };
}

/// A signer key's id: the first 16 bytes, in lower-case hex, of
/// SHA-256(lps([label]) || lp(Ed25519 public) || lp(ML-DSA-65 public)), an
/// absent half as empty.
String tomObjectSignerKeyId(
  String label,
  List<int>? ed25519,
  List<int>? mlDsa65,
) => tomSha256([
  ...tomLps(label),
  ...tomLp(ed25519 ?? const []),
  ...tomLp(mlDsa65 ?? const []),
]).sublist(0, 16).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// A signer key pair from its seeds: Ed25519 (32 bytes), ML-DSA-65 (32
/// bytes), or both — both together also sign as the composite (its secret
/// is the ML-DSA-65 seed, then the Ed25519 seed).
final class TomObjectSigner {
  TomObjectSigner._(this._ed, this._ml, this._composite, this.publicKey);

  final SimpleKeyPair? _ed;
  final MlDsa65KeyPair? _ml;
  final SecretBytes? _composite;

  /// The public half.
  final TomObjectSignerPublicKey publicKey;

  /// Its key id.
  String get keyId => publicKey.keyId;

  /// The key of [ed25519Seed] and [mlDsa65Seed] (either may be absent), its
  /// id derived under [keyIdLabel].
  static Future<TomObjectSigner> fromSeeds({
    List<int>? ed25519Seed,
    List<int>? mlDsa65Seed,
    required String keyIdLabel,
  }) async {
    final ed = ed25519Seed == null
        ? null
        : await Ed25519().newKeyPairFromSeed(ed25519Seed);
    final edPublic = ed == null
        ? null
        : Uint8List.fromList((await ed.extractPublicKey()).bytes);
    final ml = mlDsa65Seed == null
        ? null
        : MlDsa65.keyPairFromSeed(
            SecretBytes.fromBytes(Uint8List.fromList(mlDsa65Seed)),
          );
    final composite = ed25519Seed == null || mlDsa65Seed == null
        ? null
        : SecretBytes.fromBytes(
            Uint8List.fromList([...mlDsa65Seed, ...ed25519Seed]),
          );
    return TomObjectSigner._(
      ed,
      ml,
      composite,
      TomObjectSignerPublicKey(
        ed25519: edPublic,
        mlDsa65: ml?.publicKey,
        keyIdLabel: keyIdLabel,
      ),
    );
  }

  /// The signature items over [bytes] under [label]: one per algorithm of
  /// [algorithms] (default Ed25519 and ML-DSA-65), each
  /// `{alg, keyId, sig}` with the signature in base64. Throws
  /// [ArgumentError] for an algorithm this key cannot sign with.
  Future<List<Map<String, Object?>>> sign(
    String label,
    Uint8List bytes, {
    List<TomObjectSignatureAlgorithm> algorithms = const [
      TomObjectSignatureAlgorithm.ed25519,
      TomObjectSignatureAlgorithm.mlDsa65,
    ],
  }) async {
    final context = Uint8List.fromList(utf8.encode(label));
    return [
      for (final algorithm in algorithms)
        {
          'alg': algorithm.wireName,
          'keyId': keyId,
          'sig': base64.encode(switch (algorithm) {
            TomObjectSignatureAlgorithm.ed25519 => (await Ed25519().sign(
              bytes,
              keyPair: _need(_ed, algorithm),
            )).bytes,
            TomObjectSignatureAlgorithm.mlDsa65 => MlDsa65.sign(
              bytes,
              _need(_ml, algorithm).secretKey,
              context: context,
            ),
            TomObjectSignatureAlgorithm.composite => await MlDsa65Ed25519.sign(
              bytes,
              _need(_composite, algorithm),
              context: context,
            ),
          }),
        },
    ];
  }

  /// [object] of [type] with its `signatures` made by this key.
  Future<Map<String, Object?>> signObject(
    TomSignedObjectType type,
    Map<String, Object?> object, {
    List<TomObjectSignatureAlgorithm> algorithms = const [
      TomObjectSignatureAlgorithm.ed25519,
      TomObjectSignatureAlgorithm.mlDsa65,
    ],
  }) async => {
    ...object,
    'signatures': await sign(
      type.label,
      type.signedBytes(object),
      algorithms: algorithms,
    ),
  };

  static T _need<T>(T? part, TomObjectSignatureAlgorithm algorithm) =>
      part ??
      (throw ArgumentError.value(
        algorithm.wireName,
        'algorithms',
        'this key has no ${algorithm.wireName} part',
      ));

  /// Forgets the secret parts.
  void dispose() {
    _ed?.destroy();
    _ml?.dispose();
    _composite?.dispose();
  }
}

/// What makes a key's signatures enough: the object is accepted when, for
/// one of [anyOf], every algorithm of that set verified by the same key.
final class TomSignaturePolicy {
  /// The policy of [anyOf].
  const TomSignaturePolicy(this.anyOf);

  /// Both Ed25519 and ML-DSA-65 (two items), or the composite (one): the
  /// default.
  static const TomSignaturePolicy hybrid = TomSignaturePolicy([
    {TomObjectSignatureAlgorithm.ed25519, TomObjectSignatureAlgorithm.mlDsa65},
    {TomObjectSignatureAlgorithm.composite},
  ]);

  /// Both Ed25519 and ML-DSA-65, as two items only.
  static const TomSignaturePolicy bothItems = TomSignaturePolicy([
    {TomObjectSignatureAlgorithm.ed25519, TomObjectSignatureAlgorithm.mlDsa65},
  ]);

  /// The alternatives, each a set of algorithms that must all verify.
  final List<Set<TomObjectSignatureAlgorithm>> anyOf;

  /// Whether [verified] (the algorithms one key's items verified with)
  /// satisfy the policy.
  bool satisfiedBy(Set<TomObjectSignatureAlgorithm> verified) =>
      anyOf.any((required) => verified.containsAll(required));
}

/// The signature items of [object]'s `signatures` member (malformed items
/// left out).
List<Map<String, Object?>> tomSignaturesOf(Map<String, Object?> object) {
  final list = object['signatures'];
  if (list is! List) return const [];
  return [
    for (final item in list)
      if (item is Map) item.cast<String, Object?>(),
  ];
}

/// The algorithms with which [signatures] carry a valid signature by [key]
/// over [bytes] under [label]. An item with another key id, an unknown
/// algorithm, a signature that is no base64 or does not verify counts for
/// nothing.
Future<Set<TomObjectSignatureAlgorithm>> tomVerifiedAlgorithms(
  TomObjectSignerPublicKey key,
  String label,
  Uint8List bytes,
  List<Map<String, Object?>> signatures,
) async {
  final context = Uint8List.fromList(utf8.encode(label));
  final verified = <TomObjectSignatureAlgorithm>{};
  for (final item in signatures) {
    if (item['keyId'] != key.keyId) continue;
    final algorithm = TomObjectSignatureAlgorithm.ofWireName(item['alg']);
    if (algorithm == null || verified.contains(algorithm)) continue;
    final Uint8List sig;
    try {
      sig = base64.decode(item['sig']! as String);
    } on Object {
      continue;
    }
    final ok = switch (algorithm) {
      TomObjectSignatureAlgorithm.ed25519 =>
        key.ed25519 != null &&
            await Ed25519().verify(
              bytes,
              signature: Signature(
                sig,
                publicKey: SimplePublicKey(
                  key.ed25519!,
                  type: KeyPairType.ed25519,
                ),
              ),
            ),
      TomObjectSignatureAlgorithm.mlDsa65 =>
        key.mlDsa65 != null &&
            _safe(
              () => MlDsa65.verify(bytes, sig, key.mlDsa65!, context: context),
            ),
      TomObjectSignatureAlgorithm.composite =>
        key.composite != null &&
            await _safeAsync(
              () => MlDsa65Ed25519.verify(
                bytes,
                sig,
                key.composite!,
                context: context,
              ),
            ),
    };
    if (ok) verified.add(algorithm);
  }
  return verified;
}

bool _safe(bool Function() check) {
  try {
    return check();
  } on Object {
    return false;
  }
}

Future<bool> _safeAsync(Future<bool> Function() check) async {
  try {
    return await check();
  } on Object {
    return false;
  }
}

/// Whether [signatures] carry signatures by [key] over [bytes] under
/// [label] that satisfy [policy].
Future<bool> tomSignedBy(
  TomObjectSignerPublicKey key,
  String label,
  Uint8List bytes,
  List<Map<String, Object?>> signatures, {
  TomSignaturePolicy policy = TomSignaturePolicy.hybrid,
}) async => policy.satisfiedBy(
  await tomVerifiedAlgorithms(key, label, bytes, signatures),
);

/// The key among [trusted] whose signatures on [object] (of [type]) satisfy
/// [policy], or null: the object is accepted only then.
Future<TomObjectSignerPublicKey?> tomSignedObjectAcceptedBy(
  TomSignedObjectType type,
  Map<String, Object?> object,
  Iterable<TomObjectSignerPublicKey> trusted, {
  TomSignaturePolicy policy = TomSignaturePolicy.hybrid,
}) async {
  final Uint8List bytes;
  try {
    bytes = type.signedBytes(object);
  } on Object {
    return null;
  }
  final signatures = tomSignaturesOf(object);
  for (final key in trusted) {
    if (await tomSignedBy(key, type.label, bytes, signatures, policy: policy)) {
      return key;
    }
  }
  return null;
}
