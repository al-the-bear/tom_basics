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

## Programs as checks

A program can be a rule of `buildkit :check`: `checks: tools:` names it, with
the arguments that make it check. It runs compiled (as `buildkit :tool` runs
it) in its project's folder; exit 0 passes, any other exit is one finding,
`<rule>.failed`, whose message ends with the program's last line, with its last
twenty lines as evidence and the command that repeats it
(`buildkit -p <project> :tool <tool> -- <args>`). Like a script rule it is
declared at a level, and the level is its run class: in a `buildkit.yaml` a
`project` rule running the project's own program, in a `scopes:` entry of
`buildkit_master.yaml` a `repository` rule, at the top of `buildkit_master.yaml`
a `workspace` rule; above the project level `project:` names the project
declaring the program (its id, or its path relative to the scope).

```yaml
# buildkit_master.yaml
scopes:
  - scope: tom_ai/d4rt
    checks:
      tools:
        d4rt.mirrored-sources:
          project: tom_d4rt_ast
          tool: check-mirrored-sources
          title: The mirrored source pairs agree as code
          inputs: ["tom_d4rt/lib/**", "tom_d4rt_ast/lib/**"]
          # args: [--check], version: 1, deterministic: true, severity: error,
          # rationale: ..., applies: "<condition>"
```

The verdict cache keys it by its inputs (globs of its scope) and the program's
entry point; `deterministic: false` (the network, the clock, the pub cache)
runs it every time. `toolRulesOf(model)` answers the rules (`ToolRule`), from
`WorkspaceModel.toolRules`; a program its project does not declare is the
finding `<rule>.no-tool`, a project that does not exist `<rule>.no-project`,
one that does not compile `<rule>.not-compiled`.

## The compile cache

`ToolCache` compiles a program AOT (`dart compile exe`) on first use into
`<workspace folder>/.dart_tool/buildkit/tools/<project id>/<tool>/` and keeps
it there with the key it was compiled from. The key covers the Dart SDK
version, the entry point, `pubspec.yaml`, `pubspec.lock` and every `.dart`
file under `lib/`, `bin/`, `tool/` (and the entry's folder) of the project and
of its path dependencies: when any of them changes, the next use compiles
again. A project not resolved yet gets `dart pub get` first. A program that
does not compile is a `ToolCacheException` with the compiler's last lines.
