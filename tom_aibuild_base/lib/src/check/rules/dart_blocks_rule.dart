/// `docs.dart-blocks` (R-API): every ```dart fence of a package's documents
/// is run through the Dart analyzer, in a generated scratch package that
/// depends on the package.
///
/// The defect it exists for is invisible to review: a sample that reads
/// correctly and does not compile (an elided `[...]` in argument position, a
/// class declared twice in one block, a method the framework does not have).
/// Nothing but a compiler finds those.
///
/// - Rule A, it must parse: a block has to be valid Dart in one of the
///   contexts a sample can occupy, tried in [DartBlocksRule.wrappers] order
///   (`mixed`: declarations at top level and statements in an async
///   function; `top`; `fn`; `member`; `expr`; `annotation`). One success is
///   enough (`docs.dart-blocks.parse`).
/// - Rule B, every framework name it uses must resolve: a sample may invent
///   `Person` or `settings`, but a name beginning `Tom` / `tom` claims the
///   framework has it; so does an argument-shape error in a call to a `Tom*`
///   callee, and a lowercase method or getter called through an implicit
///   `this` inside a class whose supertypes name a `Tom*` type
///   ([DartBlocksRule.claimsFramework]; `docs.dart-blocks.framework`, one
///   finding per diagnostic).
/// - Rule C, a ```` ```dart complete```` fence is judged by every diagnostic
///   (`docs.dart-blocks.complete`).
/// - Rule D, a ```` ```dart intended```` fence sketches something unbuilt: it
///   must parse and name at least one framework symbol that does not resolve
///   (`docs.dart-blocks.intended`).
/// - Rule E, a ```` ```dart quote```` fence quotes a declaration abridged:
///   every public member it declares directly inside a quoted `Tom*` class or
///   mixin, and every `Tom*` supertype it quotes, is probed against the real
///   type (`docs.dart-blocks.quote`).
///
/// The documents' elision conventions (`{ ... }`, `// ...`) are translated
/// ([DartBlocksRule.desugar]), a block's own imports are hoisted, and a block
/// importing a package outside its context barrels is skipped. The context
/// barrels ([DartBlocksRule.contextPackages]): the package's own barrel (an
/// application without one reads its `tom_*` dependencies' barrels), the
/// kernel's when it depends on `tom_core_kernel` (with
/// `tom_core_kernel_io.dart` unless it depends on Flutter), and
/// `package:material_ui/material_ui.dart` when it depends on Flutter.
///
/// The documents read: `doc/**.md`, the package's `*.md` and `lib/**.md`,
/// without the `exclude` parameter's paths (default `doc/api`, the generated
/// API summaries, whose signatures `docs.api-signatures` compares).
///
/// The scratch package is `<package>/.dart_tool/buildkit/doc_dart_blocks/`;
/// after a run it holds exactly the samples that failed, the evidence a
/// finding names. The port of tom_core's `check_doc_dart_blocks.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures, runTool, tail;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// One ```dart fence: its first content line (1-based), its body, and the
/// marker of its info string ([DartBlocksRule.complete],
/// [DartBlocksRule.intended], [DartBlocksRule.quote]) or null.
typedef DartFence = ({int line, String body, String? marker});

/// An analyzer diagnostic, as `dart analyze --format=json` reports it.
typedef DartDiagnostic = Map<String, Object?>;

/// A block that failed, with the diagnostics that condemned it.
class _Fault {
  _Fault(this.name, this.rule, this.wrapper, this.diagnostics);

  final String name;
  final String rule;
  final String? wrapper;
  final List<DartDiagnostic> diagnostics;
}

/// `docs.dart-blocks`.
class DartBlocksRule extends CheckRule {
  const DartBlocksRule();

  @override
  String get id => 'docs.dart-blocks';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every ```dart block of a package\'s documents parses, and its '
      'framework names resolve';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a sample that reads correctly and '
      'does not compile is invisible to review, in a document whose value is '
      'that a reader can trust it (tom_core\'s check_doc_dart_blocks.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// The samples resolve against other packages' code (the package's
  /// dependencies, the SDK, the Flutter libraries), which no glob of the
  /// package covers: the verdict is never cached. The buildkit cache would
  /// replace the script's own per-package cache only for a deterministic
  /// rule, so this rule analyzes on every run it is enabled for.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: [
      'pubspec.yaml',
      'pubspec.lock',
      '.dart_tool/package_config.json',
      'README.md',
      '*.md',
      'doc/**',
      'lib/**',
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
          'Run the rule (opt-in: it resolves the package in a scratch '
          'package and analyzes every sample, which takes a while).',
    ),
    RuleParameter(
      'exclude',
      defaultValue: ['doc/api'],
      levels: _levels,
      description:
          'Folders or files, relative to the package, whose documents are '
          'not read.',
    ),
  ];

  // -------------------------------------------------------------------------
  // Constants
  // -------------------------------------------------------------------------

  /// The contexts a block is tried in, in order; the first that parses is
  /// the one it is judged in.
  static const wrappers = [
    'mixed',
    'top',
    'fn',
    'member',
    'expr',
    'annotation',
  ];

  /// The marker that says "this fence is a whole program, judge it as one".
  static const complete = 'complete';

  /// The marker that says "this fence sketches something not built yet".
  static const intended = 'intended';

  /// The marker that says "this fence quotes a real declaration, abridged".
  static const quote = 'quote';

  /// The package whose barrel a sample may use beside its own package's.
  static const kernel = 'tom_core_kernel';

  /// The kernel's native-only entry library.
  static const kernelIo = 'package:tom_core_kernel/tom_core_kernel_io.dart';

  /// The library a Flutter package's samples are written against.
  static const materialUi = 'package:material_ui/material_ui.dart';

  /// The scratch package's pubspec.
  static String scratchPubspec(String package, String path) =>
      'name: doc_dart_blocks\n'
      'publish_to: none\n'
      'environment:\n'
      '  sdk: ^3.10.0\n'
      'dependencies:\n'
      '  $package:\n'
      '    path: $path\n';

  /// A sample is an excerpt, so it drops things a program would use.
  static const analysisOptions =
      'analyzer:\n'
      '  errors:\n'
      '    unused_import: ignore\n'
      '    unused_local_variable: ignore\n'
      '    unused_element: ignore\n'
      '    unused_field: ignore\n'
      '    dead_code: ignore\n';

  /// What a sample may reach for without saying so.
  static const preamble =
      "import 'dart:async';\n"
      "import 'dart:convert';\n"
      "import 'dart:io';\n"
      "import 'dart:math';\n"
      "import 'dart:typed_data';\n";

  // -------------------------------------------------------------------------
  // Extraction
  // -------------------------------------------------------------------------

  static final _fenceOpen = RegExp(r'^\s*```dart([^\n]*)$');
  static final _fenceClose = RegExp(r'^\s*```\s*$');

  /// Every ```dart block of [text], with its first content line and the
  /// marker its info string carries.
  static List<DartFence> fencedDart(String text) {
    final lines = text.split('\n');
    final out = <DartFence>[];
    var index = 0;
    while (index < lines.length) {
      final opened = _fenceOpen.firstMatch(lines[index]);
      if (opened != null) {
        final start = index + 1;
        var end = start;
        while (end < lines.length && !_fenceClose.hasMatch(lines[end])) {
          end++;
        }
        final info = opened[1]!.trim().split(RegExp(r'\s+'));
        String? marker;
        for (final m in const [complete, intended, quote]) {
          if (info.contains(m)) {
            marker = m;
            break;
          }
        }
        out.add((
          line: start + 1,
          body: lines.sublist(start, end).join('\n'),
          marker: marker,
        ));
        index = end;
      }
      index++;
    }
    return out;
  }

  /// The Markdown files of [packageDir] the rule reads, absolute and in a
  /// stable order: `doc/**.md`, `*.md` and `lib/**.md`, without those at or
  /// below an [exclude] path (relative to the package).
  static List<String> documents(String packageDir, List<String> exclude) {
    final skipped = [
      for (final e in exclude)
        p.split(p.normalize(e)).where((s) => s.isNotEmpty).toList(),
    ];
    bool excluded(String abs) {
      final parts = p.split(p.relative(abs, from: packageDir));
      return skipped.any(
        (s) =>
            s.length <= parts.length &&
            List.generate(s.length, (i) => s[i] == parts[i]).every((b) => b),
      );
    }

    List<String> walk(String dir) {
      final d = Directory(dir);
      if (!d.existsSync()) return const [];
      return [
        for (final e in d.listSync(recursive: true, followLinks: false))
          if (e is File && e.path.endsWith('.md')) e.path,
      ];
    }

    final found = <String>{
      ...walk(p.join(packageDir, 'doc')),
      for (final e in Directory(packageDir).listSync(followLinks: false))
        if (e is File && e.path.endsWith('.md')) e.path,
      ...walk(p.join(packageDir, 'lib')),
    }.where((f) => !excluded(f)).toList();
    found.sort((a, b) => _comparePaths(p.split(a), p.split(b)));
    return found;
  }

  static int _comparePaths(List<String> a, List<String> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      final c = a[i].compareTo(b[i]);
      if (c != 0) return c;
    }
    return a.length.compareTo(b.length);
  }

  // -------------------------------------------------------------------------
  // Translation
  // -------------------------------------------------------------------------

  static final _braceEllipsis = RegExp(r'\{\s*\.\.\.\s*\}');
  static final _classish = RegExp(
    r'\b(?:class|enum|mixin|extension)\b[^;{}]*$',
  );

  /// `{...}` is a body only after a parameter list, `else`, `try`, `do`, or
  /// a previous statement; elsewhere it is a collection literal.
  static final _bodyPosition = RegExp(r'(?:\)|\b(?:else|try|do)|\{|\}|;)\s*$');
  static final _importLine = RegExp(
    r'^\s*(?:import|export|part)\s+[^\n]*$',
    multiLine: true,
  );

  /// The documents' elision conventions as legal Dart: `{ ... }` becomes an
  /// empty type body or collection literal, or a function body that throws.
  static String desugar(String block) {
    final out = StringBuffer();
    var last = 0;
    for (final match in _braceEllipsis.allMatches(block)) {
      final head = block.substring(0, match.start);
      final line = head.substring(head.lastIndexOf('\n') + 1);
      final isFunctionBody =
          !_classish.hasMatch(line) && _bodyPosition.hasMatch(head.trimRight());
      out
        ..write(block.substring(last, match.start))
        ..write(isFunctionBody ? '{ throw UnimplementedError(); }' : '{}');
      last = match.end;
    }
    out.write(block.substring(last));
    return '$out';
  }

  /// A block's own directives, and its body without them.
  static (String, String) hoistImports(String body) => (
    _importLine.allMatches(body).map((m) => m[0]!).join('\n'),
    body.replaceAll(_importLine, ''),
  );

  /// Keywords that continue a construct across a closing brace.
  static final _continuation = RegExp(
    r'\s*(?://[^\n]*\n|/\*[\s\S]*?\*/|\s)*'
    r'\b(?:on|catch|finally|else|while)\b',
  );

  /// [source] split into its top-level chunks: each ends at a `;` outside
  /// any bracket, or at the `}` closing a top-level construct unless a
  /// continuation keyword follows. Strings and comments are skipped.
  static List<String> chunks(String source) {
    final out = <String>[];
    var depth = 0;
    var start = 0;
    var index = 0;
    final size = source.length;
    while (index < size) {
      final char = source[index];
      final pair = source.substring(index, (index + 2).clamp(0, size));
      if (pair == '//') {
        index = source.indexOf('\n', index);
        if (index < 0) break;
        continue;
      }
      if (pair == '/*') {
        final end = source.indexOf('*/', index + 2);
        index = end < 0 ? size : end + 2;
        continue;
      }
      if (char == "'" || char == '"') {
        final triple = source.substring(index, (index + 3).clamp(0, size));
        if (triple == "'''" || triple == '"""') {
          final end = source.indexOf(triple, index + 3);
          index = end < 0 ? size : end + 3;
          continue;
        }
        index++;
        while (index < size && source[index] != char) {
          index += source[index] == r'\' ? 2 : 1;
        }
        index++;
        continue;
      }
      if ('([{'.contains(char)) {
        depth++;
      } else if (')]}'.contains(char)) {
        depth--;
        if (depth == 0 &&
            char == '}' &&
            _continuation.matchAsPrefix(source, index + 1) == null) {
          out.add(source.substring(start, index + 1));
          start = index + 1;
        }
      } else if (char == ';' && depth == 0) {
        out.add(source.substring(start, index + 1));
        start = index + 1;
      }
      index++;
    }
    final rest = source.substring(start.clamp(0, size));
    if (rest.trim().isNotEmpty) out.add(rest);
    return out;
  }

  static final _declaration = RegExp(
    r'^\s*(?:@\w[\s\S]*?)?\s*(?:'
    r'(?:abstract|base|final|interface|sealed|mixin)\s+)*'
    r'(?:class|enum|mixin|extension|typedef)\b',
  );
  static final _topVariable = RegExp(
    r'^\s*(?:@\w[\s\S]*?\s+)?(?:final|const)\s+[^=;]*=',
  );
  static final _statementKeyword = RegExp(
    r'^\s*(?:if|for|while|switch|try|do|return|assert|catch|throw|await)\b',
  );
  static final _functionHead = RegExp(
    r'^(?:[\w<>,\s?\[\]]+\s+)?\w+\s*(?:<[^>]*>)?\s*$',
  );
  static final _functionTail = RegExp(
    r'^\s*(?:async\s*\*?|sync\s*\*)?\s*(?:\{|=>)',
  );
  static final _leadingComment = RegExp(
    r'^\s*(?://[^\n]*\n|/\*[\s\S]*?\*/\s*)+',
  );
  static final _await = RegExp(r'\bawait\b');

  /// Whether [chunk] declares a top-level function: the parameter list is
  /// found by scanning to the paren that closes the first one, and a body
  /// must follow it.
  static bool isTopFunction(String chunk) {
    final opened = chunk.indexOf('(');
    if (opened < 0 || !_functionHead.hasMatch(chunk.substring(0, opened))) {
      return false;
    }
    var depth = 0;
    for (var index = opened; index < chunk.length; index++) {
      final c = chunk[index];
      if ('([{'.contains(c)) {
        depth++;
      } else if (')]}'.contains(c)) {
        depth--;
        if (depth == 0) {
          return _functionTail.hasMatch(chunk.substring(index + 1));
        }
      }
    }
    return false;
  }

  static String _stripLeadingComments(String chunk) =>
      chunk.replaceFirst(_leadingComment, '').trim();

  /// Whether [chunk] is a `final` / `const` variable that could stand at
  /// top level.
  static bool isVariable(String chunk) {
    final stripped = _stripLeadingComments(chunk);
    return stripped.isNotEmpty &&
        !_declaration.hasMatch(stripped) &&
        !_await.hasMatch(stripped) &&
        _topVariable.hasMatch(stripped);
  }

  /// The name a variable chunk declares: the word before its `=`.
  static String? variableName(String chunk) => RegExp(
    r'^[^=]*?(\w+)\s*=',
  ).firstMatch(_stripLeadingComments(chunk))?.group(1);

  /// Whether [chunk] may stand at the top level of a library.
  static bool isDeclaration(String chunk) {
    final stripped = _stripLeadingComments(chunk);
    if (stripped.isEmpty) return true;
    if (_declaration.hasMatch(stripped)) return true;
    if (_statementKeyword.hasMatch(stripped)) return false;
    if (_await.hasMatch(stripped)) return false;
    if (_topVariable.hasMatch(stripped)) return true;
    return isTopFunction(stripped);
  }

  // -------------------------------------------------------------------------
  // Context
  // -------------------------------------------------------------------------

  static final _dependencies = RegExp(
    r'^dependencies:\n((?:[ \t].*\n|\n)*)',
    multiLine: true,
  );

  /// The `tom_*` packages a [pubspec] lists under `dependencies`.
  static List<String> tomDependencies(String pubspec) {
    final section = _dependencies.firstMatch(pubspec);
    if (section == null) return const [];
    return [
      for (final m in RegExp(
        r'^[ \t]+(tom_\w+)\s*:',
        multiLine: true,
      ).allMatches(section[1]!))
        m[1]!,
    ];
  }

  /// Whether a [pubspec] lists [dependency] under `dependencies`.
  static bool dependsOn(String pubspec, String dependency) {
    final section = _dependencies.firstMatch(pubspec);
    return section != null &&
        RegExp(
          '^[ \\t]+${RegExp.escape(dependency)}\\s*:',
          multiLine: true,
        ).hasMatch(section[1]!);
  }

  /// The folder of the package [dependency] of [packageDir]: from the
  /// package's resolved `.dart_tool/package_config.json`, else its sibling
  /// folder of that name.
  static String dependencyDir(String packageDir, String dependency) {
    final config = File(
      p.join(packageDir, '.dart_tool', 'package_config.json'),
    );
    try {
      final json = jsonDecode(config.readAsStringSync());
      for (final entry
          in (json['packages'] as List).cast<Map<String, Object?>>()) {
        if (entry['name'] != dependency) continue;
        final base = Uri.directory(p.dirname(config.path));
        return p.normalize(base.resolve('${entry['rootUri']}').toFilePath());
      }
    } on Object {
      // Not resolved, or unreadable: the sibling folder.
    }
    return p.join(p.dirname(packageDir), dependency);
  }

  /// The barrels a sample of the package [name] in [packageDir] is
  /// analyzed against, own first: a package name, or a `package:` URI.
  static List<String> contextPackages(String packageDir, String name) {
    final pubspec = File(p.join(packageDir, 'pubspec.yaml')).readAsStringSync();
    final List<String> names;
    if (File(p.join(packageDir, 'lib', '$name.dart')).existsSync()) {
      names = [name];
    } else {
      // An application has no barrel of its own; its documents are about
      // the libraries it demonstrates.
      names = [
        for (final dependency in tomDependencies(pubspec))
          if (dependency != kernel &&
              File(
                p.join(
                  dependencyDir(packageDir, dependency),
                  'lib',
                  '$dependency.dart',
                ),
              ).existsSync())
            dependency,
      ];
    }
    final flutter = dependsOn(pubspec, 'flutter');
    if (name != kernel && dependsOn(pubspec, kernel)) names.add(kernel);
    if ((name == kernel || names.contains(kernel)) && !flutter) {
      names.add(kernelIo);
    }
    if (flutter) names.add(materialUi);
    return names;
  }

  static String _imports(List<String> packages) => [
    for (final pkg in packages)
      pkg.contains(':')
          ? "import '$pkg';\n"
          : "import 'package:$pkg/$pkg.dart';\n",
  ].join();

  // -------------------------------------------------------------------------
  // Quotes
  // -------------------------------------------------------------------------

  static final _quotedType = RegExp(
    r'^(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+|mixin\s+)*'
    r'(?:class|mixin)\s+(Tom[A-Z]\w*)',
  );
  static final _getter = RegExp(r'\bget\s+([A-Za-z_]\w*)');
  static final _typeArguments = RegExp(r'<[^<>]*>');
  static const _notNames = {
    'Function',
    'get',
    'static',
    'final',
    'late',
    'const',
    'var',
    'void',
  };

  /// The name a member declaration line declares, or null: a getter's
  /// after `get`, else the last identifier before the first `(`, `=`, `;`
  /// or `{` once type arguments are removed.
  static String? memberName(String text) {
    final getter = _getter.firstMatch(text);
    if (getter != null) return getter[1];
    var rest = text;
    while (_typeArguments.hasMatch(rest)) {
      rest = rest.replaceAll(_typeArguments, '');
    }
    final cut = RegExp(r'[(=;{]').firstMatch(rest);
    final prefix = cut == null ? rest : rest.substring(0, cut.start);
    final names = [
      for (final m in RegExp(r'[A-Za-z_]\w*').allMatches(prefix)) m[0]!,
    ];
    if (names.isEmpty || _notNames.contains(names.last)) return null;
    return names.last;
  }

  static final _annotations = RegExp(r'^(?:@\w+(?:\([^)]*\))?\s+)+');
  static final _onlyAnnotations = RegExp(r'^(?:@\w+(?:\([^)]*\))?\s*)+$');

  /// `(type, member, is static)` for every public member a quote declares
  /// directly inside a quoted `Tom*` class or mixin; constructors,
  /// factories, setters and operators left out.
  static List<(String, String, bool)> quotedMembers(String block) {
    final members = <(String, String, bool)>[];
    var depth = 0;
    var paren = 0;
    String? current;
    var continuing = false;
    for (final raw in block.split('\n')) {
      final line = raw.replaceFirst(RegExp(r'//.*$'), '');
      final stripped = line.trim();
      if (continuing) {
        // A declaration continued from the line before declares nothing.
      } else if (depth == 0) {
        final header = _quotedType.firstMatch(stripped);
        if (header != null) current = header[1];
      } else if (depth == 1 &&
          paren == 0 &&
          current != null &&
          stripped.isNotEmpty) {
        final text = stripped.replaceFirst(_annotations, '');
        final isStatic = text.startsWith('static ');
        final skip =
            RegExp(r'\)\s*:\s*(?:super|this)\b').hasMatch(text) ||
            [
              'factory ',
              'const $current',
              '$current(',
              '$current.',
              '@',
              '}',
              ':',
              ')',
              ',',
              '.',
            ].any(text.startsWith) ||
            RegExp(r'\bset\s+\w|\boperator\b').hasMatch(text);
        if (!skip) {
          final name = memberName(text);
          if (name != null && !name.startsWith('_') && name != current) {
            members.add((current, name, isStatic));
          }
        }
      }
      for (final ch in line.split('')) {
        if (ch == '{') {
          depth++;
        } else if (ch == '}') {
          depth--;
          if (depth == 0) current = null;
        } else if (ch == '(') {
          paren++;
        } else if (ch == ')') {
          paren--;
        }
      }
      if (depth == 1 &&
          paren == 0 &&
          stripped.isNotEmpty &&
          !_onlyAnnotations.hasMatch(stripped)) {
        continuing =
            !(stripped.endsWith(';') ||
                stripped.endsWith('{') ||
                stripped.endsWith('}'));
      }
    }
    return members;
  }

  static final _quotedHeader = RegExp(
    r'^\s*(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+)*'
    r'(?:class|mixin)\s+(Tom[A-Z]\w*)(?:<[^{]*?>)?\s+(?<rest>[^{]*)',
    multiLine: true,
  );

  /// `(type, supertype)` for every `Tom*` supertype a quoted header names.
  static List<(String, String)> quotedSupertypes(String block) {
    final pairs = <(String, String)>[];
    for (final header in _quotedHeader.allMatches(block)) {
      final rest = header.namedGroup('rest')!.replaceAll(_typeArguments, '');
      for (final clause in RegExp(
        r'\b(?:extends|with|implements|on)\s+([^{]*)',
      ).allMatches(rest)) {
        for (final name in RegExp(r'\bTom[A-Z]\w*').allMatches(clause[1]!)) {
          pairs.add((header[1]!, name[0]!));
        }
      }
    }
    return pairs;
  }

  /// A library touching each quoted member on the real type it claims, and
  /// assigning each quoted type to each supertype it is quoted with.
  static String quoteProbe(
    List<(String, String, bool)> members,
    List<String> packages, [
    List<(String, String)> supertypes = const [],
  ]) {
    final probes = <String>[];
    for (var index = 0; index < members.length; index++) {
      final (owner, member, isStatic) = members[index];
      probes.add(
        isStatic
            ? 'void _probe$index() { $owner.$member; }'
            : 'void _probe$index($owner target) { target.$member; }',
      );
    }
    for (var index = 0; index < supertypes.length; index++) {
      final (owner, supertype) = supertypes[index];
      probes.add('$supertype _super$index($owner target) => target;');
    }
    return '$preamble${_imports(packages)}\n${probes.join('\n')}\n';
  }

  /// One block rendered as a library in the context [wrapper], importing
  /// [packages] (see [contextPackages]).
  static String build(String body, String wrapper, List<String> packages) {
    final (header, rest) = hoistImports(body);
    final String core;
    switch (wrapper) {
      case 'top':
        core = rest;
      case 'fn':
        core = 'Future<Object?> _sample() async {\n$rest\n}';
      case 'member':
        core = 'abstract class _Sample {\n$rest\n}';
      case 'expr':
        core = 'Future<Object?> _sample() async {\n  final _value = $rest;\n}';
      case 'annotation':
        core = '$rest\nclass _Annotated {}';
      default:
        // Declarations at top level, statements in an async function; a
        // variable stays with the statements unless a declaration of the
        // block refers to it.
        final declarations = <String>[];
        final statements = <String>[];
        final variables = <String>[];
        for (final chunk in chunks(rest)) {
          if (isVariable(chunk)) {
            variables.add(chunk);
          } else {
            (isDeclaration(chunk) ? declarations : statements).add(chunk);
          }
        }
        final shared = declarations.join();
        for (final chunk in variables) {
          final name = variableName(chunk);
          if (name != null &&
              RegExp('\\b${RegExp.escape(name)}\\b').hasMatch(shared)) {
            declarations.add(chunk);
          } else {
            statements.add(chunk);
          }
        }
        core =
            '${declarations.join()}\nFuture<Object?> _sample() async {'
            '${statements.join()}\n}';
    }
    return '$preamble${_imports(packages)}$header\n$core\n';
  }

  // -------------------------------------------------------------------------
  // Diagnostics
  // -------------------------------------------------------------------------

  /// A framework name as the analyzer quotes it in a message.
  static final _tomName = RegExp(r"'(?:[\w.<>]*\b)?([Tt]om[A-Z]\w*)");

  /// Argument-shape errors: their messages quote the parameter, never the
  /// callee, so the callee is read from the source.
  static const argumentCodes = [
    'undefined_named_parameter',
    'not_enough_positional_arguments',
    'extra_positional_arguments',
    'missing_required_argument',
  ];

  /// A name that resolves to nothing.
  static const undefinedCodes = [
    'undefined_method',
    'undefined_getter',
    'undefined_setter',
    'undefined_identifier',
    'undefined_function',
  ];

  /// The undefined codes naming a member called through an implicit `this`.
  static const implicitMemberCodes = ['undefined_method', 'undefined_getter'];

  static final _annotation = RegExp(
    r'@\w+(?:\.\w+)*(?:\([^()]*(?:\([^()]*\)[^()]*)*\))?',
  );
  static final _frameworkWord = RegExp(r'\b[Tt]om[A-Z]\w*');
  static final _callee = RegExp(
    r'((?:[A-Za-z_]\w*\s*\.\s*)*[A-Za-z_]\w*)\s*(?:<[^()]*>)?\s*$',
  );
  static final _classHeader = RegExp(
    r'\b(?:class|mixin|enum|extension)\b[^;{}]*$',
  );

  /// `(Rule A failures, Rule B/C failures)` of a sample's [diagnostics]: a
  /// `SYNTACTIC_ERROR` is the parser's; of the rest only those
  /// [claimsFramework] count, unless the fence is [isComplete].
  static (List<DartDiagnostic>, List<DartDiagnostic>) partition(
    List<DartDiagnostic> diagnostics, {
    bool isComplete = false,
  }) {
    final syntax = [
      for (final d in diagnostics)
        if (d['type'] == 'SYNTACTIC_ERROR') d,
    ];
    final resolution = [
      for (final d in diagnostics)
        if (d['type'] != 'SYNTACTIC_ERROR') d,
    ];
    if (isComplete) return (syntax, resolution);
    return (
      syntax,
      [
        for (final d in resolution)
          if (claimsFramework(d)) d,
      ],
    );
  }

  /// Whether a resolution error is a claim about the framework: its message
  /// quotes a `Tom*` name; it is an argument-shape error in a call to a
  /// `Tom*` callee; or it is an undefined lowercase method or getter called
  /// through an implicit `this` inside a class whose supertypes name a
  /// `Tom*` type. The source is read from the diagnostic's file.
  static bool claimsFramework(DartDiagnostic diagnostic) {
    if (_tomName.hasMatch('${diagnostic['problemMessage'] ?? ''}')) {
      return true;
    }
    final code = '${diagnostic['code'] ?? ''}';
    final isArgument = argumentCodes.any(code.startsWith);
    if (!(isArgument || undefinedCodes.contains(code))) return false;
    final located = _locatedSource(diagnostic);
    if (located == null) return false;
    final (source, offset, length) = located;
    if (isArgument) {
      final span = source.substring(offset, offset + length);
      final callee = enclosingCallee(source, offset);
      return _frameworkWord.hasMatch(span) ||
          (callee != null && _frameworkWord.hasMatch(callee));
    }
    if (!implicitMemberCodes.contains(code)) return false;
    final before = source.substring(0, offset).trimRight();
    if (before.endsWith('.')) return false; // an explicit receiver
    final name = source.substring(offset, offset + length);
    if (name.isEmpty || !_isLower(name[0])) {
      // A PascalCase call through `this` is the sample's own constructor.
      return false;
    }
    final header = enclosingClassHeader(source, offset);
    if (header == null) return false;
    // Only the supertypes claim anything, not an annotation on the class.
    var supertypes = header.replaceAll(_annotation, ' ');
    final cls = supertypes.indexOf('class');
    if (cls >= 0) supertypes = supertypes.substring(cls + 'class'.length);
    final brace = supertypes.indexOf('{');
    if (brace >= 0) supertypes = supertypes.substring(0, brace);
    return _frameworkWord.hasMatch(supertypes);
  }

  static bool _isLower(String c) =>
      c.toLowerCase() == c && c.toUpperCase() != c;

  /// The sample's source, and the diagnostic's offset and length in it.
  /// Read afresh: each wrapper pass rewrites the same sample file.
  static (String, int, int)? _locatedSource(DartDiagnostic diagnostic) {
    final location = diagnostic['location'];
    if (location is! Map) return null;
    final path = location['file'];
    final range = location['range'];
    Object? offsetOf(String key) {
      if (range is! Map) return null;
      final at = range[key];
      return at is Map ? at['offset'] : null;
    }

    final start = offsetOf('start');
    final end = offsetOf('end');
    if (path is! String || start is! int) return null;
    final String source;
    try {
      source = File(path).readAsStringSync();
    } on Object {
      return null;
    }
    final from = start.clamp(0, source.length);
    final to = (end is int ? end : from).clamp(0, source.length);
    return (source, from, to - from < 0 ? 0 : to - from);
  }

  /// The callee of the innermost argument list containing [offset]: the
  /// dotted name before its unmatched `(`, type arguments skipped.
  static String? enclosingCallee(String source, int offset) {
    var depth = 0;
    for (var i = offset - 1; i >= 0; i--) {
      final char = source[i];
      if (')]}'.contains(char)) {
        depth++;
      } else if ('([{'.contains(char)) {
        if (depth == 0) {
          if (char != '(') return null;
          return _callee.firstMatch(source.substring(0, i))?.group(1);
        }
        depth--;
      }
    }
    return null;
  }

  /// The declaration header of the class body containing [offset], if any:
  /// the first unmatched `{` walking back whose preceding text reads as a
  /// class, mixin, enum or extension header.
  static String? enclosingClassHeader(String source, int offset) {
    var depth = 0;
    for (var i = offset - 1; i >= 0; i--) {
      final char = source[i];
      if (char == '}') {
        depth++;
      } else if (char == '{') {
        if (depth == 0) {
          final before = source.substring(0, i);
          final start =
              [
                before.lastIndexOf(';'),
                before.lastIndexOf('}'),
                before.lastIndexOf('{'),
              ].reduce((a, b) => a > b ? a : b) +
              1;
          final header = before.substring(start);
          if (_classHeader.hasMatch(header)) return header;
          continue;
        }
        depth--;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Scratch package
  // -------------------------------------------------------------------------

  /// A sample's file stem: its document (package-relative, without the
  /// extension) and its line, as one lower-case identifier.
  static String slug(String packageRelativeDoc, int line) =>
      '${p.withoutExtension(packageRelativeDoc)}_$line'
          .replaceAll(RegExp(r'\W+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '')
          .toLowerCase();

  /// The scratch package of [packageDir].
  static String scratchFor(String packageDir) =>
      p.join(packageDir, '.dart_tool', 'buildkit', 'doc_dart_blocks');

  static void _writeIfChanged(File file, String text) {
    if (file.existsSync() && file.readAsStringSync() == text) return;
    file.writeAsStringSync(text);
  }

  /// Writes the scratch package with exactly the samples [cases]
  /// (`(stem, source)`), every earlier sample removed.
  static void writeScratch(
    String scratch,
    String package,
    String packageDir,
    List<(String, String)> cases,
  ) {
    final samples = Directory(p.join(scratch, 'lib', 'samples'))
      ..createSync(recursive: true);
    for (final stale in samples.listSync()) {
      if (stale is File && stale.path.endsWith('.dart')) stale.deleteSync();
    }
    _writeIfChanged(
      File(p.join(scratch, 'pubspec.yaml')),
      scratchPubspec(package, packageDir),
    );
    _writeIfChanged(
      File(p.join(scratch, 'analysis_options.yaml')),
      analysisOptions,
    );
    for (final (name, source) in cases) {
      File(p.join(samples.path, '$name.dart')).writeAsStringSync(source);
    }
  }

  /// Every ERROR `dart analyze` reports in [scratch], by sample stem; null
  /// with the tool's output when it produced no JSON.
  static Future<(Map<String, List<DartDiagnostic>>?, String)> analyze(
    String scratch,
  ) async {
    final run = await runTool('dart', [
      'analyze',
      '--format=json',
      scratch,
    ], workingDirectory: scratch);
    final output = '${run.stdout}\n${run.stderr}';
    final brace = run.stdout.indexOf('{');
    if (brace < 0) return (null, output);
    final Object? payload;
    try {
      payload = jsonDecode(run.stdout.substring(brace));
    } on FormatException {
      return (null, output);
    }
    final found = <String, List<DartDiagnostic>>{};
    final diagnostics = payload is Map ? payload['diagnostics'] : null;
    for (final d in diagnostics is List ? diagnostics : const []) {
      if (d is! Map || d['severity'] != 'ERROR') continue;
      final file = (d['location'] as Map?)?['file'];
      if (file is! String) continue;
      found
          .putIfAbsent(p.basenameWithoutExtension(file), () => [])
          .add(d.cast<String, Object?>());
    }
    return (found, output);
  }

  // -------------------------------------------------------------------------
  // The rule
  // -------------------------------------------------------------------------

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final enabled = context.parameters['enabled'] == true;
    if (!enabled || !documentRuleApplies(context, configured: enabled)) {
      return const [];
    }
    final scopePath = context.scope.path;
    final pkg = context.snapshot.absolute(scopePath);
    final pubspecFile = File(p.join(pkg, 'pubspec.yaml'));
    if (!pubspecFile.existsSync()) return const [];
    final name =
        RegExp(
          r'''^name:\s*['"]?([A-Za-z0-9_]+)''',
          multiLine: true,
        ).firstMatch(pubspecFile.readAsStringSync())?.group(1) ??
        p.basename(pkg);
    String rootRel(String abs) =>
        p.split(p.relative(abs, from: context.snapshot.tomRoot)).join('/');

    final barrels = contextPackages(pkg, name);
    // A block importing a package outside the context is left out.
    final own = barrels
        .map(
          (b) => RegExp.escape(
            b.contains(':') ? b.split(':')[1].split('/')[0] : b,
          ),
        )
        .join('|');
    final foreignImport = RegExp(
      "^\\s*import\\s+'package:(?!(?:$own)/)",
      multiLine: true,
    );

    final origin = <String, (String, int, String)>{}; // doc, line, body
    final completeSet = <String>{};
    final intendedSet = <String>{};
    final quotedSet = <String>{};
    final exclude = stringList(context.parameters['exclude'], ['doc/api']);
    for (final doc in documents(pkg, exclude)) {
      final String text;
      try {
        text = File(doc).readAsStringSync();
      } on Object {
        continue;
      }
      for (final fence in fencedDart(text)) {
        if (foreignImport.hasMatch(fence.body)) continue;
        final rel = p.split(p.relative(doc, from: pkg)).join('/');
        final sample = slug(rel, fence.line);
        origin[sample] = (rootRel(doc), fence.line, desugar(fence.body));
        switch (fence.marker) {
          case complete:
            completeSet.add(sample);
          case intended:
            intendedSet.add(sample);
          case quote:
            quotedSet.add(sample);
        }
      }
    }
    if (origin.isEmpty) return const [];

    final scratch = scratchFor(pkg);
    final scratchRel = rootRel(scratch);
    RuleFinding notResolved(String what, String output) => RuleFinding(
      'docs.dart-blocks.not-resolved',
      '$what in the scratch package $scratchRel:\n${tail(output, 12)}',
      file: '$scopePath/pubspec.yaml',
      repeat: 'cd $scratchRel && dart pub get && dart analyze',
    );

    writeScratch(scratch, name, pkg, const []);
    final got = await runTool('dart', [
      'pub',
      'get',
    ], workingDirectory: scratch);
    if (got.exitCode != 0) {
      return [
        notResolved(
          got.missing ? 'dart could not be started' : 'dart pub get failed',
          '${got.stdout}\n${got.stderr}',
        ),
      ];
    }

    // Blocks settle in the first context that parses.
    var pending = Map.of(origin);
    final faults = <_Fault>[];
    final bestSyntax = <String, List<DartDiagnostic>>{};
    for (final wrapper in wrappers) {
      if (pending.isEmpty) break;
      writeScratch(scratch, name, pkg, [
        for (final MapEntry(:key, :value) in pending.entries)
          (key, build(value.$3, wrapper, barrels)),
      ]);
      final (found, output) = await analyze(scratch);
      if (found == null) {
        return [notResolved('dart analyze produced no JSON', output)];
      }
      final still = <String, (String, int, String)>{};
      for (final MapEntry(key: sample, :value) in pending.entries) {
        final (syntax, framework) = partition(
          found[sample] ?? const [],
          isComplete: completeSet.contains(sample),
        );
        if (syntax.isNotEmpty) {
          final previous = bestSyntax[sample];
          if (previous == null || syntax.length < previous.length) {
            bestSyntax[sample] = syntax;
          }
          still[sample] = value;
          continue;
        }
        // A quote's own class shadows the real one: checked below.
        if (quotedSet.contains(sample)) continue;
        if (intendedSet.contains(sample)) {
          if (framework.isEmpty) {
            faults.add(
              _Fault(sample, 'intended', wrapper, [
                {
                  'code': 'intended_but_built',
                  'problemMessage':
                      'marked `intended`, yet every framework name it uses '
                      'resolves -- remove the marker',
                },
              ]),
            );
          }
          continue;
        }
        if (framework.isNotEmpty) {
          faults.add(
            _Fault(
              sample,
              completeSet.contains(sample) ? 'complete' : 'framework',
              wrapper,
              framework,
            ),
          );
        }
      }
      pending = still;
    }
    for (final sample in pending.keys) {
      faults.add(_Fault(sample, 'parse', null, bestSyntax[sample]!));
    }

    // A quote is held to the type it quotes.
    final probes = <String, (String, String)>{};
    for (final sample in quotedSet) {
      if (pending.containsKey(sample)) continue;
      final body = origin[sample]!.$3;
      final members = quotedMembers(body);
      final supertypes = quotedSupertypes(body);
      if (members.isEmpty && supertypes.isEmpty) {
        faults.add(
          _Fault(sample, 'quote', null, [
            {
              'code': 'quote_names_nothing',
              'problemMessage':
                  'marked `quote`, but declares no member of a Tom class or '
                  'mixin to check',
            },
          ]),
        );
        continue;
      }
      probes['${sample}_quote'] = (
        sample,
        quoteProbe(members, barrels, supertypes),
      );
    }
    if (probes.isNotEmpty) {
      writeScratch(scratch, name, pkg, [
        for (final MapEntry(:key, :value) in probes.entries) (key, value.$2),
      ]);
      final (found, output) = await analyze(scratch);
      if (found == null) {
        return [notResolved('dart analyze produced no JSON', output)];
      }
      for (final MapEntry(key: probe, :value) in probes.entries) {
        final wrong = found[probe] ?? const [];
        if (wrong.isNotEmpty) {
          faults.add(_Fault(value.$1, 'quote', null, wrong));
        }
      }
    }

    // Leave behind exactly the samples that failed: the evidence.
    writeScratch(scratch, name, pkg, [
      for (final fault in faults)
        (
          fault.name,
          build(
            origin[fault.name]!.$3,
            fault.wrapper ?? wrappers.first,
            barrels,
          ),
        ),
    ]);

    return [
      for (final fault in faults)
        ..._findings(fault, origin[fault.name]!, scratchRel),
    ];
  }

  static List<RuleFinding> _findings(
    _Fault fault,
    (String, int, String) where,
    String scratchRel,
  ) {
    final (file, line, _) = where;
    final sample = '$scratchRel/lib/samples/${fault.name}.dart';
    final context = fault.wrapper == null ? '' : ' [${fault.wrapper}]';
    String said(DartDiagnostic d) => '${d['code']}: ${d['problemMessage']}';
    if (fault.rule == 'parse') {
      // One repair however many diagnostics cascade from it.
      return [
        RuleFinding(
          'docs.dart-blocks.parse',
          'the block parses in no context (${wrappers.join(', ')}): '
              '${fault.diagnostics.take(4).map(said).join('; ')} '
              '(sample: $sample)',
          file: file,
          line: line,
          evidence: '${fault.diagnostics.first['code']}',
        ),
      ];
    }
    final (code, lead) = switch (fault.rule) {
      'complete' => (
        'docs.dart-blocks.complete',
        'a block marked `complete` does not analyze clean',
      ),
      'intended' => (
        'docs.dart-blocks.intended',
        'a block marked `intended` names nothing unbuilt',
      ),
      'quote' => (
        'docs.dart-blocks.quote',
        'a block marked `quote` shows what the quoted type lacks',
      ),
      _ => (
        'docs.dart-blocks.framework',
        'the block names something the framework does not have',
      ),
    };
    // One repair per diagnostic.
    return [
      for (final d in fault.diagnostics)
        RuleFinding(
          code,
          '$lead$context: ${said(d)} (sample: $sample)',
          file: file,
          line: line,
          evidence: '${d['problemMessage']}',
        ),
    ];
  }
}
