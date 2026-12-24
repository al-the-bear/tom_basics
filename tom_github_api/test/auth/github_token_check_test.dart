/// A token's capability check against a fake GitHub that knows tokens: it
/// reaches a repository, can write it (a short-lived branch created and
/// deleted, nothing left behind), what else it sees, and the metadata GitHub
/// reports — kind, expiry, a classic token's scopes, the permission a refused
/// endpoint asked for — and the refusals: revoked, expired, not granted, read
/// only, unreachable.
library;

import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:tom_github_api/testing.dart';
import 'package:tom_github_api/tom_github_api.dart';

Matcher _problem(GitHubTokenProblem problem) => throwsA(
  isA<GitHubTokenCheckException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  late FakeGitHubServer github;
  final now = DateTime.utc(2026, 12, 17, 10);
  final expires = DateTime.utc(2027, 3, 1, 12);

  setUp(() {
    github = FakeGitHubServer()..tokenClock = () => now;
    github
      ..commitFiles('acme/vault', {'a.txt': 'a'})
      ..commitFiles('acme/web', {'b.txt': 'b'})
      ..commitFiles('acme/docs', {'c.txt': 'c'});
    github.tokens
      ..['ghp_classic'] = FakeToken(
        scopes: ['repo', 'workflow'],
        expiresAt: expires,
      )
      ..['github_pat_writer'] = FakeToken(
        repositories: {'acme/vault', 'acme/web'},
        expiresAt: expires,
      )
      ..['github_pat_reader'] = FakeToken(
        repositories: {'acme/vault'},
        canWrite: false,
      )
      ..['github_pat_revoked'] = FakeToken(revoked: true)
      ..['github_pat_expired'] = FakeToken(expiresAt: now);
  });

  GitHubTokenCheck check(String token) =>
      GitHubTokenCheck(token: token, httpClient: github.client);

  group('requireWrite', () {
    test('TOK-01: a classic token writes; kind, scopes and expiry are '
        'reported; the check branch is gone', () async {
      final metadata = await check('ghp_classic').requireWrite('acme', 'vault');
      expect(metadata.kind, GitHubTokenKind.classic);
      expect(metadata.scopes, ['repo', 'workflow']);
      expect(metadata.expiresAt, expires);
      expect(github.repo('acme/vault').refs.keys, ['heads/main']);
      expect(
        github.requestLog,
        containsAll([
          'POST /repos/acme/vault/git/refs',
          predicate<String>(
            (l) => l.startsWith(
              'DELETE /repos/acme/vault/git/refs/heads/tom-token-check-',
            ),
          ),
        ]),
      );
    });

    test('TOK-02: a fine-grained token writes; it reports no scopes', () async {
      final metadata = await check(
        'github_pat_writer',
      ).requireWrite('acme', 'web');
      expect(metadata.kind, GitHubTokenKind.fineGrained);
      expect(metadata.scopes, isNull);
      expect(metadata.expiresAt, expires);
    });

    test('TOK-03: read only — the permission GitHub asked for is '
        'reported', () async {
      try {
        await check('github_pat_reader').requireWrite('acme', 'vault');
        fail('a read-only token was accepted');
      } on GitHubTokenCheckException catch (e) {
        expect(e.problem, GitHubTokenProblem.readOnly);
        expect(e.metadata?.acceptedPermissions, 'contents=write');
      }
      expect(github.repo('acme/vault').refs.keys, ['heads/main']);
    });

    test('TOK-04: not granted, revoked, expired', () async {
      await expectLater(
        check('github_pat_writer').requireWrite('acme', 'docs'),
        _problem(GitHubTokenProblem.noAccess),
      );
      await expectLater(
        check('github_pat_revoked').requireWrite('acme', 'vault'),
        _problem(GitHubTokenProblem.refused),
      );
      await expectLater(
        check('github_pat_expired').requireWrite('acme', 'vault'),
        _problem(GitHubTokenProblem.refused),
      );
      await expectLater(
        check('ghp_unknown').requireWrite('acme', 'vault'),
        _problem(GitHubTokenProblem.refused),
      );
    });

    test('TOK-05: an unreachable GitHub', () async {
      final down = GitHubTokenCheck(token: 'ghp_classic', httpClient: _Down());
      await expectLater(
        down.requireWrite('acme', 'vault'),
        _problem(GitHubTokenProblem.unreachable),
      );
    });
  });

  group('reach', () {
    test('TOK-06: reached, missing, the write proved in the first reached, '
        'and what else it sees', () async {
      final reach = await check(
        'github_pat_writer',
      ).reach(['acme/docs', 'acme/vault']);
      expect(reach.reached, ['acme/vault']);
      expect(reach.missing, ['acme/docs']);
      expect(reach.canWrite, isTrue);
      expect(reach.writeCheckedIn, 'acme/vault');
      expect(reach.beyond, ['acme/web']);
      expect(reach.metadata.expiresAt, expires);
    });

    test('TOK-07: a reader cannot write; no write tried when asked not '
        'to', () async {
      final reader = await check('github_pat_reader').reach(['acme/vault']);
      expect(reader.canWrite, isFalse);
      expect(reader.writeCheckedIn, 'acme/vault');
      github.requestLog.clear();
      final unprobed = await check(
        'ghp_classic',
      ).reach(['acme/vault'], checkWrite: false, listOthers: false);
      expect(unprobed.canWrite, isFalse);
      expect(unprobed.writeCheckedIn, isNull);
      expect(unprobed.beyond, isEmpty);
      expect(github.requestLog.where((l) => l.startsWith('POST')), isEmpty);
    });

    test('TOK-08: an installation token lists its installation\'s '
        'repositories', () async {
      github.tokens['ghs_install'] = FakeToken(
        repositories: {'acme/vault', 'acme/docs'},
        expiresAt: now.add(const Duration(hours: 1)),
      );
      final reach = await check('ghs_install').reach(['acme/vault']);
      expect(reach.metadata.kind, GitHubTokenKind.installation);
      expect(reach.beyond, ['acme/docs']);
      expect(github.requestLog, contains('GET /installation/repositories'));
    });
  });

  group('retries (the policy GitHubApiClient sends by)', () {
    late List<Duration> waits;

    GitHubTokenCheck retrying(String token, {int maxAttempts = 4}) =>
        GitHubTokenCheck(
          token: token,
          httpClient: github.client,
          retryPolicy: GitHubRetryPolicy(
            maxAttempts: maxAttempts,
            sleep: (d) async => waits.add(d),
            jitter: () => 0,
          ),
        );

    setUp(() => waits = []);

    test('TOK-10: requireWrite waits out a 502 on the repository read and '
        'passes', () async {
      github.canned.add(serverError());
      final metadata = await retrying(
        'ghp_classic',
      ).requireWrite('acme', 'vault');
      expect(metadata.kind, GitHubTokenKind.classic);
      expect(waits, [const Duration(seconds: 1)]);
      expect(github.repo('acme/vault').refs.keys, ['heads/main']);
    });

    test('TOK-11: requireWrite waits the Retry-After of a rate-limit answer '
        'and passes', () async {
      github.canned.add(
        secondaryRateLimited(retryAfter: const Duration(seconds: 30)),
      );
      await retrying('ghp_classic').requireWrite('acme', 'vault');
      expect(waits, [const Duration(seconds: 30)]);
    });

    test('TOK-12: reach counts a repository answering 502 then 200 as '
        'reached, not missing', () async {
      github.canned.add(serverError());
      final reach = await retrying(
        'github_pat_writer',
      ).reach(['acme/vault'], checkWrite: false, listOthers: false);
      expect(reach.reached, ['acme/vault']);
      expect(reach.missing, isEmpty);
      expect(waits, [const Duration(seconds: 1)]);
    });

    test('TOK-13: a 403 without a rate-limit signal is a refusal, not a '
        'wait: noAccess at once', () async {
      github.canned.add(
        http.Response('{"message":"Resource not accessible"}', 403),
      );
      await expectLater(
        retrying('ghp_classic').requireWrite('acme', 'vault'),
        _problem(GitHubTokenProblem.noAccess),
      );
      expect(waits, isEmpty);
    });

    test('TOK-14: a GitHub still failing after the last attempt is '
        'unreachable, after the doubling waits', () async {
      github.canned.addAll([serverError(), serverError(), serverError()]);
      await expectLater(
        retrying('ghp_classic', maxAttempts: 3).requireWrite('acme', 'vault'),
        _problem(GitHubTokenProblem.unreachable),
      );
      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);
    });
  });

  test('TOK-09: kinds by prefix and the expiry header\'s forms', () {
    expect(GitHubTokenKind.of('ghp_x'), GitHubTokenKind.classic);
    expect(GitHubTokenKind.of('github_pat_x'), GitHubTokenKind.fineGrained);
    expect(GitHubTokenKind.of('ghs_x'), GitHubTokenKind.installation);
    expect(GitHubTokenKind.of('gho_x'), GitHubTokenKind.oauth);
    expect(GitHubTokenKind.of('ghu_x'), GitHubTokenKind.userToServer);
    expect(GitHubTokenKind.of('0123abcd'), GitHubTokenKind.unknown);
    expect(
      parseGitHubTokenExpiration('2027-03-01 12:00:00 UTC'),
      DateTime.utc(2027, 3, 1, 12),
    );
    expect(
      parseGitHubTokenExpiration('2027-03-01 13:00:00 +0100'),
      DateTime.utc(2027, 3, 1, 12),
    );
    expect(
      parseGitHubTokenExpiration('2027-03-01 07:30:00 -04:30'),
      DateTime.utc(2027, 3, 1, 12),
    );
    expect(parseGitHubTokenExpiration('soon'), isNull);
  });
}

class _Down extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw http.ClientException('connection refused');
}
