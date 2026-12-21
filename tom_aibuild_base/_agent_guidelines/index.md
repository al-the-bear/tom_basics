# Tom AIBuild Base Guidelines

> Type: Dart Package

The workspace model of the build tools, built on tom_build_base. What it
holds and how discovery works is [doc/workspace_model.md](../doc/workspace_model.md).

## Global Guidelines

- Documentation Guidelines (`documentation_guidelines.md`, root guidelines)

## Dart Guidelines

- [Coding Guidelines](../../../../_agent_guidelines/dart/coding_guidelines.md)
- [Unit Testing](../../../../_agent_guidelines/dart/unit_tests.md)
- [Examples](../../../../_agent_guidelines/dart/examples.md)

## Project-Specific Guidelines

- **Base-first:** reading code the model needs from the tree (the
  `repos.yaml` readers, the traversal, the natures) belongs in tom_build_base:
  change it there, publish it, then use it here.
- **No D4rt, DCli or analyzer in `tom_aibuild_base.dart`:** the model's
  library stays small, so it can be bridged to D4rt and a tool can take the
  model alone. The D4rt part goes into `d4rt.dart`.
- **Tests never read the live tree:** the fixture suites build their trees in
  a temporary folder (`test/model/fixture.dart`); a suite that needs a real
  workspace takes the workspace clone (tom_test_support `TomWorkspaceClone`,
  tag `workspace-clone`).
