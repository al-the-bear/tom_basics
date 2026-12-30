/// `docs.config-reference` (rule class R-CFG, DP-part-inventory-10 (a)): a
/// component's configuration reference document matches the configuration
/// names its code reads, both ways.
///
/// What counts as read (the secrets manager's `config_lib.mjs`, made
/// general):
///
/// - an **environment variable** looked up in any language
///   (`Platform.environment['X']`, `String.fromEnvironment('X')`,
///   `process.env.X`, `os.environ.get("X")`, `os.Getenv("X")`,
///   `env::var("X")`, `System.getenv("X")`, `getenv("X")`, ...), every
///   quoted name with one of the `envPrefixes`, and every such name a script
///   or build file expands (`$X`, `${X}`, `$(X)`, `%X%`, `$env:X`);
/// - a **setting key** a configured reader reads: `keySources`, each a glob
///   of the files (relative to a root) and the patterns that capture the
///   key (group 1); with `case: screaming-snake` a captured lowerCamel
///   field is the environment variable that sets it (a configuration
///   class whose fields are set from `JWT_ALGORITHM` and the like).
///
/// Tests, fixtures, examples, vectors and build output are not read; the
/// variables every OS sets (`HOME`, `PATH`, `XDG_*`, ...) are not
/// configuration, unless a prefix of `envPrefixes` names them. A name is
/// documented when it stands in a code span of the reference, alone or bounded inside a longer span (`tsm.key-file.<id>`
/// documents `tsm.key-file.`). The other way, an environment variable the
/// reference lists (a code span in a table row or a list item) that no
/// source file of the roots mentions outside comments, its tests and build
/// files included, is reported too.
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart';
import 'rule_process.dart';

/// A package names its own documents: every level may set the
/// parameters.
const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// Folders whose files are never read for configuration names.
const configSkippedFolders = {
  'test',
  'tests',
  'Tests',
  'integration_test',
  'fixtures',
  'vectors',
  'example',
  'examples',
  'Pods',
  'release',
  'conformance',
  'third_party',
  'node_modules',
  'target',
  'dist',
};

/// Source files read for configuration names.
const configSourceExtensions = [
  '.dart',
  '.ts',
  '.mjs',
  '.js',
  '.py',
  '.go',
  '.rs',
  '.java',
  '.c',
  '.cpp',
  '.h',
  '.hpp',
  '.swift',
  '.kt',
  '.kts',
  '.gradle',
  '.sh',
  '.ps1',
  '.cmd',
  '.xcconfig',
  '.plist',
  '.entitlements',
  '.pbxproj',
];

/// Environment variables every OS or toolchain sets: no component's
/// configuration.
const standardVariables = {
  'HOME',
  'PATH',
  'USER',
  'USERNAME',
  'LOGNAME',
  'USERPROFILE',
  'APPDATA',
  'LOCALAPPDATA',
  'PROGRAMDATA',
  'ProgramFiles',
  'SystemRoot',
  'WINDIR',
  'COMSPEC',
  'PATHEXT',
  'TMPDIR',
  'TEMP',
  'TMP',
  'SHELL',
  'PWD',
  'LANG',
  'LC_ALL',
  'TERM',
  'HOSTNAME',
  'COMPUTERNAME',
  'PUB_CACHE',
  'FLUTTER_ROOT',
  'CI',
  'NO_COLOR',
  'COLUMNS',
  'LINES',
  'DISPLAY',
  'WAYLAND_DISPLAY',
  'SSH_AUTH_SOCK',
  'EDITOR',
  'VISUAL',
  'Path',
  'TZ',
  'FLUTTER_TEST',
};

bool _isStandard(String name) =>
    standardVariables.contains(name) || name.startsWith('XDG_');

final _lookups = [
  RegExp(r'''\benvironment\s*\[\s*['"]([A-Za-z_]\w*)['"]'''),
  RegExp(r'''\benv\s*\[\s*['"]([A-Za-z_]\w*)['"]'''),
  RegExp(r'''\benvironment\.containsKey\(\s*['"]([A-Za-z_]\w*)['"]'''),
  RegExp(
    r'''\b(?:String|bool|int)\.fromEnvironment\(\s*['"]([A-Za-z_]\w*)['"]''',
  ),
  RegExp(r'\bprocess\.env\.([A-Za-z_]\w*)'),
  RegExp(r'''\bprocess\.env\s*\[\s*['"]([A-Za-z_]\w*)['"]'''),
  RegExp(r'''\bos\.environ(?:\.get)?\s*\(\s*['"]([A-Za-z_]\w*)['"]'''),
  RegExp(r'''\bos\.environ\s*\[\s*['"]([A-Za-z_]\w*)['"]'''),
  RegExp(r'\bos\.(?:Getenv|LookupEnv)\(\s*"([A-Za-z_]\w*)"'),
  RegExp(r'\benv::var(?:_os)?\(\s*"([A-Za-z_]\w*)"'),
  RegExp(r'\bSystem\.getenv\(\s*"([A-Za-z_]\w*)"'),
  RegExp(r'\bgetenv\(\s*"([A-Za-z_]\w*)"'),
];

/// A variable chosen by the OS (`os == 'macos' ? 'TMPDIR' : 'XDG_...'`):
/// counted only on a line about the environment.
final _choices = [
  RegExp(r'''\?\s*['"]([A-Z][A-Z0-9_]+)['"]\s*:\s*['"][A-Z][A-Z0-9_]+['"]'''),
  RegExp(r'''\?\s*['"][A-Z][A-Z0-9_]+['"]\s*:\s*['"]([A-Z][A-Z0-9_]+)['"]'''),
  RegExp(
    r'''['"]([A-Z][A-Z0-9_]+)['"]\s+if\b[^\n]*\belse\s+['"][A-Z][A-Z0-9_]+['"]''',
  ),
  RegExp(r'''\bvariable\s*:?=\s*['"]([A-Z][A-Z0-9_]+)['"]'''),
];

/// The environment variables [text] reads; [prefixes] add every quoted or
/// expanded name starting with one of them.
Set<String> environmentNamesIn(
  String text, {
  List<String> prefixes = const [],
}) {
  final names = <String>{};
  for (final r in _lookups) {
    for (final m in r.allMatches(text)) {
      names.add(m.group(1)!);
    }
  }
  if (prefixes.isNotEmpty) {
    final alt = prefixes.map(RegExp.escape).join('|');
    for (final r in [
      RegExp('''['"]((?:$alt)[A-Z0-9_]+)['"]'''),
      RegExp('\\\$\\{?((?:$alt)[A-Z0-9_]+)'),
      RegExp('\\\$\\(((?:$alt)[A-Z0-9_]+)\\)'),
      RegExp('%((?:$alt)[A-Z0-9_]+)%'),
      RegExp('\\\$env:((?:$alt)[A-Z0-9_]+)'),
    ]) {
      for (final m in r.allMatches(text)) {
        names.add(m.group(1)!);
      }
    }
  }
  for (final line in text.split('\n')) {
    if (!RegExp(
      'variable|getenv|environ',
      caseSensitive: false,
    ).hasMatch(line)) {
      continue;
    }
    for (final r in _choices) {
      for (final m in r.allMatches(line)) {
        names.add(m.group(1)!);
      }
    }
  }
  return names;
}

/// A `lowerCamelCase` field name as the `SCREAMING_SNAKE_CASE`
/// environment variable that sets it (`jwtAlgorithm` -> `JWT_ALGORITHM`).
String screamingSnake(String name) => name
    .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}')
    .toUpperCase();

/// Whether [name] stands in one of [spans]: the whole span, or a part of
/// it bounded by characters that cannot continue the name.
bool inSpans(String name, Iterable<String> spans) {
  final pattern = RegExp(
    '(^|[^A-Za-z0-9_])${RegExp.escape(name)}(?![A-Za-z0-9_])',
  );
  return spans.any(pattern.hasMatch);
}

/// The environment variables a reference lists: the code spans of its table
/// rows and list items that are a variable, bare or as `$X`, `${X}`, `%X%`.
List<(int, String)> documentedVariables(String reference) => [
  for (final (line, span, text) in markdownSpans(reference))
    if (RegExp(r'^\s*(\||[-*] )').hasMatch(text))
      if (RegExp(
            r'^(?:\$\{?|%|\$env:)?([A-Z][A-Z0-9]*_[A-Z0-9_]*[A-Z0-9])(?:\}|%)?$',
          ).firstMatch(span)
          case final m?)
        (line, m.group(1)!),
];

/// [text] without its comment lines (`//`, `///`, `#`, a block comment's
/// `*` lines): a name a comment gives is no read.
String _withoutComments(String text) => text
    .split('\n')
    .where((l) => !RegExp(r'^\s*(//|#(?!!)|\*|/\*)').hasMatch(l))
    .join('\n');

/// The upper-case names a source [text] mentions outside comments: what
/// the reverse direction counts as reading a documented variable (a CMake
/// option, a `-D` flag, a test's environment).
Set<String> _upperWords(String text) => {
  for (final m in RegExp(
    r'\b[A-Z][A-Z0-9]*_[A-Z0-9_]+\b',
  ).allMatches(_withoutComments(text)))
    m[0]!,
};

bool _isTestFile(String name) =>
    RegExp(r'(_test\.\w+|\.test\.\w+|Tests?\.\w+)$').hasMatch(name);

/// `docs.config-reference`.
class ConfigReferenceRule extends CheckRule {
  const ConfigReferenceRule();

  static const _defaults = <String, Object?>{
    'reference': 'doc/configuration.md',
    'roots': ['lib', 'bin'],
    'envPrefixes': <String>[],
    'keySources': <Object?>[],
  };

  @override
  String get id => 'docs.config-reference';

  @override
  int get version => 1;

  @override
  String get title =>
      'The configuration reference matches the configuration the code reads';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-10 (a), rule class R-CFG: every '
      'configuration key a component reads is documented in its '
      'configuration reference, and every documented key is read';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'bin/**', 'lib/**', 'doc/configuration.md'],
    pathParameters: ['reference', 'roots'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'reference',
      defaultValue: 'doc/configuration.md',
      levels: _levels,
      description:
          'The configuration reference, relative to the package (`../` '
          'allowed).',
    ),
    RuleParameter(
      'roots',
      defaultValue: ['lib', 'bin'],
      levels: _levels,
      description:
          'The folders whose code is read, relative to the package (the '
          'component\'s code; the repositories of a product, `../` '
          'allowed).',
    ),
    RuleParameter(
      'envPrefixes',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Prefixes of environment variables (`TSM_`): every quoted or '
          'expanded name with one counts as read.',
    ),
    RuleParameter(
      'keySources',
      defaultValue: <Object?>[],
      levels: _levels,
      description:
          'Setting readers: each `{files: <glob relative to a root>, '
          'patterns: [<regex capturing the key>], case?}`; `case: '
          'screaming-snake` reads a captured lowerCamel field as the '
          'environment variable that sets it.',
    ),
    RuleParameter(
      'ignore',
      defaultValue: <String>[],
      levels: _levels,
      description: 'Names that are no configuration of this component.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final configured = parametersSet(context, _defaults);
    if (!documentRuleApplies(context, configured: configured)) {
      return const [];
    }
    final s = context.snapshot;
    final referenceRel =
        '${context.parameters['reference'] ?? _defaults['reference']}';
    final referencePath = fromPackage(context, referenceRel);
    final prefixes = stringList(context.parameters['envPrefixes'], const []);
    final ignore = stringList(context.parameters['ignore'], const []).toSet();
    final sources = [
      for (final e in (context.parameters['keySources'] as List?) ?? const [])
        if (e is Map)
          (
            files: Glob('${e['files'] ?? '**'}', context: p.posix),
            patterns: [
              for (final r in stringList(e['patterns'], const []))
                RegExp(r, multiLine: true),
            ],
            screaming: e['case'] == 'screaming-snake',
          ),
    ];
    // The name, and the first file reading it (relative to the Tom root).
    final read = <String, String>{};
    // What tests, fixtures and examples read: no configuration of the
    // component, but a documented variable they read is read.
    final readElsewhere = <String>{};
    final kinds = <String, String>{};
    for (final rootRel in stringList(context.parameters['roots'], const [
      'lib',
      'bin',
    ])) {
      final root = fromPackage(context, rootRel);
      for (final f in filesAt(context, rootRel)) {
        final within = f == root
            ? p.posix.basename(f)
            : (root == '.' || root.isEmpty ? f : f.substring(root.length + 1));
        final parts = within.split('/');
        final name = parts.last;
        if (name.endsWith('.min.js')) continue;
        // A CMake file names options, not environment variables: it only
        // counts for the reverse direction.
        final cmake = name == 'CMakeLists.txt' || name.endsWith('.cmake');
        if (cmake) {
          final other = s.text(f);
          if (other != null) readElsewhere.addAll(_upperWords(other));
          continue;
        }
        final source =
            configSourceExtensions.any(name.endsWith) || name == 'Dockerfile';
        if (parts.any(configSkippedFolders.contains) || _isTestFile(name)) {
          if (!source) continue;
          final other = s.text(f);
          if (other != null) readElsewhere.addAll(_upperWords(other));
          continue;
        }
        final keyed = sources.where((k) => k.files.matches(within)).toList();
        if (!source && keyed.isEmpty) continue;
        final raw = s.text(f);
        if (raw == null) continue;
        final text = _withoutComments(raw);
        if (source) readElsewhere.addAll(_upperWords(raw));
        if (source) {
          for (final n in environmentNamesIn(text, prefixes: prefixes)) {
            if (n.length < 2 ||
                (_isStandard(n) && !prefixes.any(n.startsWith)) ||
                ignore.contains(n)) {
              continue;
            }
            read.putIfAbsent(n, () => f);
            kinds.putIfAbsent(n, () => 'environment variable');
          }
        }
        for (final k in keyed) {
          for (final r in k.patterns) {
            for (final m in r.allMatches(text)) {
              final raw = m.groupCount >= 1 ? m.group(1) : m.group(0);
              if (raw == null) continue;
              final n = k.screaming ? screamingSnake(raw) : raw;
              if (ignore.contains(n)) continue;
              read.putIfAbsent(n, () => f);
              kinds.putIfAbsent(
                n,
                () => k.screaming ? 'environment variable' : 'setting key',
              );
            }
          }
        }
      }
    }
    // The reverse direction reads the whole package too: its tests, build
    // files and tools mention the variables the reference lists for them.
    final pkgRoot = context.scope.path;
    for (final f in filesAt(context, '.')) {
      final name = p.posix.basename(f);
      if (name.endsWith('.min.js')) continue;
      if (configSourceExtensions.any(name.endsWith) ||
          name == 'Dockerfile' ||
          name == 'CMakeLists.txt' ||
          name.endsWith('.cmake')) {
        if (f.startsWith('$pkgRoot/') || f == pkgRoot) {
          final other = s.text(f);
          if (other != null) readElsewhere.addAll(_upperWords(other));
        }
      }
    }
    final reference = s.text(referencePath);
    final out = <RuleFinding>[];
    final spans = reference == null
        ? const <String>[]
        : [for (final (_, span, _) in markdownSpans(reference)) span];
    for (final n in read.keys.toList()..sort()) {
      if (reference != null && inSpans(n, spans)) continue;
      out.add(
        RuleFinding(
          'docs.config-reference.undocumented',
          reference == null
              ? 'the ${kinds[n]} $n is read (in ${read[n]}) but the package '
                    'has no configuration reference ($referenceRel)'
              : 'the ${kinds[n]} $n is read (in ${read[n]}) but '
                    '$referenceRel does not name it',
          file: reference == null ? read[n] : referencePath,
          evidence: n,
        ),
      );
    }
    if (reference != null) {
      final seen = <String>{};
      for (final (line, n) in documentedVariables(reference)) {
        if (read.containsKey(n) ||
            readElsewhere.contains(n) ||
            (_isStandard(n) && !prefixes.any(n.startsWith)) ||
            ignore.contains(n) ||
            !seen.add(n) ||
            (prefixes.isNotEmpty && !prefixes.any(n.startsWith))) {
          continue;
        }
        out.add(
          RuleFinding(
            'docs.config-reference.unread',
            '$referenceRel documents the environment variable $n, but no '
                'code of the roots reads it',
            file: referencePath,
            line: line,
            evidence: n,
          ),
        );
      }
    }
    return out;
  }
}
