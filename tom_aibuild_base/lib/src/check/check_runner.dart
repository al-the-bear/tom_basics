/// The runner of `buildkit :check` (workspace tooling, part Runner): the
/// applicable rules over a selection of the workspace in one pass, one item
/// per rule and scope, the items batched per project (or repository) and the
/// batches spread over worker isolates, every verdict cached, exceptions
/// applied, one record in the one result format.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:collection/collection.dart' show mergeSort;
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../ai/quest.dart';
import '../config/checks_config.dart';
import '../config/typed_config.dart';
import '../model/layout.dart';
import '../model/workspace_model.dart';
import '../stats/script_stats.dart' show ScriptRuns;
import 'builtin_rules.dart';
import 'rule.dart';
import 'rules/project_identity.dart' show ProjectIdEntry;
import 'snapshot.dart';
import 'verdict_cache.dart';

/// What a run covers. Empty lists select everything.
class CheckSelection {
  const CheckSelection({
    this.projects = const [],
    this.repositories = const [],
    this.paths = const [],
    this.rules = const [],
    this.changed = false,
    this.scopes = const [],
    this.staged = false,
  });

  /// `--scope`: only the items whose scope is at or below one of these
  /// paths (relative to the Tom root, or absolute) — `_ai` runs the AI
  /// state's repository rules and nothing else.
  final List<String> scopes;

  /// `--staged`: the commit being made is judged (the git index against
  /// HEAD), by the rules that judge a commit ([CheckRule.staged]); the
  /// others do not run, and nothing is served from or written to the cache.
  final bool staged;

  /// Project globs, matched with a project's id, name or path.
  final List<String> projects;

  /// Repository paths (relative to the Tom root).
  final List<String> repositories;

  /// Paths relative to the Tom root (or absolute): the projects at or below
  /// them, or holding them.
  final List<String> paths;

  /// Rule ids or groups (`links` selects `links.*`).
  final List<String> rules;

  /// `--changed`: the full selection runs (served from the cache), the
  /// report keeps the findings in changed files and the new ones elsewhere.
  final bool changed;

  /// Whether anything but the rules and [scopes] narrows the scopes
  /// ([scopes] filters the items afterwards).
  bool get narrowsScopes =>
      projects.isNotEmpty || repositories.isNotEmpty || paths.isNotEmpty;

  /// The selection as written in the record.
  String describe() => [
    for (final x in projects) '-p $x',
    for (final x in repositories) '--repo $x',
    for (final x in paths) '--path $x',
    for (final x in rules) '--rule $x',
    for (final x in scopes) '--scope $x',
    if (changed) '--changed',
    if (staged) '--staged',
  ].join(' ');
}

/// Answers whether the condition [expression] holds for [scope].
typedef ConditionEvaluator =
    Future<bool> Function(String expression, RuleScope scope);

/// How the runner runs.
class CheckOptions {
  const CheckOptions({
    this.selection = const CheckSelection(),
    this.useCache = true,
    this.jobs = 1,
    this.tool = 'buildkit',
    this.toolVersion,
    this.today,
    this.cacheFolder,
    this.hashCacheFile,
    this.interpreterJobs = 1,
    this.conditions,
    this.itemTimeout,
    this.fix = false,
  });

  /// `--fix`: the repairs of the selected rules ([CheckRule.fix]) run
  /// before the checks, which then report what is left.
  final bool fix;

  /// How long an item may run, for every rule; null: each rule's own
  /// [CheckRule.timeout].
  final Duration? itemTimeout;

  final CheckSelection selection;

  /// Of the [jobs] workers, how many run D4rt batches (each pays one
  /// warm-up of its interpreter and keeps it for the run); the others run
  /// only native batches.
  final int interpreterJobs;

  /// Evaluates a condition (an eval callback: a rule's `applies`, a
  /// `checks: when:` entry) for a scope; null when the process has no
  /// interpreter, and an item with a condition is then an error.
  final ConditionEvaluator? conditions;

  /// False (`--no-cache`): every item runs.
  final bool useCache;

  /// Worker isolates; 1 runs the batches in this isolate.
  final int jobs;
  final String tool;
  final String? toolVersion;

  /// The date `until` dates are compared with (tests); default today.
  final DateTime? today;

  /// The verdict cache folder; default the workspace folder's
  /// `.dart_tool/buildkit/check-cache`.
  final String? cacheFolder;

  /// The hash cache file; default the workspace folder's
  /// `.dart_tool/buildkit/check-hashes.json`.
  final String? hashCacheFile;
}

/// One item of a run: a rule on a scope.
class _Item {
  _Item(this.rule, this.scope, this.settings, this.base);

  final CheckRule rule;
  final RuleScope scope;
  final RuleSettings settings;

  /// The folder exceptions of each level are relative to, by level and file
  /// ([_baseKey]).
  final Map<String, String> base;
  late Map<String, Object?> parameters;
  late CheckSeverity severity;
  final List<RuleFinding> notAllowed = [];
  String? key;
  CachedVerdict? verdict;
  bool fromCache = false;
  Duration duration = Duration.zero;
  bool off = false;
  String? offReason;
}

/// A batch as sent to a worker: plain data and the rules.
class _BatchJob {
  _BatchJob(
    this.tomRoot,
    this.scopePath,
    this.files,
    this.items, {
    this.changed = const [],
    this.staged = false,
  });

  final String tomRoot;

  /// `--staged`: the run judges the commit being made.
  final bool staged;
  final String scopePath;
  final List<String> files;

  /// The scope's files changed against HEAD ([ScopeSnapshot.changed]).
  final List<String> changed;
  final List<
    ({
      CheckRule rule,
      RuleScope scope,
      Map<String, Object?> parameters,
      Duration timeout,
    })
  >
  items;

  /// The same batch from item [from] on.
  _BatchJob from(int from) => _BatchJob(
    tomRoot,
    scopePath,
    files,
    items.sublist(from),
    changed: changed,
    staged: staged,
  );
}

/// What an item answers: its findings or error, its duration, and whether
/// it was stopped at its timeout.
typedef _ItemOutcome = ({
  List<RuleFinding> findings,
  String? error,
  int micros,
  bool timedOut,
  bool cannotRun,
});

/// What a batch answers: per item its outcome, and the batch's own time.
typedef _BatchResult = ({List<_ItemOutcome> items, int micros});

/// The outcome of an item stopped after [elapsed] at its [timeout].
_ItemOutcome _timedOut(Duration timeout, Duration elapsed) => (
  findings: const <RuleFinding>[],
  error: 'stopped after its timeout of ${_seconds(timeout)}',
  micros: elapsed.inMicroseconds,
  timedOut: true,
  cannotRun: false,
);

String _seconds(Duration d) => d.inMilliseconds % 1000 == 0
    ? '${d.inSeconds} s'
    : '${d.inMilliseconds} ms';

/// Runs [item] of a batch on [snapshot].
Future<_ItemOutcome> _runItem(
  ({
    CheckRule rule,
    RuleScope scope,
    Map<String, Object?> parameters,
    Duration timeout,
  })
  item,
  ScopeSnapshot snapshot,
) async {
  final itemWatch = Stopwatch()..start();
  try {
    final findings = await item.rule.check(
      RuleContext(
        scope: item.scope,
        parameters: item.parameters,
        snapshot: snapshot,
      ),
    );
    return (
      findings: findings,
      error: null,
      micros: itemWatch.elapsedMicroseconds,
      timedOut: false,
      cannotRun: false,
    );
  } on RuleCannotRun catch (e) {
    return (
      findings: const <RuleFinding>[],
      error: e.reason,
      micros: itemWatch.elapsedMicroseconds,
      timedOut: false,
      cannotRun: true,
    );
  } catch (e) {
    return (
      findings: const <RuleFinding>[],
      error: '$e',
      micros: itemWatch.elapsedMicroseconds,
      timedOut: false,
      cannotRun: false,
    );
  }
}

ScopeSnapshot _snapshotOf(_BatchJob job) => ScopeSnapshot(
  tomRoot: job.tomRoot,
  scopePath: job.scopePath,
  files: job.files,
  changed: job.changed,
  staged: job.staged,
);

/// Runs a native batch in this isolate: an item past its timeout is
/// reported `timed-out` when it yields (a rule that never yields cannot be
/// stopped here; D4rt batches run in a worker isolate, which can).
Future<_BatchResult> _runBatch(_BatchJob job) async {
  final watch = Stopwatch()..start();
  final snapshot = _snapshotOf(job);
  final out = <_ItemOutcome>[];
  for (final item in job.items) {
    final itemWatch = Stopwatch()..start();
    out.add(
      await _runItem(item, snapshot).timeout(
        item.timeout,
        onTimeout: () => _timedOut(item.timeout, itemWatch.elapsed),
      ),
    );
  }
  return (items: out, micros: watch.elapsedMicroseconds);
}

/// A long-lived worker isolate of a run: it runs one batch at a time and
/// keeps its isolate's state, a warm D4rt interpreter among it, for the
/// whole run (DP-part-runner-6).
class _Worker {
  _Worker._(this._isolate, this._port, this._send, this._replies);

  final Isolate _isolate;
  final ReceivePort _port;
  final SendPort _send;
  final StreamIterator<Object?> _replies;

  static Future<_Worker> spawn() async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(_workerMain, port.sendPort);
    final replies = StreamIterator<Object?>(port);
    await replies.moveNext();
    return _Worker._(isolate, port, replies.current! as SendPort, replies);
  }

  /// Whether the worker was ended (an item ran past its timeout).
  bool stopped = false;

  /// Runs [job]; the worker answers item by item. An item that does not
  /// answer within its timeout ends the worker: it is reported `timed-out`
  /// and the outcome holds the items up to it ([stopped] is then set).
  Future<_BatchResult> run(_BatchJob job) async {
    final watch = Stopwatch()..start();
    _send.send(job);
    final out = <_ItemOutcome>[];
    for (final item in job.items) {
      final itemWatch = Stopwatch()..start();
      final answered = await _replies.moveNext().timeout(
        item.timeout,
        onTimeout: () => false,
      );
      if (!answered) {
        out.add(_timedOut(item.timeout, itemWatch.elapsed));
        stopped = true;
        close();
        return (items: out, micros: watch.elapsedMicroseconds);
      }
      out.add(_replies.current! as _ItemOutcome);
    }
    if (!await _replies.moveNext()) {
      throw StateError('a check worker ended without an answer');
    }
    return (items: out, micros: watch.elapsedMicroseconds);
  }

  void close() {
    _port.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

void _workerMain(SendPort out) {
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  inbox.listen((message) async {
    final job = message as _BatchJob;
    final snapshot = _snapshotOf(job);
    for (final item in job.items) {
      out.send(await _runItem(item, snapshot));
    }
    out.send('done');
  });
}

/// The outcome of a run: its record and how its batches were timed.
class CheckRun {
  CheckRun(
    this.record,
    this.batches, {
    this.interpreterFirst = const [],
    this.interpreterWarm = const [],
    this.fixes = const [],
  });

  final RunRecord record;

  /// With [CheckOptions.fix]: per item of a rule with a repair, what it
  /// wrote and left for a human.
  final List<({String rule, String scope, RuleFixResult result})> fixes;

  /// Per worker that ran D4rt items, its first one (the interpreter's
  /// warm-up included); empty when no D4rt item ran.
  final List<({int worker, Duration duration})> interpreterFirst;

  /// The D4rt items that ran on an already warm interpreter.
  final List<Duration> interpreterWarm;

  /// Per batch (its scope), how long it took and how many items it ran;
  /// batches served from the cache are not listed.
  final List<({String scope, Duration duration, int items})> batches;
}

/// Runs the rules over a workspace model.
class CheckRunner {
  CheckRunner(
    this.model, {
    this.rules = builtinRules,
    this.options = const CheckOptions(),
  });

  final WorkspaceModel model;
  final List<CheckRule> rules;
  final CheckOptions options;

  String get _workspaceFolder => model.paths.join(model.projectScope);

  /// Runs the selection; answers its record (not stored: the caller stores
  /// it with its run record writer).
  Future<CheckRun> run({List<String> arguments = const []}) async {
    final start = DateTime.now();
    final timer = Stopwatch()..start();
    final parts = <TimedPart>[];
    void mark(String name) {
      parts.add(TimedPart(name, timer.elapsed));
      timer
        ..reset()
        ..start();
    }

    final hashes = HashCache(
      model.root.path,
      file:
          options.hashCacheFile ??
          p.join(
            _workspaceFolder,
            '.dart_tool',
            'buildkit',
            'check-hashes.json',
          ),
    )..load();
    final cache = VerdictCache(
      options.cacheFolder ?? p.join(_workspaceFolder, verdictCacheFolder),
    );

    _all = _allItems();
    final items = [
      for (final item in _all)
        if (_inSelectedScopes(item.scope.path)) item,
    ];
    mark('selection');
    if (items.any((i) => i.rule.condition != null || i.settings.when != null)) {
      await _applyConditions(items);
      mark('conditions');
    }
    final listings = <String, List<String>>{};
    final fixes = <({String rule, String scope, RuleFixResult result})>[];
    if (options.fix) {
      // Before the cache keys: a repair changes the files they hash.
      for (final item in items) {
        if (item.off || item.verdict != null || !item.rule.fixes) continue;
        final result = await item.rule.fix(
          RuleContext(
            scope: item.scope,
            parameters: item.parameters,
            snapshot: ScopeSnapshot(
              tomRoot: model.root.path,
              scopePath: item.scope.path,
              files: _listing(item.scope, listings),
            ),
          ),
        );
        fixes.add((rule: item.rule.id, scope: item.scope.path, result: result));
      }
      listings.clear();
      mark('fixes');
    }
    for (final item in items) {
      // An item whose condition failed has its verdict already: not cached.
      if (item.off || item.verdict != null) continue;
      item.key = _keyOf(item, hashes, listings);
      if (options.useCache &&
          !options.selection.staged &&
          item.rule.inputs.deterministic) {
        final v = cache.read(item.key!);
        if (v != null) {
          item
            ..verdict = v
            ..fromCache = true;
        }
      }
    }
    hashes.save();
    mark('cache keys');

    final batches = await _runBatches(items, listings);
    for (final item in items) {
      if (!item.fromCache &&
          item.verdict != null &&
          !item.verdict!.timedOut &&
          !item.verdict!.cannotRun &&
          item.rule.inputs.deterministic &&
          !options.selection.staged &&
          item.key != null) {
        cache.write(item.key!, item.verdict!);
      }
    }
    cache.prune();
    for (final b in batches) {
      parts.add(TimedPart('batch ${b.scope}', b.duration));
    }
    for (final f in _interpreter.first) {
      parts.add(TimedPart('d4rt first item, worker ${f.worker}', f.duration));
    }
    if (_interpreter.warm.isNotEmpty) {
      parts.add(
        TimedPart(
          'd4rt warm items (${_interpreter.warm.length})',
          _interpreter.warm.fold(Duration.zero, (a, b) => a + b),
        ),
      );
    }
    mark('batches');

    final resultItems = _results(items);
    mark('exceptions');
    final narrowed = options.selection.changed
        ? _narrowToChanged(resultItems)
        : resultItems;
    final failed = narrowed.any(
      (i) =>
          i.status == ResultStatus.fail ||
          i.status == ResultStatus.error ||
          i.status == ResultStatus.timedOut,
    );
    final record = RunRecord(
      id: newRunId(start, model.host),
      tool: options.tool,
      command: ':check',
      arguments: arguments,
      toolVersion: options.toolVersion,
      dartSdk: Platform.version.split(' ').first,
      host: model.host,
      os: Platform.operatingSystem,
      start: start,
      end: DateTime.now(),
      root: _workspaceFolder,
      selection: options.selection.describe(),
      cacheHits: cache.hits,
      cacheMisses: cache.misses,
      exitCode: failed ? 1 : 0,
      parts: parts,
      items: narrowed,
    );
    return CheckRun(
      record,
      batches,
      interpreterFirst: List.of(_interpreter.first),
      interpreterWarm: List.of(_interpreter.warm),
      fixes: fixes,
    );
  }

  // ---------------------------------------------------------------------
  // Items

  List<CheckRule> _selectedRules() {
    final wanted = options.selection.rules;
    final staged = options.selection.staged;
    return [
      for (final r in rules)
        if ((wanted.isEmpty ||
                wanted.any((w) => r.id == w || r.id.startsWith('$w.'))) &&
            (staged ? r.staged != StagedUse.skip : r.staged != StagedUse.only))
          r,
    ];
  }

  bool _projectSelected(Project project) {
    final s = options.selection;
    if (s.projects.isNotEmpty &&
        !s.projects.any((g) {
          final glob = Glob(g, context: p.posix);
          return glob.matches(project.id) ||
              glob.matches(project.name) ||
              glob.matches(project.path);
        })) {
      return false;
    }
    if (s.repositories.isNotEmpty &&
        !s.repositories.any(
          (r) =>
              project.repository != null &&
              model.paths.key(project.repository!) ==
                  model.paths.key(model.paths.relative(r) ?? r),
        )) {
      return false;
    }
    if (s.paths.isNotEmpty &&
        !s.paths.any((raw) {
          final rel = model.paths.relative(raw) ?? raw;
          return model.paths.isAtOrBelow(rel, project.path) ||
              model.paths.isAtOrBelow(project.path, rel);
        })) {
      return false;
    }
    return true;
  }

  /// Every item the selection's rules and projects give, before `--scope`
  /// filters them: what a stale exception is judged against.
  List<_Item> _all = const [];

  /// Whether scope [path] is at or below a `--scope` of the selection (any
  /// without one).
  bool _inSelectedScopes(String path) {
    final scopes = options.selection.scopes;
    return scopes.isEmpty ||
        scopes.any(
          (raw) =>
              model.paths.isAtOrBelow(model.paths.relative(raw) ?? raw, path),
        );
  }

  List<_Item> _allItems() {
    final out = <_Item>[];
    final projects = model.projects.where(_projectSelected).toList();
    for (final rule in _selectedRules()) {
      switch (rule.runClass) {
        case RuleRunClass.file:
        case RuleRunClass.project:
          for (final project in projects) {
            if (rule.target.natures.isNotEmpty &&
                !project.natures.any(rule.target.natures.contains)) {
              continue;
            }
            if (rule.target.repositoryKinds.isNotEmpty &&
                !rule.target.repositoryKinds.contains(
                  _repositoryKind(project.repository),
                )) {
              continue;
            }
            if (!_inScopes(rule, project.path)) continue;
            out.add(
              _item(
                rule,
                RuleScope(
                  rule.runClass,
                  project.path,
                  projectId: project.id,
                  natures: project.natures,
                ),
              ),
            );
          }
        case RuleRunClass.repository:
          for (final repo in _selectedRepositories(projects)) {
            if (rule.target.repositoryKinds.isNotEmpty &&
                !rule.target.repositoryKinds.contains(_kindOf(repo))) {
              continue;
            }
            if (!_inScopes(rule, repo.path)) continue;
            out.add(_item(rule, RuleScope(rule.runClass, repo.path)));
          }
        case RuleRunClass.workspace:
          if (!_inScopes(rule, model.projectScope)) continue;
          out.add(
            _item(
              rule,
              RuleScope(
                rule.runClass,
                model.projectScope,
                projects: _projectIdEntries,
                entries: [
                  for (final e in model.entries)
                    if (e.present) e,
                ],
              ),
            ),
          );
      }
    }
    return out;
  }

  /// The identity of every project of the model, for the workspace rules'
  /// scopes.
  late final List<ProjectIdEntry> _projectIdEntries = [
    for (final x in model.projects)
      ProjectIdEntry(
        path: x.path,
        id: x.id,
        idFromBuildkit: x.idFromBuildkit,
        name: x.name,
        customNatures: x.listing.customNatures,
      ),
  ];

  /// The kind of the repository at [path] (`code`, `fork`, ...); null when
  /// none holds it.
  String? _repositoryKind(String? path) {
    if (path == null) return null;
    final key = model.paths.key(model.paths.relative(path) ?? path);
    for (final r in model.repositories) {
      if (model.paths.key(r.path) == key) return _kindOf(r);
    }
    return null;
  }

  /// A repository's kind for [RuleTarget.repositoryKinds]: its entry's
  /// (`code`, `fork`, ...), `root` for the Tom root's own repository.
  static String? _kindOf(Repository r) =>
      r.kind?.name ?? (r.isRoot ? 'root' : null);

  bool _inScopes(CheckRule rule, String path) =>
      rule.target.scopes.isEmpty ||
      rule.target.scopes.any(
        (s) => model.paths.key(s) == model.paths.key(path),
      );

  /// Evaluates the conditions of the items that are on (the rule's own and
  /// the deepest `checks: when:`); an item whose condition is false is
  /// skipped with it as the reason, one whose condition fails is an error.
  Future<void> _applyConditions(List<_Item> items) async {
    for (final item in items) {
      if (item.off) continue;
      final conditions = [?item.rule.condition, ?item.settings.when?.value];
      for (final c in conditions) {
        final evaluate = options.conditions;
        if (evaluate == null) {
          item.verdict = CachedVerdict(
            const [],
            error: 'the condition `$c` needs the D4rt interpreter',
          );
          break;
        }
        try {
          if (!await evaluate(c, item.scope)) {
            item
              ..off = true
              ..offReason = 'condition false: $c';
            break;
          }
        } catch (e) {
          item.verdict = CachedVerdict(const [], error: 'condition `$c`: $e');
          break;
        }
      }
    }
  }

  Iterable<Repository> _selectedRepositories(List<Project> projects) {
    final s = options.selection;
    final scope = model.projectScope;
    return model.repositories.where((r) {
      if (!r.onDisk || !model.paths.isAtOrBelow(scope, r.path)) return false;
      if (s.repositories.isNotEmpty) {
        return s.repositories.any(
          (x) =>
              model.paths.key(model.paths.relative(x) ?? x) ==
              model.paths.key(r.path),
        );
      }
      if (s.narrowsScopes) {
        return projects.any((x) => x.repository == r.path);
      }
      return true;
    });
  }

  _Item _item(CheckRule rule, RuleScope scope) {
    final abs = scope.path.isEmpty
        ? model.root.path
        : model.paths.join(scope.path);
    final settings = model.ruleSettings(
      rule.id,
      abs,
      defaults: {for (final x in rule.parameters) x.name: x.defaultValue},
      defaultSeverity: rule.severity,
    );
    final base = <String, String>{};
    for (final e in settings.exceptions) {
      base.putIfAbsent(
        _baseKey(e.origin, e.file),
        () => _baseOf(e.origin, e.file, scope),
      );
    }
    final item = _Item(rule, scope, settings, base);
    // Values set at a level the rule does not allow are findings, never
    // applied: the rule's default stands.
    final parameters = <String, Object?>{};
    for (final declared in rule.parameters) {
      final s = settings.parameters[declared.name];
      if (s == null ||
          s.origin == ConfigOrigin.modelDefault ||
          declared.levels.contains(s.origin)) {
        parameters[declared.name] = s?.value ?? declared.defaultValue;
      } else {
        parameters[declared.name] = declared.defaultValue;
        item.notAllowed.add(
          RuleFinding(
            'checks.not-allowed',
            '`${declared.name}` of ${rule.id} cannot be set at the '
                '${s.origin.name} level',
            file: s.file,
          ),
        );
      }
    }
    item.parameters = parameters;
    final severity = settings.severity;
    if (severity != null &&
        severity.origin != ConfigOrigin.modelDefault &&
        !rule.severityLevels.contains(severity.origin)) {
      item.notAllowed.add(
        RuleFinding(
          'checks.not-allowed',
          'the severity of ${rule.id} cannot be set at the '
              '${severity.origin.name} level',
          file: severity.file,
        ),
      );
      item.severity = rule.severity;
    } else {
      item.severity = severity?.value ?? rule.severity;
    }
    final off = settings.off;
    if (off != null) {
      if (off.origin == ConfigOrigin.modelDefault ||
          rule.severityLevels.contains(off.origin)) {
        item
          ..off = true
          ..offReason = off.value;
      } else {
        item.notAllowed.add(
          RuleFinding(
            'checks.not-allowed',
            '${rule.id} cannot be switched off at the ${off.origin.name} '
                'level',
            file: off.file,
          ),
        );
      }
    } else if (!rule.defaultOn) {
      item
        ..off = true
        ..offReason = 'opt-in: not switched on';
    }
    return item;
  }

  /// The key of [_Item.base]: a file's workspace-level exceptions and those
  /// of its repository scopes are relative to different folders.
  static String _baseKey(ConfigOrigin origin, String file) =>
      '${origin.name}|$file';

  /// The folder an exception of [file] (at [origin]) is relative to.
  String _baseOf(ConfigOrigin origin, String file, RuleScope scope) {
    final folder = p.posix.dirname(file);
    final dir = folder == '.' ? '' : folder;
    if (origin == ConfigOrigin.repository) {
      final config = model.workspaceConfigOf(model.paths.join(file));
      final holding = config == null
          ? const <RepositoryScope>[]
          : model.scopesOf(config, model.paths.join(scope.path));
      if (holding.isNotEmpty) {
        final s = holding.last.scope;
        return dir.isEmpty ? s : '$dir/$s';
      }
    }
    return dir;
  }

  // ---------------------------------------------------------------------
  // Keys

  /// The files [item]'s rule declares on its scope, relative to the Tom
  /// root.
  List<String> _inputFiles(_Item item, Map<String, List<String>> listings) {
    final declared = item.rule.inputs;
    final files = <String>[
      ...declared.rootFiles,
      for (final f in declared.scopeFiles)
        item.scope.path.isEmpty ? f : '${item.scope.path}/$f',
    ];
    if (declared.changedOnly) {
      // Exactly the changed files it reads: a file committed since drops
      // out of the key, so does one whose change was undone.
      final snap = ScopeSnapshot(
        tomRoot: model.root.path,
        scopePath: item.scope.path,
        files: const [],
        changed: _changedOf(item.scope, listings),
      );
      for (final g in declared.globs) {
        files.addAll(snap.changedMatching(g));
      }
    } else if (declared.globs.isNotEmpty) {
      final listing = _listing(item.scope, listings);
      final snap = ScopeSnapshot(
        tomRoot: model.root.path,
        scopePath: item.scope.path,
        files: listing,
      );
      for (final g in declared.globs) {
        files.addAll(snap.glob(g));
      }
    }
    for (final name in declared.pathParameters) {
      files.addAll(_parameterFiles(item, item.parameters[name], listings));
    }
    return (files.toSet().toList()..sort());
  }

  /// The files the strings of a path parameter's [value] name, relative to
  /// [item]'s scope: a file itself, a folder every file below it (walked
  /// once per run); a string naming nothing is no path.
  Iterable<String> _parameterFiles(
    _Item item,
    Object? value,
    Map<String, List<String>> listings,
  ) sync* {
    switch (value) {
      case final String s when s.isNotEmpty:
        final abs = p.normalize(p.join(model.paths.join(item.scope.path), s));
        final rel = p.split(p.relative(abs, from: model.root.path)).join('/');
        switch (FileSystemEntity.typeSync(abs)) {
          case FileSystemEntityType.file:
            yield rel;
          case FileSystemEntityType.directory:
            yield* listings.putIfAbsent(
              'dir:$abs',
              () => listScopeFiles(model.root.path, abs),
            );
          default:
        }
      case final List<Object?> l:
        for (final e in l) {
          yield* _parameterFiles(item, e, listings);
        }
      case final Map<Object?, Object?> m:
        for (final e in m.values) {
          yield* _parameterFiles(item, e, listings);
        }
    }
  }

  /// The scope's files, walked once per run. A project's (or the
  /// workspace's) leave out the nested projects, scopes of their own; a
  /// repository's hold its projects' files too and leave out the nested
  /// repositories.
  List<String> _listing(RuleScope scope, Map<String, List<String>> listings) {
    final repository = scope.runClass == RuleRunClass.repository;
    final path = scope.path;
    return listings.putIfAbsent(repository ? 'repo:$path' : path, () {
      final dir = model.paths.join(path);
      final nested = repository
          ? {
              for (final r in model.repositories)
                if (r.path != path && model.paths.isAtOrBelow(path, r.path))
                  p.normalize(r.absolutePath),
            }
          : {
              for (final x in model.projects)
                if (x.path != path && model.paths.isAtOrBelow(path, x.path))
                  p.normalize(x.absolutePath),
            };
      return listScopeFiles(model.root.path, dir, exclude: nested);
    });
  }

  final Map<String, String> _toolVersions = {};

  String _toolVersion(String tool) => _toolVersions.putIfAbsent(tool, () {
    try {
      final r = Process.runSync(tool, [
        '--version',
      ], runInShell: Platform.isWindows);
      return '${r.stdout}${r.stderr}'.trim().split('\n').first;
    } on Object {
      return 'missing';
    }
  });

  String _keyOf(
    _Item item,
    HashCache hashes,
    Map<String, List<String>> listings,
  ) {
    final rule = item.rule;
    return verdictKey({
      'rule': rule.id,
      'version': rule.version,
      'fingerprint': rule.fingerprint,
      'tool': options.toolVersion ?? '',
      'sdk': Platform.version.split(' ').first,
      'scope': item.scope.path,
      'parameters': item.parameters,
      'severity': item.severity.name,
      'exceptions': [
        for (final e in item.settings.exceptions)
          {
            'path': e.exception.path,
            'match': e.exception.match,
            'count': e.exception.count,
            'file': e.file,
          },
      ],
      'inputs': [
        for (final f in _inputFiles(item, listings)) [f, hashes.hashOf(f)],
      ],
      'tools': {for (final t in rule.inputs.tools) t: _toolVersion(t)},
    });
  }

  // ---------------------------------------------------------------------
  // Batches

  Future<List<({String scope, Duration duration, int items})>> _runBatches(
    List<_Item> items,
    Map<String, List<String>> listings,
  ) async {
    _interpreter.first.clear();
    _interpreter.warm.clear();
    _workerGeneration.clear();
    final pending = items.where((i) => !i.off && i.verdict == null).toList();
    final byScope = <String, List<_Item>>{};
    for (final item in pending) {
      byScope.putIfAbsent(item.scope.path, () => []).add(item);
    }
    // A batch's D4rt rules run one after the other, after its native ones.
    for (final batch in byScope.values) {
      mergeSort(
        batch,
        compare: (a, b) {
          if (a.rule.usesInterpreter != b.rule.usesInterpreter) {
            return a.rule.usesInterpreter ? 1 : -1;
          }
          return a.rule.usesInterpreter ? a.rule.id.compareTo(b.rule.id) : 0;
        },
      );
    }
    final timings = <({String scope, Duration duration, int items})>[];
    bool interpreted(List<_Item> batch) =>
        batch.any((i) => i.rule.usesInterpreter);
    final interpreterQueue = [
      for (final e in byScope.entries)
        if (interpreted(e.value)) e,
    ];
    final nativeQueue = [
      for (final e in byScope.entries)
        if (!interpreted(e.value)) e,
    ];
    final jobs = options.jobs < 1 ? 1 : options.jobs;
    final interpreterJobs = interpreterQueue.isEmpty
        ? 0
        : options.interpreterJobs.clamp(1, jobs);
    // A worker index and the times its worker was replaced: a replaced
    // worker warms its interpreter up again.
    final warmed = <String>{};

    Future<void> runOne(
      MapEntry<String, List<_Item>> entry,
      int worker,
      Future<_BatchResult> Function(_BatchJob) send,
    ) async {
      final batchItems = entry.value;
      final needsFiles = batchItems.any(
        (i) => i.rule.inputs.globs.isNotEmpty || i.rule.usesInterpreter,
      );
      final changedOnly = batchItems.where((i) => i.rule.inputs.changedOnly);
      final job = _BatchJob(
        model.root.path,
        entry.key,
        needsFiles ? _listing(batchItems.first.scope, listings) : const [],
        [
          for (final i in batchItems)
            (
              rule: i.rule,
              scope: i.scope,
              parameters: i.parameters,
              timeout: options.itemTimeout ?? i.rule.timeout,
            ),
        ],
        changed: changedOnly.isEmpty
            ? const []
            : _changedOf(changedOnly.first.scope, listings),
        staged: options.selection.staged,
      );
      // A worker ended at an item's timeout: the batch goes on from the
      // next item on a fresh one (whose interpreter warms up again).
      var micros = 0;
      var done = 0;
      while (done < batchItems.length) {
        final result = await send(done == 0 ? job : job.from(done));
        micros += result.micros;
        final first = done;
        for (var n = 0; n < result.items.length; n++) {
          final r = result.items[n];
          final item = batchItems[first + n]
            ..verdict = CachedVerdict(
              r.findings,
              error: r.error,
              timedOut: r.timedOut,
              cannotRun: r.cannotRun,
            )
            ..duration = Duration(microseconds: r.micros);
          if (item.rule.usesInterpreter && !r.timedOut) {
            if (warmed.add(_workerKey(worker))) {
              _interpreter.first.add((worker: worker, duration: item.duration));
            } else {
              _interpreter.warm.add(item.duration);
            }
          }
        }
        done += result.items.length;
        if (result.items.last.timedOut) {
          _workerGeneration[worker] = (_workerGeneration[worker] ?? 0) + 1;
        }
      }
      timings.add((
        scope: entry.key.isEmpty ? 'workspace' : entry.key,
        duration: Duration(microseconds: micros),
        items: batchItems.length,
      ));
    }

    final workers = <_Worker>[];

    /// The worker at [index] ([current]), or a fresh one when it was ended.
    Future<_Worker> workerFor(int index, _Worker? current) async {
      if (current != null && !current.stopped) return current;
      final worker = await _Worker.spawn();
      workers.add(worker);
      return worker;
    }

    if (jobs == 1) {
      try {
        for (final entry in nativeQueue) {
          await runOne(entry, 0, _runBatch);
        }
        // D4rt batches run in a worker isolate even with one job, so that a
        // script past its timeout can be stopped.
        _Worker? worker;
        for (final entry in interpreterQueue) {
          await runOne(entry, 0, (job) async {
            worker = await workerFor(0, worker);
            return worker!.run(job);
          });
        }
      } finally {
        for (final w in workers) {
          w.close();
        }
      }
      return timings;
    }

    Future<void> loop(int index) async {
      final takesInterpreter = index < interpreterJobs;
      _Worker? worker;
      while (true) {
        final MapEntry<String, List<_Item>> entry;
        if (takesInterpreter && interpreterQueue.isNotEmpty) {
          entry = interpreterQueue.removeAt(0);
        } else if (nativeQueue.isNotEmpty) {
          entry = nativeQueue.removeAt(0);
        } else {
          break;
        }
        await runOne(entry, index, (job) async {
          worker = await workerFor(index, worker);
          return worker!.run(job);
        });
      }
    }

    try {
      await Future.wait([for (var w = 0; w < jobs; w++) loop(w)]);
    } finally {
      for (final w in workers) {
        w.close();
      }
    }
    return timings;
  }

  /// How many times the worker at an index was replaced after a timeout.
  final Map<int, int> _workerGeneration = {};

  String _workerKey(int worker) => '$worker/${_workerGeneration[worker] ?? 0}';

  /// The D4rt items' times: each worker's first (its interpreter's warm-up
  /// included) and the following ones.
  final _interpreter = (
    first: <({int worker, Duration duration})>[],
    warm: <Duration>[],
  );

  // ---------------------------------------------------------------------
  // Exceptions and results

  List<ResultItem> _results(List<_Item> items) {
    final today = _dateOnly(options.today ?? DateTime.now());
    final used = <CheckException>{};
    // Each ended exception is reported once, whichever items it named.
    final expiredByException = <CheckException, Finding>{};
    final out = <ResultItem>[];
    for (final item in items) {
      final scope = ResultScope(
        item.scope.runClass == RuleRunClass.workspace
            ? ResultScopeKind.workspace
            : item.scope.runClass == RuleRunClass.repository
            ? ResultScopeKind.repository
            : ResultScopeKind.project,
        _recordPath(item.scope.path),
      );
      final notAllowed = [
        for (final f in item.notAllowed)
          f.toFinding('checks.not-allowed', FindingSeverity.error),
      ];
      if (item.off) {
        out.add(
          ResultItem(
            kind: ResultItemKind.rule,
            id: item.rule.id,
            scope: scope,
            status: notAllowed.isEmpty ? ResultStatus.skip : ResultStatus.fail,
            reason: 'off: ${item.offReason}',
            findings: notAllowed,
          ),
        );
        continue;
      }
      final verdict = item.verdict!;
      final live = <({CheckException exception, String base})>[];
      for (final e in item.settings.exceptions) {
        final x = e.exception;
        final reason = _expiry(x, today);
        if (reason != null) {
          expiredByException.putIfAbsent(
            x,
            () => RuleFinding(
              'checks.expired-exception',
              'the exception of ${x.rule}'
                  '${x.path == null ? '' : ' for ${x.path}'} has ended '
                  '($reason): fix the findings, then remove it',
              file: e.file,
              evidence: x.reason,
            ).toFinding('checks.expired-exception', FindingSeverity.error),
          );
          used.add(x);
        } else {
          live.add((
            exception: x,
            base: item.base[_baseKey(e.origin, e.file)] ?? '',
          ));
        }
      }
      final severity = _severity(item.severity);
      final findings = <Finding>[];
      final coveredCounts = <CheckException, int>{};
      for (final f in verdict.findings) {
        final cover = _covering(f, live, item.scope.path);
        if (cover != null) {
          coveredCounts[cover] = (coveredCounts[cover] ?? 0) + 1;
        }
        findings.add(
          Finding(
            ruleId: item.rule.id,
            severity: severity,
            code: f.code,
            message: f.message,
            location: f.file == null
                ? null
                : FindingLocation(f.file!, line: f.line, column: f.column),
            evidence: f.evidence,
            exception: cover == null
                ? null
                : CoveringException(reason: cover.reason),
            repeat: f.repeat,
          ),
        );
      }
      // An exception with a count covers exactly that many findings, or none.
      final countMismatch = <CheckException>{
        for (final e in coveredCounts.entries)
          if (e.key.count != null && e.key.count != e.value) e.key,
      };
      final adjusted = [
        for (final f in findings)
          if (f.exception != null &&
              countMismatch.any(
                (x) => x.reason == f.exception!.reason && x.rule == f.ruleId,
              ))
            Finding(
              ruleId: f.ruleId,
              severity: f.severity,
              code: f.code,
              message: f.message,
              location: f.location,
              evidence: f.evidence,
              repeat: f.repeat,
            )
          else
            f,
      ];
      for (final x in coveredCounts.keys) {
        if (!countMismatch.contains(x)) used.add(x);
      }
      final countFindings = [
        for (final x in countMismatch)
          RuleFinding(
            'checks.stale-exception',
            'the exception of ${x.rule} for ${x.path} expects ${x.count} '
                'finding(s), ${coveredCounts[x]} found',
            evidence: x.reason,
          ).toFinding('checks.stale-exception', FindingSeverity.error),
      ];
      final all = [...adjusted, ...notAllowed, ...countFindings];
      final failing = all.any(
        (f) => f.exception == null && f.severity == FindingSeverity.error,
      );
      // Every rule run (D4rt or built in) counts in the run statistics, once
      // per run of the checks with the time of all its items.
      if (!item.fromCache) {
        ScriptRuns.count('rule:${item.rule.id}', item.duration);
      }
      out.add(
        ResultItem(
          kind: ResultItemKind.rule,
          id: item.rule.id,
          scope: scope,
          status: verdict.timedOut
              ? ResultStatus.timedOut
              : verdict.cannotRun
              ? ResultStatus.skip
              : verdict.error != null
              ? ResultStatus.error
              : (failing ? ResultStatus.fail : ResultStatus.pass),
          subStatus: verdict.cannotRun ? ResultSubStatus.cannotRun : null,
          reason: verdict.error,
          duration: item.fromCache ? Duration.zero : item.duration,
          fromCache: item.fromCache,
          inputsHash: item.key,
          findings: all,
        ),
      );
    }
    if (expiredByException.isNotEmpty) {
      out.add(
        ResultItem(
          kind: ResultItemKind.rule,
          id: 'checks.expired-exception',
          scope: const ResultScope.workspace(),
          status: ResultStatus.fail,
          findings: expiredByException.values.toList(),
        ),
      );
    }
    out.addAll(_staleExceptions(items, used));
    return out;
  }

  /// Whether every item of rule [ruleId] that could use exception [x]
  /// (relative to [base]) is among the run's [ran] items: the deepest item
  /// holding the exception's path, and every item below it. A path's glob
  /// part stands for anything below its literal prefix.
  bool _couldAllMatch(
    CheckException x,
    String base,
    String ruleId,
    List<_Item> ran,
  ) {
    final resolved = p.posix.normalize(
      [if (base.isNotEmpty) base, if (x.path != null) x.path!].join('/'),
    );
    final literal = <String>[];
    for (final segment in resolved.split('/')) {
      if (segment == '.') continue;
      if (segment.contains(RegExp(r'[*?\[{]'))) break;
      literal.add(segment);
    }
    final prefix = literal.where((s) => s.isNotEmpty).join('/');
    final paths = model.paths;
    final candidates = [
      for (final i in _all)
        if (i.rule.id == ruleId && !i.off) i,
    ];
    _Item? owner;
    for (final i in candidates) {
      if (!paths.isAtOrBelow(i.scope.path, prefix)) continue;
      if (owner == null || owner.scope.path.length < i.scope.path.length) {
        owner = i;
      }
    }
    final needed = [
      ?owner,
      for (final i in candidates)
        if (i != owner && paths.isAtOrBelow(prefix, i.scope.path)) i,
    ];
    String keyOf(_Item i) => '${i.rule.id}|${paths.key(i.scope.path)}';
    final ranKeys = {for (final i in ran) keyOf(i)};
    return needed.every((i) => ranKeys.contains(keyOf(i)));
  }

  /// The exceptions that covered nothing, of the levels whose items all ran
  /// in this run: a project's when its item ran; the workspace's and a
  /// repository's only when no project, repository or path narrows the run,
  /// and every item that could use the exception ran ([_couldAllMatch]), so
  /// a `--scope` run never judges an exception for files it did not read.
  List<ResultItem> _staleExceptions(
    List<_Item> items,
    Set<CheckException> used,
  ) {
    final seen = <CheckException>{};
    final stale = <Finding>[];
    for (final item in items) {
      if (item.off || item.verdict?.error != null) continue;
      for (final e in item.settings.exceptions) {
        final x = e.exception;
        if (used.contains(x) || !seen.add(x)) continue;
        final evaluated =
            e.origin == ConfigOrigin.project ||
            ((item.scope.runClass == RuleRunClass.workspace ||
                    !options.selection.narrowsScopes) &&
                _couldAllMatch(
                  x,
                  item.base[_baseKey(e.origin, e.file)] ?? '',
                  item.rule.id,
                  items,
                ));
        if (!evaluated) continue;
        stale.add(
          RuleFinding(
            'checks.stale-exception',
            'the exception of ${x.rule}'
                '${x.path == null ? '' : ' for ${x.path}'}'
                '${x.match == null ? '' : ' matching ${x.match}'} matches '
                'nothing: remove it',
            file: e.file,
            evidence: x.reason,
          ).toFinding('checks.stale-exception', FindingSeverity.error),
        );
      }
    }
    if (stale.isEmpty) return const [];
    return [
      ResultItem(
        kind: ResultItemKind.rule,
        id: 'checks.stale-exception',
        scope: const ResultScope.workspace(),
        status: ResultStatus.fail,
        findings: stale,
      ),
    ];
  }

  /// The exception of [live] that covers [f], a finding of an item whose
  /// scope is the folder [scope].
  ///
  /// An exception of a buildkit.yaml covers only its project: a finding in a
  /// file below the project's folder, or **any finding of the project's own
  /// item** — a rule may judge a document outside the project for it (a
  /// specification `docs.api-names` reads), and such a finding is the
  /// project's all the same. A `path` is relative to the exception's folder,
  /// so a file outside it is named with `..`.
  CheckException? _covering(
    RuleFinding f,
    List<({CheckException exception, String base})> live,
    String scope,
  ) {
    for (final l in live) {
      final x = l.exception;
      final file = f.file;
      final own = l.base.isNotEmpty && l.base == scope;
      final below =
          l.base.isEmpty ||
          (file != null && model.paths.isAtOrBelow(l.base, file));
      if (x.path != null) {
        if (file == null || !(below || own)) continue;
        final rel = l.base.isEmpty
            ? file
            : below
            ? file.substring(l.base.length + 1)
            : p.posix.relative(file, from: l.base);
        if (!Glob(x.path!, context: p.posix).matches(rel)) continue;
      } else if (file != null && !(below || own)) {
        continue;
      }
      if (x.match != null &&
          f.evidence != x.match &&
          !f.message.contains(x.match!)) {
        continue;
      }
      return x;
    }
    return null;
  }

  /// Why [x] has ended: its `until` date passed, or its todo is completed
  /// or cancelled; null while it holds.
  String? _expiry(CheckException x, DateTime today) {
    final until = x.until;
    if (until != null && _dateOnly(until).isBefore(today)) {
      return 'until ${until.toIso8601String().substring(0, 10)}';
    }
    final todo = x.todo;
    if (todo == null) return null;
    final slash = todo.indexOf('/');
    final quest = model.ai.quest(todo.substring(0, slash));
    final id = todo.substring(slash + 1);
    for (final file in quest?.todoFiles ?? const <QuestTodoFile>[]) {
      for (final t in file.items) {
        if (t.id == id) {
          final status = '${t.status}'.split('.').last;
          if (status == 'completed' || status == 'cancelled') {
            return 'todo $todo is $status';
          }
          return null;
        }
      }
    }
    return null;
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static FindingSeverity _severity(CheckSeverity s) => switch (s) {
    CheckSeverity.error => FindingSeverity.error,
    CheckSeverity.warning => FindingSeverity.warning,
    CheckSeverity.note => FindingSeverity.note,
  };

  // ---------------------------------------------------------------------
  // --changed

  /// The items with the findings `--changed` reports: those in changed files
  /// (git: modified, staged or untracked against HEAD) and those that are
  /// new against the last stored run of this workspace folder.
  /// [rooted] (relative to the Tom root) as the record has it: relative to
  /// the record's root, the workspace folder (`.` for the folder itself),
  /// so the result store places a project's part in the project's folder.
  String _recordPath(String rooted) {
    final scope = model.projectScope;
    if (rooted == scope) return '.';
    if (scope.isEmpty) return rooted;
    return rooted.startsWith('$scope/')
        ? rooted.substring(scope.length + 1)
        : rooted;
  }

  List<ResultItem> _narrowToChanged(List<ResultItem> items) {
    final changed = changedFiles();
    final previous = const ResultStore().last(_workspaceFolder);
    final known = <String>{
      for (final i in previous?.items ?? const <ResultItem>[])
        for (final f in i.findings) _findingKey(f),
    };
    return [
      for (final i in items)
        () {
          final kept = [
            for (final f in i.findings)
              if ((f.location != null && changed.contains(f.location!.file)) ||
                  !known.contains(_findingKey(f)))
                f,
          ];
          final failing = kept.any(
            (f) => f.exception == null && f.severity == FindingSeverity.error,
          );
          return ResultItem(
            kind: i.kind,
            id: i.id,
            scope: i.scope,
            status:
                i.status == ResultStatus.error ||
                    i.status == ResultStatus.skip ||
                    i.status == ResultStatus.timedOut
                ? i.status
                : (failing ? ResultStatus.fail : ResultStatus.pass),
            subStatus: i.subStatus,
            reason: i.reason,
            duration: i.duration,
            fromCache: i.fromCache,
            inputsHash: i.inputsHash,
            findings: kept,
          );
        }(),
    ];
  }

  static String _findingKey(Finding f) =>
      '${f.ruleId}|${f.code}|${f.location?.file}|${f.location?.line}|${f.message}';

  /// [changedFiles], taken once per run.
  late final Set<String> _changed = changedFiles();

  /// The changed files of [scope] (sorted, existing files only): below a
  /// workspace scope every changed file of the run's repositories, else the
  /// changed files among the scope's own (its nested projects left out).
  List<String> _changedOf(RuleScope scope, Map<String, List<String>> listings) {
    if (scope.runClass == RuleRunClass.workspace) {
      final prefix = scope.path.isEmpty ? '' : '${scope.path}/';
      return [
        for (final f in _changed)
          if (f.startsWith(prefix) &&
              File(p.joinAll([model.root.path, ...f.split('/')])).existsSync())
            f,
      ]..sort();
    }
    return [
      for (final f in _listing(scope, listings))
        if (_changed.contains(f)) f,
    ];
  }

  /// The files changed against HEAD in every repository of the project
  /// scope, relative to the Tom root. An unmanaged or tool-owned clone (a
  /// tool's own checkout) is no content of the workspace and is left out.
  Set<String> changedFiles() {
    final out = <String>{};
    for (final r in model.repositories) {
      if (!r.onDisk || !model.paths.isAtOrBelow(model.projectScope, r.path)) {
        continue;
      }
      if (r.repoClass == RepoClass.unmanaged ||
          r.repoClass == RepoClass.toolOwned) {
        continue;
      }
      final result = Process.runSync('git', [
        'status',
        '--porcelain',
        '--untracked-files=all',
      ], workingDirectory: r.absolutePath);
      if (result.exitCode != 0) continue;
      for (final line in '${result.stdout}'.split('\n')) {
        if (line.length < 4) continue;
        var path = line.substring(3);
        final arrow = path.indexOf(' -> ');
        if (arrow >= 0) path = path.substring(arrow + 4);
        out.add(r.path.isEmpty ? path : '${r.path}/$path');
      }
    }
    return out;
  }
}
