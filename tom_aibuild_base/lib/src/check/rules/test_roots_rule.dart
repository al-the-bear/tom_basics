/// `tests.clone-root` (project): a build-tool test that needs a workspace runs
/// on the machine's workspace clone (tom_test_support `TomWorkspaceClone`),
/// never on the live tree several sessions edit at once. A test that writes
/// there can destroy another session's uncommitted work; one that only reads
/// it walks a tree that changes under it. The rule finds a test reaching for
/// the live tree again. Ported from the agent container's
/// `_bin/check_build_tool_test_roots.py`.
///
/// What is a finding, in the `test/` files of the build-tool packages
/// (`packages`; fixture projects below `test/` — a folder with its own
/// `pubspec.yaml` —, comments and the lines of a multi-line string, such as
/// a program a test carries as text, left out):
///
/// - `.walker`: a test-local walk to a live root (`nearestGitRoot(`,
///   `workspaceRootDir(`, `_findWorkspaceRoot(`, `_repoRoot(`, a bare
///   `findWorkspaceRoot()`);
/// - `.finder`: a root finder called from the current directory
///   (`tomFindWorkspaceRoot(`, `findTopRepo(`, `findWorkspaceRoot(` with no
///   argument or one naming `Directory.current`);
/// - `.climb`: leaving the package by relative path
///   (`Directory.current.parent`, `'..'` joined to `Directory.current.path`,
///   a `File` / `Directory` / `Link` on a `'../'` path; directives are none);
/// - `.context`: `ToolContext.load()` without a workspace path;
/// - `.live`: `TomWorkspaceClone.findLiveRoot(` in a file that does not also
///   call `TomWorkspaceClone.acquire(`.
///
/// A test whose subject is this machine's live state carries
/// `live-root: ok -- <reason>` in a comment on the line or the line above.
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../../config/typed_config.dart' show ConfigOrigin;
import '../dart_source.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;

/// The build-tool packages whose tests take the workspace clone.
const defaultCloneRootPackages = [
  'tom_build_base',
  'tom_aibuild_base',
  'tom_build_kit',
  'tom_issue_kit',
];

final _marker = RegExp(r'live-root:\s*ok\s*--\s*\S');
final _walker = RegExp(
  r'\b(?:nearestGitRoot|workspaceRootDir|_findWorkspaceRoot|_repoRoot)\s*\('
  r'|(?<![\w.])findWorkspaceRoot\s*\(\s*\)',
);
final _finder = RegExp(
  r'\b(tomFindWorkspaceRoot|findTopRepo|findWorkspaceRoot)\s*\(([^()]*)\)',
);
final _climb = RegExp(
  r'Directory\.current\.parent'
  r'''|Directory\.current\.path\s*,\s*['"]\.\.['"]'''
  r'''|(?:File|Directory|Link)\(\s*['"]\.\./''',
);
final _directive = RegExp(r'^\s*(?:import|export|part)\b');
final _context = RegExp(r'ToolContext\.load\(\s*\)');
final _live = RegExp(r'findLiveRoot\s*\(');
final _acquire = RegExp(r'TomWorkspaceClone\.acquire\s*\(');

/// The lines of [source] with comments blanked (line count kept). A `//`
/// inside a string literal is no comment.
List<String> stripDartComments(String source) {
  final noBlock = source.replaceAllMapped(
    RegExp(r'/\*.*?\*/', dotAll: true),
    (m) => '\n' * '\n'.allMatches(m.group(0)!).length,
  );
  final out = <String>[];
  for (final line in noBlock.split('\n')) {
    String? quote;
    var cut = line.length;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (quote != null) {
        if (ch == r'\') {
          i++;
        } else if (ch == quote) {
          quote = null;
        }
      } else if (ch == "'" || ch == '"') {
        quote = ch;
      } else if (line.startsWith('//', i)) {
        cut = i;
        break;
      }
    }
    out.add(line.substring(0, cut));
  }
  return out;
}

/// The findings in one test [source]: `(line, kind, text)`. A pattern
/// counts only where it starts in code: comments and the text of a string
/// (a program or fixture the test carries, on one line or many) are left
/// out.
List<(int, String, String)> cloneRootFindings(String source) {
  final raw = source.split('\n');
  final hasAcquire = _acquire.hasMatch(stripDartComments(source).join('\n'));
  final mask = dartCodeMask(source);
  final out = <(int, String, String)>[];
  var offset = 0;
  for (var i = 0; i < raw.length; i++) {
    final line = raw[i];
    final start = offset;
    offset += line.length + 1;
    bool inCode(Match m) => mask[start + m.start];
    bool has(RegExp re) => re.allMatches(line).any(inCode);
    final kinds = <String>{};
    if (has(_walker)) kinds.add('walker');
    for (final m in _finder.allMatches(line).where(inCode)) {
      final name = m.group(1)!, args = m.group(2)!.trim();
      if (name == 'findWorkspaceRoot' && args.isEmpty) continue;
      if (args.isEmpty || args.contains('Directory.current')) {
        kinds.add('finder');
      }
    }
    if (has(_climb) && !_directive.hasMatch(line)) kinds.add('climb');
    if (has(_context)) kinds.add('context');
    if (has(_live) && !hasAcquire) kinds.add('live');
    if (kinds.isEmpty) continue;
    final above = i > 0 ? raw[i - 1] : '';
    if (_marker.hasMatch(line) || _marker.hasMatch(above)) continue;
    for (final k in kinds) {
      out.add((i + 1, k, line.trim()));
    }
  }
  return out;
}

const _messages = {
  'walker': 'a test-local walk up to the live workspace root',
  'finder': 'a root finder called from the current directory',
  'climb': 'leaves the package by a relative path',
  'context':
      '`ToolContext.load()` without a workspace path walks up from the '
      'current directory',
  'live': 'takes the live root without taking the clone',
};

/// `tests.clone-root`.
class CloneRootRule extends CheckRule {
  const CloneRootRule();

  @override
  String get id => 'tests.clone-root';

  @override
  int get version => 2;

  @override
  String get title =>
      'A build-tool test takes the workspace clone, never the live tree';

  @override
  String get rationale =>
      'tests_buildtools.md: build-tool suites run on the workspace clone '
      '(TomWorkspaceClone), so a test never writes or walks the tree other '
      'sessions edit (_bin/check_build_tool_test_roots.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(fileGlobs: ['test/**.dart']);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'test/**.dart', 'test/**/pubspec.yaml'],
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'packages',
      defaultValue: defaultCloneRootPackages,
      description:
          'The build-tool packages (pubspec names) whose tests run '
          'on the workspace clone.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      description:
          'Globs (relative to the package) of test files not judged: a test '
          'whose subject is the shapes this rule rejects.',
      levels: {ConfigOrigin.workspace, ConfigOrigin.project},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final name = RegExp(
      r'''^name:\s*['"]?([A-Za-z0-9_]+)''',
      multiLine: true,
    ).firstMatch(s.text('${prefix}pubspec.yaml') ?? '')?.group(1);
    final packages = stringList(
      context.parameters['packages'],
      defaultCloneRootPackages,
    );
    if (name == null || !packages.contains(name)) return const [];
    final fixtures = [
      for (final f in s.glob('test/**/pubspec.yaml')) '${p.posix.dirname(f)}/',
    ];
    final excludes = [
      for (final g in stringList(context.parameters['exclude'], const []))
        Glob(g, context: p.posix),
    ];
    final out = <RuleFinding>[];
    for (final file in s.glob('test/**.dart')) {
      if (fixtures.any(file.startsWith)) continue;
      if (excludes.any((g) => g.matches(file.substring(prefix.length)))) {
        continue;
      }
      for (final (line, kind, text) in cloneRootFindings(s.text(file) ?? '')) {
        out.add(
          RuleFinding(
            'tests.clone-root.$kind',
            '${_messages[kind]}: take the workspace clone (tom_test_support '
                'TomWorkspaceClone), or mark a test whose subject is this '
                'machine\'s live state with `live-root: ok -- <reason>`',
            file: file,
            line: line,
            evidence: text,
          ),
        );
      }
    }
    return out;
  }
}
