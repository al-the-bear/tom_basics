# The Projects' Own Programs

A project declares its own Dart programs (generators, checks, test programs)
in the `tools:` section of its `buildkit.yaml`; `buildkit :tool <name>` runs
one, and testkit's custom testers (`testkit: testers:`) name one with `tool:`.
Nothing goes into `buildkit_master.yaml`, and nothing onto the PATH.

```yaml
tools:
  gen-tables:
    entry: tool/gen_tables.dart     # relative to the project
    description: Writes the lookup tables from the CSV sources.
    inputs: ["data/*.csv"]          # what it reads (globs of the project)
    outputs: [lib/src/tables.g.dart] # what it writes
    freshness: [--check]            # arguments: check only, exit 0 when current
```

`ProjectConfig.tools` holds the section typed (`ProjectTool`); what breaks
its rules is a `ConfigProblem` and is left out. The JSON schema of
`buildkit.yaml` declares it, and `testkit: testers:`.

## The compile cache

`ToolCache` compiles a program AOT (`dart compile exe`) on first use into
`<workspace folder>/.dart_tool/buildkit/tools/<project id>/<tool>/` and keeps
it there with the key it was compiled from. The key covers the Dart SDK
version, the entry point, `pubspec.yaml`, `pubspec.lock` and every `.dart`
file under `lib/`, `bin/`, `tool/` (and the entry's folder) of the project and
of its path dependencies: when any of them changes, the next use compiles
again. A project not resolved yet gets `dart pub get` first. A program that
does not compile is a `ToolCacheException` with the compiler's last lines.
