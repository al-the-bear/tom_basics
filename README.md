# Tom Basics — the foundation layer of the Tom framework

> Tom Basics is part of the **Tom framework** by al-the-bear.
> Distributed under the terms in each package's own license — see
> [LICENSE.md](LICENSE.md).

A small family of focused, dependency-light Dart packages that every other
Tom component builds on: exception handling with traceable IDs, platform and
console utilities, networking, the unified **CLI / build framework**
(`tom_build_base`) and the **`buildkit` build orchestrator** that runs on it
(`tom_build_kit`), cryptography, a unified messaging API, and a handful of
documentation / workspace tools.

**This document is the map.** It orients you to the whole `tom_ai/basics`
repository and routes you to the one package you actually need — each package
carries its own README with the full manual, and the runnable samples live in
[`tom_basics_samples/`](tom_basics_samples/). Depth lives downstream; this page
is just the index.

---

## New here?

Start with the **[`tom_basics_sample`](tom_basics_samples/tom_basics_sample/)**
project — it walks the exception-handling-with-UUID-tracking model end to end
and is the gentlest on-ramp into the ecosystem. From there, the
[samples learning path](#samples-learning-path) takes you category by category.

---

## What you can do with Tom Basics

- **Track every failure to its source** — wrap and rethrow exceptions carrying
  a stable UUID so a log line on one machine maps to a stack frame on another.
- **Write code that runs the same on console and in the browser** — platform
  detection, console output, and an HTTP client that abstract the host away.
- **Talk to flaky networks reliably** — HTTP retry with backoff and local
  server discovery.
- **Build your own CLI tools in minutes** — declare a tool, its commands and
  options once and get argument parsing, help, workspace traversal, pipelines
  and config for free (`tom_build_base`).
- **Drive the whole workspace from one command** — `buildkit` runs cleanup,
  versioning, compile, dependency resolution, publishing and git workflows as
  composable pipelines across every package (`tom_build_kit`).
- **Secure your data** — issue and verify JWTs, hash and check passwords, and
  do RSA round trips.
- **Send a message anywhere** — one chat API over Telegram, WhatsApp, Signal
  and more.
- **Keep generated docs and workspace metadata honest** — non-destructive
  Markdown merges, workspace package scanning, and key generation.

---

## How the packages fit together

Tom Basics splits into eight concern areas. Read this framing before the
component tables so the inventory makes sense:

- **Core utilities** — the universally-imported primitives: error model,
  platform/console helpers, networking. Almost everything depends on these.
- **Build framework** — `tom_build_base` is the shared engine behind every Tom
  CLI tool (`buildkit`, `testkit`, `issuekit`, …); `tom_build_kit` is the
  `buildkit` orchestrator built on it — the one package here that ships
  binaries; `tom_analyzer_shared` is the analyzer-summary cache that code
  generators sit on.
- **Crypto** — security primitives, isolated so non-security code never pulls
  in the crypto dependency tree.
- **Messaging** — a transport-agnostic chat abstraction.
- **GitHub and git** — a typed GitHub API client and git in pure Dart, the
  runtime libraries that storage backends and the devops tools build on.
- **Test support** — `tom_test_support`, the dev dependency the test suites of
  every tier share.
- **Shared contracts** — contracts with no workspace dependency that
  applications and tools across the tiers share: querying records by their
  properties (`tom_query`), the one LLM provider contract with its run trail
  (`tom_llm`), the undo/redo stack (`tom_undo`) and the file-system contract
  with its in-memory and local implementations (`tom_file_system`).
- **Doc / workspace tooling** — utilities that operate on the workspace itself:
  Markdown merge, package scanning, key generation.

```text
                                        ┌─────────────────────────────┐
                                        │        Core utilities       │
                                        │  tom_basics                 │
                                        │  tom_basics_console         │
                                        │  tom_basics_network         │
                                        └──────────────┬──────────────┘
                                                       │ used by everything
       ┌───────────────┬───────────────┬───────────────┼───────────────┬───────────────┬───────────────┐
       │               │               │               │               │               │               │
┌──────┴──────┐ ┌──────┴──────┐ ┌──────┴──────┐ ┌──────┴──────┐ ┌──────┴──────┐ ┌──────┴──────┐ ┌──────┴──────┐
│ Build       │ │ Crypto      │ │ Messaging   │ │ GitHub, git,│ │ Shared      │ │ Doc / WS    │ │ (downstream │
│ framework   │ │ tom_crypto  │ │ tom_        │ │ tests       │ │ contracts   │ │ tooling     │ │ Tom repos:  │
│ tom_build_  │ │             │ │ chattools   │ │ tom_git     │ │ tom_query   │ │ tom_md_merge│ │ d4rt,       │
│ base        │ │             │ │             │ │ tom_github_ │ │ tom_llm     │ │ tom_pkg_scan│ │ devops,     │
│ tom_analyzer│ │             │ │             │ │ api         │ │ tom_undo    │ │ tom_tools   │ │ vscode …)   │
│ _shared     │ │             │ │             │ │ tom_test_   │ │ tom_file_   │ │             │ │             │
│             │ │             │ │             │ │ support     │ │ system      │ │             │ │             │
└─────────────┘ └─────────────┘ └─────────────┘ └─────────────┘ └─────────────┘ └─────────────┘ └─────────────┘
```

---

## Components

Every package appears in exactly one row below, linked to its own README. Only
`tom_build_kit` ships standalone binaries (`buildkit`, `findproject`); the rest
are libraries (`tom_build_base` and `tom_tools` ship their executables through
the consuming CLI tools, not from here), so their **Binary** column is `—`.

### Core utilities

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_basics`](tom_basics/) | Basic utilities including exception handling with UUID tracking. | — |
| [`tom_basics_console`](tom_basics_console/) | Console / standalone platform utilities — platform detection, console output, HTTP client. | — |
| [`tom_basics_network`](tom_basics_network/) | Network utilities — HTTP retry and server discovery. | — |

### Build framework

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_build_base`](tom_build_base/) | Unified CLI framework: workspace traversal, tool definition, pipeline execution, build configuration. | — |
| [`tom_build_kit`](tom_build_kit/) | Build orchestration with pipelines — cleanup, versioning, compile, dependencies, publish and git workflows. | `buildkit`, `findproject` |
| [`tom_analyzer_shared`](tom_analyzer_shared/) | Shared analyzer-summary caching reused by Tom code generators (reflection, d4rt bridges). | — |

### Crypto

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_crypto`](tom_crypto/) | Cryptographic utilities — JWT tokens, password hashing, RSA encryption. | — |
| [`tom_pqc`](tom_pqc/) | Post-quantum cryptography — ML-KEM-768 (FIPS 203), ML-DSA-65 (FIPS 204), the X-Wing hybrid KEM (age's MLKEM768-X25519) and composite ML-DSA-65 + Ed25519 signatures (RFC 10073), through FFI to vendored mlkem-native and mldsa-native, compiled per platform by a build hook; secrets kept in native memory. BSD-3, on pub.dev. | — |
| [`tom_secure_link`](tom_secure_link/) | Secure links between devices and servers — SPAKE2 (RFC 9382) with an ML-KEM-768 hybrid session, Noise KK and NK channels with the X25519 + ML-KEM-768 hybrid and rekey, approval codes, word lists, the handshake cores of device pairing, invitations and offline admission, key-slot envelopes (symmetric, hybrid and application slot kinds; slots added and removed without re-encrypting) and signed objects (Ed25519, ML-DSA-65 or composite); every label a parameter. BSD-3, on pub.dev. | — |
| [`tom_local_service`](tom_local_service/) | A program as a local service of one user — process hardening (core dumps, debugger attach, memory access, private files), checks of the process at the other end of a local socket (Unix peer credentials, the Windows TCP owner's SID and image) and of the endpoint's files and ACLs, the per-user runtime directory with a single-instance lock and port files, the per-OS data directory; through FFI. BSD-3, on pub.dev. | — |

### Messaging

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_chattools`](tom_chattools/) | Unified chat API for Telegram, WhatsApp, Signal and other messaging platforms. | — |

### GitHub and git

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_github_api`](tom_github_api/) | Typed GitHub API client — issues, labels, comments, search, workflows, repositories, contents, the git data API and GraphQL, GitHub App tokens and a token's capability check; with an in-memory double in `testing.dart`. Backs `issuekit` and `tom_core_storage`'s GitHub backend. | — |
| [`tom_git`](tom_git/) | Git in pure Dart — objects, packs, smart HTTP fetch and push, branch compaction with a lease — to clone, commit and push with no git binary; backs `tom_core_storage`'s git backend. BSD-3. | — |

### Test support

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_test_support`](tom_test_support/) | Test support for any Tom package's suite — repository and workspace roots found by landmark, the Dart CLI a test may spawn, a wait for a network-backed action, the live-GitHub credential contract, a disposable Gitea in Docker. A dev dependency only. | — |

### Shared contracts

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_query`](tom_query/) | Querying records by their properties — a condition evaluator over a property lookup, a deterministic sort, one index contract, and a reverse index of references across documents. | — |
| [`tom_llm`](tom_llm/) | The one LLM provider contract — a request, a provider that runs it as a typed event stream, capabilities and availability — with its run trail: event model, sessions, the trail fold, the live-trail and summary-trail files, and Node runtime discovery for agent servers. | — |
| [`tom_undo`](tom_undo/) | The undo/redo stack every undo history runs on — an entry is applied before it is moved, and composite steps put back what they applied when one part fails. No dependencies. | — |
| [`tom_file_system`](tom_file_system/) | One file-system contract — atomic, revision-checked writes, delete to the platform's trash, links that never leave the root — with an in-memory implementation and, behind `io.dart`, a local one with per-folder watching, the freedesktop.org trash and the Windows Recycle Bin. | — |

### Doc / workspace tooling

| Package | What it is | Binary |
| --- | --- | --- |
| [`tom_markdown_merge`](tom_markdown_merge/) | Non-destructive, headline-aware Markdown region merge (managed / override / preserved). | — |
| [`tom_package_scanner`](tom_package_scanner/) | Scans workspace repos and derives each Dart package's publication status, license, version and links. | — |
| [`tom_tools`](tom_tools/) | Key-generator CLI built on `tom_crypto`. | — |

---

## Getting started

Add the package you need with its hosted version constraint (never a path
override):

```yaml
dependencies:
  tom_basics: ^1.0.0
```

```bash
dart pub add tom_basics
```

A minimal taste — wrap a failure with a traceable ID:

```dart
import 'package:tom_basics/tom_basics.dart';

void main() {
  try {
    throw StateError('disk full');
  } catch (e, s) {
    final tracked = TomException.wrap(e, s);
    print(tracked.id); // e.g. 3f2a9c41-... (stable UUID for cross-host tracing)
  }
}
```

Each package README opens with its own runnable quick-start — follow the link
from the component tables above.

---

## Samples learning path

Runnable, article-grade sample projects live in
[`tom_basics_samples/`](tom_basics_samples/), one self-contained Dart package
each. Ordered from first contact to advanced framework use:

| # | Sample | Demonstrates |
| --- | --- | --- |
| 1 | [`tom_basics_sample`](tom_basics_samples/tom_basics_sample/) | Exception handling + UUID tracking, end to end. |
| 2 | [`tom_basics_console_sample`](tom_basics_samples/tom_basics_console_sample/) | Platform detection, console output, HTTP client. |
| 3 | [`tom_basics_network_sample`](tom_basics_samples/tom_basics_network_sample/) | HTTP retry with backoff + local server discovery. |
| 4 | [`tom_build_base_introduction_sample`](tom_basics_samples/tom_build_base_introduction_sample/) | A simple single-command build tool on `tom_build_base`. |
| 5 | [`tom_build_base_advanced_sample`](tom_basics_samples/tom_build_base_advanced_sample/) | A nestable, multi-command build tool with options and pipelines. |
| 6 | [`tom_build_base_advanced_analyzer_sample`](tom_basics_samples/tom_build_base_advanced_analyzer_sample/) | Analyzer-summary caching with `tom_analyzer_shared` in a generator-style command. |
| 7 | [`tom_chattools_sample`](tom_basics_samples/tom_chattools_sample/) | The unified chat API against a mock transport. |
| 8 | [`tom_crypto_sample`](tom_basics_samples/tom_crypto_sample/) | JWT issue/verify, password hash/verify, RSA round trips. |

> Samples are written before some of their packages' deep-dive docs; until each
> sample project lands, its link is a forward reference resolved by the samples
> build-out.

---

## Documentation index

In-package guides beyond the package READMEs:

| Topic | Document |
| --- | --- |
| CLI framework — user guide | [`tom_build_base/doc/build_base_user_guide.md`](tom_build_base/doc/build_base_user_guide.md) |
| buildkit — user guide | [`tom_build_kit/doc/buildkit_user_guide.md`](tom_build_kit/doc/buildkit_user_guide.md) |
| buildkit — tools user guide | [`tom_build_kit/doc/tools_user_guide.md`](tom_build_kit/doc/tools_user_guide.md) |
| buildkit — git guide mode | [`tom_build_kit/doc/git_guide_mode.md`](tom_build_kit/doc/git_guide_mode.md) |
| CLI tools — navigation model | [`tom_build_base/doc/cli_tools_navigation.md`](tom_build_base/doc/cli_tools_navigation.md) |
| Modes and placeholders | [`tom_build_base/doc/modes_and_placeholders.md`](tom_build_base/doc/modes_and_placeholders.md) |
| Multi-workspace pipelines, macros, defines | [`tom_build_base/doc/multiws_pipelines_macros_defines.md`](tom_build_base/doc/multiws_pipelines_macros_defines.md) |
| Tool inheritance and nesting | [`tom_build_base/doc/tool_inheritance_and_nesting.md`](tom_build_base/doc/tool_inheritance_and_nesting.md) |
| Test coverage | [`tom_build_base/doc/test_coverage.md`](tom_build_base/doc/test_coverage.md) |
| Cryptography reference | [`tom_crypto/doc/crypto.md`](tom_crypto/doc/crypto.md) |
| GitHub API specification | [`tom_github_api/doc/github_api_specification.md`](tom_github_api/doc/github_api_specification.md) |
| LLM provider contract | [`tom_llm/doc/contract.md`](tom_llm/doc/contract.md) |

---

## Repository layout

```text
tom_ai/basics/
├── README.md                 # this map
├── LICENSE.md                # per-package licensing note
├── analysis_options.yaml     # shared analyzer settings
│
├── tom_basics/               # error model + UUID tracking (core)
├── tom_basics_console/       # platform detection, console output, HTTP (core)
├── tom_basics_network/       # HTTP retry + server discovery (core)
│
├── tom_build_base/           # unified CLI / build framework
│   └── doc/                  # framework user guides
├── tom_build_kit/            # buildkit orchestrator + pipelines (ships buildkit, findproject)
│   └── doc/                  # buildkit + tools guides
├── tom_analyzer_shared/      # analyzer-summary caching for code generators
│
├── tom_crypto/               # JWT, password hashing, RSA
│   └── doc/                  # crypto reference
├── tom_pqc/                  # post-quantum crypto: ML-KEM, ML-DSA and hybrids over vendored C (FFI, build hook)
├── tom_secure_link/          # SPAKE2 + ML-KEM, Noise KK/NK hybrid, pairing, invitations, envelopes, signed objects
│   └── doc/                  # the wire formats
├── tom_local_service/        # local service: hardening, peer and file checks, runtime directory (FFI)
│   └── doc/                  # service and client guide
│
├── tom_chattools/            # unified chat API (Telegram/WhatsApp/Signal/…)
│
├── tom_github_api/           # typed GitHub API client (+ in-memory double)
├── tom_git/                  # git in pure Dart: objects, packs, smart HTTP (no git binary)
├── tom_test_support/         # test support: roots, Dart CLI, network wait, live-GitHub gate, Gitea
│
├── tom_query/                # property conditions, sort, index contract, backlink index
├── tom_llm/                  # the LLM provider contract and its run trail
│   └── doc/                  # the contract in detail
├── tom_undo/                 # the undo/redo stack every history runs on
├── tom_file_system/          # the file-system contract, in-memory and local (+ platform check)
│
├── tom_markdown_merge/       # non-destructive Markdown region merge
├── tom_package_scanner/      # workspace package publication scanner
├── tom_tools/                # key-generator CLI
│
└── tom_basics_samples/       # runnable, article-grade sample projects
```

---

## License

See [LICENSE.md](LICENSE.md); each package carries its own license terms.

## Disclaimer

This software is provided "as is", without warranty of any kind, express or
implied, including but not limited to the warranties of merchantability and
fitness for a particular purpose. In no event shall the authors, copyright
holders or contributors be liable for any claim, damages or other liability
arising from, out of or in connection with the software or its use. This
section summarises the warranty and liability disclaimer of the licence;
the licence text of each package (its own `LICENSE` file; overview in
[LICENSE.md](LICENSE.md)) governs.
