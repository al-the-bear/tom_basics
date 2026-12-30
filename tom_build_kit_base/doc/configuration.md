# Configuration Reference

The configuration tom_build_kit_base reads besides the build files themselves (`buildkit_master.yaml`, `buildkit.yaml`,
`repos.yaml` and the root's `.tom/` files, which it discovers and types).

## Files outside the workspace

| Path | Read by | Meaning |
| --- | --- | --- |
| `~/.tom/cache/pub_dev/<package>.json` | the application locks (`HttpPubDevIndex`), so `buildkit :locks` and the rule `locks.current` | pub.dev's answer for a package, kept for the day it was read (`HOME`, on Windows `USERPROFILE`). |

## Environment variables

The generic commands read these; how each command uses them is in buildkit's
[user guide](../../tom_build_kit/doc/buildkit_user_guide.md).

| Variable | Read by | Meaning |
| --- | --- | --- |
| `TOM_BUILDKIT_CACHE_DIR` | the compile cache of `:compiler` and `:runner` | Where the cache is; default `~/.tom/cache/buildkit/`. |
| `TOM_BUILDKIT_CACHE_MAX_MB` | the compile cache | Its size limit in MB; the oldest entries go first. |
| `TOM_BINARIES_ROOT` | `:bundle-native` | The binaries layer the bundled files come from (before `TOM_BINARY_PATH` and `root:`). |
| `TOM_BINARY_PATH` | `:bundle-native`, the incremental steps | The binaries of this platform; its parent is the binaries layer when `TOM_BINARIES_ROOT` is not set, and a binary under it is recorded relative to it. |
| `TOM_BUNDLE_NATIVE_BINARIES` | `:bundle-native` | `YES` always bundles, `NO` never; unset, the configuration decides. |
| `PROJECT_DIR` | `:bundle-native` | Xcode's project folder: the project bundled when `-p` names none. |
| `TARGET_BUILD_DIR`, `WRAPPER_NAME` | `:bundle-native` | Xcode's build folder and bundle name: the bundle is `TARGET_BUILD_DIR`/`WRAPPER_NAME`. |
| `CONFIGURATION` | `:bundle-native` | Xcode's build configuration, when `--configuration` is not given. |
| `TOM_MSIX_CERT_PASSWORD` | `:package` (`msix`) | The signing certificate's password (never printed). |
| `TSM_APT_GNUPGHOME` | `:release` (`apt`) | The keyring the apt repository is signed from when the entry names no `gnupg:`; default `~/.tom/apt/gnupg`. |
| `TOM_REFLECTION_GENERATOR` | `:publish` (the reflection segment check) | The reflection generator to run (a command, or a Dart file run with `dart`); default `reflectiongenerator` on `PATH`. |
