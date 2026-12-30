/// The document inventory rules (rule class R-API): a region of a document
/// that undertakes to list something completely is held to what it lists.
///
/// - `docs.overview-types`: a module document's Overview table names every
///   public type the package barrel exports from the module.
/// - `docs.class-inventory`: a marked region
///   (`<!-- class-inventory: <package>/<dir> extends <Base> -->` …
///   `<!-- /class-inventory -->`) names every class of the directory whose
///   `extends` chain reaches the base, and no class of its family's
///   vocabulary the workspace does not declare.
/// - `docs.test-inventory`: a registered document's marked block names
///   exactly the test files of a test folder; a counting summary of it
///   mirrors its kinds and the folder's total.
/// - `docs.kinds`: a `Kind` column beside a declaration column names each
///   declaration's kind as Dart declares it (`abstract interface class`,
///   `final class`, `enum`, `const String`, `function`, `getter`).
/// - `docs.module-dependencies`: a module document's
///   `| Dependency | Kind | Imported by | For |` table against the module's
///   imports, both ways, with each row's importing files.
/// - `docs.dependencies`: a package document's `Dependencies` section names
///   every entry of the package's `dependencies` and `dev_dependencies`.
///
/// The ports of tom_core's `check_doc_overview_types.py`,
/// `check_doc_class_inventories.py`, `check_test_inventories.py`,
/// `check_doc_kinds.py`, `check_module_dependencies.py` and
/// `check_doc_dependencies.py`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'api_names_rule.dart' show documentFiles;
import 'dart_type_index.dart';
import 'doc_inventory_support.dart';
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The package's folder, absolute.
String _packageDir(RuleContext c) => c.snapshot.absolute(c.scope.path);

/// [abs] relative to the Tom root, with `/`.
String _rootRel(RuleContext c, String abs) =>
    p.split(p.relative(abs, from: c.snapshot.tomRoot)).join('/');

/// The text of a Tom-root-relative file, read from the snapshot or disk.
String? _text(RuleContext c, String rootRel) {
  final t = c.snapshot.text(rootRel);
  if (t != null) return t;
  final f = File(c.snapshot.absolute(rootRel));
  try {
    return f.existsSync() ? f.readAsStringSync() : null;
  } on Object {
    return null;
  }
}

/// The documents of a `documents` parameter, Tom-root-relative, sorted and
/// once each.
List<String> _documents(RuleContext c, List<String> fallback) => {
  for (final rel in stringList(c.parameters['documents'], fallback))
    ...documentFiles(c, rel),
}.toList()..sort();

/// The 1-based line of the first line of [text] containing [needle] at or
/// after [from] (a 0-based offset); null when none does.
int? _lineOf(String text, String needle, [int from = 0]) {
  final i = text.indexOf(needle, from);
  return i < 0 ? null : '\n'.allMatches(text.substring(0, i)).length + 1;
}

/// Whether the workspace declares the type [name] (any `lib/` below the Tom
/// root: a class, mixin, enum, extension, extension type or typedef).
bool _workspaceDeclares(RuleContext c, String name) =>
    DartTypeIndex.workspace(c.snapshot.tomRoot).typeNames.contains(name);

// ---------------------------------------------------------------------------
// docs.overview-types
// ---------------------------------------------------------------------------

/// `docs.overview-types`.
class OverviewTypesRule extends CheckRule {
  const OverviewTypesRule();

  static const _defaults = <String, Object?>{
    'prefixes': ['Tom'],
  };

  @override
  String get id => 'docs.overview-types';

  @override
  int get version => 1;

  @override
  String get title =>
      'A module document\'s Overview table names every type the module '
      'exports';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: an Overview table lists every public '
      'type the barrel exports from its module, because a reader takes the '
      'silence of a list for an answer (tom_core\'s check_doc_overview_types.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// A named type is looked up in the workspace's library code: an input
  /// beyond the package, so the rule is never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'lib/**', 'doc/**'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'prefixes',
      defaultValue: ['Tom'],
      levels: _levels,
      description:
          'A name the table gives that the module does not export is a '
          'phantom when it starts with one of these and the workspace '
          'declares no such type.',
    ),
  ];

  static final _overview = RegExp(
    r'\n## Overview\n(.*?)(?=\n## )',
    dotAll: true,
  );
  static final _declaration = RegExp(
    r'^(?:abstract\s+|final\s+|sealed\s+|base\s+|interface\s+|mixin\s+)*'
    r'(?:class|mixin|enum|extension type|typedef)\s+([A-Z]\w*)',
    multiLine: true,
  );
  static final _export = RegExp(r"export\s+'([^']+)'");

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!documentRuleApplies(
      context,
      configured: parametersSet(context, _defaults),
    )) {
      return const [];
    }
    final pkg = _packageDir(context);
    if (!Directory(p.join(pkg, 'doc')).existsSync() ||
        !Directory(p.join(pkg, 'lib', 'src')).existsSync()) {
      return const [];
    }
    final exported = exportedFiles(pkg);
    if (exported.isEmpty) return const [];
    final modules = {for (final m in moduleDirectories(pkg)) p.basename(m): m};
    final prefixes = stringList(context.parameters['prefixes'], ['Tom']);
    final out = <RuleFinding>[];
    final docs =
        Directory(p.join(pkg, 'doc'))
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.md'))
            .map((f) => f.path)
            .toList()
          ..sort();
    for (final doc in docs) {
      final text = File(doc).readAsStringSync();
      final overview = _overview.firstMatch(text);
      if (overview == null || !declaresInventory(overview[1]!)) continue;
      final module = modules[p.basenameWithoutExtension(doc)];
      if (module == null) continue;
      final declared = moduleTypes(module, exported, pkg);
      // A module may export no type (constants only): nothing to be
      // complete about.
      if (declared.isEmpty) continue;
      final named = namedIn(overview[1]!);
      final file = _rootRel(context, doc);
      final heading = _lineOf(text, '\n## Overview\n')! + 1;
      for (final missing in declared.difference(named).toList()..sort()) {
        out.add(
          RuleFinding(
            'docs.overview-types.missing',
            'the module exports `$missing`, which the Overview table does not '
                'name: add its row, or stop exporting it',
            file: file,
            line: heading,
            evidence: missing,
          ),
        );
      }
      for (final phantom in named.difference(declared).toList()..sort()) {
        if (!prefixes.any(phantom.startsWith)) continue;
        if (_workspaceDeclares(context, phantom)) continue;
        out.add(
          RuleFinding(
            'docs.overview-types.phantom',
            'the Overview table names `$phantom`, which no code of the '
                'workspace declares',
            file: file,
            line: _lineOf(text, phantom, overview.start) ?? heading,
            evidence: phantom,
          ),
        );
      }
    }
    return out;
  }

  /// Whether [overview] holds a table enumerating types by kind: a row
  /// with a `Type` (or `Symbol`) cell and a `Kind` cell.
  static bool declaresInventory(String overview) {
    for (final line in overview.split('\n')) {
      if (!line.startsWith('|')) continue;
      final cells = {
        for (final c
            in line.trim().replaceAll(RegExp(r'^\||\|$'), '').split('|'))
          c.trim(),
      };
      if ((cells.contains('Type') || cells.contains('Symbol')) &&
          cells.contains('Kind')) {
        return true;
      }
    }
    return false;
  }

  /// The `lib/`-relative paths the package's libraries reach through
  /// relative `export`s, transitively (a module may ship a sub-barrel).
  static Set<String> exportedFiles(String pkg) {
    final lib = p.join(pkg, 'lib');
    final pending = [
      for (final e in Directory(lib).listSync())
        if (e is File && e.path.endsWith('.dart'))
          p.relative(e.path, from: lib),
    ];
    final reached = <String>{};
    while (pending.isNotEmpty) {
      final rel = pending.removeLast();
      if (!reached.add(rel)) continue;
      final source = File(p.join(lib, rel));
      if (!source.existsSync()) continue;
      for (final m in _export.allMatches(source.readAsStringSync())) {
        final target = m[1]!;
        if (target.startsWith('package:') || target.startsWith('dart:')) {
          continue;
        }
        pending.add(
          p.relative(
            p.normalize(p.join(p.dirname(source.path), target)),
            from: lib,
          ),
        );
      }
    }
    return {for (final r in reached) p.split(r).join('/')};
  }

  /// Every folder under `lib/src/` that may be a module: the children of
  /// each folder there, or the folder itself when it has none.
  static List<String> moduleDirectories(String pkg) {
    final src = Directory(p.join(pkg, 'lib', 'src'));
    if (!src.existsSync()) return const [];
    final out = <String>[];
    for (final root in src.listSync().whereType<Directory>()) {
      final children = root.listSync().whereType<Directory>().toList();
      out.addAll(children.isEmpty ? [root.path] : children.map((d) => d.path));
    }
    return out..sort();
  }

  /// The public types [module]'s exported files declare.
  static Set<String> moduleTypes(
    String module,
    Set<String> exported,
    String pkg,
  ) {
    final lib = p.join(pkg, 'lib');
    final found = <String>{};
    final files =
        Directory(module)
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) =>
                  f.path.endsWith('.dart') &&
                  !f.path.endsWith('.reflection.dart'),
            )
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      if (!exported.contains(
        p.split(p.relative(f.path, from: lib)).join('/'),
      )) {
        continue;
      }
      final source = withoutComments(f.readAsStringSync());
      for (final m in _declaration.allMatches(source)) {
        if (!m[1]!.startsWith('_')) found.add(m[1]!);
      }
    }
    return found;
  }

  /// Every type name [text] writes in a code span, type arguments
  /// stripped (`TomDbType<T>` names `TomDbType`).
  static Set<String> namedIn(String text) => {
    for (final span in RegExp(r'`([^`]+)`').allMatches(text))
      for (final n in RegExp(
        r'\b([A-Z]\w*)',
      ).allMatches(span[1]!.replaceAll(RegExp(r'<[^<>]*>'), '')))
        n[1]!,
  };
}

// ---------------------------------------------------------------------------
// docs.class-inventory
// ---------------------------------------------------------------------------

/// One marked class inventory: where it is and what it claims to cover.
class ClassInventoryRegion {
  ClassInventoryRegion(this.file, this.line, this.directory, this.base);

  /// The document, Tom-root-relative, and the marker's 1-based line.
  final String file;
  final int line;

  /// The directory as the marker names it (`<package>/<path>`) and the base
  /// class an entry must descend from.
  final String directory;
  final String base;

  /// The names the region lists.
  final Set<String> named = {};

  /// Whether a closing marker follows.
  bool closed = false;
}

/// `docs.class-inventory`.
class ClassInventoryRule extends CheckRule {
  const ClassInventoryRule();

  static const _defaults = <String, Object?>{
    'documents': ['.'],
  };

  @override
  String get id => 'docs.class-inventory';

  @override
  int get version => 1;

  @override
  String get title =>
      'A marked class inventory lists the classes of its directory';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a region that undertakes to list '
      'a family of classes is confidently wrong in both directions once it '
      'falls behind (tom_core\'s check_doc_class_inventories.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The inventoried directory may be another package's, and a listed name
  /// is looked up in the workspace: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', '**.md', 'lib/**'],
    pathParameters: ['documents'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: ['.'],
      levels: _levels,
      description:
          'The documents read for markers (files or folders of `.md`, a `*` '
          'in the last segment), relative to the package (`../` allowed).',
    ),
  ];

  static final named = RegExp(r'`([A-Z]\w*)(?:\\?<[^`]*>)?`');
  static final _open = RegExp(
    r'<!--\s*class-inventory:\s*(?<dir>\S+)\s+extends\s+(?<base>\w+)\s*-->',
  );
  static final _close = RegExp(r'<!--\s*/class-inventory\s*-->');
  static final _fence = RegExp(r'^\s*(?:```|~~~)');
  static final _extends = RegExp(
    r'^[ \t]*(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+)*'
    r'class\s+(?<name>\w+)\s*(?:<(?:[^<>]|<[^<>]*>)*>)?'
    r'[^{;]*?\bextends\s+(?<super>\w+)',
    multiLine: true,
  );
  static final _leadingWord = RegExp(r'^[A-Z][a-z0-9]*');

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!documentRuleApplies(
      context,
      configured: parametersSet(context, _defaults),
    )) {
      return const [];
    }
    final pkg = _packageDir(context);
    final out = <RuleFinding>[];
    for (final doc in _documents(context, const ['.'])) {
      final text = _text(context, doc);
      if (text == null) continue;
      for (final region in regions(doc, text)) {
        out.addAll(_audit(context, pkg, region));
      }
    }
    return out;
  }

  /// The marked regions of one document; markers inside a fence are shown,
  /// not made.
  static List<ClassInventoryRegion> regions(String file, String text) {
    if (!text.contains('class-inventory:')) return const [];
    final found = <ClassInventoryRegion>[];
    ClassInventoryRegion? open;
    var fenced = false;
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_fence.hasMatch(line)) {
        fenced = !fenced;
        continue;
      }
      if (fenced) continue;
      final start = _open.firstMatch(line);
      if (start != null) {
        open = ClassInventoryRegion(
          file,
          i + 1,
          start.namedGroup('dir')!,
          start.namedGroup('base')!,
        );
        found.add(open);
        continue;
      }
      if (open == null) continue;
      if (_close.hasMatch(line)) {
        open.closed = true;
        open = null;
        continue;
      }
      open.named.addAll([for (final m in named.allMatches(line)) m[1]!]);
    }
    return found;
  }

  /// Every class declared under [directory] (absolute) -> its superclass; a
  /// forwarding library is read as the file holding its classes.
  static Map<String, String> superclasses(String directory, String pkg) {
    final parents = <String, String>{};
    final files =
        Directory(directory)
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))
            .map((f) => f.path)
            .toList()
          ..sort();
    for (final f in files) {
      final String text;
      try {
        text = File(moduleSource(f, pkg)).readAsStringSync();
      } on Object {
        continue;
      }
      for (final m in _extends.allMatches(text)) {
        parents.putIfAbsent(
          m.namedGroup('name')!,
          () => m.namedGroup('super')!,
        );
      }
    }
    return parents;
  }

  /// The public classes whose `extends` chain reaches [base].
  static Set<String> descendants(Map<String, String> parents, String base) {
    final found = <String>{};
    for (final name in parents.keys) {
      if (name.startsWith('_')) continue;
      var current = name;
      for (
        var hops = 0;
        parents.containsKey(current) && hops <= parents.length;
        hops++
      ) {
        current = parents[current]!;
        if (current == base) {
          found.add(name);
          break;
        }
      }
    }
    return found;
  }

  static String _leading(String name) =>
      _leadingWord.firstMatch(name)?.group(0) ?? name;

  /// The directory a marker names (`<package>/<path>`), absolute, or null.
  static String? directoryOf(String marker, String pkg) {
    final parts = marker.split('/');
    final root = packageNamed(parts.first, pkg);
    return root == null ? null : p.joinAll([root, ...parts.skip(1)]);
  }

  List<RuleFinding> _audit(
    RuleContext context,
    String pkg,
    ClassInventoryRegion r,
  ) {
    RuleFinding finding(String code, String message, String? evidence) =>
        RuleFinding(
          'docs.class-inventory.$code',
          message,
          file: r.file,
          line: r.line,
          evidence: evidence,
        );
    final out = <RuleFinding>[];
    if (!r.closed) {
      out.add(
        finding(
          'unclosed',
          'the inventory of ${r.directory} is never closed: no '
              '`<!-- /class-inventory -->` follows',
          r.directory,
        ),
      );
    }
    final dir = directoryOf(r.directory, pkg);
    if (dir == null || !Directory(dir).existsSync()) {
      return out..add(
        finding(
          'phantom',
          'the inventoried directory ${r.directory} does not exist',
          r.directory,
        ),
      );
    }
    final expected = descendants(superclasses(dir, pkg), r.base);
    if (expected.isEmpty) {
      return out..add(
        finding(
          'phantom',
          '${r.directory} declares no class extending ${r.base}: the '
              'region compares against nothing',
          '${r.directory}/*${r.base}',
        ),
      );
    }
    for (final name in expected.difference(r.named).toList()..sort()) {
      out.add(
        finding(
          'missing',
          '`$name` is declared in ${r.directory} and extends ${r.base}, and '
              'the inventory does not list it',
          name,
        ),
      );
    }
    final vocabulary = {'Tom', for (final n in expected) _leading(n)};
    for (final name in r.named.toList()..sort()) {
      if (expected.contains(name) ||
          !vocabulary.contains(_leading(name)) ||
          _workspaceDeclares(context, name)) {
        continue;
      }
      out.add(
        finding(
          'phantom',
          'the inventory lists `$name`, which no code of the workspace '
              'declares',
          name,
        ),
      );
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// docs.test-inventory
// ---------------------------------------------------------------------------

/// `docs.test-inventory`.
class TestInventoryRule extends CheckRule {
  const TestInventoryRule();

  @override
  String get id => 'docs.test-inventory';

  @override
  int get version => 1;

  @override
  String get title => 'A registered test inventory names the test files';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a document claiming to list a '
      'suite vouches for files the runner discovers, and a file the runner '
      'cannot find is a suite that never runs (tom_core\'s '
      'check_test_inventories.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'test/**', '**.md'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'inventories',
      defaultValue: <Object?>[],
      levels: _levels,
      description:
          'Documents that list a test folder exhaustively: each `{document, '
          'tests, filesColumn}` (paths relative to the package, `../` '
          'allowed; `filesColumn` the 1-based table column holding the file '
          'names) between `<!-- test-inventory:begin -->` and '
          '`<!-- test-inventory:end -->`.',
    ),
    RuleParameter(
      'counts',
      defaultValue: <Object?>[],
      levels: _levels,
      description:
          'Documents that summarise a suite by kind: each `{document, '
          'kindColumn, countColumn, against}` (`against` the `document` of '
          'an `inventories` entry whose kinds it mirrors) between '
          '`<!-- test-inventory:counts-begin -->` and '
          '`<!-- test-inventory:counts-end -->`, with a `**n** gating suites` '
          'total.',
    ),
  ];

  static const begin = '<!-- test-inventory:begin -->';
  static const end = '<!-- test-inventory:end -->';
  static const countBegin = '<!-- test-inventory:counts-begin -->';
  static const countEnd = '<!-- test-inventory:counts-end -->';
  static final filename = RegExp(r'`([A-Za-z0-9_]+_test\.dart)`');
  static final total = RegExp(r'\*\*(\d+)\*\* gating suites');
  static final _declared = RegExp(r'^(.*?)\s*\((\d+)\)$');

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final inventories = [
      for (final e in (context.parameters['inventories'] as List? ?? const []))
        if (e is Map) e,
    ];
    final counts = [
      for (final e in (context.parameters['counts'] as List? ?? const []))
        if (e is Map) e,
    ];
    if (inventories.isEmpty && counts.isEmpty) return const [];
    final out = <RuleFinding>[];
    final byDocument = <String, Map<Object?, Object?>>{};
    for (final inv in inventories) {
      byDocument['${inv['document']}'] = inv;
      out.addAll(_exhaustive(context, inv));
    }
    for (final claim in counts) {
      final source = byDocument['${claim['against']}'];
      final doc = fromPackage(context, '${claim['document']}');
      if (source == null) {
        out.add(
          RuleFinding(
            'docs.test-inventory.no-source',
            'the count claim mirrors `${claim['against']}`, which no '
                '`inventories` entry registers',
            file: doc,
          ),
        );
        continue;
      }
      out.addAll(_counted(context, claim, source));
    }
    return out;
  }

  /// The block between [open] and [close], or null.
  static String? block(String text, String open, String close) {
    final i = text.indexOf(open);
    if (i < 0 || !text.contains(close)) return null;
    final rest = text.substring(i + open.length);
    final j = rest.indexOf(close);
    return j < 0 ? null : rest.substring(0, j);
  }

  /// The data rows of every table in [block], as raw cell lists
  /// (`line.split('|')`); a header is the row above a rule line.
  static List<List<String>> rows(String block) {
    final lines = [
      for (final l in block.split('\n'))
        if (l.trimLeft().startsWith('|')) l,
    ];
    final out = <List<String>>[];
    for (var i = 0; i < lines.length; i++) {
      if (isTableRule(lines[i])) continue;
      if (i + 1 < lines.length && isTableRule(lines[i + 1])) continue;
      out.add(lines[i].split('|'));
    }
    return out;
  }

  /// The test files below [dir] (absolute), by name, sorted.
  static List<String> onDisk(String dir) => [
    for (final f in Directory(dir).listSync(recursive: true))
      if (f is File && f.path.endsWith('_test.dart')) p.basename(f.path),
  ]..sort();

  List<RuleFinding> _exhaustive(RuleContext c, Map<Object?, Object?> inv) {
    final doc = fromPackage(c, '${inv['document']}');
    final testsRel = fromPackage(c, '${inv['tests']}');
    final column = (inv['filesColumn'] as num?)?.toInt() ?? 1;
    RuleFinding f(String code, String message, [String? evidence]) =>
        RuleFinding(
          'docs.test-inventory.$code',
          message,
          file: doc,
          evidence: evidence,
        );
    final text = _text(c, doc);
    if (text == null) return [f('no-document', 'the document does not exist')];
    final testsAbs = c.snapshot.absolute(testsRel);
    if (!Directory(testsAbs).existsSync()) {
      return [
        f('no-tests', 'the test folder $testsRel does not exist', testsRel),
      ];
    }
    final b = block(text, begin, end);
    if (b == null) return [f('no-block', 'no $begin / $end block')];
    final listed = <String>[];
    for (final line in b.split('\n')) {
      if (!line.trimLeft().startsWith('|')) continue;
      final cells = line.split('|');
      if (cells.length <= column) continue;
      listed.addAll([
        for (final m in filename.allMatches(cells[column])) m[1]!,
      ]);
    }
    final actual = onDisk(testsAbs).toSet();
    final out = <RuleFinding>[];
    final seen = <String>{};
    for (final name in listed) {
      if (!seen.add(name)) {
        out.add(f('duplicate', '$name is listed under two kinds', name));
      }
    }
    for (final name in actual.difference(seen).toList()..sort()) {
      out.add(
        f(
          'unlisted',
          '$testsRel/$name runs and the inventory does not list it',
          name,
        ),
      );
    }
    for (final name in seen.difference(actual).toList()..sort()) {
      out.add(f('phantom', '$name is listed and is not in $testsRel', name));
    }
    return out;
  }

  List<RuleFinding> _counted(
    RuleContext c,
    Map<Object?, Object?> claim,
    Map<Object?, Object?> source,
  ) {
    final doc = fromPackage(c, '${claim['document']}');
    final sourceDoc = fromPackage(c, '${source['document']}');
    final testsRel = fromPackage(c, '${source['tests']}');
    final filesColumn = (source['filesColumn'] as num?)?.toInt() ?? 1;
    final kindColumn = (claim['kindColumn'] as num?)?.toInt() ?? 1;
    final countColumn = (claim['countColumn'] as num?)?.toInt() ?? 2;
    RuleFinding f(String file, String code, String message, [String? ev]) =>
        RuleFinding(
          'docs.test-inventory.$code',
          message,
          file: file,
          evidence: ev,
        );
    final text = _text(c, doc);
    if (text == null) {
      return [f(doc, 'no-document', 'the document does not exist')];
    }
    final sourceText = _text(c, sourceDoc);
    final sourceBlock = sourceText == null
        ? null
        : block(sourceText, begin, end);
    if (sourceBlock == null) {
      return [
        f(doc, 'no-block', '${source['document']}: no $begin / $end block'),
      ];
    }
    final out = <RuleFinding>[];
    // The exhaustive document's partition: label, declared size, real size.
    final kinds = <(String, int, int)>[];
    for (final cells in rows(sourceBlock)) {
      if (cells.length <= filesColumn) continue;
      final d = _declared.firstMatch(cells[filesColumn - 1].trim());
      if (d == null) continue;
      kinds.add((
        d[1]!.trim(),
        int.parse(d[2]!),
        filename.allMatches(cells[filesColumn]).length,
      ));
    }
    for (final (label, declared, real) in kinds) {
      if (declared != real) {
        out.add(
          f(
            sourceDoc,
            'miscounted',
            '$label says ($declared) but the row names $real files',
            label,
          ),
        );
      }
    }
    final b = block(text, countBegin, countEnd);
    if (b == null) {
      return out..add(f(doc, 'no-block', 'no $countBegin / $countEnd block'));
    }
    final claimed = <String, int>{};
    for (final cells in rows(b)) {
      if (cells.length <=
          (kindColumn > countColumn ? kindColumn : countColumn)) {
        continue;
      }
      final figure = cells[countColumn].trim();
      if (!RegExp(r'^\d+$').hasMatch(figure)) {
        return out..add(
          f(
            doc,
            'no-count',
            'row ${cells[kindColumn].trim()} has no count',
            cells[kindColumn].trim(),
          ),
        );
      }
      claimed[cells[kindColumn].trim()] = int.parse(figure);
    }
    final blockTotal = total.firstMatch(b);
    final expected = {for (final (label, _, real) in kinds) label: real};
    for (final label
        in claimed.keys.toSet().difference(expected.keys.toSet()).toList()
          ..sort()) {
      out.add(
        f(doc, 'unknown', 'kind $label is not a kind of $testsRel', label),
      );
    }
    for (final label
        in expected.keys.toSet().difference(claimed.keys.toSet()).toList()
          ..sort()) {
      out.add(
        f(doc, 'omitted', 'kind $label of $testsRel is not mentioned', label),
      );
    }
    for (final label
        in expected.keys.toSet().intersection(claimed.keys.toSet()).toList()
          ..sort()) {
      if (expected[label] != claimed[label]) {
        out.add(
          f(
            doc,
            'wrong',
            '$label says ${claimed[label]}, $testsRel has ${expected[label]}',
            label,
          ),
        );
      }
    }
    final onDiskTotal = onDisk(c.snapshot.absolute(testsRel)).length;
    final sourceTotal = total.firstMatch(sourceText!);
    if (sourceTotal == null) {
      out.add(
        f(sourceDoc, 'no-total', 'no `**n** gating suites` total to mirror'),
      );
    } else if (int.parse(sourceTotal[1]!) != onDiskTotal) {
      out.add(
        f(
          sourceDoc,
          'total',
          'says ${sourceTotal[1]} gating suites, $testsRel has $onDiskTotal',
        ),
      );
    }
    if (blockTotal == null) {
      out.add(
        f(doc, 'no-total', 'no `**n** gating suites` total in the block'),
      );
    } else if (int.parse(blockTotal[1]!) != onDiskTotal) {
      out.add(
        f(
          doc,
          'total',
          'says ${blockTotal[1]} gating suites, $testsRel has $onDiskTotal',
        ),
      );
    }
    final summed = claimed.values.fold(0, (a, b) => a + b);
    if (summed != onDiskTotal) {
      out.add(
        f(
          doc,
          'partition',
          'the kinds sum to $summed, $testsRel has $onDiskTotal',
        ),
      );
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// docs.kinds
// ---------------------------------------------------------------------------

/// `docs.kinds`.
class KindsRule extends CheckRule {
  const KindsRule();

  static const _defaults = <String, Object?>{
    'documents': ['doc/*.md'],
    'exclude': <String>[],
    'repositories': ['.'],
  };

  @override
  String get id => 'docs.kinds';

  @override
  int get version => 1;

  @override
  String get title => 'A Kind column names what Dart declares';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a reader uses the Kind column to '
      'decide whether to extend, implement or instantiate, and a role word '
      '(exception, widget, interface) answers none of that (tom_core\'s '
      'check_doc_kinds.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'doc/**', 'lib/**'],
    pathParameters: ['documents'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: ['doc/*.md'],
      levels: _levels,
      description:
          'The documents read (files or folders of `.md`, a `*` in the last '
          'segment), relative to the package (`../` allowed).',
    ),
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Documents or folders of `documents` not read, relative to the '
          'package (`doc/api`: the API summaries, whose tables follow their '
          'own notation).',
    ),
    RuleParameter(
      'repositories',
      defaultValue: ['.'],
      levels: _levels,
      description:
          'The repositories whose packages\' `lib/` declare the kinds, '
          'folders relative to the package\'s repository root, the first '
          'sighting of a name winning.',
    ),
  ];

  static final _header = RegExp(
    r'^\|\s*(?:Type|Symbol|Member|Widget|Declaration)\s*\|\s*Kind\s*\|',
  );
  static final _tableRule = RegExp(r'^\|[\s\-:|]+\|$');
  static final _row = RegExp(r'^\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|');
  static final _codeSpan = RegExp(r'`([^`]+)`');
  static final _topLevel = RegExp(r'^([A-Za-z_]\w*)(?:<.*>)?(?:\(.*\))?$');
  static final _bare = RegExp(r'^([A-Za-z_]\w*)(?:<.*>)?$');
  static final _separator = RegExp(r'\s+/\s+');

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!documentRuleApplies(
      context,
      configured: parametersSet(context, _defaults),
    )) {
      return const [];
    }
    final pkg = _packageDir(context);
    final repo = repositoryRoot(pkg);
    final kinds = DeclarationKinds.of(
      libFoldersBelow([
        for (final r in stringList(context.parameters['repositories'], ['.']))
          p.normalize(p.join(repo, r)),
      ]),
    ).kinds;
    final excluded = [
      for (final e in stringList(context.parameters['exclude'], const []))
        fromPackage(context, e),
    ];
    final out = <RuleFinding>[];
    for (final doc in _documents(context, const ['doc/*.md'])) {
      if (excluded.any((e) => doc == e || doc.startsWith('$e/'))) continue;
      final text = _text(context, doc);
      if (text == null) continue;
      out.addAll(audit(doc, text, kinds));
    }
    return out;
  }

  /// The faults of one document's Kind tables against [kinds].
  static List<RuleFinding> audit(
    String file,
    String text,
    Map<String, String> kinds,
  ) {
    final out = <RuleFinding>[];
    var inTable = false;
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_header.hasMatch(line)) {
        inTable = true;
        continue;
      }
      if (!inTable) continue;
      if (!line.startsWith('|')) {
        inTable = false;
        continue;
      }
      if (_tableRule.hasMatch(line)) continue;
      final m = _row.firstMatch(line);
      if (m == null) continue;
      final symbols = symbolsOf(m[1]!);
      final claimed = _unquote(m[2]!.trim());
      if (symbols == null) {
        out.add(
          RuleFinding(
            'docs.kinds.unnamed',
            'the row\'s first cell `${m[1]!.trim()}` names no symbol, so its '
                'kind cannot be checked: name the symbols, or move the prose '
                'out of the table',
            file: file,
            line: i + 1,
            evidence: m[1]!.trim(),
          ),
        );
        continue;
      }
      final actuals = [for (final s in symbols) s == null ? null : kinds[s]];
      if (actuals.every((a) => a == null)) continue;
      final claims = [
        for (final c in claimed.split(_separator)) _unquote(c.trim()),
      ];
      if (covers(claims, actuals)) continue;
      final shown = symbols.length > 1
          ? symbols.map((s) => s ?? '?').join(' / ')
          : symbols.single ?? '?';
      out.add(
        RuleFinding(
          'docs.kinds.wrong',
          '`$shown` is listed as `$claimed`; Dart declares '
              '`${actuals.map((a) => a ?? '?').join(' / ')}`',
          file: file,
          line: i + 1,
          evidence: shown,
        ),
      );
    }
    return out;
  }

  static String _unquote(String s) {
    var t = s;
    while (t.startsWith('`')) {
      t = t.substring(1);
    }
    while (t.endsWith('`')) {
      t = t.substring(0, t.length - 1);
    }
    return t;
  }

  /// The plural a cell writes for several symbols of one kind.
  static String plural(String kind) =>
      kind.endsWith('class') ? '${kind}es' : '${kind}s';

  /// The symbols a first cell names, in order (a member span as null), or
  /// null for a prose cell.
  static List<String?>? symbolsOf(String cell) {
    final spans = [for (final m in _codeSpan.allMatches(cell)) m[1]!];
    if (spans.isNotEmpty) {
      return [for (final s in spans) _topLevel.firstMatch(s.trim())?.group(1)];
    }
    final bare = _bare.firstMatch(cell.trim());
    return bare == null ? null : [bare[1]];
  }

  /// Whether [claims], in order, describe [actuals]; an unknown symbol
  /// (null) agrees with whatever claim covers it.
  static bool covers(List<String> claims, List<String?> actuals) {
    final known = {for (final a in actuals) ?a};
    if (claims.length == 1 && known.length == 1) {
      final kind = known.single;
      return claims.single == kind || claims.single == plural(kind);
    }
    bool fits(String claim, List<String?> run) {
      final k = {for (final a in run) ?a};
      if (k.length > 1) return false;
      final kind = k.isEmpty ? null : k.single;
      if (run.length == 1) {
        return kind == null || claim == kind || claim == plural(kind);
      }
      return kind == null || claim == plural(kind);
    }

    bool match(int ci, int ai) {
      if (ci == claims.length) return ai == actuals.length;
      for (var end = ai + 1; end <= actuals.length; end++) {
        if (fits(claims[ci], actuals.sublist(ai, end)) && match(ci + 1, end)) {
          return true;
        }
      }
      return false;
    }

    return match(0, 0);
  }
}

// ---------------------------------------------------------------------------
// docs.module-dependencies
// ---------------------------------------------------------------------------

/// `docs.module-dependencies`.
class ModuleDependenciesRule extends CheckRule {
  const ModuleDependenciesRule();

  @override
  String get id => 'docs.module-dependencies';

  @override
  int get version => 1;

  @override
  String get title =>
      'A module document\'s Dependencies table is the module\'s imports';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a dependency table is wholly '
      'derivable from the source and goes stale quietly, an import added '
      'changing nothing a reader sees (tom_core\'s '
      'check_module_dependencies.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// A forwarding library is read in the package it forwards to: never
  /// cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'lib/**', 'doc/**'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'modules',
      defaultValue: null,
      levels: _levels,
      description:
          'Where the modules and their documents are: `{root: <folder '
          'holding the module folders, e.g. lib/src/tombase>, document: '
          '<path with {m} for the module, e.g. doc/{m}.md>}`; the rule is on '
          'with it.',
    ),
  ];

  static const heading = '## Dependencies';
  static const header = '| Dependency | Kind | Imported by | For |';
  static const maxListed = 6;
  static const _kindOrder = {'dart': 0, 'package': 1, 'module': 2};
  static final _generated = RegExp(r'\.(reflection|versioner|g)\.dart$');
  static final _import = RegExp(
    r"^\s*(?:import|export)\s+'([^']+)'",
    multiLine: true,
  );
  static final _anyHeading = RegExp(r'^#{1,6}\s');
  static final _separator = RegExp(r'^-+$');
  static final _backticked = RegExp(r'`([\w./:]+)`');
  static final _link = RegExp(r'\]\(([^)]+)\)');
  static final _counted = RegExp(r'^(\d+) of (\d+) files$');

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final modules = context.parameters['modules'];
    if (modules is! Map) return const [];
    final pkg = _packageDir(context);
    final root = p.join(pkg, '${modules['root'] ?? 'lib/src'}');
    final pattern = '${modules['document'] ?? 'doc/{m}.md'}';
    if (!Directory(root).existsSync()) return const [];
    final out = <RuleFinding>[];
    final dirs = Directory(root).listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in dirs) {
      final doc = p.join(pkg, pattern.replaceAll('{m}', p.basename(d.path)));
      out.addAll(auditModule(context, pkg, root, d.path, doc));
    }
    return out;
  }

  static List<String> _moduleFiles(String mdir) => [
    for (final f in Directory(mdir).listSync(recursive: true))
      if (f is File &&
          f.path.endsWith('.dart') &&
          !_generated.hasMatch(p.basename(f.path)))
        p.split(p.relative(f.path, from: mdir)).join('/'),
  ]..sort();

  /// `key -> (kind, importing files)`, keyed as a row names it.
  static Map<String, (String, Set<String>)> dependencies(
    String pkg,
    String root,
    String mdir,
  ) {
    final found = <String, (String, Set<String>)>{};
    final src = p.normalize(root);
    for (final rel in _moduleFiles(mdir)) {
      final path = p.join(mdir, rel);
      final source = p.normalize(moduleSource(path, pkg));
      // The source root of the file actually read: as deep above it as the
      // file lies below the module root.
      var here = source;
      for (var i = 0; i < p.split(p.relative(path, from: src)).length; i++) {
        here = p.dirname(here);
      }
      for (final m in _import.allMatches(File(source).readAsStringSync())) {
        final uri = m[1]!;
        String key, kind;
        if (uri.startsWith('dart:')) {
          (key, kind) = (uri, 'dart');
        } else if (uri.startsWith('package:')) {
          (key, kind) = (
            uri.substring('package:'.length).split('/').first,
            'package',
          );
        } else {
          final target = p.normalize(p.join(p.dirname(source), uri));
          if (!p.isWithin(here, target)) continue;
          final first = p.split(p.relative(target, from: here)).first;
          if (first == p.basename(mdir)) continue;
          (key, kind) = (first, 'module');
        }
        found.putIfAbsent(key, () => (kind, <String>{})).$2.add(rel);
      }
    }
    return found;
  }

  static List<String>? _section(String text) {
    final lines = text.split('\n');
    final start = lines.indexOf(heading);
    if (start < 0) return null;
    var end = start + 1;
    while (end < lines.length && !_anyHeading.hasMatch(lines[end])) {
      end++;
    }
    return lines.sublist(start + 1, end);
  }

  static String? _rowKey(String cell) {
    final link = _link.firstMatch(cell);
    if (link != null) return p.basenameWithoutExtension(link[1]!);
    return _backticked.firstMatch(cell)?.group(1);
  }

  static String _list(Iterable<String> values) {
    final sorted = values.toList()..sort();
    return sorted.isEmpty ? '(none)' : sorted.join(', ');
  }

  /// The faults of one module's document.
  static List<RuleFinding> auditModule(
    RuleContext context,
    String pkg,
    String root,
    String mdir,
    String doc,
  ) {
    final name = '${p.basename(pkg)}/${p.basename(mdir)}';
    if (!File(doc).existsSync()) {
      return [
        RuleFinding(
          'docs.module-dependencies.no-document',
          'the module $name has no document, so no Dependencies section',
          file: _rootRel(context, mdir),
          evidence: name,
        ),
      ];
    }
    final file = _rootRel(context, doc);
    final text = File(doc).readAsStringSync();
    final line = _lineOf(text, '\n$heading\n');
    RuleFinding f(String code, String message, [String? evidence]) =>
        RuleFinding(
          'docs.module-dependencies.$code',
          message,
          file: file,
          line: line == null ? null : line + 1,
          evidence: evidence,
        );
    final body = _section(text);
    if (body == null) return [f('no-section', 'no `$heading` section')];
    final table = [
      for (final l in body)
        if (l.startsWith('|')) l,
    ];
    final deps = dependencies(pkg, root, mdir);
    final files = _moduleFiles(mdir);
    if (deps.isEmpty) {
      if (table.isNotEmpty) {
        return [f('shape', 'a table, but the module imports nothing')];
      }
      if (!body.any((l) => l.trim().isNotEmpty)) {
        return [
          f('shape', 'the module imports nothing and the section says nothing'),
        ];
      }
      return const [];
    }
    if (table.isEmpty || table.first != header) {
      return [f('shape', 'the section does not open with `$header`')];
    }
    final out = <RuleFinding>[];
    final rows = <String, List<String>>{};
    final order = <(int, String)>[];
    for (final l in table.skip(1)) {
      final c = rowCells(l);
      if (c.isNotEmpty && _separator.hasMatch(c.first)) continue;
      final short = l.length > 60 ? l.substring(0, 60) : l;
      if (c.length != 4) {
        out.add(
          f(
            'cells',
            'a row with ${c.length} cells where the table has four: $short',
          ),
        );
        continue;
      }
      final key = _rowKey(c.first);
      if (key == null) {
        out.add(
          f('unnamed', 'a row whose first cell names no dependency: $short'),
        );
        continue;
      }
      rows[key] = c;
      order.add((_kindOrder[c[1]] ?? 9, key));
    }
    for (final key
        in deps.keys.toSet().difference(rows.keys.toSet()).toList()..sort()) {
      out.add(
        f('missing', 'imports `$key` and the table has no row for it', key),
      );
    }
    for (final key
        in rows.keys.toSet().difference(deps.keys.toSet()).toList()..sort()) {
      out.add(
        f(
          'extra',
          'a row for `$key`, which no file in the module imports',
          key,
        ),
      );
    }
    for (final key in rows.keys.toList()..sort()) {
      final dep = deps[key];
      if (dep == null) continue;
      final c = rows[key]!;
      final (kind, importers) = dep;
      if (c[1] != kind) {
        out.add(f('kind', '`$key` is a $kind, the row says `${c[1]}`', key));
      }
      if (c[3].isEmpty) {
        out.add(
          f('for', '`$key`\'s row says nothing about what it is for', key),
        );
      }
      final counted = _counted.firstMatch(c[2]);
      if (counted != null) {
        if (int.parse(counted[1]!) != importers.length ||
            int.parse(counted[2]!) != files.length) {
          out.add(
            f(
              'count',
              '`$key` is imported by ${importers.length} of ${files.length} '
                  'files, the row says ${c[2]}',
              key,
            ),
          );
        } else if (importers.length <= maxListed) {
          out.add(
            f(
              'count',
              '`$key` has only ${importers.length} importers; name them '
                  'rather than counting them',
              key,
            ),
          );
        }
        continue;
      }
      final Set<String>? stated;
      if (c[2] == 'every file') {
        stated = files.toSet();
      } else {
        final named = {for (final m in _backticked.allMatches(c[2])) m[1]!};
        stated = named.isEmpty ? null : named;
      }
      if (stated == null) {
        out.add(f('importers', '`$key`\'s row credits no file', key));
      } else if (stated.length != importers.length ||
          !stated.containsAll(importers)) {
        out.add(
          f(
            'importers',
            '`$key` is imported by ${_list(importers)}; the row says '
                '${_list(stated)}',
            key,
          ),
        );
      } else if (importers.length > maxListed && c[2] != 'every file') {
        out.add(
          f(
            'count',
            '`$key` has ${importers.length} importers; state '
                '`${importers.length} of ${files.length} files` instead',
            key,
          ),
        );
      }
    }
    final sorted = [...order]
      ..sort((a, b) {
        final k = a.$1.compareTo(b.$1);
        return k != 0 ? k : a.$2.compareTo(b.$2);
      });
    for (var i = 0; i < order.length; i++) {
      if (order[i] != sorted[i]) {
        out.add(
          f(
            'order',
            'rows run out of order; they go dart, package, module, '
                'alphabetical within each',
          ),
        );
        break;
      }
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// docs.dependencies
// ---------------------------------------------------------------------------

/// `docs.dependencies`.
class DependenciesRule extends CheckRule {
  const DependenciesRule();

  @override
  String get id => 'docs.dependencies';

  @override
  int get version => 1;

  @override
  String get title =>
      'A package document\'s Dependencies section names every declared '
      'dependency';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a section listing what a package '
      'links and omitting what built it reads as complete and leaves a reader '
      'unable to reproduce a generated file (tom_core\'s '
      'check_doc_dependencies.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The pubspec a document names may be another package's: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml'],
    pathParameters: ['documents'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'The package documents read (files or folders of `.md`, a `*` in '
          'the last segment), relative to the package (`../` allowed). A '
          'document is a package document when its opening inventory line '
          '(`` `tom_pkg/` — … ``) names a folder with a pubspec.',
    ),
  ];

  static final packagePath = RegExp(
    r'^`(tom_\w+/[\w/]+?)/?`\s+—',
    multiLine: true,
  );
  static final _heading = RegExp(r'^(#{2,6})\s+(.*?)\s*$', multiLine: true);
  static final _codeSpan = RegExp(r'`([^`\n]+)`');
  static final _block = RegExp(r'^(\w+):\s*$');
  static final _entry = RegExp(r'^ {2}([A-Za-z_][\w-]*)\s*:');

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final docs = _documents(context, const []);
    if (docs.isEmpty) return const [];
    final pkg = _packageDir(context);
    final out = <RuleFinding>[];
    for (final doc in docs) {
      final text = _text(context, doc);
      if (text == null) continue;
      final m = packagePath.firstMatch(text);
      if (m == null) continue;
      final parts = m[1]!.split('/');
      final root = packageNamed(parts.first, pkg);
      if (root == null) continue;
      final pubspec = File(p.joinAll([root, ...parts.skip(1), 'pubspec.yaml']));
      if (!pubspec.existsSync()) continue;
      final section = dependenciesSection(text);
      if (section == null) {
        out.add(
          RuleFinding(
            'docs.dependencies.no-section',
            'the document documents ${m[1]} and has no Dependencies section',
            file: doc,
            evidence: m[1],
          ),
        );
        continue;
      }
      final documented = {
        for (final s in _codeSpan.allMatches(section.$2)) s[1]!.trim(),
      };
      for (final name in declaredDependencies(pubspec.readAsStringSync())) {
        if (documented.contains(name)) continue;
        out.add(
          RuleFinding(
            'docs.dependencies.missing',
            'the package declares `$name`, which its Dependencies section '
                'does not name',
            file: doc,
            line: section.$1,
            evidence: name,
          ),
        );
      }
    }
    return out;
  }

  /// Every name in the pubspec's `dependencies` and `dev_dependencies`, in
  /// declaration order.
  static List<String> declaredDependencies(String pubspec) {
    final names = <String>[];
    String? block;
    for (final line in pubspec.split('\n')) {
      final h = _block.firstMatch(line);
      if (h != null) {
        block = const {'dependencies', 'dev_dependencies'}.contains(h[1])
            ? h[1]
            : null;
        continue;
      }
      if (block == null) continue;
      final e = _entry.firstMatch(line);
      if (e != null && !names.contains(e[1])) names.add(e[1]!);
    }
    return names;
  }

  /// The 1-based heading line and body of the `Dependencies` section (the
  /// heading exactly that word), or null.
  static (int, String)? dependenciesSection(String text) {
    for (final h in _heading.allMatches(text)) {
      if (h[2]!.trim().toLowerCase() != 'dependencies') continue;
      final depth = h[1]!.length;
      final body = text.substring(h.end);
      final line = '\n'.allMatches(text.substring(0, h.start)).length + 1;
      for (final next in _heading.allMatches(body)) {
        if (next[1]!.length <= depth) {
          return (line, body.substring(0, next.start));
        }
      }
      return (line, body);
    }
    return null;
  }
}
