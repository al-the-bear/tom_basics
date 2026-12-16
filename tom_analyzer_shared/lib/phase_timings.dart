/// Opt-in phase timings of a tool run (a code generator's `--timings`):
/// [PhaseTimings] and its hooks [timedPhase], [timedPhaseSync] and
/// [timedCount].
///
/// A library of its own, not part of `tom_analyzer_shared.dart`: the hooks'
/// names are common, and a tool that declares its own must still be able to
/// import the package's main library.
library;

export 'src/timing/phase_timings.dart';
