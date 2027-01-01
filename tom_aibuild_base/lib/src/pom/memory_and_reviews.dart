/// The write side of a quest's memory and review records — the Dart side of
/// the TypeScript API's `memory.ts` and `reviews.ts`, in the extension's
/// formats (`services/memory-service.ts`, `services/questMemoryFiles.ts`,
/// `utils/reviewRecords.ts`):
///
/// - a curated section's body is replaced where it stands (document edit,
///   fenced code respected);
/// - facts and candidates are merged, deduplicated by time and text and
///   written newest first; only its host writes a candidates file;
/// - a review record is written whole from its JSON form.
///
/// Every write is atomic. The readers are in `journals.dart`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

import 'journals.dart';
import 'record_files.dart';

/// The default curated memory file.
const defaultMemoryFile = 'facts.md';

/// The checks of a review round, in their order.
const reviewChecks = [
  'completeness',
  'correctness',
  'analysis',
  'tests',
  'documentation',
  'scope',
  'commits',
];

const _iso =
    r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})';
final _memoryEntry = RegExp('^-\\s+($_iso)\\s+\\[([^\\]]*)\\]\\s+(.+)\$');
final _candidatePrefix = RegExp(r'^\{session=(\S*) file=([^}]+)\}\s+(.*)$');
final _fenceLine = RegExp(r'^\s{0,3}(```+|~~~+)');

/// A host name as the candidates file names it: lower case, every character
/// but `a-z`, `0-9`, `_`, `-` replaced by `_`.
String memoryHost(String host) {
  final h = host.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
  return h.isEmpty ? 'unknown' : h;
}

/// [host]'s candidates file name, `candidates.<host>.md`.
String candidatesFileName(String host) => 'candidates.${memoryHost(host)}.md';

String _percentEncoded(
  String v, {
  required bool alsoSpace,
}) => v.replaceAllMapped(
  alsoSpace ? RegExp(r'[%}\s]') : RegExp(r'[%}\r\n]'),
  (m) =>
      '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase().padLeft(2, '0')}',
);

// ── Pure edits of the text ───────────────────────────────────────────────────

List<bool> _fencedLines(List<String> lines) {
  final fenced = <bool>[];
  String? fence;
  for (final line in lines) {
    final f = _fenceLine.firstMatch(line)?.group(1);
    if (fence != null) {
      fenced.add(true);
      if (f != null && f[0] == fence[0] && f.length >= fence.length) {
        fence = null;
      }
    } else if (f != null) {
      fenced.add(true);
      fence = f;
    } else {
      fenced.add(false);
    }
  }
  return fenced;
}

/// [text] with the body under `## [heading]` replaced by [content]: the
/// first heading of that text (any level, outside fenced code); the section
/// ends at the next heading of the same or a higher level outside fenced
/// code. Without that heading, a new `## ` section at the end. Only the
/// section's lines change.
String withMemorySection(String text, String heading, String content) {
  final normalized = heading.replaceFirst(RegExp(r'^#+\s*'), '').trim();
  final body = content.trimRight();
  if (text.isEmpty) return '## $normalized\n\n$body\n';
  final lines = text.split(RegExp(r'\r?\n'));
  final fenced = _fencedLines(lines);
  final headingRegex = RegExp(
    '^(#{1,6})\\s+${RegExp.escape(normalized)}\\s*\$',
    caseSensitive: false,
  );
  var start = -1;
  for (var i = 0; i < lines.length; i++) {
    if (!fenced[i] && headingRegex.hasMatch(lines[i])) {
      start = i;
      break;
    }
  }
  if (start < 0) {
    return '$text${text.endsWith('\n') ? '' : '\n'}\n## $normalized\n\n$body\n';
  }
  final level = headingRegex.firstMatch(lines[start])!.group(1)!.length;
  final sameOrHigher = RegExp('^#{1,$level}\\s+');
  var end = lines.length;
  for (var i = start + 1; i < lines.length; i++) {
    if (!fenced[i] && sameOrHigher.hasMatch(lines[i])) {
      end = i;
      break;
    }
  }
  final next = [
    ...lines.sublist(0, start),
    lines[start],
    '',
    body,
    '',
    ...lines.sublist(end),
  ].join('\n');
  return next.endsWith('\n') ? next : '$next\n';
}

typedef _Stamped = ({String ts, String host, String text});

List<_Stamped> _entriesOf(String text) => [
  for (final line in journalLines(text))
    if (_memoryEntry.firstMatch(line) case final m?)
      (ts: m[1]!, host: m[2]!, text: m[3]!.trim()),
];

String _serialised(List<_Stamped> entries) {
  final seen = <String, _Stamped>{};
  for (final e in entries) {
    seen.putIfAbsent('${e.ts}\u0000${e.text}', () => e);
  }
  final sorted = seen.values.toList()..sort((a, b) => b.ts.compareTo(a.ts));
  return sorted.isEmpty
      ? ''
      : '${sorted.map((e) => '- ${e.ts} [${e.host}] ${e.text}').join('\n')}\n';
}

List<_Stamped> _stampedLines(List<String> facts, String now, String host) {
  final out = <_Stamped>[];
  for (final raw in facts.expand((f) => f.split(RegExp(r'\r?\n')))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final m = _memoryEntry.firstMatch(line);
    if (m != null) {
      out.add((ts: m[1]!, host: m[2]!, text: m[3]!.trim()));
    } else {
      final text = line.replaceFirst(RegExp(r'^[-*+]\s+'), '').trim();
      if (text.isNotEmpty) out.add((ts: now, host: host, text: text));
    }
  }
  return out;
}

/// A fact file's text with [facts] added: every stamped entry of the file
/// and the new ones (a plain line stamped [now] by [host]), deduplicated and
/// newest first; lines that are no stamped entry are not kept.
String withMemoryFacts(
  String text,
  List<String> facts,
  String now,
  String host,
) => _serialised([..._stampedLines(facts, now, host), ..._entriesOf(text)]);

/// The text of a candidate entry: the prefix naming its session and curated
/// file, then the fact.
String formatCandidateText({
  String? session,
  String? targetFile,
  required String text,
}) {
  final s = _percentEncoded(session ?? '', alsoSpace: true);
  final target = (targetFile ?? '').trim();
  final f = _percentEncoded(
    target.isEmpty ? defaultMemoryFile : target,
    alsoSpace: false,
  );
  return '{session=$s file=$f} ${text.trim()}';
}

/// A candidates text with [facts] added, each naming [session] and
/// [targetFile], merged newest first.
String withMemoryCandidates(
  String text,
  List<String> facts,
  String now,
  String host, {
  String? session,
  String? targetFile,
}) {
  final fresh = [
    for (final e in _stampedLines(facts, now, host))
      (
        ts: e.ts,
        host: e.host,
        text: _candidatePrefix.hasMatch(e.text)
            ? e.text
            : formatCandidateText(
                session: session,
                targetFile: targetFile,
                text: e.text,
              ),
      ),
  ];
  return _serialised([...fresh, ..._entriesOf(text)]);
}

/// A review record's text from its JSON form, as the extension writes it.
String renderReviewRecord(Map<String, Object?> r) {
  String s(Object? v) => v == null ? '' : '$v';
  List<Map<String, Object?>> list(String key) => [
    for (final e in (r[key] as List?) ?? const [])
      (e as Map).cast<String, Object?>(),
  ];
  final ranges = list('ranges');
  final checks = list('checks');
  final findings = list('findings');
  final earlier = list('earlierFindings');
  String range(Map<String, Object?> g) {
    final commits = (g['commits'] as num?)?.toInt() ?? 0;
    final branch = g['branch'] == null ? '' : ' ${g['branch']}';
    final others = (g['byOthers'] == null || g['byOthers'] == 0)
        ? ''
        : ', ${g['byOthers']} by others';
    return '- `${g['repository']}` (${g['on']}$branch): '
        '`${g['from']}..${g['to']}`, $commits commit${commits == 1 ? '' : 's'}'
        '$others';
  }

  final lines = [
    '# Review round ${r['round']} of ${r['unit']}',
    '',
    '- **Quest:** ${r['quest']}',
    '- **Verdict:** ${r['verdict']}',
    '- **Recorded:** ${r['at']}${s(r['by']).isEmpty ? '' : ' by ${r['by']}'}',
    '',
    '## Ranges',
    '',
    if (ranges.isEmpty) '- (none recorded)' else ...ranges.map(range),
    '',
    '## Checks',
    '',
    '| # | Check | Result | Note |',
    '| --- | --- | --- | --- |',
    for (final (i, c) in reviewChecks.indexed)
      () {
        final row = checks.where((x) => x['check'] == c).firstOrNull;
        final note = s(
          row?['note'],
        ).replaceAll('|', r'\|').replaceAll('\n', ' ');
        return '| ${i + 1} | $c | ${row?['result'] ?? '—'} | $note |';
      }(),
    '',
    '## Findings',
    '',
    if (findings.isEmpty)
      '- none'
    else
      for (final f in findings) ...[
        '- **${f['id']}** (${f['severity']}'
            '${s(f['repository']).isEmpty ? '' : ', ${f['repository']}'}'
            '${s(f['check']).isEmpty ? '' : ', ${f['check']}'}): ${f['text']}',
        if (s(f['change']).isNotEmpty) '  - Required change: ${f['change']}',
      ],
    if (earlier.isNotEmpty) ...[
      '',
      '## Earlier findings',
      '',
      for (final e in earlier) '- **${e['id']}** ${e['status']}: ${e['text']}',
    ],
    '',
  ];
  return lines.join('\n');
}

// ── Writing through the quest folder ─────────────────────────────────────────

/// What a memory or review write did.
class JournalWriteResult {
  const JournalWriteResult({
    required this.ok,
    required this.path,
    this.code,
    this.error,
    this.written,
  });

  final bool ok;

  /// `invalid`, `io`.
  final String? code;
  final String? error;
  final String path;

  /// The text written; null when nothing changed.
  final String? written;
}

String? _readText(String file) {
  final f = File(file);
  return f.existsSync() ? f.readAsStringSync() : null;
}

JournalWriteResult _commit(String file, String? before, String after) {
  if (after == before) return JournalWriteResult(ok: true, path: file);
  try {
    writeFileAtomic(file, after);
  } on FileSystemException catch (e) {
    return JournalWriteResult(
      ok: false,
      path: file,
      code: 'io',
      error: '$file could not be written: ${e.message}',
    );
  }
  return JournalWriteResult(ok: true, path: file, written: after);
}

/// A quest's memory folder `quests/<quest>/memory/` and its review records
/// `quests/<quest>/reviews/<unit>/review-<round>.md`, written for [host].
class PomMemory {
  /// The memory and reviews of [questFolder], written for [host].
  PomMemory(this.questFolder, {required this.host});

  final String questFolder;
  final String host;

  /// `quests/<quest>/memory`.
  String get folder => p.join(questFolder, 'memory');

  /// A memory file: a name inside the memory folder (a relative path
  /// without `..`).
  String file(String name) {
    final rel = p.normalize(name);
    if (p.isAbsolute(rel) || rel.startsWith('..') || rel == '.') {
      throw ArgumentError.value(name, 'name', 'no file of the memory folder');
    }
    return p.join(folder, rel);
  }

  /// The memory files (relative names), curated ones first, then the
  /// candidates files; sorted within; `history/` left out.
  List<String> files() {
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    final names = <String>[];
    void walk(Directory d, String rel) {
      for (final e in d.listSync()) {
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        final r = rel.isEmpty ? name : '$rel/$name';
        if (e is Directory) {
          if (r != 'history') walk(e, r);
        } else if (name.endsWith('.md')) {
          names.add(r);
        }
      }
    }

    walk(dir, '');
    bool isCandidates(String n) =>
        RegExp(r'^candidates\.[^/]+\.md$').hasMatch(n);
    return [
      ...names.where((n) => !isCandidates(n)).toList()..sort(),
      ...names.where(isCandidates).toList()..sort(),
    ];
  }

  /// Replaces the body under `## [heading]` of the curated file [name]
  /// (created when missing).
  JournalWriteResult replaceSection(
    String name,
    String heading,
    String content,
  ) {
    final target = file(name);
    final before = _readText(target);
    return _commit(
      target,
      before,
      withMemorySection(before ?? '', heading, content),
    );
  }

  /// Adds [facts] (one per line; stamped [now] by this host unless stamped
  /// already) to the fact file [name].
  JournalWriteResult addFacts(
    String name,
    List<String> facts, {
    DateTime? now,
  }) {
    final target = file(name);
    final before = _readText(target);
    return _commit(
      target,
      before,
      withMemoryFacts(
        before ?? '',
        facts,
        (now ?? DateTime.now()).toUtc().toIso8601String(),
        host,
      ),
    );
  }

  /// Adds extracted [facts] to this host's candidates file, each naming the
  /// [session] it was extracted in and the curated file it is meant for
  /// ([targetFile], default `facts.md`).
  JournalWriteResult addCandidates(
    List<String> facts, {
    String? session,
    String? targetFile,
    DateTime? now,
  }) {
    final target = file(candidatesFileName(host));
    final before = _readText(target);
    return _commit(
      target,
      before,
      withMemoryCandidates(
        before ?? '',
        facts,
        (now ?? DateTime.now()).toUtc().toIso8601String(),
        host,
        session: session,
        targetFile: targetFile,
      ),
    );
  }

  /// Removes this host's candidates for which [drop] answers true (e.g.
  /// promoted into a curated file).
  JournalWriteResult removeCandidates(
    bool Function(MemoryCandidate candidate) drop,
  ) {
    final target = file(candidatesFileName(host));
    final before = _readText(target);
    final List<MemoryCandidate> entries;
    try {
      entries = [
        for (final e
            in (parseMemoryCandidates(before ?? '')['entries'] as List))
          MemoryCandidate.fromJson((e as Map).cast<String, Object?>()),
      ];
    } on PomReadException catch (e) {
      return JournalWriteResult(
        ok: false,
        path: target,
        code: 'invalid',
        error: e.message,
      );
    }
    final kept = [
      for (final c in entries)
        if (!drop(c))
          (
            ts: c.ts,
            host: c.host,
            text: c.targetFile != null
                ? formatCandidateText(
                    session: c.session,
                    targetFile: c.targetFile,
                    text: c.text,
                  )
                : c.text,
          ),
    ];
    return _commit(target, before, _serialised(kept));
  }

  /// Deletes the memory file [name]; a missing file is no error.
  JournalWriteResult deleteFile(String name) {
    final target = file(name);
    final f = File(target);
    if (f.existsSync()) f.deleteSync();
    return JournalWriteResult(ok: true, path: target);
  }

  /// The record of round [round] of [unit].
  String reviewFile(String unit, int round) =>
      p.join(questFolder, 'reviews', unit, 'review-$round.md');

  /// The rounds of [unit]'s reviews, ascending.
  List<int> reviewRounds(String unit) {
    final dir = Directory(p.join(questFolder, 'reviews', unit));
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync().whereType<File>())
        if (RegExp(r'^review-([1-9]\d*)\.md$').firstMatch(p.basename(e.path))
            case final m?)
          int.parse(m[1]!),
    ]..sort();
  }

  /// Writes [record] (its JSON form) as its round's review file (whole,
  /// atomic); an invalid record writes nothing.
  JournalWriteResult writeReview(Map<String, Object?> record) {
    final target = reviewFile(
      '${record['unit']}',
      (record['round'] as num).toInt(),
    );
    final text = renderReviewRecord(record);
    try {
      parseReviewRecord(text);
    } on PomReadException catch (e) {
      return JournalWriteResult(
        ok: false,
        path: target,
        code: 'invalid',
        error: '${e.pointer.isEmpty ? '/' : e.pointer}: ${e.message}',
      );
    }
    return _commit(target, _readText(target), text);
  }
}
