# Configuration Reference

The configuration tom_basics reads from the process environment.

## Environment variables

| Variable | Read by | Meaning |
| --- | --- | --- |
| `TOM_DEV_MODE` | `TomDevMode` | Development mode: `TRUE` (any case), alone or as the first comma-separated part, turns a refusal made for safety (signing with tom_crypto's published sample keys, a server booting without configured signing keys) into a warning. Details may follow as comma-separated `key=value` pairs: `TOM_DEV_MODE=TRUE,keys=sample,tenant=demo`. Setting `TomDevMode.enabled` in code wins over the variable; on the web there is no process environment. |
