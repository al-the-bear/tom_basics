/// The AIOM conformance suite's POM record, configuration and journal cases
/// run through [PomRecords]: every fixture is put where the POM reads it in
/// a scratch `_ai` folder, read, edited or appended with the POM's own
/// methods, and compared with the suite's expected file — the same files the
/// TypeScript API and the Dart driver are held to.
///
/// The suite is `tom_ai_om/tom_aiom_conformance` of tom_ai_build, found as
/// the sibling clone of this repository (`basics` → `ai_build`, a worktree's
/// `@<suffix>` kept) or at `TOM_AIOM_CONFORMANCE`; read only.
///
/// Test IDs: AIBBAS-PRC-1..2.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

/// The conformance suite's folder, or null when it is not on this machine.
String? _suiteRoot() {
  final env = Platform.environment['TOM_AIOM_CONFORMANCE'];
  if (env != null && env.isNotEmpty) return env;
  final repo = p.dirname(Directory.current.absolute.path);
  final sibling = p.basename(repo).replaceFirst('basics', 'ai_build');
  final root = p.join(
    p.dirname(repo),
    sibling,
    'tom_ai_om',
    'tom_aiom_conformance',
  );
  return Directory(p.join(root, 'cases')).existsSync() ? root : null;
}

const _quest = 'q';
const _host = 'host1';

/// How one concept's file is placed, read, edited and appended through the
/// POM.
class _Concept {
  const _Concept(this.file, this.read, {this.edit, this.append, this.write});

  /// The file the POM reads the concept from.
  final String Function(Pom pom) file;

  /// The concept read through the POM: its JSON form; throws a
  /// [_Refusal] when the POM refuses it.
  final Object? Function(Pom pom) read;

  /// [edits] applied through the POM.
  final RecordWriteResult Function(Pom pom, List<YamlDocumentEdit> edits)? edit;

  /// An entry appended through the POM.
  final void Function(Pom pom, Map<String, Object?> entry)? append;

  /// The case's edits carried out through the POM's writer of the concept;
  /// answers the file it wrote.
  final String Function(Pom pom, List<Map<String, Object?>> edits)? write;
}

class _Refusal implements Exception {
  const _Refusal(this.code, this.pointer);
  final String code;
  final String pointer;
  @override
  String toString() => '$code at "$pointer"';
}

_Concept _record<T>(
  String Function(Pom pom) file,
  RecordRead<T> Function(Pom pom) read,
  Map<String, Object?> Function(T record) toJson,
  RecordWriteResult Function(Pom pom, List<YamlDocumentEdit> edits) edit,
) => _Concept(file, (pom) {
  final r = read(pom);
  if (r.problems.isNotEmpty) {
    throw _Refusal(r.problems.first.code, r.problems.first.pointer);
  }
  return toJson(r.record as T);
}, edit: edit);

Object? _journal(Object? Function() read) {
  try {
    return read();
  } on PomReadException catch (e) {
    throw _Refusal(e.code, e.pointer);
  } on AiomFormatException catch (e) {
    throw _Refusal(e.code, e.path);
  }
}

const _entryFile = 'host1_ws_270101_093000_q.prompt.entry.queue.yaml';
const _inboxFile = 'host1_ws_270101_093000-t1.inbox.queue.yaml';

String _attention(Pom pom) => p.join(pom.corpusRoot, 'attention');

/// A running-state concept: read with the POM's reader ([read], default the
/// POM's record reader on the file) and edited through the POM's locked
/// write ([edit], default the edits applied as one change under the lock,
/// the revision checked).
_Concept _running<T>(
  String Function(Pom pom) file,
  T Function(Map<String, Object?> json) fromJson,
  List<AiomIssue> Function(T record) validate,
  Map<String, Object?> Function(T record) toJson, {
  RunningStateFormat format = RunningStateFormat.yaml,
  RecordRead<T> Function(Pom pom)? read,
  RecordWriteResult Function(Pom pom, List<YamlDocumentEdit> edits)? edit,
  bool byClass = false,
  String? head,
}) {
  final codec = RecordCodec<T>(fromJson, validate);
  return _record<T>(
    file,
    read ?? (pom) => readRecordFile(file(pom), codec),
    toJson,
    edit ??
        (pom, edits) {
          final path = file(pom);
          return lockedRewrite(
            path,
            codec,
            (current) {
              final next = editJsonValue(current, edits);
              // The store writes a record in its class's key order.
              return byClass
                  ? toJson(fromJson(next as Map<String, Object?>))
                  : next;
            },
            format: format,
            head: head,
            lockHost: _host,
            expectedRevision: readRecordFile(path, codec).revision,
          );
        },
  );
}

/// A machine-local state file: read and changed through
/// [PomMachineState.readLocalState] / [PomMachineState.updateLocalState].
_Concept _local<T>(
  LocalStateKind<T> kind,
  List<String> names,
  Map<String, Object?> Function(T record) toJson,
) => _record<T>(
  (pom) => pom.machineState.localStateFile(kind, names),
  (pom) => pom.machineState.readLocalState(kind, names),
  toJson,
  (pom, edits) => pom.machineState.updateLocalState(
    kind,
    names,
    (current) => editJsonValue(current, edits),
  ),
);

final Map<String, _Concept> _concepts = {
  'quest_record': _record(
    (pom) => pom.questRecordFile(_quest),
    (pom) => pom.readQuestRecord(_quest),
    (r) => r.toJson(),
    (pom, e) => pom.editQuestRecord(_quest, e),
  ),
  'process': _record(
    (pom) => pom.processFile('p'),
    (pom) => pom.readProcess('p'),
    (r) => r.toJson(),
    (pom, e) => pom.editProcess('p', e),
  ),
  'flow_facet': _record(
    (pom) => pom.flowFacetFile('p'),
    (pom) => pom.readFlowFacet('p'),
    (r) => r.toJson(),
    (pom, e) => pom.editFlowFacet('p', e),
  ),
  'role_type': _record(
    (pom) => p.join(pom.aiFolder, 'role-types', 'rt', 'role-type.yaml'),
    (pom) => pom.readRoleType('rt'),
    (r) => r.toJson(),
    (pom, e) => pom.editRoleType('rt', e),
  ),
  'role': _record(
    (pom) => p.join(pom.aiFolder, 'roles', 'r', 'role-config.yaml'),
    (pom) => pom.readRole('r'),
    (r) => r.toJson(),
    (pom, e) => pom.editRole('r', e),
  ),
  'aspect_guideline': _record(
    (pom) => p.join(pom.aiFolder, 'aspect_guidelines', 'a', 'aspect.yaml'),
    (pom) => pom.readAspect('a'),
    (r) => r.toJson(),
    (pom, e) => pom.editAspect('a', e),
  ),
  'aspect_guideline_section': _record(
    (pom) => p.join(pom.aiFolder, 'aspect_guidelines', 'a', 'section.yaml'),
    (pom) => pom.readAspectSection('a'),
    (r) => r.toJson(),
    (pom, e) => pom.editAspectSection('a', e),
  ),
  'package_types': _record(
    (pom) => p.join(
      pom.aiFolder,
      'aspect_guidelines',
      'package_types',
      'package_types.yaml',
    ),
    (pom) => pom.readPackageTypes(),
    (r) => r.toJson(),
    (pom, e) => pom.editPackageTypes(e),
  ),
  'workspace_aspects': _record(
    (pom) => pom.workspaceAspectsFile,
    (pom) => pom.readWorkspaceAspects(),
    (r) => r.toJson(),
    (pom, e) => pom.editWorkspaceAspects(e),
  ),
  'quest_document_header': _record(
    (pom) => pom.questDocumentFile(_quest, 'overview.$_quest'),
    (pom) => pom.readDocumentHeader(_quest, 'overview.$_quest'),
    (r) => r.toJson(),
    (pom, e) => pom.editDocumentHeader(_quest, 'overview.$_quest', e),
  ),
  'quest_short_description': _record(
    (pom) => pom.shortDescriptionFile(_quest),
    (pom) => pom.readShortDescription(_quest),
    (r) => r.toJson(),
    (pom, e) => pom.editShortDescription(_quest, e),
  ),
  'quest_config': _record(
    (pom) => pom.questConfigFile(_quest),
    (pom) => pom.readQuestConfig(_quest),
    (r) => r.toJson(),
    (pom, e) => pom.editQuestConfig(_quest, e),
  ),
  'quest_host_config': _record(
    (pom) => pom.hostConfigFile(_quest, _host),
    (pom) => pom.readHostConfig(_quest, _host),
    (r) => r.toJson(),
    (pom, e) => pom.editHostConfig(_quest, e, forHost: _host),
  ),
  'host_trail': _Concept(
    (pom) => p.join(pom.questFolderOf(_quest), 'history', 'trail.$_host.md'),
    (pom) => _journal(() => pom.readHostTrail(_quest, _host)),
    append: (pom, e) => pom.appendHostTrail(_quest, HostTrailEntry.fromJson(e)),
  ),
  'qa_journal': _Concept(
    (pom) => p.join(pom.questFolderOf(_quest), 'qa.$_host.$_quest.md'),
    (pom) => _journal(() => pom.readQaJournal(_quest, _host)),
    append: (pom, e) =>
        pom.appendQaJournal(_quest, [QaJournalEntry.fromJson(e)]),
  ),
  'memory_curated': _Concept(
    (pom) => p.join(pom.questFolderOf(_quest), 'memory', 'facts.md'),
    (pom) => _journal(() => pom.readMemory(_quest)),
    // A section's body replaced where it stands.
    write: (pom, edits) {
      final memory = pom.memory(_quest);
      for (final e in edits) {
        final at = int.parse((e['path'] as String).split('/')[2]);
        final sections = pom.readMemory(_quest)!['sections'] as List;
        final heading = (sections[at] as Map)['heading'] as String;
        memory.replaceSection('facts.md', heading, '${e['value']}');
      }
      return memory.file('facts.md');
    },
  ),
  'memory_candidates': _Concept(
    (pom) =>
        p.join(pom.questFolderOf(_quest), 'memory', 'candidates.$_host.md'),
    (pom) => _journal(() => pom.readMemoryCandidates(_quest, _host)),
    // A candidate added by its host, into that host's file.
    write: (pom, edits) {
      var file = '';
      for (final e in edits) {
        final c = (e['value'] as Map).cast<String, Object?>();
        final memory = PomMemory(
          pom.questFolderOf(_quest),
          host: c['host'] as String,
        );
        final current = memory.file(candidatesFileName(memory.host));
        if (!File(current).existsSync()) {
          _place(pom.memory(_quest).file(candidatesFileName(_host)), current);
        }
        memory.addCandidates(
          ['${c['text']}'],
          session: c['session'] as String?,
          targetFile: c['targetFile'] as String?,
          now: DateTime.parse(c['ts'] as String),
        );
        file = current;
      }
      return file;
    },
  ),
  'review_record': _Concept(
    (pom) => p.join(pom.questFolderOf(_quest), 'reviews', 'u', 'review-1.md'),
    (pom) => _journal(() => pom.readReviewRecord(_quest, 'u', 1)?.toJson()),
    // The record rewritten whole from its changed JSON form.
    write: (pom, edits) {
      final json =
          editJsonValue(pom.readReviewRecord(_quest, 'u', 1)!.toJson(), [
                for (final e in edits)
                  YamlDocumentEdit.at(
                    e['op'] as String,
                    e['path'] as String,
                    e['value'],
                  ),
              ])
              as Map<String, Object?>;
      final result = pom.memory(_quest).writeReview(json);
      if (!result.ok) throw _Refusal(result.code ?? '?', '');
      return result.path;
    },
  ),
  'qa_trail': _Concept(
    (pom) => p.join(
      pom.questFolderOf(_quest),
      'question_and_answers',
      '20270101_093000_case.qa.yaml',
    ),
    (pom) => _journal(
      () => readQaTrailFile(
        p.join(
          pom.questFolderOf(_quest),
          'question_and_answers',
          '20270101_093000_case.qa.yaml',
        ),
      ).toJson(),
    ),
  ),
  'release_todo_run': _record(
    (pom) => pom.releaseTodoRunFile(_quest, 'g1'),
    (pom) => pom.readReleaseTodoRun(_quest, 'g1'),
    (r) => r.toJson(),
    (pom, e) => pom.editReleaseTodoRun(_quest, 'g1', e),
  ),
  'partner_placements': _record(
    (pom) => pom.partnerPlacementsFile(_quest),
    (pom) => pom.readPartnerPlacements(_quest),
    (r) => r.toJson(),
    (pom, e) => pom.editPartnerPlacements(_quest, e),
  ),
  // Read only: the lease table (the extension's lease ref) and the legacy
  // process state the migration reads.
  'lease_table': _running(
    (pom) => p.join(pom.corpusRoot, 'leases', 'table.yaml'),
    LeaseTable.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
  ),
  'legacy_process_state': _running(
    (pom) => p.join(pom.questFolderOf(_quest), 'process-state.yaml'),
    LegacyProcessStateFile.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
  ),
  // ── The running state (the lock, the revision stamp) ───────────────────
  'queue_entry': _running(
    (pom) => p.join(pom.queue.folder, _entryFile),
    QueueEntry.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    head: queueEntrySchemaLine,
    read: (pom) => pom.queue.readEntry(_entryFile),
  ),
  'queue_settings': _running(
    (pom) => p.join(pom.queue.folder, queueSettingsFile),
    QueueSettings.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    read: (pom) => pom.queue.readSettings(),
    edit: (pom, e) => pom.queue.updateSettings(
      (current) => editJsonValue(current, e) as Map<String, Object?>,
    ),
  ),
  'queue_inbox': _running(
    (pom) => p.join(pom.queue.folder, _inboxFile),
    QueueInboxItem.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    read: (pom) =>
        pom.queue.readInboxFile(p.join(pom.queue.folder, _inboxFile)),
  ),
  'session': _running(
    (pom) => pom.sessions.file(_quest, 'chat'),
    Session.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    format: RunningStateFormat.json,
    read: (pom) => pom.sessions.read(_quest, 'chat'),
  ),
  'chat_variables': _running(
    (pom) => pom.machineState.chatVariablesFile('ws'),
    ChatVariablesWindowSet.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    format: RunningStateFormat.chatVariablesYaml,
    read: (pom) => pom.machineState.readChatVariables('ws'),
  ),
  'chat_variables_run': _running(
    (pom) => pom.machineState.chatVariablesRunFile('ws', 'r1'),
    ChatVariablesRunSet.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    format: RunningStateFormat.chatVariablesYaml,
    read: (pom) => pom.machineState.readRunChatVariables('ws', 'r1'),
  ),
  'chat_variables_panel': _local(LocalStateKind.chatVariablesPanel, [
    'ws',
  ], (r) => r.toJson()),
  'prompt_panel': _local(LocalStateKind.promptPanel, [
    'ws',
    'anthropic',
  ], (r) => r.toJson()),
  'timed_requests': _local(LocalStateKind.timedRequests, [
    'ws',
  ], (r) => r.toJson()),
  'window_state': _local(LocalStateKind.windowState, ['w1'], (r) => r.toJson()),
  'attention_item': _running(
    (pom) => p.join(_attention(pom), 'items', 'att-1.json'),
    AttentionItem.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    format: RunningStateFormat.json,
    byClass: true,
  ),
  'attention_answer': _running(
    (pom) => p.join(_attention(pom), 'answers', 'att-1.json'),
    AttentionAnswer.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    format: RunningStateFormat.json,
    byClass: true,
  ),
  'attention_seen': _running(
    (pom) => p.join(_attention(pom), 'seen.json'),
    AttentionSeen.fromJson,
    (r) => r.validate(),
    (r) => r.toJson(),
    format: RunningStateFormat.json,
    byClass: true,
  ),
};

/// Deep JSON equality, numbers compared by value.
bool _jsonEquals(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _jsonEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// A scratch Tom root whose `_ai` folder lies eleven folders below it, so a
/// Q&A trail file's `$schema` line comes out as the suite's fixtures carry
/// it.
Pom _scratchPom(Directory tmp) {
  final root = p.join(tmp.path, 'root');
  File(p.join(root, '.tom', 'tom_root.yaml'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('name: scratch\n');
  final ai = p.joinAll([root, 'a', 'b', 'c', 'd', 'e', 'f', 'g', '_ai']);
  Directory(ai).createSync(recursive: true);
  return Pom(aiFolder: ai, root: root, host: _host);
}

String _text(String path) => utf8.decode(File(path).readAsBytesSync());

void _place(String fixture, String file) {
  File(file)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(File(fixture).readAsBytesSync());
}

/// One case through the POM: null when it passes, else why not.
String? _runCase(String suite, _Concept concept, Map<String, Object?> c) {
  final tmp = Directory.systemTemp.createTempSync('pom_conf_');
  try {
    final pom = _scratchPom(tmp);
    final file = concept.file(pom);
    final fixture = p.join(suite, 'fixtures', c['fixture'] as String);
    _place(fixture, file);
    final expected = c['expected'] == null
        ? null
        : p.join(suite, 'expected', c['expected'] as String);
    final edits = [
      for (final e
          in (c['edits'] as List? ?? const []).cast<Map<String, Object?>>())
        YamlDocumentEdit.at(e['op'] as String, e['path'] as String, e['value']),
    ];
    switch (c['op']) {
      case 'read':
        final json = concept.read(pom);
        final want = jsonDecode(_text(expected!));
        return _jsonEquals(json, want) ? null : 'read ${jsonEncode(json)}';
      case 'roundTrip':
        concept.read(pom);
        final want = expected == null ? _text(fixture) : _text(expected);
        return _text(file) == want ? null : 'the file changed on read';
      case 'reject':
        try {
          concept.read(pom);
          return 'accepted';
        } on _Refusal catch (r) {
          final error = c['error'] as Map;
          return r.code == error['code'] && r.pointer == error['path']
              ? null
              : 'refused with $r';
        }
      case 'edit':
        final written = _applyEdit(pom, concept, file, c, edits);
        return _text(written) == _text(expected!)
            ? null
            : 'edited:\n${_text(written)}';
    }
    return 'unknown op ${c['op']}';
  } on _Refusal catch (r) {
    return 'refused with $r';
  } finally {
    tmp.deleteSync(recursive: true);
  }
}

/// Carries out the case's edits through the POM; answers the file written.
String _applyEdit(
  Pom pom,
  _Concept concept,
  String file,
  Map<String, Object?> c,
  List<YamlDocumentEdit> edits,
) {
  if (concept.edit != null) {
    final result = concept.edit!(pom, edits);
    if (!result.ok) throw _Refusal(result.code ?? '?', result.pointer ?? '');
    return file;
  }
  if (concept.write != null) {
    return concept.write!(
      pom,
      (c['edits'] as List).cast<Map<String, Object?>>(),
    );
  }
  if (concept.append != null) {
    for (final e in (c['edits'] as List).cast<Map<String, Object?>>()) {
      concept.append!(pom, (e['value'] as Map).cast<String, Object?>());
    }
    return file;
  }
  // The Q&A trail: a record completed in place, rewritten atomically.
  final record = readQaTrailFile(file);
  final json = editJsonValue(record.toJson(), edits) as Map<String, Object?>;
  pom.updateQuestQaTrail(file, QaTrail.fromJson(json));
  return file;
}

void main() {
  final suite = _suiteRoot();

  group('POM records through the conformance suite', () {
    test(
      'AIBBAS-PRC-1: every case of the POM record, configuration and journal concepts passes',
      () {
        final failures = <String>[];
        var ran = 0;
        for (final entry in _concepts.entries) {
          final table =
              jsonDecode(
                    _text(p.join(suite!, 'cases', '${entry.key}_cases.json')),
                  )
                  as Map<String, Object?>;
          for (final c
              in (table['cases'] as List).cast<Map<String, Object?>>()) {
            ran++;
            final why = _runCase(suite, entry.value, c);
            if (why != null) failures.add('${c['id']}: $why');
          }
        }
        expect(
          failures,
          isEmpty,
          reason:
              '${failures.length} of $ran case(s) failed:\n${failures.join('\n')}',
        );
        expect(ran, greaterThan(100));
      },
      skip: suite == null
          ? 'the conformance suite is not on this machine'
          : false,
    );

    test(
      'AIBBAS-PRC-2: every edit case of these concepts has a POM writer',
      () {
        final missing = <String>[];
        for (final entry in _concepts.entries) {
          final table =
              jsonDecode(
                    _text(p.join(suite!, 'cases', '${entry.key}_cases.json')),
                  )
                  as Map<String, Object?>;
          final hasEdit = (table['cases'] as List).any(
            (c) => (c as Map)['op'] == 'edit',
          );
          final writes =
              entry.value.edit != null ||
              entry.value.append != null ||
              entry.value.write != null ||
              entry.key == 'qa_trail';
          if (hasEdit && !writes) missing.add(entry.key);
        }
        expect(missing, isEmpty);
      },
      skip: suite == null
          ? 'the conformance suite is not on this machine'
          : false,
    );
  });
}
