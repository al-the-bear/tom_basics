# Configuration Reference

The configuration tom_github_api reads besides what its callers pass.

## Environment variables

| Variable | Read by | Meaning |
| --- | --- | --- |
| `GITHUB_TOKEN` | `GitHubAuth.resolveToken` | The GitHub token used when no token is passed explicitly; without it the token file `~/.tom/github_token` is read. |
