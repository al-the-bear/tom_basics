# Tom Test Support: Testing

## Test Ids

A test name starts with its id, `<PREFIX>-<n>: <description> [<date>]`. Each test file has its prefix:

| Prefix | Test file |
| --- | --- |
| `WC` | `workspace_clone_test.dart` (`WC-R<n>`: `workspace_clone_repos_test.dart`) |
| `TSUP-CLI` | `dart_cli_test.dart` |
| `TSUP-CRED`, `TSUP-LIVE`, `TSUP-REDACT` | `github_live_test.dart` |
| `TSUP-LIC` | `licence_audit_test.dart` |
| `TSUP-ROOT` | `roots_test.dart` |
| `TSUP-WAIT` | `pump_until_test.dart` |
| `BS` | `browser_suite_test.dart` |
| `CORS` | `cors_proxy_test.dart` |
| `SETTLE` | `settle_test.dart` |

Every id is unique in the package: `issuekit :validate` reports a second use as `Duplicate <id>`, and an issue linked to the id would match both tests. A new test continues after the highest number of its prefix (`grep -rhoE "WC-[0-9]+" test | sort -t- -k2 -n | tail -1`); a new test file gets a prefix of its own, added to this table; a group that carries an id takes `<PREFIX>-G<n>`.
