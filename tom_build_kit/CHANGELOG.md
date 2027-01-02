# Changelog

## 1.125.0

### Changed

- On tom_build_base ^2.86.0: `:publish` orders its selection by hosted dev
  dependencies too (`devDependencyOrder`): `pub publish --dry-run` resolves
  them, so a selected package's dev dependency is uploaded before it. A
  cycle through a dev dependency gives way to the dependencies. BK-PUB-47.

## 1.124.0

### Changed

- The as-committed binaries build (`--as-committed`) puts back only what it
  wrote: the state of every repository is recorded after each build step,
  and a file is put back only when a step changed it, nobody touched it
  since, and it is a build artefact (a version stamp, a bridge, a
  reflection file, a lock, a Flutter plugin registrant). Every other file
  changed during the run is left as it is and named (`LEFT`, message
  `bin-left`, with why), so a session may go on working on the builder; a
  non-artefact file the build overwrote keeps its content from before the
  run in `ztmp/binaries_before_run_<yymmdd_hhmm>/`. BK-BIN-28, BK-BIN-29;
  BK-BIN-18 follows the new contract.
- On tom_aibuild_base ^0.65.3: `:locks` reports a lock behind a release its
  package's own constraint excludes as HELD (needs its constraint raised);
  the help and the user guide say so. BK-LCK-23.

## 1.123.0

### Added

- On tom_aibuild_base ^0.65.0: the usual rules of the dirty work (the root's
  `repo_skills.md` § 2.5). The scan leaves untracked files of a never-tracked
  folder out (`IGNORED` rows) and a stamp-only change (`STAMP` rows), and
  names the owner of a group every file of which a running todo claims - an
  in-progress todo's `scope.project(s)` / `resources`, or an active lease of
  this host (`OWNER` rows). `:skill-dirty-scan --repair` adds the folders to
  the repository's own `.gitignore` in a commit of its own; `:skill-dirty-work
  --scan` runs it. `--no-leases` leaves the lease tables unread.
- The decision document starts with the proposal table (one row per group,
  a row no rule covers marked NOT COVERED) and the question DW-0 (proceed as
  proposed); `--apply` takes DW-0 (a) as every group's recommendation, and a
  group a running todo owns is proposed as left for it.
- `--dirty=usual` in `:skill-reconcile-code`, `:skill-pull-code`,
  `:skill-local-push`, the fleet commands and `:skill-dirty-work --fleet`:
  rules and proposals without a question; the document only when a group is
  not covered. BK-DWU-1..8.
- `:locks --commit-dirty` commits the resolving tracked lock of an example
  package, and in a fork every tracked lock (rule 2).
- On tom_aibuild_base ^0.65.0: the run statistics of the scripts buildkit
  runs (build_tom tomchecks_p01_9), `testlog/results/script-stats.json` per
  workspace folder and at the Tom root: every run counts its pipeline and
  steps (`pipeline:<name>`, `pipeline:<name>/<step>`), project program
  (`tool:<name>`), generators (`generator:<project>`), check rules
  (`rule:<id>`) and `:dcli` scripts; the global `--count-as <script id>`
  counts the whole run for a hook's or skill's script. BK-SCR-1, -2, -6.
- `buildkit :script <path> [args] [-- args]`: runs a script that is not yet
  Dart with the interpreter its shebang or extension names, passes stdin,
  stdout, stderr and the exit code through, and counts the run under its
  path with the code `wrapped`. BK-SCR-3, -4, -7.
- `:stats --scripts` (`--json`) lists the run statistics: per script its
  runs, last run, last and average duration and code. BK-SCR-5.

## 1.122.2

### Changed

- The full binaries build (`:skill-build-all-binaries`) runs `:pubget` only
  for the projects that compile something on this platform and those whose
  bridges or reflection files the freshness check reads, not for every
  project the traversal reaches; a checked project the navigation keeps from
  the traversal is resolved from its own folder. The other commands still
  visit every project. The plan names how many projects were left out (no
  compile, not checked). On the container: 64 of 366 projects (18 compile,
  46 checked). BK-BIN-26, BK-BIN-27 (build_tom bkpubget1).

## 1.122.1

### Changed

- `:package` kind `macos` with `--sign` signs inside out, without
  `--deep`: every Mach-O file of the app but its main executable, then each
  nested `.framework`, `.bundle`, `.xpc` and `.app`, deepest first, then the
  app with its entitlements; `codesign --verify --deep --strict` checks it.
- The identity is `--identity`, else `identity:`, else the team's
  `Developer ID Application: ... (<team>)` in the keychain (`--team`); without
  one the app is signed ad hoc (`--timestamp=none`), not notarised, with a
  warning.
- The notarisation submits a zip of the signed app with
  `--output-format json`; a rejection prints `notarytool log` and fails the
  run, an accepted one is stapled and assessed with `spctl --assess`.
  `--output` names the zip per run. BK-PKR-5, BK-PKR-20..23 (build_tom
  macsign1).

## 1.122.0

### Added

- On tom_aibuild_base ^0.63.0: `{version}` in an apt entry's `debs:` is the
  version of its `version-file:` (`pubspec.yaml`, `package.json`), so the
  entry takes one release folder's packages
  (`release/{version}/deb/*.deb`); `{version}` without `version-file:` fails
  the entry. BK-PKR-19.

## 1.121.0

### Added

- `:release --kind apt --suite <suite>[,<suite>]` includes the packages into
  the suites named only (each one of the entry's, else refused);
  `conf/distributions` lists every suite of the entry, so the others keep
  what they hold (a release to `testing` first, `stable` later). `--suite`
  with another kind is refused (exit 2).
- On tom_aibuild_base ^0.62.0: an apt entry's `key-name:` names the exported
  public key files (`<key-name>.gpg`, `.asc`; default the origin, now quoted,
  so an origin with spaces works), and `{suite}` in its `description:` is
  each suite's Description.

### Fixed

- The apt release copies the keyring into its container without an agent's
  sockets (`S.*`) and macOS `._` files (it used `cp -a`, which a live agent
  socket breaks), owned by the container's root (`--no-same-owner`: gpg warned
  of an unsafe home), and exports the key with `gpg --batch`.
  BK-PKR-11, BK-PKR-17, BK-PKR-18.

## 1.120.7

- On tom_aibuild_base ^0.61.0: the rule `release.bundled-copies` (tom_specs
  checksplit11).

## 1.120.6

- On tom_aibuild_base ^0.60.0: `locks.current` takes the settings
  `everyLock`, `undeclaredPaths` and `floors` (tom_specs checksplit10).

## 1.120.5

### Added

- `:md-links` (the inline links to local files of Markdown files and
  folders, each with the verdict `links.dead` / `links.anchor` give it;
  `--dead`, `--json`) and `:md-relink` (links rewritten to moved or copied
  documents by `--map` mappings; `--dry-run`), on tom_aibuild_base ^0.59.0's
  `markdown_links.dart`. From tom_specs_clitool's `:md-links` and
  `:md-relink` (tom_specs checksplit9).

## 1.120.4

### Changed

- On tom_aibuild_base ^0.58.0: `buildkit :check` carries the citation rules
  `docs.todo-citations` and `docs.register-ids`, and `docs.section-refs`
  takes the `index-md` convention.

## 1.120.3

### Changed

- On tom_aibuild_base ^0.57.0 and tom_build_base 2.84.2: `buildkit :check`
  carries the rule `docs.cli-options` (a tool's README command table
  against its `--dump-definitions`), and `--dump-definitions` writes valid
  YAML.

## 1.120.2

### Changed

- On tom_aibuild_base ^0.56.0: `buildkit :check` carries the rule
  `code.duplicated-doc-lines` (the doc lines forked sources state alike,
  held to a committed baseline that may shrink and never grow).

## 1.120.1

### Fixed

- `:diskcare` starts a Docker image's 7 days when its history first sees
  the image, not at the image's build date. A pulled image is built
  upstream, often weeks before it comes here, so the first run would have
  removed images pulled or used in the last week.

## 1.120.0

### Added

- `buildkit :diskcare [--dry-run] [--json]` keeps a machine's disk from
  filling up; it is meant to run once a day (al_the_bear diskcare8).
  - It measures every ztmp, the build, `.dart_tool` and Rust target folders,
    the Go build cache, Docker (images, build cache, volumes, Docker.raw),
    the tom_binaries `.git`, `~/Backups/bigbeast` and the free space, and
    compares them with the day before (`~/.tom/diskcare/history.json`).
  - It deletes, by its rules, only what no process holds and git does not
    track: the publish probes, ztmp entries by the ztmp rule, Rust targets
    above 10 GB, the Go cache above 10 GB, `build/` and `.dart_tool/` of
    projects whose sources did not change for 2 days, and Docker images no
    container used for 7 days (by name and tag, never a prune), plus build
    cache older than 7 days.
  - It reports what grew, what it deleted and what needs the user, as text
    or JSON. Below 100 GB free it posts a Needs-attention warning.
  - It never deletes source code, uncommitted work, backups, Docker volumes
    or containers, the Trash, `/Library`, `~/.omlx`, or anything not on its
    list.

## 1.119.1

### Fixed

- On tom_build_base ^2.84.1: a `shell` step, a pipeline argument or any
  shell command holding a double quote works on Windows (Dart's escaping
  of a quote is no longer handed to `cmd`).

### Added

- On tom_aibuild_base ^0.55.0: `buildkit :check` carries the release-set
  rules `release.closure`, `release.drift` and `release.archive-ignores`
  (opt-in per repository through their setting `manifest`).

## 1.119.0

### Added

- Pipeline arguments (tom_build_base ^2.84.0, tom_aibuild_base ^0.54.0):
  `buildkit :pipeline <name> -- <args>...` and `buildkit <name> -- <args>...`
  (also with `-p`) pass the words after `--` to the pipeline; its steps name
  them as `%{args}`, `%{args.<n>}` and `%{args.count}`, else the pipeline's
  `defaultArgs:` are used. Each reaches a `shell` step quoted for bash (`cmd`
  on Windows), a `buildkit` step as it is, a `d4rt` step as one of `c.args`.
  The `:pipeline` details, `buildkit help pipelines` and the user guide's
  Pipelines section describe them. BK-PRF-15.

## 1.118.0

### Added

- On tom_aibuild_base ^0.53.0 (build_tom pathlocks2): `buildkit :check` has
  the rule `locks.path`, and `:locks --upgrade` (and the `:pubget`
  pre-step) runs `pub get` in a lock with a stale path entry.
- `:locks --check` reports each package a tracked application lock takes by
  path at a version its pubspec no longer declares as STALE, with the repair
  (`buildkit :locks --upgrade --path <package>`, or `pub get` there), judged
  without pub.dev: `pub get --enforce-lockfile` refuses such a lock.
  BK-LCK-21.
- `:locks --consumers-of` and so `:publish` step 7 also refresh the locks
  that take the released package by path (`pub get`, `refreshed`, a LOCK line
  for a tracked one); a test, example or template folder, a `zom_` fixture
  and a fork are left as they are. BK-PUB-46.
- `:locks --consumers-of` and so `:publish` step 7 raise a consumer held by
  its own constraint on the released package (`^0.9.0` against 0.10.1: on
  0.x every minor is breaking, on 1.x every major): the constraint is
  rewritten to `^<version>` (format kept), `pub upgrade --unlock-transitive
  <package>` and `dart|flutter analyze --no-fatal-warnings` run, and the
  raise is kept when analyze reports no error (`raised`,
  `RAISED <repository> TAB <pubspec>`, `needs release` for a published
  consumer), else pubspec and lock are put back and the consumer stays
  held with the first error. `--no-raise` (both commands) leaves it held;
  `--dry-run` prints `would raise`. BK-LCK-22 (build_tom lockraise1, done
  in pathlocks2).

## 1.117.1

### Changed

- tom_binaries keeps only origin's newest commit on disk (al_the_bear
  diskcare3: a full clone held 10.7 GB of old builds, the newest commit
  0.6 GB). `:skill-pull-binaries` after its reset and `:skill-push-binaries`
  after a push (both ports) trim the clone: `fetch --depth 1`, local tags and
  other remotes' branches dropped, `tagOpt --no-tags`, the reflog expired,
  `gc --prune=now`, leftover commit-graph files removed; a full clone is
  converted by its next pull. The fetch before a rebase stays unlimited, so a
  depth-1 clone finds the common ancestor. A failed push keeps the history.
  `wssetup` and the `tom_clone` port clone the `binaries` entry with
  `--depth 1` (from a `file://` URL when origin is a local path).
  BK-PBS-16..18, BK-MSK-85..86, BK-WSS-14.

## 1.117.0

### Added

- `:locks --upgrade --libraries-only`: a library lock HELD by a resolution
  of its own lock — a locked third-party package such as `test` that keeps
  analyzer below what the `tom_*` release needs, which
  `--unlock-transitive` does not free — gets a plain `pub upgrade` (never
  `--major-versions`). An ignored lock is never committed, and a plain
  upgrade gives it what a fresh clone's `pub get` gives. The lock is then
  assessed again: `upgraded ... (...; plain pub upgrade)`, or HELD with what
  still cannot move. A resolution held by the package's own constraint
  stays HELD and is not run. Tracked locks keep the targeted repair.
  BK-LCK-20.

## 1.116.1

### Fixed

- `:publish` no longer fills `ztmp/` (145 GB of probes on one machine): the
  dependents check removes each probe folder once its verdict is recorded; a
  failing probe (BREAKS, BROKEN BEFORE, ERROR, NOT ADMITTED) leaves only
  `logs/<dependent>-<version>.log` with its commands and their output, never
  the compiled `probe.dill`. A run clears what an aborted run left: its own
  folder, and other candidates' folders untouched for six hours. `--verify`
  removes copies of earlier runs (`published_tests_<yyyymmdd>_<hhmmss>`)
  older than an hour, and `--scan` keeps one archive per package.
  BK-PUB-41..45.
- BK-BIN-21 expects the as-committed core build's
  `:pubget --enforce-lockfile --upgrade-untracked` that 1.115.2 introduced.

## 1.116.0

### Added

- `:locks --upgrade --libraries-only`: the repair moves only the ignored
  (library) locks and leaves the tracked application locks as committed
  (counted as such). The fleet pulls run it on every host after their pull,
  so a `tom_*` release reaches each host's library locks without a hand-run
  `pub upgrade` (`--libraries-only` without `--upgrade` is refused, exit 2).
  BK-LCK-19.

## 1.115.5

### Fixed

- `:check --staged` with a `--scope` that has no item is a pass again: the
  commit stages nothing the staged rules judge. 1.115.0 refused it (exit 2),
  so the `_ai` hook (`buildkit :check --scope _ai --staged`) refused such a
  commit, a snapshot of the AI state among them. A run without `--staged`
  still refuses a `--scope` that matches nothing. BK-CHK-17.

## 1.115.4

### Fixed

- The code of 1.115.3's fix: 1.115.3 carries its CHANGELOG and documentation
  but not the change to `:regenerate --check` (an output git ignores is named,
  not judged) nor BK-RGN-16, which an as-committed binaries build running on
  the same checkout had put back before the commit.

## 1.115.3

### Fixed

- `:regenerate --check`: a stale output git ignores (a D4rt project's
  `bin/d4rtrun.b.dart`, generated on each host and never committed) is named
  (`not judged ... ignored by git`) and does not make the step NOT CURRENT:
  it is no part of the committed state, and each host's copy is whatever it
  last wrote (bigbeast's runners were from December 5, mbp's from December
  22, so the fleet binaries build disagreed about them). BK-RGN-16.

## 1.115.2

### Added

- `:pubget --upgrade-untracked`: a project whose `pubspec.lock` is not tracked
  (a library) gets `pub upgrade`, the newest resolution its constraints allow,
  the same on every host; a tracked lock is left to `pub get` (or
  `--enforce-lockfile`). BK-PUBGIT-4.

### Fixed

- The binaries build of the committed state (`--as-committed`) runs
  `:pubget --enforce-lockfile --upgrade-untracked`: a library's untracked lock
  kept what each host had resolved months ago (bigbeast: tom_d4rt 1.229.0
  against 1.298.9 elsewhere, held by an old `build` and `test`), so the
  freshness check after the build judged the same committed bridges
  differently per host.

## 1.115.1

### Fixed

- `:regenerate --check`: a project the D4rt or reflection generator reads
  without a `pubspec.lock` fails with `no pubspec.lock: the dependencies are
  not resolved` instead of the generator's `No exports found in barrel
  files`.
- On tom_build_base 2.83.0: a Windows path a generator prints keeps its
  separators in buildkit's output (d4rtgen's `would change` lines and
  warnings came out as `libsrcbridgesx.b.dart`, `C:Codeal_the_bear`).
  BK-RGN-15.

### Documentation

- `:regenerate --check` (help and user guide) names what makes a file NOT
  CURRENT, and the two causes that depend on the host: an untracked library
  lock that resolves another version, and a project without a lock.

## 1.115.0

### Changed

- `:check` refuses a selection that selects nothing instead of reporting a
  pass (exit 2):
  - a `--rule` name that is no rule and no group of the run (built-in, D4rt,
    `checks: tools:`), naming the nearest known rules — also a real rule the
    running binary does not have yet;
  - a `--rule` whose rules run only with `--staged`, or only without it;
  - a `--scope` that matches no item.
- `:check`: a `--rule` whose items are all switched off (`checks: off:`, an
  opt-in rule not switched on, a false condition) gets a note with the
  reasons, and when no selected item ran at all the run exits 2.
- `:check --scope <path>` is read relative to the folder buildkit runs in when
  it names a path there (links resolved), else relative to the Tom root as
  before (`--scope _ai` from the root).

BK-CHK-15, BK-CHK-16, BK-CHK-17.

## 1.114.2

### Fixed

- The fleet runs (`:skill-full-reconcile-code`, `:skill-full-reconcile`,
  `:skill-create-all-binaries`) follow the fleet skills' scripts again on the
  rules for pull and reconcile (the root's `repo_skills.md` § 2.4):
  - every host runs its sub-skill with `TOM_FR_ROLE=driver` or `peer`
    (rule 4);
  - the busy preflight before the code layer: a peer where a binaries build
    runs or a queue run holds an active lease stops the run (rule 11;
    `--no-busy-check`, `TOM_FR_NO_BUSY_CHECK=1`);
  - a code reconcile records the target in each round and passes it to the
    peers as `--targets` (rules 3 and 9);
  - the conflicts of real changes the hosts print (`TOM_CONFLICT`) go into
    one decision document after the report, exit 3 (rule 5).

  The parity tests BK-FRN-24a and BK-FRN-33a pass against the scripts again;
  BK-FRN-34a..d cover the rest.

## 1.114.1

### Fixed

- `:publish`: the stage keeps `test/` when only a string inside a test holds
  an import of an unlisted package (a script the test runs in an
  interpreter); only the directives at the top of a test file count
  (`directiveImports`). BK-STG-7.

### Changed

- On tom_aibuild_base ^0.49.0 (the lock assessment's fix of a third-party
  dependency a newer `tom_*` version needs).

## 1.114.0

### Changed

- tom_aibuild_base 0.48.0: `docs.source-paths` resolves a `**Source:**`
  pointer against its document's own folder too, and leaves changelogs out by
  default.
- § references in comments and tests name the document they cite (the
  workspace's `docs.section-refs`).

## 1.113.1

### Fixed

- `:licenses --write`: package names are written as code in the overview's
  tables, so a template package named `__PROJECT_NAME__` is no bold text
  (markdownlint MD050). BK-LIC-25.

## 1.113.0

### Added

- `:publish` step 7: after an upload, once pub.dev's API lists the version,
  the consumers' locks below the Tom root move onto the release
  (`:locks --consumers-of <name> --target-version <version>`, in process),
  their lines indented with the step's output; a held or failed consumer
  fails the package (exit 1) while the run goes on with the next package.
  Not with `--dry-run`, not for a version already on pub.dev. What
  `_bin/publishing/move_consumers.sh` did. BK-PUB-37..40.
- `:locks --consumers-of` drops the pub cache's version listing of the
  package (`<cache>/hosted/pub.dev/.cache/<name>-versions.json`, never the
  whole cache) before the upgrade (not with `--dry-run`), and prints
  `LOCK <repository> TAB <lock>` for each upgraded consumer whose lock git
  tracks. BK-LCK-14..18.

### Changed

- tom_aibuild_base ^0.47.0: the lock currency of `:locks` and `locks.current`
  keeps pub.dev's answers for an hour instead of the day and reads a package
  again when a lock resolves a version the kept answer lacks.
- `:publish --scan`'s help and the guide say that a folder the navigation
  excludes is scanned from inside it; step 1 says `--dry-run` stages and
  checks a package already on pub.dev all the same.
- The `LOCK` lines of `--upgrade-for`, `--upgrade` and `--consumers-of` come
  from one helper: the repository is the clone git finds for the package (a
  nested clone the manifest does not list included), named below the Tom
  root.

## 1.112.0

### Added

- `:bundle-native`: the native binaries `bundle-native:` of a project's
  `buildkit.yaml` declares placed inside its macOS application bundle, for
  an Xcode Run Script phase (`CONFIGURATION`, `TARGET_BUILD_DIR`,
  `WRAPPER_NAME`, `PROJECT_DIR`): Release and Profile builds bundle, Debug
  only with `debug: true` (`TOM_BUNDLE_NATIVE_BINARIES` overrides); the
  binaries layer from `TOM_BINARIES_ROOT`, `TOM_BINARY_PATH`, `root:` or the
  workspace's binaries repository; a missing binary fails before anything
  is copied; a signed file is copied to a new file, signed ad hoc and
  renamed into place. On tom_aibuild_base 0.46.0. BK-BNA-1..8.

## 1.111.0

### Changed

- On tom_aibuild_base 0.45.0: `:check`'s `docs.api-signatures` compares the
  quotes it took for usage samples (a line ending in `;` no longer makes a
  fence a sample), reads a `typedef` under a type heading and a type quoted
  whole, and skips generated `*.b.dart` libraries.

## 1.110.0

### Changed

- On tom_aibuild_base 0.44.0: `:check` gains the build and generated output
  rules `dartdoc.build` (opt-in), `generated.analyze`, `dart.compiles`
  (opt-in), `dart.shipped-imports` and the workspace rule `dart.downstream`;
  `generated.fresh` runs a package's own registered `generators`.

## 1.109.0

### Changed

- On tom_aibuild_base 0.43.0: `:check` gains the section, path and file
  rules `docs.section-refs` (with the guidelines' `[file.md § n]` rule
  headings), `docs.source-paths`, `docs.toc` and `files.svg-wellformed`
  (repository), and the opt-in `docs.line-citations`, `docs.readme-status`
  and `pubspec.boilerplate` (project); `links.anchor` takes no id inside a
  fenced block as an anchor.

## 1.108.0

### Changed

- On tom_aibuild_base 0.42.0: `:check` gains `files.json-schema` (every
  tracked JSON or YAML file that names a JSON Schema validates against it,
  offline, with python-jsonschema's verdicts); `ai.shape` and
  `ai.quest-records` validate with the same validator.

## 1.107.0

### Changed

- On tom_aibuild_base 0.41.0: `:check` gains the rules of Dart in documents
  `docs.dart-blocks`, `docs.dart-samples`, `docs.error-keys` and
  `docs.attributions`.

## 1.106.0

### Changed

- On tom_aibuild_base 0.40.0: `:check` gains the document inventory rules
  `docs.overview-types`, `docs.class-inventory`, `docs.test-inventory`,
  `docs.kinds`, `docs.module-dependencies` and `docs.dependencies`.

## 1.105.0

### Changed

- `:apisummary`'s check is tom_aibuild_base's (0.39.0: `checkApiSummary`,
  `apiSummaryFilesOf`, `exportedSymbolsOf` / `exportedTopLevelOf`), the one
  implementation behind it and the `docs.api-summary` rule of `:check`;
  `lib/src/apisummary/api_summary_check.dart` is gone. `:check` gains the
  rules `docs.api-summary` and `docs.api-signatures`.

## 1.104.0

### Changed

- `:locks --upgrade` is the targeted repair of tom_aibuild_base 0.38.0
  (`repairLocksBelow`): a lock with stale `tom_*` resolutions gets
  `pub upgrade --unlock-transitive <the stale packages>` instead of a plain
  `pub upgrade`, so no third-party dependency moves; held resolutions are
  reported (HELD), not tried; a package reaching a moved one by `path:`
  follows with the moved names it locks; the summary
  `locks: <n> moved, <m> held`. BK-LCK-10, BK-LCK-13.

### Added

- `:pubget` / `:pubgetall` repair the project's library lock before
  `pub get` (a stale `tom_*` resolution against pub.dev), print a `locks:`
  line per repaired project and the summary `locks: <n> moved, <m> held` at
  the end; a tracked lock is left alone, offline it is not measured;
  `--no-lock-repair` turns it off. The `build` pipeline gets it through its
  `:pubget`. BK-PUBLR-1..2.

## 1.103.1

### Fixed

- `:merge-drivers --check` (and the skill commands' merge-driver check) on
  Windows: the probe ran the registered line through `cmd /c`, which strips
  the quotes of a line starting with a quoted executable, so every driver
  failed with "not found" although git, which runs drivers through its own
  sh, merged correctly. The probe now runs the line's words directly on
  Windows. BK-MRG-13.

## 1.103.0

### Fixed

- `:check --repo` and `--path` are relative to the folder buildkit runs in:
  they were resolved against the Tom root, so in a workspace folder below it
  `--repo tom_ai/d4rt` selected nothing and the run reported every item
  passed. A repository rule's item is selected by its repository
  (`--rule dartdoc.vanished-names --repo tom_ai/d4rt`). BK-CHK-13.
- `:check` refusals are printed (the runner printed no message for them).

### Changed

- The fleet registers buildkit's merge drivers: the `:skill-*` commands
  register the six `_ai` drivers through buildkit and probe them in Dart (no
  Node bundle, no Python probe), and the L1 drivers through buildkit when the
  buildkit found has them (else the skills' Python drivers, as the skills'
  bash library does); `:ws-install` registers the L1 drivers through the same
  buildkit. `:merge-driver` names every driver in its usage error.
- On tom_build_base 2.81.0 (was `^2.80.2`).

### Added

- The two L1 merge drivers in Dart: `buildkit :merge-driver
  generated-newer-wins` (versioner, reflection and bridge files: the higher
  build wins whole, then the later build time, else theirs) and
  `pubspec-lock-last-changed` (an application's tracked lock: the side the
  newer commit wrote wins whole), ported from the skills' Python drivers with
  their fixture cases and the Python results (BK-ML1-1..6). `:merge-drivers
  --register | --check` covers all eight drivers; the probe keeps the higher
  build's side whole for `generated-newer-wins`.
- The `:skill-*` commands answer an option they do not declare with exit 2,
  as the skill scripts answer an unknown argument (was 1, buildkit's usage
  exit code); `CommandDefinition.usageExitCode` of tom_build_base 2.81.0,
  set on every skill command. BK-CSK-32, BK-FRN-25a.
- `:check` refuses (exit 2) a `--repo` that is no repository of the
  workspace, a `--path` that does not exist, and a `--repo` / `--path`
  selection that matches no item of the selected rules: a narrowed run that
  checked nothing never reports a pass. BK-CHK-14.

## 1.102.0

### Fixed

- `:mdformat` writes a pipe inside a code span of a table cell as `\|`:
  `` `a || b` `` was split into `| |` cells, changing the code (and GFM had
  already split the cell there). BK-MDFMT-17.

### Changed

- `:mdformat` leaves a line starting with `+` and a space right under a prose
  line (or indented under a list item's line) as it is and reports it with
  its file and line, failing the run: a sentence wrapped before a plus sign,
  which it used to rewrite as a `-` list item. `formatMarkdownWithFindings`
  answers the findings. BK-MDFMT-18..19.

## 1.101.0

### Added

- `:unreferenced`: an allowlist entry for a package the audit does not cover
  (outside `package-prefix`, in `exclude`, or no package of that name under
  `root`, a typo) is refused when the `unreferenced:` section is read, each
  such package named with why; such an entry could never match a finding.
  UNREF-11..12.

## 1.100.0

### Changed

- `:tom-resources`, `:tom-resource-export` and `:tom-resource-import` are
  resourcekit's (tom_resource_kit, Tom Core's resource tool): they need Tom
  Core's text and authorization model. buildkit chains them
  (`nested_tools:` of `buildkit_master.yaml`), so `buildkit :tom-resources`
  and the XLIFF commands run as before, with their options, arguments and
  relative paths. `:build` runs `resourcekit :tom-resources` first in a
  project with a `tom-resources:` section and fails, saying how to get it,
  when resourcekit cannot be started. BK-BRS-1..3.
- On tom_build_base 2.80.2 (was `^2.79.0`): a chained command's value options,
  positionals and the folder buildkit was started in reach the nested tool,
  and chained tools are wired from the workspace `-R` names when buildkit is
  started outside it.
- On tom_aibuild_base 0.37.0 (was `^0.35.1`).

### Removed

- The dependencies on tom_core_kernel and xml.

## 1.99.0

### Added

- `:check` runs the rules of `checks: tools:` (tom_aibuild_base 0.35): a
  project's own program as a check, at the project, repository or workspace
  level. BK-CHK-12.
- `:regenerate`: an entry's globs may open with `../` to read and write
  another project of the same repository; the folders they name are hashed,
  compared by `--check` and put back with the project's own, and a `../` glob
  leaving the repository fails the step without running it. The kinds
  `sources` and `docs`. BK-RGS-1..3.

### Changed

- On tom_aibuild_base 0.35.1 (was `^0.34.0`).

## 1.98.0

### Added

- `:run --profile`: a run profile's `dir:` (the folder the program runs in,
  an app nested in the project) and `before:` (shell commands run first, in
  that folder with the profile's environment; the run stops at the first that
  fails, with its exit code); the devices `ipad` and `iphone` pick an iOS
  simulator of that kind (a booted one, else the first on the newest iOS
  runtime), boot it, show the Simulator app and run on its UDID. On
  tom_aibuild_base 0.34.0 (was `^0.31.0`).
- The workspace commands of the workspace tooling:
  - `:publish`: the selected packages to pub.dev from a staged copy, in build
    order (the version limit's wait computed before staging, the reflection
    segment check, the stage with path dependencies as versions, the dry run
    with the package's accepted warnings — `buildkit.yaml` `publish:
    accepted-warnings:`, in the schema since tom_aibuild_base 0.33.1 —, the
    dependents check, the upload); `--dry-run`, `--scan` (each package
    against pub.dev), `--verify` (the published tests from the archive;
    `--preflight`, `--allow-drift`, `--strict`). It replaces
    `_bin/publishing/*`, `verify_published_tests.sh` and `publish_scan.py`.
  - `:doc-index`: the package section of `_doc/README.md` (`--check`);
    replaces `doc_package_index.py`.
  - `:licenses`: the licence overview of the tree (`--write`, `--offline`,
    `--strict`); replaces `check_licenses.py`.
  - `:doctor`: the pub cache and the package configs that read it; replaces
    `check_pub_cache.sh` and `check_package_configs.py`.

  BK-PUB-1..36, BK-STG-1..6, BK-LIC-1..24, BK-DRC-1..8, BK-DIX-1..5,
  BK-WSC-1..2.

## 1.97.0

### Added

- `:check --fix`: the repairs of the selected rules that declare one run
  before they are checked, and the report shows what is left; each file a
  repair wrote (`repaired: <file>`), each note it left for a human, and the
  counts are printed. The `_ai` guard's two repairs come with it
  (tom_aibuild_base 0.31.0): `ai.claims` repairs the `ACTIVE SET` headers,
  `ai.dispatch` resets abandoned `in-progress` marks. Not with `--staged`
  (exit 2). BK-CHK-11.

## 1.96.0

### Added

- The build baseline: `:skill-build-all-binaries`, `:skill-build-binaries`
  and `:skill-build-core-binaries` refuse to build (`bin-baseline`, exit 2)
  on a host whose `dart` or `flutter` differs, in either direction, from
  `build-baseline: {dart, flutter}` of `buildkit_master.yaml` (schema in
  tom_aibuild_base 0.30.1). Nothing is built or regenerated there, so a
  generated file (the D4rt Flutter twins' bridges, reflection files) is never
  rewritten by another SDK. Without the key nothing is checked.

### Fixed

- `bin-not-current`, `bin-restored` and `bin-not-restored` are help topics
  and in the build command's message catalog (`buildkit help
  bin-not-current` answered "unknown topic").

## 1.95.0

### Added

- `:check` has the rule `files.tracked-generated` (tom_aibuild_base 0.30.0):
  no tracked test log (`testlog/`, `testlogs/`) and no platform file Flutter
  generates (`Generated.xcconfig`, `flutter_export_environment.sh`,
  `ephemeral/`, the plugin registrants of `.tom/build_artefacts.yaml`) in
  our own repositories; forks are not walked. The rules for pull and
  reconcile, rules 1 and 2 (the root's `repo_skills.md` § 2.4).

## 1.94.2

### Fixed

- `:mdformat` keeps the indentation of a table that continues a list item
  (in a blockquote too) and normalises the table inside it; it took the
  indentation off, which moved the table out of its item (BK-MDFMT-15, 16).

## 1.94.1

### Fixed

- `:skill-reconcile-code --role peer`: a peer without local commits
  fast-forwards to its target (or to `origin/<branch>`) instead of making an
  empty merge commit. The peer merge (the target's side for build artefacts)
  ran whenever there was anything to take in, because it asked whether the
  target is an ancestor of HEAD instead of the reverse; the merge commits it
  made on every peer kept a fleet reconcile from converging (BK-SKR-20).

## 1.94.0

### Added

- The rules for pull and reconcile (the root's `repo_skills.md` § 2.4) in
  `:skill-reconcile-code`: `--targets <file>` merges the commit the driver
  recorded per repository instead of the newest `origin/<branch>` (a
  repository without one, or with one not on origin, merges origin and is
  named, `skill-untargeted`; a push past the target is held); `--role peer`
  (or `TOM_FR_ROLE=peer`) puts modified build artefacts back to the
  committed files, drops local commits on no remote that change only build
  artefacts (backup ref under `refs/tom/dropped/`), takes the target's side
  for build artefacts in a merge and runs no lock safety net; a conflict of
  real changes is reported per file with its ours, theirs and base commits
  (`conflicts` in the JSON). The build-artefact kinds come from the Tom
  root's `.tom/build_artefacts.yaml` (tom_aibuild_base 0.29.0).
- `:skill-dirty-scan` lists the local commits on no remote that change real
  files (`unpushed`, `skill-unpushed`); with `--role peer` a modified build
  artefact is left out of the groups (`artefacts`; `--rows` adds `ARTEFACT`
  and `UNPUSHED` rows).

### Fixed

- `:locks --commit-dirty` leaves a lock whose `pubspec.yaml` has uncommitted
  changes (`LOCKHELD`): it resolves against a pubspec nobody committed, and
  committing it alone left a lock its committed pubspec does not allow.

## 1.93.1

### Fixed

- `--as-committed`: the freshness check (`:regenerate --check --only bridges
  --only reflection`) runs after the build, whose `:pubget` has put every
  locked package into the pub cache; before it, a project whose packages were
  not fetched yet could not be checked.

## 1.93.0

### Added

- The check `locks.sdk` (tom_aibuild_base 0.28.0): an application's SDK
  minimum in `pubspec.yaml` (`environment:` `sdk:`, `flutter:`) is not below
  what its tracked `pubspec.lock` needs (`sdks:`); `buildkit :check --rule
  locks.sdk` names each one, fixed by raising the constraint to the lock's
  range (tom_specs rcytrial11).

## 1.92.0

### Added

- `--as-committed` on `:skill-build-binaries`, `:skill-build-all-binaries`
  and `:skill-build-core-binaries` (build_tom asbuilt1, BLD-1 (a)): the
  committed state built, every repository left as it was. No `:versioner`;
  `:pubget --enforce-lockfile` (a tracked lock enforced, an untracked one
  resolved as always); no `:d4rtgen` / `:reflectiongenerator` but
  `:regenerate --check --only bridges --only reflection`, a stale generated
  file reported (`bin-not-current`); buildkit itself compiled without a
  version-stamp step, its pub get enforcing its lock; no generator lock
  moved; no commit: every tracked file the build changed is checked out,
  every file it added removed, a file changed before the run given its
  content back, each named (`bin-restored`; `bin-not-restored` when git
  status still differs). A build without it is unchanged.
- `:skill-build-core-binaries` (BLD-2 (c)): the core binaries only —
  buildkit (bk, findproject, wssetup), testkit, issuekit, d4rtgen,
  reflectiongenerator, astgen, tom_bs.
- `:pubget --enforce-lockfile` (and `:pubgetall`).
- `bootstrap_binaries.sh --as-committed` / `.ps1 -AsCommitted`: no
  versioner run, `dart pub get --enforce-lockfile` when the lock is tracked.
- `:skill-create-all-binaries --core`; its builds always run
  `build_binaries.{sh,ps1} --as-committed` (`-AsCommitted`).

### Changed

- `:skill-create-all-binaries` follows `tom_create_all_binaries.sh` again:
  every builder builds what it has checked out — no reconcile, no
  pre-build baseline, no versioner pass, no pull, no final convergence;
  plan, test-tree guard, skill-drift warning, election, parallel builds and
  pushes, one report. BK-BIN-18..22, BK-FRN-31a/31d/32a.

## 1.91.0

### Changed

- Takes tom_aibuild_base 0.27.0 (build_tom 04_wst9): the model types the
  test families of `buildkit.yaml` (`conformance:`, `golden:`,
  `examples:`; the `memcheck:`, `companion-app:` and `platform:` keys of a
  test profile), and `buildkit :config-schemas` writes them into the
  buildkit schema.

## 1.90.0

### Added

- `buildkit :package [--only <kind>] [--platform <p>] [--install]
  [--reinstall-for-testing] [--sign]` (build_tom 04_wst8) on `package:` of a
  project's `buildkit.yaml`: a VSIX per target platform (prepare commands,
  the binaries copied in and removed again, `vsce package`, install, the
  reinstall marker), Debian packages per architecture (`DEBIAN/control`,
  `dpkg-deb`, in a container when it is not on the PATH), an MSIX
  (`makeappx`, `signtool` with `--sign`), a macOS app zipped (signed,
  notarised and stapled with `--sign`).
- `buildkit :release --kind snapshot|apt|vsix|website [<name> ...] [--repo]
  [--allow-dirty]` on `release:` of `buildkit_master.yaml` per repository:
  a snapshot of the committed tree as one public commit (the checks of
  publish_snapshot.sh: clean tree, fleet-private names, gitleaks, one
  commit; a workspace through `:skill-release`), an APT repository with
  reprepro (apt_publish.sh), VSIX assets of a GitHub release
  (vsix-release.cjs), a built website pushed (the web-content push). A dry
  run of each kind runs the checks and publishes nothing.
- tom_aibuild_base 0.26.0 (the sections, typed and in the schemas).
  BK-PKR-1..16.

## 1.89.0

### Added

- `buildkit :build --profile <name>` (build_tom 04_wst7): a `build-profiles:`
  entry of the project's `buildkit.yaml` (shell steps with `env:`, the
  `outputs:` checked), or the `application:` for the host's platform
  (`application`) or a platform: a Dart entry with `dart compile exe` (host)
  or `dart compile js` (web) into `<output>/<platform>/` with the `bundle:`
  files, a Flutter app with `flutter build <platform>`.
- `buildkit :run --profile <name> [--device <id>] [--config <c>]`: a `run:`
  profile — its command, `flutter run` with device and configuration, or
  `dart run` — with its arguments and environment; the program's exit code.
- `buildkit :bench [--only] [--collect [--label]] [--compare [<a> <b>]]
  [--tolerance] [--noise-floor] [--fail-on-regression]`: the `bench:`
  programs and their `[PERF]` lines, run files in `testlog/bench/`, op-by-op
  comparison (the record format of tom_reflector's perf tools).
- `buildkit :pipeline <name>` (`-p <project>`): a project's pipeline
  (`pipelines:` of its `buildkit.yaml`, tom_build_base 2.79.0) in its folder,
  else the workspace's; `buildkit <name>` in the project runs the same. D4rt
  steps run on the process's one warm interpreter.
- tom_aibuild_base 0.25.0 (the sections in the schema), tom_build_base
  2.79.0 (project pipelines). BK-PRF-1..14.

### Changed

- `:runner` no longer has the alias `run`: `:run` is the run profile command.

## 1.88.0

### Added

- `buildkit :regenerate` (build_tom 04_wst6, S-9): the generated artefacts
  of the selected projects (`-p`, `--path`, `--repo`) — the `regenerate:`
  entries of their `buildkit.yaml` (fixtures, schemas, OpenAPI documents,
  migrations, assets: inputs, outputs, a `command:` or `tools:` generator)
  and the D4rt bridges and reflection files of the `d4rt` and `reflection`
  projects — regenerated only when the hashes of a step's inputs, outputs
  or generator changed (`.dart_tool/buildkit/regenerate.json`); each changed
  file named (`generated-changed`), a failed generator's changes put back.
  `--check` writes nothing: a lookup, else the generator's own check
  (`d4rtgen --dry-run`, `reflectiongenerator --check`, `check:`, a tool's
  `freshness:`), else regenerate in place, compare and put back
  (`writes-undeclared` for a file outside the outputs). `--only <step|kind>`,
  `--force`, `--dry-run`. BK-RGN-1..14.
- tom_aibuild_base 0.24.0: the `regenerate:` section.

## 1.87.0

### Added

- `buildkit :check --scope <path>`: only the items whose scope is at or below
  the path; from the Tom root `--scope _ai` runs the AI state's rules (build_tom
  02_wst10).
- `buildkit :check --staged`: the commit being made is judged (the git index
  against HEAD) by the rules that judge a commit, uncached;
  `buildkit :check --scope _ai --staged` is the run of the `_ai` pre-commit
  hook. BK-CHK-10.
- tom_aibuild_base 0.23.0: the todo-corpus guard of `_ai/schemas` as the
  `ai.*` rules of the `_ai` scope (its twelve passes, the commit scope and the
  commit guard).

## 1.86.0

### Added

- `buildkit :ws-install <url> <target> [--host <id>] [--only <path>]...
  [--workspace <name>]` (build_tom 04_wst4, workspace_tooling part Bootstrap,
  BP-5, BP-6): the second of a new host's two steps, after cloning
  `tom_binaries`. Prerequisites first (git and its user, the URL readable, the
  target empty or this tree, the platform folder, disk space, symbolic-link
  rights on Windows; Node, Dart and Docker reported), then the root, the
  workspaces, `tom_binaries` linked to the clone the command runs from, every
  entry by wssetup in-process, the `_ai` state, links and quests, the hooks,
  the merge drivers (`:merge-drivers --register`), the skills' entry points,
  `TOM_BINARY_PATH` and the PATH block (on Windows the user environment),
  `~/tac`, and a report. A re-run repairs and never pulls. Tests BK-WSI-1..7.

## 1.85.0

### Added

- The six `_ai` merge drivers in Dart (build_tom 04_wst3, decision
  DP-part-bootstrap-5 (a)): `buildkit :merge-driver <driver> %O %A %B %L %P`
  with `ai-yaml-smart`, `ai-block-history`, `ai-trail`, `ai-history-json`,
  `ai-history-md` and `ai-md-sections`, ported from the TypeScript bundle.
  The five text drivers give the bundle's bytes; `ai-yaml-smart` gives its
  merged values and keeps every entry the merge does not touch byte for byte
  (the bundle re-writes the whole file).
- `buildkit :merge-drivers --register` / `--check`: the drivers in the global
  git configuration, run through this buildkit; `--check` probes each one by
  behaviour through the command line git runs.
- Tests BK-MRG-1..12 on the TypeScript drivers' fixtures, the Python golden
  results and the Node bundle's results (live when Node and the bundle are
  here).

## 1.84.0

### Added

- Every remaining fleet skill as a buildkit command, named after it, with the
  skill's options, texts and exit codes, so a skill's script becomes
  `exec buildkit :skill-<name> "$@"` (build_tom 04_wst2):
  - this host: `:skill-pull-code`, `:skill-push-code`, `:skill-local-push`,
    `:skill-pull-ai`, `:skill-push-ai`, `:skill-reconcile-ai`,
    `:skill-pull-binaries`, `:skill-pull`, `:skill-push`, `:skill-reconcile`;
  - the fleet: `:skill-full-reconcile-code`, `:skill-full-reconcile-ai`,
    `:skill-full-reconcile`, `:skill-create-all-binaries`,
    `:skill-fleet-status`, `:skill-fleet-verify`, `:skill-dirty-work`,
    `:skill-clone`, `:skill-release`;
  - reads and checks: `:skill-stash-triage`, `:skill-app-locks`,
    `:skill-ai-quests`, `:skill-todo-corpus-sweep`.
- The libraries under them, ported from the skills' `_lib`: git on one
  repository (`git_lib.sh`), the repository steps of `repos_lib.sh` and
  `core_lib.sh`, the fleet walk, the fleet-run engine (plan, preflights,
  symmetric passes, convergence, builder election, watchdog), the `_ai`
  paths, quests and todo-corpus sweep, and the dirty-work decision document
  (`dirty_work.py`).
- The dirty-work scan names each generated file's kind and writing step from
  tom_aibuild_base's table (`generatedKinds`); the decision document offers
  "commit as generated" for a group only when the `generated.fresh` rule
  confirms every file in it, and a file that fails the check is listed as
  changed. Push and reconcile keep their safety net only for application
  locks.
- Tests BK-STT, BK-FST, BK-CSK, BK-DWK, BK-FRN, BK-AIS, BK-MSK, BK-PBS and
  BK-SKF-16, with parity against the skill scripts on fixture fleets.

### Changed

- `:skill-reconcile-code` without `--json` is the skill `tom_reconcile_code`
  (test-tree guard, merge drivers, lock safety net, the report saved and
  checked, the decision document on exit 3; `--quiet`); `--json` is
  unchanged.
- `:skill-workspaces` takes the skill's `--list` and `--add`; without an
  option it prints the skill's usage (exit 2). `:skill-setup-workspace`
  takes the skill's `--show`, `--this-host`, `--check` and `--root-url`, and
  `--write` answers in the skill's form (exit 1 on a finding).
- `:skill-repos --check` checks `--root`, `-R`, else the Tom root above the
  folder started in.
- The scan's generated group follows the model's table: plugin registrants,
  `Podfile.lock`, `package-lock.json` and reflection segments are generated
  too.
- tom_aibuild_base ^0.22.0.

## 1.83.0

### Added

- The fleet skills' repository and fleet libraries as commands, each over the
  whole tree without the traversal and answering byte for byte what its script
  answered: `:skill-repos` (the queries of `repos.py`, `--branch-of`, and
  `tom_repos.py`'s `--check`, `--apply` and `--split`), `:skill-workspaces`
  (`tom_workspaces.py`: list, `--json`, `--register`, `--remove`, `--resolve`)
  and `:skill-setup-workspace` (`fleet_setup.py`: `--query
  machine|hosts|driver|check|private-re`, `--write <json>`). Tests
  BK-SKF-1..15, parity against the scripts on the fixture fleet.
- The skill commands are listed under a "Fleet skills" heading in the help
  (tom_build_base 2.78.0's command groups).

### Changed

- tom_build_base ^2.78.0.

## 1.82.0

### Fixed

- A generator step that fails in a project (`:d4rtgen`, `:reflectiongenerator`,
  `:reflector`; d4rtgen exits 1 when its verification rejects the bridges it
  wrote) puts back every file of the project it changed: a file that was
  unchanged returns to HEAD, a file it created is deleted, a file changed
  before the run gets its earlier content back, and the generator lock the
  binaries build moved before it is restored with them. The binaries build's
  commit of what changed during the run therefore never takes the output of a
  failed step (rejected bridges were committed and would have spread to
  every host by the generated-newer-wins merge driver). Tests BK-GROLL-1..4.

## 1.81.0

### Changed

- Takes tom_aibuild_base 0.21.0: `:check` gains `docs.runner-output`,
  `docs.docspecs`, `docs.table-paths`, `files.machine-paths`,
  `code.forbidden-patterns`, `code.analyzer-excludes` and
  `code.generator-skew`, the agent container's `_bin` documentation and code
  checks as rules (user guide, the rules of `:check`), and the buildkit
  schema's `d4rtgen` section takes `omitDeprecatedBefore`. The SDK floor is
  3.11.4.

## 1.80.0

### Changed

- Takes tom_build_base 2.76.0 and tom_aibuild_base 0.19.0: `repos.yaml`'s
  fork entries carry the fork registry's keys without unknown-key notes
  (`wssetup`, `:model`), the fork rules read it through the model, and
  `:model --json` gives a fork repository its `fork` record.
- `:model` counts the `repos.yaml` notes (keys a reader passes over) and
  lists them with `-v` (BK-MDL-7).

## 1.79.0

### Added

- Takes tom_aibuild_base 0.18.0: `:check` runs the fork registry rules
  (`forks.pins`, `forks.names`), the build-file schema rules, the test-root,
  retired-stack and version-stamp rules, and the quest-record and todo rules,
  the user guide's Check Command.

### Fixed

- The version stamp (`--version`) states the package's version; 1.78.0's
  said 1.77.0.

## 1.78.0

### Added

- Takes tom_aibuild_base 0.17.0: `:check` runs `docs.as-is` (a package's
  shipped text names no work item and narrates no history),
  `docs.no-ai-citations` (it cites no document of `_ai`), `project.id` and
  `project.id-unique` (the project-id pattern and uniqueness), the user
  guide's Check Command.

### Changed

- `:projects --check-ids` lists the findings of tom_aibuild_base's
  `identityFindings`, the code the `project.id` rules run.
- `:check --rule`, `--path` and `--repo` take comma-separated values as well
  as repeated ones (`--rule docs.as-is,project`).

## 1.77.0

### Added

- Takes tom_aibuild_base 0.16.1: `:check` runs `docs.figures` (R-FIG: a
  figure bound to a query by a marker matches it), `docs.index` (R-IDX: an
  index bound to a query lists its items, no more, no fewer) and
  `docs.prerequisites` (R-PRE: secret instructions agree with the
  `prerequisites.yaml` files; instruction rules), the user guide's Check
  Command.

## 1.76.0

### Added

- Takes tom_aibuild_base 0.15.1: `:check` runs `docs.config-reference` (rule
  class R-CFG: a package's configuration reference against the configuration
  its code reads, both ways) and `docs.api-names` (R-API: the API names a
  package's documents give exist in the code; vocabulary tables against an
  enum or a JSON list), on for every Tom library package (the user guide's
  Check Command).

## 1.75.0

### Added — `:locks` and the lock policy rules

- `:locks` (`--check`, `--apply`, `--enforce`, `--refresh`, `--upgrade-for`,
  `--consumers-of`, `--upgrade`, `--commit-dirty`): what `tom_app_locks` /
  `app_locks.py`, `upgrade_consumer_locks.py`, `check_frozen_locks.py` and
  tom_d4rt_ast's `stale_locks.dart` / `upgrade_stale_locks.dart` did, on
  tom_aibuild_base 0.14.1's lock library; a stale lock is behind the newest
  pub.dev version its constraint allows (BK-LCK-1..11).
- `:check` runs `locks.tracked` and `locks.current` (project rules).

## 1.74.0

### Added

- Takes tom_aibuild_base 0.13.0: `:check` runs `dartdoc.vanished-names`
  (public and past-framed doc names that exist nowhere in the repository or
  its packages' dependencies; the user guide's Check Command).

## 1.73.0

### Added — the link and reference rules in `:check`

- Takes tom_aibuild_base 0.12.0: `links.dead`, `links.absolute`,
  `links.guideline`, `links.reference` and `links.anchor` hold every
  repository's tracked Markdown (run class `repository`), and
  `dartdoc.references` a Dart package's doc comments (`package:` URIs,
  private names). Written-off links are `checks:` exceptions with a reason;
  the workspace's are in `buildkit_master.yaml` (BK-CHK-8; the user guide's
  Check Command).

## 1.72.0

### Added — the shared validations in `:check`

- Takes tom_aibuild_base 0.11.0: `:check` runs `dart.analyze` (one
  `dart analyze` per Dart package, errors and warnings), `dart.format` (the
  Dart files changed against HEAD, never a whole package), `markdown.lint`
  (markdownlint-cli2 once per run on the changed Markdown, installed once
  per host at the pinned version in `tom_binaries/npm/`) and
  `generated.fresh` (`d4rtgen --dry-run` and `reflectiongenerator --check`
  compared by content), each with its settings in `checks: settings:`
  (BK-CHK-7; the user guide's Check Command).

## 1.71.0

### Added — declared natures

- Takes tom_build_base 2.75.0 and tom_aibuild_base 0.10.0: a chained tool
  wired in `nested_tools:` (or the workspace) declares natures in
  `buildkit_master.yaml` (`natures:`: a name and tests on `buildkit.yaml`
  keys, files and globs, keys of YAML / JSON / TOML files, dependencies in
  every language's manifest); `:projects` lists them, `--nature` selects by
  them, and the generator natures `d4rt` and `reflection` are declared that
  way with the same results. `buildkit :config-schemas` writes `natures:`
  into the workspace file's schema.
- `:projects --natures` names who declared a declared nature (`declaredBy`
  in the JSON, `(declared by <tool>)` in the table; BK-PRJ-14).

## 1.70.0

### Changed — `:dcli` runs in the buildkit process

- `buildkit :dcli` and the pipelines' `dcli` built-in run their script on the
  D4rt interpreter embedded in buildkit (tom_aibuild_base
  `ScriptEngine.runScript`) instead of starting the `dcli` binary: the
  project folder is the working directory, DCli's `env` has
  `BUILDKIT_PROJECT` and `BUILDKIT_ROOT`, `-init-source <file>` puts its
  declarations before the script. A script imports DCli, `path` and `dart:`
  libraries; another import is refused before it runs. A bare argument
  holding a parenthesis, a quote, a semicolon or white space is taken as
  statements (the shell took its quotes off).

### Added — D4rt guards (tom_aibuild_base 0.9.1)

- buildkit is the scripts' host: `// requires: buildkit >= x.y` in a script
  is checked against its version, and a facade member it lacks reads
  `needs a newer buildkit than ...`.
- A condition has one second, and one that never returns ends buildkit with
  exit code 70 after 10 s; rule scripts are read-only (DCli writes and
  `dart:io` writes fail with the call named); a rule script still running at
  its item's timeout is reported `timed-out`; `CheckContext.markdown(path)`.

## 1.69.1

### Changed

- Takes tom_aibuild_base 0.8.2 (its strict analysis back on, and
  tom_todo_model 8, whose AI-state reading has no `scope.project` any more;
  no change in buildkit's behaviour).

## 1.69.0

### Changed — the generators run only on their natures' projects

- `:d4rtgen` runs only on the projects with the `d4rt` nature (a `d4rtgen:`
  section), `:reflectiongenerator` only on `reflection` (a
  `tom_reflection_generator:` or `tom_reflector:` section, or a `build.yaml`
  configuring the `tom_reflection` builder; a `build.yaml` without it no
  longer counts), `:reflector` only where `tom_reflector:` is set
  (tom_build_base 2.74.0's natures and `CommandExecutor.appliesTo`). In a run
  over many projects the others are passed over quietly; a project named
  with `-p`, or the folder buildkit runs in, is skipped with the nature it
  lacks. Before, a generator ran everywhere and decided itself (BK-GNAT-1..3).
- `buildkit :projects` lists the natures `d4rt` and `reflection`.

## 1.68.0

### Changed — tom_aibuild_base 0.8.0

- One D4rt interpreter per process: the eval callbacks, rule scripts and
  step scripts of a buildkit process (and of each check-runner worker) run
  in one interpreter, created on first use (DP-part-runner-6).
- `:config-schemas` writes the schema of `buildkit.yaml` with its
  `test-profiles:` section (`testkit :test --profile <name>`).

## 1.67.0

### Removed — `:test`

- buildkit has no `:test` any more: testkit owns all test running and runs
  every language's tests buildkit ran (`testkit :test`, tom_test_kit
  1.26.0), from the same `test:` entry of `buildkit.yaml`. In a pipeline,
  testkit is a chained tool: the workspace's `nested_tools:` wires it as
  `:testkit` (`testkit :test`) and `:testkit-baseline`.
- `:build` and `:clean` are the per-nature project actions (BK-ACT-1..4).
- The user guide's Nested Tool Wiring describes the `nested_tools:` format
  as it is read (`binary`, `mode`, `commands`).

## 1.66.0

### Added — `:tool`, the projects' own programs

- `:tool <name> [args] [-- args]` runs a program a project declares in its
  `buildkit.yaml` `tools:` section (tom_aibuild_base 0.7.0), compiled AOT on
  first use into `.dart_tool/buildkit/tools/` of the workspace folder and
  again when its sources or its lock change; `--list`, `--fresh` (its
  freshness check), `--rebuild`.

## 1.65.0

### Added — D4rt inside buildkit

- The D4rt interpreter with the DCli bridges and the scripting facade is
  embedded (tom_aibuild_base 0.6), initialised on first use.
- `:check` runs the rules the build files declare as D4rt scripts
  (`checks: scripts:`) and evaluates conditions (`checks: when:`, a
  script's `applies:`); `--d4rt-jobs` (default: every worker); `--timings`
  shows the interpreters' warm-ups and warm items.
- Pipelines take the step `d4rt <script> [args...]`, run in the buildkit
  process (tom_build_base 2.72 step handlers).

## 1.64.0

### Added — the Buildkit Editor's commands

- `:model [--json]`: the workspace model (tom_aibuild_base 0.5.0); with
  `--json` one JSON document whose schema is `buildkit_model.schema.json`.
- `:config-set <file> <pointer> <value>`, `:config-add`, `:config-remove`:
  one edit of a `buildkit_master.yaml` or `buildkit.yaml` at a JSON Pointer,
  comments and layout kept; an edit that breaks the file's schema is refused
  (exit 2) unless `--force`; `--string`, `--value`, `--dry-run`, `--json`.
- `:config-schemas` writes the model's schema with the build files'.

## 1.63.0

### Added — `buildkit :check`

- `buildkit :check [-p] [--repo] [--path] [--rule] [--changed] [--no-cache]
  [--json] [--timings] [--jobs]` runs the rules of tom_aibuild_base 0.4.1's
  check runner over the workspace folder: items per rule and scope, batches
  per project over worker isolates, the verdict cache, exceptions, the first
  rule `config.schemas-fresh`; its record (rule items with their findings)
  is the run's record in `testlog/results/` (BK-CHK-1..6).
- On tom_build_base 2.71.0 and tom_aibuild_base 0.4.1.

## 1.62.0

### Added — run records and `:stats`

- Every buildkit command and pipeline run writes a record in tom_build_base
  2.70.0's one result format into `testlog/results/` (per project, and at the
  workspace folder for a run over several projects): items per project,
  timed parts (startup, each command, each pipeline step), the load at start
  and end. `createBuildkitRunner()` is the runner `bin/buildkit.dart` runs;
  `wssetup` records too (BK-STA-5..6).
- `buildkit :stats [--days] [--top] [--command] [--json] [--last]`: the
  slowest and most frequent commands, the slowest parts, each command's
  median per week; `--last` prints the latest run as the run report
  (BK-STA-1..4).
- An incremental step's inputs leave `testlog/` out (test results and run
  records are output): a run's own record no longer makes the next run see
  a change (BK-INC-6).
- On tom_build_base 2.70.0.

## 1.61.0

### Added — `:config-schemas`, the build files' schemas from Dart

- `buildkit :config-schemas [--check] [--out <folder>]` writes
  `buildkit_master.schema.json` and `buildkit.schema.json` into the Tom
  root's `.tom/json-schema/buildkit/` from the declarations of
  tom_aibuild_base 0.3.0 (the configuration's types, with the new `checks:`
  section and repository `scopes:`); `--check` exits 1 when a committed file
  is not current (BK-CSC-1..3).
- Depends on tom_aibuild_base 0.3.0 and tom_build_base 2.69.0 (the workspace
  root is not looked for outside the workspace clone).

## 1.60.0

### Changed — `:projects --all` lists the workspace model's projects

- `buildkit :projects --all` (with `--json`, `--check-ids` and `--natures`)
  lists the projects of the workspace model of tom_aibuild_base 0.1.0
  (`WorkspaceModel.discover`), discovered with the command's selection. The
  output is the same as before, on the whole tree and with every selection
  option (BK-PRJ-13); `:projects` without `--all` is unchanged.
- Depends on tom_build_base 2.68.0 and tom_aibuild_base 0.1.0.

## 1.59.0

### Added — `:mdformat`, the workspace's Markdown in one layout

- `buildkit :mdformat [--check] [--exclude <glob>] [<path>...]` formats
  Markdown in the layout the workspace's markdownlint configuration accepts:
  compact tables, blank lines around headings, fences and tables, a language
  on every fence, `-` list markers, no trailing spaces or blank runs. It keeps
  fence contents, front matter, HTML comments (DocSpecs' docspec line and
  heading ids), the text of every line and the review notation. A folder walk
  leaves out build output, generated docs and renditions, and the forks,
  upstream clones, binaries and AI state of repos.yaml. `--check` exits 1
  when a file is not formatted (build_tom mdformat1, BK-MDFMT-1..14).

## 1.58.0

### Changed — the code reconcile walks what a merge added

- On tom_build_base 2.67.1. `:skill-reconcile-code` reads the view again
  after its walk: an entry a merged repos.yaml (the root's or a workspace's)
  added is walked in the same run, round by round, until nothing new is listed;
  a workspace not cloned here stays out (BK-SKE-2; al_the_bear wsrepos3).
- Started inside a workspace (tom_agent_container), every command finds the
  root's repos.yaml again, not the workspace's own (tom_build_base 2.67.1).

## 1.57.0

### Added — workspaces in repos.yaml (version 2)

- On tom_build_base 2.67.0, which reads repos.yaml version 2: a `kind:
  workspace` entry is a folder with its own repos.yaml, and the view is
  composed from the workspaces cloned here (al_the_bear wsrepos2).
- `wssetup` clones a workspace entry like code, then reads its own repos.yaml
  and clones its entries in a further pass (a nested workspace's in the next),
  so a new machine still gets the whole tree; the workspace's ignore block is
  written too (BK-WSS-13).
- The `:skill-*` commands walk the composed view: `code` takes the
  workspaces too (a code repository holding its own repos.yaml), and a
  workspace not cloned here is never walked (BK-SKE-1).

### Changed — a consumer repository's tests count for test seams

- `:unreferenced` counts the `test/` of every package under a
  `consumer-repositories` entry as a test, beside the audited packages' own: a
  `@visibleForTesting` seam that only an application's suite drives is in use
  (UNREF-10). Webwork's libraries moved into `tom_forge_modules`, and the
  applications whose tests drive some of their seams stayed in `app_webwork`
  (webwork 04d_woneb1).

## 1.56.2

### Fixed — options after the command reach it

- On tom_build_base 2.63.0 an option a command declares is the command's
  when written after it (build_tom optcoll1):
  - `:dcli --init-source x`, the documented form, reached nothing, because
    the executor read only `extraOptions`;
  - the executors read `--dump-config` and `--force` with
    `CliArgs.flagFor`, so either position works.
- `:cleanup` read its options under the aliases `clean` and `cl`; `clean` is
  a separate command, so its `--force` counted as cleanup's. Only `cl` now
  (BK-OPTDECL-2, 4).

## 1.56.1

### Changed

- `buildkit -v` prints the invocation of each wired nested tool before
  running it (`[nested] d4rtgen --nested --verbose --force`), and names a
  host option it leaves out because the nested tool does not declare it
  (tom_build_base 2.62.0, build_tom nestedargsv1).

## 1.56.0

### Changed — buildkit accepts exactly the options its help lists

- On tom_build_base 2.61.0 (build_tom unkopt1) an option buildkit does not
  support stops the run with a usage error naming the closest option, instead
  of being ignored. buildkit now declares the framework options its code
  reads: `--guide` (with its documented `-g`, which before was parsed as an
  unknown `-g` and did nothing) and `--dump-config` on `:versioner`,
  `:bumpversion`, `:bumppubspec`, `:compiler`, `:runner` and `:cleanup`
  (BK-OPTDECL-1..3).
- `--force` reaches a wired nested tool (`:d4rtgen`, `:reflectiongenerator`)
  only when that tool declares `--force`.

## 1.55.5

### Fixed

- `buildkit help reflectiongenerator` prints the glob in the generator's
  footer as written (`lib/**/*.dart`): on tom_build_base 2.60.1 buildkit
  writes a nested tool's help as the nested tool printed it instead of
  rendering it a second time, which still printed `lib/*/.dart` in 1.55.4.

## 1.55.4

### Fixed

- A nested tool's help (`buildkit help reflectiongenerator`) prints a glob in
  its footer as written: on tom_build_base 2.60.0 a code span in help text is
  literal on every help path, so `lib/**/*.dart` no longer prints as
  `lib//.dart`.

## 1.55.3

### Fixed

- `:skill-status` (and the other `:ws-*` / `:skill-*` commands) no longer
  end with an unhandled `FormatException: Unexpected extension byte` and no
  report when git prints bytes that are not UTF-8 — a commit message, a
  reflog entry (git keeps a lone byte of a cut message) or a file name. Git's
  output, and the other process output buildkit reads as text, is decoded
  with malformed bytes replaced (BK-SKS-4).

## 1.55.2

### Documentation — reflection is generated with `:reflectiongenerator` (build_tom reflbin2)

- `buildkit help runner` says that `:runner` runs build_runner for the
  builders that need it and that reflection is generated with
  `:reflectiongenerator` (the shared `reflectiongenerator` binary), which the
  workspace pipelines `build`, `buildupdate` and `setup` run.
- The user guide has a Reflection section under Nested Tool Wiring: the
  generator's options (`--check`, `--segment-only`, `--force`) go through
  `buildkit :reflectiongenerator`; README, best practices and the tools guide
  say the same.

## 1.55.1

### Fixed

- Paths, project names and file lists are printed as written (tom_build_base
  2.59.0, `consoleLiteral`, and item messages written literally by the
  runner): `__tests__`, `*` and `~` in them were read as console markdown
  and changed, in the git commands' file lists and the other commands.

## 1.55.0

### Changed — the binaries build keeps each consumer's bridges and generator lock together (binstamps2)

- **`:d4rtgen` moves a consumer's generator lock first.** In the binaries
  build, before `:d4rtgen` regenerates a consumer, its `tom_d4rt_generator`
  lock is moved to the installed generator (`dart|flutter pub upgrade
  tom_d4rt_generator`). The consumer's own freshness test then certifies the
  bridges the build writes. Before, tom_vscode_bridge locked 1.72.1, the
  build regenerated it with 1.76.0, and its BRIDGE-FRESH-01 failed. A
  consumer whose constraint does not admit the installed generator is not
  regenerated: `NOT REGENERATED` in the report, retried on the next run.
- **The build commits what it wrote.** The version stamps, the moved locks
  and the regenerated `*.b.dart` bridges are committed by path, one commit
  per repository of the workspace. A file of those kinds that had changes
  before the run is held (`HELD`), never committed; a failing commit is
  `COMMIT FAILED`.

## 1.54.0

### Changed

- **`--force` reaches the nested generators** (tom_build_base 2.58.0).
  `buildkit --force :d4rtgen` runs the step even when its inputs are
  unchanged, and the generator rewrites every generated file. Without
  `--force`, d4rtgen (tom_d4rt_generator 1.77.0) leaves a file alone when its
  code is unchanged. A binaries build after a generator release no longer
  leaves stamp-only bridge changes in the consumers (build_tom binstamps1).

## 1.53.0

### Added — project ids that are quest keys

- **`:projects --check-ids` reports a project id that is also a quest key**
  (`quest-key`): the `key:` of a quest record `_ai/quests/<quest>/quest.yaml`
  or of a retired quest's descriptor in `_ai/quest_repos/`, read from the
  `_ai` folder at or above the root. Project ids and quest keys are one
  namespace: a test id names either a project or a quest's issue (build_tom
  `issues_in_quests.md` § 4.4). BK-PRJ-12.

## 1.52.0

### Added

- **`:tom-resource-export` and `:tom-resource-import`:** a package's texts
  handed to translation tools as XLIFF 2.0 and taken back. The export writes
  `<package>_<language>.xlf` per target language into the folder it is given
  (default `build/translations`). Every text is a unit whose id is its key,
  with notes on the element type suffix and the reference text's
  parameters. Markers become inline codes: parameters, context values,
  imports and scripts `<ph/>`, `%{if}` / `%{for}` a `<pc>` around their
  block with `%{elseif}` / `%{else}` `<ph/>` inside, the markers kept in
  `<originalData>`. A count text is one unit per plural form the language
  needs, and existing translations are the targets. Key directives and
  references are not exported. The import puts each code's marker back,
  writes `lib/resources/<package>_<language>.json` and refuses the file,
  naming every unit, when a code is missing, added, doubled or moved out of
  its block, an `<sc/>` lacks its `<ec/>`, or a count lacks a needed form;
  then it runs the resource check of `:tom-resources`. The languages come
  from a package's `tom-resource-translation:` section (`reference`,
  `languages`, `dir`), else `tom-resources:`, else its language files.
  BK-TOMXL-1..51.

### Changed of 1.52.0

- Requires `tom_build_base` 2.57.0, which hands a command its own
  positional arguments (`:tom-resource-import <file>`).

## 1.51.0

- **`:tom-resources` and Tom Core's key directives and deferred references**
  (`tom_core_kernel` 1.13.0, now required). A key directive
  (`"<name>@<path>@<stem>": "..."`) is resolved at build time like the other
  structural values and is gone from the shipped file; an unknown mode or a
  missing source fails the assembly. A deferred reference
  (`"@ref:.salutation.${gender}, .salutation.other"`) is shipped as written;
  its literal alternatives must exist. The check warns
  `deferred_without_fallback` for one whose last alternative is built from
  markers, and a deferred reference's marker the code never passes is a
  warning, not an error (it only leaves that alternative out); it gets no
  `parameter_unused` warnings, since the texts it reads carry them.
  BK-TOMRES-41..43.

## 1.50.0

- **Quest records.** The git and workspace commands take a quest clone's
  expected branch from its quest records (tom_build_base 2.56.0):
  `expectedFrom` and the off-branch summaries name `_ai/quest_repos/`
  instead of `_ai/quests.yaml`.

## 1.49.0

- **`:tom-resources`** checks a Tom widget against the key list of its element
  kind when `tom_flutter_ui`'s data file has one (`wrappersBySuffix`) and the
  last segment of the `tomId` ends in its suffix: a
  `TomTextField(tomId: 'querySearchField')` requires its `hint` and reads no
  `label`, so `required_key_missing` no longer asks a search box for a label,
  and a label in its element is `key_not_read`. BK-TOMRES-40.

## 1.48.0

- **`:projects --check-ids`** checks the listed projects' identity (with
  `--all`: every project of the tree): each project without a `project_id`,
  each `project_id` breaking `^[A-Z][A-Z0-9]{1,7}$` (with the reason), each
  id and each name used by more than one project (with every path), each
  custom nature breaking `^[a-z][a-z0-9-]*$` or taking a detected nature's
  name. Exit 1 on findings; `--json` gives them as a list. The check to run
  after adding a project; unique means among the projects of one workspace
  folder.
- **`:projects --natures`** prints every nature in use, detected and custom,
  with its project count (`--json`: `natures: [{name, count, custom}]`).
- On tom_build_base 2.55.0: the listing carries `idFromBuildkit` and
  `customNatures` (`buildkit.yaml`'s `natures:`, also at the end of
  `natures`), and `--nature=<name>` selects projects by detected or custom
  nature in every command. The listing's `formatVersion` stays 1.
  BK-PRJ-7..11.

## 1.47.0

- On tom_build_base 2.54.0: no walk enters a folder with `@` in its name, a
  feature worktree beside its main clone (`<main clone folder>@<branch>`):
  the project traversal, git mode, `:projects`, the pipelines' nested
  workspaces, and `:skill-build-binaries`' release set (BK-BIN-13). A run
  started inside such a folder works on it as usual. A folder of yours with
  `@` in its name is no longer seen.

## 1.46.0

- **Raw texts** (`@raw:…`, tom_core_kernel 1.11.0) are shipped as written and
  never parsed by the resource check. A translation or override that is raw
  where its reference text is not, or the reverse, is a warning
  (`raw_mismatch`): one of them would be rendered and the other shown as
  written.
- `tom_core_kernel` constraint `^1.11.0`.

## 1.45.1

- `:tom-resources` places a package mounted below another package's scope (a
  component and the core it carries, `scope: editor.core`) in the
  authorization file as it does in the texts: the outer package's block is no
  longer read back with the inner one's, which made the inner mount collide
  with itself.

## 1.45.0

- `:tom-resources` no longer crashes on a named hierarchy (`@ref:key@tom_default`,
  `@{key@tom_default}`): an assembly holds only its mounts, so a reference into one
  fails as a missing target, and the resource check reports a text that imports
  from one as `named_hierarchy` (a warning: the application must read it at run
  time).

## 1.44.0

- `:tom-resources` assembles with Tom Core's structural resolver
  (`TomResourceHierarchy`, `tom_core_kernel` 1.9.0): each mount is a stem
  placed under its scope (the reference language below the language's own
  file), the application's overrides the last stem, and the authorization
  file is resolved the same way without a locale chain. `@ref:`, `@file:`,
  `@tree:`, the `...` spread and `@remove` are carried out at build time, so
  the shipped files hold none; a missing target or file and a cycle fail the
  command naming the language, the key and the file. Context stems are not
  assembled.
- The resource check runs after every assembly and under `--check`: texts
  that do not parse, functions neither Tom Core nor the application
  (`functions:`) registers, `!{ }` scripts without `script-evaluator: true`,
  parameters a translation or override uses that the package's reference
  text does not (the code never passes them), and the keys of Tom widgets
  built with a literal `tomId` against `tom_flutter_ui`'s text-key
  catalogues (`lib/resources/tom_flutter_ui_text_keys.json`): a required key
  missing is an error, a text no widget with that id reads a warning
  (widgets sharing an id read their keys together). An error fails the
  command and nothing is written.
- New `tom-resources:` keys `functions` and `script-evaluator`.
- `tom_core_kernel` constraint `^1.9.0`.

## 1.43.0

- `:textresources` is now `:tom-resources`, and its `buildkit.yaml` section
  `text-resources:` is now `tom-resources:` (no alias). The command assembles
  every resource file of an application, not only its texts.
- `:tom-resources` also writes the application's authorization file,
  `assets/resources/{app}_auth.json` (`auth-output`). It holds `catalogue`,
  each mounted package's `lib/resources/<package>_auth.json` under its scope
  (with the texts' collision rules), and then `policy`, the application's
  `auth_policy.yaml` (`auth-policy`, optional) as written. Every package's
  file and the policy are read with `tom_core_kernel`'s
  `TomCatalogueAuthorization`, the parser the application uses at run time.
  An unknown grade, tag or fallback, a role without a fallback, an invalid
  pattern, or a pattern that matches no element of the assembled catalogue
  fails with the file and the entry. `--check` covers the file. With no
  package file and no policy, no file is written.
- New dependency: `tom_core_kernel` ^1.3.0 (pure Dart).

## 1.42.0

- `:textresources`: an application's text resource files, one per language,
  assembled from the `lib/resources/<package>_<language>.json` files of the
  packages its `buildkit.yaml` `text-resources:` section mounts, each under
  its scope (a package under two scopes twice, a nested scope deeper), with
  an optional overrides file and an optional Dart source for programs that
  cannot read a file at start; missing languages are filled from the
  reference language with a warning; collisions, missing files, overrides
  for nothing and scopes Tom Core refuses fail with package, scope and entry.
  `--check` writes nothing and fails when a committed file differs. `:build`
  runs it first in every project with the section.

## 1.41.0

- `:ws-update` offers the push options of `:ws-push` where they apply:
  `--merge-branch` on a conflict (your commits pushed to
  `ws-push/<host>/<yymmdd-hhmm>`, the branch then put on `origin/<branch>`
  with `git reset --keep`, uncommitted files kept), `--push-current` off its
  branch (the branch it is on brought up to its origin and pushed; nothing
  committed, `repos.yaml` unchanged), `--include-unknown` on the warning
  `ws-unknown-seen`, now one per clone (the clone merged from its own origin
  for the run; nothing pushed). A failing push is `ws-push-rejected`.
  Nothing else of the run pushes.
- The local commit count of a `:ws-update` conflict is counted, no longer
  the first ten of the log.

## 1.40.2

- Takes tom_build_base 2.53.0: a standalone `nested_tools:` entry is wired as
  its key (`d4rtgen: {binary: /opt/x/d4rtgen}` is `:d4rtgen`). The binary
  fingerprint tests name their fake generator by path.

## 1.40.1

- Takes tom_build_base 2.52.0: a `repos.yaml` with keys the reader does not
  know (a newer format's, or your own) or a newer `version:` is read instead
  of refused; `wssetup` (and `buildkit :wssetup`) names each in its report
  as a `note` line, never a failure.

## 1.40.0

- Help of the workspace and skill commands: `buildkit help ws` (the
  repository set, the three `:ws-*` commands, synchronizing a quiet workspace
  machine by machine), `buildkit help ws-options` (every option that resolves
  a problem, with the messages and commands that offer it, read off the
  message definitions), `buildkit help skill-json`; every message code has its
  topic. The user guide's sections "Workspace Commands" and "Fleet Skill
  Commands", the README's command tables.
- Takes tom_build_base 2.51.0 (lock).
- The release binaries (what tom_binaries tracks in `tom/<platform>/`) are
  declared: `compiler: executables: <name>: {release: true}` in a project's
  `buildkit.yaml`, and a `binaries:` list in `buildkit_master.yaml` (any
  project's executable, bundled applications and libraries, binaries another
  tool builds, short names, per-platform limits); the set is the sum. New
  `:skill-build-binaries` (`--list` prints the set and where each entry is
  declared): the generators first, then the projects with release
  executables, built by a buildkit subprocess into `tom_binaries/tom/`
  (where the shared step records belong); a binary the run wrote there that
  is no release binary moved to the ignored `all/<platform>/`; buildkit, findproject and
  wssetup compiled beside their target and swapped in (the running file
  renamed aside to `.old`, deleted by the next run; works on Windows); the
  short names as symlinks, on Windows as a Git Bash script, a `.cmd` and a
  hard link. New `:skill-build-all-binaries`: the same over every project,
  every non-release binary left in the ignored `all/<platform>/`. New
  `:skill-push-binaries`: as `tom_push_binaries` (commit by platform, rebase
  onto the other platforms, this build wins a path both changed, never
  forced). `--json`, `-n`, `--help`.
- New `:skill-reconcile-code`, `:skill-status`, `:skill-dirty-scan`: the
  per-host work of the fleet skills `tom_reconcile_code`, `tom_fleet_status`
  (its probe) and `tom_dirty_work` (its scan), under their rules, for the
  skills to run on each host and read. `:skill-reconcile-code`: an unknown
  repository stops the run (`skill-unknown`, exit 1), unregistered merge
  drivers too (`skill-driver`), uncommitted work stops a lone run
  (`skill-decision`, exit 3; `--dirty=hold` holds it), then the code, fork
  and upstream entries deepest first and the root: cloned when missing,
  merged and pushed (a rejected push merged and retried once), forks
  fast-forward only, upstreams at their pin, a repository whose files the
  merge would overwrite held (`skill-held`); `--own-since <baseline>`
  commits the run's own files. `:skill-status` prints with `--rows` exactly
  what `status_probe.sh` prints (REPO, RUNBRANCH, OLDTREE, PROBED);
  `:skill-dirty-scan --rows` exactly what `tom_dirty_work --scan` prints,
  fingerprints included, and `--baseline <file>` what `tom_dirty_work
  --baseline` writes. Every command `--json` (the run report plus its own
  section; `buildkit help skill-json`), `-n`, `--help`.
- New `:ws-repo-cleanup`: the surplus clones of the tree (on disk under the
  root, no entry of repos.yaml, not unmanaged, no quest or tool clone, never
  anything inside `_ai`). Report only by default: per clone its origin and
  branch, uncommitted files, commits on no remote branch, branches without
  an upstream, stashes and what is inside it, with what each option would
  do. A removable clone (clean, every commit on a remote branch, no stash,
  nothing inside) is `ws-surplus`; `--apply` moves it to
  `<root>/ztmp/<yymmdd>_ws_repo_cleanup/<path>` (a free name when taken),
  `--delete` (with or without `--apply`) deletes it. Any other is
  `ws-not-removable` (`--force-remove`: moved with its work, never deleted;
  or `:ws-push --include-unknown <repo>` first); one holding an entry or
  another clone is never moved as a whole. `--skip`, `-n`, `--json`, exit
  0/1/2.
- New `:ws-update`: brings this machine up to the remotes, nothing pushed.
  The root first (fetch, merge, repos.yaml read again); missing entries
  cloned (an upstream at its pin; `ws-clone-failed`), a changed origin URL
  re-pointed, a moved entry moved when clean and pushed (`ws-move-blocked`);
  then every repository on its branch (`ws-off-branch`: `--to-branch`
  commits, switches and merges the current branch in, `--set-branch`; `ws-detached`: `--rescue-detached`), fetched and merged
  with `origin/<branch>`: forks fast-forward only (`ws-fork-diverged`,
  `--merge-fork`), upstreams to their pin (`ws-upstream-dirty`),
  `tom_binaries` with the remote winning. Uncommitted files the merge would
  overwrite hold the repository (`ws-held`: `--commit-first`,
  `--stash-merge`, `--skip`); a conflict is aborted (`ws-conflict`:
  `--ours`, `--theirs`, `--leave-conflict`, `--skip`). Writes the ignore
  blocks as wssetup does, reports unknown clones (`ws-unknown-seen`);
  refuses for `ws-driver`, `ws-in-progress`, `ws-manifest`; `-n`, `--json`,
  exit 0/1/2.
- `:ws-push` compares and reports the origin URL as configured, not as an
  `insteadOf` rule rewrites it.

- New `:ws-push [-m <message>]`: everything this machine has, committed,
  merged and pushed in every repository of the tree (`repos.yaml`, `_ai`
  included; `_ai` and the leaves first, the root last; status and fetch
  eight at a time). Refuses before anything changes for an active Tom AI
  window (`ws-active`), a secret or a file over 50 MB that would be committed
  (`ws-secret`, `ws-large`), an unregistered merge driver (`ws-driver`), a
  repository mid-merge (`ws-in-progress`), no or an invalid repos.yaml
  (`ws-manifest`). Per repository: a detached HEAD put back on its branch
  when nothing is lost (`ws-detached`, `--rescue-detached`), off its branch
  `ws-off-branch` (`--push-current`, `--to-branch`, `--set-branch`), one
  commit with the run's message, fetch, merge `origin/<branch>`, push; a
  conflict is aborted (`ws-conflict`: `--merge-branch`, `--ours`,
  `--theirs`, `--leave-conflict`, `--skip`), a rejected push merged once
  more and retried once (`ws-push-rejected`); never a force push.
  `tom_binaries` only with local commits (`ws-binaries`,
  `--commit-binaries`), unknown clones skipped (`ws-unknown`,
  `--include-unknown`), `ws-rescue-open`, `ws-upstream-dirty`,
  `ws-fetch-failed`. Every message with its options, explanations and the
  command line to repeat (the run report of tom_build_base), a help topic
  per code, `-n`, `--json`; exit 0 only when nothing is uncommitted and
  `origin/<branch>` holds `HEAD` everywhere. Takes tom_build_base 2.50.0
  (the command's help shows the steps and the exit codes).

- Takes tom_build_base 2.49.0 (run reports and their messages).
- `:gitcommit` stages only what you name: `--only <paths>` stages and
  commits exactly those paths (untracked ones included, a path of another
  repository ignored there), `--all` stages every change first; without
  either nothing is staged and what is already staged is committed (it ran
  `git add -A` whenever there were changes). `--push` pushes as `:gitpush`
  and fails the repository when the push does.
- New `:gitpush` (`gp`): pushes the checked-out branch of each repository
  to origin, setting its upstream when it has none; never forced; a rejected
  push is reported, a detached HEAD is not pushed.
- `:gitstatus` reports each repository against `origin/<expected branch>`
  (the entry's branch from repos.yaml, a quest clone's from
  `_ai/quests.yaml`, else the branch checked out): ahead, behind, changes,
  a detached HEAD, off its branch, and the upstreams of the set with their
  pin (off its pin). Findings are messages with a help topic each
  (`git-detached`, `git-off-branch`, `git-off-pin`,
  `git-no-remote-branch`). `--json`: one document (the run report and
  `repositories`). It walks the repositories itself, so `-w` covers the
  nested workspaces in one run; eight repositories are fetched at a time.

- Takes tom_build_base 2.48.0: git mode runs on the combined repository set
  of `repos.yaml` (the root, the code, fork, ai and binaries entries and the
  quest clones; upstreams, unmanaged and tool-owned clones skipped; build skip
  markers no longer hide a repository; `-w` runs each repository once), and
  project mode skips every `kind: upstream` path.
- `wssetup` reads `repos.yaml` with tom_build_base's reader (`ReposManifest`,
  `findReposRoot`, `reposHostId`), its own copy removed; `--manifest` reaches
  it also where the parser takes it as the git traversal option
  (BK-WSS-11).

## 1.39.1

### Fixed — `:versioner` on Windows with Flutter's `dart.bat`

- `dart --version` (the Dart SDK version the versioner stamps and the
  fingerprints hold) and the versioner's `dart format` now run in a shell on
  Windows. The `dart` Flutter puts on the PATH there is `flutter\bin\dart.bat`,
  which a compiled buildkit.exe could not start without one, so every
  `:versioner` failed with "cannot read the Dart SDK version" and the build
  cache keys read `dart ?`.

## 1.39.0

### Added — skipping what another host built (fingerprint records in the binaries layer)

- In a workspace whose `buildkit_master.yaml` names the binaries layer
  (`required-environment: binaryPath: $TOM_BINARY_PATH`), every step's
  recorded state is also written to `$TOM_BINARY_PATH/.buildkit/steps/`
  (`:versioner`, the generators: the same for every platform) or
  `$TOM_BINARY_PATH/<platform>/.buildkit/steps/` (`:compiler`), one
  `<project>.json` each, which `tom_push_binaries` commits with the binaries. Another host or clone that
  pulled the code and the binaries skips a step whose inputs are the same
  (`up to date (fingerprint)`): a second `build_binaries` over unchanged code
  compiles nothing, runs no generator and writes no new build number. The
  project's own `.dart_tool/buildkit/steps.json` stays the fast path. Without
  `TOM_BINARY_PATH`, and for a project under `.dart_tool` or `ztmp`, only
  `steps.json` is used.
- The generators buildkit runs as nested tools (`:d4rtgen`,
  `:reflectiongenerator`, `:reflector`) are incremental steps: a project with
  the generator's section (for `:reflectiongenerator` also a `build.yaml`)
  whose inputs did not change is skipped without starting the generator. The
  generator's `--version` is part of its configuration. Takes tom_build_base
  2.47.0 (`ToolRunner(wiredExecutorWrapper:)`).
- `:versioner` and the generators are recorded once more with the project as
  the run leaves it: a generator that rewrites files after `:versioner` no
  longer makes the next run stamp a new build number.

### Changed of 1.39.0

- `:compiler`'s fingerprint no longer holds `TOM_BINARY_PATH` (a host's
  path); its binaries are kept relative to it instead, so a record names
  them where the binaries are on the host that reads it.

## 1.38.0

### Fixed — `-w` runs the sub-workspaces with this buildkit; owned clones are left out

- Takes tom_build_base 2.46.0: `buildkit -w` (and a delegated pipeline)
  starts each sub-workspace's run with the running buildkit itself, not
  `buildkit` looked up on the PATH: called by its full path with none on
  the PATH it no longer fails (`could not start buildkit`), and every
  sub-workspace runs the same version.
- A folder holding `tom_skip.yaml` is left out even when it holds a
  `buildkit_master.yaml`: the build tools' workspace clone (tom_test_support
  0.8.2 writes the file into it) is no longer walked by `-w`.

## 1.37.0

### Changed — the guidelines folder is `_agent_guidelines`

- `:doccheck`'s `guidelines-index` reads the package's `_agent_guidelines/`,
  else the old `_copilot_guidelines/` (`guidelinesFolderOf()`); the gap names
  the folder found (`_agent_guidelines/ has no index.md`).
- Doc comments name the guideline files under `_agent_guidelines/`.

## 1.36.0

### Fixed — `-w` reaches the sub-workspaces with a direct command

- Takes tom_build_base 2.45.0: `buildkit -w :pubget` (and every other
  direct command) runs in each sub-workspace below the scan root (a folder
  with its own `buildkit_master.yaml`) after the current workspace, with the
  same arguments; `buildkit -w -l :pubget` lists their projects too. Before,
  `-w` only affected pipelines.
- The `-w` help text and the guide's Sub-Workspace Handling section say
  so; the guide's example no longer passes `-R`, which keeps the
  sub-workspaces out.

## 1.35.0

### Added — C built by Ceedling

- Takes tom_build_base 2.44.0: a Ceedling `project.yml` beside C sources
  makes a C project.
- `:build` runs `ceedling release` when the project.yml configures a
  `:release_build:` (else nothing), `:test` `ceedling test:all`, `:clean`
  `ceedling clobber`.

## 1.34.0

### Added — C and C++ built with Meson or Bazel

- Takes tom_build_base 2.43.0: a `meson.build` that declares the project or
  a Bazel workspace file beside C / C++ sources makes a C / C++ project.
- `:build`, `:test` and `:clean` for them: Meson `meson setup --reconfigure
  build && meson compile -C build`, `meson test -C build`, delete `build/`;
  Bazel `bazel build //...`, `bazel test //...`, `bazel clean`.

## 1.33.0

### Added — Scala projects

On tom_build_base 2.42.0 (`ScalaFolder`): `:build`, `:test` and `:clean` of
a Scala project run `sbt -batch compile` / `test` / `clean`. `:bumpversion`
bumps `build.sbt`'s `version :=`, and `:projects` lists Scala projects.

## 1.32.0

### Added — `wssetup`, and `buildkit :wssetup`

A standalone tool on tom_build_base that sets up the directory tree after a
checkout from the root's `repos.yaml`: at the root every repository of the
tree, in a workspace folder (or `--folder`) the ones below it. It clones only
what is missing (on the entry's branch, an upstream at its pin, for this host
or with `--only`), compares what is there (origin, branch, pin) without
changing it, and writes each parent's generated ignore block as `tom_repos
--apply` does (`--check` reports it; `-n` lists the plan). It needs no `.tom`,
no `_ai`, no extension configuration and no build environment; the AI state
and the links stay the fleet skill's. Before the cutover (root `.gitmodules`)
submodule entries are left to git and no block is written. `buildkit
:wssetup` runs the same with the same options; buildkit's traversal never
reads `repos.yaml` (BK-WSS-1..10). Compiled with buildkit and findproject.

## 1.31.0

### Changed — git mode on tom_build_base 2.41.0

- Git mode (`-i` / `-o`) skips what project mode skips: `ztmp`, `_ai` and the
  other always-skipped folders, folders with `tom_skip.yaml` /
  `buildkit_skip.yaml` and nested workspaces; `--no-skip` lists the marked
  ones. A `:gitcommit -i` no longer commits in scratch copies under `ztmp/` or
  in the `_ai` mount.
- `--modules` / `--skip-modules` select repositories by whole path segments
  or by repository ID (the folder holding its `tom_repository.yaml`), so
  independent clones are selected like submodule checkouts; `tom_basics` no
  longer selects `tom_basics_console`.
- Repositories at the same depth run in path order.

### Fixed

- `:status -i` / `-o` were refused ("This command does not support git
  traversal"): the command now declares git traversal and reports every
  repository git mode walks, with its skips; `--no-skip` lists the marked
  ones (BK-STAT-1).

## 1.30.13

### Fixed — `:compiler` from the workspace root with `-p`

A project selected with `-p` from the workspace root has a relative path.
`:compiler` changes into the project before compiling, and the build cache's
input hash (1.30.0) resolved that relative path against the project itself:
`git ls-files` started in a folder that is not there, and every compile failed
with `ProcessException: No such file or directory` (13 projects in a
`buildkit :compiler` over the tree on mbp). The compiler works with the
absolute project path (BK-CACHE-7).

## 1.30.12

### Fixed — `:projects` lists without the build environment

Since tom_build_base 2.39.0 the `required-environment` check runs before
every command, and it refused `:projects` in the VS Code extension, which runs
it from a process without `TOM_BINARY_PATH` or dart on its PATH (the extension
fell back to its JavaScript port). `:projects` declares `needsEnvironment:
false` (tom_build_base 2.39.3), so a listing is never stopped by a missing
build tool (BK-PRJ-6).

## 1.30.11

### Fixed — `:pubget` and a git dependency on a moving branch

A library's `pubspec.lock` is not tracked, so `pub get` keeps a git dependency
at the commit the host resolved first; when the branch has moved on and another
dependency needs the new commit's dependencies, `pub get` fails on version
solving (seen on legiondary01 with app_webwork's appflowy_editor fork).
`:pubget` / `:pubgetall` now retry once with `pub upgrade <the lock's git
packages>` and say so. A tracked (application) lock is not upgraded.

## 1.30.10

### Changed — on tom_build_base 2.39.1

- `required-environment:` of `buildkit_master.yaml` is checked before every
  command: an error stops the run and says how to fix it (the setup
  instructions and `buildkit setup`); `buildkit doctor` reports warnings too.
- A project's `recursive: false` keeps buildkit's walks out of its subfolders.
- `:define` / `:macro` keep `buildkit_master.yaml`'s comments.

### Fixed — where pipelines live

The help footer said pipelines may be in a project's `buildkit.yaml` under
`buildkit.pipelines`; they are read from `buildkit_master.yaml`'s top-level
`pipelines:` only. The user guide's "Configuration Hierarchy" says the same.

## 1.30.9

### Changed — `:apireference` takes each module's guide from the index

A module's guide is the file the index's Quick Navigation links beside the
module's summary (the guideline's "Module Guide" column), else, as before,
`doc/<module>.md` or `doc/<module>/<module>.md`. A guide the index links that
is not there is a missing input. Packages whose guides are named otherwise
(`doc/aws_secrets.md` for the module `aws`) now get them into Part III.

## 1.30.8

### Fixed — a binary's record names its project by its workspace path

`<binary>.buildkit.json` named the project by the run's context name, which is
`.` for the project a run starts in. It now holds the project's path from the
workspace root (e.g. `tom_ai/devops/tom_test_kit`).

## 1.30.7

### Added — `:compiler` records the binaries it writes

`:compiler` reads the outputs of its `dart compile ... -o <path>` commands and
writes a record beside each binary outside the project, `<binary>.buildkit.json`
(format `buildkit-output`: project, buildkit version, the step's fingerprint,
time, size, sha256), and keeps the outputs with the step's entry in
`.dart_tool/buildkit/steps.json`. A project whose inputs did not change is
compiled again when one of its binaries is missing, has no record, is recorded
by another build, or was replaced after its record was written. Before, a
deleted or overwritten binary left the project 'up to date' until `--force`.

## 1.30.6

### Fixed — `:versioner` no longer stamps an empty Dart SDK version

Without a readable `dart --version` (no `dart` on PATH, e.g. a host reached
over SSH), `:versioner` wrote `dartSdkVersion = ''` and reported "version file
generated"; the merge driver then carried that file across the fleet. The run
now fails for that project, naming `dart --version` and PATH, and writes
nothing; an existing version file stays as it was.

## 1.30.5

### Fixed — `buildkit help <command>` for a wired nested command

On tom_build_base 2.38.1: `buildkit help <nested command>` prints the help
of a wired nested command, taken from its nested tool, instead of
`Unknown help topic`.

## 1.30.4

### Fixed — `buildkit help <command>` prints the command's help

On tom_build_base 2.38.0: `buildkit help <command>` (also `help :<command>`, an
alias or an unambiguous prefix) prints the same help as
`buildkit :<command> --help` instead of `Unknown help topic`.

## 1.30.3

### Changed — no escape codes in piped output

On tom_build_base 2.37.0: buildkit and findproject style their output only on a
terminal. Piped or redirected output, and any output under `NO_COLOR`, is plain
text with the markdown markers removed (`buildkit --help | cat -v` shows no
escape code); `FORCE_COLOR=1` styles a pipe.

## 1.30.2

### Changed — a one-value option given twice is refused

On tom_build_base 2.36.0: `buildkit -s a -s b` (and any other option that takes
one value, given twice) stops with an error naming the option and both values,
instead of keeping the last value without a word. Several scan roots are
written once, comma-separated: `buildkit -s a,b`.

## 1.30.1

### Fixed — `navigation: exclude` on Windows

On tom_build_base 2.35.2: buildkit on Windows walked the projects
`buildkit_master.yaml` excludes (43 in the workspace, the forks under
`xternal/` among them), because the path filters compared Windows paths with
`/` patterns. The Windows dry run of `:versioner` now walks the same 180
projects as macOS.

## 1.30.0

### Added — the build cache of `:compiler`

`:compiler` keeps each binary it compiles in `~/.tom/cache/buildkit/`
(`TOM_BUILDKIT_CACHE_DIR`), keyed by the project's inputs (files, lock, path
dependencies), the Dart SDK version, the target platform and the compile
commands without their output paths, and copies it from there instead of
compiling when the same compile comes again. Only pipelines of `dart compile
... -o` and `mkdir` commands are cached. The entries used longest ago are
evicted past 2048 MB (`TOM_BUILDKIT_CACHE_MAX_MB`); `--no-cache` compiles and
stores nothing. BK-CACHE-1..6.

## 1.29.0

### Added — skipping a project whose inputs did not change

`:compiler`, `:versioner` and `:runner` (`--command=build`) skip a project
whose inputs are unchanged since the step last succeeded there, and report it
as up to date. The inputs: the project's files as git lists them (tracked and
untracked, not ignored), `pubspec.lock` and `pubspec_overrides.yaml`, the files
of its path dependencies, the step's options, `buildkit_master.yaml`, the
buildkit and Dart SDK versions (`:compiler` also its platform and
`TOM_BINARY_PATH`). The hash taken after the last successful run is kept per
step in `<project>/.dart_tool/buildkit/steps.json`; a failed run removes it.
`--force` runs every project anyway. Every other command runs as before.
BK-INC-1..8.

### Changed of 1.29.0

- `:versioner` no longer writes a new build number when its project did not
  change; VER_BLD01 now forces its second run.
- The Dart SDK version is read by one helper for `:versioner` and the
  incremental steps.

## 1.28.0

### Changed — `:pubget` and `:pubupdate` run their projects at once

On tom_build_base 2.34.2: `:pubget`, `:pubgetall`, `:pubupdate` and
`:pubupdateall` are parallel commands; up to `--jobs` projects run at once
(default the CPU count, at most 8; `--jobs 1` one after another), each
project's pub output printed in one piece when it is done (no longer
streamed). Measured on the workspace (180 projects, mbp): `:pubgetall`
1m 44s -> 23 s. BK-PUBJ-1, BK-PUBJ-2.

### Added — the time per step in the run summary

Every run's summary has a Timing section (tom_build_base 2.33.0): per
command the projects, their time and the slowest; the total. Pipelines
print each step's time (a multi-line stdin command by its first line; no
timing on a dry run, tom_build_base 2.34.2).

### Changed — `:versioner` reads `dart --version` once per run

The Dart SDK version written into each `version.versioner.dart` is read once
per run instead of once per project.

## 1.27.0

### Added — `:bumpversion --changelog` drafts the CHANGELOG entry

With `--changelog`, each bumped project gets a draft `## <new version>`
section at the top of its CHANGELOG.md (created when missing): the subjects
of the commits that touched the project folder since its version last
changed (the newest commit whose version file states another version than
its parent's, or adds it), newest first, without merges, plus a line when
the folder has uncommitted changes; a comment names where it was drawn from.
A section of the new version that exists is kept and nothing is added.
`--dry-run` prints the draft. BK-CLOG-1..6; user guide, bumpversion.

## 1.26.0

### Added — `:docsite`, the API docs of the selected packages in one site

`buildkit -s tom_ai/basics :apidoc :docsite` copies each selected
package's dartdoc output (`build/api_doc`, `--api-doc`) into one gitignored
folder (`build/doc_site` under the workspace root, `--output`), renders its
README beside it, and writes an index page: every package with API docs,
sorted, with version and description from its pubspec and links to its API
docs and README; packages without API docs are named below. Built once the
traversal is over (tom_build_base's `afterTraversal`), replacing the folder
whole. Served locally (`dart pub global run dhttpd --path build/doc_site`).
New dependency: `markdown` (README rendering). BK-DOCSITE-1..5; user
guide, Docsite Command.

### Changed — the output-folder rule names its base

`refuseGeneratedOutput` says "inside the workspace root" for a folder
relative to it (`:docsite`), "inside the package" for the others.

## 1.25.0

### Added — `:doccheck`, the documents each package lacks

`buildkit -s tom_ai/basics :doccheck` reports per package what the workspace
guidelines ask for and is missing: README.md, its attribution blockquote,
its required sections (default Features, Installation, Quick start,
Documentation — the ones component_module_readme_example.md and
documentation_guidelines.md share), CHANGELOG.md, an example, user docs in
doc/, and an index in a `_agent_guidelines/` folder. `--strict` exits 1 on
a gap. The checks and sections come from `doccheck:` in buildkit_master.yaml;
a package opts out in its buildkit.yaml, always with a reason (`skip:`,
`exclude: {check: reason}`, its own `readme-sections:`); an opt-out without a
reason or with an unknown check is a configuration error. BK-DOCCHK-1..8;
user guide, Doccheck Command.

## 1.24.1

### Fixed — a hung md2pdf no longer stops `:apireference` for good

tom_md2pdf can hang on a document it cannot lay out (tom_core_kernel's
logging and reflection summaries). `:apireference` stops md2pdf after
`--timeout` seconds (default 600) and fails the package with a message;
the other packages go on. BK-APIREF-9.

## 1.24.0

### Added — `:apireference`, a package's combined API reference PDF

`buildkit -p <package> :apireference` collects the package's summary index,
module summaries (alphabetically) and module guides
(`doc/<module>.md` or `doc/<module>/<module>.md`), assembles them in the order
`api_reference_creation.md` gives — Part I index, Part II module references,
Part III guides, headings nested, link columns removed, links as text — and
renders the PDF with tom_md2pdf (`md2pdf` from the binaries layer, or
`--md2pdf`), both into the gitignored `build/api_reference/`; never `doc/`.
Missing inputs (no index, no module summary, a summary the index links to)
are named and fail the package; modules without a guide are listed; a
package without `doc/api/` is NOT DOCUMENTED and skipped. BK-APIREF-1..8;
user guide, Apireference Command.

### Changed — one rule for generated output folders

`:apidoc` and `:apireference` share `refuseGeneratedOutput` (inside the
package, never in `doc/`) and the note when git would track the output.

## 1.23.0

### Added — `:apisummary`, where an API summary is out of date

`buildkit -p <package> :apisummary` reads the package's public API with the
analyzer's parser (what the `lib/*.dart` entry points export, `show` / `hide`
applied, top-level constants included — tom_build_base 2.32.0) and compares it
with its hand-authored `doc/api/api_summary_*.md` in both directions: public
API no summary names (a member is looked for in its type's section, a
supertype's, or the extended type's), and names a summary presents as API —
a `### Name` heading, a member-table cell, a `Type.member` code span — that
the package no longer declares. It writes nothing. `--strict` exits 1 on a
finding; a package without a summary is NOT MEASURED and skipped.
BK-APISUM-1..8; user guide, Apisummary Command; api_summary_creation.md.

### Changed — `:apidoc` writes into `build/api_doc`

The default output is now `build/api_doc`, the workspace's place for
generated API reference (`_bin/check_doc_runner_output.py`), instead of
`build/api`.

### Changed — the exported-symbol listing is shared

`exportedSymbolsOf` / `exportedTopLevelOf` (lib/src/unreferenced) list a
package's public API for both the unreferenced-export audit and
`:apisummary`; the audit's findings are unchanged.

## 1.22.0

### Added — `:apidoc`, dartdoc API documentation per package

`buildkit -s tom_ai/basics :apidoc` runs `dart doc` in every Dart package of
the traversal and writes into `build/api` (`--output <dir>`, relative to the
package; never inside `doc/`, which holds hand-authored documents only). Per
package it prints dartdoc's warning and error lines and one result line:
libraries, warnings (unresolved doc references counted apart), and how many
public elements of `index.json` have no doc comment. A non-zero exit, dartdoc
errors or no public library fail the package; an unresolved package
(`.dart_tool/package_config.json` missing) is refused before dartdoc runs; a
package without a `lib/` library is skipped. Usable as a pipeline step
(`buildkit :apidoc`). BK-APIDOC-1..9; user guide, Apidoc Command.

### Fixed — the user guide's pipeline examples

The examples wrote pipeline steps as bare command names (`- versioner`) and a
`dcli` step, which the pipeline loader refuses; they now read
`buildkit :versioner` and `shell dcli ...`, and the text names the step kinds.

## 1.21.0

### Fixed — `--list` runs nothing (tom_build_base 2.29.0)

`buildkit --list :pubgetall` ran `pub get` in every project. On tom_build_base
2.29.0, `--list` runs nothing: alone it lists the commands and pipelines, with
a command the projects it would run on, with a pipeline its steps. The nine
executors that already had a read-only list mode keep it and declare it
(`handlesListMode`): versioner, compiler, cleanup, runner, dependencies,
unreferenced, bumpversion, bumppubspec and the build / test / clean actions;
every other command is named per project and not run. The `--list` help text
and the user guide say so.

## 1.20.0

### Changed — `-X-` is refused (tom_build_base 2.28.0)

The user guide described `-X-` (`-s-`, `-v-`, `-n-`) as taking an option away
from one command of a multi-command run. That never existed: the commands of a
run share one traversal, and `buildkit :versioner -s-` read `-s-` as
`--scan -`. On tom_build_base 2.28.0, `-X-` and `--name-` are refused with an
error before anything runs. The guide's "Options in Multi-Command Runs" section
says what holds: the options of a run apply to all of its commands, wherever
they stand, also after a pipeline name. BKT_OPT01 tests the refusal; BKT_DRY01
(an option after a pipeline name, bug #15) runs again instead of being
skipped.

## 1.19.0

### Added — `:projects`: the projects buildkit works on

- `buildkit :projects` lists every project a project command would visit
  (the same traversal, `buildkit_master.yaml` navigation defaults, `-p`, `-r`,
  `--exclude-projects`, `--group`) with id, name, path and natures;
  `--json` prints one JSON document (`formatVersion` 1) for callers outside
  Dart. The VS Code extension lists projects with it instead of the retired
  generated workspace manifest (tom_build_base ^2.27.0, `listProjectsFor`).
  `--all` lists every project of the tree, past the `navigation:` excludes.
  Alias `proj`. BK-PRJ-1..5.
- The primary nature of `:build` / `:test` / `:clean` is tom_build_base's
  `primaryProjectNature` (the same order as before).

## 1.18.0

### Changed — dcli is `tom_dcli`

`tom_dcli` ^10.4.7+tom.1 in place of `dcli`: the Tom Framework's fork of dcli
10.4.7, which reads INI files with its own `IniConfig` instead of the LGPL-3.0
`ini` package that the `buildkit` binary compiled in.

## 1.17.0

### Changed — the build number lives in `version.versioner.dart`

- `:versioner` reads the build number from the project's existing versioner
  file and writes it plus one (1 when there is none). It no longer reads or
  writes `tom_build_state.json`, which is retired. A versioner file without a
  `buildNumber` is an error that names the file. VBN-1..5.
- `:bumpversion` no longer resets the build number: it only grows, so the
  fleet's merge driver can tell the newer build by it alone.

## 1.16.0

### Added — `:build`, `:test`, `:clean` for every SOM runtime language

- New commands run one step in every selected project with its language's
  own tool, by its nature (tom_build_base ^2.26.1): Dart / Flutter, TypeScript,
  JavaScript, Python, Java (Maven, Gradle), Go, Rust, C / C++ (make, CMake). A
  `build:` / `test:` / `clean:` entry in the project's `buildkit.yaml` replaces
  the default (a command, a list, or `false`); `--list` / `--dry-run` show the
  command. Proven on the 18 SOM runtime packages (build, test, clean all
  green). BK-ACT-1..7.
- `:bumpversion` bumps the version file of every language project
  (`package.json`, `pyproject.toml`, `Cargo.toml`, `pom.xml` besides
  `pubspec.yaml`); Go and C / C++ have none and are skipped.
- `:clean` is no longer an alias of `:cleanup` (which keeps `cl`).

## 1.15.1

### Changed — the project identity comes from `buildkit.yaml`

buildkit takes tom_build_base ^2.25.0. `--project <id or name>` and
`findproject` match the `project_id` and `name` at the top of the project's
`buildkit.yaml` (the resolver read a `project-id` key no file used);
`tom_project.yaml` is not read any more. BK-RES-1..4.

## 1.15.0

### Added — `--group`

buildkit takes tom_build_base ^2.24.0: `--group <name>` selects the projects of
a group, where every git repository and every `buildkit_group.yaml` directory is
a group (user guide, "Group Selection"). The hand-kept group lists of
`tom_workspace.yaml` are not read.

## 1.14.1

### Changed — the workspace root is the nearest `buildkit_master.yaml`

buildkit takes tom_build_base ^2.23.0, where `buildkit_master.yaml` is the one
workspace marker (`tom.code-workspace` no longer counts). Each lookup
(`pubgetall`, the compiler's placeholders, project search, runner, versioner)
uses `findWorkspaceRootOrNull` and falls back to its start directory outside a
workspace, as before. The `build_project` fixture's tool finds the workspace
the same way.

## 1.14.0

### Added — `:boundaries`, the context-boundary check

Runs tom_build_base's `checkContextBoundaries` (2.21.0) over the traversal: the
bounded contexts of a package, read from the `boundaries:` section of its
`buildkit.yaml`, against its imports and exports. A violation or a rotted rule
fails the project (exit 1) and names file, line and imported library; a package
without the section is NOT MEASURED, which fails when the package was asked
for by name or the command runs inside it, and is skipped by name in a wider
traversal. `--json` prints one report per project per line, written past the
console-markdown layer so the JSON stays intact; `--tests` adds `test/`.
Documented in `doc/buildkit_user_guide.md`; tests BK-BND-1..6.
`tom_build_base: ^2.21.0`.

## 1.13.4

### Changed — `:compiler` names every listed target it does not build

A compile section's `targets:` lists what it may build; a plain run builds the
current platform only (each platform is built on its own host), and
`--all-platforms` / `--targets` build more. The listed targets a run did not
build used to vanish from the trace, so `targets: [darwin-arm64, linux-x64,
linux-arm64, linux-armhf]` looked like a fan-out that never happened. With
`-v` each is now named with the reason (`Not building linux-x64: current
platform only; --all-platforms or --targets builds it`). A selected target the
host cannot build (`dart compile exe` cross-compiles to Linux only, so Windows
or macOS from another platform) is skipped by name, verbose or not, instead of
running a compile that fails. `CompilerExecutor.planTargets`,
`PlatformUtils.canBuildOn`; tests CMP_PLAN01..07.

## 1.13.3

### Fixed — `:buildsorter --include-dev` was ignored

tom_build_base 2.19.0 added `--include-dev` as a traversal option, which took
the flag before `:buildsorter`'s own option of the same name could, so
`:buildsorter --include-dev` sorted without dev dependencies. The command now
reads the traversal setting (`--exclude-dev` still wins) and no longer defines
its own option. Tests BK-SORT-1/2. `tom_build_base: ^2.19.1`.

## 1.13.2

### Changed — build order without dev dependencies (tom_build_base 2.19.0)

`tom_build_base: ^2.19.0`. buildkit's build order ignores `dev_dependencies`
by default (`--include-dev` opts in), so the two dev-only cycles in the
workspace (tom_reflection / tom_reflection_generator, tom_ast_generator /
tom_d4rt_exec) no longer make every run fall back to scan order. A remaining
cycle is reported with its members and edges only.

## 1.13.1

### Changed — `dcli` ^10.4.7

`dcli: ^10.4.7` (from ^10.0.0), the version this package is tested on. 1.13.0
had to admit 10.0.0 because `tom_d4rt_dcli` pinned `pubspec_manager ^3.2.1`,
which only dcli 10.0.0 accepts; `tom_d4rt_dcli` 1.14.0 and `tom_dcli_exec`
1.15.0 are on dcli ^10.4.7 / `pubspec_manager` ^4.1.0, so a package taking
both now resolves dcli 10.4.7.

### Tests run on the workspace clone

The integration suites run on the machine's workspace clone (tom_test_support
0.6.0 `TomWorkspaceClone`, a full clone with every submodule beside the
workspace) instead of a skeleton copy of descriptor files. The clone is
created on first use, brought to the live repositories' commits before a run
and reset after it. Test-only: the library is unchanged by it. See
`_agent_guidelines/testing.md`.

## 1.13.0

### Changed — `dcli` ^10

`dcli: ^10.0.0` (from ^8.4.2). Every `tom_d4rt_dcli` from 1.5.0 on is on
dcli ^10, so a package taking both (tom_build_cli, the `tom` binary) did not
resolve against any earlier tom_build_kit. The floor is 10.0.0 because
`tom_d4rt_dcli` still pins `pubspec_manager ^3.2.1`, which only dcli 10.0.0
accepts; on its own tom_build_kit resolves the current 10.4.x. Tested on both.

### Changed — `--project` ids come from `project_id` only

Requires `tom_build_base` 2.18.0. A bare `--project` name matches a project's
folder, its `tom_project.yaml` `project_id`, or its name; the `short-id`
fallback is gone, as in tom_build_base 2.18.0.

### Fixed — a workspace reached through a symbolic link selects its projects

An absolute `--project` path in a workspace reached through a link (on macOS
everything under `/var` is `/private/var`) was rejected as outside the
workspace, and then selected no project (tom_build_base 2.17.1 / 2.17.2).

### Tests run in a scratch copy of the workspace

The integration suites no longer touch the live workspace: each test file
works in its own copy (`test/helpers/scratch_workspace.dart`), so they run
while other sessions edit the tree. See `_agent_guidelines/testing.md`.

## 1.12.0

### Added — `:unreferenced`, the unreferenced-export audit

Every public symbol a set of packages exports from `lib/` that no other `lib/`
or `bin/` file names, configured by the `unreferenced:` section of a project's
`buildkit.yaml` (root, package prefix, exclusions, consumer repositories, and
an allowlist whose every entry carries a reason). A `@visibleForTesting` seam
passes while a test names it; a stale allowlist entry, a malformed section or
an audit that checked nothing fails the project. The engine is also a library,
`package:tom_build_kit/unreferenced_exports.dart`. It came from Webwork's
`tool/unreferenced_exports.dart`, whose allowlist is now its configuration.
Requires `tom_build_base` 2.17.0 (the seam engine's declaration scanner) and
adds `analyzer`.

## 1.11.0

### Fixed — `:versioner` reports what it did, not what it intended

The installed buildkit binary printed

    Version file generated: tom_d4rt_generator v1.37.0 build 20
    Status: SUCCESS

over a `version.versioner.dart` that still read `0.0.1-STALE`. It advanced
`tom_build_state.json` and wrote nothing else. The consequence is worse than a
stale tool: `version_stamp_test.dart` fails with the remedy "run
`buildkit -v -p . :versioner`", pointing the reader at the command that
silently does nothing — so following the instruction loops.

That message exists nowhere in current source; the binary was seven months old
and ran a code path since removed, so the repair is a rebuild. The audit that
went with it found the same CLASS of defect still live in two places, and both
are fixed here:

- A **dry run** returned success with the message `version file generated`,
  having written nothing. It now reports `dry run — no version file written`.
- A real run reported success on the strength of the write not throwing. It now
  **reads the file back** and fails if the stamp on disk does not carry the
  version just generated — so "generated" means the file says so, not that a
  write was attempted. This covers the quieter half a thrown exception does
  not: output landing somewhere other than where the caller will look, or being
  undone by the in-place formatter that runs after it.

## 1.10.0

### Added — `:compiler` and `:runner` name a missing cached package

A locked package the pub cache cannot supply is not a resolution error: the
lock is satisfiable, so `dart pub get` reports success. The failure lands later
and wearing someone else's face — from the AOT compiler as
`Bad state: Generating AOT kernel dill failed!`, which names nothing at all,
and from build_runner as `Undefined name` at every use site, which reads as an
upstream rename.

Both executors now call `pubCachePreflight` (tom_build_base 2.14.0) and stop
with a report naming the package, its expected location and the repair.

Placement is deliberate in both:

- `:compiler` checks after its early returns, so a listing, a config dump, a
  configured `skip-compile-with-buildkit` or a project with no compile sections
  pays nothing. A dry run compiles nothing and is skipped too.
- `:runner` checks after its dry-run return, which shells out to nothing.

Requires tom_build_base >= 2.14.0.

## 1.9.0

### Changed — twelve private copies of the option lookup replaced by one

Eight executors carried their own "per-command options for this command, else
global" helper (bumpversion, compiler, publisher, runner, cleanup, versioner,
dependencies, buildsorter). A sweep found four more places doing it by hand,
and two of those had the MIRROR-IMAGE defect: `bumppubspec` and `status` read
`commandArgs` ONLY, so an option written BEFORE the command was dropped.
`execute` rolled its own per-command-then-global and did not know its command's
aliases, so `buildkit :x --condition=...` was lost. `git_executors` held a
ninth copy.

All now call `CliArgs.optionsFor` (tom_build_base 2.13.0), which also MERGES
the two positions rather than choosing between them — the copies returned the
per-command map whole, so an option given globally was hidden whenever any
per-command option was present.

Requires tom_build_base >=2.13.0.

## 1.8.0

### Fixed — `:bumpversion --minor=<x>` no longer does a silent PATCH bump when the selector matches nothing (sce10)

A selector matched the traversal's project name and a path SUFFIX, and nothing
else. So `--minor=tom_d4rt_generator` — the package's own pubspec name, and the
obvious thing to type — selected nothing, the project took the default patch
bump, and nothing said so.

That is the one shape a release checklist cannot catch by eye, because nothing
disagrees: the pubspec says a version, `--versioner` stamps the same version
from it, the CHANGELOG section is written beside them. The release is
internally consistent and numbered wrong.

Two changes:

- a selector may now name a project's pubspec `name:`, as well as its
  traversal name or a suffix of its path (`.` being the project you are
  standing in);
- a selector that named NO project is printed and exits non-zero, listing the
  projects that were processed so the correction does not cost a second run to
  find the right name.

A name must match whole. `tom_d4rt` and `tom_d4rt_generator` are different
packages, and a prefix rule would bump the wrong one.

### Features

- **Guided-mode is now testable** — `GuidedMode` renders its menus,
  confirmations and text prompts through an injectable `PromptDriver` instead
  of calling `dcli` directly. `DcliPromptDriver` performs real terminal I/O by
  default; `ScriptedPromptDriver` replays a fixed list of answers so guided-flow
  logic can be unit-tested without a live TTY (`BK-GUIDE-*`). Existing callers
  are unaffected (`GuidedMode()` still defaults to the real terminal driver).

- **`ProjectGroupPicker` / `pickProjectScopes` are now testable** — the project
  scope picker used by git guided flows renders through the same injectable
  `PromptDriver` instead of calling `dcli` directly, so its scope-choice,
  multi-select and cancellation logic is covered by unit tests (`BK-PGP-*`).
  `ProjectGroupPicker({PromptDriver? driver})` and `pickProjectScopes({...,
  PromptDriver? driver})` default to the real terminal driver; existing callers
  are unaffected.

- **`:execute` command** — Run shell commands in each traversed folder with placeholder substitution.
  - Aliases: `exec`, `x`
  - Path placeholders: `${root}`, `${folder}`, `${folder.name}`, `${folder.relative}`
  - Nature existence checks: `${dart.exists}`, `${flutter.exists}`, `${git.exists}`
  - Nature attributes: `${dart.name}`, `${dart.version}`, `${git.branch}`, `${git.dirty}`
  - Ternary expressions: `${condition?(true-value):(false-value)}`
  - Condition filtering: `--condition dart.exists`

- **`--executable` / `-e` option for `:compiler`** — Filter compilation to specific executable files.
  - Comma-separated file list: `--executable buildkit.dart,compiler.dart`
  - Matches by basename or path suffix
  - Works in both buildkit `:compiler` command and standalone `compiler` tool

- **`--project` ID and name matching** — The `--project` option now matches against project IDs and names from `buildkit.yaml` and `tom_project.yaml`, not just folder names and globs.
  - Matches `short-id`/`project_id` from `tom_project.yaml`
  - Matches `id` and `name` from `buildkit.yaml`
  - Case-insensitive matching

- **Command prefix matching** — Command names can be abbreviated to their shortest unambiguous prefix.
  - `:vers` matches `:versioner`, `:comp` matches `:compiler`
  - Exact matches always take priority over prefix matches
  - Ambiguous prefixes report all matching commands

- **Macro placeholders** — Macros now support argument placeholders `$1`–`$9` and `$$` (all arguments).

### Bug Fixes

- **`--project` filter applied before nature detection** — Fixed regression where `--project` with ID/name values always returned empty results because folder natures were not yet detected at filter time.

### Dependencies of 1.8.0

- Requires tom_build_base v1.11.0 or later.

---

## 1.7.0

### Refactoring

- **WorkspaceScanner integration** — Refactored all 17 git tools to use unified `WorkspaceScanner` API.
  - Replaced duplicated `_findGitRepositories()` methods with `WorkspaceScanner().findGitRepoPaths()`.
  - Removed ~30 lines of duplicated code from each tool.
  - `bumppubspec` now uses `WorkspaceScanner().findPublishable()` for package discovery.

### Dependencies of 1.7.0

- Requires tom_build_base v1.11.0 or later for WorkspaceScanner API.

---

## 1.6.0

### Features of 1.6.0

- **`:status` command** — New internal command showing buildkit version, binary status, and git state.
  - Source version display (version, build number, git commit, build time, Dart SDK)
  - Binary currency check for all 25 buildkit tools (runs `<tool> --version`)
  - Categorizes tools as current, outdated, unavailable, or non-conformant
  - Git status with pending changes and unpushed commits
  - Supports `--json` for structured output
  - Supports `--verbose` to show individual file/commit details
  - Supports `--skip-binaries` and `--skip-git` flags
  - Uses standard navigation options for git repo traversal

## 1.5.0

### Bug fixes of 1.5.0

- **`pubgetall` / `pubupdateall` showing 0 projects** — These commands now correctly run once at workspace level with their own project discovery instead of being invoked per-project.
- **Progress line not clearing** — Fixed progress display in `pubget` and `pubupdate` commands by padding output to 120 chars and flushing stdout immediately.
- **Build order path normalization** — Fixed `computeBuildOrder()` filtering out all projects due to non-normalized paths.

### Features of 1.5.0

- **`ownDiscoveryCommands`** — New pattern in `buildkit.dart` for commands that do their own project discovery (e.g., `pubgetall`, `pubupdateall`).
- **`--no-recursive` support** — Respects the new negatable `--recursive` flag from tom_build_base v1.6.0.

## 1.4.0

### Features of 1.4.0

- **`--modules` / `-m` navigation option** — Filter projects/repositories to specific git modules. Comma-separated list of module names (e.g., `--modules tom_module_d4rt,tom_module_basics`). Use "root" or "tom" for main repository.
- All 17 git tools now support modules filtering (`gitstatus`, `gitcommit`, `gitpull`, `gitsync`, `gitbranch`, `gittag`, `gitcheckout`, `gitreset`, `gitclean`, `gitprune`, `gitstash`, `gitunstash`, `git`, `gitcompare`, `gitmerge`, `gitsquash`, `gitrebase`).
- `ToolBase.findProjects()` now accepts `modules` parameter for include filtering.
- `buildkit` CLI supports `--modules` / `-m` option.

## 1.0.0

- Initial version.
