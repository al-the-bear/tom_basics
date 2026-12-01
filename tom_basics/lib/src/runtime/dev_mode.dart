/// The workspace's development mode: one switch that turns a refusal made for
/// safety into a warning, for a developer who knows what they are doing.
library;

import 'dev_mode_environment_stub.dart'
    if (dart.library.io) 'dev_mode_environment_io.dart';
import 'platform_environment_runtime.dart';

/// Development mode.
///
/// Some framework code refuses what is only safe on a developer's machine:
/// tom_crypto signing with its published sample keys, a server booting
/// without configured signing keys. In development mode such a refusal is a
/// warning instead.
///
/// It is on when
///
/// - [enabled] is set to `true` in code, or
/// - [enabled] is unset and the process environment's `TOM_DEV_MODE` is
///   `TRUE` (any case), alone or as the first of its comma-separated parts.
///
/// The variable may carry details after the switch, comma-separated
/// `key=value` pairs: `TOM_DEV_MODE=TRUE,keys=sample,tenant=demo` gives the
/// [details] `{keys: sample, tenant: demo}`. A part without `=` is a detail
/// with an empty value. `enabled = false` switches the mode off whatever the
/// variable says. On the web there is no process environment, so only
/// [enabled] can switch it on.
///
/// ```dart
/// TomDevMode.enabled = true;          // or: TOM_DEV_MODE=TRUE dart run ...
/// if (TomDevMode.permitsDevelopmentFallbacks) { ... }
/// ```
abstract final class TomDevMode {
  /// The environment variable that switches development mode on.
  static const String variable = 'TOM_DEV_MODE';

  /// Development mode set in code: `true` on, `false` off, `null` (the
  /// default) as the [variable] says.
  static bool? enabled;

  /// Reads the [variable]; replaced by tests.
  static String? Function() environmentReader = _readVariable;

  static String? _readVariable() => readDevModeVariable(variable);

  /// Whether development mode is on.
  static bool get isEnabled => enabled ?? parse(environmentReader()).enabled;

  /// The details the [variable] carries after its switch; empty when the
  /// mode is off or [enabled] decides it.
  static Map<String, String> get details {
    if (enabled != null) return const {};
    final parsed = parse(environmentReader());
    return parsed.enabled ? parsed.details : const {};
  }

  /// Whether a development fallback may be taken, with a warning, instead of
  /// refused: development mode is on, or the current [TomRuntime] environment
  /// is a development or test one.
  ///
  /// A process that set no [TomRuntime] environment and is not in development
  /// mode is treated as production: the safe reading of silence is the
  /// strict one.
  static bool get permitsDevelopmentFallbacks {
    if (isEnabled) return true;
    final environment = TomRuntime.currentEnvironmentOrNull;
    return environment != null &&
        (environment.isDevelopment || environment.isTest);
  }

  /// The switch and the details of a [variable] value; `null` is off.
  static ({bool enabled, Map<String, String> details}) parse(String? value) {
    if (value == null) return (enabled: false, details: const {});
    final parts = value.split(',').map((part) => part.trim()).toList();
    if (parts.first.toLowerCase() != 'true') {
      return (enabled: false, details: const {});
    }
    final details = <String, String>{};
    for (final part in parts.skip(1)) {
      if (part.isEmpty) continue;
      final equals = part.indexOf('=');
      if (equals < 0) {
        details[part] = '';
      } else {
        details[part.substring(0, equals).trim()] = part
            .substring(equals + 1)
            .trim();
      }
    }
    return (enabled: true, details: details);
  }
}
