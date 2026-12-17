/// GitHub Apps: the JWT an App authenticates as (RS256, RFC 7515), and the
/// installation access tokens it mints with it — narrowed to repositories
/// and permissions, valid an hour.
///
/// ```dart
/// final app = GitHubAppClient(appId: '123456', privateKeyPem: pem);
/// final token = await app.createInstallationToken(
///   await app.installationIdForRepository('acme', 'vault'),
///   repositories: ['vault'],
///   permissions: {'contents': 'write'},
/// );
/// final client = GitHubApiClient(token: token.token);
/// ```
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart' as pc;

import '../github_exception.dart';

/// An RSA private key, read from PEM as GitHub hands an App's key out
/// (PKCS#1, `BEGIN RSA PRIVATE KEY`) or as PKCS#8 (`BEGIN PRIVATE KEY`).
class GitHubRsaPrivateKey {
  /// The key of [modulus] and [privateExponent], with its primes [p] and
  /// [q].
  GitHubRsaPrivateKey({
    required BigInt modulus,
    required BigInt privateExponent,
    required BigInt p,
    required BigInt q,
    BigInt? publicExponent,
  }) : _key = pc.RSAPrivateKey(modulus, privateExponent, p, q),
       publicExponent = publicExponent ?? BigInt.from(65537);

  /// The key in [pem]. Throws [FormatException] for anything else (an
  /// encrypted key, an EC key, a public key).
  factory GitHubRsaPrivateKey.fromPem(String pem) {
    final match = RegExp(
      r'-----BEGIN (RSA PRIVATE KEY|PRIVATE KEY)-----([\s\S]*?)-----END \1-----',
    ).firstMatch(pem);
    if (match == null) {
      throw const FormatException(
        'The PEM holds no unencrypted RSA private key '
        '(BEGIN RSA PRIVATE KEY or BEGIN PRIVATE KEY).',
      );
    }
    var der = base64.decode(match.group(2)!.replaceAll(RegExp(r'\s'), ''));
    try {
      if (match.group(1) == 'PRIVATE KEY') {
        // PKCS#8: version, algorithm, then the PKCS#1 key as an OCTET STRING.
        final parts = _Der.read(der, 0).children;
        if (!_isRsa(parts[1].children.first.content)) {
          throw const FormatException('The PKCS#8 key is no RSA key.');
        }
        der = parts[2].content;
      }
      // PKCS#1: version, n, e, d, p, q, dp, dq, qi.
      final fields = _Der.read(der, 0).children;
      return GitHubRsaPrivateKey(
        modulus: _integer(fields[1].content),
        publicExponent: _integer(fields[2].content),
        privateExponent: _integer(fields[3].content),
        p: _integer(fields[4].content),
        q: _integer(fields[5].content),
      );
    } on FormatException {
      rethrow;
    } on Object catch (e) {
      throw FormatException('The RSA private key does not read: $e');
    }
  }

  final pc.RSAPrivateKey _key;

  /// The public exponent (65537 unless the key says otherwise).
  final BigInt publicExponent;

  /// The modulus.
  BigInt get modulus => _key.modulus!;

  /// The modulus's size in bits.
  int get bits => _key.modulus!.bitLength;

  /// RSASSA-PKCS1-v1_5 with SHA-256 over [message].
  Uint8List signRs256(List<int> message) {
    final signer = pc.RSASigner(pc.SHA256Digest(), '0609608648016503040201')
      ..init(true, pc.PrivateKeyParameter<pc.RSAPrivateKey>(_key));
    return signer.generateSignature(Uint8List.fromList(message)).bytes;
  }

  /// Whether [signature] over [message] is RS256 under this key's public
  /// half — what GitHub checks of an App's JWT.
  bool verifyRs256(List<int> message, List<int> signature) =>
      gitHubVerifyRs256(modulus, publicExponent, message, signature);

  static bool _isRsa(List<int> oid) =>
      _same(oid, const [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01]);

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static BigInt _integer(List<int> bytes) {
    var value = BigInt.zero;
    for (final b in bytes) {
      value = (value << 8) | BigInt.from(b);
    }
    return value;
  }
}

/// A JWS compact serialization signed with RS256 by [key]: the [header]
/// and [payload] texts signed exactly as written —
/// `BASE64URL(header) . BASE64URL(payload) . BASE64URL(signature)`
/// (RFC 7515 §7.1).
String gitHubJwtRs256(
  GitHubRsaPrivateKey key, {
  required String header,
  required String payload,
}) {
  final input = '${_b64(utf8.encode(header))}.${_b64(utf8.encode(payload))}';
  return '$input.${_b64(key.signRs256(ascii.encode(input)))}';
}

/// Whether [signature] over [message] is RSASSA-PKCS1-v1_5 with SHA-256
/// under the public key [modulus], [exponent].
bool gitHubVerifyRs256(
  BigInt modulus,
  BigInt exponent,
  List<int> message,
  List<int> signature,
) {
  try {
    final verifier = pc.RSASigner(pc.SHA256Digest(), '0609608648016503040201')
      ..init(
        false,
        pc.PublicKeyParameter<pc.RSAPublicKey>(
          pc.RSAPublicKey(modulus, exponent),
        ),
      );
    return verifier.verifySignature(
      Uint8List.fromList(message),
      pc.RSASignature(Uint8List.fromList(signature)),
    );
  } on Object {
    return false;
  }
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// The JWT a GitHub App authenticates with.
abstract final class GitHubAppJwt {
  /// How far before now the JWT says it was issued, for clock drift.
  static const Duration backdate = Duration(seconds: 60);

  /// How long after now it expires; GitHub takes at most ten minutes.
  static const Duration lifetime = Duration(minutes: 9);

  /// The JWT of App [appId] (its id or client id), signed with [key], issued
  /// [backdate] before [now] and expiring [lifetime] after it.
  static String create({
    required String appId,
    required GitHubRsaPrivateKey key,
    required DateTime now,
  }) {
    final seconds = now.toUtc().millisecondsSinceEpoch ~/ 1000;
    return gitHubJwtRs256(
      key,
      header: '{"alg":"RS256","typ":"JWT"}',
      payload: jsonEncode({
        'iat': seconds - backdate.inSeconds,
        'exp': seconds + lifetime.inSeconds,
        'iss': appId,
      }),
    );
  }
}

/// An installation access token.
class GitHubInstallationToken {
  /// A token as GitHub answered it.
  const GitHubInstallationToken({
    required this.token,
    required this.expiresAt,
    this.permissions = const {},
    this.repositories = const [],
    this.repositorySelection,
  });

  /// The token (`ghs_...`), used as a bearer or `x-access-token` password.
  final String token;

  /// When it stops working (an hour after it was made).
  final DateTime expiresAt;

  /// Its permissions, `contents: write`, ...
  final Map<String, String> permissions;

  /// The repositories it is narrowed to (`owner/name`), empty when it
  /// reaches every repository of the installation.
  final List<String> repositories;

  /// `all` or `selected`, as GitHub reports it.
  final String? repositorySelection;

  /// The token from GitHub's answer [json].
  factory GitHubInstallationToken.fromJson(Map<String, dynamic> json) {
    final token = json['token'];
    final expires = DateTime.tryParse('${json['expires_at']}');
    if (token is! String || token.isEmpty || expires == null) {
      throw const FormatException('GitHub answered no installation token.');
    }
    final permissions = json['permissions'];
    final repositories = json['repositories'];
    return GitHubInstallationToken(
      token: token,
      expiresAt: expires.toUtc(),
      permissions: permissions is Map
          ? {for (final e in permissions.entries) '${e.key}': '${e.value}'}
          : const {},
      repositories: repositories is List
          ? [
              for (final r in repositories)
                if (r is Map && r['full_name'] is String) r['full_name'],
            ]
          : const [],
      repositorySelection: json['repository_selection'] as String?,
    );
  }

  @override
  String toString() =>
      'GitHubInstallationToken(expires $expiresAt, $permissions, '
      '${repositories.isEmpty ? 'all repositories' : repositories})';
}

/// A GitHub App: authenticates as the App with [GitHubAppJwt] and mints
/// installation tokens.
///
/// Refusals are [GitHubException]s as the rest of the package raises them:
/// [GitHubAuthException] for a JWT GitHub does not accept (a wrong key, a
/// wrong App id, a clock too far off), [GitHubNotFoundException] for an
/// installation the App does not have, [GitHubValidationException] for
/// repositories or permissions the installation was not granted.
class GitHubAppClient {
  /// The App [appId] (its numeric id or its client id) with its private key
  /// [privateKeyPem], against [baseUrl] (GitHub Enterprise has its own).
  GitHubAppClient({
    required this.appId,
    required String privateKeyPem,
    http.Client? httpClient,
    String baseUrl = 'https://api.github.com',
    DateTime Function()? clock,
  }) : key = GitHubRsaPrivateKey.fromPem(privateKeyPem),
       baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
       _http = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _clock = clock ?? DateTime.now;

  /// The App's id or client id (the JWT's issuer).
  final String appId;

  /// The App's private key.
  final GitHubRsaPrivateKey key;

  /// The API's base URL.
  final String baseUrl;

  final http.Client _http;
  final bool _ownsClient;
  final DateTime Function() _clock;

  /// A fresh JWT of the App.
  String jwt() => GitHubAppJwt.create(appId: appId, key: key, now: _clock());

  Map<String, String> get _headers => {
    'authorization': 'Bearer ${jwt()}',
    'accept': 'application/vnd.github+json',
    'x-github-api-version': '2022-11-28',
  };

  /// The id of the App's installation on [owner]/[repo].
  Future<int> installationIdForRepository(String owner, String repo) async {
    final json = await _decode(
      await _http.get(
        Uri.parse('$baseUrl/repos/$owner/$repo/installation'),
        headers: _headers,
      ),
    );
    final id = json['id'];
    if (id is! int) {
      throw const FormatException('GitHub answered no installation id.');
    }
    return id;
  }

  /// An installation access token of [installationId], narrowed to
  /// [repositories] (names, without the owner) or [repositoryIds], and to
  /// [permissions] (`{'contents': 'write'}`); none narrows nothing.
  Future<GitHubInstallationToken> createInstallationToken(
    int installationId, {
    List<String> repositories = const [],
    List<int> repositoryIds = const [],
    Map<String, String> permissions = const {},
  }) async {
    final json = await _decode(
      await _http.post(
        Uri.parse('$baseUrl/app/installations/$installationId/access_tokens'),
        headers: {..._headers, 'content-type': 'application/json'},
        body: jsonEncode({
          if (repositories.isNotEmpty) 'repositories': repositories,
          if (repositoryIds.isNotEmpty) 'repository_ids': repositoryIds,
          if (permissions.isNotEmpty) 'permissions': permissions,
        }),
      ),
    );
    return GitHubInstallationToken.fromJson(json);
  }

  Future<Map<String, dynamic>> _decode(http.Response response) async {
    Map<String, dynamic> body;
    try {
      final json = response.body.isEmpty ? null : jsonDecode(response.body);
      body = json is Map<String, dynamic> ? json : <String, dynamic>{};
    } on FormatException {
      body = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GitHubException.fromResponse(
        response.statusCode,
        body,
        headers: response.headers,
        rawBody: response.body,
      );
    }
    return body;
  }

  /// Releases the HTTP client this made.
  void close() {
    if (_ownsClient) _http.close();
  }
}

/// One DER element, just what the key formats need.
class _Der {
  _Der(this.bytes, this.tag, this.contentStart, this.end);

  final Uint8List bytes;
  final int tag;
  final int contentStart;
  final int end;

  Uint8List get content => Uint8List.sublistView(bytes, contentStart, end);

  List<_Der> get children {
    final result = <_Der>[];
    var at = contentStart;
    while (at < end) {
      final child = _Der.read(bytes, at);
      result.add(child);
      at = child.end;
    }
    return result;
  }

  static _Der read(Uint8List bytes, int at) {
    final tag = bytes[at++];
    var length = bytes[at++];
    if (length & 0x80 != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4) {
        throw const FormatException('A DER length is out of range.');
      }
      length = 0;
      for (var i = 0; i < count; i++) {
        length = (length << 8) | bytes[at++];
      }
    }
    if (at + length > bytes.length) {
      throw const FormatException('The DER is truncated.');
    }
    return _Der(bytes, tag, at, at + length);
  }
}
