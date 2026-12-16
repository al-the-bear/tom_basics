/// The clock: where Tom code asks what time it is.
///
/// Every framework read of the current time goes through [TomClock.current] —
/// a token's issue and expiry, a lockout window, a cache lifetime, a
/// scheduler's next window. By default that is the [TomClock.system] clock,
/// the operating system's time; a test installation replaces it with one it
/// can set, freeze and advance (tom_core_kernel's `TomControllableClock`), and
/// every one of those reads moves with it.
///
/// What does **not** go through [TomClock.current] is the measurement of real
/// time passing: a timeout, a wait for a lock, a file's age against its
/// modification time, the duration of a span. Those read [TomClock.system]
/// (or a `Stopwatch`), so a test that moves the clock forward by a day does
/// not make every lock look abandoned or every request look slow. Timers keep
/// their real-time cadence either way: only "what time is it" moves.
library;

/// A source of the current time, in UTC.
///
/// Implement [now]; the result must be UTC. [TomClock.current] is the clock
/// the framework reads, [TomClock.system] the operating system's.
abstract class TomClock {
  /// Allows const subclasses.
  const TomClock();

  /// The current time, in UTC.
  DateTime now();

  /// The operating system's clock: `DateTime.now()`, in UTC.
  ///
  /// Read it for real time passing — timeouts, waits, ages of files, spans —
  /// and nowhere a "what time is it" answer belongs; that is [current].
  static const TomClock system = TomSystemClock();

  /// The clock the framework reads for the current time.
  ///
  /// One per isolate, which is one per process for everything that does not
  /// spawn isolates. Replaceable while the program runs, not only at start-up:
  /// the next read anywhere sees the new clock. tom_core_kernel's bean locator
  /// installs a clock registered under `TomClock` here.
  static TomClock current = system;

  /// Puts [system] back as [current].
  static void reset() => current = system;
}

/// The operating system's clock — `DateTime.now()`, in UTC.
///
/// The one place Tom framework code calls `DateTime.now()`.
class TomSystemClock extends TomClock {
  /// The system clock; [TomClock.system] is the instance to use.
  const TomSystemClock();

  @override
  DateTime now() => DateTime.now().toUtc();
}

/// [TomClock.current]'s time — a function to pass where a
/// `DateTime Function()` clock is taken.
DateTime tomNow() => TomClock.current.now();

/// [TomClock.system]'s time — the function form, for real time passing.
DateTime tomSystemNow() => TomClock.system.now();
