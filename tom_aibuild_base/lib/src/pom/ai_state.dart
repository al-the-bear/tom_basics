/// The AI state of a Tom root as the model reads it: the quests, the fleet
/// setup and the todo corpus. Everything here is read on first use, so a
/// tool that only needs projects pays nothing for it.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../fom/fleet.dart';
import 'quest.dart';

/// The quest descriptors' folder under the AI folder.
const kQuestDescriptorsDir = 'quest_repos';

/// The suffix of a quest's record and descriptor files.
const kQuestRecordSuffix = 'quest.yaml';

/// The AI state below the AI folder ([folder], root-relative) and the fleet
/// setup in the configuration folder.
class AiState {
  AiState({
    required ModelPaths paths,
    required this.folder,
    required this.fleetPath,
  }) : _paths = paths;

  /// The AI state of [model]'s root: its `_ai` folder and its fleet setup
  /// (`.tom/fleet.yaml`). One instance per model, so what it reads (and the
  /// problems it finds) is read once.
  factory AiState.of(WorkspaceModel model) => _ofModel[model] ??= AiState(
    paths: model.paths,
    folder: model.root.aiFolder,
    fleetPath: '${model.root.configFolder}/fleet.yaml',
  );

  static final _ofModel = Expando<AiState>('AiState.of');

  final ModelPaths _paths;

  /// The AI folder relative to the root (`_ai`).
  final String folder;

  /// `.tom/fleet.yaml` relative to the root.
  final String fleetPath;

  /// What reading the AI state found wrong: a record, descriptor or fleet
  /// setup that does not read. Filled as the parts are read.
  final List<DiscoveryProblem> problems = [];

  /// Whether the AI folder exists on this host.
  bool get exists => Directory(_paths.join(folder)).existsSync();

  List<Quest>? _quests;

  /// Every quest, sorted by id: each folder under `quests/`, and each
  /// descriptor in `quest_repos/` whose quest has no folder here.
  List<Quest> get quests => _quests ??= _readQuests();

  /// The quest [id], or null.
  Quest? quest(String id) {
    for (final q in quests) {
      if (q.id == id) return q;
    }
    return null;
  }

  FleetSetup? _fleet;
  bool _fleetRead = false;

  /// The fleet setup, or null when the root has none (or it does not read:
  /// then [problems] says why).
  FleetSetup? get fleet {
    if (_fleetRead) return _fleet;
    _fleetRead = true;
    final file = File(_paths.join(fleetPath));
    if (!file.existsSync()) return null;
    try {
      return _fleet = FleetSetup.parse(file.readAsStringSync());
    } on FormatException catch (e) {
      // A YamlException is a FormatException too.
      _problem(fleetPath, e.message);
    }
    return null;
  }

  /// The todo corpus: every quest's todo files, in quest order.
  List<QuestTodoFile> get todoFiles => [for (final q in quests) ...q.todoFiles];

  List<Quest> _readQuests() {
    final descriptors = _readDescriptors();
    final byId = <String, Quest>{};
    final questsDir = Directory(_paths.join('$folder/quests'));
    if (questsDir.existsSync()) {
      for (final d in questsDir.listSync().whereType<Directory>()) {
        final id = p.basename(d.path);
        if (id.startsWith('.')) continue;
        final recordRel = '$folder/quests/$id/$kQuestRecordSuffix';
        final record = _readYamlMap(recordRel);
        final descriptor = descriptors[id];
        byId[id] = Quest(
          id: id,
          paths: _paths,
          folder: '$folder/quests/$id',
          recordPath: record == null ? null : recordRel,
          record: record,
          descriptorPath: descriptor?.path,
          descriptor: descriptor?.map,
        );
      }
    }
    for (final e in descriptors.entries) {
      byId.putIfAbsent(
        e.key,
        () => Quest(
          id: e.key,
          paths: _paths,
          descriptorPath: e.value.path,
          descriptor: e.value.map,
        ),
      );
    }
    return byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  }

  Map<String, ({String path, Map<String, Object?> map})> _readDescriptors() {
    final out = <String, ({String path, Map<String, Object?> map})>{};
    final dir = Directory(_paths.join('$folder/$kQuestDescriptorsDir'));
    if (!dir.existsSync()) return out;
    for (final f in dir.listSync().whereType<File>()) {
      final name = p.basename(f.path);
      if (!name.endsWith('.$kQuestRecordSuffix')) continue;
      final id = name.substring(0, name.length - kQuestRecordSuffix.length - 1);
      final rel = '$folder/$kQuestDescriptorsDir/$name';
      final map = _readYamlMap(rel);
      if (map != null) out[id] = (path: rel, map: map);
    }
    return out;
  }

  /// The mapping of the YAML file [rel], or null when it is missing; a file
  /// that does not read, or is no mapping, is a problem and null.
  Map<String, Object?>? _readYamlMap(String rel) {
    final file = File(_paths.join(rel));
    if (!file.existsSync()) return null;
    try {
      final map = yamlMapOf(loadYaml(file.readAsStringSync()));
      if (map == null) _problem(rel, 'not a mapping');
      return map;
    } on YamlException catch (e) {
      _problem(rel, e.message);
      return null;
    }
  }

  void _problem(String rel, String message) => problems.add(
    DiscoveryProblem(DiscoveryProblemCode.recordInvalid, rel, message),
  );
}

/// The AI state of a [WorkspaceModel], read on first use: `model.ai` is
/// [AiState.of] (the model itself is tom_build_kit_base's and knows nothing of
/// `_ai`).
extension WorkspaceModelAi on WorkspaceModel {
  /// The quests, the fleet setup and the todo corpus of the model's root.
  AiState get ai => AiState.of(this);
}
