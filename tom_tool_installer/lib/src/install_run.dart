// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// A run of an install route as the host reports it to the install help:
/// its output as it comes and its end. Pure Dart; the host runs the
/// commands (`TomRouteInstaller` in `io.dart`, or its own runner).
library;

import 'dart:async';

import 'package:meta/meta.dart';

import 'install_route.dart';

/// How an install run ended.
@immutable
final class TomInstallResult {
  /// An end from its parts.
  const TomInstallResult(this.exitCode, {this.message});

  /// The last command's exit code (−1: it could not be started, a hash did
  /// not match, it was stopped).
  final int exitCode;

  /// What the host says about it, e.g. *The SHA-256 does not match.*
  final String? message;

  /// Whether every command exited 0.
  bool get ok => exitCode == 0;

  @override
  String toString() =>
      'TomInstallResult($exitCode'
      '${message == null ? '' : ', $message'})';
}

/// One run of a route: [output] streams what the commands print (text as
/// it comes; the widget shows it as it is), [result] completes with the
/// end. [cancel], when given, stops it.
final class TomInstallRun {
  /// A run from its parts.
  TomInstallRun({
    required this.output,
    required this.result,
    this.cancel,
  });

  /// A run that ended at once (e.g. the host refused it).
  factory TomInstallRun.finished(
    TomInstallResult result, {
    String output = '',
  }) => TomInstallRun(
    output: output.isEmpty ? const Stream.empty() : Stream.value(output),
    result: Future.value(result),
  );

  /// The commands' output.
  final Stream<String> output;

  /// The end.
  final Future<TomInstallResult> result;

  /// Stops the run (the host kills its process); `null` when it cannot be
  /// stopped.
  final void Function()? cancel;
}

/// What a host builds a [TomInstallRun] with: [add] the output
/// as it comes, [finish] at the end.
///
/// ```dart
/// final c = TomInstallRunController();
/// final process = await Process.start(argv.first, argv.sublist(1));
/// process.stdout.transform(utf8.decoder).listen(c.add);
/// process.stderr.transform(utf8.decoder).listen(c.add);
/// process.exitCode.then(c.finish);
/// return c.run;
/// ```
final class TomInstallRunController {
  /// A controller; [onCancel] makes the run stoppable.
  TomInstallRunController({void Function()? onCancel})
    : _onCancel = onCancel;

  final void Function()? _onCancel;
  // Single-subscription: output added before the widget listens is kept.
  final _output = StreamController<String>();
  final _done = Completer<TomInstallResult>();

  /// The run the widget is given.
  late final TomInstallRun run = TomInstallRun(
    output: _output.stream,
    result: _done.future,
    cancel: _onCancel,
  );

  /// Whether [finish] was called.
  bool get isFinished => _done.isCompleted;

  /// Adds output.
  void add(String text) {
    if (!_output.isClosed) _output.add(text);
  }

  /// Ends the run with [exitCode]; later calls are ignored.
  void finish(int exitCode, {String? message}) {
    if (_done.isCompleted) return;
    unawaited(_output.close());
    _done.complete(TomInstallResult(exitCode, message: message));
  }
}

/// Runs [route] for the user (after the widget's confirmation): the host
/// runs its commands (a managed download first downloads, checks and
/// unpacks the archive) and reports through the run.
typedef TomInstallRouteRunner =
    TomInstallRun Function(TomInstallRoute route);
