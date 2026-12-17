/// GitHub Apps: RS256 held to RFC 7515's Appendix A.2 example, App keys in
/// both PEM forms, the App JWT's claims, and installation tokens against a
/// fake GitHub that verifies the JWT with the App's public key — narrowed to
/// repositories and permissions, refused for a wrong key, App or grant.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_github_api/testing.dart';
import 'package:tom_github_api/tom_github_api.dart';

/// RFC 7515, Appendix A.2.1: the example RSA key (JWK) …
const _n =
    'ofgWCuLjybRlzo0tZWJjNiuSfb4p4fAkd_wWJcyQoTbji9k0l8W26mPddxHm'
    'fHQp-Vaw-4qPCJrcS2mJPMEzP1Pt0Bm4d4QlL-yRT-SFd2lZS-pCgNMsD1W_'
    'YpRPEwOWvG6b32690r2jZ47soMZo9wGzjb_7OMg0LOL-bSf63kpaSHSXndS5'
    'z5rexMdbBYUsLA9e-KXBdQOS-UTo7WTBEMa2R2CapHg665xsmtdVMTBQY4uD'
    'Zlxvb3qCo5ZwKh9kG4LT6_I5IhlJH7aGhyxXFvUK-DWNmoudF8NAco9_h9ia'
    'GNj8q2ethFkMLs91kzk2PAcDTW9gb54h4FRWyuXpoQ';
const _d =
    'Eq5xpGnNCivDflJsRQBXHx1hdR1k6Ulwe2JZD50LpXyWPEAeP88vLNO97Ijl'
    'A7_GQ5sLKMgvfTeXZx9SE-7YwVol2NXOoAJe46sui395IW_GO-pWJ1O0BkTG'
    'oVEn2bKVRUCgu-GjBVaYLU6f3l9kJfFNS3E0QbVdxzubSu3Mkqzjkn439X0M'
    '_V51gfpRLI9JYanrC4D4qAdGcopV_0ZHHzQlBjudU2QvXt4ehNYTCBr6XCLQ'
    'UShb1juUO1ZdiYoFaFQT5Tw8bGUl_x_jTj3ccPDVZFD9pIuhLhBOneufuBiB'
    '4cS98l2SR_RQyGWSeWjnczT0QU91p1DhOVRuOopznQ';
const _p =
    '4BzEEOtIpmVdVEZNCqS7baC4crd0pqnRH_5IB3jw3bcxGn6QLvnEtfdUdiYr'
    'qBdss1l58BQ3KhooKeQTa9AB0Hw_Py5PJdTJNPY8cQn7ouZ2KKDcmnPGBY5t'
    '7yLc1QlQ5xHdwW1VhvKn-nXqhJTBgIPgtldC-KDV5z-y2XDwGUc';
const _q =
    'uQPEfgmVtjL0Uyyx88GZFF1fOunH3-7cepKmtH4pxhtCoHqpWmT8YAmZxaew'
    'HgHAjLYsp1ZSe7zFYHj7C6ul7TjeLQeZD_YwD66t62wDmpe_HlB-TnBA-njb'
    'glfIsRLtXlnDzQkv5dTltRJ11BKBBypeeF6689rjcJIDEz9RWdc';

/// … the JWS Payload of Appendix A.1 (its exact octets, CR LF included) …
const _payload =
    '{"iss":"joe",\r\n "exp":1300819380,\r\n "http://example.com/is_root":true}';

/// … and the signature the RFC gives for them.
const _rfcSignature =
    'cC4hiUPoj9Eetdgtv3hF80EGrhuB__dzERat0XF9g2VtQgr9PJbu3XOiZj5R'
    'Zmh7AAuHIm4Bh-0Qc_lF5YKt_O8W2Fp5jujGbds9uJdbF9CUAr7t1dnZcAcQ'
    'jbKBYNX4BAynRFdiuB--f_nZLgrnbyTyWzO75vRK5h6xBArLIARNPvkSjtQB'
    'MHlb1L07Qe7K0GarZRmB_eSN9383LcOLn6_dO--xi12jzDwusC-eOkHWEsqt'
    'FZESc6BfI7noOPqvhJ1phCnvWh6IeYI2w9QOYEUipUTI8np6LbgGY9Fs98rq'
    'Vt5AXLIhWkWywlVmtVrBp0igcN_IoypGlUPQGe77Rw';

BigInt _big(String base64url) {
  var value = BigInt.zero;
  for (final b in base64Url.decode(base64Url.normalize(base64url))) {
    value = (value << 8) | BigInt.from(b);
  }
  return value;
}

Map<String, Object?> _claims(String jwt) =>
    jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(jwt.split('.')[1]))),
        )
        as Map<String, Object?>;

void main() {
  final pem = File('test/fixtures/github_app_key.pem').readAsStringSync();
  final pkcs8 = File(
    'test/fixtures/github_app_key_pkcs8.pem',
  ).readAsStringSync();

  group('RS256', () {
    test('APP-01: RFC 7515 A.2 — the example key signs the example input to '
        'the published signature', () {
      final key = GitHubRsaPrivateKey(
        modulus: _big(_n),
        privateExponent: _big(_d),
        p: _big(_p),
        q: _big(_q),
      );
      final jws = gitHubJwtRs256(
        key,
        header: '{"alg":"RS256"}',
        payload: _payload,
      );
      final parts = jws.split('.');
      expect(parts[0], 'eyJhbGciOiJSUzI1NiJ9');
      expect(
        parts[1],
        'eyJpc3MiOiJqb2UiLA0KICJleHAiOjEzMDA4MTkzODAsDQogImh0dHA6Ly9leGFt'
        'cGxlLmNvbS9pc19yb290Ijp0cnVlfQ',
      );
      expect(parts[2], _rfcSignature);
      expect(
        key.verifyRs256(
          ascii.encode('${parts[0]}.${parts[1]}'),
          base64Url.decode(base64Url.normalize(parts[2])),
        ),
        isTrue,
      );
    });

    test('APP-02: PKCS#1 and PKCS#8 PEM read to the same key; other PEM is '
        'refused', () {
      final a = GitHubRsaPrivateKey.fromPem(pem);
      final b = GitHubRsaPrivateKey.fromPem(pkcs8);
      expect(a.modulus, b.modulus);
      expect(a.publicExponent, BigInt.from(65537));
      expect(a.bits, 2048);
      final message = utf8.encode('signed');
      expect(b.verifyRs256(message, a.signRs256(message)), isTrue);
      expect(
        a.verifyRs256(utf8.encode('other'), a.signRs256(message)),
        isFalse,
      );
      for (final bad in [
        '-----BEGIN PUBLIC KEY-----\nAAAA\n-----END PUBLIC KEY-----',
        '-----BEGIN RSA PRIVATE KEY-----\nAAAA\n-----END RSA PRIVATE KEY-----',
        'no key here',
      ]) {
        expect(() => GitHubRsaPrivateKey.fromPem(bad), throwsFormatException);
      }
    });

    test('APP-03: the App JWT is issued a minute back, expires nine minutes '
        'on, names the App', () {
      final now = DateTime.utc(2026, 12, 17, 10);
      final jwt = GitHubAppJwt.create(
        appId: '123456',
        key: GitHubRsaPrivateKey.fromPem(pem),
        now: now,
      );
      final seconds = now.millisecondsSinceEpoch ~/ 1000;
      expect(_claims(jwt), {
        'iat': seconds - 60,
        'exp': seconds + 540,
        'iss': '123456',
      });
      expect(
        utf8.decode(base64Url.decode(base64Url.normalize(jwt.split('.')[0]))),
        '{"alg":"RS256","typ":"JWT"}',
      );
    });
  });

  group('installation tokens', () {
    late FakeGitHubServer github;
    final now = DateTime.utc(2026, 12, 17, 10);

    setUp(() {
      github = FakeGitHubServer()..tokenClock = () => now;
      github
        ..commitFiles('acme/vault', {'a.txt': 'a'})
        ..commitFiles('acme/web', {'b.txt': 'b'});
      github.apps['123456'] = FakeGitHubApp.fromPrivateKeyPem('123456', pem);
      github.installations[42] = FakeInstallation(
        appId: '123456',
        repositories: {'acme/vault', 'acme/web'},
      );
    });

    GitHubAppClient app({String id = '123456', String key = ''}) =>
        GitHubAppClient(
          appId: id,
          privateKeyPem: key.isEmpty ? pem : key,
          httpClient: github.client,
          clock: () => now,
        );

    test(
      'APP-04: the installation is found and a narrowed token minted',
      () async {
        final client = app();
        final id = await client.installationIdForRepository('acme', 'vault');
        expect(id, 42);
        final token = await client.createInstallationToken(
          id,
          repositories: ['vault'],
          permissions: {'contents': 'write'},
        );
        expect(token.token, startsWith('ghs_'));
        expect(token.expiresAt, now.add(const Duration(hours: 1)));
        expect(token.permissions, {'contents': 'write'});
        expect(token.repositories, ['acme/vault']);
        expect(token.repositorySelection, 'selected');
        // The token works as a bearer for what it was narrowed to.
        final api = GitHubApiClient(
          token: token.token,
          httpClient: github.client,
        );
        expect(
          await api.getDefaultBranch(owner: 'acme', repo: 'vault'),
          'main',
        );
        await expectLater(
          api.getDefaultBranch(owner: 'acme', repo: 'web'),
          throwsA(isA<GitHubNotFoundException>()),
        );
      },
    );

    test('APP-05: a token of the whole installation', () async {
      final token = await app().createInstallationToken(42);
      expect(token.repositorySelection, 'all');
      expect(token.repositories, isEmpty);
      expect(token.permissions, containsPair('contents', 'write'));
    });

    test('APP-06: another key, another App, an unknown installation, an '
        'ungranted repository or permission are refused', () async {
      final other = File(
        'test/fixtures/github_app_other_key.pem',
      ).readAsStringSync();
      await expectLater(
        app(key: other).createInstallationToken(42),
        throwsA(isA<GitHubAuthException>()),
      );
      await expectLater(
        app(id: '999').createInstallationToken(42),
        throwsA(isA<GitHubAuthException>()),
      );
      await expectLater(
        app().createInstallationToken(7),
        throwsA(isA<GitHubNotFoundException>()),
      );
      await expectLater(
        app().createInstallationToken(42, repositories: ['other']),
        throwsA(isA<GitHubValidationException>()),
      );
      await expectLater(
        app().createInstallationToken(
          42,
          permissions: {'administration': 'write'},
        ),
        throwsA(isA<GitHubValidationException>()),
      );
    });

    test('APP-07: a JWT outside its ten minutes is refused', () async {
      final stale = GitHubAppClient(
        appId: '123456',
        privateKeyPem: pem,
        httpClient: github.client,
        clock: () => now.subtract(const Duration(minutes: 20)),
      );
      await expectLater(
        stale.createInstallationToken(42),
        throwsA(isA<GitHubAuthException>()),
      );
    });
  });
}
