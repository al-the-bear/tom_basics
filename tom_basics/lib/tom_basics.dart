/// Basic utilities for the TOM framework.
///
/// This library provides foundational utilities that have minimal dependencies
/// and can be used by other TOM framework packages:
///
/// - [TomBaseException] - Base exception class with UUID tracking
/// - [TomLogger] - Lightweight logging with configurable outputs
/// - [TomDiagnostics] - Structured diagnostics: events, notices, sinks; and
///   [TomDiagnosticsLogOutput], which sends `TomLogger` lines into a sink
/// - [TomPlatformUtils] - Cross-platform utility abstractions
/// - [TomEnvironment] - Runtime environment configuration
/// - [TomDevMode] - Development mode (`TOM_DEV_MODE`): refusals made for
///   safety become warnings
/// - utilities: [TomCancellationSource], [tomSha256Hex], [tomSlugify],
///   [tomDecodeTextBytes], [TomGlob] / [TomGitignore], and YAML writing
///   ([tomEmitYamlDocument], [tomYamlEntry], [TomYamlConfigWriter])
///
/// ## Usage
///
/// ```dart
/// import 'package:tom_basics/tom_basics.dart';
///
/// throw TomBaseException('orders.submit.no_positions', 'The order is empty');
/// tomLog.info('Application started');
/// ```
library;

export 'src/diagnostics/diagnostics.dart';
export 'src/diagnostics/log_output.dart';
export 'src/exceptions/exception_base.dart';
export 'utilities.dart';
export 'src/logging/logging.dart';
export 'src/runtime/platform_neutral.dart';
export 'src/runtime/dev_mode.dart';
export 'src/runtime/platform_environment_runtime.dart';
export 'src/time/clock.dart';
