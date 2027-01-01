/// The POM's running state on [Pom]: the queue, the sessions, the
/// machine-local chat variables and panel state, a quest's memory and review
/// records, and the Needs-attention store — each written by its write
/// discipline (decision DP-part-ts-api-4).
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'attention.dart';
import 'memory_and_reviews.dart';
import 'pom.dart';
import 'queue.dart';
import 'sessions_and_variables.dart';

/// The running state of [Pom], written for its host (default this
/// machine's short host name).
extension PomRuntime on Pom {
  String get _host => host ?? Platform.localHostname.split('.').first;

  /// The queue folder `_ai/queue`: entries, settings, the inbox.
  PomQueue get queue => PomQueue(aiFolder, host: _host);

  /// The named sessions of the quests on this host.
  PomSessions get sessions => PomSessions(aiFolder, host: _host);

  /// The chat variables and the panel state of this host's windows.
  PomMachineState get machineState => PomMachineState(aiFolder, host: _host);

  /// Quest [quest]'s memory folder and review records, written for this
  /// host.
  PomMemory memory(String quest) =>
      PomMemory(p.join(aiFolder, 'quests', quest), host: _host);

  /// The Needs-attention store in [folder] (machine-wide, outside `_ai`; a
  /// host passes it in, e.g. from [attentionFolderFrom]).
  AttentionStore attention(
    String folder, {
    String? script,
    Duration pollInterval = const Duration(seconds: 1),
  }) => AttentionStore(
    folder: folder,
    host: _host,
    script: script,
    pollInterval: pollInterval,
  );
}
