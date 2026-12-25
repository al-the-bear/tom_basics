/// The workspace's development mode: one switch that turns a refusal made for
/// safety into a warning, for a developer who knows what they are doing.
library;

import '../logging/logging.dart';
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
/// **A production environment wins over the variable.** When the process
/// set a [TomRuntime] environment that is neither a development nor a test
/// one (whatever its name: the flags decide), the variable is ignored and a
/// warning says so once: a stray `TOM_DEV_MODE=TRUE` left in an image, a pod
/// spec or a unit must not let a production server sign with tom_crypto's
/// published sample keys. [enabled] set to `true` in code still wins
/// everywhere; a process that set no environment (a tool, an example) reads
/// the variable as before.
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
  /// refused:
  ///
  /// - development mode set in code ([enabled] `true`): always;
  /// - a current [TomRuntime] environment that is a development or test one:
  ///   always;
  /// - any other current environment (a production one, whatever its name):
  ///   never; the [variable] is ignored ([isVariableIgnored]) and a warning
  ///   says so once per process;
  /// - no environment set (a tool, an example): as the [variable] says.
  ///
  /// A process that set no [TomRuntime] environment and is not in development
  /// mode is treated as production: the safe reading of silence is the
  /// strict one.
  static bool get permitsDevelopmentFallbacks {
    if (enabled == true) return true;
    final environment = TomRuntime.currentEnvironmentOrNull;
    if (environment == null) return isEnabled;
    if (environment.isDevelopment || environment.isTest) return true;
    if (isVariableIgnored && !_ignoredReported) {
      _ignoredReported = true;
      tomLog.warn(
        '$variable=TRUE is ignored: the runtime environment '
        "'${environment.env}' is neither a development nor a test one, so "
        'no development fallback (such as signing with published sample keys) '
        'is taken. Unset $variable, or run under a development environment.',
      );
    }
    return false;
  }

  /// Whether the [variable] asks for development mode but is ignored: it is
  /// `TRUE`, [enabled] leaves the decision to it, and the current
  /// [TomRuntime] environment is set and neither a development nor a test
  /// one.
  static bool get isVariableIgnored {
    if (enabled != null) return false;
    final environment = TomRuntime.currentEnvironmentOrNull;
    if (environment == null ||
        environment.isDevelopment ||
        environment.isTest) {
      return false;
    }
    return parse(environmentReader()).enabled;
  }

  static bool _ignoredReported = false;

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
