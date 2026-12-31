## 3.8.1

- **Fixed: a text's trailing blank lines survive the hand-edited YAML
  style.** `tomYamlEntry` / `tomYamlListItem` write a multi-line text that ends
  in a blank line as a keep block (`|+`); it was written as `|`, which reads
  back with one line break only (ai_runtime 04a_agkit15).

## 3.8.0

- **Changed: a production environment wins over `TOM_DEV_MODE`.** When the
  process set a `TomRuntime` environment that is neither a development nor a
  test one (whatever its name: the flags decide),
  `TomDevMode.permitsDevelopmentFallbacks` is `false` although
  `TOM_DEV_MODE=TRUE`, and a warning says once that the variable is ignored. A
  stray variable left in an image or a pod spec no longer lets a production
  server sign with tom_crypto's published sample keys. `TomDevMode.enabled =
  true` set in code still permits everywhere; a process that set no
  environment reads the variable as before.
- **Added: `TomDevMode.isVariableIgnored`**, whether the variable asks for
  development mode but is ignored.

## 3.7.0

- **Added: `TomClock`**, where Tom code asks what time it is.
  `TomClock.current` (in UTC, `TomClock.system` until replaced, replaceable
  while the program runs) is read for every "what time is it";
  `TomClock.system` is the operating system's clock, for real time passing.
  `tomNow()` and `tomSystemNow()` are the function forms, for a
  `DateTime Function()` parameter.

## 3.6.0

- **Added: a block-scalar rule** for `tomEmitYamlDocument`: `blockScalar`, a
  `TomBlockScalarRule` asked for every string value of a mapping with its path
  from the top (keys as strings, list positions as ints) and the value, writes
  the values it accepts as literal blocks — a family of designated keys (a
  text field of every record of a list) where `blockScalarPath` names one.
  Both may be given. Paths now continue through lists.

## 3.5.0

- **Added: `TomDevMode`**, the development mode. Framework code that refuses
  what is only safe on a developer's machine (tom_crypto signing with its
  published sample keys, a server booting without signing keys) asks
  `TomDevMode.permitsDevelopmentFallbacks` and then warns instead of refusing.
  - On when `TomDevMode.enabled` is `true`, or, with `enabled` unset, when the
    environment variable `TOM_DEV_MODE` is `TRUE` (any case), alone or first of
    comma-separated parts; `enabled = false` forces it off.
  - `TomDevMode.details`: the `key=value` parts after the switch
    (`TOM_DEV_MODE=TRUE,tenant=demo` gives `{tenant: demo}`).
  - `permitsDevelopmentFallbacks`: development mode, or a development or test
    `TomRuntime` environment. No environment set counts as production.
  - Reads the environment through a conditional import, so the barrel stays
    web-safe; on the web only `enabled` switches it on.
- **Added: `TomRuntime.currentEnvironmentOrNull`**, the current environment
  without the exception `getCurrentEnvironment` throws when none is set.

## 3.4.0

- **Added: `package:tom_basics/native_binaries.dart`**, finding an external
  native component (a helper program, a shared library) the way an
  application ships it: inside the running application's bundle first, then
  in the binaries layer named by `TOM_BINARY_PATH`. An application started
  from the Finder or the Start menu sees no shell variable, so a release
  carries its components in its bundle and a development run falls through
  to the layer. Needs `dart:io`; the `tom_basics.dart` barrel does not export
  it.
  - `TomNativeBinaries.find` / `candidates` / `findInBundle`, with
    `TomNativeFileKind` (`executable`, `library`) choosing the folder order.
  - `TomNativeBinaries.bundleFolders`: macOS `<App>.app/Contents/MacOS/` and
    `Contents/Frameworks/` (only for an executable inside an `.app`), Linux
    the executable's folder and its `lib/`, Windows the executable's folder;
    none under the Dart VM or `flutter_tester`.
  - `TomNativeBinaries.platformFolder` (`darwin-arm64`, `linux-x64`,
    `linux-armhf`, `win32-x64`, ... as `tom_binaries` names them),
    `binariesLayer`, `binariesRepository`, `executableFileName`,
    `libraryFileName`.
  - The executable, operating system, architecture, environment and bundle
    folders can each be given, so tests run on fake folders.

## 3.3.1

- **Fixed: `tomYamlEntry` / `tomYamlListItem` write a boolean or a number
  plain** (`user_action: true`, `repeat_count: 2`). They were quoted like the
  strings `"true"` and `"2"`, so a todo file written with a boolean or a whole
  number did not read back as one.

## 3.3.0

- **Added: `package:tom_basics/utilities.dart`**, small utilities that
  workspace applications had each written, now one implementation each.
  The entry point imports no `dart:io` and no HTTP stack, so a web-linkable
  package can take it; the `tom_basics.dart` barrel re-exports it.
  - **Cancellation:** `TomCancellationToken` (with `none`), `TomCancellationSource`
    (the first reason wins) and `TomOperationCancelled`.
  - **Hash and names:** `tomSha256Hex`, `tomSha256OfText`, `tomSlugify` (with a
    fallback when nothing is left), `tomShortId`.
  - **Text codec:** `tomDecodeTextBytes` / `tomEncodeText` with
    `TomTextEncoding` and `TomDecodedText` — UTF-8 with or without a BOM,
    UTF-16 LE/BE and Latin-1 detected and written back byte for byte.
  - **Glob and gitignore:** `TomGlob` (`*`, `**`, `?`, classes, braces, `\x`
    escapes), `TomGitignore` (one file: negation, folder-only and anchored
    rules, `\#`/`\!` escapes, trailing spaces dropped unless escaped, a path
    inside an ignored folder ignored through its ancestors) and
    `TomGitignoreSet` (several files, the deeper one overriding).
  - **Two YAML styles.** The canonical emitter `tomEmitYamlDocument`,
    `tomEmitLiteralBlock`, `tomEmitCanonicalFragment`, `tomDeepSortKeys` and
    the ordering helpers `tomOrderedMapping`, `tomSortedRemainder`,
    `tomSortedById` write deterministic YAML (a narrow plain-scalar set,
    `\uXXXX` escapes). The hand-edited style `tomYamlScalar`, `tomYamlEntry`,
    `tomYamlListItem` and `tomNewlineOf` writes keys into files people also
    edit, quoting what YAML 1.1 would read back as something else;
    `tomYamlSchemaRefOf` reads the schema such a file names in its
    `# yaml-language-server: $schema=` comment.
  - **Output transcript:** `TomOutputStream`, `TomOutputLine`,
    `TomOutputTranscript` (interleaved stdout/stderr lines, a line and a
    length ceiling, the dropped count stated) and `TomOutputRecorder`, which
    keeps lines up to the bound and counts the rest.
  - **`TomYamlConfigWriter`**, a comment-preserving YAML editor over
    `yaml_edit`.
  - **`tomYamlToPlain`** reads a `package:yaml` value back as plain maps,
    lists and scalars.
  - **Protected clipboard:** `TomProtectedClipboard` copies a password,
    token or key through a `TomClipboardPort` the application binds, and
    clears it after a delay asked for at copy time (default 30 s) — only while
    the clipboard still holds it, with a later copy superseding an earlier
    one. Its `states` stream (`TomProtectedClipboardState`) drives a countdown
    without carrying the value.
- **Dependencies:** `crypto`, `yaml`, `yaml_edit`.

## 3.2.0

- **Added: structured diagnostics.** A sink port, `TomDiagnostics`, with
  `TomDiagnosticEvent` (operation, level, UTC time, JSON-shaped fields — never
  a rendered sentence), `TomDiagnosticNotice` (a finding both logged and shown,
  emitted by one producer), `TomStructuredFailure` and `tomFailureFields` (a
  failure logged by its type and structure, never its text), and three sinks:
  `TomNullDiagnostics`, the bounded `TomInMemoryDiagnostics`, and the rolling
  JSON-lines `TomFileDiagnostics`. Two new entry points:
  `package:tom_basics/diagnostics.dart` imports nothing, so a web-linkable
  package can take it; `package:tom_basics/diagnostics_io.dart` adds the file
  sink. The port came from the Webwork app, where it was
  `WebworkDiagnostics`.
- **Added: `TomDiagnosticsLogOutput`**, a `TomLogOutput` that writes
  `TomLogger` lines into a `TomDiagnostics` sink, so a program that logs both
  ways keeps one log.
- **Dependency:** `meta` (for `@visibleForTesting` on the file sink's limits).

## 3.1.2

- **Documented: why a console line names two isolates.**
  `TomConsoleLogOutput.output` writes `<rendering>-<originating>`: the isolate
  the output runs in, read at format time, then the `isolateName` the entry
  carries. Logged and printed in the same isolate they are one name, which is
  why an ordinary line reads `main-main`; the pair is kept for an entry
  rendered somewhere other than where it was logged. Behaviour is unchanged.
- **Added: `test/console_log_line_test.dart`**, the first test of the rendered
  line — timestamp, the isolate pair, level, message, the bracketed origin, and
  the stderr/stdout split.

## 3.1.1

- **Fixed: `TomLogOutput.output` declared `origin` as a required positional
  while calling it optional.** The parameter documentation says "Optional
  caller information" and the class's own dartdoc example shows
  `[String? origin,]`, but the abstract declaration required it — so the word
  was true of the value and false of the signature.

  It compiled both ways, which is why it went unnoticed: an override may widen
  a required positional to optional, so implementations across the workspace
  split between the two spellings with nothing in the base class to say which
  was intended. Eleven files used the required form and roughly twice as many
  the optional one.

  `origin` is now optional in the declaration, matching the documentation.
  **An implementation that declared it as a required positional no longer
  compiles** — a required positional cannot override an optional one — and must
  add the brackets. The workspace's ten such implementations were updated with
  this change.

## 3.1.0

- **Added: `TomBaseException.renderStackTrace(stack, depth)`** — the seam that
  lets one renderer serve a whole framework. The constructor now fills
  `stackTrace` through it instead of through a private static, so a subclass
  can supply the rendering.

  It exists because a framework built on this class had two stack-trace
  formatters and no way to reduce them to one. `tom_core_kernel` is the case:
  `TomException.stackTrace` was produced here — core frames folded, each
  remaining frame rendered with `Frame.toString()` — while
  `TomException.printStackTrace()` formatted the same trace with the kernel's
  own function, which folds a wider set and renders a different line. One
  exception, two descriptions of its stack, differing in both which frames
  appeared and how each was written. tom_basics cannot depend on the framework
  above it, so the fix has to be a seam here rather than a shared function
  somewhere; the kernel now overrides `renderStackTrace` with
  `tomGetStackTrace` and the two agree by construction.

  The default is unchanged in what it folds and how it renders. It is
  deliberately narrow: this package sits at the bottom and has no view of what
  counts as noise in the layers above it.

  `renderStackTrace` is called from the constructor body, so an override must
  not read state its own class has not initialised yet. It needs none — the
  stack and the depth are both arguments.

- **Fixed: `printStackTrace(depth)` ignored `depth`.** The parameter was
  documented as limiting how many frames are printed and did nothing at all:
  the method printed the whole stored `stackTrace` whatever it was given.

  It now prints the first `depth` frames, counting from the throw site, so a
  bounded trace keeps the frames nearest the failure. The bound is applied to
  the string already captured at construction rather than by formatting the
  trace again — re-formatting would have to decide what to do about a null
  `stack`, and falling back to `StackTrace.current` there reports the call path
  of the *report*, naming none of the code that failed. A wrong trace is worse
  than no trace, because it looks right.

- **Fixed: a `depth` of 0 meant "every frame".** The renderer's guard read
  `depth > 0 && depth < frames.length`, so zero fell through to the unbounded
  branch — the opposite of what it asks for, and a caller driving the limit
  from configuration had to special-case it. The guard is now `depth >= 0`: a
  non-negative depth is a bound, and *every* negative value is the absence of
  one, so a computed -2 is unbounded like -1. This matches the rule
  `tom_core_kernel` already documents for its own formatter.

## 3.0.0

- **Removed: `TomLogOutput.globalSettingRemoteLogEndpoint`** and the private
  `_defaultRemoteLogEndpoint` behind it. Nothing read either one. A
  workspace-wide search over hand-written Dart found exactly two references: the
  declaration, and a test asserting the default was `/remotelog` — a test of a
  value no code consumed.

  It was vestigial rather than merely unused. Remote logging is configured
  through `TomRemoteLogOutput.remoteEndpoint`, a `TomServerEndpoint` carrying
  the whole URI, so an endpoint *path* setting had nothing left to influence.
  The harm was that it read as configuration: a settable global named
  `globalSettingRemoteLogEndpoint` invites a caller to set it and expect remote
  logging to change destination, which it never did, and nothing reported that.

  Breaking only in the semver sense — the field was reachable, so removing it is
  a major change; but no caller can have depended on its *effect*, because it
  had none. A consumer that set it should delete the line and set
  `TomRemoteLogOutput.remoteEndpoint` instead.

## 2.0.1

- **Every exception key this package shows follows the framework convention.**
  The keys were `UPPER_SNAKE` — `USER_NOT_FOUND`, `VALIDATION_ERROR`, `BOOM` —
  while `tom_core_kernel`, which derives `TomException` from the class declared
  here, uses dotted lowercase `<area>.<operation>.<condition>` and lists
  `USER_NOT_FOUND` explicitly as a form to avoid. So the base class taught one
  convention and the derived class taught the opposite, and a reader met
  whichever came first.

  Documentation only: this package raises no exception of its own, so all 18
  literals were dartdoc examples, README samples, tests or sample apps. Nothing
  a consumer switches on has changed.

  `TomBaseException.key`'s own dartdoc now states the shape — the field is
  declared here, so the contract for its values belongs here — and names
  `tom_core_kernel` as where the convention is set out in full rather than
  restating the reasoning. The README says the same where it introduces the
  key.

## 2.0.0

- **Breaking: `TomBaseException.stack` is `StackTrace?`, not `Object?`.** The
  field promised a width the very next line refused: the constructor hands it
  straight to `_getStackTrace`, which opened `s as StackTrace?` — an unchecked
  downcast throwing `TypeError` for any non-null value that was not a trace. So
  a value the field's type invited could only ever fail, and fail *while
  reporting some other failure*, which is the one path where a thrown error
  costs the most: the report dies and the original error goes unrecorded.

  `_getStackTrace`'s parameter narrows with it and the cast is gone. Rejecting a
  wrong argument at compile time costs a caller nothing; the cast cost them the
  failure they were trying to report.

  **Major rather than minor**, though nothing in the Tom framework can observe
  the difference. Every exception in `tom_core_kernel` and `tom_core_server`
  reaches this class by forwarding `super.stack` from a constructor that already
  declared `StackTrace?`, so the wide field was unreachable through any of them
  and the cast never fired. The break is real only for code that constructs
  `TomBaseException` directly with a non-trace, assigns one to `.stack` after
  construction, or overrides the field — and a caller pinned to `^1.0.3` is not
  moved onto this release, which is what the major bump is for.

## 1.0.3

- **Fixed `TomRuntime.setCurrentEnvironment` to apply its fallback
  unconditionally (RCL1).** The fallback branches were guarded by
  `_currentEnvironment == null`, so once a current environment was set, calling
  the setter with an unregistered name silently kept the *old* environment
  instead of switching to the fallback — a setter that refuses to set. The
  fallback (`defaultRoot`, a named environment, or the root) now applies
  whether or not a current environment is already active, and the named-fallback
  branch returns instead of falling through to the root. No back-compat shim.

## 1.0.2

- **Added `TomRuntime.reset()` to clear the process-global environment/platform
  registries (RCL1).** The environment and platform registries are static
  process-global state. A real application registers each environment once at
  startup, but independent units of work that each build their own runtime —
  most visibly tests and runnable samples executed in one process — would
  otherwise inherit registrations from a previously executed unit. A second
  `addEnvironment('dev', ...)` then leaves two `dev` entries and
  `setCurrentEnvironment('dev')` resolves the *earlier* one, running the wrong
  initializer. `reset()` clears the environment and platform lists, drops the
  active environment/platform selections, and restores the root environment to
  `defaultTomEnvironment`. It mirrors `TomBean.resetBeanContext` for the bean
  registry; call it between independent units to isolate them.

## 1.0.1

- **Fixed `TomLogger` push/pop log-level stack to proper LIFO semantics (RCE6).**
  `popLogLevel()` previously removed the *front* of the level stack
  (`removeAt(0)`) rather than the most recently pushed level, so it could not
  restore the pre-push level; and the current level was tracked in a separate
  `_logLevel` field that could diverge from the stack. The stack top is now the
  single source of truth: `logLevel` is a getter returning `_levelStack.last`,
  `setLogLevel` replaces the top in place, `pushLogLevel` appends, and
  `popLogLevel` uses `removeLast()` (guarded so the base level is never popped).
  `setLogLevelByName('info'); pushLogLevel(trace); popLogLevel()` now correctly
  restores `info`, and nested push/pop unwinds in LIFO order. No back-compat
  shim — the buggy front-removal behaviour is gone.

## 1.0.0

- Initial version.
