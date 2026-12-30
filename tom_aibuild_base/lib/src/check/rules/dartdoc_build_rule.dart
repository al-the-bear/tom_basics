/// `dartdoc.build`: `dart doc` builds a Dart package's API documentation
/// silently, and every link its doc-comment prose renders lands in a package
/// the writing package depends on. Ported from tom_core's
/// `tool/check_dartdoc_build.py` and its link reader `tool/dartdoc_links.py`.
///
/// **The defect.** A dartdoc reference that does not resolve renders as
/// literal brackets: nothing fails where it is written, and the reader sees
/// `[TomAuthState]` as text. `dart doc` is the one tool that says so, and it
/// judges exactly the published surface (what the package's libraries
/// export), where a reference either resolves for the reader or does not.
/// **Every warning and every error counts**: a build that is allowed to say
/// one thing is a build nobody reads.
///
/// **A silent build is necessary, not sufficient.** `dart doc` resolves a
/// reference by walking outward until something answers, and an answer is
/// no warning: `[hash]`, written for a record's own field, bound to
/// `vector_math`'s deprecated `hash` library (a transitive dependency the
/// package never names) and rendered a live link with zero warnings. So the
/// rendered prose is read before the pages are deleted: every link in
/// doc-comment prose (a page's `<section class="desc markdown">` and the
/// member summaries' `<dd>`; signatures are the code's claim, not the
/// author's, and are not read) into a hosted package's pages
/// (`https://pub.dev/documentation/<package>/`) must go to the package
/// itself, a direct dependency (`dependencies:` of the pubspec), a package a
/// direct dependency re-exports from its `lib/` (transitively), or a package
/// of the parameter `allow`. A package whose pages render no doc prose at all
/// is reported not measured rather than passed: a reader that stopped
/// matching dartdoc's markup would otherwise pass everything.
///
/// **Where it builds.** Into `<package>/.dart_tool/buildkit/dartdoc/out`,
/// never `doc/`; the pages are deleted once read and the build's log is kept
/// beside them (`dartdoc.log`) so a finding can be read after the run.
///
/// **Opt-in** (parameter `enabled`): a build takes ten to thirty seconds a
/// package and a package is switched on only once it is silent, so that a
/// backlog is fixed rather than pinned. The verdict depends on the
/// dependencies' code and the pub.dev documentation layout, so it is never
/// cached.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import '../snapshot.dart' show ScopeSnapshot;
import 'package_docs.dart' show stringList;
import 'rule_process.dart';

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// A link into a hosted package's API pages: the package and the link's
/// inner HTML.
final _packageLink = RegExp(
  r'<a\b[^>]*href="https://pub\.dev/documentation/([A-Za-z0-9_]+)/[^"]*"'
  r'[^>]*>(.*?)</a>',
  dotAll: true,
);

/// The two places dartdoc renders doc-comment prose.
final _proseBlock = RegExp(
  r'<section class="desc markdown">(.*?)</section>|<dd\b[^>]*>(.*?)</dd>',
  dotAll: true,
);

/// `export 'package:<name>/...'`: the re-export a dependency makes on its
/// consumers' behalf.
final _export = RegExp(
  r'''^\s*export\s+['"]package:([A-Za-z0-9_]+)/''',
  multiLine: true,
);

final _tag = RegExp(r'<[^>]+>');

/// The opening line of a diagnostic, and the location line after it.
final _diagnostic = RegExp(r'^\s*(warning|error):\s*(.+)$');
final _location = RegExp(r'^\s+from\s+(.+?):\s*\(file://(.+?)\)\s*$');

/// `dart doc`'s own verdict.
final _verdict = RegExp(r'^Found (\d+) warnings? and (\d+) errors?\.');

final _docLine = RegExp(r'^\s*///');

/// One diagnostic of a `dart doc` log.
typedef DartdocDiagnostic = ({
  String severity,
  String text,
  String? element,
  String? file,
  int? line,
  int? column,
});

/// What a `dart doc` log says: its diagnostics, and the counts of its
/// verdict lines (null when it printed none).
typedef DartdocLog = ({
  List<DartdocDiagnostic> diagnostics,
  int? warnings,
  int? errors,
});

/// What the link reader found in a generated documentation tree.
typedef DartdocLinkScan = ({List<String> stray, int blocks, int links});

/// `dart doc` of a Dart package is silent and its doc prose links only into
/// packages the package depends on.
class DartdocBuildRule extends CheckRule {
  const DartdocBuildRule();

  @override
  String get id => 'dartdoc.build';

  @override
  int get version => 1;

  @override
  String get title =>
      'dart doc builds the package silently and its doc links stay in its '
      'dependencies';

  @override
  String get rationale =>
      'documentation_guidelines.md: an unresolved dartdoc reference renders '
      'as literal brackets and a link dartdoc found by walking outward points '
      'into a package nobody chose; dart doc is the one tool that sees '
      'either (tom_core\'s check_dartdoc_build.py, dartdoc_links.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The build resolves against the dependencies' code and the link check
  /// reads their `lib/`: the verdict is never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      'pubspec.yaml',
      'pubspec.lock',
      '.dart_tool/package_config.json',
      'dartdoc_options.yaml',
      'README.md',
      'lib/**',
      'doc/**',
    ],
    tools: ['dart'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'enabled',
      defaultValue: false,
      levels: _levels,
      description:
          'Run the rule (opt-in: `dart doc` takes ten to thirty seconds a '
          'package; switch a package on once its build is silent).',
    ),
    RuleParameter(
      'links',
      defaultValue: true,
      levels: _levels,
      description:
          'Read the rendered doc prose for links into packages the package '
          'does not depend on (false: only the build\'s own diagnostics).',
    ),
    RuleParameter(
      'allow',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Packages a doc-prose link may go to besides the package, its '
          'direct dependencies and what they re-export.',
    ),
  ];

  /// The scratch folder of the package in [packageDir].
  static String scratchFor(String packageDir) =>
      p.join(packageDir, '.dart_tool', 'buildkit', 'dartdoc');

  // -------------------------------------------------------------------------
  // The log
  // -------------------------------------------------------------------------

  /// The diagnostics and the verdict of a `dart doc` [log]. The counts come
  /// from `dart doc`'s verdict, not from the diagnostics read: a shape this
  /// reader does not know must still be counted.
  static DartdocLog readLog(String log) {
    final lines = log.split('\n');
    final diagnostics = <DartdocDiagnostic>[];
    int? warnings;
    int? errors;
    for (var i = 0; i < lines.length; i++) {
      final verdict = _verdict.firstMatch(lines[i].trim());
      if (verdict != null) {
        warnings = (warnings ?? 0) + int.parse(verdict[1]!);
        errors = (errors ?? 0) + int.parse(verdict[2]!);
        continue;
      }
      final m = _diagnostic.firstMatch(lines[i]);
      if (m == null) continue;
      String? element;
      String? file;
      int? line;
      int? column;
      final place = i + 1 < lines.length
          ? _location.firstMatch(lines[i + 1])
          : null;
      if (place != null) {
        element = place[1];
        final at = RegExp(
          r'^(.*?)(?::(\d+))?(?::(\d+))?$',
        ).firstMatch(place[2]!)!;
        file = at[1];
        line = at[2] == null ? null : int.parse(at[2]!);
        column = at[3] == null ? null : int.parse(at[3]!);
      }
      diagnostics.add((
        severity: m[1]!,
        text: m[2]!.trim(),
        element: element,
        file: file,
        line: line,
        column: column,
      ));
    }
    return (diagnostics: diagnostics, warnings: warnings, errors: errors);
  }

  // -------------------------------------------------------------------------
  // The links
  // -------------------------------------------------------------------------

  /// Each resolved package's root folder, from the package's
  /// `.dart_tool/package_config.json`.
  static Map<String, String> packageRoots(String packageDir) {
    final config = File(
      p.join(packageDir, '.dart_tool', 'package_config.json'),
    );
    final roots = <String, String>{};
    final Object? data;
    try {
      data = jsonDecode(config.readAsStringSync());
    } on Object {
      return roots;
    }
    final packages = data is Map ? data['packages'] : null;
    for (final e in packages is List ? packages : const []) {
      if (e is! Map) continue;
      final name = e['name'];
      final uri = e['rootUri'];
      if (name is! String || uri is! String) continue;
      roots[name] = p.normalize(
        Uri.file(config.path).resolve(uri).toFilePath(),
      );
    }
    return roots;
  }

  /// The names under `dependencies:` of the pubspec in [packageDir].
  static Set<String> directDependencies(String packageDir) {
    try {
      final yaml = loadYaml(
        File(p.join(packageDir, 'pubspec.yaml')).readAsStringSync(),
      );
      final deps = yaml is Map ? yaml['dependencies'] : null;
      return {
        if (deps is Map)
          for (final k in deps.keys) '$k',
      };
    } on Object {
      return {};
    }
  }

  /// The packages a doc comment of the package [name] in [packageDir] may
  /// link into: itself, its direct dependencies, every package one of those
  /// re-exports from its `lib/` (transitively), and [allow].
  static Set<String> allowedPackages(
    String packageDir,
    String name, {
    Iterable<String> allow = const [],
  }) {
    final roots = packageRoots(packageDir);
    final allowed = {name, ...allow};
    final pending = directDependencies(packageDir).toList()..sort();
    while (pending.isNotEmpty) {
      final dep = pending.removeLast();
      if (!allowed.add(dep)) continue;
      final root = roots[dep];
      final lib = root == null ? null : Directory(p.join(root, 'lib'));
      if (lib == null || !lib.existsSync()) continue;
      for (final e in lib.listSync(recursive: true, followLinks: false)) {
        if (e is! File || !e.path.endsWith('.dart')) continue;
        final String text;
        try {
          text = e.readAsStringSync();
        } on Object {
          continue;
        }
        for (final m in _export.allMatches(text)) {
          if (!allowed.contains(m[1])) pending.add(m[1]!);
        }
      }
    }
    return allowed;
  }

  /// `(stray links, prose blocks read, package links read)` over the
  /// generated tree [output]: each stray link `<page>: [text] -> <package>`,
  /// once per page, text and package (dartdoc repeats a summary on every page
  /// listing the member; one wrong reference is one fault), sorted.
  static DartdocLinkScan scan(String output, Set<String> allowed) {
    var blocks = 0;
    var links = 0;
    final found = <String>{};
    final dir = Directory(output);
    final pages = dir.existsSync()
        ? [
            for (final e in dir.listSync(recursive: true, followLinks: false))
              if (e is File && e.path.endsWith('.html')) e.path,
          ]
        : <String>[];
    pages.sort();
    for (final page in pages) {
      final String html;
      try {
        html = File(page).readAsStringSync();
      } on Object {
        continue;
      }
      for (final block in _proseBlock.allMatches(html)) {
        blocks++;
        final prose = block[1] ?? block[2] ?? '';
        for (final link in _packageLink.allMatches(prose)) {
          links++;
          final target = link[1]!;
          if (allowed.contains(target)) continue;
          final text = link[2]!.replaceAll(_tag, '').trim();
          final where = p.split(p.relative(page, from: output)).join('/');
          found.add('$where: [$text] -> $target');
        }
      }
    }
    return (stray: found.toList()..sort(), blocks: blocks, links: links);
  }

  /// The stray link [entry]'s parts: page, text, package.
  static (String, String, String)? strayParts(String entry) {
    final m = RegExp(r'^(.*?): \[(.*)\] -> (\w+)$').firstMatch(entry);
    return m == null ? null : (m[1]!, m[2]!, m[3]!);
  }

  // -------------------------------------------------------------------------
  // The rule
  // -------------------------------------------------------------------------

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final snapshot = context.snapshot;
    final scopePath = context.scope.path;
    final pkg = snapshot.absolute(scopePath);
    final pubspec = File(p.join(pkg, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return const [];
    if (!dartPackageResolved(pkg)) {
      return [
        RuleFinding(
          'dartdoc.build.not-resolved',
          'the package has no resolved dependencies '
              '(.dart_tool/package_config.json): its documentation cannot be '
              'built',
          file: '$scopePath/pubspec.yaml',
          repeat: 'cd $scopePath && dart pub get',
        ),
      ];
    }
    final name =
        RegExp(
          r'''^name:\s*['"]?([A-Za-z0-9_]+)''',
          multiLine: true,
        ).firstMatch(pubspec.readAsStringSync())?.group(1) ??
        p.basename(pkg);

    final scratch = scratchFor(pkg);
    final output = p.join(scratch, 'out');
    final outDir = Directory(output);
    if (outDir.existsSync()) outDir.deleteSync(recursive: true);
    outDir.createSync(recursive: true);
    final run = await runTool('dart', [
      'doc',
      '--output',
      output,
    ], workingDirectory: pkg);
    if (run.missing) {
      outDir.deleteSync(recursive: true);
      return [RuleFinding('dartdoc.build.no-tool', 'dart: ${run.stderr}')];
    }
    final log = '${run.stdout}${run.stderr}';
    final logFile = p.join(scratch, 'dartdoc.log');
    File(logFile).writeAsStringSync(log);
    final logRel = rootRelative(snapshot.tomRoot, pkg, logFile);

    final links = context.parameters['links'] != false;
    DartdocLinkScan? scanned;
    if (links) {
      scanned = scan(
        output,
        allowedPackages(
          pkg,
          name,
          allow: stringList(context.parameters['allow'], const []),
        ),
      );
    }
    outDir.deleteSync(recursive: true);
    return judge(
      snapshot: snapshot,
      scopePath: scopePath,
      name: name,
      log: log,
      exitCode: run.exitCode,
      logRel: logRel,
      scanned: scanned,
    );
  }

  /// The findings for one build of the package at [scopePath] (named
  /// [name]): its [log] and [exitCode], the log's place [logRel], and the
  /// link reader's [scanned] result (null when links are not read).
  static List<RuleFinding> judge({
    required ScopeSnapshot snapshot,
    required String scopePath,
    required String name,
    required String log,
    required int exitCode,
    required String logRel,
    DartdocLinkScan? scanned,
  }) {
    final pkg = snapshot.absolute(scopePath);
    final repeat =
        'cd $scopePath && dart doc --output .dart_tool/buildkit/'
        'dartdoc/out';
    final findings = <RuleFinding>[];
    final read = readLog(log);
    if (exitCode != 0 && (read.warnings ?? 0) + (read.errors ?? 0) == 0) {
      // The build did not complain, it failed, somewhere this reader does
      // not read: the log, not a clean verdict.
      return [
        RuleFinding(
          'dartdoc.build.failed',
          'dart doc failed (exit $exitCode); the log is $logRel:\n'
              '${tail(log, 12)}',
          file: '$scopePath/pubspec.yaml',
          repeat: repeat,
        ),
      ];
    }
    if (read.warnings == null) {
      return [
        RuleFinding(
          'dartdoc.build.failed',
          'dart doc printed no verdict (`Found N warnings and M errors.`); '
              'the log is $logRel:\n${tail(log, 12)}',
          file: '$scopePath/pubspec.yaml',
          repeat: repeat,
        ),
      ];
    }
    for (final d in read.diagnostics) {
      findings.add(
        RuleFinding(
          'dartdoc.build.${d.severity}',
          'dart doc: ${d.text}'
              '${d.element == null ? '' : ' (from ${d.element})'}',
          file: d.file == null
              ? '$scopePath/pubspec.yaml'
              : rootRelative(snapshot.tomRoot, pkg, d.file!),
          line: d.line,
          column: d.column,
          evidence: d.text,
          repeat: repeat,
        ),
      );
    }
    final warningsRead = read.diagnostics
        .where((d) => d.severity == 'warning')
        .length;
    final errorsRead = read.diagnostics.length - warningsRead;
    if (read.warnings! > warningsRead || read.errors! > errorsRead) {
      findings.add(
        RuleFinding(
          'dartdoc.build.unread',
          'dart doc reported ${read.warnings} warning(s) and ${read.errors} '
              'error(s), $warningsRead and $errorsRead of them in a shape '
              'this rule reads; the log is $logRel',
          file: '$scopePath/pubspec.yaml',
          evidence: '${read.warnings}/${read.errors}',
          repeat: repeat,
        ),
      );
    }
    if (scanned != null) {
      if (scanned.blocks == 0) {
        findings.add(
          RuleFinding(
            'dartdoc.build.not-measured',
            'no doc-comment prose was found in the generated pages, so no '
                'link was judged: the package documents nothing, or dartdoc '
                'renders its prose in markup this rule does not read',
            file: '$scopePath/pubspec.yaml',
            repeat: repeat,
          ),
        );
      }
      final sources = _docSources(snapshot);
      for (final entry in scanned.stray) {
        final (page, text, target) = strayParts(entry)!;
        final at = _locate(sources, text);
        findings.add(
          RuleFinding(
            'dartdoc.build.stray-link',
            'the doc prose of $page links [$text] into $target, a package '
                '$name does not depend on (dart doc bound the reference by '
                'walking outward): name the intended element, or put it in '
                'backticks',
            file: at?.$1 ?? '$scopePath/pubspec.yaml',
            line: at?.$2,
            evidence: entry,
            repeat: repeat,
          ),
        );
      }
    }
    return findings;
  }

  /// The package's library sources with their text.
  static List<(String, String)> _docSources(ScopeSnapshot snapshot) {
    final out = <(String, String)>[];
    for (final rel in snapshot.glob('lib/**.dart')) {
      final text = snapshot.text(rel);
      if (text != null) out.add((rel, text));
    }
    return out;
  }

  /// The first doc-comment line of [sources] writing `[text]`: where a
  /// stray link most likely comes from.
  static (String, int)? _locate(List<(String, String)> sources, String text) {
    final needle = '[$text]';
    for (final (rel, source) in sources) {
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (_docLine.hasMatch(lines[i]) && lines[i].contains(needle)) {
          return (rel, i + 1);
        }
      }
    }
    return null;
  }
}
