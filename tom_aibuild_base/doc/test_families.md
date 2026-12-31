# Test Families

The test families a project's `buildkit.yaml` declares beside its own tests, and those a test profile runs instead of them. testkit runs them (tom_test_kit's `doc/test_tracking.md`, *Test Families*); every item is recorded as a test, so baselines, diffs and history cover them like any other test.

| Section | Where | Recorded as | Typed as |
| --- | --- | --- | --- |
| `conformance:` | top level | `conformance > <language>` | `ConformanceConfig` (`ProjectConfig.conformance`) |
| `golden:` | top level | `golden > <language>` | `GoldenConfig` (`ProjectConfig.golden`) |
| `examples:` | top level | `example > <name>` | `ExamplesConfig` (`ProjectConfig.examples`) |
| `memcheck:` | a test profile | `memcheck > <target> > sanitizers`, `> leaks` | `Map<String, MemcheckTarget>` (`TestProfile.memcheck`) |
| `companion-app:` | a test profile | `companion-app > build`, `> start`, `> stage > <name>`, each driven test | `CompanionApp` (`TestProfile.companionApp`) |
| `platform:` | a test profile | `platform > <profile>` | `PlatformTarget` (`TestProfile.platform`) |

What breaks a section's rules is a `ConfigProblem` and the section (or the profile) is left out; the JSON schema of `buildkit.yaml` declares every key. A profile runs one family at most, and a platform profile starts no services.

## Family commands

A runner, a writer and an example are a family command: a string (the command alone) or a mapping.

| Key | Meaning |
| --- | --- |
| `command` | The shell command |
| `dir` | Its folder, relative to the project (default the project) |
| `build` | Commands run first in `dir`; a failing one fails the item |
| `env` | Added to the environment |
| `needs` | Programs that must be on the PATH; without one the item is skipped with the reason |

`{name}` words in a command are filled where the family names them (`{corpus}`, `{output}`, `{file}`, `{app}`, `{out}`, `{id}`, `{dart-version}`, `{flutter-version}`). In a YAML flow mapping (`{a: b}`) a command holding one is quoted.

## `conformance:`

A shared corpus replayed by one runner per language.

```yaml
conformance:
  corpus: ../tom_som_conformance/corpus     # relative to the project; {corpus} is its absolute path
  runners:
    dart: dart test test/conformance_test.dart
    python: {dir: ../tom_som_python_runtime, command: python3 tests/conformance_runner.py, needs: python3}
  parity:                                   # corpus file -> the runners that replay it
    embedded_cases.json: [dart, typescript] # a file not named: every runner
```

A runner passes when it exits 0. The parity table is what `testkit :parity` reads: it flips one expectation of a corpus file and requires every runner the table names for it to fail (`runnersFor(file)`); a parity entry naming no runner is a problem.

## `golden:`

A golden writer per language, the logs compared byte for byte.

```yaml
golden:
  reference: dart
  writers:
    dart: {command: dart run tool/golden_log.dart, output: ../tom_som_conformance/golden/dart.log}
    go: {dir: ../tom_som_go_v0, command: go run ./tool, output: ../tom_som_conformance/golden/go.log, needs: go}
```

A writer passes when it exits 0, wrote its `output` (relative to the project) and the log equals the `reference` writer's; without a `reference` each log is compared with its committed version (`git show HEAD:`). A `reference` naming no writer is a problem.

## `examples:`

Programs whose output must equal an expected output.

```yaml
examples:
  expect: expected_output.txt               # the default of every example
  placeholders:
    model-version: '\d+\.\d+(?:\.\d+)?'
  run:
    dart: {build: [dart pub get], command: dart run}
    c: {dir: c, build: [make -s -j4], command: ./build/sample, needs: [make, cc]}
    refusal: {command: ./bad_input.sh, expect: refusal.txt, exit: 2}
```

An example passes when it exits with `exit` (default 0) and its standard output equals its `expect` file line for line; a `{{name}}` in a line of the expected output matches the regular expression `placeholders` gives it. An example without an expected output is a problem.

## `memcheck:` (a test profile)

Native programs checked instead of the project's tests.

```yaml
test-profiles:
  memcheck:
    memcheck:
      c:
        dir: c
        build: [make -s -j4 all, make -s -j4 asan]
        program: build/sample                # the plain build
        sanitized: build/sample_asan         # the AddressSanitizer / UBSan build
        leaks: auto                          # auto, leaks, valgrind, lsan, none
```

`sanitizers` passes when the sanitizer build exits 0 (halting on the first error) and prints what the plain build prints; `leaks` when the checker finds nothing: `auto` takes `leaks --atExit` on macOS, else valgrind, else LeakSanitizer (the sanitizer build) on Linux, else it is skipped.

## `companion-app:` (a test profile)

An app the tests drive.

```yaml
test-profiles:
  base:
    companion-app:
      app: test/tom_d4rt_flutter_test_app    # {app}
      build: [flutter pub get]               # in the app folder
      start: flutter run -d macos            # optional, stopped after the run
      ready: 'listening on'                  # a regular expression of its output
      ready-timeout: 120s
      drive: test/flutter_base_*_test.dart   # the files, driven one by one
      drive-command: flutter test {file} --timeout 65s --file-reporter json:{out}/{base}.result.json
      drive-report: "{out}/{base}.result.json"  # the results; the output stays readable
      idle-timeout: 300s                     # killed without output for that long
      timeout: 900s                          # killed after that long in all
      run-id: "{date}-base"                  # the run's {id}; default {date}
      logs: testlog/basetestlog_{id}         # the run's folder {out}
      stages:
        attribution:
          command: dart run test/run_attribution.dart . {app} {id}
          skip: "!tool('dart')"              # a D4rt eval callback
        inventory: {at: after, command: "dart run ../tool/framework_error_inventory.dart {out} --summary"}
```

The drive command reports in the package:test JSON protocol: on its output (the default `flutter test {file} --reporter json`), or into the file `drive-report:` names (`--file-reporter json:<file>`, one per driven file: it holds `{base}` or `{file}`), so that its output — the file's log — stays the readable reporter's; each test it reports is recorded, a file killed by the watchdog or reporting nothing is `drive > <file>`. A stage runs before the driven files (`at: before`, the default) or after them, in the project; its `skip:` callback is evaluated on the process's one D4rt interpreter, created on first use and kept warm for the whole run. `{out}` is the run's folder, `logs:` (default `testlog/families/companion_{profile}_{id}`; it must hold `{id}`), with the logs of the build, the app, each file and each stage; `{id}` is the run's id, `run-id:` with `{date}` its start minute `YYYYMMDD-HHMM` (default `{date}`); a run given an id on the command line takes that instead, so two runs can share one folder name. The drive command also sees `{base}`, the driven file's name without `.dart`. `drive-command` must hold `{file}`; `ready` goes with `start`.

## `platform:` (a test profile)

The tests on another platform from this machine, in Docker.

```yaml
test-profiles:
  linux:
    platform:
      os: linux                              # linux, or windows: an amd64 container running Wine
      dockerfile: tool/platform_check/linux  # or image: <name>
      build-args: {DART_VERSION: "{dart-version}", FLUTTER_VERSION: "{flutter-version}"}
      prepare: ["dart compile kernel tool/platform_check/check.dart -o {out}/check.dill"]
      closure: true                          # the path: dependency closure copied in, nothing mounted
      mounts: {tool/platform_check/linux: /platform}
      command: sh /platform/check.sh
```

`prepare` runs on this machine first, in the project; `{out}` is the run's folder `testlog/families/platform_<profile>/`, at `/check` in the container (the command's output is kept there as `<profile>.log`). Without `closure` the container mounts the workspace read-only at `/src`, the run's folder at `/check` and each of `mounts` read-only.

With `closure: true` the container mounts nothing from this machine: on Docker for Mac every read through a bind mount costs a round trip, so a large closure read through one takes an hour where a copy takes seconds. testkit archives the folders the project reaches through `path:` dependencies on this machine: in each folder the files git does not ignore (`git ls-files --cached --others --exclude-standard`, so committed build output such as a `build/` folder stays; every file of a folder outside git), plus the markers the suites find their roots by, each repository's `tom_repository.yaml` and the workspace's `buildkit_master.yaml`. It creates the container, copies in the archive as `/packages.tar`, the run's folder as `/check` and each of `mounts` with `docker cp`, and starts it: the archive is unpacked at `/src` (the workspace, or the folder holding it and every closure folder) and removed before the command runs, so the image needs `sh` and `tar`. `/check/closure.txt` lists the closure's folders relative to `/src`. After the run `/check` is copied back into the run's folder and the container is removed.

A `dockerfile` is built as `testkit-<project id>-<profile>`. In `build-args` and `prepare`, `{dart-version}` is this host's Dart version and `{flutter-version}` its Flutter version (from `flutter --version --machine`). `{flutter-version}` is read only when the profile uses it, so a Dart-only profile runs on a host without Flutter; a profile that uses it is skipped with the reason on a host with no flutter on the PATH. The run passes when the command exits 0. A host without Docker skips the profile with the reason. A platform needs either `image` or `dockerfile`.
