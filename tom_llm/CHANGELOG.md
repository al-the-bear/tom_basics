# Changelog

## 0.2.1

- **A run error carries a value** (webwork agentsdkreasons3): `LlmRunError`
  takes an optional `cause`, an `LlmCause` (a code and its parameters) the
  view words; its `message` stays the far end's own text, or the cause's
  developer form. The cause crosses `toMap` / `fromMap` like every event
  field; a map without it reads as before.
- `LlmCause`: a neutral cause value (`code`, `params`), converting to and from
  primitives; a parameter may be another `LlmCause` or an `LlmNodeFinding`
  (what a Node search found keeps its type), anything without a primitive
  form is refused.

## 0.2.0

- **Breaking:** the package says nothing to a user; it hands out values, and
  the view that shows them words them (webwork 05d_woneb17). Gone: the
  entries' `plainText` (what a trail copy puts on the clipboard — now
  `tom_ai_trail_ui`'s), `LlmTrailNoticeEntry.message` (the notice's `event`
  carries its values), `LlmTrailSummaryEntry.line`,
  `LlmSessionBusyException.message` (its `sessionId` stays),
  `LlmNodeSource.label`, `LlmNodeCandidate.describe` and
  `LlmNodeResolution.report` (now `findings`, a list of `LlmNodeFinding`
  values: `LlmNodeFoundAt`, `LlmNodePathEmpty`, `LlmNodeNotOnPath`,
  `LlmNodeNvmEmpty`, `LlmNodeFixedPlacesEmpty`, `LlmNodeGiven`,
  `LlmNodeNothingLooked`).
- **Breaking:** `llmNotConfiguredReason` is gone (webwork 05d_woneb22). A
  build that wired no model is told apart by `LlmProvider.isConfigured`
  (false), not by comparing a sentence; `LlmUnavailableProvider()` has no
  `unavailableReason` and is not configured, one given a far end's reason is.
- The registry refuses with a reason (`LlmSessionException.refused`,
  `LlmSessionRefusal`, `subject`); `LlmSessionException(message)` stays for a
  caller with its own words. A failed run or request that stated no error
  carries an empty message, worded by a view from its class code or kind.
  A tool result whose call was trimmed has an empty `name`.
- The trail files (live trail, summary trail, answer file) keep the VS Code
  extension's format.
- `LlmProvider.unavailability`: why a provider is unavailable as values the
  shell words (`LlmUnavailability`, one `LlmUnavailableTransport` per
  transport tried: its id, a `cause` value its view words, and a `reason`
  where the transport has only its own sentence); null by default.
  `unavailableReason` stays for a far end's own words (webwork
  agentsdkreasons1).

## 0.1.3

- `LlmTrailNoticeEntry.event`: the event a notice line reports (a session opening or closing, a retry, a stall, a notice, an error), so a view words the line in its reader's language from the event's values; `message` stays the English line `plainText` copies.

## 0.1.2

- The live trail writes streamed thinking and text in the VS Code
  extension's delta form: `LlmLiveTrailText.appendThinking` /
  `appendAssistantText` take `delta: true` and append a chunk with no newline
  of its own; the next write that does not continue the stream closes the open
  line first. `LlmLiveTrailSession` passes each delta as it arrives instead of
  a line at a time, so a word split across chunks stays whole and an open line
  is written at once. Whole blocks are written as before. New fixture
  `extension_streamed.md`, recorded from the extension's writer.

## 0.1.1

### Documentation

- `LlmSessionBusyException` says when it is raised: an app whose user starts runs
  refuses a second run of a session rather than queueing it, and a backend
  serving its own lanes may queue instead and then never raises it.

## 0.1.0

### Package

- Lives in the basics repository (`tom_ai/basics/tom_llm`); it was
  `tom_core_llm` in `tom_ai/core` before its first release.

### Added

- **Test support.** `package:tom_llm/testing.dart`: `llmFakeRun`, the
  run of a fake provider built from the text it answers.
- **The provider contract.** `LlmProvider` with `run(LlmRequest)` as a stream
  of `LlmEvent`s and `complete` derived from it, `capabilities`, availability
  with a reason, `trails` and a refusing `embed`; `LlmUnavailableProvider` for
  a build with no AI.
- **The request.** `WirePrompt` (two channels, anchor hash, role as purpose),
  `LlmOptions`, `LlmContextSummary`, `LlmToolBinding` with `LlmToolAnswer`,
  `ToolCatalogue` and `ToolDescriptor`.
- **The run.** The closed `LlmEvent` union, ended by `LlmRunCompleted` (with
  its `LlmCallReport`) or `LlmRunFailed` (with its `LlmFailure`);
  `LlmRunAccount`, which ends a run from its own events; `llmRunPrelude`,
  `llmAnswerText`, `llmReportOf`; `LlmTransportException` and `LlmErrorKind`.
- **Sessions and trails.** `LlmTrails`, `LlmTrailRecord`,
  `LlmSessionRegistry`, `llmSessionFor`; the trail fold `llmTrailEntries`;
  `LlmTrailFileWriter` with the live-trail and summary-trail formats of the
  VS Code extension, over an `LlmTrailMedium` and an `LlmTrailLog`.
- **The Node search.** `llmDiscoverNode` and its report; the machine half,
  `LlmProcessNodeHost` and `llmNodeResolverFor`, behind `io.dart`.
