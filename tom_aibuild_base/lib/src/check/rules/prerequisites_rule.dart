/// `docs.prerequisites` (rule class R-PRE, DP-part-inventory-10 (a)):
/// instructions for secrets in documents agree with the `prerequisites.yaml`
/// files (`prerequisites_yaml.md`).
///
/// An **instruction** is a line that sets an environment variable:
/// `export NAME=...`, `set NAME=...`, `setx NAME ...`, `$env:NAME = ...`
/// (in a fenced block or not). Two things are judged:
///
/// - `.undeclared` — an instruction sets a variable named like a secret
///   (`TOKEN`, `SECRET`, `PASSWORD`, `API_KEY`, `PRIVATE_KEY`,
///   `ACCESS_KEY` in its name; a switch like `TOM_ALLOW_WIDE_TOKEN` is
///   none) that no `prerequisites.yaml` of the
///   workspace offers as a way to provide a secret (`via: env`,
///   `via: dotenv`): a reader is told to set something nobody declared;
/// - `.kind` — a configured instruction rule (`instructions`): around each
///   instruction for `name` (`window` lines before and after, default 6) one
///   of `mention` must stand, and when one of the `requires` keys stands,
///   every word it lists must stand too (the `GITHUB_TEST_TOKEN`
///   instruction check: the token kind said, a classic token only with
///   `TOM_ALLOW_WIDE_TOKEN`).
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../config/typed_config.dart' show ConfigOrigin;
import '../rule.dart';
import 'link_rules.dart' show defaultLinkExcludes, trackedMarkdown;

/// The documents left out by default: the link rules' fixtures, and the
/// transcripts that legitimately quote commands (a quest's machine-local
/// `history/`, `live-trail.md`).
const defaultPrerequisiteExcludes = [
  ...defaultLinkExcludes,
  '**/history/**',
  '**/live-trail.md',
];

final _instruction = RegExp(
  r'^\s*(?:(?:export|set)\s+([A-Z][A-Z0-9_]*)=|setx\s+([A-Z][A-Z0-9_]*)\s|\$env:([A-Z][A-Z0-9_]*)\s*=)',
);

final _secretShaped = RegExp(
  r'TOKEN|SECRET|PASSWORD|PASSWD|API_KEY|PRIVATE_KEY|ACCESS_KEY',
);

/// The instructions of [text]: `(line, variable)`.
List<(int, String)> secretInstructions(String text) {
  final out = <(int, String)>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final m = _instruction.firstMatch(lines[i]);
    if (m == null) continue;
    out.add((i + 1, m.group(1) ?? m.group(2) ?? m.group(3)!));
  }
  return out;
}

/// A switch beside a secret (`TOM_ALLOW_WIDE_TOKEN`), not a secret.
final _switchShaped = RegExp(r'(^|_)(ALLOW|ENABLE|DISABLE|SKIP|NO)_');

/// Whether [name] is named like a secret (and not like a switch).
bool isSecretShaped(String name) =>
    _secretShaped.hasMatch(name) && !_switchShaped.hasMatch(name);

/// The variables the `prerequisites.yaml` [text] offers as a way to provide
/// a secret (`via: env` / `via: dotenv` options' `name`).
Set<String> declaredSecretVariables(String text) {
  final Object? doc;
  try {
    doc = loadYaml(text);
  } on Object {
    return const {};
  }
  final out = <String>{};
  if (doc is! Map) return out;
  for (final section in (doc['sections'] as List?) ?? const []) {
    if (section is! Map) continue;
    for (final secret in (section['secrets'] as List?) ?? const []) {
      if (secret is! Map) continue;
      for (final o in (secret['options'] as List?) ?? const []) {
        if (o is Map &&
            (o['via'] == 'env' || o['via'] == 'dotenv') &&
            o['name'] != null) {
          out.add('${o['name']}');
        }
      }
    }
  }
  return out;
}

final Map<String, Set<String>> _declared = {};

/// Every variable a `prerequisites.yaml` below [tomRoot] offers for a
/// secret, read once per isolate.
Set<String> workspaceSecretVariables(String tomRoot) =>
    _declared.putIfAbsent(tomRoot, () {
      final out = <String>{};
      void walk(Directory dir) {
        final List<FileSystemEntity> entries;
        try {
          entries = dir.listSync(followLinks: false);
        } on FileSystemException {
          return;
        }
        for (final e in entries) {
          final name = p.basename(e.path);
          if (e is Directory) {
            if (name.startsWith('.') ||
                name.contains('@') ||
                const {
                  'build',
                  'node_modules',
                  'ztmp',
                  'testlog',
                  'lib',
                  'test',
                }.contains(name)) {
              continue;
            }
            walk(e);
          } else if (name == 'prerequisites.yaml' && e is File) {
            try {
              out.addAll(declaredSecretVariables(e.readAsStringSync()));
            } on FileSystemException {
              // Unreadable: declares nothing.
            }
          }
        }
      }

      walk(Directory(tomRoot));
      return out;
    });

/// `docs.prerequisites`.
class DocsPrerequisitesRule extends CheckRule {
  const DocsPrerequisitesRule();

  @override
  String get id => 'docs.prerequisites';

  @override
  int get version => 2;

  @override
  String get title =>
      'Instructions for secrets agree with the prerequisites.yaml files';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-10 (a), rule class R-PRE: '
      'instructions for secrets and tools in documents agree with the '
      'project\'s prerequisites.yaml (the secret\'s kind, how to provide it)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'ai', 'workspace'},
    fileGlobs: ['**.md'],
  );

  /// The declarations are the workspace's `prerequisites.yaml` files: an
  /// input beyond the repository, so the rule is never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.md'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: defaultPrerequisiteExcludes,
      description:
          'Globs (relative to the repository) of documents not judged: test '
          'fixtures and transcripts.',
      levels: _levels,
    ),
    RuleParameter(
      'instructions',
      defaultValue: <Object?>[],
      description:
          'Instruction rules: each `{name, mention: [...], requires?: '
          '{<word>: [<word>...]}, window?}`.',
      levels: _levels,
    ),
  ];

  static const _levels = {
    ConfigOrigin.workspace,
    ConfigOrigin.repository,
    ConfigOrigin.project,
  };

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ??
              defaultPrerequisiteExcludes)
        Glob('$g', context: p.posix),
    ];
    final rules = {
      for (final r in (context.parameters['instructions'] as List?) ?? const [])
        if (r is Map && r['name'] != null) '${r['name']}': r,
    };
    final declared = workspaceSecretVariables(s.tomRoot);
    final out = <RuleFinding>[];
    var read = 0;
    for (final doc in trackedMarkdown(s)) {
      if (excludes.any((g) => g.matches(doc.substring(prefix.length)))) {
        continue;
      }
      final text = s.text(doc);
      if (text == null) continue;
      read++;
      final instructions = secretInstructions(text);
      if (instructions.isEmpty) continue;
      final lines = text.split('\n');
      for (final (line, name) in instructions) {
        if (isSecretShaped(name) && !declared.contains(name)) {
          out.add(
            RuleFinding(
              'docs.prerequisites.undeclared',
              'the document tells the reader to set $name, which no '
                  'prerequisites.yaml offers for a secret',
              file: doc,
              line: line,
              evidence: name,
            ),
          );
        }
        final rule = rules[name];
        if (rule == null) continue;
        final w = (rule['window'] as int?) ?? 6;
        final window = lines
            .sublist(
              (line - 1 - w).clamp(0, lines.length),
              (line + w).clamp(0, lines.length),
            )
            .join('\n');
        bool says(String word) =>
            window.toLowerCase().contains(word.toLowerCase());
        final mention = [
          for (final x in (rule['mention'] as List?) ?? const []) '$x',
        ];
        if (mention.isNotEmpty && !mention.any(says)) {
          out.add(
            RuleFinding(
              'docs.prerequisites.kind',
              'the instruction for $name says none of ${mention.join(', ')}',
              file: doc,
              line: line,
              evidence: name,
            ),
          );
          continue;
        }
        final requires = (rule['requires'] as Map?) ?? const {};
        for (final e in requires.entries) {
          if (!says('${e.key}')) continue;
          for (final need in [
            for (final x in (e.value as List? ?? const [])) '$x',
          ]) {
            if (says(need)) continue;
            out.add(
              RuleFinding(
                'docs.prerequisites.kind',
                'the instruction for $name says ${e.key} but not $need',
                file: doc,
                line: line,
                evidence: name,
              ),
            );
          }
        }
      }
    }
    if (read == 0) {
      out.add(
        readNothingFinding(
          'docs.prerequisites',
          'no tracked Markdown document of the repository was read',
          file: prefix.isEmpty ? null : context.scope.path,
        ),
      );
    }
    return out;
  }
}
