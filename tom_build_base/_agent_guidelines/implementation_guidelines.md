# Tom Build Base — Implementation Guidelines

This document defines the development workflow for `tom_build_base`, emphasizing specification-driven development and test-first implementation.

---

## Core Principle: Test the Specification, Not the Implementation

**Tests verify that the code meets its design specification — not that the current implementation works.**

This distinction is critical:

| Approach | What It Tests | Problem |
| ---------- | --------------- | --------- |
| Testing implementation | "Does the code do what it currently does?" | Tests pass even when the code is wrong |
| Testing specification | "Does the code do what it should do?" | Tests fail when the code deviates from design |

When a test is written based on implementation, it becomes a snapshot of current behavior — including bugs. When a test is written based on specification, it becomes a contract that the code must fulfill.

### Example

**Specification says:** DartPackageFolder requires `pubspec.yaml` AND `lib/src/` directory.

**Implementation does:** Returns DartPackageFolder for any Dart project without `bin/`, regardless of `lib/src/`.

- **Implementation-based test:** Passes (matches current behavior)
- **Specification-based test:** Fails (catches the bug)

Always write tests from the specification. If a test fails, the implementation is wrong — not the test.

---

## Development Sequence

The correct sequence for implementing features or fixing bugs:

```text
1. Specification    → What should the code do?
2. Tests            → How do we verify it does that?
3. Implementation   → Make the tests pass
4. Verification     → Run tests, fix any failures
```

## Critical Rule: Shared CLI Functionality Must Land in tom_build_base First

When behavior belongs to shared CLI infrastructure, implement it in `tom_build_base` first and propagate by published dependency updates.

Mandatory workflow:

1. Modify `tom_build_base`.
2. Test it with a test tool created inside `tom_build_base` (or an existing one there).
3. Republish `tom_build_base`.
4. Update the `tom_build_base` version in all tools based on `tom_build_base`.
5. Run tests in all tools based on `tom_build_base`.

Hard constraints for dependent tools (`tom_build_kit`, `tom_test_kit`, `tom_issue_kit` and others):

- Never add temporary downstream code for functionality that belongs to `tom_build_base`.
- Never implement stopgap copies in tool packages when the owning library is `tom_build_base`.
- If integration cannot be completed in one pass, explicitly tell the user and make an integration plan first.

### 1. Specification First

Before writing any code, understand **what** the code should do:

- Read the design document (e.g., `doc/cli_v2_design.md`)
- Identify the specific behavior being implemented
- Note edge cases and error conditions
- If the spec is unclear, clarify before proceeding

For tom_build_base v2, the authoritative specification is [cli_v2_design.md](cli_v2_design.md).

### 2. Tests First (TDD)

Write the test **before** implementing the feature or fix:

```dart
test('BLDBAS-NAT-42: DartPackageFolder requires lib/src/ [2026-02-12 14:00] (FAIL)', () {
  // Create Dart project without bin/ or lib/src/
  final dir = createTempDir();
  File('$dir/pubspec.yaml').writeAsStringSync('name: test_pkg');
  
  final nature = detector.detectNature(Folder(dir));
  
  // Per spec: DartPackageFolder requires lib/src/
  expect(nature is DartPackageFolder, isFalse);
});
```

**Why test first?**

1. **Proves the test catches the problem** — If the test passes before you fix anything, the test is wrong
2. **Defines the goal clearly** — You know exactly what success looks like
3. **Prevents over-engineering** — You implement only what's needed to pass the test
4. **Documents the requirement** — The test IS the executable specification

### 3. Implementation

Now implement the feature or fix to make the test pass:

- Write the minimum code needed
- Keep the specification in mind, not just the test
- Run the test to verify

### 4. Verification

After implementation:

1. Run `dart analyze` — fix all errors and warnings
2. Run `dart test` — verify the new test passes
3. Run full test suite — ensure no regressions
4. Update test expectation from `(FAIL)` to `(PASS)` or remove it

---

## Test Naming Convention

All tests use a structured naming format for traceability and baseline tracking:

```text
<ID>: <description> [<creation-timestamp>] (<expectation>)
```

### Components

| Component | Format | Description |
| ----------- | -------- | ------------- |
| **ID** | `BLDBAS-<CAT>-<num>` | Unique identifier (BLDBAS = Build Base, its `project_id`) |
| **Description** | Free text | What the test verifies |
| **Creation timestamp** | `YYYY-MM-DD HH:MM` | When the test was created |
| **Expectation** | `PASS` or `FAIL` | Expected result (optional, omit for normal tests) |

### ID Categories

| Prefix | Category | Examples |
| -------- | ---------- | ---------- |
| `BLDBAS-NAT-n` | Nature detection | BLDBAS-NAT-1, BLDBAS-NAT-42 |
| `BLDBAS-FLT-n` | Filter pipeline | BLDBAS-FLT-1 |
| `BLDBAS-SCN-n` | Folder scanner | BLDBAS-SCN-1 |
| `BLDBAS-NAV-n` | Navigation/traversal | BLDBAS-NAV-1 |
| `BLDBAS-CTX-n` | Command context | BLDBAS-CTX-1 |
| `BLDBAS-CLI-n` | CLI argument parsing | BLDBAS-CLI-1 |
| `BLDBAS-INT-n` | Integration tests | BLDBAS-INT-1 |
| `BLDBAS-REP-n` | Run reports (`test/v2/report/`) | BLDBAS-REP-1 |
| `BLDBAS-RPO-n` | Repeated options (`repeated_option_test.dart`) | BLDBAS-RPO-1 |

Every id is unique in the package, across all test files: `issuekit :validate` reports a second use as `Duplicate <id>`. A category's numbers run on across files (a new test continues after the highest number in use, `grep -rhoE "BLDBAS-RUN-[0-9]+" test | sort -t- -k3 -n | tail -1`); a new area that would reuse a category's numbers gets a category of its own. A group that carries an id takes `BLDBAS-<CAT>-G<n>`, never the id of a test inside it.

### Examples

```dart
// Normal test (expected to pass)
test('BLDBAS-NAT-1: Detects Flutter project by sdk dependency [2026-02-12 10:00]', () {
  // ...
});

// Bug reproduction test (expected to fail until fixed)
test('BLDBAS-NAT-42: DartPackageFolder requires lib/src/ [2026-02-12 14:00] (FAIL)', () {
  // ...
});

// Issue-linked test (from tom_issues)
test('BLDBAS-156-NAT-3: Empty pubspec handling [2026-02-12 15:00] (FAIL)', () {
  // ...
});
```

### Issue-Linked Tests

Tests linked to a `tom_issues` issue embed the issue number:

```text
BLDBAS-<issue-number>-<CAT>-<num>
```

Example: `BLDBAS-156-NAT-3` links to issue #156 in tom_issues.

---

## Bug Fixing Workflow

When a bug is discovered:

### 1. Understand the Specification

What does the design document say the behavior should be?

### 2. Write a Failing Test

Create a test that demonstrates the bug:

```dart
test('BLDBAS-NAT-42: BUG: Dart project without bin/ or lib/src/ misclassified [2026-02-12 14:00] (FAIL)', () {
  // Setup: Dart project with pubspec.yaml but no bin/ and no lib/src/
  final dir = createTempDir();
  File('$dir/pubspec.yaml').writeAsStringSync('name: test_pkg');
  
  final nature = detector.detectNature(Folder(dir));
  
  // Per spec: Should NOT be DartPackageFolder (requires lib/src/)
  // Per spec: Should be generic DartProjectFolder
  expect(nature is DartPackageFolder, isFalse,
    reason: 'Per design spec: DartPackageFolder requires lib/src/');
});
```

### 3. Run the Test — Verify It Fails

```bash
dart test --name "BLDBAS-NAT-42"
```

**If the test passes, the test is wrong.** Re-read the specification and fix the test.

### 4. Fix the Implementation

Modify the code to match the specification.

### 5. Verify the Fix

```bash
dart test --name "BLDBAS-NAT-42"  # Should pass now
dart test                      # Full suite — no regressions
dart analyze                   # No errors
```

### 6. Update Test Expectation

Remove `(FAIL)` or change to `(PASS)`:

```dart
test('BLDBAS-NAT-42: Dart project without bin/ or lib/src/ is generic DartProjectFolder [2026-02-12 14:00]', () {
  // ...
});
```

---

## Test Organization

### Directory Structure

```text
test/
├── v2/
│   ├── core/                    # CLI core tests
│   │   ├── cli_arg_parser_test.dart
│   │   ├── command_definition_test.dart
│   │   └── ...
│   ├── folder/                  # Folder nature tests
│   │   └── natures/
│   │       └── dart_project_folder_test.dart
│   ├── traversal/               # Traversal system tests
│   │   ├── nature_detector_test.dart
│   │   ├── filter_pipeline_test.dart
│   │   ├── folder_scanner_test.dart
│   │   └── build_base_integration_test.dart
│   └── ...
└── ...
```

### Test Categories

| Category | Purpose | Location |
| ---------- | --------- | ---------- |
| **Unit tests** | Test individual classes/functions in isolation | `test/v2/<component>/` |
| **Integration tests** | Test components working together | `test/v2/traversal/*_integration_test.dart` |
| **Design verification** | Verify behavior matches specification | Group: "Design specification: ..." |

### Integration Test Projects

Integration tests use real project structures in `zom_workspaces/zom_analyzer_test/`:

| Test Project | Purpose |
| -------------- | --------- |
| `zom_test_standalone` | Standalone Dart project (no lib/) |
| `zom_test_flutter` | Flutter project |
| `zom_test_package` | Dart package with lib/src/ |
| `zom_test_vscode_ext` | VS Code extension (TypeScript) |
| `zom_test_workspace` | Nested workspace structure |

### Tests that run a tool as a process

A test that starts a fixture tool as a process (`test/fixtures/<area>/*.dart`) compiles it once per
test file with `CompiledTool.compile` (`test/fixtures/compiled_tool.dart`, `dart compile exe`) in
`setUpAll`, deletes it in `tearDownAll`, and runs the compiled binary, never `dart run` or
`dart <file>.dart` per call:

- `dart run` compiles on every call: seconds on an idle machine, minutes on a loaded one, so the
  test times out without anything being wrong;
- the shipped tools are AOT builds, and the compiled fixture checks that the AOT build runs.

The file's library `@Timeout` (or its group's) covers the compile in `setUpAll`; a test's own
`timeout:` stays a guard against a hang, not a speed check. A test that measures time compares two
runs against each other (BLDBAS-JOBS-1: `--jobs 2` under 80 % of `--jobs 1`), never against an absolute
bound that machine load can exceed.

---

## Testkit Integration

Use `testkit` for test execution and baseline tracking:

```bash
# Run tests and compare against baseline
testkit :test

# Create a new baseline
testkit :baseline
```

Baseline files in `doc/baseline_MMDD_HHMM.csv` track test results over time.

### Result Format

`<current>/<baseline>` where `-` = SKIP, `X` = FAIL, `OK` = PASS

| Result | Meaning |
| -------- | --------- |
| `OK/OK` | Test passes, as expected |
| `X/OK` | **Regression** — test now fails |
| `OK/X` | **Fix** — test now passes |
| `X/X` | Known failure (expected) |

---

## Quality Checklist

Before marking any implementation task complete:

- [ ] Tests written based on **specification**, not implementation
- [ ] Failing test written **before** fix (for bugs)
- [ ] `dart analyze` shows no errors or warnings
- [ ] All related tests pass
- [ ] Full test suite passes (no regressions)
- [ ] Test expectations updated (`FAIL` → `PASS` or removed)

---

## Related Documents

- [cli_v2_design.md](cli_v2_design.md) — Authoritative specification for v2 API
- [build_base_user_guide.md](../doc/build_base_user_guide.md) — API documentation
- [index.md](index.md) — Guidelines index
