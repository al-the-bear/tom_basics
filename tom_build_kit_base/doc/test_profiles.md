# Test Profiles

A project names test runs that need something around them — a service, an
environment, a time zone, a narrowed PATH, a token — in the `test-profiles:`
section of its `buildkit.yaml`; `testkit :test --profile <name>` runs one
(tom_test_kit's `doc/test_tracking.md`, *Test profiles*).

```yaml
test-profiles:
  nats:
    services:
      - image: nats:2.10-alpine
        args: [-js, -m, "8222"]
        ports: {"4222": 14222, "8222": 18222}   # container port: host port
        ready: {http: "http://127.0.0.1:18222/healthz?js-enabled-only=true", timeout: 60s}
    env: {TOM_NATS_TEST_URL: "nats://127.0.0.1:14222"}
    tags: [nats]
    all-skipped: fail
  db:
    services:
      - compose: docker-compose.test.yaml      # relative to the project
    tags: [db]
```

`ProjectConfig.testProfiles` holds the section typed (`TestProfile`); what
breaks its rules is a `ConfigProblem` and the profile is left out. The JSON
schema of `buildkit.yaml` declares it.

| Key | Type | Meaning |
| --- | --- | --- |
| `services` | `List<TestService>` | Started in order before the tests, removed after them |
| `env` | `Map<String, String>` | The tests' environment, added to the process's |
| `tags`, `exclude-tags` | `List<String>` | Test tags selected and left out (`dart test --tags`, `--exclude-tags`) |
| `files` | `List<String>` | The test files the run is given (globs, relative to the project) instead of every test of the project; not with a family |
| `concurrency` | `int` | How many test files run at once (`dart test --concurrency`); default the runner's |
| `zones` | `List<String>` | Time zones: the suite runs once per zone with `TZ` set |
| `path` | `PathSetting` | `prepend:` folders before the PATH; `exclude:` executable names (globs) made unreachable |
| `needs-token` | `List<String>` | Environment variables the tests need; without one the profile is skipped |
| `all-skipped` | `fail` / `pass` | `fail`: a run in which every test skipped fails |
| `when` | eval callback | The profile runs only when it answers true |
| `memcheck` | `Map<String, MemcheckTarget>` | Native programs and their sanitizer builds checked instead of the tests ([Test Families](test_families.md)) |
| `companion-app` | `CompanionApp` | An app built, started and driven by test files instead of the tests ([Test Families](test_families.md)) |
| `platform` | `PlatformTarget` | The tests in a Linux container or on Windows under Wine ([Test Families](test_families.md)) |

## Services

A service is an `image:` (`ImageService`: `name`, `args`, `ports`, `env`) or
a `compose:` file (`ComposeService`: `services`, the file's services to start,
default all). Each has a `ready:` (`ServiceReadiness`):

- `http:` a URL polled until it answers with a 2xx status;
- `eval:` a D4rt eval callback polled until it answers true — `project`,
  `env`, `tool(name)`, `exists(path)` and `succeeds(command, args)` in scope
  ([d4rt.md](../../tom_aibuild_base/doc/d4rt.md));
- `timeout:` how long they may take (`500ms`, `60s`, `2m`, `1h` or seconds;
  default 60 s, `parseDuration`).

A Compose file's services are ready when their own health checks pass
(`docker compose up --wait`), within the same timeout.
