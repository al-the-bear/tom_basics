/// The values of `:diskcare`: its limits, what a rule decides for one place,
/// the day-by-day history, and the report.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

const int _gb = 1000 * 1000 * 1000;

/// The limits the rules apply (al_the_bear diskcare8 and its decisions).
class DiskcareLimits {
  const DiskcareLimits({
    this.projectIdleDays = 2,
    this.freeWarnBytes = 100 * _gb,
    this.rustTargetBytes = 10 * _gb,
    this.goCacheBytes = 10 * _gb,
    this.dockerUnusedDays = 7,
    this.ztmpRecentDays = 3,
    this.toolNamedHours = 24,
    this.unexplainedBytes = 5 * _gb,
    this.backupGrowthBytes = 5 * _gb,
    this.volumeGrowthBytes = 1 * _gb,
  });

  /// A project's `build/` and `.dart_tool/` go after this many days without
  /// a change to its sources (decision 1).
  final int projectIdleDays;

  /// Below this much free space the run posts a Needs-attention warning
  /// (decision 2).
  final int freeWarnBytes;

  /// A Rust target folder above this size is removed (rust_builds.md § 2).
  final int rustTargetBytes;

  /// The Go build cache above this size is cleaned.
  final int goCacheBytes;

  /// A Docker image no container used for this many days goes, by name.
  final int dockerUnusedDays;

  /// A ztmp entry with a file younger than this stays.
  final int ztmpRecentDays;

  /// A tool-named ztmp entry untouched this long goes.
  final int toolNamedHours;

  /// Space used since the day before beyond what the measured places
  /// explain, above this, is reported to the user.
  final int unexplainedBytes;

  /// Backups growing more than this in a day are reported.
  final int backupGrowthBytes;

  /// Docker volumes growing more than this in a day are reported.
  final int volumeGrowthBytes;
}

/// What a rule decided for one place.
enum DiskcareDecision {
  /// Removed (or, on a dry run, would be).
  delete,

  /// Left as it is, with the reason.
  keep,

  /// Not decidable by a rule: listed for the user, never deleted.
  ask,
}

/// One place a rule looked at, or one command it runs.
class DiskcareAction {
  const DiskcareAction({
    required this.rule,
    required this.target,
    required this.decision,
    required this.reason,
    this.bytes = 0,
    this.command,
  });

  /// The rule's name (`ztmp`, `rust-target`, `docker-image`, ...).
  final String rule;

  /// A path, or for Docker an image name.
  final String target;
  final DiskcareDecision decision;
  final String reason;
  final int bytes;

  /// For a rule that frees space by a command (`go clean -cache`,
  /// `docker rmi <image>`): the command, run instead of a deletion.
  final List<String>? command;

  Map<String, Object?> toJson() => {
    'rule': rule,
    'target': target,
    'decision': decision.name,
    'reason': reason,
    'bytes': bytes,
    if (command != null) 'command': command,
  };
}

/// One day's measurement.
class DiskcareDay {
  const DiskcareDay({
    required this.date,
    required this.places,
    required this.free,
  });

  factory DiskcareDay.fromJson(Map<String, Object?> json) => DiskcareDay(
    date: '${json['date']}',
    places: {
      for (final e in ((json['places'] as Map?) ?? const {}).entries)
        '${e.key}': (e.value as num).toInt(),
    },
    free: (json['free'] as num?)?.toInt(),
  );

  /// `yyyy-mm-dd`.
  final String date;

  /// Bytes per measured place, after the run's cleaning.
  final Map<String, int> places;

  /// Free bytes after the run's cleaning.
  final int? free;

  Map<String, Object?> toJson() => {
    'date': date,
    'places': places,
    'free': free,
  };
}

/// The measurements of earlier runs and the Docker images seen in use, kept
/// in `~/.tom/diskcare/history.json`.
class DiskcareHistory {
  DiskcareHistory({List<DiskcareDay>? days, Map<String, String>? dockerSeen})
    : days = days ?? [],
      dockerSeen = dockerSeen ?? {};

  /// Reads [file]; an empty history when it is missing or unreadable.
  factory DiskcareHistory.load(String file) {
    final f = File(file);
    if (!f.existsSync()) return DiskcareHistory();
    try {
      final json = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      return DiskcareHistory(
        days: [
          for (final d in (json['days'] as List?) ?? const [])
            DiskcareDay.fromJson((d as Map).cast<String, Object?>()),
        ],
        dockerSeen: {
          for (final e in ((json['dockerSeen'] as Map?) ?? const {}).entries)
            '${e.key}': '${e.value}',
        },
      );
    } on Object {
      return DiskcareHistory();
    }
  }

  /// How many days are kept.
  static const keepDays = 90;

  final List<DiskcareDay> days;

  /// Docker image id -> the last date (`yyyy-mm-dd`) a container used it.
  final Map<String, String> dockerSeen;

  /// The latest day before [date]; null when there is none.
  DiskcareDay? before(String date) {
    final earlier = days.where((d) => d.date.compareTo(date) < 0).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return earlier.isEmpty ? null : earlier.last;
  }

  /// Records [day], replacing an earlier run of the same day.
  void record(DiskcareDay day) {
    days
      ..removeWhere((d) => d.date == day.date)
      ..add(day)
      ..sort((a, b) => a.date.compareTo(b.date));
    if (days.length > keepDays) days.removeRange(0, days.length - keepDays);
  }

  void save(String file) {
    Directory(p.dirname(file)).createSync(recursive: true);
    final tmp = File('$file.tmp');
    tmp.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'days': [for (final d in days) d.toJson()],
        'dockerSeen': dockerSeen,
      }),
    );
    tmp.renameSync(file);
  }
}

/// `yyyy-mm-dd` of [t].
String diskcareDate(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')}';

/// [bytes] for a person: `12.3 GB`, `456 MB`.
String diskcareBytes(int bytes) {
  final neg = bytes < 0;
  final b = bytes.abs();
  final text = b >= _gb
      ? '${(b / _gb).toStringAsFixed(1)} GB'
      : b >= 1000 * 1000
      ? '${(b / 1000000).toStringAsFixed(0)} MB'
      : '${(b / 1000).toStringAsFixed(0)} KB';
  return neg ? '-$text' : text;
}
