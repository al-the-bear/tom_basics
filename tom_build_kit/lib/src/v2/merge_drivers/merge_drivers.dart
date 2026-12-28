/// The six `_ai` merge drivers in Dart (build_tom 04_wst3, decision
/// DP-part-bootstrap-5 (a): one Dart implementation, called as a process):
/// `ai-yaml-smart`, `ai-block-history`, `ai-trail`, `ai-history-json`,
/// `ai-history-md`, `ai-md-sections`. Ported from al_the_bear's TypeScript
/// drivers (`.claude/skills/_lib/merge_drivers/ts/`, the bundle
/// `tom_binaries/merge_drivers/ai_merge_drivers.cjs`), with their results on
/// the same fixtures. Git runs them as
/// `buildkit :merge-driver <driver> %O %A %B %L %P`, as it runs the two L1
/// drivers of build artefacts (`merge_l1.dart`).
library;

import 'dart:io';

import 'merge_block_history.dart';
import 'merge_common.dart';
import 'merge_history_json.dart';
import 'merge_history_md.dart';
import 'merge_l1.dart';
import 'merge_md_sections.dart';
import 'merge_trail.dart';
import 'merge_yaml_smart.dart';

export 'merge_common.dart' show MergeOutcome, MergeSides;

/// A driver: the merge of two sides.
typedef MergeDriver = MergeOutcome Function(MergeSides sides);

/// The drivers by the names `.gitattributes` binds files to, in the order
/// the registration and the probe walk them.
final Map<String, MergeDriver> aiMergeDrivers = {
  'ai-yaml-smart': mergeYamlSmart,
  'ai-block-history': mergeBlockHistory,
  'ai-trail': mergeTrail,
  'ai-history-json': mergeHistoryJson,
  'ai-history-md': mergeHistoryMd,
  'ai-md-sections': mergeMdSections,
};

/// The `merge.<driver>.name` git shows.
const Map<String, String> aiMergeDriverTitles = {
  'ai-yaml-smart': 'AI state YAML smart merge',
  'ai-block-history': 'AI compacted_history.md block merge',
  'ai-trail': 'AI trail block/timestamp merge',
  'ai-history-json': 'AI history.json timestamp merge',
  'ai-history-md': 'AI history.md timestamp merge',
  'ai-md-sections': 'AI Markdown merge by ## section',
};

/// Every merge driver buildkit runs, in the order the registration and the
/// probe walk them: the six `_ai` drivers, then the two L1 drivers.
final List<String> mergeDriverNames = [
  ...aiMergeDrivers.keys,
  ...l1MergeDriverTitles.keys,
];

/// The `merge.<driver>.name` git shows, for every driver.
const Map<String, String> mergeDriverTitles = {
  ...aiMergeDriverTitles,
  ...l1MergeDriverTitles,
};

/// Merge two texts with [driver].
MergeOutcome mergeWith(String driver, MergeSides sides) =>
    aiMergeDrivers[driver]!(sides);

/// A side's text as Python's `Path.read_text()` gives it (`\r\n` and `\r`
/// read as `\n`); null when the file is missing or unreadable.
String? readSide(String file) {
  final String text;
  try {
    text = File(file).readAsStringSync();
  } on FileSystemException {
    return null;
  }
  return text.replaceAll(RegExp('\r\n?'), '\n');
}

/// Run [driver] as git does: %O %A %B %P; the result written to %A with LF
/// line endings. Answers the exit code (0 merged, 1 git keeps its conflict
/// markers) and the message for stderr.
({int code, String? message}) runMergeDriverOnFiles(
  String driver,
  String ancestor,
  String ours,
  String theirs, [
  String display = '',
]) {
  final outcome = mergeWith(
    driver,
    MergeSides(
      ancestor: readSide(ancestor),
      ours: readSide(ours),
      theirs: readSide(theirs),
      display: display,
    ),
  );
  switch (outcome) {
    case MergeFail(:final message):
      return (code: 1, message: message);
    case MergeMerged(:final text):
      File(ours).writeAsStringSync(text);
      return (code: 0, message: null);
    case MergeConflicted(:final text):
      File(ours).writeAsStringSync(text);
      return (
        code: 1,
        message:
            '$display: sections changed on both sides - conflict markers '
            'written',
      );
    case MergeKeep():
      return (code: 0, message: null);
  }
}

/// The command line of a driver as git runs it: `<driver> %O %A %B %L %P`
/// ([argv] without the command). Answers the exit code; messages go to
/// [stderr].
int mergeDriverCliMain(List<String> argv, void Function(String) stderr) {
  final driver = argv.isEmpty ? '' : argv.first;
  final l1 = runL1MergeDriver(driver, argv.skip(1).toList());
  if (l1 != null) return l1;
  if (!aiMergeDrivers.containsKey(driver)) {
    stderr(
      'merge-driver: the first argument is the driver: '
      '${mergeDriverNames.join(', ')}',
    );
    return 1;
  }
  if (argv.length < 6) {
    stderr('$driver: expected 5 args (%O %A %B %L %P)');
    return 1;
  }
  try {
    final r = runMergeDriverOnFiles(driver, argv[1], argv[2], argv[3], argv[5]);
    if (r.message != null) stderr(r.message!);
    return r.code;
  } on Object catch (e) {
    stderr('$driver: $e');
    return 1;
  }
}
