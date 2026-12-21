/// The one result format of the build tools: a run, its items and their
/// findings, as every tool on the command-line framework records them
/// (workspace tooling, part Runner).
///
/// A run says what ran where and when; an item is one unit of work (a rule
/// on a scope, a test, a suite, a build or regenerate step, a process) with
/// its status and duration; a finding is one thing an item found wrong. There
/// are no baseline statuses: an item passes or fails on its own findings
/// (exceptions only, no count baselines).
library;

/// The format's version, written into every record; raised only when a
/// change is not backwards compatible.
const resultFormatVersion = 1;

/// What an item is.
enum ResultItemKind {
  rule('rule'),
  test('test'),
  suite('suite'),
  buildStep('build-step'),
  regenerateStep('regenerate-step'),
  process('process');

  const ResultItemKind(this.wire);

  /// The name in the JSON.
  final String wire;
}

/// How an item ended.
enum ResultStatus {
  pass('pass'),
  fail('fail'),
  skip('skip'),
  error('error'),
  timedOut('timed-out');

  const ResultStatus(this.wire);
  final String wire;
}

/// What a status means more closely, where it needs saying.
enum ResultSubStatus {
  /// A failure that was expected (testkit's expected failures).
  expectedFailure('expected-failure'),

  /// The item could not run (a tool missing, a precondition unmet); its
  /// reason says why.
  cannotRun('cannot-run');

  const ResultSubStatus(this.wire);
  final String wire;
}

/// The extent an item covers.
enum ResultScopeKind {
  workspace('workspace'),
  repository('repository'),
  project('project'),
  file('file');

  const ResultScopeKind(this.wire);
  final String wire;
}

/// How much a finding matters.
enum FindingSeverity {
  error('error'),
  warning('warning'),
  note('note');

  const FindingSeverity(this.wire);
  final String wire;
}

T? _byWire<T extends Enum>(
  List<T> values,
  Object? wire,
  String Function(T) of,
) {
  for (final v in values) {
    if (of(v) == wire) return v;
  }
  return null;
}

/// The extent of an item: its kind and its path (relative to the run's root,
/// with `/`; `''` for the workspace).
class ResultScope {
  const ResultScope(this.kind, this.path);

  /// The whole workspace the run was started in.
  const ResultScope.workspace() : kind = ResultScopeKind.workspace, path = '';

  final ResultScopeKind kind;
  final String path;

  Map<String, Object?> toJson() => {'kind': kind.wire, 'path': path};

  static ResultScope fromJson(Map<String, Object?> json) => ResultScope(
    _byWire(ResultScopeKind.values, json['kind'], (k) => k.wire) ??
        ResultScopeKind.workspace,
    json['path'] as String? ?? '',
  );
}

/// Where a finding is: a file and, where known, a range in it.
class FindingLocation {
  const FindingLocation(
    this.file, {
    this.line,
    this.column,
    this.endLine,
    this.endColumn,
  });

  /// Relative to the run's root, with `/`.
  final String file;
  final int? line;
  final int? column;
  final int? endLine;
  final int? endColumn;

  @override
  String toString() =>
      line == null ? file : '$file:$line${column == null ? '' : ':$column'}';

  Map<String, Object?> toJson() => {
    'file': file,
    'line': ?line,
    'column': ?column,
    'endLine': ?endLine,
    'endColumn': ?endColumn,
  };

  static FindingLocation fromJson(Map<String, Object?> json) => FindingLocation(
    json['file'] as String? ?? '',
    line: json['line'] as int?,
    column: json['column'] as int?,
    endLine: json['endLine'] as int?,
    endColumn: json['endColumn'] as int?,
  );
}

/// The exception (a `checks: exceptions:` entry) that covered a finding.
class CoveringException {
  const CoveringException({required this.reason, this.id});

  /// The exception's id, where it has one.
  final String? id;
  final String reason;

  Map<String, Object?> toJson() => {'id': ?id, 'reason': reason};

  static CoveringException fromJson(Map<String, Object?> json) =>
      CoveringException(
        id: json['id'] as String?,
        reason: json['reason'] as String? ?? '',
      );
}

/// One thing an item found wrong.
class Finding {
  const Finding({
    required this.severity,
    required this.code,
    required this.message,
    this.ruleId,
    this.location,
    this.evidence,
    this.exception,
    this.repeat,
  });

  /// The rule that found it (null for a finding that is no rule's, a run
  /// report's message).
  final String? ruleId;
  final FindingSeverity severity;

  /// The message's code, stable across runs (`links.dead.missing-target`).
  final String code;
  final String message;
  final FindingLocation? location;

  /// What shows it: the offending text, the expected and the actual value.
  final String? evidence;

  /// The exception that covered it: an excepted finding is reported, not
  /// failed.
  final CoveringException? exception;

  /// The command that repeats (or fixes) it.
  final String? repeat;

  /// Whether an exception covers it.
  bool get excepted => exception != null;

  Map<String, Object?> toJson() => {
    'ruleId': ?ruleId,
    'severity': severity.wire,
    'code': code,
    'message': message,
    if (location != null) 'location': location!.toJson(),
    'evidence': ?evidence,
    if (exception != null) 'exception': exception!.toJson(),
    'repeat': ?repeat,
  };

  static Finding fromJson(Map<String, Object?> json) => Finding(
    ruleId: json['ruleId'] as String?,
    severity:
        _byWire(FindingSeverity.values, json['severity'], (s) => s.wire) ??
        FindingSeverity.error,
    code: json['code'] as String? ?? '',
    message: json['message'] as String? ?? '',
    location: json['location'] is Map
        ? FindingLocation.fromJson(_map(json['location']))
        : null,
    evidence: json['evidence'] as String?,
    exception: json['exception'] is Map
        ? CoveringException.fromJson(_map(json['exception']))
        : null,
    repeat: json['repeat'] as String?,
  );
}

/// What a test item records beyond its status.
class TestDetails {
  const TestDetails({
    required this.file,
    required this.name,
    this.groups = const [],
    this.result,
    this.expectation,
    this.failureLines = const [],
  });

  /// The test file, relative to the project.
  final String file;
  final String name;
  final List<String> groups;

  /// The result and the expectation as testkit records them (`OK`, `X`).
  final String? result;
  final String? expectation;

  /// The failure's first lines.
  final List<String> failureLines;

  Map<String, Object?> toJson() => {
    'file': file,
    'name': name,
    if (groups.isNotEmpty) 'groups': groups,
    'result': ?result,
    'expectation': ?expectation,
    if (failureLines.isNotEmpty) 'failureLines': failureLines,
  };

  static TestDetails fromJson(Map<String, Object?> json) => TestDetails(
    file: json['file'] as String? ?? '',
    name: json['name'] as String? ?? '',
    groups: _strings(json['groups']),
    result: json['result'] as String?,
    expectation: json['expectation'] as String?,
    failureLines: _strings(json['failureLines']),
  );
}

/// One unit of work of a run.
class ResultItem {
  const ResultItem({
    required this.kind,
    required this.id,
    required this.scope,
    required this.status,
    this.subStatus,
    this.reason,
    this.duration,
    this.fromCache = false,
    this.inputsHash,
    this.findings = const [],
    int? findingCount,
    this.test,
    this.logPath,
  }) : _findingCount = findingCount;

  final ResultItemKind kind;

  /// The rule id, test id, step or command name.
  final String id;
  final ResultScope scope;
  final ResultStatus status;
  final ResultSubStatus? subStatus;

  /// Why: the cannot-run reason, a failure's message.
  final String? reason;
  final Duration? duration;
  final bool fromCache;

  /// The hash of the inputs it judged (part Runner's cache key).
  final String? inputsHash;
  final List<Finding> findings;
  final int? _findingCount;
  final TestDetails? test;

  /// The path of its full log.
  final String? logPath;

  /// How many findings it had (the findings themselves may be left out,
  /// e.g. a gate that only counts).
  int get findingCount => _findingCount ?? findings.length;

  Map<String, Object?> toJson() => {
    'kind': kind.wire,
    'id': id,
    'scope': scope.toJson(),
    'status': status.wire,
    if (subStatus != null) 'subStatus': subStatus!.wire,
    'reason': ?reason,
    if (duration != null) 'durationMs': duration!.inMilliseconds,
    if (fromCache) 'fromCache': true,
    'inputsHash': ?inputsHash,
    'findingCount': findingCount,
    if (findings.isNotEmpty) 'findings': [for (final f in findings) f.toJson()],
    if (test != null) 'test': test!.toJson(),
    'logPath': ?logPath,
  };

  static ResultItem fromJson(Map<String, Object?> json) => ResultItem(
    kind:
        _byWire(ResultItemKind.values, json['kind'], (k) => k.wire) ??
        ResultItemKind.process,
    id: json['id'] as String? ?? '',
    scope: json['scope'] is Map
        ? ResultScope.fromJson(_map(json['scope']))
        : const ResultScope.workspace(),
    status:
        _byWire(ResultStatus.values, json['status'], (s) => s.wire) ??
        ResultStatus.error,
    subStatus: _byWire(
      ResultSubStatus.values,
      json['subStatus'],
      (s) => s.wire,
    ),
    reason: json['reason'] as String?,
    duration: json['durationMs'] is int
        ? Duration(milliseconds: json['durationMs']! as int)
        : null,
    fromCache: json['fromCache'] == true,
    inputsHash: json['inputsHash'] as String?,
    findings: [
      for (final f in (json['findings'] as List<Object?>?) ?? const [])
        if (f is Map) Finding.fromJson(_map(f)),
    ],
    findingCount: json['findingCount'] as int?,
    test: json['test'] is Map ? TestDetails.fromJson(_map(json['test'])) : null,
    logPath: json['logPath'] as String?,
  );
}

/// A timed part of a run: a startup phase, a command, a pipeline step.
class TimedPart {
  const TimedPart(this.name, this.duration, {this.ok = true});

  /// `startup`, `:compiler`, `pipeline build: buildkit :versioner`, ...
  final String name;
  final Duration duration;

  /// False for a part that failed (a pipeline step).
  final bool ok;

  Map<String, Object?> toJson() => {
    'name': name,
    'durationMs': duration.inMilliseconds,
    if (!ok) 'ok': false,
  };

  static TimedPart fromJson(Map<String, Object?> json) => TimedPart(
    json['name'] as String? ?? '',
    Duration(milliseconds: json['durationMs'] as int? ?? 0),
    ok: json['ok'] != false,
  );
}

/// A repository's state when the run started.
class RepositoryState {
  const RepositoryState(this.path, {this.commit, this.dirty});

  final String path;
  final String? commit;
  final bool? dirty;

  Map<String, Object?> toJson() => {
    'path': path,
    'commit': ?commit,
    'dirty': ?dirty,
  };

  static RepositoryState fromJson(Map<String, Object?> json) => RepositoryState(
    json['path'] as String? ?? '',
    commit: json['commit'] as String?,
    dirty: json['dirty'] as bool?,
  );
}

/// One run of a tool: what ran where and when, its items, its timed parts.
class RunRecord {
  const RunRecord({
    required this.id,
    required this.tool,
    required this.command,
    required this.start,
    required this.end,
    required this.exitCode,
    this.arguments = const [],
    this.toolVersion,
    this.dartSdk,
    this.host,
    this.os,
    this.root,
    this.selection,
    this.repositories = const [],
    this.cacheHits,
    this.cacheMisses,
    this.parts = const [],
    this.loadStart,
    this.loadEnd,
    this.items = const [],
  });

  /// `<yyyymmdd-HHMMSS>-<host>-<random>`: unique, sorts by start.
  final String id;

  /// The tool (`buildkit`, a script's name).
  final String tool;

  /// What ran: the commands (`:compiler :versioner`), a pipeline's name, a
  /// script's step.
  final String command;

  /// The arguments as given.
  final List<String> arguments;
  final String? toolVersion;
  final String? dartSdk;

  /// The fleet host id, else the host name.
  final String? host;
  final String? os;
  final DateTime start;
  final DateTime end;

  /// The folder the run worked from (absolute).
  final String? root;

  /// The selection, as written (`-p tom_core*`, `--changed`).
  final String? selection;

  /// The repositories' commits and whether their trees were dirty.
  final List<RepositoryState> repositories;
  final int? cacheHits;
  final int? cacheMisses;
  final int exitCode;

  /// The run's timed parts: startup, each command, each pipeline step.
  final List<TimedPart> parts;

  /// The 1-minute load average at the start and the end, where it is cheap
  /// to read.
  final double? loadStart;
  final double? loadEnd;
  final List<ResultItem> items;

  Duration get duration => end.difference(start);

  /// The record with only [items] (a project's part of a run).
  RunRecord withItems(List<ResultItem> items) => copyWith(items: items);

  /// The record with the fields given replaced.
  RunRecord copyWith({
    List<String>? arguments,
    String? toolVersion,
    List<TimedPart>? parts,
    double? loadStart,
    double? loadEnd,
    List<ResultItem>? items,
  }) => RunRecord(
    id: id,
    tool: tool,
    command: command,
    arguments: arguments ?? this.arguments,
    toolVersion: toolVersion ?? this.toolVersion,
    dartSdk: dartSdk,
    host: host,
    os: os,
    start: start,
    end: end,
    root: root,
    selection: selection,
    repositories: repositories,
    cacheHits: cacheHits,
    cacheMisses: cacheMisses,
    exitCode: exitCode,
    parts: parts ?? this.parts,
    loadStart: loadStart ?? this.loadStart,
    loadEnd: loadEnd ?? this.loadEnd,
    items: items ?? this.items,
  );

  /// The count of items per status.
  Map<ResultStatus, int> get statusCounts => {
    for (final s in ResultStatus.values)
      s: items.where((i) => i.status == s).length,
  };

  Map<String, Object?> toJson() => {
    'formatVersion': resultFormatVersion,
    'run': {
      'id': id,
      'tool': tool,
      'command': command,
      if (arguments.isNotEmpty) 'arguments': arguments,
      'toolVersion': ?toolVersion,
      'dartSdk': ?dartSdk,
      'host': ?host,
      'os': ?os,
      'start': start.toUtc().toIso8601String(),
      'end': end.toUtc().toIso8601String(),
      'durationMs': duration.inMilliseconds,
      'root': ?root,
      'selection': ?selection,
      if (repositories.isNotEmpty)
        'repositories': [for (final r in repositories) r.toJson()],
      if (cacheHits != null || cacheMisses != null)
        'cache': {'hits': cacheHits ?? 0, 'misses': cacheMisses ?? 0},
      'exitCode': exitCode,
      if (parts.isNotEmpty) 'parts': [for (final p in parts) p.toJson()],
      if (loadStart != null || loadEnd != null)
        'load': {'start': ?loadStart, 'end': ?loadEnd},
    },
    'items': [for (final i in items) i.toJson()],
  };

  static RunRecord fromJson(Map<String, Object?> json) {
    final run = _map(json['run']);
    final cache = run['cache'] is Map ? _map(run['cache']) : null;
    final load = run['load'] is Map ? _map(run['load']) : null;
    return RunRecord(
      id: run['id'] as String? ?? '',
      tool: run['tool'] as String? ?? '',
      command: run['command'] as String? ?? '',
      arguments: _strings(run['arguments']),
      toolVersion: run['toolVersion'] as String?,
      dartSdk: run['dartSdk'] as String?,
      host: run['host'] as String?,
      os: run['os'] as String?,
      start: DateTime.parse(run['start'] as String),
      end: DateTime.parse(run['end'] as String),
      root: run['root'] as String?,
      selection: run['selection'] as String?,
      repositories: [
        for (final r in (run['repositories'] as List<Object?>?) ?? const [])
          if (r is Map) RepositoryState.fromJson(_map(r)),
      ],
      cacheHits: cache?['hits'] as int?,
      cacheMisses: cache?['misses'] as int?,
      exitCode: run['exitCode'] as int? ?? 0,
      parts: [
        for (final p in (run['parts'] as List<Object?>?) ?? const [])
          if (p is Map) TimedPart.fromJson(_map(p)),
      ],
      loadStart: (load?['start'] as num?)?.toDouble(),
      loadEnd: (load?['end'] as num?)?.toDouble(),
      items: [
        for (final i in (json['items'] as List<Object?>?) ?? const [])
          if (i is Map) ResultItem.fromJson(_map(i)),
      ],
    );
  }
}

Map<String, Object?> _map(Object? m) => {
  for (final e in (m! as Map).entries) '${e.key}': e.value,
};

List<String> _strings(Object? list) =>
    list is List ? [for (final e in list) '$e'] : const [];
