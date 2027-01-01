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
  const _Concept(this.file, this.read, {this.edit, this.append});

  /// The file the POM reads the concept from.
  final String Function(Pom pom) file;

  /// The concept read through the POM: its JSON form; throws a
  /// [_Refusal] when the POM refuses it.
  final Object? Function(Pom pom) read;

  /// [edits] applied through the POM.
  final RecordWriteResult Function(Pom pom, List<YamlDocumentEdit> edits)? edit;

  /// An entry appended through the POM.
  final void Function(Pom pom, Map<String, Object?> entry)? append;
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
  ),
  'memory_candidates': _Concept(
    (pom) =>
        p.join(pom.questFolderOf(_quest), 'memory', 'candidates.$_host.md'),
    (pom) => _journal(() => pom.readMemoryCandidates(_quest, _host)),
  ),
  'review_record': _Concept(
    (pom) => p.join(pom.questFolderOf(_quest), 'reviews', 'u', 'review-1.md'),
    (pom) => _journal(() => pom.readReviewRecord(_quest, 'u', 1)?.toJson()),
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
        _applyEdit(pom, concept, file, c, edits);
        return _text(file) == _text(expected!)
            ? null
            : 'edited:\n${_text(file)}';
    }
    return 'unknown op ${c['op']}';
  } on _Refusal catch (r) {
    return 'refused with $r';
  } finally {
    tmp.deleteSync(recursive: true);
  }
}

void _applyEdit(
  Pom pom,
  _Concept concept,
  String file,
  Map<String, Object?> c,
  List<YamlDocumentEdit> edits,
) {
  if (concept.edit != null) {
    final result = concept.edit!(pom, edits);
    if (!result.ok) throw _Refusal(result.code ?? '?', result.pointer ?? '');
    return;
  }
  if (concept.append != null) {
    for (final e in (c['edits'] as List).cast<Map<String, Object?>>()) {
      concept.append!(pom, (e['value'] as Map).cast<String, Object?>());
    }
    return;
  }
  // The Q&A trail: a record completed in place, rewritten atomically.
  final record = readQaTrailFile(file);
  final json = editJsonValue(record.toJson(), edits) as Map<String, Object?>;
  pom.updateQuestQaTrail(file, QaTrail.fromJson(json));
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
