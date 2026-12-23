/// `retired.build-references` (repository): no tracked file names the build
/// files and tools the build cleanup retired (build_tom `build_tom_cleanup.md`,
/// BTC-1..10: stack A — tom_build, tom_build_cli, the `tom` binary, the
/// workspace manifest, `tom_workspace.yaml`, `tom_project.yaml`, ...), and no
/// such file is tracked any more. Ported from the agent container's
/// `_bin/check_build_cleanup_references.py`; its allowlist is `checks:`
/// exceptions with reasons.
///
/// One finding code per family of retired names: `.metadata-files`,
/// `.build-state`, `.analyzer`, `.tom-cli`, `.tom-build-package`,
/// `.code-workspace`, `.build-folder-natures`, `.groups`. `include` and
/// `exclude` (globs relative to the repository) choose the files read: the
/// fleet root reads its `.claude/` and top-level documents, `_ai` the
/// documents of the current state.
library;

import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../../config/typed_config.dart' show ConfigOrigin;
import '../rule.dart';
import 'package_docs.dart' show stringList;

/// One family of retired names.
class RetiredFamily {
  const RetiredFamily(this.name, this.pattern, this.literals, {this.file});

  final String name;

  /// What a line naming it matches.
  final String pattern;

  /// Substrings every match contains: a line holding none is not searched.
  final List<String> literals;

  /// A file whose path matches is itself retired.
  final String? file;
}

const retiredFamilies = [
  RetiredFamily(
    'metadata-files',
    r'tom_workspace\.ya?ml|tom_project\.ya?ml'
        r'|tom_master(?:_[\w-]+)?\.ya?ml|\.tom_metadata\b'
        r'|workspace_state\.ya?ml',
    [
      'tom_workspace.y',
      'tom_project.y',
      'tom_master',
      '.tom_metadata',
      'workspace_state.y',
    ],
    file:
        r'(?:^|/)(?:tom_workspace\.ya?ml|tom_project\.ya?ml'
        r'|tom_master(?:_[\w-]+)?\.ya?ml|workspace_state\.ya?ml)$',
  ),
  RetiredFamily('build-state', r'tom_build_state\.json', [
    'tom_build_state.json',
  ], file: r'(?:^|/)tom_build_state\.json$'),
  RetiredFamily(
    'analyzer',
    r'\bws_analyzer(?:_all)?\b|\bworkspace_analyzer\b'
        r'|\bWorkspaceAnalyzer\b|\bws_prepper\b|\.tomplate\b',
    [
      'ws_analyzer',
      'workspace_analyzer',
      'WorkspaceAnalyzer',
      'ws_prepper',
      '.tomplate',
    ],
    file: r'\.tomplate$',
  ),
  RetiredFamily(
    'tom-cli',
    r'\btom_build_cli\b'
        r'|(?<![\w./$-])tom\s+[:!][A-Za-z][\w-]*'
        r'|\bbin/tom\.dart\b'
        r'''|(?:tom_binaries/tom|TOM_BINARY_PATH|\.tom/bin)/[^\s/'"`]+/tom(?:\.exe)?(?![\w.-])'''
        r'|`tom`\s+(?:binary|binaries|CLI|command|commands|executable|tool'
        r'|super-tool|REPL)\b',
    [
      'tom_build_cli',
      'tom :',
      'tom !',
      'tom\t',
      'tom  ',
      'bin/tom.dart',
      '/tom',
      '`tom`',
    ],
  ),
  RetiredFamily('tom-build-package', r'package:tom_build/|^\s+tom_build\s*:', [
    'package:tom_build/',
    'tom_build:',
    'tom_build :',
  ]),
  RetiredFamily('code-workspace', r'(?<![\w-])tom\.code-workspace', [
    'tom.code-workspace',
  ], file: r'(?:^|/)tom\.code-workspace$'),
  RetiredFamily('build-folder-natures', r'\bTomBuild(?:Master)?Folder\b', [
    'TomBuildFolder',
    'TomBuildMasterFolder',
  ]),
  RetiredFamily('groups', r'(?<![\w-])tom\s+:groups\b|^\s*groups\s*:', [
    ':groups',
    'groups:',
    'groups :',
  ]),
];

final _workspaceFile = RegExp(
  r'(?:^|/)(?:tom_workspace[\w.-]*|buildkit_master|tom_master[\w.-]*)\.ya?ml$',
);
final _pubspec = RegExp(r'(?:^|/)pubspec\.yaml$');
final _layoutWorkspaceFile = RegExp(
  r"(?:\.tom[/\\]|'\.tom',\s*')tom_workspace\.ya?ml",
);

/// Whether the `metadata-files` [match] of [line] names the current layout's
/// `<workspace>/.tom/tom_workspace.yaml` (written with its `.tom` folder, or
/// beside `tom_root.yaml`), not stack A's root file.
bool _layoutMention(RegExpMatch match, String line) {
  if (!match.group(0)!.startsWith('tom_workspace.')) return false;
  if (line.contains('tom_root.yaml')) return true;
  return _layoutWorkspaceFile.allMatches(line).any((m) => m.end == match.end);
}

bool _matches(RetiredFamily family, RegExp pattern, String path, String line) {
  final RegExpMatch? m;
  if (family.name == 'metadata-files') {
    m = pattern
        .allMatches(line)
        .where((x) => !_layoutMention(x, line))
        .firstOrNull;
  } else {
    m = pattern.firstMatch(line);
  }
  if (m == null) return false;
  final token = m.group(0)!;
  if (family.name == 'groups' && token.trimLeft().startsWith('groups')) {
    return _workspaceFile.hasMatch(path);
  }
  if (family.name == 'tom-build-package' && !token.startsWith('package:')) {
    return _pubspec.hasMatch(path);
  }
  return true;
}

final _patterns = {
  for (final f in retiredFamilies) f.name: RegExp(f.pattern, multiLine: true),
};

/// The findings in one file: `(family, line or 0 for the file itself,
/// text)`. [path] is the file's path (its name decides the file-only
/// families).
List<(String, int, String)> retiredReferences(String path, String? text) {
  final out = <(String, int, String)>[];
  for (final f in retiredFamilies) {
    if (f.file == null || !RegExp(f.file!).hasMatch(path)) continue;
    if (f.name == 'metadata-files' &&
        RegExp(r'(?:^|/)\.tom/tom_workspace\.ya?ml$').hasMatch(path)) {
      continue;
    }
    out.add((f.name, 0, '(the file itself)'));
  }
  if (text == null) return out;
  final families = [
    for (final f in retiredFamilies)
      if (f.literals.any(text.contains)) f,
  ];
  if (families.isEmpty) return out;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    for (final f in families) {
      if (f.literals.any(line.contains) &&
          _matches(f, _patterns[f.name]!, path, line)) {
        out.add((f.name, i + 1, line.trim()));
      }
    }
  }
  return out;
}

const _maxBytes = 4 * 1024 * 1024;

/// The text of [file], null for a binary, a symlink or one over 4 MB.
String? _readText(File file) {
  try {
    if (FileSystemEntity.isLinkSync(file.path) || !file.existsSync()) {
      return null;
    }
    if (file.lengthSync() > _maxBytes) return null;
    final bytes = file.readAsBytesSync();
    final head = bytes.length > 8192 ? bytes.sublist(0, 8192) : bytes;
    if (head.contains(0)) return null;
    return utf8.decode(bytes, allowMalformed: true);
  } on FileSystemException {
    return null;
  }
}

/// `retired.build-references`.
class RetiredBuildReferencesRule extends CheckRule {
  const RetiredBuildReferencesRule();

  @override
  String get id => 'retired.build-references';

  @override
  int get version => 1;

  @override
  String get title =>
      'No tracked file names or is a build file or tool of the retired stack';

  @override
  String get rationale =>
      'build_tom_cleanup.md (BTC-1..10): stack B is the one build tool; what '
      'still names stack A is worked down to zero '
      '(_bin/check_build_cleanup_references.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'fork', 'workspace', 'ai', 'root'},
  );

  /// It reads the repository's tracked files (git): never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  static const _levels = {
    ConfigOrigin.workspace,
    ConfigOrigin.repository,
    ConfigOrigin.project,
  };

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'include',
      defaultValue: ['**'],
      description: 'Globs (relative to the repository) of the files read.',
      levels: _levels,
    ),
    RuleParameter(
      'exclude',
      defaultValue: ['**/CHANGELOG*', 'CHANGELOG*'],
      description:
          'Globs (relative to the repository) of the files not read: the '
          'changelogs, vendored trees.',
      levels: _levels,
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final dir = s.absolute(context.scope.path);
    final r = Process.runSync('git', ['-C', dir, 'ls-files', '-z']);
    if (r.exitCode != 0) {
      throw RuleCannotRun('`git ls-files` failed in ${context.scope}');
    }
    Glob glob(String g) => Glob(g, context: p.posix);
    final include = [
      for (final g in stringList(context.parameters['include'], const ['**']))
        glob(g),
    ];
    final exclude = [
      for (final g in stringList(context.parameters['exclude'], const []))
        glob(g),
    ];
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final out = <RuleFinding>[];
    for (final rel in '${r.stdout}'.split('\x00')) {
      if (rel.isEmpty) continue;
      if (!include.any((g) => g.matches(rel)) ||
          exclude.any((g) => g.matches(rel))) {
        continue;
      }
      final text = _readText(File(p.join(dir, rel)));
      for (final (family, line, found) in retiredReferences(rel, text)) {
        out.add(
          RuleFinding(
            'retired.build-references.$family',
            line == 0
                ? 'the file itself is retired: remove it'
                : 'names a retired build file or tool ($family)',
            file: '$prefix$rel',
            line: line == 0 ? null : line,
            evidence: found.length > 160 ? found.substring(0, 160) : found,
          ),
        );
      }
    }
    return out;
  }
}
