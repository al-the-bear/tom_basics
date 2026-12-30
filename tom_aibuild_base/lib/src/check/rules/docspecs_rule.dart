/// `docs.docspecs` (repository): every tracked Markdown document that
/// declares a DocSpecs schema (`<!-- docspec: <id>/<major>.<minor> -->` on
/// its first line) validates against it, by the SOM runtime's own validator
/// (`tom_som_dart_runtime`, the golden reference the other runtimes are
/// measured against): a document clean here is clean in the editor and the
/// VS Code extension too. Ported from the agent container's
/// `_bin/check_docspecs_documents.py`.
///
/// **Schemas.** `<id>/<version>` is looked up as
/// `<id>.<version>.docspecs-schema.yaml` in a folder `<id>/` (or `<id>.*/`)
/// of `.tom/docspecs-schema/` in each folder from the document's up to the
/// Tom root, then of each `schemaFolders` entry (relative to the Tom root):
/// the SOM generator's schemas, whose file carries the major alone
/// (`<id>.<major>.0.docspecs-schema.yaml`) and whose `# Schema:` line the
/// full version.
///
/// Findings: `.header-not-first` (declared below the title, where no
/// runtime reads it), `.unknown-schema`, and one code per validator rule
/// (`.malformedHeading`, `.unknownSection`, ...). Test fixtures, history and
/// trail files are no documents (`exclude`); a quest's notes are the user's
/// own and are not read.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_som_dart_runtime/tom_som_dart_runtime.dart'
    show DocSpecsSchema, DocSpecsValidator;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;
import 'tracked_files.dart';

final _header = RegExp(
  r'^<!--\s*docspec:\s*([A-Za-z0-9_.-]+)/(\d+\.\d+)\s*-->\s*$',
);

/// The schema a document [text] declares: `(id, version, onFirstLine)`, or
/// null. A declaration just below the title is found but not read by the
/// runtimes, which look only before the first heading.
(String, String, bool)? docspecDeclaration(String text) {
  final lines = [
    for (final l in text.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  if (lines.isEmpty) return null;
  final first = _header.firstMatch(lines.first);
  if (first != null) return (first.group(1)!, first.group(2)!, true);
  if (lines.length > 1 && lines.first.startsWith('#')) {
    final second = _header.firstMatch(lines[1]);
    if (second != null) return (second.group(1)!, second.group(2)!, false);
  }
  return null;
}

/// The schema file of `<id>/<version>`, looked up in [folders] in order
/// (absolute), or null.
File? docspecSchemaFile(String id, String version, List<String> folders) {
  final name = '$id.$version.docspecs-schema.yaml';
  final major = version.split('.').first;
  for (final base in folders) {
    final dir = Directory(base);
    if (!dir.existsSync()) continue;
    final direct = File(p.join(base, id, name));
    if (direct.existsSync()) return direct;
    final variants =
        dir
            .listSync()
            .whereType<Directory>()
            .where((d) => p.basename(d.path).startsWith('$id.'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in variants) {
      final f = File(p.join(d.path, name));
      if (f.existsSync()) return f;
    }
    // The SOM generator's form: the major alone in the name, the full
    // version in the `# Schema:` header.
    final som = File(p.join(base, id, '$id.$major.0.docspecs-schema.yaml'));
    if (som.existsSync()) {
      for (final line in som.readAsLinesSync()) {
        if (line.startsWith('# Schema: ')) {
          if (line.substring(10).trim() == '$id/$version') return som;
          break;
        }
        if (!line.startsWith('#')) break;
      }
    }
  }
  return null;
}

/// `docs.docspecs`.
class DocSpecsRule extends CheckRule {
  const DocSpecsRule();

  static const _excludes = [
    '**/test/**',
    'test/**',
    '**/tests/**',
    'tests/**',
    '**/fixtures/**',
    'fixtures/**',
    '**/history/**',
    'history/**',
    '**/trail/**',
    '**/live-trail.md',
    '**/quests/*/notes/**',
    'quests/*/notes/**',
  ];

  @override
  String get id => 'docs.docspecs';

  @override
  int get version => 1;

  @override
  String get title =>
      'A document that declares a DocSpecs schema validates '
      'against it';

  @override
  String get rationale =>
      'document_schemas.md: a `<!-- docspec: -->` declaration is a promise '
      'the document keeps; validated by the SOM runtime every editor uses '
      '(_bin/check_docspecs_documents.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target =>
      const RuleTarget(repositoryKinds: {'code', 'workspace', 'ai', 'root'});

  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  static const _levels = {ConfigOrigin.workspace, ConfigOrigin.repository};

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'schemaFolders',
      defaultValue: <String>[],
      description:
          'More folders of DocSpecs schemas, relative to the Tom root, read '
          'after the `.tom/docspecs-schema/` folders from the document up: '
          'the SOM generator\'s schemas.',
      levels: _levels,
    ),
    RuleParameter(
      'exclude',
      defaultValue: _excludes,
      description:
          'Globs (relative to the repository) of Markdown that is no '
          'document: test fixtures, history and trail files, quest notes.',
      levels: _levels,
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final dir = s.absolute(context.scope.path);
    final exclude = [
      for (final g in stringList(context.parameters['exclude'], _excludes))
        Glob(g, context: p.posix),
    ];
    final extra = [
      for (final f in stringList(context.parameters['schemaFolders'], const []))
        p.normalize(p.join(s.tomRoot, f)),
    ];
    final schemas = <String, DocSpecsValidator>{};
    final out = <RuleFinding>[];
    for (final rel in gitTrackedFiles(dir, pathspecs: const ['*.md'])) {
      if (exclude.any((g) => g.matches(rel))) continue;
      final abs = p.join(dir, rel);
      final text = readTrackedText(File(abs));
      if (text == null) continue;
      final declared = docspecDeclaration(text);
      if (declared == null) continue;
      final (id, version, firstLine) = declared;
      final file = scopeRelative(context, rel);
      final folders = [
        for (
          var d = p.dirname(abs);
          p.isWithin(s.tomRoot, d) || p.equals(s.tomRoot, d);
          d = p.dirname(d)
        )
          p.join(d, '.tom', 'docspecs-schema'),
        ...extra,
      ];
      final schemaFile = docspecSchemaFile(id, version, folders);
      if (!firstLine) {
        out.add(
          RuleFinding(
            'docs.docspecs.header-not-first',
            'the declaration of $id/$version stands below the title, where '
                'no runtime reads it: move it to the first line and give every '
                'heading its id',
            file: file,
            evidence: '$id/$version',
          ),
        );
      }
      if (schemaFile == null) {
        out.add(
          RuleFinding(
            'docs.docspecs.unknown-schema',
            'declares $id/$version, which no `.tom/docspecs-schema/` folder '
                'and no configured schema folder holds',
            file: file,
            evidence: '$id/$version',
          ),
        );
        continue;
      }
      if (!firstLine) continue;
      final validator = schemas.putIfAbsent(
        schemaFile.path,
        () => DocSpecsValidator(
          DocSpecsSchema.fromYamlText(schemaFile.readAsStringSync()),
        ),
      );
      for (final v in validator.validateMarkdown(text)) {
        out.add(
          RuleFinding(
            'docs.docspecs.${v.rule.name}',
            '${v.sectionId == null ? '' : '[${v.sectionId}] '}${v.message}',
            file: file,
            line: v.line,
            evidence: v.sectionId ?? v.rule.name,
          ),
        );
      }
    }
    return out;
  }
}
