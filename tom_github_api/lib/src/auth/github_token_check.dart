/// What a GitHub token can do, found out before it is relied on: which
/// repositories it reaches, whether it can write — proved by creating a
/// short-lived branch and deleting it again — which other repositories it
/// sees, and what GitHub reports about the token itself (its kind, its
/// expiry, a classic token's scopes, the permissions an endpoint asked for).
///
/// ```dart
/// final check = GitHubTokenCheck(token: candidate);
/// final metadata = await check.requireWrite('acme', 'vault'); // or throws
/// print(metadata.expiresAt);
/// ```
library;

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../http/github_retry_policy.dart';

/// What kind of token it is, read off its prefix.
enum GitHubTokenKind {
  /// A classic personal access token, `ghp_`.
  classic('ghp_'),

  /// A fine-grained personal access token, `github_pat_`.
  fineGrained('github_pat_'),

  /// A GitHub App installation token, `ghs_`.
  installation('ghs_'),

  /// An OAuth App token, `gho_`.
  oauth('gho_'),

  /// A GitHub App user-to-server token, `ghu_`.
  userToServer('ghu_'),

  /// Any other: an older token without a prefix, a GitHub Enterprise one.
  unknown('');

  const GitHubTokenKind(this.prefix);

  /// The prefix GitHub gives tokens of this kind.
  final String prefix;

  /// The kind of [token].
  static GitHubTokenKind of(String token) {
    for (final kind in values) {
      if (kind.prefix.isNotEmpty && token.startsWith(kind.prefix)) return kind;
    }
    return unknown;
  }
}

/// What GitHub reports about a token on its responses.
class GitHubTokenMetadata {
  /// Metadata as read.
  const GitHubTokenMetadata({
    required this.kind,
    this.expiresAt,
    this.scopes,
    this.acceptedPermissions,
  });

  /// Its kind, by prefix.
  final GitHubTokenKind kind;

  /// When it expires (`github-authentication-token-expiration`), or `null`:
  /// a token that does not expire, or one GitHub does not report it for.
  final DateTime? expiresAt;

  /// A classic token's scopes (`x-oauth-scopes`); `null` when GitHub sent no
  /// such header — a fine-grained, installation or user-to-server token.
  final List<String>? scopes;

  /// The permissions the last refused endpoint asked for
  /// (`x-accepted-github-permissions`, e.g. `contents=write`), or `null`.
  final String? acceptedPermissions;

  @override
  String toString() =>
      'GitHubTokenMetadata(${kind.name}, expires $expiresAt'
      '${scopes == null ? '' : ', scopes $scopes'}'
      '${acceptedPermissions == null ? '' : ', needs $acceptedPermissions'})';
}

/// What a token reaches.
class GitHubTokenReach {
  /// The reach found.
  const GitHubTokenReach({
    required this.reached,
    required this.missing,
    required this.canWrite,
    required this.writeCheckedIn,
    required this.beyond,
    required this.metadata,
  });

  /// The repositories asked about that it sees (`owner/name`).
  final List<String> reached;

  /// The repositories asked about that it does not see.
  final List<String> missing;

  /// Whether it could create a branch — `false` also when no write was
  /// tried ([writeCheckedIn] `null`).
  final bool canWrite;

  /// The repository the write was proved in, or `null` when none was tried.
  final String? writeCheckedIn;

  /// The repositories GitHub lists for it beyond those asked about, sorted
  /// (empty when not listed).
  final List<String> beyond;

  /// What GitHub reported about it.
  final GitHubTokenMetadata metadata;
}

/// Why a check refused a token.
enum GitHubTokenProblem {
  /// GitHub refused the token: mistyped, expired or revoked (401).
  refused,

  /// The token does not see the repository: it is not granted it.
  noAccess,

  /// The token sees the repository but may not write to it.
  readOnly,

  /// GitHub could not be reached, or answered with an unexpected status.
  unreachable,
}

/// A token a check refused, for [problem].
class GitHubTokenCheckException implements Exception {
  /// A refusal.
  const GitHubTokenCheckException(this.problem, this.message, {this.metadata});

  /// Why.
  final GitHubTokenProblem problem;

  /// For people; never the token.
  final String message;

  /// What GitHub reported about the token before it refused, when anything.
  final GitHubTokenMetadata? metadata;

  @override
  String toString() => 'GitHubTokenCheckException(${problem.name}): $message';
}

/// Checks a [token] against GitHub at [baseUrl].
///
/// The write proof creates `refs/heads/<branchPrefix><12 hex>` at the
/// default branch's head and deletes it at once: a branch, not a commit,
/// so nothing in the repository changes. A workflow triggered by `create`
/// or `push` events would see it; repositories that hold such workflows
/// pass a prefix their workflows ignore.
///
/// Every request waits out a transient `5xx` and a rate-limit answer
/// (`403`/`429` with `retry-after` or an exhausted quota) by [retryPolicy],
/// the policy `GitHubApiClient` sends by: a GitHub hiccup is not taken for a
/// token that cannot reach the repository.
class GitHubTokenCheck {
  /// A check of [token].
  GitHubTokenCheck({
    required this.token,
    String baseUrl = 'https://api.github.com',
    this.branchPrefix = 'tom-token-check-',
    http.Client? httpClient,
    Random? random,
    this.retryPolicy = const GitHubRetryPolicy(),
  }) : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
       _http = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _random = random ?? Random.secure();

  /// The header GitHub reports a token's expiry in.
  static const String expirationHeader =
      'github-authentication-token-expiration';

  /// The token checked.
  final String token;

  /// The API's base URL.
  final String baseUrl;

  /// The prefix of the short-lived branch.
  final String branchPrefix;

  /// How a transient or rate-limit answer is waited out and sent again.
  final GitHubRetryPolicy retryPolicy;

  final http.Client _http;
  final bool _ownsClient;
  final Random _random;

  DateTime? _expiresAt;
  List<String>? _scopes;
  String? _accepted;

  /// What GitHub reported about the token so far.
  GitHubTokenMetadata get metadata => GitHubTokenMetadata(
    kind: GitHubTokenKind.of(token),
    expiresAt: _expiresAt,
    scopes: _scopes,
    acceptedPermissions: _accepted,
  );

  /// The reach of the token: which of [repositories] (`owner/name`) it sees;
  /// with [checkWrite], whether it can create a branch in the first one it
  /// sees; with [listOthers], which other repositories GitHub lists for it
  /// (`/user/repos`, or `/installation/repositories` for an installation
  /// token).
  ///
  /// Throws [GitHubTokenCheckException] only for a token GitHub refuses
  /// ([GitHubTokenProblem.refused]) or a GitHub that cannot be reached;
  /// everything else is in the answer.
  Future<GitHubTokenReach> reach(
    List<String> repositories, {
    bool checkWrite = true,
    bool listOthers = true,
  }) async {
    final reached = <String>[];
    final missing = <String>[];
    final branches = <String, String>{};
    for (final slug in repositories) {
      final about = await _send('GET', '/repos/$slug');
      if (about.status == 404 || about.status == 403) {
        missing.add(slug);
        continue;
      }
      _expectOk(about, 'reading $slug');
      reached.add(slug);
      branches[slug] = '${(about.json as Map)['default_branch']}';
    }
    var canWrite = false;
    String? checkedIn;
    if (checkWrite && reached.isNotEmpty) {
      checkedIn = reached.first;
      canWrite = await _writeProbe(checkedIn, branches[checkedIn]!) == null;
    }
    final beyond = <String>[];
    if (listOthers) {
      final installation =
          GitHubTokenKind.of(token) == GitHubTokenKind.installation;
      final listed = await _send(
        'GET',
        installation
            ? '/installation/repositories?per_page=100'
            : '/user/repos?per_page=100',
      );
      final json = listed.status == 200 ? listed.json : null;
      final items = json is List
          ? json
          : json is Map && json['repositories'] is List
          ? json['repositories'] as List
          : const [];
      for (final r in items) {
        final name = r is Map ? r['full_name'] : null;
        if (name is String && !repositories.contains(name)) beyond.add(name);
      }
    }
    return GitHubTokenReach(
      reached: reached,
      missing: missing,
      canWrite: canWrite,
      writeCheckedIn: checkedIn,
      beyond: beyond..sort(),
      metadata: metadata,
    );
  }

  /// Requires the token to see [owner]/[repo] and to write there (a
  /// short-lived branch created and deleted). Answers what GitHub reported
  /// about it; throws [GitHubTokenCheckException] —
  /// [GitHubTokenProblem.noAccess], [GitHubTokenProblem.readOnly],
  /// [GitHubTokenProblem.refused] or [GitHubTokenProblem.unreachable].
  Future<GitHubTokenMetadata> requireWrite(String owner, String repo) async {
    final slug = '$owner/$repo';
    final about = await _send('GET', '/repos/$slug');
    if (about.status == 404 || about.status == 403) {
      throw GitHubTokenCheckException(
        GitHubTokenProblem.noAccess,
        'The token does not see $slug: grant it this repository.',
        metadata: metadata,
      );
    }
    _expectOk(about, 'reading $slug');
    final refused = await _writeProbe(
      slug,
      '${(about.json as Map)['default_branch']}',
    );
    if (refused != null) {
      throw GitHubTokenCheckException(
        GitHubTokenProblem.readOnly,
        'The token may read $slug but not write to it '
        '(${refused == 0 ? 'refused' : 'HTTP $refused'}): give it Contents: '
        'Read and write.',
        metadata: metadata,
      );
    }
    return metadata;
  }

  /// Creates and deletes the check branch in [slug] at [branch]'s head;
  /// answers `null` when both worked, else the status that refused it.
  Future<int?> _writeProbe(String slug, String branch) async {
    final ref = await _send('GET', '/repos/$slug/git/ref/heads/$branch');
    _expectOk(ref, 'reading the branch $branch of $slug');
    final sha = ((ref.json as Map)['object'] as Map)['sha'] as String;
    final name =
        '$branchPrefix'
        '${List.generate(6, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final created = await _send('POST', '/repos/$slug/git/refs', {
      'ref': 'refs/heads/$name',
      'sha': sha,
    });
    if (created.status == 403 || created.status == 404) return created.status;
    _expectOk(created, 'creating the check branch in $slug');
    final deleted = await _send('DELETE', '/repos/$slug/git/refs/heads/$name');
    _expectOk(deleted, 'deleting the check branch $name of $slug');
    return null;
  }

  Future<_Answer> _send(String method, String path, [Object? body]) async {
    final http.Response response;
    try {
      response = await retryPolicy.run(
        () => _issue(method, path, body),
        onResponse: _readMetadata,
      );
    } on GitHubTokenCheckException {
      rethrow;
    } on Object catch (e) {
      throw GitHubTokenCheckException(
        GitHubTokenProblem.unreachable,
        'GitHub could not be reached: $e',
        metadata: metadata,
      );
    }
    if (response.statusCode == 401) {
      throw GitHubTokenCheckException(
        GitHubTokenProblem.refused,
        'GitHub refused the token: it may be mistyped, expired or revoked.',
        metadata: metadata,
      );
    }
    return _Answer(response.statusCode, response.body);
  }

  /// One request, read whole (the retry policy reads a refusal's body).
  Future<http.Response> _issue(String method, String path, Object? body) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers.addAll({
        'authorization': 'Bearer $token',
        'accept': 'application/vnd.github+json',
        'x-github-api-version': '2022-11-28',
      });
    if (body != null) {
      request
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    return http.Response.fromStream(await _http.send(request));
  }

  /// What a response says about the token: expiry, scopes, the permission a
  /// refused endpoint asked for.
  void _readMetadata(http.Response response) {
    final headers = response.headers;
    final expiry = headers[expirationHeader];
    if (expiry != null) _expiresAt = parseGitHubTokenExpiration(expiry);
    final scopes = headers['x-oauth-scopes'];
    if (scopes != null) {
      _scopes = [
        for (final s in scopes.split(','))
          if (s.trim().isNotEmpty) s.trim().toLowerCase(),
      ];
    }
    final accepted = headers['x-accepted-github-permissions'];
    if (accepted != null && accepted.isNotEmpty) _accepted = accepted;
  }

  void _expectOk(_Answer answer, String what) {
    if (answer.status >= 200 && answer.status < 300) return;
    throw GitHubTokenCheckException(
      GitHubTokenProblem.unreachable,
      'GitHub answered ${answer.status} while $what.',
      metadata: metadata,
    );
  }

  /// Releases the HTTP client this made.
  void close() {
    if (_ownsClient) _http.close();
  }
}

/// The expiry in GitHub's `github-authentication-token-expiration` header —
/// `2026-03-01 12:00:00 UTC` or `2026-03-01 13:00:00 +0100` — in UTC;
/// `null` when it does not read.
DateTime? parseGitHubTokenExpiration(String value) {
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})\s*(UTC|Z|[+-]\d{2}:?\d{2})?$',
  ).firstMatch(value.trim());
  if (match == null) return null;
  int g(int i) => int.parse(match.group(i)!);
  var at = DateTime.utc(g(1), g(2), g(3), g(4), g(5), g(6));
  final zone = match.group(7);
  if (zone != null && zone != 'UTC' && zone != 'Z') {
    final digits = zone.replaceAll(':', '');
    final sign = digits.startsWith('-') ? -1 : 1;
    final offset = Duration(
      hours: int.parse(digits.substring(1, 3)),
      minutes: int.parse(digits.substring(3, 5)),
    );
    at = at.subtract(offset * sign);
  }
  return at;
}

class _Answer {
  _Answer(this.status, this.text);

  final int status;
  final String text;

  Object? get json => text.isEmpty ? null : jsonDecode(text);
}
