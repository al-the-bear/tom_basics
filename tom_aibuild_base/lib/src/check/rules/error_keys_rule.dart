/// `docs.error-keys` (rule class R-API): the error vocabulary a package's
/// documents state against the keys its code raises, and its suite against
/// the keys it raises.
///
/// **What counts as an error key.** The code is read in two passes. A
/// raise — a constructor whose name ends in `Exception` or `Error` and
/// whose first argument is a dotted key literal
/// (`TomException('login.error.locked', ...)`), or an `errorKey:` named
/// argument — establishes the key's *family*: its first two segments, or
/// its first when it has only two. Every other dotted literal of an
/// established family then counts too (a key handed to a result object or
/// returned by a local helper is as public as a thrown one). A segment may
/// be camelCase (`error.taxIdTaken`) or an interpolation
/// (`authentication.2fa.$type.no_service`, one raise standing for every key
/// it can produce); a literal ending in `.dart` is a file, never a key.
///
/// **Module documents** (`documents`, read for an `Error keys` section): a
/// document opening with the backticked module path
/// (`` `tom_core_server/lib/src/tomserver/file_storage/` ``) and carrying an
/// `## Error keys` section (levels 2 to 4) is a reference table a client
/// author branches on. The section's keys (backticked, with the shorthand
/// that hangs suffixes off a key — `` `oauth.provider.http_error` /
/// `malformed_json` ``) are held to the keys of every family the module
/// raises (and of every family the section names that the module's package
/// raises), searched in the package's `lib/`: a key raised and not named is
/// `absent`, a key named and not raised (nor produced by an interpolated
/// raise) is `unknown`. A dotted token of no established family is read as
/// prose (`result.error`), not as a key.
///
/// **Package documents** (`documents`, read for a package path): a document
/// whose line opens with a backticked package path and an em dash
/// (`` `tom_core_samples/advanced_app_server/` — 41 files ``) describes the
/// package; every key its `lib/`, `bin/` and `example/` can emit must be
/// named somewhere in it (`absent` only: a sample names framework keys it
/// does not raise on purpose).
///
/// **Module guides** (`modules: {root, document}`): the hand-written guide
/// of each module folder under `root` (`document` with `{m}` for the
/// module) names every key of the families the module raises, anywhere in
/// the guide (`absent` only: prose about an API is full of dotted method
/// references no shape tells from keys). A module without a guide or
/// without an error vocabulary is passed.
///
/// **Suites** (`untested`): every key the package's `lib/` and `bin/` raise
/// — comment lines dropped, so a dartdoc example raises nothing — is named
/// by some `*_test.dart` under its `test/` (or under the `test/` of a
/// package of `testedBy`); a raise only asserted by
/// `throwsA(isA<TomException>())` is no test of its key. An interpolated
/// raise is covered by a test naming any key it can produce. A key no test
/// names is `untested`, reported at its first raise.
///
/// `alsoFrom` names the packages holding part of this package's modules'
/// code (a package split in two whose files at the old paths forward to
/// the new one): a module's raises and a guide's and the package
/// document's census read the same folders in them.
///
/// The port of tom_core's `check_doc_error_keys.py`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import '../snapshot.dart';
import 'api_names_rule.dart' show documentFiles;
import 'doc_inventory_support.dart' show packageNamed;
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// A key segment: camelCase allowed, or an interpolation.
const _segment = r'(?:\$\{?\w+\}?|[a-z0-9_-][A-Za-z0-9_-]*)';

/// A dotted key: two or more segments, starting lowercase.
const _key = r'[a-z][a-z0-9_]*(?:\.' + _segment + r')+';

final _keyLiteral = RegExp('[\'"]($_key)[\'"]');

/// A raise: `SomethingException(` / `SomethingError(` with a key literal as
/// its first argument, or `errorKey:` with one.
final _raisedKey = RegExp(
  r'(?:\b[A-Za-z_][A-Za-z0-9_]*(?:Exception|Error)\(\s*|\berrorKey:\s*)'
  '[\'"]($_key)[\'"]',
);

/// A key as a document writes it in prose, a table cell or a fenced block:
/// nothing word-like before it, no letter or hyphen after it.
final _docToken = RegExp('(?<![\\w.\$])($_key)(?![\\w-])');

final _docKey = RegExp('^(?:$_key)\$');
final _docSuffix = RegExp(r'^\.?([a-z][a-z0-9_-]*)$');

/// What may stand between a key and a suffix continuing it.
final _continuation = RegExp(r'^[\s/,|]*(?:(?:and|or)[\s]*)?$');

final _sectionHeading = RegExp(r'^(#{2,4})\s+Error keys\s*$', multiLine: true);

/// A module document's module path.
final _modulePath = RegExp(r'`(tom_\w+/lib/src/[\w/]+?)/?`');

/// A package document's opening package path: the backticked path opening
/// a line, followed by the em dash introducing its file count.
final _packagePath = RegExp(r'^`(tom_\w+/[\w/]+?)/?`\s+—', multiLine: true);

final _interpolation = RegExp(r'\$\{?\w+\}?');

/// The family of [key]: its first two segments, or its first when it has
/// only two (a flat vocabulary, `file_endpoint.*`, stays one family).
String errorKeyFamily(String key) {
  final parts = key.split('.');
  return parts.length > 2 ? parts.take(2).join('.') : parts.first;
}

/// Whether [key] is one instantiation of the interpolated [pattern]
/// (`authentication.2fa.$type.no_service`).
bool errorKeyMatches(String pattern, String key) {
  final b = StringBuffer('^');
  var last = 0;
  for (final m in _interpolation.allMatches(pattern)) {
    b
      ..write(RegExp.escape(pattern.substring(last, m.start)))
      ..write('[a-z0-9_-]+');
    last = m.end;
  }
  b
    ..write(RegExp.escape(pattern.substring(last)))
    ..write(r'$');
  return RegExp(b.toString()).hasMatch(key);
}

/// The keys a Dart [source] raises (pass 1), with their offsets.
Iterable<RegExpMatch> raisedKeys(String source) =>
    _raisedKey.allMatches(source);

/// Every key the `Error keys` section of a module document [text] names, or
/// null when it has none. Read as one string, so the suffix shorthand may
/// straddle a line break.
Set<String>? documentedErrorKeys(String text) {
  final heading = _sectionHeading.firstMatch(text);
  if (heading == null) return null;
  final depth = heading.group(1)!.length;
  final after = text.substring(heading.end);
  final end = RegExp('^#{1,$depth}\\s+\\S', multiLine: true).firstMatch(after);
  final section = end == null ? after : after.substring(0, end.start);
  final keys = <String>{};
  String? prefix;
  int? previousEnd;
  for (final span in RegExp(r'`([^`]+)`').allMatches(section)) {
    final token = span.group(1)!;
    if (_docKey.hasMatch(token)) {
      keys.add(token);
      prefix = token;
    } else if (prefix != null &&
        _docSuffix.hasMatch(token) &&
        previousEnd != null &&
        _continuation.hasMatch(section.substring(previousEnd, span.start))) {
      final stem = prefix.substring(0, prefix.lastIndexOf('.'));
      keys.add('$stem.${token.startsWith('.') ? token.substring(1) : token}');
    }
    previousEnd = span.end;
  }
  return {
    for (final k in keys)
      if (!k.endsWith('.dart')) k,
  };
}

/// Every key-shaped token anywhere in [text] (a package document, a guide,
/// a test).
Set<String> errorKeysNamedIn(String text) => {
  for (final m in _docToken.allMatches(text)) m.group(1)!,
};

/// [text] with every line opening a `//` comment blanked (line numbers
/// kept): a dartdoc example raises nothing.
String _codeOf(String text) => [
  for (final line in text.split('\n'))
    line.trimLeft().startsWith('//') ? '' : line,
].join('\n');

/// `docs.error-keys`.
class ErrorKeysRule extends CheckRule {
  const ErrorKeysRule();

  static const _defaults = <String, Object?>{
    'documents': <String>[],
    'modules': null,
    'alsoFrom': <String>[],
    'testedBy': <String>[],
    'untested': null,
  };

  @override
  String get id => 'docs.error-keys';

  @override
  int get version => 1;

  @override
  String get title => 'The documented error keys are the keys the code raises';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a module\'s error keys are its '
      'public vocabulary of failure; a key raised and not documented is a '
      'branch nobody knows to write, a key documented and not raised one '
      'that can never be taken, and a key no test names a failure mode '
      'nobody checks (tom_core\'s check_doc_error_keys.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// Documents name their module's package (any package of the workspace)
  /// and forwarding packages are read: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      'pubspec.yaml',
      'lib/**',
      'bin/**',
      'example/**',
      'test/**',
      'doc/**',
    ],
    pathParameters: ['documents', 'alsoFrom', 'testedBy'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Module and package documents (files, folders, `*` in the last '
          'segment; relative to the package, `../` allowed): a module '
          'document opening with its module path and holding an `Error keys` '
          'section, or a package document opening a line with its package '
          'path and an em dash. A document names its package; one naming '
          'another package is judged against that package.',
    ),
    RuleParameter(
      'modules',
      defaultValue: null,
      levels: _levels,
      description:
          'Where the modules and their guides are: `{root: <folder holding '
          'the module folders, e.g. lib/src/tombase>, document: <path with '
          '{m} for the module, e.g. doc/{m}.md>}`; the guide check is on '
          'with it.',
    ),
    RuleParameter(
      'alsoFrom',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Folders of packages (relative to the package) holding part of '
          'this package\'s modules\' code at the same paths: their raises '
          'count for its guides and its package document.',
    ),
    RuleParameter(
      'testedBy',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Folders of packages (relative to the package) whose tests also '
          'test this package (through a re-export): the keys they name '
          'count as tested.',
    ),
    RuleParameter(
      'untested',
      defaultValue: null,
      levels: _levels,
      description:
          'The suite check (`docs.error-keys.untested`): on wherever the '
          'rule is on (default); `true` also turns the rule on for an '
          'application or a package outside the Tom names; `false` off.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final configured = parametersSet(context, _defaults);
    if (!configured && !documentRuleApplies(context, configured: false)) {
      return const [];
    }
    final run = _Run(context);
    final out = <RuleFinding>[];

    final documentSettings = stringList(
      context.parameters['documents'],
      const [],
    );
    if (documentSettings.isNotEmpty) {
      final documents = <String>{
        for (final rel in documentSettings) ...documentFiles(context, rel),
      }.toList()..sort();
      var audited = 0;
      for (final doc in documents) {
        final text = context.snapshot.text(doc);
        if (text == null) continue;
        final found =
            run.auditSection(doc, text) ?? run.auditPackageDocument(doc, text);
        if (found == null) continue;
        audited++;
        out.addAll(found);
      }
      if (audited == 0) {
        out.add(
          RuleFinding(
            'docs.error-keys.unread',
            'none of the documents (${documentSettings.join(', ')}) states '
                'an error vocabulary: no `Error keys` section of a module '
                'and no package path line was found',
            evidence: documentSettings.join(', '),
          ),
        );
      }
    }

    final modules = context.parameters['modules'];
    if (modules is Map) {
      out.addAll(
        run.auditGuides(
          '${modules['root'] ?? 'lib/src'}',
          '${modules['document'] ?? 'doc/{m}.md'}',
        ),
      );
    }

    if (context.parameters['untested'] != false) {
      out.addAll(run.auditTests());
    }
    return out;
  }
}

/// One check of one package: its folders and the texts read.
class _Run {
  _Run(this.context)
    : snapshot = context.snapshot,
      packageDir = p.normalize(context.snapshot.absolute(context.scope.path)) {
    alsoFrom = [
      for (final rel in stringList(context.parameters['alsoFrom'], const []))
        if (Directory(p.normalize(p.join(packageDir, rel))).existsSync())
          p.normalize(p.join(packageDir, rel)),
    ];
    testedBy = [
      for (final rel in stringList(context.parameters['testedBy'], const []))
        p.normalize(p.join(packageDir, rel)),
    ];
  }

  final RuleContext context;
  final ScopeSnapshot snapshot;
  final String packageDir;
  late final List<String> alsoFrom;
  late final List<String> testedBy;
  final Map<String, List<String>> _sources = {};
  final Map<String, Set<String>> _families = {};

  String _rootRel(String abs) =>
      p.split(p.relative(abs, from: snapshot.tomRoot)).join('/');

  /// The hand-written Dart files at or below the folder [abs], Tom-root
  /// relative (reflection seeds left out).
  List<String> _dartFiles(String abs) {
    if (!Directory(abs).existsSync()) return const [];
    return [
      for (final f in listScopeFiles(snapshot.tomRoot, abs))
        if (f.endsWith('.dart') && !f.endsWith('.reflection.dart')) f,
    ];
  }

  List<String> _sourcesOf(List<String> roots) => [
    for (final root in roots)
      ..._sources.putIfAbsent(
        root,
        () => [for (final f in _dartFiles(root)) ?snapshot.text(f)],
      ),
  ];

  /// The families [roots] establish by raising them.
  Set<String> _raisedFamilies(List<String> roots) => _families.putIfAbsent(
    roots.join('|'),
    () => {
      for (final text in _sourcesOf(roots))
        for (final m in raisedKeys(text)) errorKeyFamily(m.group(1)!),
    },
  );

  /// The `(keys, patterns)` of [families] anywhere in [roots].
  (Set<String>, Set<String>) _census(List<String> roots, Set<String> families) {
    final keys = <String>{};
    final patterns = <String>{};
    for (final text in _sourcesOf(roots)) {
      for (final m in _keyLiteral.allMatches(text)) {
        final key = m.group(1)!;
        if (key.endsWith('.dart') || !families.contains(errorKeyFamily(key))) {
          continue;
        }
        (key.contains(r'$') ? patterns : keys).add(key);
      }
    }
    return (keys, patterns);
  }

  /// [path] and, for a path inside this package, the same path in each
  /// package of `alsoFrom` where it exists.
  List<String> _counterparts(String path) {
    final found = [path];
    if (!p.isWithin(packageDir, path)) return found;
    final relative = p.relative(path, from: packageDir);
    for (final other in alsoFrom) {
      final counterpart = p.join(other, relative);
      if (FileSystemEntity.typeSync(counterpart) !=
          FileSystemEntityType.notFound) {
        found.add(counterpart);
      }
    }
    return found;
  }

  /// The folder of the package (or folder of packages) a document names:
  /// one holding a `pubspec.yaml`, or packages directly below it.
  String? _named(String name) {
    final found = packageNamed(name, packageDir);
    if (found == null) return null;
    if (File(p.join(found, 'pubspec.yaml')).existsSync()) return found;
    final dir = Directory(found);
    final holdsPackages = dir
        .listSync(followLinks: false)
        .any(
          (e) =>
              e is Directory &&
              File(p.join(e.path, 'pubspec.yaml')).existsSync(),
        );
    return holdsPackages ? found : null;
  }

  /// [relative] (`<package>/<path>`, as a document names it) absolute, or
  /// null when its package is not found.
  String? _at(String relative) {
    final parts = relative.split('/');
    final package = _named(parts.first);
    if (package == null) return null;
    return p.normalize(p.joinAll([package, ...parts.skip(1)]));
  }

  static int _lineAt(String text, int offset) =>
      '\n'.allMatches(text.substring(0, offset)).length + 1;

  /// The faults of a module document's `Error keys` section; null when it
  /// names no module or has no such section.
  List<RuleFinding>? auditSection(String doc, String text) {
    final moduleMatch = _modulePath.firstMatch(text);
    if (moduleMatch == null) return null;
    final relative = moduleMatch.group(1)!;
    final module = _at(relative);
    if (module == null || !Directory(module).existsSync()) return null;
    final project = _at(relative.split('/').take(2).join('/'))!;
    final heading = _sectionHeading.firstMatch(text);
    var listed = documentedErrorKeys(text);
    if (listed == null || heading == null) return null;

    final moduleRoots = [module];
    final projectRoots = [project];
    final families = {
      ..._raisedFamilies(moduleRoots),
      ...{
        for (final k in listed) errorKeyFamily(k),
      }.intersection(_raisedFamilies(projectRoots)),
    };
    final (keys, patterns) = _census(projectRoots, families);
    listed = {
      for (final k in listed)
        if (families.contains(errorKeyFamily(k))) k,
    };
    final line = _lineAt(text, heading.start);
    final out = <RuleFinding>[];
    for (final key in (keys.difference(listed).toList()..sort())) {
      out.add(
        RuleFinding(
          'docs.error-keys.absent',
          '`$key` is raised (`$relative`), but the Error keys section does '
              'not name it',
          file: doc,
          line: line,
          evidence: key,
        ),
      );
    }
    for (final key in (listed.difference(keys).toList()..sort())) {
      if (patterns.any((pattern) => errorKeyMatches(pattern, key))) continue;
      final at = text.indexOf(key, heading.start);
      out.add(
        RuleFinding(
          'docs.error-keys.unknown',
          'the Error keys section names `$key`, which the code '
              '(`${relative.split('/').take(2).join('/')}`) does not raise',
          file: doc,
          line: at < 0 ? line : _lineAt(text, at),
          evidence: key,
        ),
      );
    }
    return out;
  }

  /// The faults of a package document (`absent` only); null when it names
  /// no package or its package raises nothing.
  List<RuleFinding>? auditPackageDocument(String doc, String text) {
    final packageMatch = _packagePath.firstMatch(text);
    if (packageMatch == null) return null;
    final package = _at(packageMatch.group(1)!);
    if (package == null ||
        !File(p.join(package, 'pubspec.yaml')).existsSync()) {
      return null;
    }
    final own = p.equals(package, packageDir);
    final roots = [
      for (final folder in const ['lib', 'bin', 'example'])
        if (Directory(p.join(package, folder)).existsSync())
          ...(own
              ? _counterparts(p.join(package, folder))
              : [p.join(package, folder)]),
    ];
    final families = _raisedFamilies(roots);
    if (families.isEmpty) return null;
    final (keys, _) = _census(roots, families);
    final named = {
      for (final k in errorKeysNamedIn(text))
        if (families.contains(errorKeyFamily(k))) k,
    };
    final line = _lineAt(text, packageMatch.start);
    return [
      for (final key in (keys.difference(named).toList()..sort()))
        RuleFinding(
          'docs.error-keys.absent',
          '`$key` is raised in `${packageMatch.group(1)}`, but its package '
              'document never names it',
          file: doc,
          line: line,
          evidence: key,
        ),
    ];
  }

  /// The faults of the module guides (`absent` only).
  List<RuleFinding> auditGuides(String root, String pattern) {
    final modulesDir = Directory(p.join(packageDir, root));
    if (!modulesDir.existsSync()) return const [];
    final dirs = modulesDir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final project = _counterparts(p.join(packageDir, 'lib'));
    final out = <RuleFinding>[];
    for (final d in dirs) {
      final name = p.basename(d.path);
      final guide = p.join(packageDir, pattern.replaceAll('{m}', name));
      if (!File(guide).existsSync()) continue;
      final families = _raisedFamilies(_counterparts(p.normalize(d.path)));
      if (families.isEmpty) continue;
      final (keys, _) = _census(project, families);
      if (keys.isEmpty) continue;
      final text = snapshot.text(_rootRel(guide)) ?? '';
      final named = {
        for (final k in errorKeysNamedIn(text))
          if (families.contains(errorKeyFamily(k))) k,
      };
      for (final key in (keys.difference(named).toList()..sort())) {
        out.add(
          RuleFinding(
            'docs.error-keys.absent',
            '`$key` is raised by the module $name, but its guide never '
                'names it',
            file: _rootRel(guide),
            evidence: key,
          ),
        );
      }
    }
    return out;
  }

  /// The keys the package's `lib/` and `bin/` raise that no test names.
  List<RuleFinding> auditTests() {
    final sites = <String, (String, int)>{};
    for (final folder in const ['lib', 'bin']) {
      for (final f in _dartFiles(p.join(packageDir, folder))) {
        final raw = snapshot.text(f);
        if (raw == null) continue;
        final text = _codeOf(raw);
        for (final m in raisedKeys(text)) {
          sites.putIfAbsent(m.group(1)!, () => (f, _lineAt(text, m.start)));
        }
      }
    }
    if (sites.isEmpty) return const [];
    final named = <String>{};
    for (final package in [packageDir, ...testedBy]) {
      for (final f in _dartFiles(p.join(package, 'test'))) {
        if (!f.endsWith('_test.dart')) continue;
        named.addAll(errorKeysNamedIn(snapshot.text(f) ?? ''));
      }
    }
    final out = <RuleFinding>[];
    for (final key in (sites.keys.toList()..sort())) {
      final covered = key.contains(r'$')
          ? named.any((name) => errorKeyMatches(key, name))
          : named.contains(key);
      if (covered) continue;
      final (file, line) = sites[key]!;
      out.add(
        RuleFinding(
          'docs.error-keys.untested',
          '`$key` is raised, but no test of the package names it',
          file: file,
          line: line,
          evidence: key,
        ),
      );
    }
    return out;
  }
}
