# Configuration Reference

The configuration tom_aibuild_base reads besides the build files (`buildkit_master.yaml`, `buildkit.yaml`, `repos.yaml`
and the root's `.tom/` files, described in [workspace_model.md](workspace_model.md)) and the `checks:` sections the
check runner reads ([check_runner.md](check_runner.md)).

## Environment variables

| Variable | Read by | Meaning |
| --- | --- | --- |
| `TOM_BINARY_PATH` | `markdown.lint` | The tom_binaries clone's platform folder; markdownlint-cli2 is installed once per host beside it, in `<parent of TOM_BINARY_PATH>/npm/markdownlint-cli2-<version>/`. Without it the rule runs `npx --yes markdownlint-cli2@<version>`. |

The files the application locks read outside the workspace (pub.dev's day cache) are tom_build_kit_base's: see its
[configuration reference](../../tom_build_kit_base/doc/configuration.md).
