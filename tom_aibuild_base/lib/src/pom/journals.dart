/// The POM's journals and the records written as Markdown entries: the host
/// trail (`history/trail.<host>.md`) and the Q&A journal
/// (`qa.<host>.<quest>.md`), both append-only with one writer per host; the
/// Q&A trail (`question_and_answers/*.qa.yaml`, one file per entry, written
/// atomically by the host that made it); and the read side of the curated
/// memory, the memory candidates and the review records.
///
/// Each file is parsed by its entry grammar (the definition's doc comments,
/// `tom_aiom_definition/lib/src/pom/journals.dart`) into the JSON form of
/// its entries, and each entry checked with the generated class of
/// `tom_aiom_dart`. The readers are strict: a line the grammar does not
/// allow is refused (`parse`), an entry the generated class refuses with the
/// class's code at `/entries/<n>/...`. The writers write what the extension
/// writes (`hostTrail.ts`, `qaJournal.ts`, `qaTrail.ts`), byte for byte.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart';
import 'package:yaml/yaml.dart';

import 'record_files.dart' show writeFileAtomic;
import 'yaml_document_edit.dart' show renderYamlDocument;

/// A journal or record the POM's reader refuses: the [code] and the JSON
/// Pointer [pointer] of the entry or field, the same in every language.
class PomReadException implements Exception {
  const PomReadException(this.code, this.pointer, this.message);

  final String code;
  final String pointer;
  final String message;

  @override
  String toString() => 'PomReadException($code at "$pointer": $message)';
}

/// The lines of [text]: a leading BOM dropped, `\r\n` read as `\n`.
List<String> journalLines(String text) =>
    (text.startsWith('\u{FEFF}') ? text.substring(1) : text)
        .replaceAll('\r\n', '\n')
        .split('\n');

Never _parse(String pointer, String message) =>
    throw PomReadException('parse', pointer, message);

Map<String, Object?> _checked(
  Map<String, Object?> json,
  String at,
  Map<String, Object?> Function(Map<String, Object?>) read,
) {
  try {
    return read(json);
  } on AiomFormatException catch (e) {
    throw PomReadException(e.code, '$at${e.path}', e.message);
  }
}

Map<String, Object?> _valid(
  Map<String, Object?> json,
  List<AiomIssue> issues,
  String at,
) {
  if (issues.isNotEmpty) {
    throw PomReadException(
      issues.first.code,
      '$at${issues.first.path}',
      issues.first.message,
    );
  }
  return json;
}

// ── The host trail ───────────────────────────────────────────────────────────

const _trailMark = '<!--tom-trail-';
const _trailTurnPrefix = '${_trailMark}turn ';
const _trailPrompt = '${_trailMark}prompt-->';
const _trailAnswer = '${_trailMark}answer-->';
const _trailEnd = '${_trailMark}end-->';
final _trailHead = RegExp(r'^<!--tom-trail-turn (\{.*\})-->$');
final _trailEscaped = RegExp(r'^(\\*)<!--tom-trail-');
const _trailKeys = ['id', 'time', 'host', 'session', 'profile', 'model'];

String _trailUnescape(String line) =>
    _trailEscaped.hasMatch(line) && line.startsWith(r'\')
    ? line.substring(1)
    : line;

String _trailEscape(String text) => [
  for (final l in text.split('\n')) _trailEscaped.hasMatch(l) ? '\\$l' : l,
].join('\n');

/// The file name of [host]'s trail.
String hostTrailFileName(String host) => 'trail.$host.md';

/// A host trail file as `{entries: [HostTrailEntry]}`.
Map<String, Object?> parseHostTrail(String text) {
  final lines = journalLines(text);
  final entries = <Object?>[];
  var i = 0;
  while (i < lines.length) {
    final m = _trailHead.firstMatch(lines[i]);
    if (m == null) {
      if (lines[i].trim().isNotEmpty) {
        _parse('', 'line ${i + 1}: a line outside an entry block');
      }
      i++;
      continue;
    }
    final at = '/entries/${entries.length}';
    Object? head;
    try {
      head = jsonDecode(m.group(1)!);
    } on FormatException {
      _parse(at, 'line ${i + 1}: the header JSON does not parse');
    }
    if (head is! Map) _parse(at, 'line ${i + 1}: the header is no JSON object');
    var j = i + 1;
    while (j < lines.length &&
        lines[j] != _trailPrompt &&
        !lines[j].startsWith(_trailTurnPrefix)) {
      j++;
    }
    if (j >= lines.length || lines[j] != _trailPrompt) {
      _parse(at, 'line ${i + 1}: no prompt marker');
    }
    j++;
    final prompt = <String>[];
    while (j < lines.length &&
        lines[j] != _trailAnswer &&
        lines[j] != _trailEnd &&
        !lines[j].startsWith(_trailTurnPrefix)) {
      prompt.add(_trailUnescape(lines[j++]));
    }
    if (j >= lines.length || lines[j] != _trailAnswer) {
      _parse(at, 'line ${i + 1}: no answer marker');
    }
    j++;
    final answer = <String>[];
    while (j < lines.length &&
        lines[j] != _trailEnd &&
        !lines[j].startsWith(_trailTurnPrefix)) {
      answer.add(_trailUnescape(lines[j++]));
    }
    if (j >= lines.length || lines[j] != _trailEnd) {
      _parse(at, 'line ${i + 1}: no end marker');
    }
    final json = <String, Object?>{
      for (final k in _trailKeys)
        if (head[k] is String) k: head[k],
      'prompt': prompt.join('\n'),
      'answer': answer.join('\n'),
    };
    entries.add(
      _checked(json, at, (j) {
        final e = HostTrailEntry.fromJson(j);
        return _valid(e.toJson(), e.validate(), at);
      }),
    );
    i = j + 1;
  }
  return {'entries': entries};
}

/// One turn as its block, ending in a newline, with a blank line after it
/// (the extension's `formatHostTrailTurn`).
String formatHostTrailEntry(HostTrailEntry entry) {
  final head = <String, Object?>{
    'id': entry.id,
    'time': entry.time,
    'host': entry.host,
    'session': entry.session,
    'profile': entry.profile,
    'model': entry.model,
  };
  // `--` cannot end the comment early.
  final json = jsonEncode(head).replaceAll('--', r'--');
  final title = [
    entry.time,
    entry.session,
    entry.model,
  ].where((x) => x.isNotEmpty).join(' · ');
  return [
    '$_trailTurnPrefix$json-->',
    '### ${title.replaceAll('\n', ' ')}',
    _trailPrompt,
    _trailEscape(entry.prompt),
    _trailAnswer,
    _trailEscape(entry.answer),
    _trailEnd,
    '',
    '',
  ].join('\n');
}

/// Appends [entry] to its host's trail in [questFolder]
/// (`history/trail.<host>.md`), the folder created when missing: append
/// only, one writer per host. Answers the file.
String appendHostTrailEntry(String questFolder, HostTrailEntry entry) {
  final issues = entry.validate();
  if (issues.isNotEmpty) {
    throw PomReadException(
      issues.first.code,
      issues.first.path,
      issues.first.message,
    );
  }
  final file = p.join(questFolder, 'history', hostTrailFileName(entry.host));
  Directory(p.dirname(file)).createSync(recursive: true);
  File(file).writeAsStringSync(
    formatHostTrailEntry(entry),
    mode: FileMode.append,
    flush: true,
  );
  return file;
}

// ── The Q&A journal ──────────────────────────────────────────────────────────

final _qaMeta = RegExp(r'^<!-- qa (\{.*\}) -->$');
final _qaSection = RegExp(r'^#### (.+)$');
final _qaQuestion = RegExp(r'^Question (\d+)$');
const _qaStrings = [
  'id',
  'kind',
  'time',
  'host',
  'session',
  'run',
  'queueItemId',
  'tool',
  'title',
  'questionId',
  'source',
  'answerId',
];
const _qaLists = ['choices', 'suggestedPrompts', 'suggestedTodos'];

String _qaUnquote(String line) => line == '>'
    ? ''
    : (line.startsWith('> ') ? line.substring(2) : line.substring(1));

/// The journal's file name for [host].
String qaJournalFileName(String quest, String host) => 'qa.$host.$quest.md';

/// A Q&A journal as `{entries: [QaJournalEntry]}`; [host] (the file name's)
/// fills an entry without one.
Map<String, Object?> parseQaJournal(String text, {String host = ''}) {
  final blocks = <Map<String, Object?>>[];
  Map<String, Object?>? current;
  String? label;
  List<String>? content;

  void close() {
    final block = current;
    final l = label;
    final c = content;
    if (block != null && l != null && c != null) {
      final value = c.join('\n');
      final q = _qaQuestion.firstMatch(l);
      if (q != null) {
        final questions = (block['questions'] as List<Object?>?) ?? <Object?>[];
        final n = int.parse(q.group(1)!) - 1;
        while (questions.length <= n) {
          questions.add(null);
        }
        questions[n] = value;
        block['questions'] = questions;
      } else if (l == 'Answer') {
        block['answer'] = value;
      } else if (l == "User's question") {
        block['userQuestion'] = value;
      } else if (l == 'Details') {
        block['details'] = value;
      }
    }
    label = null;
    content = null;
  }

  final lines = journalLines(text);
  for (var n = 0; n < lines.length; n++) {
    final line = lines[n];
    final m = _qaMeta.firstMatch(line);
    if (m != null) {
      close();
      Object? meta;
      try {
        meta = jsonDecode(m.group(1)!);
      } on FormatException {
        _parse(
          '/entries/${blocks.length}',
          'line ${n + 1}: the metadata JSON does not parse',
        );
      }
      if (meta is! Map) {
        _parse(
          '/entries/${blocks.length}',
          'line ${n + 1}: the metadata is no JSON object',
        );
      }
      final block = <String, Object?>{
        for (final k in _qaStrings)
          if (meta[k] is String) k: meta[k],
        for (final k in _qaLists)
          if (meta[k] is List)
            k: [
              for (final x in meta[k] as List)
                if (x is String) x,
            ],
      };
      if ((block['host'] as String? ?? '').isEmpty) block['host'] = host;
      blocks.add(block);
      current = block;
      continue;
    }
    if (current == null) continue;
    final s = _qaSection.firstMatch(line);
    if (s != null) {
      close();
      label = s.group(1)!.trim();
      content = [];
      continue;
    }
    if (label == null) continue;
    if (line.startsWith('>')) {
      content!.add(_qaUnquote(line));
      continue;
    }
    if (line.trim().isEmpty && content!.isEmpty) continue;
    close();
  }
  close();
  final entries = <Object?>[];
  for (final (i, b) in blocks.indexed) {
    if (b['questions'] case final List<Object?> qs) {
      b['questions'] = [for (final q in qs) q ?? ''];
    }
    final at = '/entries/$i';
    entries.add(
      _checked(b, at, (j) {
        final e = QaJournalEntry.fromJson(j);
        return _valid(e.toJson(), e.validate(), at);
      }),
    );
  }
  return {'entries': entries};
}

/// The preamble written once, when a host's journal file is created.
String qaJournalHeader(String quest, String host) => [
  '# Q&A — $quest ($host)',
  '',
  'The questions asked of the user on $host with the answers, the answers agents gave',
  'with tomAi_answerUser and the process decisions, one block each, appended in time order.',
  "The Q&A editor (`@T: Questions and Answers`) shows every host's journal of the quest together.",
  '',
  '',
].join('\n');

const _qaKindLabel = {
  'question': 'Question',
  'answer': 'Answer',
  'answerGiven': 'Answer given',
  'decision': 'Process decision',
};

String _oneLine(String? text, [int max = 160]) {
  final t = (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > max ? '${t.substring(0, max - 1)}…' : t;
}

List<String> _qaQuote(String text) => [
  for (final l
      in text
          .replaceAll('\r\n', '\n')
          .replaceAll(RegExp(r'\n+$'), '')
          .split('\n'))
    l.isNotEmpty ? '> $l' : '>',
];

List<String> _qaSectionLines(String label, String text) => [
  '#### $label',
  '',
  ..._qaQuote(text),
  '',
];

/// One appendable block of [entry], ending in a blank line (the extension's
/// `formatQaBlock`).
String formatQaJournalEntry(QaJournalEntry entry) {
  final j = entry.toJson();
  String? s(String k) =>
      j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : null;
  List<String> l(String k) => [for (final x in j[k] as List? ?? const []) '$x'];
  final meta = <String, Object?>{
    'id': j['id'],
    'kind': j['kind'],
    'time': j['time'],
    'host': j['host'],
    for (final k in const [
      'session',
      'run',
      'queueItemId',
      'tool',
      'title',
      'choices',
      'questionId',
      'source',
      'answerId',
      'suggestedPrompts',
      'suggestedTodos',
    ])
      if (j[k] is List ? l(k).isNotEmpty : s(k) != null) k: j[k],
  };
  final json = jsonEncode(meta).replaceAll('<', r'<').replaceAll('>', r'>');
  final title = s('title');
  final lines = [
    '<!-- qa $json -->',
    '### ${j['time']} · ${_qaKindLabel[j['kind']] ?? j['kind']}'
        '${title == null ? '' : ': ${_oneLine(title)}'}',
    '',
  ];
  final facts = [
    if (s('tool') != null) '**Tool:** `${s('tool')}`',
    if (s('session') != null) '**Session:** ${s('session')}',
    if (s('run') != null) '**Run:** ${s('run')}',
    if (s('queueItemId') != null) '**Queue item:** ${s('queueItemId')}',
    if (s('questionId') != null) '**Answers:** ${s('questionId')}',
    if (s('source') != null) '**Via:** ${s('source')}',
  ];
  if (facts.isNotEmpty) lines.add('- ${facts.join(' · ')}');
  if (l('choices').isNotEmpty) {
    lines.add(
      '- **Choices:** ${l('choices').map((c) => _oneLine(c, 80)).join(' / ')}',
    );
  }
  if (l('suggestedPrompts').isNotEmpty) {
    lines.add(
      '- **Suggested prompts:** '
      '${l('suggestedPrompts').map((c) => _oneLine(c, 80)).join(' / ')}',
    );
  }
  if (l('suggestedTodos').isNotEmpty) {
    lines.add(
      '- **Suggested todos:** '
      '${l('suggestedTodos').map((c) => _oneLine(c, 120)).join(' / ')}',
    );
  }
  if (lines.length > 3) lines.add('');
  final questions = l('questions');
  for (var i = 0; i < questions.length; i++) {
    lines.addAll(_qaSectionLines('Question ${i + 1}', questions[i]));
  }
  if (j['userQuestion'] is String) {
    lines.addAll(
      _qaSectionLines("User's question", j['userQuestion'] as String),
    );
  }
  if (j['answer'] is String) {
    lines.addAll(_qaSectionLines('Answer', j['answer'] as String));
  }
  if (j['details'] is String) {
    lines.addAll(_qaSectionLines('Details', j['details'] as String));
  }
  return '${lines.join('\n')}\n';
}

/// Appends [entries] to [host]'s Q&A journal of [quest] in [questFolder],
/// creating it with its header the first time: append only, one writer per
/// host. Answers the file.
String appendQaJournalEntries(
  String questFolder,
  String quest,
  String host,
  List<QaJournalEntry> entries,
) {
  for (final e in entries) {
    final issues = e.validate();
    if (issues.isNotEmpty) {
      throw PomReadException(
        issues.first.code,
        issues.first.path,
        issues.first.message,
      );
    }
  }
  final file = File(p.join(questFolder, qaJournalFileName(quest, host)));
  Directory(questFolder).createSync(recursive: true);
  final head = file.existsSync() ? '' : qaJournalHeader(quest, host);
  file.writeAsStringSync(
    '$head${entries.map(formatQaJournalEntry).join('\n')}\n',
    mode: FileMode.append,
    flush: true,
  );
  return file.path;
}

// ── The Q&A trail ────────────────────────────────────────────────────────────

/// The trail's folder in a quest folder.
const qaTrailFolder = 'question_and_answers';

/// A trail file's extension.
const qaTrailExtension = '.qa.yaml';

/// The schema, relative to the Tom root's `.tom`.
const qaTrailSchema = 'json-schema/ai/qa-trail.schema.json';

/// The description part of a trail file name: at most this many characters.
const qaTrailDescriptionMax = 60;

const _qaTrailOrder = [
  'format',
  'formatVersion',
  'id',
  'kind',
  'status',
  'quest',
  'host',
  'run',
  'session',
  'todo',
  'queueItem',
  'tool',
  'time',
  'title',
  'questions',
  'choices',
  'document',
  'answer',
  'userQuestion',
  'text',
  'suggestedPrompts',
  'suggestedTodos',
];

/// The `$schema` line of a trail file in [dir]: the schema of the Tom root
/// — the nearest folder above the REAL folder (links resolved, e.g. a
/// workspace folder's `_ai` mount) holding `.tom/tom_root.yaml`; a `.tom`
/// without it (such as `~/.tom`) is passed over — written relative to the
/// real folder. Null without a root.
String? qaTrailSchemaLine(String dir) {
  String real;
  try {
    real = Directory(dir).resolveSymbolicLinksSync();
  } on FileSystemException {
    real = p.normalize(p.absolute(dir));
  }
  for (var cur = real; ; cur = p.dirname(cur)) {
    if (File(p.join(cur, '.tom', 'tom_root.yaml')).existsSync()) {
      final rel = p
          .relative(p.join(cur, '.tom', qaTrailSchema), from: real)
          .split(p.separator)
          .join('/');
      return '# yaml-language-server: \$schema=$rel';
    }
    if (p.dirname(cur) == cur) return null;
  }
}

/// [record] with its keys in the trail's fixed order, empty lists and nulls
/// left out.
Map<String, Object?> _orderedQaTrail(Map<String, Object?> record) => {
  for (final k in _qaTrailOrder)
    if (record[k] != null &&
        !(record[k] is List && (record[k] as List).isEmpty))
      k: record[k],
};

/// The text of a trail record's file in [dir] (the extension's
/// `renderQaTrail`): its `$schema` line, then the record as YAML. An
/// explicit [schemaLine] (a file's first line, kept as it is) wins over the
/// one [dir] gives.
String renderQaTrail(QaTrail record, {String? dir, String? schemaLine}) {
  final head = schemaLine ?? (dir == null ? null : qaTrailSchemaLine(dir));
  final body = renderYamlDocument(_orderedQaTrail(record.toJson()));
  return '${head == null ? '' : '$head\n'}$body';
}

String _pad(int n) => '$n'.padLeft(2, '0');

/// `yyyymmdd_hhmmss` of [date] in local time.
String qaTrailTimestamp(DateTime date) {
  final d = date.toLocal();
  return '${d.year}${_pad(d.month)}${_pad(d.day)}_'
      '${_pad(d.hour)}${_pad(d.minute)}${_pad(d.second)}';
}

/// The description part of a trail file name: letters, digits and `-` from
/// [title], at most [qaTrailDescriptionMax]; [fallback] when none is left.
String qaTrailDescription(String title, String fallback) {
  var slug = title
      .replaceAll('ß', 'ss')
      .replaceAll(RegExp('[^A-Za-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.length > qaTrailDescriptionMax) {
    slug = slug.substring(0, qaTrailDescriptionMax);
  }
  slug = slug.replaceAll(RegExp(r'-+$'), '');
  return slug.isEmpty ? fallback : slug;
}

/// Writes [record] into the trail of [questFolder] as a new file of its own
/// (`<yyyymmdd_hhmmss>_<description>.qa.yaml`, never over an existing one:
/// a name taken gets `-2`, `-3`, ...). Answers the file's path.
String writeQaTrail(String questFolder, QaTrail record) {
  final issues = record.validate();
  if (issues.isNotEmpty) {
    throw PomReadException(
      issues.first.code,
      issues.first.path,
      issues.first.message,
    );
  }
  final dir = p.join(questFolder, qaTrailFolder);
  Directory(dir).createSync(recursive: true);
  final time = DateTime.tryParse(record.time) ?? DateTime.now();
  final text = renderQaTrail(record, dir: dir);
  final stem =
      '${qaTrailTimestamp(time)}_${qaTrailDescription(record.title, record.kind)}';
  for (var n = 1; ; n++) {
    final file = File(
      p.join(dir, '$stem${n > 1 ? '-$n' : ''}$qaTrailExtension'),
    );
    try {
      file.createSync(exclusive: true);
    } on FileSystemException {
      continue;
    }
    file.writeAsStringSync(text, flush: true);
    return file.path;
  }
}

/// Rewrites the trail file [file] (an ask completed in place) with
/// [record], atomically. Only the host that wrote it rewrites it: a record
/// of another host is refused (`host`).
void updateQaTrail(String file, QaTrail record) {
  final current = readQaTrailFile(file);
  if (current.host != record.host) {
    throw PomReadException(
      'host',
      '/host',
      '$file was written by ${current.host}, not ${record.host}',
    );
  }
  writeFileAtomic(file, renderQaTrail(record, dir: p.dirname(file)));
}

/// The trail record of [file]; throws a [PomReadException] when it does not
/// read.
QaTrail readQaTrailFile(String file) =>
    parseQaTrail(File(file).readAsStringSync());

/// [text] as a trail record: refused (`parse`, or the generated class's
/// code at the field) when it is no valid record.
QaTrail parseQaTrail(String text) {
  final Object? doc;
  try {
    doc = _plain(loadYamlNode(text));
  } on YamlException catch (e) {
    throw PomReadException('parse', '', e.message);
  }
  if (doc is! Map<String, Object?>) {
    throw const PomReadException('typeMismatch', '', 'expected an object');
  }
  try {
    final record = QaTrail.fromJson(doc);
    _valid(doc, record.validate(), '');
    return record;
  } on AiomFormatException catch (e) {
    throw PomReadException(e.code, e.path, e.message);
  }
}

/// Every record of the trail of [questFolder] (every host's), oldest first;
/// a file that does not read is left out.
List<({String file, QaTrail record})> readQaTrail(String questFolder) {
  final dir = Directory(p.join(questFolder, qaTrailFolder));
  if (!dir.existsSync()) return const [];
  final out = <({String file, QaTrail record})>[];
  final names = [
    for (final f in dir.listSync().whereType<File>())
      if (f.path.endsWith(qaTrailExtension)) p.basename(f.path),
  ]..sort();
  for (final name in names) {
    try {
      out.add((file: name, record: readQaTrailFile(p.join(dir.path, name))));
    } on Object {
      // Not a trail record: left out, as the extension's reader does.
    }
  }
  out.sort(
    (a, b) => a.record.time.compareTo(b.record.time) != 0
        ? a.record.time.compareTo(b.record.time)
        : a.file.compareTo(b.file),
  );
  return out;
}

Object? _plain(Object? node) => switch (node) {
  final YamlMap m => <String, Object?>{
    for (final e in m.nodes.entries)
      '${(e.key as YamlNode).value}': _plain(e.value),
  },
  final YamlList l => [for (final v in l.nodes) _plain(v)],
  final YamlScalar s => s.value,
  _ => node,
};

// ── Memory ───────────────────────────────────────────────────────────────────

const _iso =
    r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})';
final _memoryEntry = RegExp('^-\\s+($_iso)\\s+\\[([^\\]]*)\\]\\s+(.+)\$');
final _candidatePrefix = RegExp(r'^\{session=(\S*) file=([^}]+)\}\s+(.*)$');
final _fence = RegExp(r'^\s{0,3}(```+|~~~+)');

String _percentDecoded(String v) => v.replaceAllMapped(
  RegExp('%([0-9A-Fa-f]{2})'),
  (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
);

/// A memory candidates file (`candidates.<host>.md`) as
/// `{entries: [MemoryCandidate]}`; every non-blank line is an entry line.
Map<String, Object?> parseMemoryCandidates(String text) {
  final entries = <Object?>[];
  final lines = journalLines(text);
  for (var n = 0; n < lines.length; n++) {
    final line = lines[n];
    if (line.trim().isEmpty) continue;
    final at = '/entries/${entries.length}';
    final m = _memoryEntry.firstMatch(line);
    if (m == null) _parse(at, 'line ${n + 1}: not `- <time> [<host>] <text>`');
    final json = <String, Object?>{'ts': m.group(1), 'host': m.group(2)};
    final prefix = _candidatePrefix.firstMatch(m.group(3)!.trim());
    if (prefix != null) {
      final session = _percentDecoded(prefix.group(1)!);
      if (session.isNotEmpty) json['session'] = session;
      json['targetFile'] = _percentDecoded(prefix.group(2)!).trim();
      json['text'] = prefix.group(3)!.trim();
    } else {
      json['text'] = m.group(3)!.trim();
    }
    entries.add(
      _checked(json, at, (j) {
        final e = MemoryCandidate.fromJson(j);
        return _valid(e.toJson(), e.validate(), at);
      }),
    );
  }
  return {'entries': entries};
}

/// A curated memory file as `{sections: [MemoryCuratedSection], factEntries:
/// [MemoryFactEntry]}`: sections at `## ` lines outside fenced code, the
/// stamped entry lines outside fences.
Map<String, Object?> parseMemoryCurated(String text) {
  final sections = <Object?>[];
  final facts = <Object?>[];
  String? heading;
  var body = <String>[];
  String? fence;
  final counts = <String, int>{};

  void flush() {
    final h = heading;
    if (h == null && !body.any((l) => l.trim().isNotEmpty)) return;
    final json = <String, Object?>{};
    if (h != null) {
      json['heading'] = h;
      json['occurrence'] = counts[h] ?? 0;
      counts[h] = (counts[h] ?? 0) + 1;
    }
    json['body'] = body.join('\n').replaceAll(RegExp(r'^\n+|\n+$'), '');
    final at = '/sections/${sections.length}';
    sections.add(
      _checked(json, at, (j) {
        final e = MemoryCuratedSection.fromJson(j);
        return _valid(e.toJson(), e.validate(), at);
      }),
    );
  }

  for (final line in journalLines(text)) {
    final f = _fence.firstMatch(line);
    final open = fence;
    if (open != null) {
      if (f != null &&
          f.group(1)![0] == open[0] &&
          f.group(1)!.length >= open.length) {
        fence = null;
      }
      body.add(line);
      continue;
    }
    if (f != null) {
      fence = f.group(1);
      body.add(line);
      continue;
    }
    if (line.startsWith('## ')) {
      flush();
      heading = line.substring(3).trim();
      body = [];
      continue;
    }
    body.add(line);
    final m = _memoryEntry.firstMatch(line);
    if (m != null) {
      final at = '/factEntries/${facts.length}';
      facts.add(
        _checked(
          {'ts': m.group(1), 'host': m.group(2), 'text': m.group(3)!.trim()},
          at,
          (j) {
            final e = MemoryFactEntry.fromJson(j);
            return _valid(e.toJson(), e.validate(), at);
          },
        ),
      );
    }
  }
  flush();
  return {'sections': sections, 'factEntries': facts};
}

// ── Review records ───────────────────────────────────────────────────────────

const _reviewChecks = [
  'completeness',
  'correctness',
  'analysis',
  'tests',
  'documentation',
  'scope',
  'commits',
];
final _reviewTitle = RegExp(r'^# Review round ([1-9]\d*) of (\S+)$');
final _reviewQuest = RegExp(r'^- \*\*Quest:\*\* (.+)$');
final _reviewVerdict = RegExp(r'^- \*\*Verdict:\*\* (.+)$');
final _reviewRecorded = RegExp(r'^- \*\*Recorded:\*\* (\S+?)(?: by (.+))?$');
final _reviewRange = RegExp(
  r'^- `([^`]+)` \((branch|main)(?: ([^)]+))?\): `([0-9a-f]*)\.\.([0-9a-f]*)`, (\d+) commits?(?:, (\d+) by others)?$',
);
final _reviewRow = RegExp(
  r'^\| ([1-7]) \| (\w+) \| (passed|failed|n/a|—) \| (.*) \|$',
);
final _reviewFinding = RegExp(
  r'^- \*\*(R[1-9]\d*-[1-9]\d*)\*\* \((blocking|advisory)((?:, [^,)]+)*)\): (.*)$',
);
final _reviewChange = RegExp(r'^  - Required change: (.*)$');
final _reviewEarlier = RegExp(
  r'^- \*\*(R[1-9]\d*-[1-9]\d*)\*\* (fixed|still open): (.*)$',
);

/// A review record (`reviews/<unit>/review-<round>.md`) as a `ReviewRecord`.
Map<String, Object?> parseReviewRecord(String text) {
  final lines = journalLines(text);
  RegExpMatch need(int n, RegExp rx, String field) {
    final m = n < lines.length ? rx.firstMatch(lines[n]) : null;
    if (m == null) _parse('/$field', 'line ${n + 1}: not the $field line');
    return m;
  }

  final title = need(0, _reviewTitle, 'round');
  final quest = need(2, _reviewQuest, 'quest');
  final verdict = need(3, _reviewVerdict, 'verdict');
  final recorded = need(4, _reviewRecorded, 'at');
  final record = <String, Object?>{
    'unit': title.group(2),
    'quest': quest.group(1),
    'round': int.parse(title.group(1)!),
    'verdict': verdict.group(1),
    'at': recorded.group(1),
    if (recorded.group(2) != null) 'by': recorded.group(2),
  };
  final ranges = <Object?>[];
  final checks = <Object?>[];
  final findings = <Map<String, Object?>>[];
  final earlier = <Object?>[];
  String? section;
  for (var n = 5; n < lines.length; n++) {
    final line = lines[n];
    if (line.startsWith('## ')) {
      section = line.substring(3);
      continue;
    }
    if (line.trim().isEmpty) continue;
    if (section == 'Ranges') {
      final m = _reviewRange.firstMatch(line);
      if (m != null) {
        ranges.add({
          'repository': m.group(1),
          'on': m.group(2),
          if (m.group(3) != null) 'branch': m.group(3),
          'from': m.group(4),
          'to': m.group(5),
          'commits': int.parse(m.group(6)!),
          if (m.group(7) != null) 'byOthers': int.parse(m.group(7)!),
        });
        continue;
      }
      if (line == '- (none recorded)') continue;
    } else if (section == 'Checks') {
      final m = _reviewRow.firstMatch(line);
      if (m != null && _reviewChecks.contains(m.group(2))) {
        final note = m.group(4)!.replaceAll(r'\|', '|').trim();
        checks.add({
          'check': m.group(2),
          if (m.group(3) != '—') 'result': m.group(3),
          if (note.isNotEmpty) 'note': note,
        });
        continue;
      }
      if (line == '| # | Check | Result | Note |' ||
          line == '| --- | --- | --- | --- |') {
        continue;
      }
    } else if (section == 'Findings') {
      final m = _reviewFinding.firstMatch(line);
      if (m != null) {
        final parts = [
          for (final part in m.group(3)!.split(','))
            if (part.trim().isNotEmpty) part.trim(),
        ];
        final check = parts.isNotEmpty && _reviewChecks.contains(parts.last)
            ? parts.removeLast()
            : null;
        findings.add({
          'id': m.group(1),
          'severity': m.group(2),
          if (parts.isNotEmpty) 'repository': parts.join(', '),
          'check': ?check,
          'text': m.group(4),
        });
        continue;
      }
      final c = _reviewChange.firstMatch(line);
      if (c != null && findings.isNotEmpty) {
        findings.last['change'] = c.group(1);
        continue;
      }
      if (line == '- none') continue;
    } else if (section == 'Earlier findings') {
      final m = _reviewEarlier.firstMatch(line);
      if (m != null) {
        earlier.add({
          'id': m.group(1),
          'status': m.group(2),
          'text': m.group(3),
        });
        continue;
      }
    }
    _parse(
      '',
      'line ${n + 1}: a line the ${section ?? 'record'} section does not allow',
    );
  }
  record['ranges'] = ranges;
  record['checks'] = checks;
  record['findings'] = findings;
  if (earlier.isNotEmpty) record['earlierFindings'] = earlier;
  return _checked(record, '', (j) {
    final e = ReviewRecord.fromJson(j);
    return _valid(e.toJson(), e.validate(), '');
  });
}
