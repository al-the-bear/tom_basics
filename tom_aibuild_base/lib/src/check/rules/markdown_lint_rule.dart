/// `markdown.lint`: the changed Markdown passes markdownlint with the
/// workspace's configuration (the documentation aspect). markdownlint-cli2
/// is installed once per host at a pinned version beside the binaries and
/// called once per run with every changed Markdown file (DP-part-speed-4):
/// no `npx` resolving the package on every call.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'rule_process.dart';

/// The markdownlint-cli2 version the rule installs and runs unless the
/// workspace sets `version`.
const defaultMarkdownlintVersion = '0.25.0';

/// Every markdownlint finding in the Markdown files changed against HEAD.
class MarkdownLintRule extends CheckRule {
  const MarkdownLintRule();

  @override
  String get id => 'markdown.lint';

  @override
  int get version => 1;

  @override
  String get title => 'The changed Markdown passes markdownlint';

  @override
  String get rationale =>
      'documentation aspect (aspects/documentation/rules.md, Markdown Layout '
      'and Lint): Markdown passes markdownlint with the workspace\'s '
      '.markdownlint-cli2.yaml; workspace_tooling DP-part-speed-4';

  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  @override
  RuleTarget get target => const RuleTarget(fileGlobs: ['**.md']);

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['**.md'],
    scopeFiles: ['.markdownlint-cli2.yaml'],
    tools: ['node'],
    changedOnly: true,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'version',
      defaultValue: defaultMarkdownlintVersion,
      description:
          'The markdownlint-cli2 version installed beside the binaries and '
          'run.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'executable',
      defaultValue: '',
      description:
          'A markdownlint-cli2 to run instead of the pinned installation (a '
          'path); empty: the pinned one.',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final snapshot = context.snapshot;
    final files = snapshot.changedMatching('**.md');
    if (files.isEmpty) return const [];
    final dir = snapshot.absolute(context.scope.path);
    final version =
        '${context.parameters['version'] ?? defaultMarkdownlintVersion}';
    final own = '${context.parameters['executable'] ?? ''}'.trim();
    final tool = own.isEmpty
        ? await markdownlintCommand(version)
        : (
            executable: own,
            arguments: const <String>[],
            error: null,
            repeat: own,
          );
    if (tool.error != null) {
      return [
        RuleFinding(
          'markdown.lint.no-tool',
          'markdownlint-cli2 $version is not available: ${tool.error}',
          repeat: tool.repeat,
        ),
      ];
    }
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final findings = <RuleFinding>[];
    for (var i = 0; i < files.length; i += 500) {
      final chunk = files.sublist(
        i,
        i + 500 > files.length ? files.length : i + 500,
      );
      // From the workspace folder, so markdownlint-cli2 reads its
      // `.markdownlint-cli2.yaml`; `:` makes each argument a literal path,
      // never a glob.
      final run = await runTool(tool.executable!, [
        ...tool.arguments,
        for (final f in chunk) ':${f.substring(prefix.length)}',
      ], workingDirectory: dir);
      if (run.missing) {
        return [
          RuleFinding(
            'markdown.lint.no-tool',
            'markdownlint-cli2: ${run.stderr}',
          ),
        ];
      }
      var parsed = 0;
      for (final line in '${run.stderr}\n${run.stdout}'.split('\n')) {
        final f = parseMarkdownlintLine(line);
        if (f == null) continue;
        parsed++;
        final rel = rootRelative(snapshot.tomRoot, dir, f.file);
        findings.add(
          RuleFinding(
            'markdown.lint.${f.rule.toLowerCase()}',
            '${f.rule}/${f.aliases} ${f.description}',
            file: rel,
            line: f.line,
            column: f.column,
            evidence: f.rule,
            repeat: 'buildkit :mdformat $rel',
          ),
        );
      }
      if (parsed == 0 && run.exitCode != 0) {
        findings.add(
          RuleFinding(
            'markdown.lint.failed',
            'markdownlint-cli2 failed (exit ${run.exitCode}): '
                '${tail('${run.stdout}\n${run.stderr}')}',
          ),
        );
      }
    }
    return findings;
  }
}

/// One finding line of markdownlint-cli2:
/// `path:line[:column] error MD022/blanks-around-headings description`.
({
  String file,
  int line,
  int? column,
  String rule,
  String aliases,
  String description,
})?
parseMarkdownlintLine(String line) {
  final m = RegExp(
    r'^(.+?):(\d+)(?::(\d+))? (?:error|warning) (MD\d+)/(\S+) (.*)$',
  ).firstMatch(line.trim());
  if (m == null) return null;
  return (
    file: m.group(1)!,
    line: int.parse(m.group(2)!),
    column: m.group(3) == null ? null : int.parse(m.group(3)!),
    rule: m.group(4)!,
    aliases: m.group(5)!,
    description: m.group(6)!,
  );
}

/// How markdownlint-cli2 [version] is run: the pinned installation beside
/// the binaries (`<binaries>/npm/markdownlint-cli2-<version>/`, the parent
/// folder of `TOM_BINARY_PATH`), installed with npm on first use; without a
/// binaries layer `npx --yes markdownlint-cli2@<version>` (still pinned).
Future<
  ({String? executable, List<String> arguments, String? error, String repeat})
>
markdownlintCommand(String version, {Map<String, String>? environment}) async {
  final env = environment ?? Platform.environment;
  final binaries = env['TOM_BINARY_PATH'] ?? '';
  final package = 'markdownlint-cli2@$version';
  if (binaries.trim().isEmpty) {
    return (
      executable: 'npx',
      arguments: ['--yes', package],
      error: null,
      repeat: 'npx --yes $package --help',
    );
  }
  final dir = markdownlintInstallDir(binaries, version);
  final bin = p.join(
    dir,
    'node_modules',
    '.bin',
    Platform.isWindows ? 'markdownlint-cli2.cmd' : 'markdownlint-cli2',
  );
  final repeat = 'npm install --prefix $dir --no-save $package';
  if (File(bin).existsSync()) {
    return (
      executable: bin,
      arguments: const <String>[],
      error: null,
      repeat: repeat,
    );
  }
  // Installed into a scratch folder, then moved into place: two runs
  // installing at once never leave a half-written installation.
  final scratch = '$dir.$pid.tmp';
  Directory(p.dirname(dir)).createSync(recursive: true);
  final run = await runTool('npm', [
    'install',
    '--prefix',
    scratch,
    '--no-save',
    '--no-audit',
    '--no-fund',
    package,
  ], workingDirectory: Directory(p.dirname(dir)).path);
  if (run.exitCode != 0) {
    _deleteQuietly(scratch);
    return (
      executable: null,
      arguments: const <String>[],
      error: run.missing
          ? 'npm is not on the PATH'
          : 'npm install failed: ${tail(run.stderr)}',
      repeat: repeat,
    );
  }
  try {
    Directory(scratch).renameSync(dir);
  } on FileSystemException {
    // Another run installed it meanwhile.
    _deleteQuietly(scratch);
  }
  return (
    executable: bin,
    arguments: const <String>[],
    error: null,
    repeat: repeat,
  );
}

/// Where markdownlint-cli2 [version] is installed for the binaries layer
/// [binaryPath] (`TOM_BINARY_PATH`): `<its parent>/npm/markdownlint-cli2-<version>`.
String markdownlintInstallDir(String binaryPath, String version) => p.join(
  p.dirname(p.normalize(p.absolute(binaryPath))),
  'npm',
  'markdownlint-cli2-$version',
);

void _deleteQuietly(String path) {
  try {
    Directory(path).deleteSync(recursive: true);
  } on FileSystemException {
    // Nothing to remove.
  }
}
