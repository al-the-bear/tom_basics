# Migration path dependencies — branch basics_api_migration

The `path:` (Dart) and `file:` (npm) dependencies on another `@api_migration` worktree that exist only on this branch, for the lifetime of the idea agentkit_and_om (quest ai_runtime). Every todo that adds one adds a row; the final merge replaces each with the published version named here, and its check fails while one is left.

| File | Dependency | Replacing version |
| --- | --- | --- |
| `tom_aibuild_base/pubspec.yaml` | `tom_build_kit_base: path: ../tom_build_kit_base` (and `publish_to: none`, which goes with it) | `tom_build_kit_base: ^0.1.0` (pub.dev, published first at the merge); remove `publish_to: none` |
| `tom_build_kit/pubspec.yaml` | `tom_aibuild_base: path: ../tom_aibuild_base` (and `publish_to: none`, which goes with it) | `tom_aibuild_base` at the next minor above `main`'s version (pub.dev, published after tom_build_kit_base at the merge; `main` holds 0.63.0 published); remove `publish_to: none` |
| `tom_build_kit/pubspec.yaml` | `tom_build_kit_base: path: ../tom_build_kit_base` | `tom_build_kit_base: ^0.1.0` (pub.dev, published first at the merge) |
| `tom_om_generator_base/pubspec.yaml` | `tom_aibuild_base: path: ../tom_aibuild_base` (dev dependency: the JSON Schema validator of the tests) | `tom_aibuild_base` at the next minor above `main`'s version, the same as `tom_build_kit`'s (pub.dev, published after tom_build_kit_base at the merge) |
| `tom_build_kit_base/pubspec.yaml` | `tom_aiom_dart: path: ../../ai_build@api_migration/tom_ai_om/tom_aiom_dart` (the generated WSOM classes the workspace model fills; and `publish_to: none`, which goes with it) | `tom_aiom_dart: ^0.1.0` (pub.dev, published from tom_ai_build at its merge, before tom_build_kit_base); remove `publish_to: none` |
| `tom_aibuild_base/pubspec.yaml` | `tom_aiom_dart: path: ../../ai_build@api_migration/tom_ai_om/tom_aiom_dart` (the generated FOM classes the FOM reads into) | `tom_aiom_dart: ^0.1.0` (pub.dev, published from tom_ai_build at its merge) |
| `tom_agent_kit/pubspec.yaml` | `tom_aibuild_base: path: ../tom_aibuild_base` (and `publish_to: none`; agentkit reaches `tom_binaries` only at the merge, decision BP-6) | `tom_aibuild_base` at the same version as `tom_build_kit`'s (pub.dev, published after tom_build_kit_base at the merge); agentkit is an application: `publish_to: none` stays |
| `tom_agent_kit/pubspec.yaml` | `tom_build_kit_base: path: ../tom_build_kit_base` | `tom_build_kit_base: ^0.1.0` (pub.dev, published first at the merge) |
