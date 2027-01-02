# Changelog

## 0.1.0 (branch basics_api_migration)

- agentkit, the Tom AI command line (idea agentkit_and_om, decision BP-5): every
  buildkit command (tom_build_kit_base), and the commands that moved out of
  buildkit because they need the workspace, fleet or project object models —
  `:check` with every rule, `:model`, `:md-links`, `:md-relink`, `:diskcare`,
  `:ws-push`, `:ws-update`, `:ws-repo-cleanup`, `:ws-install`, every fleet skill
  (`:skill-*`, the release binaries' commands included) and the merge drivers
  (`:merge-drivers`, `:merge-driver`) — each with its name, options and output
  as buildkit had it, and its tests.
