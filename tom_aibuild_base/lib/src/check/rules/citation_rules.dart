/// The citation rules of a documentation set (repository, configured per
/// set): `docs.todo-citations` (a quest-todo id a document cites names
/// exactly one open todo) and `docs.register-ids` (an id of a family cited in
/// a corpus resolves to a row of its register). The `index-md` section
/// convention is a convention of `docs.section-refs`.
///
/// Every path of their settings is relative to the workspace folder holding
/// the repository the rule runs on (its nearest `buildkit_master.yaml`, else
/// the Tom root), so a documentation set spanning repositories is configured
/// once. Unconfigured, they read nothing.
///
/// The rules came from tom_specs_clitool's `:gate-todo-citations` and
/// `:gate-oe-citations` (tom_specs checksplit8); the libraries behind them
/// are `../citations/`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show findWorkspaceRootOrNull;

import '../citations/register_ids.dart';
import '../citations/section_citations.dart' show listMarkdownSources;
import '../citations/todo_citations.dart';
import '../rule.dart';

/// The folder a citation rule's paths are relative to: the workspace folder
/// holding the repository (its nearest `buildkit_master.yaml`), else the Tom
/// root.
String citationWorkspaceRoot(RuleContext context) =>
    findWorkspaceRootOrNull(context.snapshot.absolute(context.scope.path)) ??
    context.snapshot.tomRoot;

/// [path] (absolute) relative to the Tom root, with `/`, as findings name it.
String tomRootRelative(RuleContext context, String path) =>
    p.split(p.relative(path, from: context.snapshot.tomRoot)).join('/');

List<String> _strings(Object? value) => [
  if (value is List)
    for (final v in value)
      if (v is String && v.isNotEmpty) v,
];

/// `docs.todo-citations`: every quest-todo id the configured documents cite
/// names exactly one open todo of the configured quests.
class TodoCitationsRule extends CheckRule {
  const TodoCitationsRule();

  @override
  String get id => 'docs.todo-citations';

  @override
  int get version => 1;

  @override
  String get title =>
      'A quest-todo id a document cites names exactly one open todo';

  @override
  String get rationale =>
      'A citation goes stale from either side: the todo completes and is '
      'archived while the document still points a reader at it as open work, '
      'or a bare stem names several todos; detection by reading scales with '
      'attention, not with the number of citations';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget();

  /// The documents and the quests' todo files lie outside the repository:
  /// read live.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.md'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'docFolders',
      defaultValue: <String>[],
      description:
          'Folders whose `*.md` files directly inside are scanned (relative '
          'to the workspace folder).',
    ),
    RuleParameter(
      'markdownFolders',
      defaultValue: <String>[],
      description:
          'Folders whose `*.md` files are scanned recursively, e.g. package '
          '`doc/` folders.',
    ),
    RuleParameter(
      'documents',
      defaultValue: <String>[],
      description:
          'Single Markdown files scanned, e.g. READMEs; one that does not '
          'exist is skipped.',
    ),
    RuleParameter(
      'questsRoot',
      defaultValue: '_ai/quests',
      description: 'The folder holding the quest folders.',
    ),
    RuleParameter(
      'quests',
      defaultValue: null,
      description:
          'The quests (folder names under `questsRoot`) whose todos the '
          'documents cite. Default every quest; stems are unique only within '
          'a quest, so name the quests a set cites.',
    ),
    RuleParameter(
      'vocabulary',
      defaultValue: <String>[],
      description:
          'Tokens of the todo-id shape that are no todo ids (`arm64`, '
          '`vec0`): whole tokens, never a family.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final params = context.parameters;
    final docFolders = _strings(params['docFolders']);
    final markdownFolders = _strings(params['markdownFolders']);
    final documents = _strings(params['documents']);
    if (docFolders.isEmpty && markdownFolders.isEmpty && documents.isEmpty) {
      return const [];
    }
    final root = citationWorkspaceRoot(context);
    String abs(String rel) => p.normalize(p.join(root, rel));
    RuleFinding bad(String message) => RuleFinding('$id.bad-setting', message);

    final questsRoot = abs('${params['questsRoot'] ?? '_ai/quests'}');
    final named = params['quests'] == null ? null : _strings(params['quests']);
    final questDirs = named != null
        ? [for (final q in named) p.join(questsRoot, q)]
        : Directory(questsRoot).existsSync()
        ? ([
            for (final d in Directory(questsRoot).listSync())
              if (d is Directory) d.path,
          ]..sort())
        : <String>[];
    final corpus = TodoCorpus.load([
      for (final dir in questDirs)
        if (Directory(dir).existsSync()) ...TodoCorpus.questTodoFiles(dir),
    ]);
    if (corpus.sourceFiles.isEmpty) {
      return [
        bad(
          'no todo file under ${questDirs.isEmpty ? questsRoot : questDirs.join(', ')}: '
          'every citation would look unresolved',
        ),
      ];
    }

    final files = <String>[];
    for (final folder in docFolders) {
      final dir = Directory(abs(folder));
      if (!dir.existsSync()) {
        return [bad('the documentation folder `$folder` does not exist')];
      }
      files.addAll(
        dir
            .listSync()
            .whereType<File>()
            .where((f) => p.extension(f.path) == '.md')
            .map((f) => f.path)
            .toList()
          ..sort(),
      );
    }
    for (final folder in markdownFolders) {
      files.addAll(listMarkdownSources(abs(folder)));
    }
    for (final doc in documents) {
      if (File(abs(doc)).existsSync()) files.add(abs(doc));
    }

    final vocabulary = TodoCitationVocabulary(
      _strings(params['vocabulary']).toSet(),
    );
    final out = <RuleFinding>[];
    for (final path in files.toSet()) {
      for (final c in classifyMarkdown(
        File(path).readAsStringSync(),
        path: path,
        corpus: corpus,
        vocabulary: vocabulary,
      )) {
        if (!c.isViolation) continue;
        final kind = switch (c.verdict) {
          CitationVerdict.closed => 'closed',
          CitationVerdict.ambiguous => 'ambiguous',
          _ => 'unresolved',
        };
        out.add(
          RuleFinding(
            '$id.$kind',
            c.describe(relativeTo: root),
            file: tomRootRelative(context, path),
            line: c.line,
            evidence: c.token,
          ),
        );
      }
    }
    return out;
  }
}

/// `docs.register-ids`: every id of a family (`prefix`) cited under the
/// configured roots resolves to a row of the register table (`register`).
class RegisterIdsRule extends CheckRule {
  const RegisterIdsRule();

  @override
  String get id => 'docs.register-ids';

  @override
  int get version => 1;

  @override
  String get title => 'An id of a family a corpus cites has a register row';

  @override
  String get rationale =>
      'An id cited from shipped source as a handle on a seam promises a '
      'referent; a register deleted or renamed leaves every citation pointing '
      'at nothing until someone happens to try one';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget();

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'prefix',
      defaultValue: null,
      description:
          'The id family\'s prefix, e.g. `OE-` (unset: the rule does '
          'nothing).',
    ),
    RuleParameter(
      'suffix',
      defaultValue: defaultRegisterIdSuffix,
      description:
          'The pattern after the prefix (default: a number of one to three '
          'digits, optionally one letter).',
    ),
    RuleParameter(
      'register',
      defaultValue: null,
      description:
          'The register: `{file, section}`, the Markdown document (relative '
          'to the workspace folder) and the title of the heading whose table '
          'defines an id in each row\'s first inline-code span.',
    ),
    RuleParameter(
      'roots',
      defaultValue: <String>[],
      description:
          'The folders and files whose citations are checked (folders read '
          'for .dart, .md, .yaml, .yml and .json).',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final params = context.parameters;
    final prefix = params['prefix'];
    if (prefix == null) return const [];
    RuleFinding bad(String message) => RuleFinding('$id.bad-setting', message);
    final register = params['register'];
    final roots = _strings(params['roots']);
    if (prefix is! String ||
        prefix.isEmpty ||
        register is! Map ||
        register['file'] is! String ||
        register['section'] is! String ||
        roots.isEmpty) {
      return [
        bad(
          '`prefix` (text), `register` ({file, section}) and `roots` (a '
          'list) are all needed',
        ),
      ];
    }
    final root = citationWorkspaceRoot(context);
    String abs(String rel) => p.normalize(p.join(root, rel));
    final family = IdFamily(
      prefix,
      suffix: '${params['suffix'] ?? defaultRegisterIdSuffix}',
    );
    final registerPath = abs(register['file'] as String);
    if (!File(registerPath).existsSync()) {
      return [
        bad('the register document `${register['file']}` does not exist'),
      ];
    }
    final IdRegister table;
    try {
      table = IdRegister.read(
        registerPath,
        section: register['section'] as String,
        family: family,
      );
    } on StateError catch (e) {
      return [
        RuleFinding(
          '$id.no-register',
          e.message,
          file: tomRootRelative(context, registerPath),
        ),
      ];
    }
    final IdCitationReport report;
    try {
      report = checkIdCitations(
        roots: [for (final r in roots) abs(r)],
        register: table,
        family: family,
      );
    } on ArgumentError catch (e) {
      return [bad('a citing root does not exist: ${e.invalidValue}')];
    }
    return [
      for (final d in table.duplicates)
        RuleFinding(
          '$id.duplicate',
          '`$d` is defined by more than one row of the register: an id names '
              'one thing only',
          file: tomRootRelative(context, registerPath),
          evidence: d,
        ),
      for (final c in report.violations)
        RuleFinding(
          '$id.undefined',
          '`${c.id}` has no row in the register (${register['file']}, '
              '"${register['section']}"): add the row, or cite the id that '
              'has one',
          file: tomRootRelative(context, c.file),
          line: c.line,
          evidence: c.id,
        ),
    ];
  }
}
