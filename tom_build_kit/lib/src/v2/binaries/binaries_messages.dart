/// The messages of `:skill-build-binaries`, `:skill-build-all-binaries` and
/// `:skill-push-binaries` (buildkit_ws_commands.md § 1.9, § 1.10).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

/// `bin-no-clone`: tom_binaries is not there.
const binNoClone = MessageDefinition(
  code: 'bin-no-clone',
  level: MessageLevel.refusal,
  label: 'NO TOM_BINARIES',
  summary: 'No tom_binaries clone to build into or push from.',
  description:
      'Clone it (buildkit :ws-update clones the binaries entry of repos.yaml) '
      'or name it with --binaries.',
);

/// `bin-not-ignored`: tom_binaries/all/ is not ignored.
const binNotIgnored = MessageDefinition(
  code: 'bin-not-ignored',
  level: MessageLevel.refusal,
  label: 'ALL/ NOT IGNORED',
  summary: 'tom_binaries/all/ is not ignored by git.',
  description:
      'The full build writes every binary that is no release binary into '
      'all/<platform>/; tom_binaries/.gitignore must ignore it (/all/) so '
      'none of them is ever committed. Nothing was built.',
);

/// `bin-set`: the release set does not add up.
const binSet = MessageDefinition(
  code: 'bin-set',
  level: MessageLevel.refusal,
  label: 'RELEASE SET',
  summary: 'The declarations of the release set do not add up.',
  description:
      'An entry of buildkit_master.yaml names a project that is not there, '
      'or says neither which project compiles it, nor built-by, nor bundled. '
      'Fix buildkit_master.yaml or the project\'s buildkit.yaml; nothing was '
      'built.',
);

/// `bin-baseline`: the host's SDK is not the build baseline's.
const binBaseline = MessageDefinition(
  code: 'bin-baseline',
  level: MessageLevel.refusal,
  label: 'BUILD BASELINE',
  summary: 'This host builds with another Dart or Flutter than the baseline.',
  description:
      'buildkit_master.yaml\'s build-baseline names the exact Dart and '
      'Flutter every build host builds with, so generated files (bridges, '
      'reflection files) written on one host equal those written on '
      'another. This host differs from it, in one direction or the other: '
      'nothing was built. Install the baseline\'s versions here, or, when the '
      'fleet moves to new SDKs, change the baseline and every host with it.',
);

/// `bin-build-failed`: a build step failed.
const binBuildFailed = MessageDefinition(
  code: 'bin-build-failed',
  level: MessageLevel.error,
  label: 'BUILD FAILED',
  summary: 'A build step failed.',
  description:
      'The evidence is the end of its output. The binaries built before it '
      'are in place; the others are as they were.',
);

/// `bin-missing`: a release binary the build should have written is not there.
const binMissing = MessageDefinition(
  code: 'bin-missing',
  level: MessageLevel.error,
  label: 'NOT BUILT',
  summary: 'A release binary the build should have written is not there.',
  description:
      'Its project\'s :compiler did not write it for this platform: check '
      'the compiles: of its buildkit.yaml (platforms:, the output name) or '
      'limit the entry\'s platforms: in buildkit_master.yaml.',
);

/// `bin-not-built`: the release binaries no command here builds.
const binNotBuilt = MessageDefinition(
  code: 'bin-not-built',
  level: MessageLevel.warning,
  label: 'NOT BUILT HERE',
  summary: 'Release binaries another tool builds, or that are bundled.',
  description:
      'Left as they are: each says what builds it. One that is missing on '
      'this platform is marked so.',
);

/// `bin-unrelated`: the clone's history is unrelated to origin's.
const binUnrelated = MessageDefinition(
  code: 'bin-unrelated',
  level: MessageLevel.error,
  label: 'UNRELATED HISTORY',
  summary: "This clone's history shares no commit with origin's.",
  description:
      'origin was recreated (tom_binaries went public with a fresh history); '
      'rebasing would publish the old one. Nothing was pushed; the build is '
      'committed locally. Delete the clone, clone it fresh and build there.',
);

/// `bin-push-failed`: the push did not go through.
const binPushFailed = MessageDefinition(
  code: 'bin-push-failed',
  level: MessageLevel.error,
  label: 'PUSH FAILED',
  summary: 'The binaries could not be pushed.',
  description:
      'A rebase onto what the other platforms pushed could not be completed, '
      'or origin kept moving. Nothing was forced; the commit is local. Run '
      'again later.',
);

/// `bin-not-regenerated`: a consumer whose generator lock could not move.
const binNotRegenerated = MessageDefinition(
  code: 'bin-not-regenerated',
  level: MessageLevel.warning,
  label: 'NOT REGENERATED',
  summary:
      'Consumers whose generator lock could not move to the installed '
      'generator.',
  description:
      'Before :d4rtgen regenerates a consumer, the build moves its '
      'tom_d4rt_generator lock to the installed generator, so its freshness '
      'test certifies what the build writes. These constrain the generator '
      'so that pub upgrade gives another version: their bridges were left as '
      'they are. Widen the constraint, or release the generator version the '
      'binary was built from.',
);

/// `bin-held`: files of the kinds the build writes, changed before it ran.
const binHeld = MessageDefinition(
  code: 'bin-held',
  level: MessageLevel.warning,
  label: 'HELD',
  summary:
      'Version stamps, locks or bridges that were changed before the '
      'run.',
  description:
      'The build commits only what it wrote: a file that had uncommitted '
      'changes when it started (another session\'s work) is left as it is, '
      'whatever the build did to it.',
);

/// `bin-commit-failed`: committing what the build wrote did not succeed.
const binCommitFailed = MessageDefinition(
  code: 'bin-commit-failed',
  level: MessageLevel.error,
  label: 'COMMIT FAILED',
  summary: 'What the build wrote could not be committed.',
  description:
      'git refused the commit (a hook, a lock). The files are left as the '
      'build wrote them; commit them by path.',
);

/// The messages of the build commands.
final binBuildMessages = MessageCatalog([
  binNoClone,
  binNotIgnored,
  binSet,
  binBaseline,
  binBuildFailed,
  binMissing,
  binNotBuilt,
  binNotRegenerated,
  binHeld,
  binCommitFailed,
  binNotCurrent,
  binRestored,
  binLeft,
  binNotRestored,
]);

/// The messages of `:skill-push-binaries`.
final binPushMessages = MessageCatalog([binUnrelated, binPushFailed]);

/// Every message of the binaries commands, once.
final binAllMessages = MessageCatalog([
  binNoClone,
  binNotIgnored,
  binSet,
  binBaseline,
  binBuildFailed,
  binMissing,
  binNotBuilt,
  binNotRegenerated,
  binHeld,
  binCommitFailed,
  binNotCurrent,
  binRestored,
  binLeft,
  binNotRestored,
  binUnrelated,
  binPushFailed,
]);

/// `bin-not-current`: an as-committed build found a stale generated file.
const binNotCurrent = MessageDefinition(
  code: 'bin-not-current',
  level: MessageLevel.warning,
  label: 'NOT CURRENT',
  summary: 'A committed generated file is not current.',
  description:
      'A build of the committed state (--as-committed) regenerates nothing: '
      ':regenerate --check found a bridge or reflection file whose inputs '
      'changed since it was written. The committed file was compiled as it '
      'is; regenerate and commit it (buildkit :regenerate) on a working '
      'machine.',
);

/// `bin-restored`: what an as-committed build changed, put back.
const binRestored = MessageDefinition(
  code: 'bin-restored',
  level: MessageLevel.warning,
  label: 'RESTORED',
  summary: 'Files the build changed were put back.',
  description:
      'A build of the committed state (--as-committed) puts back what it '
      'wrote: each build artefact a build step changed (a Flutter plugin '
      'registrant, a lock, a version stamp, a bridge or reflection file) '
      'and nobody touched since was checked out again, removed when the '
      'build added it, or given its content from before the run.',
);

/// `bin-left`: what an as-committed build did not put back, because it
/// may be someone's work.
const binLeft = MessageDefinition(
  code: 'bin-left',
  level: MessageLevel.warning,
  label: 'LEFT',
  summary: 'Files changed during the run were left as they are.',
  description:
      'A build of the committed state (--as-committed) puts back only the '
      'build artefacts a build step changed and nobody touched since. A '
      'file no step changed, one changed again after the step, or one that '
      'is no build artefact may be a session\'s work on the same checkout: '
      'it is left as it is and named. One the build overwrote keeps its '
      'content from before the run in a saved copy under ztmp/.',
);

/// `bin-not-restored`: a file an as-committed build could not put back.
const binNotRestored = MessageDefinition(
  code: 'bin-not-restored',
  level: MessageLevel.error,
  label: 'NOT RESTORED',
  summary: 'Files the build changed could not be put back.',
  description:
      'A build of the committed state (--as-committed) must leave every '
      'repository as it was; these files, or the git status of a repository, '
      'still differ. Restore them by hand.',
);
