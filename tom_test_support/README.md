# Tom Test Support

Published on pub.dev as [`tom_test_support` 0.8.1](https://pub.dev/packages/tom_test_support).

> Tom Test Support is part of the **Tom framework** by al-the-bear.
> Distributed under the terms in this package's license — see
> [LICENSE](LICENSE).

Test support for Tom suites: roots by landmark, a workspace clone for build-tool
tests, the Dart CLI, live-GitHub gating, a Docker check, a Docker Gitea and a licence audit.

---

## Overview

Test support any Tom package's suite can use: the repository and workspace
roots found by landmark, the workspace clone the build tools' suites run on,
the Dart CLI a test may spawn, waits for a frame-driven or network-backed
condition, the live-GitHub credential contract, a disposable Gitea in Docker
for live git suites, a CORS proxy for browser suites, the driver that runs a
Flutter package's browser-only tests on Chrome from its ordinary suite, process
trees for scoped cleanup, and a licence audit of what an application links.

A package's `test/` directory cannot be imported from another package, so a
helper two packages' suites need is in a `lib/` that each of them names as a
**dev dependency**. Nothing a product links depends on this package.

Pure Dart: a `flutter_test` dependency would stop a pure-Dart package's suite
from resolving it. The Flutter half — `tester.pumpUntil(finder)` — is
`package:tom_ui_testing/tom_ui_testing.dart`, which binds the wait here to a
`WidgetTester`. The default entry point uses `dart:io`, so it does not compile
for the web; nothing here runs in a browser.

No token is held in a printable form: a `TomGitHubLiveConfig` prints its
repositories and `<withheld>`, and every sentence the contract writes names a
variable, never its value.

---

## Installation

As a dev dependency of the package whose suite uses it:

```yaml
dev_dependencies:
  tom_test_support: ^0.8.1
```

or

```bash
dart pub add --dev tom_test_support
```

A package inside this workspace may name it by path instead, e.g. from a
package two folder levels below the workspace root:

```yaml
dev_dependencies:
  tom_test_support:
    path: ../../tom_ai/basics/tom_test_support
```

**SDK requirement:** Dart `^3.10.0`. **Runtime dependencies:** `http` (the
Gitea server), `path`, `tom_github_api` (the credential reading of the live
contract) and `yaml` (the licence audit).

Each library is its own entry point, so a suite imports only what it uses;
`package:tom_test_support/tom_test_support.dart` exports all of them.

---

## Features

| Library | What it is |
| --- | --- |
| `roots.dart` | `tomFindRepositoryRoot` (the nearest `tom_repository.yaml`, or a failure naming the marker), `tomFindWorkspaceRoot` (the nearest directory holding `buildkit_master.yaml`, the build tools' one workspace marker, or null outside a workspace), `tomWorkspaceZtmp` (the workspace's scratch folder) and `tomFindUp`, the walk behind them. A root derived by counting `..` is right at one depth and, because what is looked for up there is usually optional, wrong at any other as a skip whose reason is untrue. |
| `dart_cli.dart` | `tomDartCli`, `requireTomDartCli`: the Dart CLI a test may spawn, located rather than taken from the runner. Under `flutter test` the runner is `flutter_tester`, which either never exits or answers wrongly; a test gets something named `dart`, or a failure naming the runner (`tomMissingDartReason`). |
| `pump_until.dart` | `tomPumpUntil`: ask a condition, let real time pass, pump a frame, until the condition holds or `TomPumpUntilTimeout` reports what was waited for and what the screen held. `pumpAndSettle` cannot wait for a load that finishes in real time while a progress indicator keeps scheduling frames. Framework-free; the `WidgetTester` binding is `tom_ui_testing`'s. |
| `settle.dart` | `tomSettleUntil`: read until a condition holds — the wait a live suite makes between a write and the read that depends on it, because a remote served from replicas promises no read-after-write consistency, least of all to a second client. One deadline (`tomLiveSettleTimeout`, 30 s) and one cadence for every suite; a settle slower than `tomLiveSettleSlowAfter` says what it cost; `TomSettleTimeout` names what was waited for and the last value read. Framework-free. |
| `github_live.dart` | The live-GitHub contract. A live suite runs only on **two** variables — `GITHUB_TEST_TOKEN` (it *may* reach the account) and `TOM_LIVE` (it should do so *now*) — so a credentialed `dart test` skips every live suite at once: `TomGitHubLiveConfig.fromEnvironment`, `tomLiveSkipTitle`, `tomLiveSkipReason`. A classic token carrying `repo` reaches every repository the account can, so a suite that writes refuses one unless `TOM_ALLOW_WIDE_TOKEN` is set (`tomGitHubCredentialRefusal`); creating and deleting repositories needs a token of its own (`GITHUB_TEST_ADMIN_TOKEN`, `tomGitHubRepoAdminRefusal`); a suite that deliberately earns a secondary rate limit needs `TOM_EARN_SECONDARY_LIMIT`. The credential's class is `tom_github_api`'s reading (`GitHubCredential`); the policy over it is here (`TomGitHubCredentialClass`). |
| `gitea.dart` | `TomGiteaServer`: a disposable Gitea in Docker for a live git suite — `start` runs a container, makes an admin user, an access token and an initialised repository (`repositoryUrl`), `stop` removes it; `docker()` says whether Docker answers and why not (the CLI not found, or the daemon down), so a suite skips with that reason. Gated by the suite on `TOM_LIVE` like the GitHub suites. |
| `docker.dart` | `tomDockerStatus` / `tomDockerStatusSync`: whether a Docker suite can run — the CLI found on PATH or in the usual places (`/usr/local/bin`, `/opt/homebrew/bin`, `~/.docker/bin`) and its daemon answering — and otherwise which of the two failed, as the skip reason (`docker CLI not found (PATH=...)`, `the docker daemon does not answer (...)`); `tool/docker_check.sh` is the same for scripts. |
| `browser_suite.dart` | `TomBrowserSuite`: a package's `@TestOn('browser')` files in `test/browser/` are skipped silently by an ordinary `flutter test`, so one VM test drives them with `flutter test --platform chrome` on the SDK it runs under (`FLUTTER_ROOT`). `skipReason` names what would make it run (`TOM_SKIP_BROWSER_TESTS=1`, no SDK, no directory); `failureOf` reports a failing exit, and a run that exited 0 without `All tests passed`, which is what a fully-skipped directory looks like. `run(defines:)` hands values the VM test knows only at run time — the address and token of a server it started — to the page as `--dart-define`s; `directory` names another folder, such as a live browser suite kept apart from the ordinary one. |
| `cors_proxy.dart` | `TomCorsProxy`: a reverse proxy on a loopback port that adds the CORS headers a web page needs and answers its preflight, for a browser suite against a server that sends none. Gitea's own `[cors]` setting covers its `/api` routes and not git's smart-HTTP endpoints, so a git server a page can reach is one behind such a proxy. |
| `process_tree.dart` | `processTreeOf` (a process and every descendant, walked with `pgrep -P`) and `aliveAmong`: what a test or a test runner spawned, so its cleanup reaps that tree and nothing else. A process is never matched by its name — reaping every `flutter_tester` that appeared during a run kills the hosts of whatever runs beside it. POSIX only; `processTreeOf` throws on Windows rather than answer with an empty set. |
| `workspace_clone.dart` | `TomWorkspaceClone`: the one clone of the workspace per machine (`<parent>/<name>_testclone`, or `TOM_TEST_WORKSPACE`) that the build tools' suites run on instead of the live tree. `acquire()` takes the machine's lock (a second run waits, then names the holder), creates the clone on first use, resets it and brings every repository — from the `repos.yaml` at or above the workspace the entries of tom_build_base's `RepoSet` git set inside it, each an independent clone; without one the superproject and its submodules, recursively, with `.git` files into `.git/modules` — to the commit and branch its live repository has checked out, fetched from that repository on this machine (unpushed commits included, uncommitted edits not); `release()` resets it again: the recorded commit, `git reset --hard`, `git clean -ffd`, ignored files such as `.dart_tool/` kept. `origin` carries the live URL, pushing is disabled. tom_binaries (the `kind: binaries` entry) holds only the commit its live repository has checked out: cloned and fetched at depth 1 from a `file://` URL (git ignores `--depth` for a local path), its other refs dropped and its old objects pruned after each move; a full clone from before is converted at its next move. `findLiveRoot` is `tomFindWorkspaceRoot`; `tomRequireWorkspaceClone` lets a helper refuse to change anything but a clone. The clone carries `tom_skip.yaml` in its root (`tomMarkWorkspaceClone`, kept out of its git status), so every tool built on tom_build_base leaves it out when it walks from above (`buildkit -w` at the workspace's parent). |
| `licence_audit.dart` | A licence audit of the packages an application links: `tomResolvedPackages` reads its package configuration, `tomLinkedPackages` walks its `dependencies:` (not dev dependencies), `tomAuditLicences` checks that each carries a `LICENSE` the application admits (`TomLicence.permissive`, optionally with `TomLicence.mpl2`). Licences are recognised by their operative sentences (`tomClassifyLicence`); the GNU family (`tomIsGplFamily`) is never admitted. |
| `tom_test_support.dart` | All of them. |

---

## Quick start

```dart
import 'package:tom_test_support/tom_test_support.dart';

void main() {
  // The repository this example runs in, found by its marker file.
  print(tomFindRepositoryRoot().path); // /…/tom_ai/basics

  // Whether a live suite would run here, and what its skip would say.
  final live = TomGitHubLiveConfig.fromEnvironment();
  print(live ?? tomLiveSkipReason()); // set GITHUB_TEST_TOKEN and TOM_LIVE …

  // The Dart CLI a test may spawn, never the runner taken on trust.
  print(tomDartCli() ?? tomMissingDartReason('run this example')); // /…/bin/dart
}
```

This is [`example/tom_test_support_example.dart`](example/tom_test_support_example.dart);
it must run inside a repository that has a `tom_repository.yaml` above it:

```bash
dart run example/tom_test_support_example.dart
```

### Gating a live suite

```dart
import 'package:test/test.dart';
import 'package:tom_test_support/github_live.dart';

void main() {
  final live = TomGitHubLiveConfig.fromEnvironment();
  test('round-trips through GitHub', () async {
    // ... uses live!.repo and live.token
  }, skip: live == null ? tomLiveSkipReason() : null);
}
```

Run one live suite directly with both variables set:

```bash
GITHUB_TEST_TOKEN=… TOM_LIVE=1 dart test test/github_storage_live_test.dart
```

---

## Documentation

| Document | What it covers |
| --- | --- |
| [`doc/test_support.md`](doc/test_support.md) | The user guide — every library with examples: roots, the Dart CLI, waits, the live-GitHub contract, Gitea, browser suites, the CORS proxy, process trees, the workspace clone and the licence audit; errors and limits. |
| [`example/`](example/) | The runnable quick start. |
| [`CHANGELOG.md`](CHANGELOG.md) | What changed in each version. |

### Related packages

| Package | Relationship |
| --- | --- |
| [`tom_github_api`](../tom_github_api/) | Reads the credential the live contract classifies. |
| `tom_ui_testing` | Binds `tomPumpUntil` to a `WidgetTester` (`package:tom_ui_testing/tom_ui_testing.dart`). |

---

## Status

- **Version:** 0.8.1, published on pub.dev.
- **SDK:** Dart `^3.10.0`.
- **Tests:** the suite under `test/` runs with `testkit :test` (or
  `dart test`) and needs no GitHub credential; the process-tree tests are
  skipped on Windows, where `pgrep` and `ps` are not available.

---

## License

BSD-3-Clause — see [LICENSE](LICENSE) for details.
