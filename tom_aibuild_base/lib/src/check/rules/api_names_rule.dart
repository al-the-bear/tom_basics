/// `docs.api-names` (rule class R-API, DP-part-inventory-10 (a)): the names,
/// classes, members and enum values a package's documents (and the
/// specifications its settings name) give exist in the code, and a
/// vocabulary table matches the code's enum.
///
/// **Names.** The code spans of the documents outside fenced blocks are
/// read for API: a name with one of the package's own prefixes (`Tom…`,
/// `ownPrefixes`), `Type.member` with such a type, and with `calls: true`
/// (a specification) every `name()`. A name is judged by usage, as
/// webwork's specification check did: it exists when the package's code
/// (the `code` folders) or any library code of the workspace mentions it
/// outside doc comments (a document may name another Tom package's API);
/// a call also when a package the package resolves does (an SDK
/// function). A name no code mentions is `absent`; one the package's code
/// mentions only as `_name` is `private`.
///
/// **Shapes.** A span is read as its name when it adds type arguments or
/// arguments (`TomList<E>`, `TomStore.open(path)`), and a span naming a
/// family by its prefix (`TomAnimated*`, `TomCupertinoForm…`) is judged by
/// that prefix: some code name must start with it.
///
/// **Members of their owner** (`members: true`). `Type.member` of an own
/// type the workspace declares is judged against the type: its members,
/// its supertypes', mixins', interfaces' and extensions' (the SDK's
/// `dart:` types complete the walk). A member the workspace has, but not
/// on that type, is `member`; when the walk reaches a type the workspace
/// and the SDK do not declare (`StatelessWidget`), the claim is judged by
/// usage, as without the setting. A member table — a table whose first header cell is
/// `Member`, `Method`, `Getter`, `Field`, `Property` or `Constructor` (and
/// plurals) — lists members of the own types its lead-in paragraph (or the
/// code block above it) and its nearest heading naming one name; a row
/// passes when any of them declares the name as a member, a constructor
/// parameter or a top-level name of its package. A document that opens
/// with `<!-- record: <why> -->` is a record of a past state and is not
/// judged for members.
///
/// **Existence tables** (`existence: true`): a row of a table with an
/// `Implemented`, `Ships`, `Exists`, `Built`, `Available` or `Wrapped`
/// column whose cell there denies (`No`, `Planned`, `❌`, ...) while its
/// first cell names an own type the workspace declares is `denied`.
///
/// **History** (`history`: `{sections, keep}`): the level-2 sections whose
/// title starts with one of `sections` (`What changed`) are not read,
/// except their level-3 subsections starting with one of `keep` (`What is
/// still open`): a document's record of what was removed names it on
/// purpose.
///
/// **Vocabularies** (`vocabularies`): a table of a document (the rows
/// between `<!-- <marker> -->` and `<!-- /<marker> -->`, or the first table
/// under the heading holding `heading`), its column `column` (default 1),
/// against the values of a Dart `enum` of the code, or of a JSON list
/// (`json` file and `pointer`): both ways. With `spans: true` the values
/// need only stand in a code span of the document (one way: a reference
/// that names every error kind).
library;

import 'dart:convert';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'api_name_claims.dart';
import 'dart_type_index.dart';
import 'package_docs.dart';
import 'rule_process.dart';
import 'vanished_names_rule.dart' show codeWords, dependencyLibs, libraryWords;

/// A package names its own documents: every level may set the
/// parameters.
const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

final _identifier = RegExp(r'^[A-Za-z_]\w*$');
final _member = RegExp(r'^([A-Za-z_]\w*)\.([A-Za-z_]\w*)(\(\))?$');
final _call = RegExp(r'^([A-Za-z_]\w*)\(\)$');
final _shaped = RegExp(
  r'^([A-Za-z_]\w*)(<[^`]*>)?(?:\.([A-Za-z_]\w*))?(\(.*\))?$',
);
final _separatorCell = RegExp(r'^\s*:?-{3,}:?\s*$');

/// The API names of a span, judged with the package's [ownPrefixes]: a
/// list of `(name, member)` (member null for a bare name).
List<(String, String?)> apiNamesOf(
  String span,
  List<String> ownPrefixes, {
  required bool calls,
}) {
  bool own(String n) =>
      ownPrefixes.any((pre) => n.startsWith(pre) && n.length > pre.length);
  final s = span.trim();
  if (_identifier.hasMatch(s)) return own(s) ? [(s, null)] : const [];
  // An own name with type arguments or arguments: `TomList<E>`,
  // `TomStore.open(path)`, `TomForm<T>.of(context)`.
  final shaped = _shaped.firstMatch(s);
  if (shaped != null &&
      own(shaped[1]!) &&
      (shaped[2] != null || shaped[4] != null)) {
    return [
      (shaped[1]!, null),
      if (shaped[3] case final member?) (shaped[1]!, member),
    ];
  }
  final m = _member.firstMatch(s);
  if (m != null) {
    final type = m.group(1)!;
    if (own(type)) return [(type, null), (type, m.group(2))];
    if (calls && m.group(3) != null) return [(m.group(2)!, null)];
    return const [];
  }
  final c = _call.firstMatch(s);
  if (c != null && (calls || own(c.group(1)!))) return [(c.group(1)!, null)];
  return const [];
}

/// The Markdown files a `documents` entry names, relative to the Tom root: a
/// file, a folder (every `.md` below it), or a pattern with `*` in its last
/// segment (`../completion/tom_core_kernel_*.md`).
List<String> documentFiles(RuleContext context, String rel) {
  if (!p.posix.basename(rel).contains('*')) {
    return [
      for (final f in filesAt(context, rel))
        if (f.endsWith('.md')) f,
    ];
  }
  final s = context.snapshot;
  final folder = s.absolute(fromPackage(context, p.posix.dirname(rel)));
  return [
    for (final f in globFiles(folder, p.posix.basename(rel)))
      if (f.endsWith('.md')) p.split(p.relative(f, from: s.tomRoot)).join('/'),
  ];
}

/// The values of `enum <name>` in a Dart [text], or null when it declares
/// none: the identifiers before the first `;` (an enhanced enum's members
/// follow it) or the closing brace.
List<String>? enumValues(String text, String name) {
  final m = RegExp(
    '\\benum\\s+${RegExp.escape(name)}\\b[^{]*\\{([^}]*)',
  ).firstMatch(text);
  if (m == null) return null;
  final body = m
      .group(1)!
      .split(';')
      .first
      .replaceAll(RegExp(r'//[^\n]*'), '')
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
  return [
    for (final part in body.split(','))
      if (RegExp(
            r'^\s*(?:@\w+(?:\([^)]*\))?\s*)*([a-zA-Z_]\w*)',
          ).firstMatch(part)
          case final v?)
        v.group(1)!,
  ];
}

/// The list at the JSON [pointer] (`/a/b/0`) of [text], or null.
List<String>? jsonValues(String text, String pointer) {
  Object? node;
  try {
    node = jsonDecode(text);
  } on FormatException {
    return null;
  }
  for (final raw in pointer.split('/').where((s) => s.isNotEmpty)) {
    final key = raw.replaceAll('~1', '/').replaceAll('~0', '~');
    final index = int.tryParse(key);
    node = switch (node) {
      final Map<String, Object?> m => m[key],
      final List<Object?> l when index != null && index < l.length => l[index],
      _ => null,
    };
  }
  return node is List ? [for (final v in node) '$v'] : null;
}

/// The cells of column [column] (1-based) of the first table in [text]
/// between `<!-- marker -->` and `<!-- /marker -->`, or under the heading
/// containing [heading] (up to the next heading of its level or above),
/// else of the whole document: each cell's first code span (or the cell's
/// text), with its line. Null when the section is not there.
List<(int, String)>? tableColumn(
  String text, {
  String? marker,
  String? heading,
  int column = 1,
}) {
  final lines = text.split('\n');
  var start = -1, end = lines.length;
  if (marker != null) {
    start = lines.indexWhere((l) => l.trim() == '<!-- $marker -->');
    if (start < 0) return null;
    final close = lines.indexWhere(
      (l) => l.trim() == '<!-- /$marker -->',
      start,
    );
    if (close > 0) end = close;
  } else if (heading != null) {
    start = lines.indexWhere(
      (l) => RegExp(r'^#{1,6}\s').hasMatch(l) && l.contains(heading),
    );
    if (start < 0) return null;
    final level = RegExp(r'^#+').firstMatch(lines[start])![0]!.length;
    for (var i = start + 1; i < lines.length; i++) {
      final h = RegExp(r'^(#{1,6})\s').firstMatch(lines[i]);
      if (h != null && h.group(1)!.length <= level) {
        end = i;
        break;
      }
    }
  }
  final out = <(int, String)>[];
  var inTable = false;
  for (var i = start + 1; i < end; i++) {
    final l = lines[i].trim();
    if (!l.startsWith('|')) {
      if (inTable) break;
      continue;
    }
    inTable = true;
    final cells = l
        .substring(1, l.endsWith('|') ? l.length - 1 : l.length)
        .split('|');
    if (cells.every(_separatorCell.hasMatch)) continue;
    // The header row: the one the separator row follows.
    final next = i + 1 < end ? lines[i + 1].trim() : '';
    if (next.startsWith('|') &&
        next
            .split('|')
            .where((c) => c.trim().isNotEmpty)
            .every(_separatorCell.hasMatch)) {
      continue;
    }
    if (column > cells.length) continue;
    final cell = cells[column - 1].trim();
    final span = RegExp(r'`([^`]+)`').firstMatch(cell)?.group(1) ?? cell;
    if (span.isNotEmpty) out.add((i + 1, span));
  }
  return out;
}

/// `docs.api-names`.
class ApiNamesRule extends CheckRule {
  const ApiNamesRule();

  static const _defaults = <String, Object?>{
    'documents': ['README.md', 'doc'],
    'code': ['lib'],
    'ownPrefixes': <String>[],
    'calls': false,
    'vocabularies': <Object?>[],
    'members': false,
    'existence': false,
    'history': <String, Object?>{},
  };

  @override
  String get id => 'docs.api-names';

  @override
  int get version => 2;

  @override
  String get title => 'The API a document names exists in the code';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-10 (a), rule class R-API: names, '
      'classes, members and enum values a specification or API document '
      'names exist in the code; a vocabulary table matches the code\'s enum';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  /// A name exists when any library code of the workspace has it: an input
  /// beyond the package, so the rule is never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'bin/*.dart', 'README.md', 'doc/**', 'lib/**'],
    pathParameters: ['documents', 'code', 'vocabularies'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: ['README.md', 'doc'],
      levels: _levels,
      description:
          'The documents read (files or folders of `.md`), relative to the '
          'package (`../` allowed: a specification beside it).',
    ),
    RuleParameter(
      'code',
      defaultValue: ['lib'],
      levels: _levels,
      description:
          'The code a name is looked up in, folders relative to the package; '
          'the packages the package resolves are looked up too.',
    ),
    RuleParameter(
      'ownPrefixes',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'The prefixes of the package\'s own names (default: from its '
          'name, `tom_foo` -> `Tom`).',
    ),
    RuleParameter(
      'calls',
      defaultValue: false,
      levels: _levels,
      description: 'Judge every `name()` too (a specification).',
    ),
    RuleParameter(
      'members',
      defaultValue: false,
      levels: _levels,
      description:
          'Judge `Type.member` of an own type against the type and its '
          'supertypes, and member tables against the types their lead-in '
          'and heading name (`docs.api-names.member`).',
    ),
    RuleParameter(
      'existence',
      defaultValue: false,
      levels: _levels,
      description:
          'Judge existence tables: a row denying an own type the workspace '
          'declares is `docs.api-names.denied`.',
    ),
    RuleParameter(
      'history',
      defaultValue: <String, Object?>{},
      levels: _levels,
      description:
          'History sections not read: `{sections: [level-2 title '
          'prefixes], keep: [level-3 title prefixes read all the same]}`.',
    ),
    RuleParameter(
      'vocabularies',
      defaultValue: <Object?>[],
      levels: _levels,
      description:
          'Tables held to the code: each `{document, marker | heading, '
          'column?, enum | json + pointer, spans?}`.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final configured = parametersSet(context, _defaults);
    if (!documentRuleApplies(context, configured: configured)) {
      return const [];
    }
    final s = context.snapshot;
    final pkgDir = s.absolute(context.scope.path);
    // The code: its words, and the Dart texts for enums.
    final words = <String>{};
    final dartTexts = <String, String>{};
    for (final rel in stringList(context.parameters['code'], ['lib'])) {
      for (final f in filesAt(context, rel)) {
        if (!f.endsWith('.dart')) continue;
        final t = s.text(f);
        if (t == null) continue;
        dartTexts[f] = t;
        words.addAll(codeWords(t));
      }
    }
    final pubspecName = RegExp(
      r'^name:\s*([A-Za-z0-9_]+)',
      multiLine: true,
    ).firstMatch(s.text('${context.scope.path}/pubspec.yaml') ?? '')?.group(1);
    var prefixes = stringList(context.parameters['ownPrefixes'], const []);
    if (prefixes.isEmpty && pubspecName != null) {
      final head = pubspecName.split('_').first;
      prefixes = ['${head[0].toUpperCase()}${head.substring(1)}'];
    }
    final calls = context.parameters['calls'] == true;
    Set<String>? deps;
    bool known(String n) {
      if (words.contains(n)) return true;
      if (workspaceCodeWords(s.tomRoot).contains(n)) return true;
      // A call may name an SDK or third-party function: the resolved
      // packages are looked up too.
      if (!calls) return false;
      deps ??= {for (final lib in dependencyLibs(pkgDir)) ...libraryWords(lib)};
      return deps!.contains(n);
    }

    final judgeMembers = context.parameters['members'] == true;
    final judgeExistence = context.parameters['existence'] == true;
    final history = context.parameters['history'];
    final historySections = history is Map
        ? stringList(history['sections'], const [])
        : const <String>[];
    final historyKeep = history is Map
        ? stringList(history['keep'], const [])
        : const <String>[];
    DartTypeIndex? typeIndex;
    DartTypeIndex types() => typeIndex ??= DartTypeIndex.workspace(s.tomRoot);
    bool familyKnown(String prefix) =>
        words.any((w) => w.length > prefix.length && w.startsWith(prefix)) ||
        workspaceCodeWords(
          s.tomRoot,
        ).any((w) => w.length > prefix.length && w.startsWith(prefix));

    final out = <RuleFinding>[];
    final documents = <String>[
      for (final rel in stringList(context.parameters['documents'], const []))
        ...documentFiles(context, rel),
    ];
    for (final doc in documents) {
      final raw = s.text(doc);
      if (raw == null) continue;
      final text = blankHistory(
        raw,
        sections: historySections,
        keep: historyKeep,
      );
      final record = isRecordDocument(text);
      final reported = <String>{};
      for (final (line, span, _) in markdownSpans(text)) {
        if (familyOf(span, prefixes) case final family?) {
          if (!familyKnown(family) && reported.add('$family*')) {
            out.add(
              RuleFinding(
                'docs.api-names.absent',
                '`$family…` names a family, but no code of the workspace '
                    'has a name starting with `$family`',
                file: doc,
                line: line,
                evidence: family,
              ),
            );
          }
          continue;
        }
        for (final (name, member) in apiNamesOf(span, prefixes, calls: calls)) {
          final subject = member == null ? name : '$name.$member';
          final look = member ?? name;
          if (judgeMembers &&
              !record &&
              member != null &&
              RegExp(r'^[a-z_]').hasMatch(member) &&
              prefixes.any((pre) => name.startsWith(pre)) &&
              known(member)) {
            final index = types();
            final closure = index.declares(name) ? index.closure(name) : null;
            if (closure != null && !closure.contains(member)) {
              if (reported.add(subject)) {
                out.add(
                  RuleFinding(
                    'docs.api-names.member',
                    '`$subject` is named, but `$name` '
                        '(${_where(s.tomRoot, index, name, doc)}) has no member '
                        '`$member`, nor do its supertypes',
                    file: doc,
                    line: line,
                    evidence: subject,
                  ),
                );
              }
              continue;
            }
          }
          if (known(look) || !reported.add(subject)) continue;
          final private = words.contains('_$look');
          out.add(
            RuleFinding(
              private ? 'docs.api-names.private' : 'docs.api-names.absent',
              private
                  ? '`$subject` is named, but the code has it only as '
                        '`_$look` (private)'
                  : '`$subject` is named, but no code of the workspace has '
                        '`$look`',
              file: doc,
              line: line,
              evidence: subject,
            ),
          );
        }
      }
      if (judgeMembers && !record) {
        for (final fault in memberTableFaults(text, types(), prefixes)) {
          out.add(
            RuleFinding(
              'docs.api-names.member',
              '`${fault.member}` is listed as a member of `${fault.owner}` '
                  '(${_where(s.tomRoot, types(), fault.owner, doc)}, '
                  '${fault.how}), which has no such member, constructor '
                  'parameter or top-level name of its package',
              file: doc,
              line: fault.line,
              evidence: '${fault.owner}.${fault.member}',
            ),
          );
        }
      }
      if (judgeExistence) {
        for (final claim in deniedClaims(
          text,
          prefixes,
          (n) => types().typeNames.contains(n),
        )) {
          out.add(
            RuleFinding(
              'docs.api-names.denied',
              '`${claim.name}` is claimed \'${claim.verdict}\' under '
                  '\'${claim.header}\', but the workspace declares it '
                  '(${_where(s.tomRoot, types(), claim.name, doc)})',
              file: doc,
              line: claim.line,
              evidence: claim.name,
            ),
          );
        }
      }
    }
    out.addAll(_vocabularies(context, dartTexts));
    return out;
  }

  /// Where [name] is declared, relative to the Tom root: the declaration
  /// nearest to [doc] (the most leading path segments in common), so a
  /// package's document is answered with its own repository's file, not a
  /// copy's elsewhere in the workspace.
  static String _where(
    String tomRoot,
    DartTypeIndex index,
    String name,
    String doc,
  ) {
    final entries = index.types[name];
    if (entries == null || entries.isEmpty) return 'declared in the workspace';
    final docParts = p.split(p.join(tomRoot, doc));
    int common(String file) {
      final parts = p.split(file);
      var k = 0;
      while (k < parts.length &&
          k < docParts.length &&
          parts[k] == docParts[k]) {
        k++;
      }
      return k;
    }

    final nearest = entries.reduce(
      (a, b) => common(b.file) > common(a.file) ? b : a,
    );
    return 'declared in '
        '${p.split(p.relative(nearest.file, from: tomRoot)).join('/')}';
  }

  List<RuleFinding> _vocabularies(
    RuleContext context,
    Map<String, String> dartTexts,
  ) {
    final s = context.snapshot;
    final out = <RuleFinding>[];
    for (final v in (context.parameters['vocabularies'] as List?) ?? const []) {
      if (v is! Map) continue;
      final docRel = '${v['document'] ?? ''}';
      final doc = fromPackage(context, docRel);
      final text = s.text(doc);
      final what = v['enum'] != null ? 'enum ${v['enum']}' : '${v['json']}';
      if (text == null) {
        out.add(
          RuleFinding(
            'docs.api-names.vocabulary',
            'the vocabulary document $docRel does not exist',
            evidence: docRel,
          ),
        );
        continue;
      }
      List<String>? values;
      String? valuesFile;
      if (v['enum'] != null) {
        for (final e in dartTexts.entries) {
          values = enumValues(e.value, '${v['enum']}');
          if (values != null) {
            valuesFile = e.key;
            break;
          }
        }
      } else if (v['json'] != null) {
        valuesFile = fromPackage(context, '${v['json']}');
        final json = s.text(valuesFile);
        values = json == null
            ? null
            : jsonValues(json, '${v['pointer'] ?? ''}');
      }
      if (values == null) {
        out.add(
          RuleFinding(
            'docs.api-names.vocabulary',
            'the code has no $what for the vocabulary of $docRel',
            file: doc,
            evidence: what,
          ),
        );
        continue;
      }
      if (v['spans'] == true) {
        final spans = {for (final (_, span, _) in markdownSpans(text)) span};
        for (final value in values) {
          if (spans.contains(value)) continue;
          out.add(
            RuleFinding(
              'docs.api-names.vocabulary',
              '$docRel does not name `$value` of the $what ($valuesFile)',
              file: doc,
              evidence: value,
            ),
          );
        }
        continue;
      }
      final column = tableColumn(
        text,
        marker: v['marker'] as String?,
        heading: v['heading'] as String?,
        column: (v['column'] as int?) ?? 1,
      );
      if (column == null) {
        out.add(
          RuleFinding(
            'docs.api-names.vocabulary',
            'the vocabulary table of $docRel '
                '(${v['marker'] ?? v['heading']}) is not there',
            file: doc,
            evidence: '${v['marker'] ?? v['heading']}',
          ),
        );
        continue;
      }
      final listed = {for (final (_, value) in column) value};
      for (final value in values) {
        if (listed.contains(value)) continue;
        out.add(
          RuleFinding(
            'docs.api-names.vocabulary',
            '`$value` of the $what ($valuesFile) is missing from the table '
                'of $docRel',
            file: doc,
            evidence: value,
          ),
        );
      }
      final valueSet = values.toSet();
      for (final (line, value) in column) {
        if (valueSet.contains(value)) continue;
        out.add(
          RuleFinding(
            'docs.api-names.vocabulary',
            'the table of $docRel names `$value`, which the $what '
                '(${p.posix.basename(valuesFile!)}) does not have',
            file: doc,
            line: line,
            evidence: value,
          ),
        );
      }
    }
    return out;
  }
}
