/// The rule type of `buildkit :check` (workspace tooling, parts Rules and
/// Runner): what a rule checks, what it applies to, what it reads, its
/// parameters and severity, and how it is run.
library;

import 'package:tom_build_base/tom_build_base_v2.dart'
    show Finding, FindingLocation, FindingSeverity, RepoEntry;

import '../config/checks_config.dart' show CheckSeverity;
import '../config/typed_config.dart' show ConfigOrigin;
import 'rules/project_identity.dart' show ProjectIdEntry;
import 'snapshot.dart';

/// How a rule is run (DP-part-runner-6): a `file` or `project` rule reads one
/// project and runs in that project's batch; a `repository` rule in its
/// repository's batch; a `workspace` rule reads across projects or
/// repositories and runs once over the whole selection.
enum RuleRunClass { file, project, repository, workspace }

/// What a rule does in a `--staged` run, which judges the commit being made
/// (the git index against HEAD), as a pre-commit hook does.
enum StagedUse {
  /// It judges the working tree only: a staged run leaves it out.
  skip,

  /// It runs in both kinds of run (reading the index itself when
  /// [ScopeSnapshot.staged] is set).
  judge,

  /// It judges a commit only: it runs in a staged run and nowhere else.
  only,
}

/// What a rule applies to: repository kinds, project natures and the file
/// kinds it looks at. An empty set means any.
class RuleTarget {
  const RuleTarget({
    this.repositoryKinds = const {},
    this.natures = const {},
    this.fileGlobs = const [],
    this.scopes = const {},
  });

  /// The scopes it is limited to, relative to the Tom root: a project's
  /// script rule runs only for its project, a repository's only for its
  /// repository.
  final Set<String> scopes;

  /// `code`, `fork`, `ai`, ... (`root`: the Tom root's own repository): a
  /// repository rule's repositories, a project rule's projects'
  /// repositories.
  final Set<String> repositoryKinds;

  /// `dart_package`, `flutter`, ... (a project rule's; any of them).
  final Set<String> natures;

  /// The files it looks at, relative to its scope (`**.md`).
  final List<String> fileGlobs;
}

/// What a rule reads: its cache key covers every file it declares.
class RuleInputs {
  const RuleInputs({
    this.globs = const [],
    this.rootFiles = const [],
    this.scopeFiles = const [],
    this.tools = const [],
    this.deterministic = true,
    this.changedOnly = false,
    this.pathParameters = const [],
  });

  /// Parameters whose values name more inputs: every string in such a
  /// parameter's value (a list's items, a map's values, recursively) that
  /// names a file or folder relative to the scope (`../` allowed) joins the
  /// cache key, a folder with every file below it. A rule that reads
  /// documents or code outside its scope because its settings say so (a
  /// configuration reference beside the package, the code roots of a
  /// product) declares those parameters here.
  final List<String> pathParameters;

  /// The rule reads only those files of [globs] that are changed against
  /// HEAD (modified, staged or untracked, in the run's repositories): its
  /// cache key covers exactly them, and the snapshot hands them over
  /// ([ScopeSnapshot.changed]). A `dart format` of the files a change
  /// touches, a lint of the changed Markdown.
  final bool changedOnly;

  /// Files relative to the scope (`lib/**.dart`, `pubspec.yaml`).
  final List<String> globs;

  /// Files relative to the Tom root, read whatever the selection is (the
  /// committed schemas under `.tom/`).
  final List<String> rootFiles;

  /// Files relative to the scope read whatever changed (a configuration file
  /// beside a [changedOnly] rule's files: the workspace folder's
  /// `.markdownlint-cli2.yaml`).
  final List<String> scopeFiles;

  /// External tools it calls (`dart`, `npx`): their versions join the key.
  final List<String> tools;

  /// False for a rule that reads the network or the clock: it is never
  /// cached.
  final bool deterministic;
}

/// A parameter of a rule: its name, default, and the levels allowed to
/// change it. A setting at another level is a `checks.not-allowed` finding.
class RuleParameter {
  const RuleParameter(
    this.name, {
    required this.defaultValue,
    this.description = '',
    this.levels = const {ConfigOrigin.workspace, ConfigOrigin.repository},
  });

  final String name;
  final Object? defaultValue;
  final String description;

  /// The levels (workspace, repository, project) that may set it.
  final Set<ConfigOrigin> levels;
}

/// One rule of `buildkit :check`.
///
/// A rule is a plain, constant object: the runner sends it to a worker
/// isolate with its batch, so it holds no state and no open resources.
/// How long an item of a rule may run unless the rule or the run says
/// otherwise (as the gates of tom_core).
const defaultRuleTimeout = Duration(seconds: 900);

abstract class CheckRule {
  const CheckRule();

  /// `<group>.<name>`, stable once released (`config.schemas-fresh`).
  String get id;

  /// Raised whenever what the rule checks changes; part of the cache key.
  int get version;

  String get title;

  /// What it checks and why: the guideline it enforces (file and section).
  String get rationale;

  RuleRunClass get runClass;

  RuleTarget get target => const RuleTarget();

  RuleInputs get inputs;

  List<RuleParameter> get parameters => const [];

  /// The severity of its findings unless a level changes it.
  CheckSeverity get severity => CheckSeverity.error;

  /// The levels allowed to change [severity] or switch the rule off.
  Set<ConfigOrigin> get severityLevels => const {
    ConfigOrigin.workspace,
    ConfigOrigin.repository,
    ConfigOrigin.project,
  };

  /// Whether it runs where it applies without being switched on.
  bool get defaultOn => true;

  /// What it does in a `--staged` run (a pre-commit hook's).
  StagedUse get staged => StagedUse.skip;

  /// Whether it runs in the D4rt interpreter: the runner keeps its batches
  /// on the workers whose interpreter is already warm.
  bool get usesInterpreter => false;

  /// An eval callback (a D4rt expression) that says where it applies; null
  /// for everywhere its target allows.
  String? get condition => null;

  /// How long one item of the rule may run: past it the item is stopped
  /// and reported `timed-out` (the worker isolate running it is ended, so a
  /// script that never returns is stopped too).
  Duration get timeout => defaultRuleTimeout;

  /// What the rule depends on besides its declared files and its version
  /// (e.g. the declarations it compares files with); part of the cache key.
  String get fingerprint => '';

  /// Checks [context]'s scope; answers the findings (their severity and
  /// rule id are set by the runner from the configuration).
  Future<List<RuleFinding>> check(RuleContext context);

  /// Whether the rule can repair what it reports ([fix]).
  bool get fixes => false;

  /// Repairs, in [context]'s scope, what [check] reports and can be
  /// recomputed: answers the files written and what was left for a human.
  /// Run only when asked for (`buildkit :check --fix`), never from a hook:
  /// asking for it says the tree is quiet enough to write. The run checks
  /// after the repairs, so its report is the state left on disk.
  Future<RuleFixResult> fix(RuleContext context) async => const RuleFixResult();
}

/// What a rule's repair ([CheckRule.fix]) did.
class RuleFixResult {
  const RuleFixResult({this.written = const [], this.notes = const []});

  /// The files written, relative to the Tom root, with `/`.
  final List<String> written;

  /// What was left for a human, each naming its file.
  final List<String> notes;
}

/// The finding of rule [ruleId] that read nothing in its scope where it
/// should have read something ([what]): an empty read is no pass (build_tom
/// binparity1). Where the rule is not needed, it is switched off there with
/// its reason.
RuleFinding readNothingFinding(String ruleId, String what, {String? file}) =>
    RuleFinding(
      '$ruleId.read-nothing',
      'read nothing: $what. A rule this scope does not need is switched off '
          'here with its reason (checks: off: $ruleId: <reason>)',
      file: file,
    );

/// A finding as a rule reports it; the runner adds the rule id and the
/// configured severity.
class RuleFinding {
  const RuleFinding(
    this.code,
    this.message, {
    this.file,
    this.line,
    this.column,
    this.evidence,
    this.repeat,
  });

  final String code;
  final String message;

  /// Relative to the Tom root, with `/`.
  final String? file;
  final int? line;
  final int? column;

  /// The finding's subject (a name, the offending text): what an exception's
  /// `match` compares with.
  final String? evidence;

  /// The command that repeats or fixes it.
  final String? repeat;

  Finding toFinding(String ruleId, FindingSeverity severity) => Finding(
    ruleId: ruleId,
    severity: severity,
    code: code,
    message: message,
    location: file == null
        ? null
        : FindingLocation(file!, line: line, column: column),
    evidence: evidence,
    repeat: repeat,
  );

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    'file': ?file,
    'line': ?line,
    'column': ?column,
    'evidence': ?evidence,
    'repeat': ?repeat,
  };

  static RuleFinding fromJson(Map<String, Object?> json) => RuleFinding(
    json['code'] as String? ?? '',
    json['message'] as String? ?? '',
    file: json['file'] as String?,
    line: json['line'] as int?,
    column: json['column'] as int?,
    evidence: json['evidence'] as String?,
    repeat: json['repeat'] as String?,
  );
}

/// Thrown by a rule's [CheckRule.check] when it cannot judge its scope (a
/// service it reads is unreachable, pub.dev offline): the item is reported
/// `skip`, `cannot-run`, with [reason]; it is never cached.
class RuleCannotRun implements Exception {
  const RuleCannotRun(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

/// What a rule sees of its scope: the scope's files (from the snapshot), the
/// Tom root's files it declared, its effective parameters.
class RuleContext {
  RuleContext({
    required this.scope,
    required this.parameters,
    required this.snapshot,
  });

  /// The scope: its kind and path relative to the Tom root (`''` for the
  /// workspace selection).
  final RuleScope scope;
  final Map<String, Object?> parameters;

  /// The scope's files, read once and parsed once per batch.
  final ScopeSnapshot snapshot;
}

/// The scope an item covers.
class RuleScope {
  const RuleScope(
    this.runClass,
    this.path, {
    this.projectId,
    this.natures = const [],
    this.projects = const [],
    this.entries = const [],
  });

  final RuleRunClass runClass;

  /// Relative to the Tom root, with `/`.
  final String path;

  /// The project's id, for a project or file rule's scope.
  final String? projectId;
  final List<String> natures;

  /// For a workspace rule's scope: the identity of every project of the
  /// workspace folder, as the model discovered them (a rule that compares
  /// projects reads them here instead of walking the tree again).
  final List<ProjectIdEntry> projects;

  /// For a workspace rule's scope: the entries of the model's composed
  /// `repos.yaml` view that are in it (each with [RepoEntry.workspace], the
  /// file listing it) — the fork registry among them.
  final List<RepoEntry> entries;

  @override
  String toString() => path.isEmpty ? 'workspace' : path;
}
