/// The POM's records, process definitions, configuration and journals, on
/// [Pom]: each concept read into its generated class of `tom_aiom_dart`
/// (its file located by the class's `storage` pattern) and written by its
/// write discipline —
///
/// - **document edit** (quest records and their products, documents'
///   headers, short descriptions, process definitions and flow facets,
///   roles and role types, aspects, package types, workspace aspects): the
///   file's own text changed only where the edit reaches, checked, written
///   atomically, read back ([editRecordFile]);
/// - **the lock protocol** (the quest configuration layers): the same, under
///   the file's lock, the file read again under it (`file_lock.dart`);
/// - **append only, one writer per host** (the Q&A journal, the host trail);
/// - **atomic, one file per entry** (the Q&A trail).
///
/// Memory and review records are read. A read never throws: a missing or
/// malformed file comes back with its problems.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart';
import 'package:tom_todo_model/tom_todo_model.dart' show TomTodoProcess;

import 'journals.dart';
import 'locked_write.dart';
import 'pom.dart';
import 'record_files.dart';
import 'yaml_document_edit.dart';

/// The generated classes as record codecs.
abstract final class PomCodecs {
  static final questRecord = RecordCodec<QuestRecord>(
    QuestRecord.fromJson,
    (r) => r.validate(),
  );
  static final process = RecordCodec<ProcessDefinition>(
    ProcessDefinition.fromJson,
    (r) => r.validate(),
  );
  static final flowFacet = RecordCodec<FlowFacet>(
    FlowFacet.fromJson,
    (r) => r.validate(),
  );
  static final roleType = RecordCodec<RoleType>(
    RoleType.fromJson,
    (r) => r.validate(),
  );
  static final role = RecordCodec<RoleConfig>(
    RoleConfig.fromJson,
    (r) => r.validate(),
  );
  static final aspect = RecordCodec<AspectGuideline>(
    AspectGuideline.fromJson,
    (r) => r.validate(),
  );
  static final aspectSection = RecordCodec<AspectGuidelineSection>(
    AspectGuidelineSection.fromJson,
    (r) => r.validate(),
  );
  static final packageTypes = RecordCodec<PackageTypesFile>(
    PackageTypesFile.fromJson,
    (r) => r.validate(),
  );
  static final workspaceAspects = RecordCodec<WorkspaceAspects>(
    WorkspaceAspects.fromJson,
    (r) => r.validate(),
  );
  static final documentHeader = RecordCodec<QuestDocumentHeader>(
    QuestDocumentHeader.fromJson,
    (r) => r.validate(),
  );
  static final shortDescription = RecordCodec<QuestShortDescription>(
    QuestShortDescription.fromJson,
    (r) => r.validate(),
  );
  static final questConfig = RecordCodec<QuestExtensionConfig>(
    QuestExtensionConfig.fromJson,
    (r) => r.validate(),
  );
  static final hostConfig = RecordCodec<QuestHostExtensionConfig>(
    QuestHostExtensionConfig.fromJson,
    (r) => r.validate(),
  );
  static final releaseTodoRun = RecordCodec<ReleaseTodoRunRecord>(
    ReleaseTodoRunRecord.fromJson,
    (r) => r.validate(),
  );
  static final partnerPlacements = RecordCodec<PartnerPlacements>(
    PartnerPlacements.fromJson,
    (r) => r.validate(),
  );
}

/// The section of a quest configuration file that holds its configuration
/// keys (the quest layer's overlay).
const questConfigSection = 'config';

/// The two layers of a quest's configuration and the overlay they give.
class QuestConfigLayers {
  const QuestConfigLayers(this.quest, this.host, this.overlay);

  final RecordRead<QuestExtensionConfig> quest;
  final RecordRead<QuestHostExtensionConfig> host;

  /// The quest layer's keys (the `config` sections), the host file's merged
  /// over the quest file's: objects key by key, lists and scalars replaced.
  final Map<String, Object?> overlay;
}

/// [over] merged over [base]: objects key by key, lists and scalars
/// replaced.
Map<String, Object?> mergeConfigLayers(
  Map<String, Object?> base,
  Map<String, Object?> over,
) {
  final out = {...base};
  for (final e in over.entries) {
    final current = out[e.key];
    out[e.key] = e.value is Map && current is Map
        ? mergeConfigLayers(
            current.cast<String, Object?>(),
            (e.value as Map).cast<String, Object?>(),
          )
        : e.value;
  }
  return out;
}

Map<String, Object?> _sectionOf(RecordRead<Object?> read) {
  final json = read.problems.isEmpty ? read.json : null;
  final section = json is Map ? json[questConfigSection] : null;
  return section is Map ? section.cast<String, Object?>() : const {};
}

/// The records, processes, configuration and journals of [Pom].
extension PomRecords on Pom {
  String _ai(AiomStorage storage, Map<String, String> values) =>
      p.joinAll([aiFolder, ...storage.locate(values).split('/')]);

  /// A quest's folder.
  String questFolderOf(String quest) => p.join(aiFolder, 'quests', quest);

  // ── Quest records and products ─────────────────────────────────────────

  /// `quests/<quest>/quest.yaml`.
  String questRecordFile(String quest) =>
      _ai(QuestRecord.storage, {'quest': quest});

  /// Quest [quest]'s record.
  RecordRead<QuestRecord> readQuestRecord(String quest) =>
      readRecordFile(questRecordFile(quest), PomCodecs.questRecord);

  /// Quest [quest]'s products (none when the record does not read).
  List<QuestRecordProduct> questProducts(String quest) =>
      readQuestRecord(quest).record?.products ?? const [];

  /// Quest [quest]'s record changed by [edits] (document edit).
  RecordWriteResult editQuestRecord(
    String quest,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    questRecordFile(quest),
    PomCodecs.questRecord,
    edits,
    expectedRevision: expectedRevision,
  );

  // ── Documents' headers and short descriptions ──────────────────────────

  /// A quest document `quests/<quest>/<document>.md` ([document] without
  /// `.md`, `/` separated below the quest folder).
  String questDocumentFile(String quest, String document) =>
      _ai(QuestDocumentHeader.storage, {'quest': quest, 'document': document});

  /// The header of a quest document: its DocSpec line and title.
  RecordRead<QuestDocumentHeader> readDocumentHeader(
    String quest,
    String document,
  ) => readRecordFile(
    questDocumentFile(quest, document),
    PomCodecs.documentHeader,
    format: RecordFormat.documentHeader,
  );

  /// A quest document's header changed by [edits]: only the DocSpec line and
  /// the title line change.
  RecordWriteResult editDocumentHeader(
    String quest,
    String document,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    questDocumentFile(quest, document),
    PomCodecs.documentHeader,
    edits,
    format: RecordFormat.documentHeader,
    expectedRevision: expectedRevision,
  );

  /// `quests/<quest>/short_description.<quest>.md`.
  String shortDescriptionFile(String quest) =>
      _ai(QuestShortDescription.storage, {'quest': quest});

  /// Quest [quest]'s short description.
  RecordRead<QuestShortDescription> readShortDescription(String quest) =>
      readRecordFile(
        shortDescriptionFile(quest),
        PomCodecs.shortDescription,
        format: RecordFormat.shortDescription,
      );

  /// Quest [quest]'s short description changed by [edits].
  RecordWriteResult editShortDescription(
    String quest,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    shortDescriptionFile(quest),
    PomCodecs.shortDescription,
    edits,
    format: RecordFormat.shortDescription,
    expectedRevision: expectedRevision,
  );

  // ── Process definitions and positions ──────────────────────────────────

  /// The ids of the process definitions (`processes/<id>/<id>.process.yaml`),
  /// sorted.
  List<String> processIds() {
    final dir = Directory(p.join(aiFolder, 'processes'));
    if (!dir.existsSync()) return const [];
    return [
      for (final d in dir.listSync().whereType<Directory>())
        if (File(processFile(p.basename(d.path))).existsSync())
          p.basename(d.path),
    ]..sort();
  }

  /// `processes/<id>/<id>.process.yaml`.
  String processFile(String process) =>
      _ai(ProcessDefinition.storage, {'process': process});

  /// `processes/<id>/<id>.flow.yaml`.
  String flowFacetFile(String process) =>
      _ai(FlowFacet.storage, {'process': process});

  /// Process [process]'s definition.
  RecordRead<ProcessDefinition> readProcess(String process) =>
      readRecordFile(processFile(process), PomCodecs.process);

  /// Process [process]'s flow facet.
  RecordRead<FlowFacet> readFlowFacet(String process) =>
      readRecordFile(flowFacetFile(process), PomCodecs.flowFacet);

  /// Process [process]'s definition changed by [edits]: the old text kept
  /// where unchanged.
  RecordWriteResult editProcess(
    String process,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    processFile(process),
    PomCodecs.process,
    edits,
    expectedRevision: expectedRevision,
  );

  /// Process [process]'s flow facet changed by [edits].
  RecordWriteResult editFlowFacet(
    String process,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    flowFacetFile(process),
    PomCodecs.flowFacet,
    edits,
    expectedRevision: expectedRevision,
  );

  /// The process positions of todo [id] of quest [quest] (its `processes`
  /// entries; moved with `moveProcess`); empty when the todo is not found.
  List<TomTodoProcess> processPositions(String quest, String id) {
    final corpus = readAllTodos();
    final hit = corpus.find(quest, id);
    final record = hit == null ? null : corpus.resolve(hit);
    return record?.item?.workflow?.processes ?? const [];
  }

  // ── Roles and aspects ──────────────────────────────────────────────────

  /// `role-types/<id>/role-type.yaml`.
  RecordRead<RoleType> readRoleType(String roleType) => readRecordFile(
    _ai(RoleType.storage, {'roleType': roleType}),
    PomCodecs.roleType,
  );

  /// A role type changed by [edits].
  RecordWriteResult editRoleType(
    String roleType,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    _ai(RoleType.storage, {'roleType': roleType}),
    PomCodecs.roleType,
    edits,
    expectedRevision: expectedRevision,
  );

  /// `roles/<id>/role-config.yaml`.
  RecordRead<RoleConfig> readRole(String role) =>
      readRecordFile(_ai(RoleConfig.storage, {'role': role}), PomCodecs.role);

  /// A role's configuration changed by [edits].
  RecordWriteResult editRole(
    String role,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    _ai(RoleConfig.storage, {'role': role}),
    PomCodecs.role,
    edits,
    expectedRevision: expectedRevision,
  );

  /// `aspect_guidelines/<aspect>/aspect.yaml`.
  RecordRead<AspectGuideline> readAspect(String aspect) => readRecordFile(
    _ai(AspectGuideline.storage, {'aspect': aspect}),
    PomCodecs.aspect,
  );

  /// An aspect changed by [edits].
  RecordWriteResult editAspect(
    String aspect,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    _ai(AspectGuideline.storage, {'aspect': aspect}),
    PomCodecs.aspect,
    edits,
    expectedRevision: expectedRevision,
  );

  /// `aspect_guidelines/<aspect>/section.yaml`.
  RecordRead<AspectGuidelineSection> readAspectSection(String aspect) =>
      readRecordFile(
        _ai(AspectGuidelineSection.storage, {'aspect': aspect}),
        PomCodecs.aspectSection,
      );

  /// An aspect-guideline section changed by [edits].
  RecordWriteResult editAspectSection(
    String aspect,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    _ai(AspectGuidelineSection.storage, {'aspect': aspect}),
    PomCodecs.aspectSection,
    edits,
    expectedRevision: expectedRevision,
  );

  /// `aspect_guidelines/package_types/package_types.yaml`.
  RecordRead<PackageTypesFile> readPackageTypes() =>
      readRecordFile(_ai(PackageTypesFile.storage, {}), PomCodecs.packageTypes);

  /// The package types changed by [edits].
  RecordWriteResult editPackageTypes(
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    _ai(PackageTypesFile.storage, {}),
    PomCodecs.packageTypes,
    edits,
    expectedRevision: expectedRevision,
  );

  /// The Tom root's `workspace_aspects.yaml`.
  String get workspaceAspectsFile =>
      p.join(corpusRoot, WorkspaceAspects.storage.locate({}));

  /// The workspace level's aspect choices.
  RecordRead<WorkspaceAspects> readWorkspaceAspects() =>
      readRecordFile(workspaceAspectsFile, PomCodecs.workspaceAspects);

  /// The workspace level's aspect choices changed by [edits].
  RecordWriteResult editWorkspaceAspects(
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
  }) => editRecordFile(
    workspaceAspectsFile,
    PomCodecs.workspaceAspects,
    edits,
    expectedRevision: expectedRevision,
  );

  // ── Memory and reviews ─────────────────────────────────────────────────

  /// Quest [quest]'s memory file [file] (`facts`, `facts-<suffix>`, without
  /// `.md`) as `{sections, factEntries}`; null when it does not exist.
  /// Throws a [PomReadException] when it does not read.
  Map<String, Object?>? readMemory(String quest, [String file = 'facts']) {
    final f = File(
      _ai(MemoryCuratedSection.storage, {'quest': quest, 'file': file}),
    );
    return f.existsSync() ? parseMemoryCurated(f.readAsStringSync()) : null;
  }

  /// [host]'s memory candidates of quest [quest] as `{entries}`; null when
  /// there are none.
  Map<String, Object?>? readMemoryCandidates(String quest, String host) {
    final f = File(
      _ai(MemoryCandidate.storage, {'quest': quest, 'host': host}),
    );
    return f.existsSync() ? parseMemoryCandidates(f.readAsStringSync()) : null;
  }

  /// The review record of round [round] of [unit] in quest [quest]; null
  /// when it does not exist.
  ReviewRecord? readReviewRecord(String quest, String unit, int round) {
    final f = File(
      _ai(ReviewRecord.storage, {
        'quest': quest,
        'unit': unit,
        'round': '$round',
      }),
    );
    if (!f.existsSync()) return null;
    return ReviewRecord.fromJson(parseReviewRecord(f.readAsStringSync()));
  }

  /// Every review record of quest [quest], by unit and round.
  List<ReviewRecord> reviewRecords(String quest) {
    final dir = Directory(p.join(questFolderOf(quest), 'reviews'));
    if (!dir.existsSync()) return const [];
    final out = <ReviewRecord>[];
    final files = [
      for (final f in dir.listSync(recursive: true).whereType<File>())
        if (RegExp(r'review-[1-9]\d*\.md$').hasMatch(f.path)) f.path,
    ]..sort();
    for (final file in files) {
      out.add(
        ReviewRecord.fromJson(parseReviewRecord(File(file).readAsStringSync())),
      );
    }
    return out;
  }

  // ── The quest configuration, under the lock protocol ───────────────────

  String _lockHost() => host ?? Platform.localHostname.split('.').first;

  /// The quest's configuration file, the same on every host.
  String questConfigFile(String quest) =>
      _ai(QuestExtensionConfig.storage, {'quest': quest});

  /// One host's configuration file of the quest (default this machine's).
  String hostConfigFile(String quest, [String? host]) => _ai(
    QuestHostExtensionConfig.storage,
    {'quest': quest, 'host': host ?? _lockHost()},
  );

  /// The quest's configuration file, read (a missing file is a problem
  /// `missing`: the quest has no configuration yet).
  RecordRead<QuestExtensionConfig> readQuestConfig(String quest) =>
      readRecordFile(questConfigFile(quest), PomCodecs.questConfig);

  /// A host's configuration file of the quest, read.
  RecordRead<QuestHostExtensionConfig> readHostConfig(
    String quest, [
    String? host,
  ]) => readRecordFile(hostConfigFile(quest, host), PomCodecs.hostConfig);

  /// The quest's configuration changed by [edits] under the lock (created
  /// when missing): the file read again under the lock and only these edits
  /// applied to what it holds then.
  RecordWriteResult editQuestConfig(
    String quest,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
    Duration? lockWait,
  }) => editRecordFile(
    questConfigFile(quest),
    PomCodecs.questConfig,
    edits,
    expectedRevision: expectedRevision,
    create: RecordCreate.allowed,
    lockHost: _lockHost(),
    lockWait: lockWait,
  );

  /// A host's configuration of the quest changed by [edits] under the lock
  /// (created when missing).
  RecordWriteResult editHostConfig(
    String quest,
    List<YamlDocumentEdit> edits, {
    String? forHost,
    String? expectedRevision,
    Duration? lockWait,
  }) => editRecordFile(
    hostConfigFile(quest, forHost),
    PomCodecs.hostConfig,
    edits,
    expectedRevision: expectedRevision,
    create: RecordCreate.allowed,
    lockHost: _lockHost(),
    lockWait: lockWait,
  );

  /// Quest [quest]'s two configuration layers and their overlay.
  QuestConfigLayers readQuestConfigLayers(String quest, [String? host]) {
    final questRead = readQuestConfig(quest);
    final hostRead = readHostConfig(quest, host);
    return QuestConfigLayers(
      questRead,
      hostRead,
      mergeConfigLayers(_sectionOf(questRead), _sectionOf(hostRead)),
    );
  }

  /// Sets the configuration key [keyPath] of the quest layer in the quest
  /// file (`host: false`) or this host's file (`host: true`); a null
  /// [value] removes it. Only that key changes.
  RecordWriteResult setQuestConfigKey(
    String quest,
    List<String> keyPath,
    Object? value, {
    bool inHostFile = false,
    String? expectedRevision,
  }) {
    final target = <Object>[questConfigSection, ...keyPath];
    final edit = value == null
        ? YamlDocumentEdit('remove', target)
        : YamlDocumentEdit('set', target, value);
    final result = inHostFile
        ? editHostConfig(quest, [edit], expectedRevision: expectedRevision)
        : editQuestConfig(quest, [edit], expectedRevision: expectedRevision);
    // A key that is not there is removed already.
    if (value == null && result.code == 'path') {
      return RecordWriteResult(
        ok: true,
        path: result.path,
        before: result.before,
        after: result.before,
        revision: result.revision,
      );
    }
    return result;
  }

  // ── Release-todo runs and partner placements, under the lock ───────────

  /// The run record of release phase todo [todo]
  /// (`config/release-todo-run.<todo>.yaml`).
  String releaseTodoRunFile(String quest, String todo) =>
      p.join(questFolderOf(quest), 'config', 'release-todo-run.$todo.yaml');

  /// The run record of release phase todo [todo], read.
  RecordRead<ReleaseTodoRunRecord> readReleaseTodoRun(
    String quest,
    String todo,
  ) =>
      readRecordFile(releaseTodoRunFile(quest, todo), PomCodecs.releaseTodoRun);

  /// Writes the run record of [todo] as [record] under the lock: a new file
  /// whole, else only what differs.
  RecordWriteResult writeReleaseTodoRun(
    String quest,
    String todo,
    Map<String, Object?> record, {
    String? expectedRevision,
    Duration? lockWait,
  }) => editRecordFile(
    releaseTodoRunFile(quest, todo),
    PomCodecs.releaseTodoRun,
    [YamlDocumentEdit('set', const [], record)],
    expectedRevision: expectedRevision,
    create: RecordCreate.allowed,
    lockHost: _lockHost(),
    lockWait: lockWait,
  );

  /// The run record of [todo] changed by [edits] under the lock.
  RecordWriteResult editReleaseTodoRun(
    String quest,
    String todo,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
    Duration? lockWait,
  }) => editRecordFile(
    releaseTodoRunFile(quest, todo),
    PomCodecs.releaseTodoRun,
    edits,
    expectedRevision: expectedRevision,
    lockHost: _lockHost(),
    lockWait: lockWait,
  );

  /// Removes the run record of [todo] under the lock (its release todo ended
  /// or was reset); a missing one is no error.
  RecordWriteResult removeReleaseTodoRun(
    String quest,
    String todo, {
    String? expectedRevision,
    Duration? lockWait,
  }) => lockedRewrite(
    releaseTodoRunFile(quest, todo),
    PomCodecs.releaseTodoRun,
    (_) => null,
    format: RunningStateFormat.yaml,
    lockHost: _lockHost(),
    expectedRevision: expectedRevision,
    lockWait: lockWait,
  );

  /// The quest's partner placements (`config/partner-placements.<quest>.yaml`).
  String partnerPlacementsFile(String quest) =>
      p.join(questFolderOf(quest), 'config', 'partner-placements.$quest.yaml');

  /// The quest's partner placements, read.
  RecordRead<PartnerPlacements> readPartnerPlacements(String quest) =>
      readRecordFile(partnerPlacementsFile(quest), PomCodecs.partnerPlacements);

  /// The quest's partner placements changed by [edits] under the lock
  /// (created when missing).
  RecordWriteResult editPartnerPlacements(
    String quest,
    List<YamlDocumentEdit> edits, {
    String? expectedRevision,
    Duration? lockWait,
  }) => editRecordFile(
    partnerPlacementsFile(quest),
    PomCodecs.partnerPlacements,
    edits,
    expectedRevision: expectedRevision,
    create: RecordCreate.allowed,
    lockHost: _lockHost(),
    lockWait: lockWait,
  );

  // ── Journals ───────────────────────────────────────────────────────────

  /// [host]'s Q&A journal of quest [quest] as `{entries}`; null when it
  /// does not exist. Throws a [PomReadException] when it does not read.
  Map<String, Object?>? readQaJournal(String quest, String host) {
    final f = File(
      p.join(questFolderOf(quest), qaJournalFileName(quest, host)),
    );
    return f.existsSync()
        ? parseQaJournal(f.readAsStringSync(), host: host)
        : null;
  }

  /// Appends [entries] to this host's Q&A journal of [quest] (append only).
  String appendQaJournal(String quest, List<QaJournalEntry> entries) =>
      appendQaJournalEntries(questFolderOf(quest), quest, _lockHost(), entries);

  /// [host]'s trail of quest [quest] as `{entries}`; null when it does not
  /// exist.
  Map<String, Object?>? readHostTrail(String quest, String host) {
    final f = File(_ai(HostTrailEntry.storage, {'quest': quest, 'host': host}));
    return f.existsSync() ? parseHostTrail(f.readAsStringSync()) : null;
  }

  /// Appends [entry] to its host's trail of quest [quest] (append only).
  String appendHostTrail(String quest, HostTrailEntry entry) =>
      appendHostTrailEntry(questFolderOf(quest), entry);

  /// Quest [quest]'s Q&A trail, oldest first.
  List<({String file, QaTrail record})> readQuestQaTrail(String quest) =>
      readQaTrail(questFolderOf(quest));

  /// Writes [record] into quest [quest]'s Q&A trail as a new file
  /// (atomic); answers its path.
  String writeQuestQaTrail(String quest, QaTrail record) =>
      writeQaTrail(questFolderOf(quest), record);

  /// Replaces the Q&A trail record [file] with [record] (atomic; only the
  /// host that wrote it).
  void updateQuestQaTrail(String file, QaTrail record) =>
      updateQaTrail(file, record);
}
