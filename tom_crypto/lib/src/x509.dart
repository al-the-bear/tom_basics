/// X.509 certificates and certificate revocation lists (RFC 5280): reading
/// them, checking a signature, a chain up to trusted certificates at a given
/// time, and whether a list revokes a certificate.
library;

import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;
import 'package:tom_basics/tom_basics.dart';

import 'der.dart';
import 'ecdsa.dart';
import 'rsa_pss.dart';

/// Thrown when a certificate cannot be read, or a chain does not hold.
class TomX509Exception extends TomBaseException {
  /// Creates the exception; [key] is one of the keys below.
  TomX509Exception(
    super.key,
    super.defaultUserMessage, {
    super.parameters,
    super.rootException,
  });

  /// `x509.malformed`: not a certificate this reader understands.
  static const String malformed = 'x509.malformed';

  /// `x509.unsupported_algorithm`: a signature or key algorithm not supported
  /// (supported: ECDSA over P-256 / P-384 with SHA-256/384/512, RSA PKCS #1
  /// v1.5 with SHA-256/384/512).
  static const String unsupportedAlgorithm = 'x509.unsupported_algorithm';

  /// `x509.chain.untrusted`: no path from the certificate to a trusted one.
  static const String untrusted = 'x509.chain.untrusted';

  /// `x509.chain.not_valid_at`: a certificate of the path is not valid at the
  /// time checked.
  static const String notValidAt = 'x509.chain.not_valid_at';

  /// `x509.chain.not_ca`: an issuer that may not issue certificates (no
  /// basicConstraints cA, no keyCertSign, or its path length exceeded).
  static const String notCa = 'x509.chain.not_ca';

  /// `x509.chain.critical_extension`: a certificate of the path carries a
  /// critical extension this checker does not process.
  static const String criticalExtension = 'x509.chain.critical_extension';
}

/// Well-known object identifiers of X.509 and its algorithms.
abstract final class TomX509Oid {
  /// `id-ecPublicKey`.
  static const String ecPublicKey = '1.2.840.10045.2.1';

  /// `rsaEncryption`.
  static const String rsaEncryption = '1.2.840.113549.1.1.1';

  /// `ecdsa-with-SHA256`.
  static const String ecdsaWithSha256 = '1.2.840.10045.4.3.2';

  /// `ecdsa-with-SHA384`.
  static const String ecdsaWithSha384 = '1.2.840.10045.4.3.3';

  /// `ecdsa-with-SHA512`.
  static const String ecdsaWithSha512 = '1.2.840.10045.4.3.4';

  /// `sha256WithRSAEncryption`.
  static const String sha256WithRsa = '1.2.840.113549.1.1.11';

  /// `sha384WithRSAEncryption`.
  static const String sha384WithRsa = '1.2.840.113549.1.1.12';

  /// `sha512WithRSAEncryption`.
  static const String sha512WithRsa = '1.2.840.113549.1.1.13';

  /// `id-RSASSA-PSS`: an RSASSA-PSS signature, its parameters in the
  /// AlgorithmIdentifier; also a key restricted to it (RFC 4055).
  static const String rsassaPss = TomRsaPssParameters.oid;

  /// `id-ce-cRLNumber`.
  static const String crlNumber = '2.5.29.20';

  /// `id-ce-cRLReasons`.
  static const String crlReason = '2.5.29.21';

  /// `id-ce-subjectKeyIdentifier`.
  static const String subjectKeyIdentifier = '2.5.29.14';

  /// `id-ce-keyUsage`.
  static const String keyUsage = '2.5.29.15';

  /// `id-ce-subjectAltName`.
  static const String subjectAltName = '2.5.29.17';

  /// `id-ce-basicConstraints`.
  static const String basicConstraints = '2.5.29.19';

  /// `id-ce-authorityKeyIdentifier`.
  static const String authorityKeyIdentifier = '2.5.29.35';

  /// `id-ce-extKeyUsage`.
  static const String extendedKeyUsage = '2.5.29.37';

  /// `id-at-commonName`.
  static const String commonName = '2.5.4.3';
}

/// A distinguished name: its DER and its attributes in order.
final class TomX509Name {
  TomX509Name._(this.encoded, this.attributes);

  /// The name's DER, as compared when a chain links an issuer to a subject.
  final Uint8List encoded;

  /// Every attribute (type OID, value as text), in the order of the name.
  final List<(String, String)> attributes;

  /// The first common name (`CN`), or null.
  String? get commonName {
    for (final (oid, value) in attributes) {
      if (oid == TomX509Oid.commonName) return value;
    }
    return null;
  }

  static const Map<String, String> _short = {
    '2.5.4.3': 'CN',
    '2.5.4.6': 'C',
    '2.5.4.7': 'L',
    '2.5.4.8': 'ST',
    '2.5.4.10': 'O',
    '2.5.4.11': 'OU',
    '1.2.840.113549.1.9.1': 'E',
  };

  /// `CN=..., O=..., C=...` in the order of the name.
  @override
  String toString() => [
    for (final (oid, value) in attributes) '${_short[oid] ?? oid}=$value',
  ].join(', ');

  /// Whether [other] is the same name (byte for byte).
  bool sameAs(TomX509Name other) => _equal(encoded, other.encoded);

  static TomX509Name _read(TomDerElement name) {
    name.expect(TomDerTag.sequence, 'a name');
    final attributes = <(String, String)>[];
    for (final rdn in name.children) {
      rdn.expect(TomDerTag.set, 'a relative distinguished name');
      for (final atv in rdn.children) {
        final parts = atv.expect(TomDerTag.sequence).children;
        if (parts.length != 2) throw TomDerException('an attribute');
        String value;
        try {
          value = parts[1].string;
        } on TomDerException {
          value = '#${_hex(parts[1].encoded)}';
        }
        attributes.add((parts[0].objectIdentifier, value));
      }
    }
    return TomX509Name._(Uint8List.fromList(name.encoded), attributes);
  }
}

/// A certificate's `SubjectPublicKeyInfo`: the algorithm and the key.
final class TomSubjectPublicKeyInfo {
  TomSubjectPublicKeyInfo._(
    this.encoded,
    this.algorithm,
    this.parameters,
    this.keyBytes,
  );

  /// The DER of the whole `SubjectPublicKeyInfo`.
  final Uint8List encoded;

  /// The algorithm's object identifier ([TomX509Oid.ecPublicKey],
  /// [TomX509Oid.rsaEncryption], ...).
  final String algorithm;

  /// The parameters' object identifier when they are one (an EC key's curve),
  /// else null.
  final String? parameters;

  /// The bits of `subjectPublicKey`: an EC point, or a DER `RSAPublicKey`.
  final Uint8List keyBytes;

  /// The `SubjectPublicKeyInfo` in [der] (with nothing after it).
  static TomSubjectPublicKeyInfo fromDer(Uint8List der) =>
      _guard(() => _read(TomDerElement.readAll(der)), 'a SubjectPublicKeyInfo');

  /// Whether it is an EC key.
  bool get isEc => algorithm == TomX509Oid.ecPublicKey;

  /// Whether it is an RSA key (`rsaEncryption`).
  bool get isRsa => algorithm == TomX509Oid.rsaEncryption;

  /// Whether it is an RSA key restricted to RSASSA-PSS (`id-RSASSA-PSS`,
  /// RFC 4055 § 1.2): it checks RSASSA-PSS signatures only, never PKCS #1
  /// v1.5 ones. The restrictions its parameters may name are not applied.
  bool get isRsaPss => algorithm == TomX509Oid.rsassaPss;

  /// The EC key, or null when it is no EC key on P-256 or P-384.
  TomEcPublicKey? get ecPublicKey {
    if (!isEc || parameters == null) return null;
    final curve = TomEcCurve.byOid(parameters!);
    if (curve == null) return null;
    return TomEcPublicKey.fromPoint(curve, keyBytes);
  }

  /// The RSA key, or null when it is no RSA key ([isRsa] or [isRsaPss]).
  pc.RSAPublicKey? get rsaPublicKey {
    if (!isRsa && !isRsaPss) return null;
    final parts = TomDerElement.readAll(
      keyBytes,
    ).expect(TomDerTag.sequence, 'an RSAPublicKey').children;
    if (parts.length != 2) throw TomDerException('an RSAPublicKey');
    return pc.RSAPublicKey(parts[0].positiveInteger, parts[1].positiveInteger);
  }

  static TomSubjectPublicKeyInfo _read(TomDerElement spki) {
    final parts = spki.expect(TomDerTag.sequence, 'a public key info').children;
    if (parts.length != 2) throw TomDerException('a public key info');
    final algorithm = parts[0].expect(TomDerTag.sequence).children;
    final params =
        algorithm.length > 1 && algorithm[1].tag == TomDerTag.objectIdentifier
        ? algorithm[1].objectIdentifier
        : null;
    return TomSubjectPublicKeyInfo._(
      Uint8List.fromList(spki.encoded),
      algorithm[0].objectIdentifier,
      params,
      Uint8List.fromList(parts[1].bitStringBytes),
    );
  }
}

/// One extension of a certificate.
final class TomX509Extension {
  TomX509Extension._(this.oid, this.critical, this.value);

  /// The extension's object identifier.
  final String oid;

  /// Whether it is marked critical.
  final bool critical;

  /// The content of `extnValue` (the extension's own DER).
  final Uint8List value;
}

/// The kinds of a subject alternative name.
enum TomX509NameKind {
  /// `rfc822Name` `[1]`: an email address.
  email,

  /// `dNSName` `[2]`.
  dns,

  /// `uniformResourceIdentifier` `[6]`.
  uri,

  /// `iPAddress` `[7]`.
  ip,

  /// `otherName` `[0]`, `directoryName` `[4]` and the others: [TomX509AltName.raw] only.
  other,
}

/// A subject alternative name.
final class TomX509AltName {
  TomX509AltName._(this.kind, this.value, this.raw);

  /// What kind of name it is.
  final TomX509NameKind kind;

  /// The name as text: the address, host or URI; an IP address dotted (IPv4)
  /// or in hex groups (IPv6); for [TomX509NameKind.other] its hex.
  final String value;

  /// The whole `GeneralName` element's DER.
  final Uint8List raw;

  @override
  String toString() => '${kind.name}:$value';
}

/// An X.509 certificate, read as RFC 5280 describes it.
///
/// Read strictly through [TomDerElement]; the outer signature algorithm must
/// match the one inside the signed part. [isSignedBy] checks the signature
/// with an issuer's key, [isValidAt] the validity window, and
/// [TomX509Chain.verify] a whole path to trusted certificates.
final class TomX509Certificate {
  TomX509Certificate._({
    required this.encoded,
    required this.tbs,
    required this.version,
    required this.serialNumber,
    required this.signatureAlgorithm,
    required this.signatureAlgorithmParameters,
    required this.signature,
    required this.issuer,
    required this.subject,
    required this.notBefore,
    required this.notAfter,
    required this.publicKey,
    required this.extensions,
  });

  /// The certificate's DER.
  final Uint8List encoded;

  /// The DER of `tbsCertificate`, what the signature covers.
  final Uint8List tbs;

  /// The version: 1, 2 or 3.
  final int version;

  /// The serial number.
  final BigInt serialNumber;

  /// The signature algorithm's object identifier.
  final String signatureAlgorithm;

  /// The DER of the signature algorithm's parameters (an RSASSA-PSS
  /// signature's `RSASSA-PSS-params`; a NULL for PKCS #1 v1.5), or null when
  /// the AlgorithmIdentifier holds none.
  final Uint8List? signatureAlgorithmParameters;

  /// The signature bits.
  final Uint8List signature;

  /// Who issued it.
  final TomX509Name issuer;

  /// Whom it is for.
  final TomX509Name subject;

  /// The start of its validity.
  final DateTime notBefore;

  /// The end of its validity.
  final DateTime notAfter;

  /// The subject's public key.
  final TomSubjectPublicKeyInfo publicKey;

  /// Its extensions, in order (none for a version 1 certificate).
  final List<TomX509Extension> extensions;

  /// The certificate in [der] (with nothing after it).
  static TomX509Certificate fromDer(Uint8List der) =>
      _guard(() => _read(Uint8List.fromList(der)), 'a certificate');

  /// The first certificate of [pem]; throws [TomX509Exception] when it holds
  /// none.
  static TomX509Certificate fromPem(String pem) {
    final all = allFromPem(pem);
    if (all.isEmpty) {
      throw TomX509Exception(
        TomX509Exception.malformed,
        'The text holds no PEM certificate.',
      );
    }
    return all.first;
  }

  /// Every certificate of [pem], in order.
  static List<TomX509Certificate> allFromPem(String pem) => [
    for (final der in tomPemBlocks(pem)) fromDer(der),
  ];

  /// The extension [oid], or null.
  TomX509Extension? extension(String oid) {
    for (final e in extensions) {
      if (e.oid == oid) return e;
    }
    return null;
  }

  /// The subject alternative names, in order (empty without the extension).
  List<TomX509AltName> get subjectAltNames {
    final e = extension(TomX509Oid.subjectAltName);
    if (e == null) return const [];
    return _guard(() {
      final names = TomDerElement.readAll(
        e.value,
      ).expect(TomDerTag.sequence, 'GeneralNames').children;
      return [for (final n in names) _altName(n)];
    }, 'a subjectAltName');
  }

  /// basicConstraints: whether the subject is a CA (false without the
  /// extension).
  bool get isCa => _basicConstraints.$1;

  /// basicConstraints' pathLenConstraint, or null.
  int? get pathLength => _basicConstraints.$2;

  (bool, int?) get _basicConstraints {
    final e = extension(TomX509Oid.basicConstraints);
    if (e == null) return (false, null);
    return _guard(() {
      final parts = TomDerElement.readAll(
        e.value,
      ).expect(TomDerTag.sequence, 'basicConstraints').children;
      var ca = false;
      int? path;
      for (final p in parts) {
        if (p.tag == TomDerTag.boolean) ca = p.boolean;
        if (p.tag == TomDerTag.integer) path = p.integer.toInt();
      }
      return (ca, path);
    }, 'basicConstraints');
  }

  /// keyUsage's bits (digitalSignature first), or null without the extension.
  List<bool>? get keyUsage {
    final e = extension(TomX509Oid.keyUsage);
    if (e == null) return null;
    return _guard(() => TomDerElement.readAll(e.value).bits, 'keyUsage');
  }

  /// Whether keyUsage permits signing certificates (true without keyUsage).
  bool get mayIssueCertificates {
    final usage = keyUsage;
    return usage == null || (usage.length > 5 && usage[5]);
  }

  /// extendedKeyUsage's purposes (object identifiers), or empty.
  List<String> get extendedKeyUsage {
    final e = extension(TomX509Oid.extendedKeyUsage);
    if (e == null) return const [];
    return _guard(
      () => [
        for (final p in TomDerElement.readAll(
          e.value,
        ).expect(TomDerTag.sequence).children)
          p.objectIdentifier,
      ],
      'extendedKeyUsage',
    );
  }

  /// Whether it is valid at [time] (both ends inclusive).
  bool isValidAt(DateTime time) {
    final t = time.toUtc();
    return !t.isBefore(notBefore) && !t.isAfter(notAfter);
  }

  /// Whether its issuer name is its subject name.
  bool get isSelfIssued => issuer.sameAs(subject);

  /// The SHA-256 of [encoded].
  Uint8List get sha256Fingerprint => pc.SHA256Digest().process(encoded);

  /// Whether [issuerCertificate]'s key made this certificate's signature.
  ///
  /// Throws [TomX509Exception] (`x509.unsupported_algorithm`) for a
  /// signature algorithm, curve or RSASSA-PSS parameters it does not check;
  /// answers false for a signature that does not hold.
  bool isSignedBy(TomX509Certificate issuerCertificate) =>
      tomVerifyX509Signature(
        issuerCertificate.publicKey,
        signatureAlgorithm,
        tbs,
        signature,
        parameters: signatureAlgorithmParameters,
      );

  /// Whether it is the same certificate as [other] (byte for byte).
  bool sameAs(TomX509Certificate other) => _equal(encoded, other.encoded);

  static TomX509Certificate _read(Uint8List der) {
    final top = TomDerElement.readAll(
      der,
    ).expect(TomDerTag.sequence, 'a certificate').children;
    if (top.length != 3) {
      throw TomDerException('a certificate of ${top.length} parts');
    }
    final tbs = top[0].expect(TomDerTag.sequence, 'tbsCertificate');
    final outerAlgorithm = top[1].expect(TomDerTag.sequence);
    final fields = tbs.children;
    var i = 0;
    var version = 1;
    if (fields[0].isContext(0) && fields[0].isConstructed) {
      version = fields[0].children.single.integer.toInt() + 1;
      i++;
    }
    final serial = fields[i++].integer;
    final innerAlgorithm = fields[i++].expect(TomDerTag.sequence);
    if (!_equal(innerAlgorithm.encoded, outerAlgorithm.encoded)) {
      throw TomDerException(
        'a signature algorithm differing from the signed one',
      );
    }
    final issuer = TomX509Name._read(fields[i++]);
    final validity = fields[i++].expect(TomDerTag.sequence).children;
    if (validity.length != 2) throw TomDerException('a validity');
    final subject = TomX509Name._read(fields[i++]);
    final spki = TomSubjectPublicKeyInfo._read(fields[i++]);
    final extensions = <TomX509Extension>[];
    for (final f in fields.skip(i)) {
      if (f.isContext(3)) extensions.addAll(_extensions(f.children.single));
    }
    return TomX509Certificate._(
      encoded: der,
      tbs: Uint8List.fromList(tbs.encoded),
      version: version,
      serialNumber: serial,
      signatureAlgorithm: outerAlgorithm.children.first.objectIdentifier,
      signatureAlgorithmParameters: _parametersOf(outerAlgorithm),
      signature: Uint8List.fromList(top[2].bitStringBytes),
      issuer: issuer,
      subject: subject,
      notBefore: validity[0].time,
      notAfter: validity[1].time,
      publicKey: spki,
      extensions: List.unmodifiable(extensions),
    );
  }

  static TomX509AltName _altName(TomDerElement n) {
    final raw = Uint8List.fromList(n.encoded);
    switch (n.tag) {
      case 0x81:
        return TomX509AltName._(
          TomX509NameKind.email,
          String.fromCharCodes(n.content),
          raw,
        );
      case 0x82:
        return TomX509AltName._(
          TomX509NameKind.dns,
          String.fromCharCodes(n.content),
          raw,
        );
      case 0x86:
        return TomX509AltName._(
          TomX509NameKind.uri,
          String.fromCharCodes(n.content),
          raw,
        );
      case 0x87:
        final v = n.content;
        final text = v.length == 4
            ? v.join('.')
            : [
                for (var i = 0; i + 1 < v.length; i += 2)
                  ((v[i] << 8) | v[i + 1]).toRadixString(16),
              ].join(':');
        return TomX509AltName._(TomX509NameKind.ip, text, raw);
      default:
        return TomX509AltName._(TomX509NameKind.other, _hex(raw), raw);
    }
  }
}

/// Whether [signature] over [signed] holds under [key] for the X.509
/// [signatureAlgorithm] (an object identifier).
///
/// ECDSA (`ecdsa-with-SHA256/384/512`, a DER `Ecdsa-Sig-Value`) with an EC
/// key on P-256 or P-384; RSA PKCS #1 v1.5 (`sha256/384/512WithRSA
/// Encryption`) with an `rsaEncryption` key; RSASSA-PSS (`id-RSASSA-PSS`,
/// the hash, MGF1 hash and salt length read from [parameters], the DER of
/// the AlgorithmIdentifier's `RSASSA-PSS-params`) with an `rsaEncryption` or
/// `id-RSASSA-PSS` key. Answers false for a key of another type (it cannot
/// have made the signature). Throws [TomX509Exception]
/// (`x509.unsupported_algorithm`) for any other signature algorithm, an EC
/// key on another curve, or RSASSA-PSS parameters naming SHA-1 (also by
/// default) or another hash, mask or trailer it does not offer
/// ([TomRsaPssParameters.fromDer]).
bool tomVerifyX509Signature(
  TomSubjectPublicKeyInfo key,
  String signatureAlgorithm,
  Uint8List signed,
  Uint8List signature, {
  Uint8List? parameters,
}) {
  if (signatureAlgorithm == TomX509Oid.rsassaPss) {
    final pss = TomRsaPssParameters.fromDer(parameters);
    if (!key.isRsa && !key.isRsaPss) return false;
    try {
      return tomVerifyRsaPss(key.rsaPublicKey!, signed, signature, pss);
    } on TomDerException {
      return false;
    }
  }
  final ecHash = switch (signatureAlgorithm) {
    TomX509Oid.ecdsaWithSha256 => TomEcdsaHash.sha256,
    TomX509Oid.ecdsaWithSha384 => TomEcdsaHash.sha384,
    TomX509Oid.ecdsaWithSha512 => TomEcdsaHash.sha512,
    _ => null,
  };
  if (ecHash != null) {
    if (!key.isEc) return false;
    final TomEcPublicKey? ec;
    try {
      ec = key.ecPublicKey;
    } on TomDerException {
      return false;
    }
    if (ec == null) {
      throw TomX509Exception(
        TomX509Exception.unsupportedAlgorithm,
        'An ECDSA signature needs an EC key on P-256 or P-384.',
        parameters: {'algorithm': signatureAlgorithm},
      );
    }
    return TomEcdsa.verifyDer(ec, signed, signature, hash: ecHash);
  }
  final rsa = switch (signatureAlgorithm) {
    TomX509Oid.sha256WithRsa => (pc.SHA256Digest(), '0609608648016503040201'),
    TomX509Oid.sha384WithRsa => (pc.SHA384Digest(), '0609608648016503040202'),
    TomX509Oid.sha512WithRsa => (pc.SHA512Digest(), '0609608648016503040203'),
    _ => null,
  };
  if (rsa != null) {
    if (!key.isRsa) return false;
    try {
      final signer = pc.RSASigner(
        rsa.$1,
        rsa.$2,
      )..init(false, pc.PublicKeyParameter<pc.RSAPublicKey>(key.rsaPublicKey!));
      return signer.verifySignature(signed, pc.RSASignature(signature));
    } on Object {
      return false;
    }
  }
  throw TomX509Exception(
    TomX509Exception.unsupportedAlgorithm,
    'The signature algorithm $signatureAlgorithm is not supported.',
    parameters: {'algorithm': signatureAlgorithm, 'key': key.algorithm},
  );
}

/// One revoked certificate of a [TomX509Crl].
final class TomX509RevokedCertificate {
  TomX509RevokedCertificate._(
    this.serialNumber,
    this.revocationDate,
    this.extensions,
  );

  /// The revoked certificate's serial number.
  final BigInt serialNumber;

  /// When it was revoked.
  final DateTime revocationDate;

  /// The entry's extensions (`crlEntryExtensions`), in order.
  final List<TomX509Extension> extensions;

  /// The reason code of the `cRLReasons` extension (RFC 5280 § 5.3.1:
  /// 1 keyCompromise, 2 cACompromise, ...), or null without it.
  int? get reasonCode {
    for (final e in extensions) {
      if (e.oid != TomX509Oid.crlReason) continue;
      return _guard(() {
        final element = TomDerElement.readAll(e.value);
        if (element.tag != 0x0a) throw TomDerException('a CRLReason');
        return element.content.fold<int>(0, (v, b) => (v << 8) | b);
      }, 'a cRLReasons extension');
    }
    return null;
  }
}

/// A certificate revocation list (RFC 5280 § 5), version 1 or 2.
///
/// Read strictly through [TomDerElement]; the outer signature algorithm must
/// match the one inside the signed part. [isSignedBy] checks the issuer's
/// signature (as [TomX509Certificate.isSignedBy] does), [isCurrentAt] its
/// update window and [revokes] whether it lists a certificate. Its
/// extensions are read, not processed: a delta list, an issuing
/// distribution point or an indirect list's certificate issuer is the
/// caller's to judge.
final class TomX509Crl {
  TomX509Crl._({
    required this.encoded,
    required this.tbs,
    required this.version,
    required this.signatureAlgorithm,
    required this.signatureAlgorithmParameters,
    required this.signature,
    required this.issuer,
    required this.thisUpdate,
    required this.nextUpdate,
    required this.revoked,
    required this.extensions,
  });

  /// The list's DER.
  final Uint8List encoded;

  /// The DER of `tbsCertList`, what the signature covers.
  final Uint8List tbs;

  /// The version: 1 or 2.
  final int version;

  /// The signature algorithm's object identifier.
  final String signatureAlgorithm;

  /// The DER of the signature algorithm's parameters, or null when the
  /// AlgorithmIdentifier holds none.
  final Uint8List? signatureAlgorithmParameters;

  /// The signature bits.
  final Uint8List signature;

  /// Who issued it: the name of the CA whose certificates it lists.
  final TomX509Name issuer;

  /// When it was issued.
  final DateTime thisUpdate;

  /// When the next list is due, or null when it names no date.
  final DateTime? nextUpdate;

  /// The revoked certificates, in order (empty when it revokes none).
  final List<TomX509RevokedCertificate> revoked;

  /// Its extensions (`crlExtensions`), in order.
  final List<TomX509Extension> extensions;

  /// The list in [der] (with nothing after it).
  static TomX509Crl fromDer(Uint8List der) =>
      _guard(() => _read(Uint8List.fromList(der)), 'a revocation list');

  /// The first `X509 CRL` block of [pem]; throws [TomX509Exception] when it
  /// holds none.
  static TomX509Crl fromPem(String pem) {
    final blocks = tomPemBlocks(pem, label: 'X509 CRL');
    if (blocks.isEmpty) {
      throw TomX509Exception(
        TomX509Exception.malformed,
        'The text holds no PEM revocation list.',
      );
    }
    return fromDer(blocks.first);
  }

  /// The extension [oid], or null.
  TomX509Extension? extension(String oid) {
    for (final e in extensions) {
      if (e.oid == oid) return e;
    }
    return null;
  }

  /// The `cRLNumber` extension's number, or null without it.
  BigInt? get crlNumber {
    final e = extension(TomX509Oid.crlNumber);
    if (e == null) return null;
    return _guard(() => TomDerElement.readAll(e.value).integer, 'a cRLNumber');
  }

  /// Whether [issuerCertificate]'s key made the list's signature.
  ///
  /// The signature only: whether the certificate's subject is the list's
  /// [issuer] is the caller's to check (a chain links them by name). Throws
  /// [TomX509Exception] (`x509.unsupported_algorithm`) as
  /// [TomX509Certificate.isSignedBy] does.
  bool isSignedBy(TomX509Certificate issuerCertificate) =>
      tomVerifyX509Signature(
        issuerCertificate.publicKey,
        signatureAlgorithm,
        tbs,
        signature,
        parameters: signatureAlgorithmParameters,
      );

  /// Whether it is current at [time]: issued, and its next list not due yet
  /// (both ends inclusive; no [nextUpdate], no end).
  bool isCurrentAt(DateTime time) {
    final t = time.toUtc();
    final next = nextUpdate;
    return !t.isBefore(thisUpdate) && (next == null || !t.isAfter(next));
  }

  /// The entry revoking [certificate]: one of its own [issuer] with
  /// [certificate]'s serial number. Null when it does not revoke it — also
  /// for a certificate another CA issued.
  TomX509RevokedCertificate? revocationOf(TomX509Certificate certificate) {
    if (!certificate.issuer.sameAs(issuer)) return null;
    for (final r in revoked) {
      if (r.serialNumber == certificate.serialNumber) return r;
    }
    return null;
  }

  /// Whether it revokes [certificate] ([revocationOf]).
  bool revokes(TomX509Certificate certificate) =>
      revocationOf(certificate) != null;

  static TomX509Crl _read(Uint8List der) {
    final top = TomDerElement.readAll(
      der,
    ).expect(TomDerTag.sequence, 'a revocation list').children;
    if (top.length != 3) {
      throw TomDerException('a revocation list of ${top.length} parts');
    }
    final tbs = top[0].expect(TomDerTag.sequence, 'tbsCertList');
    final outerAlgorithm = top[1].expect(TomDerTag.sequence);
    final fields = tbs.children;
    var i = 0;
    var version = 1;
    if (fields[i].tag == TomDerTag.integer) {
      version = fields[i++].integer.toInt() + 1;
      if (version != 2) throw TomDerException('a CRL version $version');
    }
    final innerAlgorithm = fields[i++].expect(TomDerTag.sequence);
    if (!_equal(innerAlgorithm.encoded, outerAlgorithm.encoded)) {
      throw TomDerException(
        'a signature algorithm differing from the signed one',
      );
    }
    final issuer = TomX509Name._read(fields[i++]);
    final thisUpdate = fields[i++].time;
    DateTime? nextUpdate;
    if (i < fields.length &&
        (fields[i].tag == TomDerTag.utcTime ||
            fields[i].tag == TomDerTag.generalizedTime)) {
      nextUpdate = fields[i++].time;
    }
    final revoked = <TomX509RevokedCertificate>[];
    if (i < fields.length && fields[i].tag == TomDerTag.sequence) {
      for (final entry in fields[i++].children) {
        final parts = entry.expect(TomDerTag.sequence).children;
        if (parts.length < 2 || parts.length > 3) {
          throw TomDerException('a revoked certificate entry');
        }
        revoked.add(
          TomX509RevokedCertificate._(
            parts[0].integer,
            parts[1].time,
            parts.length == 3 ? _extensions(parts[2]) : const [],
          ),
        );
      }
    }
    var extensions = const <TomX509Extension>[];
    if (i < fields.length && fields[i].isContext(0)) {
      extensions = _extensions(fields[i++].children.single);
    }
    if (i != fields.length) throw TomDerException('a tbsCertList');
    return TomX509Crl._(
      encoded: der,
      tbs: Uint8List.fromList(tbs.encoded),
      version: version,
      signatureAlgorithm: outerAlgorithm.children.first.objectIdentifier,
      signatureAlgorithmParameters: _parametersOf(outerAlgorithm),
      signature: Uint8List.fromList(top[2].bitStringBytes),
      issuer: issuer,
      thisUpdate: thisUpdate,
      nextUpdate: nextUpdate,
      revoked: List.unmodifiable(revoked),
      extensions: extensions,
    );
  }
}

/// The extensions of an `Extensions` SEQUENCE.
List<TomX509Extension> _extensions(TomDerElement sequence) {
  final out = <TomX509Extension>[];
  for (final ext in sequence.expect(TomDerTag.sequence).children) {
    final parts = ext.expect(TomDerTag.sequence).children;
    final critical = parts.length == 3 && parts[1].boolean;
    out.add(
      TomX509Extension._(
        parts.first.objectIdentifier,
        critical,
        Uint8List.fromList(parts.last.octets),
      ),
    );
  }
  return List.unmodifiable(out);
}

/// The DER of an AlgorithmIdentifier's parameters, or null when it holds
/// none.
Uint8List? _parametersOf(TomDerElement algorithm) {
  final parts = algorithm.children;
  return parts.length > 1 ? Uint8List.fromList(parts[1].encoded) : null;
}

/// A certificate path check (RFC 5280 §6, in the parts listed below).
abstract final class TomX509Chain {
  /// The longest path tried, intermediates and anchor included.
  static const int maxDepth = 10;

  /// The extensions the check processes; a critical extension outside them
  /// fails the path.
  static const Set<String> processedExtensions = {
    TomX509Oid.keyUsage,
    TomX509Oid.basicConstraints,
    TomX509Oid.subjectAltName,
    TomX509Oid.extendedKeyUsage,
    TomX509Oid.subjectKeyIdentifier,
    TomX509Oid.authorityKeyIdentifier,
  };

  /// The path from [leaf] to one of [trusted], through [intermediates], with
  /// every certificate valid at [at]: leaf first, the trusted certificate
  /// last.
  ///
  /// Checked: each certificate's validity at [at], each signature by the next
  /// certificate's key (ECDSA P-256/P-384, RSA PKCS #1 v1.5, RSASSA-PSS), the
  /// issuer name matching the subject name, every issuer but a trusted one a CA
  /// (basicConstraints cA, keyCertSign when keyUsage is present, its path
  /// length respected), and no unprocessed critical extension. A trusted
  /// certificate is an anchor as it is: its own signature, CA flag and
  /// issuer are not checked, its validity is. Not checked: revocation (check
  /// each certificate against its issuer's [TomX509Crl]), name
  /// constraints, policies, extended key usage (read it from the leaf).
  ///
  /// Throws [TomX509Exception] (`x509.chain.untrusted`, `not_valid_at`,
  /// `not_ca`, `critical_extension`) naming why the best path failed.
  static List<TomX509Certificate> verify({
    required TomX509Certificate leaf,
    List<TomX509Certificate> intermediates = const [],
    required List<TomX509Certificate> trusted,
    required DateTime at,
  }) {
    TomX509Exception? lastFailure;
    List<TomX509Certificate>? walk(List<TomX509Certificate> path) {
      final current = path.last;
      if (!current.isValidAt(at)) {
        lastFailure = TomX509Exception(
          TomX509Exception.notValidAt,
          "The certificate '${current.subject}' is not valid at ${at.toUtc()} "
          '(${current.notBefore} to ${current.notAfter}).',
          parameters: {'subject': '${current.subject}'},
        );
        return null;
      }
      for (final e in current.extensions) {
        if (e.critical && !processedExtensions.contains(e.oid)) {
          lastFailure = TomX509Exception(
            TomX509Exception.criticalExtension,
            "The certificate '${current.subject}' carries the critical "
            'extension ${e.oid}, which this check does not process.',
            parameters: {'subject': '${current.subject}', 'extension': e.oid},
          );
          return null;
        }
      }
      if (trusted.any((t) => t.sameAs(current))) return path;
      if (path.length >= maxDepth) return null;
      for (final candidate in [...trusted, ...intermediates]) {
        if (path.any((p) => p.sameAs(candidate))) continue;
        if (!candidate.subject.sameAs(current.issuer)) continue;
        final bool signed;
        try {
          signed = current.isSignedBy(candidate);
        } on TomX509Exception catch (e) {
          lastFailure = e;
          continue;
        }
        if (!signed) continue;
        final isAnchor = trusted.any((t) => t.sameAs(candidate));
        if (!isAnchor) {
          if (!candidate.isCa || !candidate.mayIssueCertificates) {
            lastFailure = TomX509Exception(
              TomX509Exception.notCa,
              "The certificate '${candidate.subject}' may not issue "
              'certificates.',
              parameters: {'subject': '${candidate.subject}'},
            );
            continue;
          }
          final limit = candidate.pathLength;
          final below = path.skip(1).where((p) => !p.isSelfIssued).length;
          if (limit != null && below > limit) {
            lastFailure = TomX509Exception(
              TomX509Exception.notCa,
              "The certificate '${candidate.subject}' allows $limit CA "
              'certificates below it; the path has $below.',
              parameters: {'subject': '${candidate.subject}'},
            );
            continue;
          }
        }
        final found = walk([...path, candidate]);
        if (found != null) return found;
      }
      return null;
    }

    final path = walk([leaf]);
    if (path != null) return path;
    throw lastFailure ??
        TomX509Exception(
          TomX509Exception.untrusted,
          "No path leads from '${leaf.subject}' to a trusted certificate.",
          parameters: {'subject': '${leaf.subject}'},
        );
  }
}

T _guard<T>(T Function() read, String what) {
  try {
    return read();
  } on TomX509Exception {
    rethrow;
  } on TomDerException catch (e) {
    throw TomX509Exception(
      TomX509Exception.malformed,
      'Not $what this reader understands: ${e.defaultUserMessage}',
      rootException: e,
    );
  } on Object catch (e) {
    throw TomX509Exception(
      TomX509Exception.malformed,
      'Not $what this reader understands.',
      rootException: e,
    );
  }
}

bool _equal(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
