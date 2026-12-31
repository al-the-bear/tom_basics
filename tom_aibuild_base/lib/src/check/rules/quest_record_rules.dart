/// The quest-record rules, on the AI-state repository (`_ai`): what a quest
/// owes when its todos close. Ported from the agent container's
/// `_bin/check_quest_records.py`.
///
/// - `quests.records`: every archived todo of the quests named (`quests`,
///   default webwork) left its two records — a dated heading of
///   `progress.<quest>.md` covering its `completed_date` (a date or a range,
///   `## 2026-10-04 – 10-05`, or the date opening the heading's first
///   parentheses), and, from `since` on, a dated section of
///   `quest_documentation_update.<quest>.md`, dated on or after it, that names
///   the todo (its base id as a word, an id range covering it, or a shorthand
///   resolved against a longer stem of the section). Also: the archive's
///   newest date later than the log's newest (`.lag`), an archived todo that
///   is not completed (`.status`).
/// - `quests.short-descriptions`: every active quest (an
///   `overview.<id>.md` not declaring itself retired, merged, archived or
///   superseded) has its `short_description.<id>.md`, and a quest whose
///   `quest.yaml` lists `repositories:` names them on a `**Repositories:**`
///   line, in the record's order, each by its repository name (its url's last
///   segment in the composed `repos.yaml` view; `.` the root's).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart' show ReposManifest;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../pom/todo_file_read.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;

final _dated = RegExp(
  r'^## (\d{4})-(\d{2})-(\d{2})'
  r'(?:\s*[–→—-]\s*(?:(\d{4})-)?(\d{2})-(\d{2}))?',
);
final _datedParen = RegExp(
  r'^## [^(\n]*\((\d{4})-(\d{2})-(\d{2})'
  r'(?:[^–→—)]*?[–→—]\s*(?:(\d{4})-)?(\d{2})-(\d{2}))?',
);
final _range = RegExp(
  r'`?\b([a-z]+)(\d+)`?\s*(?:–|—|-|\.\.)\s*`?([a-z]*)(\d+)\b`?',
);
final _groupBase = RegExp(r'^(\d+[A-Za-z]*_[A-Za-z][A-Za-z0-9]*)');
final _groupWord = RegExp(
  r'(?<![A-Za-z0-9_])\d+[A-Za-z]*_[A-Za-z][A-Za-z0-9]*',
);
const _maxRange = 300;

/// A dated `## ` section: its first and last date and its text.
typedef DatedSection = ({DateTime start, DateTime end, String text});

/// Every dated `## ` section of [text], heading included.
List<DatedSection> datedSections(String text) {
  final out = <DatedSection>[];
  DateTime? start, end;
  StringBuffer? body;
  void close() {
    if (body != null) out.add((start: start!, end: end!, text: '$body'));
    body = null;
  }

  for (final line in text.split('\n')) {
    final m = _dated.firstMatch(line) ?? _datedParen.firstMatch(line);
    if (m != null) {
      close();
      int g(int i) => int.parse(m.group(i)!);
      start = DateTime.utc(g(1), g(2), g(3));
      final e = m.group(5) != null
          ? DateTime.utc(m.group(4) == null ? g(1) : g(4), g(5), g(6))
          : start;
      end = e.isBefore(start) ? start : e;
      body = StringBuffer(line);
    } else if (line.startsWith('## ') || line.startsWith('# ')) {
      close();
    } else {
      body?.write('\n$line');
    }
  }
  close();
  return out;
}

/// The base id of a todo id: `woneqrc9` for `woneqrc9_ajfl-...`, the group
/// kept for a numbered group's todo (`02a_woneb1`).
String todoBaseId(String id) =>
    _groupBase.firstMatch(id)?.group(1) ?? id.split(RegExp('[_-]')).first;

/// Every base id a section [text] names: its words, its ranges expanded, its
/// shorthand ids resolved.
Set<String> namedIds(String text) {
  final ids = {
    for (final m in RegExp('[A-Za-z][A-Za-z0-9]*').allMatches(text))
      m.group(0)!,
    for (final m in _groupWord.allMatches(text)) m.group(0)!,
  };
  for (final m in _range.allMatches(text)) {
    final stem = m.group(1)!, short = m.group(3)!;
    if (short.isNotEmpty && !stem.endsWith(short)) continue;
    final lo = int.parse(m.group(2)!), hi = int.parse(m.group(4)!);
    if (lo <= hi && hi <= lo + _maxRange) {
      for (var n = lo; n <= hi; n++) {
        ids.add('$stem$n');
      }
    }
  }
  final stems = {
    for (final m in RegExp(r'\b([a-z]{3,})\d+\b').allMatches(text)) m.group(1)!,
  };
  for (final m in RegExp(r'`([a-z]{1,2})(\d+)`').allMatches(text)) {
    final short = m.group(1)!;
    final owners = [
      for (final s in stems)
        if (s.endsWith(short) && s != short) s,
    ];
    if (owners.length == 1) ids.add('${owners.single}${m.group(2)}');
  }
  return ids;
}

DateTime? _date(Object? value) {
  if (value == null) return null;
  final d = DateTime.tryParse('$value'.trim());
  return d == null ? null : DateTime.utc(d.year, d.month, d.day);
}

String _day(DateTime d) => d.toIso8601String().substring(0, 10);

/// The gaps of one quest: `(code, message)`. [archive] the archived todos,
/// [since] the documentation-update floor.
List<(String, String)> questRecordGaps(
  List<Map<Object?, Object?>> archive,
  String progressText,
  String docsText,
  DateTime since,
) {
  final progress = datedSections(progressText);
  final docs = [
    for (final s in datedSections(docsText))
      (end: s.end, ids: namedIds(s.text)),
  ];
  final out = <(String, String)>[];
  DateTime? newest;
  for (final todo in archive) {
    final id = '${todo['id']}';
    final done = _date(todo['completed_date']);
    if (todo['status'] != 'completed') {
      out.add((
        'status',
        '$id is archived with status ${todo['status']}'
            '${done == null ? '' : ' and completed_date ${_day(done)}'} — the '
            'archive holds completed todos',
      ));
      continue;
    }
    if (done == null) continue;
    if (newest == null || done.isAfter(newest)) newest = done;
    if (!progress.any((s) => !done.isBefore(s.start) && !done.isAfter(s.end))) {
      out.add((
        'no-progress',
        '$id (completed ${_day(done)}): no progress heading covers that date',
      ));
    }
    if (!done.isBefore(since)) {
      final base = todoBaseId(id);
      if (!docs.any((d) => !d.end.isBefore(done) && d.ids.contains(base))) {
        out.add((
          'no-doc-update',
          '$id (completed ${_day(done)}): no documentation-update section '
              'dated ${_day(done)} or later names it',
        ));
      }
    }
  }
  final newestProgress = progress.isEmpty
      ? null
      : progress.map((s) => s.end).reduce((a, b) => a.isAfter(b) ? a : b);
  if (newest != null &&
      (newestProgress == null || newest.isAfter(newestProgress))) {
    out.add((
      'lag',
      'the archive\'s newest completed_date ${_day(newest)} is later than the '
          'progress log\'s newest entry '
          '${newestProgress == null ? '(none)' : _day(newestProgress)}',
    ));
  }
  return out;
}

const _aiTarget = RuleTarget(repositoryKinds: {'ai'});

/// `quests.records`.
class QuestRecordsRule extends CheckRule {
  const QuestRecordsRule();

  @override
  String get id => 'quests.records';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every archived todo left its progress and documentation-update entries';

  @override
  String get rationale =>
      'a quest\'s progress log and documentation-update record are written by '
      'hand when a todo closes; both were found missing after the fact '
      '(_bin/check_quest_records.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => _aiTarget;

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      'quests/*/todos-archived.*.todo.yaml',
      'quests/*/progress.*.md',
      'quests/*/quest_documentation_update.*.md',
    ],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'quests',
      defaultValue: ['webwork'],
      description: 'The quests held to their records.',
      levels: {ConfigOrigin.workspace, ConfigOrigin.repository},
    ),
    RuleParameter(
      'since',
      defaultValue: '2026-09-30',
      description:
          'The documentation-update floor (YYYY-MM-DD): before it no refresh '
          'named the todos it covered.',
      levels: {ConfigOrigin.workspace, ConfigOrigin.repository},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final since =
        _date(context.parameters['since']) ?? DateTime.utc(2026, 9, 30);
    final out = <RuleFinding>[];
    for (final quest in stringList(context.parameters['quests'], const [])) {
      final dir = '${prefix}quests/$quest';
      final archiveFile = '$dir/todos-archived.$quest.todo.yaml';
      final progressFile = '$dir/progress.$quest.md';
      final docsFile = '$dir/quest_documentation_update.$quest.md';
      // A repository without the quest (another AI-state clone) owes none.
      if (!Directory(s.absolute(dir)).existsSync()) continue;
      final texts = [archiveFile, progressFile, docsFile].map(s.text).toList();
      if (texts.contains(null)) {
        throw RuleCannotRun(
          '$quest lacks one of its archive, progress log and '
          'documentation-update record',
        );
      }
      // The archive through the POM's load: its raw todo mappings.
      final archived = PomTodoFile.parse(texts[0]!, path: archiveFile);
      final unreadable = archived.parseError;
      if (unreadable != null) {
        throw RuleCannotRun('$archiveFile does not read: $unreadable');
      }
      final archive = archived.rawTodos;
      for (final (code, message) in questRecordGaps(
        archive,
        texts[1]!,
        texts[2]!,
        since,
      )) {
        out.add(
          RuleFinding(
            'quests.records.$code',
            '$quest: $message',
            file: switch (code) {
              'no-doc-update' => docsFile,
              'status' => archiveFile,
              _ => progressFile,
            },
            evidence: message.split(' ').first,
          ),
        );
      }
    }
    return out;
  }
}

final _statusLine = RegExp(r'^\s*\*\*Status:\*\*\s*(.+)$', multiLine: true);
final _retired = RegExp(
  r'\b(RETIRED|MERGED INTO|ARCHIVED|SUPERSEDED)\b',
  caseSensitive: false,
);
final _repositoriesLine = RegExp(
  r'^\*\*Repositories:\*\*(.*)$',
  multiLine: true,
);

/// The repository names of the composed `repos.yaml` view of [tomRoot]:
/// path → its url's last segment without `.git`; `.` the root's.
Map<String, String> repositoryNames(String tomRoot) {
  String name(String url) => url
      .replaceAll(RegExp(r'/+$'), '')
      .split('/')
      .last
      .split(':')
      .last
      .replaceAll(RegExp(r'\.git$'), '');
  final file = File(p.join(tomRoot, 'repos.yaml'));
  if (!file.existsSync()) return const {};
  final ReposManifest view;
  try {
    view = ReposManifest.read(file.path, collectProblems: true);
  } on Object {
    return const {};
  }
  return {
    for (final e in view.entries) e.path: name(e.url),
    '.': name(view.rootUrl),
  };
}

/// The `**Repositories:**` line a quest listing [repositories] carries.
String? repositoriesLine(
  List<String> repositories,
  Map<String, String> names,
) => repositories.isEmpty
    ? null
    : '**Repositories:** ${[for (final r in repositories) '`${names[r] ?? p.posix.basename(r)}`'].join(', ')}';

/// `quests.short-descriptions`.
class QuestShortDescriptionsRule extends CheckRule {
  const QuestShortDescriptionsRule();

  @override
  String get id => 'quests.short-descriptions';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every active quest has its short description, naming its repositories';

  @override
  String get rationale =>
      'the quest lists and tomAi_listQuests show short_description.<id>.md; '
      'its **Repositories:** line follows the quest record '
      '(_bin/check_quest_records.py --short-descriptions)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => _aiTarget;

  /// It reads the composed repos.yaml view: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      'quests/*/overview.*.md',
      'quests/*/short_description.*.md',
      'quests/*/quest.yaml',
    ],
    deterministic: false,
  );

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final dir = Directory(p.join(s.absolute(context.scope.path), 'quests'));
    if (!dir.existsSync()) return const [];
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final names = repositoryNames(s.tomRoot);
    final out = <RuleFinding>[];
    final quests = [
      for (final d in dir.listSync().whereType<Directory>()) p.basename(d.path),
    ]..sort();
    for (final quest in quests) {
      if (quest == 'default' || quest.startsWith('.')) continue;
      final folder = '${prefix}quests/$quest';
      final overview = s.text('$folder/overview.$quest.md');
      if (overview == null) continue;
      final status = _statusLine.firstMatch(overview)?.group(1);
      if (status != null && _retired.hasMatch(status)) continue;
      final shortFile = '$folder/short_description.$quest.md';
      final short = s.text(shortFile);
      if (short == null) {
        out.add(
          RuleFinding(
            'quests.short-descriptions.missing',
            '$quest has no short_description.$quest.md (a `# <Name> '
                '(`$quest`)` title, 2-4 sentences, a `**State:**` line)',
            file: '$folder/overview.$quest.md',
            evidence: quest,
          ),
        );
        continue;
      }
      Object? record;
      try {
        record = loadYaml(s.text('$folder/quest.yaml') ?? '');
      } on YamlException {
        record = null;
      }
      final repos = record is Map && record['repositories'] is List
          ? [
              for (final r in record['repositories'] as List)
                if (r is String) r,
            ]
          : const <String>[];
      final expected = repositoriesLine(repos, names);
      final found = _repositoriesLine.firstMatch(short)?.group(0)?.trimRight();
      if (found == expected) continue;
      out.add(
        RuleFinding(
          'quests.short-descriptions.repositories',
          '$quest: the short description has '
              '${found ?? 'no **Repositories:** line'}; its quest.yaml asks '
              'for ${expected ?? 'no such line (it lists no repositories)'}',
          file: shortFile,
          evidence: quest,
        ),
      );
    }
    return out;
  }
}
