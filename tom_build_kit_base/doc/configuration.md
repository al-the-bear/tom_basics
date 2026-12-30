# Configuration Reference

The configuration tom_build_kit_base reads besides the build files themselves (`buildkit_master.yaml`, `buildkit.yaml`,
`repos.yaml` and the root's `.tom/` files, which it discovers and types).

## Files outside the workspace

| Path | Read by | Meaning |
| --- | --- | --- |
| `~/.tom/cache/pub_dev/<package>.json` | the application locks (`HttpPubDevIndex`), so `buildkit :locks` and the rule `locks.current` | pub.dev's answer for a package, kept for the day it was read (`HOME`, on Windows `USERPROFILE`). |
