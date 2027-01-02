/// `buildkit :diskcare`: measures a fixed list of places, compares them with
/// the day before, deletes by its rules only what nothing uses, and reports
/// (text, or JSON for the extension). `--dry-run` deletes nothing and
/// records nothing. A free space below the limit posts a Needs-attention
/// warning. al_the_bear diskcare8.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/pom.dart'
    show AttentionStore, attentionFolderFrom;
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'diskcare_model.dart';
import 'diskcare_rules.dart';
import 'diskcare_scan.dart';
import 'diskcare_system.dart';

export 'diskcare_model.dart';
export 'diskcare_rules.dart' show DiskcareContext, ztmpToolNamed;
export 'diskcare_scan.dart';
export 'diskcare_system.dart';

/// The name of the command.
const String diskcareCommandName = 'diskcare';

/// What one run found, did and reports.
class DiskcareReport {
  DiskcareReport({
    required this.date,
    required this.dryRun,
    required this.before,
    required this.after,
    required this.previous,
    required this.freeBefore,
    required this.freeAfter,
    required this.actions,
    required this.failures,
    required this.needsUser,
    required this.warned,
  });

  final String date;
  final bool dryRun;

  /// Bytes per place before the cleaning.
  final Map<String, int> before;

  /// Bytes per place after the cleaning (the dry run: the same as before).
  final Map<String, int> after;

  /// The day before's measurement; null on the first run.
  final DiskcareDay? previous;
  final int? freeBefore;
  final int? freeAfter;
  final List<DiskcareAction> actions;

  /// Deletions that failed: target -> error.
  final Map<String, String> failures;

  /// What only the user can decide.
  final List<String> needsUser;

  /// Whether a free-space warning went to Needs attention.
  final bool warned;

  /// Growth since the day before, largest first.
  List<MapEntry<String, int>> get growth => diskcareGrowth(before, previous);

  Iterable<DiskcareAction> get deleted =>
      actions.where((a) => a.decision == DiskcareDecision.delete);

  Map<String, Object?> toJson() => {
    'date': date,
    'dryRun': dryRun,
    'free': {'before': freeBefore, 'after': freeAfter},
    'places': {
      for (final e in before.entries)
        e.key: {
          'before': e.value,
          'after': after[e.key],
          'previous': previous?.places[e.key],
        },
    },
    'growth': {for (final e in growth) e.key: e.value},
    'deleted': [for (final a in deleted) a.toJson()],
    'failed': failures,
    'ask': [
      for (final a in actions)
        if (a.decision == DiskcareDecision.ask) a.toJson(),
    ],
    'kept': actions.where((a) => a.decision == DiskcareDecision.keep).length,
    'needsUser': needsUser,
    'warned': warned,
  };

  /// The report for a person.
  String toText() {
    final b = StringBuffer()
      ..writeln(
        'diskcare $date${dryRun ? ' (dry run: nothing deleted, nothing '
                  'recorded)' : ''}',
      )
      ..writeln(
        '  free: ${freeBefore == null ? '?' : diskcareBytes(freeBefore!)}'
        ' before, ${freeAfter == null ? '?' : diskcareBytes(freeAfter!)}'
        ' after',
      );
    final g = growth.where((e) => e.value != 0).take(5).toList();
    if (previous == null) {
      b.writeln('  first run: nothing to compare with');
    } else if (g.isNotEmpty) {
      b.writeln('  since ${previous!.date}:');
      for (final e in g) {
        b.writeln('    ${e.key.padRight(22)} ${diskcareBytes(e.value)}');
      }
    }
    b.writeln('  places:');
    for (final e in before.entries) {
      final after = this.after[e.key];
      b.writeln(
        '    ${e.key.padRight(22)} ${diskcareBytes(e.value).padLeft(9)}'
        '${after != null && after != e.value ? ' -> ${diskcareBytes(after)}' : ''}',
      );
    }
    final del = deleted.toList();
    b.writeln(
      '  ${dryRun ? 'would delete' : 'deleted'}: ${del.length} '
      '(${diskcareBytes(del.fold(0, (s, a) => s + a.bytes))} measured)',
    );
    for (final a in del) {
      b.writeln(
        '    [${a.rule}] ${a.target}'
        '${a.bytes > 0 ? ' ${diskcareBytes(a.bytes)}' : ''} - ${a.reason}',
      );
    }
    for (final e in failures.entries) {
      b.writeln('    FAILED ${e.key}: ${e.value}');
    }
    final ask = actions.where((a) => a.decision == DiskcareDecision.ask);
    if (ask.isNotEmpty || needsUser.isNotEmpty) {
      b.writeln('  needs you:');
      for (final n in needsUser) {
        b.writeln('    $n');
      }
      for (final a in ask) {
        b.writeln('    [${a.rule}] ${a.target} - ${a.reason}');
      }
    }
    if (warned) b.writeln('  warning posted to Needs attention');
    return '$b';
  }
}

/// One run of `:diskcare` on [root].
class Diskcare {
  Diskcare({
    required this.root,
    required this.system,
    required this.historyFile,
    this.limits = const DiskcareLimits(),
    this.attention,
    this.home,
  });

  final String root;
  final DiskcareSystem system;
  final String historyFile;
  final DiskcareLimits limits;

  /// Where the free-space warning goes; null posts none.
  final AttentionStore? attention;

  /// The home folder (`~/Backups/bigbeast`, `Docker.raw`); null measures
  /// neither.
  final String? home;

  Future<DiskcareReport> run({required bool dryRun}) async {
    final history = DiskcareHistory.load(historyFile);
    final scan = DiskcareScan.of(root);
    final today = diskcareDate(system.now());
    final previous = history.before(today);

    // The measurement, before the cleaning.
    final goCache = await _goCache();
    final folderSizes = await _folderSizes(scan, goCache);
    final before = await _measure(scan, folderSizes, goCache);
    final freeBefore = await system.freeBytes(root);

    // The rules.
    final context = DiskcareContext(
      scan: scan,
      system: system,
      limits: limits,
      open: await system.openPaths(),
      processes: await system.processes(),
      todos: DiskcareTodos.of(root),
      history: history,
    );
    final actions = <DiskcareAction>[
      ...await publishScratchRule(context),
      ...await ztmpRule(context),
      ...await rustTargetRule(context, folderSizes),
      ...await goCacheRule(context, goCache, folderSizes[goCache] ?? 0),
      ...await projectBuildRule(context, folderSizes),
      ...await dockerRule(context),
    ];

    // The deletions: what nothing holds, checked again just before.
    final failures = <String, String>{};
    final deleted = <DiskcareAction>[];
    if (!dryRun) {
      final open = await system.openPaths();
      for (final a in actions) {
        if (a.decision != DiskcareDecision.delete) continue;
        final command = a.command;
        if (command != null) {
          final r = await system.run(command.first, command.sublist(1));
          if (!r.ok) {
            failures[a.target] = (r.stderr.isEmpty ? r.stdout : r.stderr)
                .trim();
          } else {
            deleted.add(a);
          }
          continue;
        }
        if (open.holds(a.target)) {
          failures[a.target] = 'a process holds it now';
          continue;
        }
        try {
          system.delete(a.target);
          deleted.add(a);
        } on FileSystemException catch (e) {
          failures[a.target] = e.message;
        }
      }
    }
    final reportedActions = dryRun
        ? actions
        : [
            for (final a in actions)
              if (a.decision != DiskcareDecision.delete || deleted.contains(a))
                a,
          ];

    // After.
    final after = dryRun
        ? before
        : await _measureScan(DiskcareScan.of(root), goCache);
    final freeAfter = dryRun ? freeBefore : await system.freeBytes(root);

    // What only the user decides.
    final needsUser = <String>[];
    if (previous != null && previous.free != null && freeBefore != null) {
      final used = previous.free! - freeBefore;
      final explained = [
        for (final e in before.entries)
          if (previous.places.containsKey(e.key))
            e.value - previous.places[e.key]!,
      ].fold(0, (s, x) => s + x);
      if (used - explained > limits.unexplainedBytes) {
        needsUser.add(
          'unexplained growth: ${diskcareBytes(used - explained)} used since '
          '${previous.date} outside the measured places',
        );
      }
    }
    if (previous != null) {
      final backups =
          (before['backups-bigbeast'] ?? 0) -
          (previous.places['backups-bigbeast'] ??
              before['backups-bigbeast'] ??
              0);
      if (backups > limits.backupGrowthBytes) {
        needsUser.add(
          'the bigbeast backups grew ${diskcareBytes(backups)} since '
          '${previous.date}',
        );
      }
      final volumes =
          (before['docker-volumes'] ?? 0) -
          (previous.places['docker-volumes'] ?? before['docker-volumes'] ?? 0);
      if (volumes > limits.volumeGrowthBytes) {
        needsUser.add(
          'Docker volumes grew ${diskcareBytes(volumes)} since '
          '${previous.date} (volumes are never deleted by this command)',
        );
      }
    }
    var warned = false;
    if (freeAfter != null && freeAfter < limits.freeWarnBytes) {
      needsUser.add(
        'free space ${diskcareBytes(freeAfter)} is below '
        '${diskcareBytes(limits.freeWarnBytes)}',
      );
      final store = attention;
      if (!dryRun && store != null) {
        try {
          store.post(
            id: 'diskcare-${today.replaceAll('-', '')}-free',
            title:
                'Disk space low on ${Platform.localHostname.split('.').first}:'
                ' ${diskcareBytes(freeAfter)} free',
            text:
                '`buildkit :diskcare` measured ${diskcareBytes(freeAfter)} '
                'free after its cleaning, below the limit of '
                '${diskcareBytes(limits.freeWarnBytes)}.\n\n'
                'What grew most since the day before:\n'
                '${[for (final e in diskcareGrowth(before, previous).take(5)) '- ${e.key}: ${diskcareBytes(e.value)}'].join('\n')}\n\n'
                'Run `buildkit :diskcare --dry-run` for the full report.',
          );
          warned = true;
        } on Object {
          // An item for today is there already.
        }
      }
    }

    if (!dryRun) {
      history.record(DiskcareDay(date: today, places: after, free: freeAfter));
      history.save(historyFile);
    }
    return DiskcareReport(
      date: today,
      dryRun: dryRun,
      before: before,
      after: after,
      previous: previous,
      freeBefore: freeBefore,
      freeAfter: freeAfter,
      actions: reportedActions,
      failures: failures,
      needsUser: needsUser,
      warned: warned,
    );
  }

  Future<Map<String, int>> _folderSizes(DiskcareScan scan, String? goCache) =>
      system.sizes([
        ...scan.ztmps,
        ...scan.buildFolders,
        ...scan.dartToolFolders,
        ...scan.rustTargets,
        ...scan.binariesGits,
        ?goCache,
      ]);

  Future<Map<String, int>> _measureScan(
    DiskcareScan scan,
    String? goCache,
  ) async => _measure(scan, await _folderSizes(scan, goCache), goCache);

  Future<String?> _goCache() async {
    final r = await system.run('go', ['env', 'GOCACHE']);
    final path = r.stdout.trim();
    return r.ok && path.isNotEmpty ? path : null;
  }

  Future<Map<String, int>> _measure(
    DiskcareScan scan,
    Map<String, int> sizes,
    String? goCache,
  ) async {
    int sum(List<String> paths) => paths.fold(0, (s, x) => s + (sizes[x] ?? 0));
    final places = <String, int>{
      'ztmp': sum(scan.ztmps),
      'build': sum(scan.buildFolders),
      'dart-tool': sum(scan.dartToolFolders),
      'rust-target': sum(scan.rustTargets),
      'tom-binaries-git': sum(scan.binariesGits),
      'go-cache': goCache == null ? 0 : sizes[goCache] ?? 0,
    };
    final df = await system.run('docker', [
      'system',
      'df',
      '--format',
      '{{.Type}}\t{{.Size}}',
    ]);
    if (df.ok) {
      for (final line in df.stdout.split('\n')) {
        final f = line.split('\t');
        if (f.length < 2) continue;
        final key = switch (f[0]) {
          'Images' => 'docker-images',
          'Local Volumes' => 'docker-volumes',
          'Build Cache' => 'docker-build-cache',
          _ => null,
        };
        if (key != null) places[key] = parseDockerSize(f[1]);
      }
    }
    final home = this.home;
    if (home != null) {
      final extra = {
        'docker-raw': p.join(
          home,
          'Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw',
        ),
        'backups-bigbeast': p.join(home, 'Backups', 'bigbeast'),
      };
      final s = await system.sizes(extra.values.toList());
      for (final e in extra.entries) {
        places[e.key] = s[e.value] ?? 0;
      }
    }
    return places;
  }
}

/// The growth of each place of [now] since [previous], largest first;
/// empty without a previous day.
List<MapEntry<String, int>> diskcareGrowth(
  Map<String, int> now,
  DiskcareDay? previous,
) {
  if (previous == null) return const [];
  return [
    for (final e in now.entries)
      if (previous.places.containsKey(e.key))
        MapEntry(e.key, e.value - previous.places[e.key]!),
  ]..sort((a, b) => b.value.compareTo(a.value));
}

/// Bytes of a Docker size (`12.73GB`, `341.2MB`, `0B`).
int parseDockerSize(String text) {
  final m = RegExp(r'([\d.]+)\s*([kKMGT]?B)').firstMatch(text.trim());
  if (m == null) return 0;
  final n = double.tryParse(m[1]!) ?? 0;
  const unit = {
    'B': 1,
    'kB': 1000,
    'KB': 1000,
    'MB': 1000000,
    'GB': 1000000000,
    'TB': 1000000000000,
  };
  return (n * (unit[m[2]] ?? 1)).round();
}

/// Runs `:diskcare`.
class DiskcareExecutor extends CommandExecutor {
  DiskcareExecutor({this.out, this.system, this.historyFile, this.attention});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// The machine (tests); default [LocalDiskcareSystem].
  final DiskcareSystem? system;

  /// The history (tests); default `~/.tom/diskcare/history.json`.
  final String? historyFile;

  /// The Needs-attention store (tests); default `TOM_ATTENTION_DIR`, else
  /// `~/.tom/attention`.
  final AttentionStore? attention;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':diskcare walks the tree itself',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final o = args.optionsFor(diskcareCommandName);
    final dryRun = args.flagFor(diskcareCommandName, 'dry-run');
    final asJson = o['json'] == true;
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findTomRootOrNull(start) ?? start;
    final home = Platform.environment['HOME'] ?? '';
    final report = await Diskcare(
      root: root,
      system: system ?? LocalDiskcareSystem(),
      historyFile:
          historyFile ?? p.join(home, '.tom', 'diskcare', 'history.json'),
      attention:
          attention ??
          AttentionStore(
            folder: attentionFolderFrom(Platform.environment),
            script: 'buildkit :diskcare',
          ),
      home: home.isEmpty ? null : home,
    ).run(dryRun: dryRun);
    sink.write(
      asJson
          ? '${const JsonEncoder.withIndent('  ').convert(report.toJson())}\n'
          : report.toText(),
    );
    if (report.failures.isNotEmpty) {
      return const ToolResult.failure(
        ':diskcare: a deletion failed',
        exitCode: 1,
      );
    }
    return const ToolResult.success();
  }
}

/// The Tom root above [start] (`.tom/tom_root.yaml`); null when there is
/// none.
String? findTomRootOrNull(String start) {
  var dir = p.normalize(start);
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}
