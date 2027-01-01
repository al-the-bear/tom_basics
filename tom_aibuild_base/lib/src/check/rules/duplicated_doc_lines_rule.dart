/// `code.duplicated-doc-lines` (project): the doc-comment lines two or more
/// source trees state alike may shrink and never grow.
///
/// Two sources forked from one another (two apps rendering the same graph
/// through parallel widget trees, say) carry their explanations along with
/// their code. When only one of them is documentation-gated, its copies get
/// maintained and the other's do not, and the two drift apart with nothing
/// saying so. The rule holds the lines every configured source states (each a
/// `///` line over [docLineMinLength] characters, its text without the marker
/// and indentation) to a committed baseline.
///
/// It is a ratchet rather than a "must be empty" check: some duplication is
/// correct (two trees citing the one shared rule read alike, which is the
/// intended end state), and demanding zero would push a writer to paraphrase
/// one citation apart. So a line shared and not in the baseline is refused
/// (`.new`), and a baseline line no longer shared is stale (`.stale-baseline`):
/// `buildkit :check --fix` drops it, so the baseline goes on permitting no
/// duplication that is gone. A line that is meant to be shared is added to
/// the baseline by hand, on purpose.
///
/// Settings (project level): `files` (two or more files or folders, relative
/// to the project; a folder means every `.dart` file below it) and `baseline`
/// (the committed file of shared lines, relative to the project: one line per
/// record, blank lines and `#` comments ignored). Without both the rule does
/// nothing.
///
/// The rule came from tom_specs_clitool's `:gate-spec-tree-duplication`
/// (tom_specs checksplit6).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;

import '../rule.dart';

/// Doc-comment lines this long or shorter are not compared.
///
/// Below it a match is usually incidental: `/// The document root.` says
/// nothing a reader could be misled by, and two sources naming the same field
/// alike is no fork. The threshold picks out explanations.
const int docLineMinLength = 45;

/// Every doc-comment line over [docLineMinLength] characters in [path] (a
/// `.dart` file, or every `.dart` file below a folder); empty when [path] is
/// missing.
///
/// Text only: the `///` marker and the whitespace around it are stripped, so
/// two lines differing only in indentation are the same statement, which
/// they are to a reader.
Set<String> docCommentLines(String path) {
  final out = <String>{};
  final Iterable<File> files;
  if (FileSystemEntity.isFileSync(path)) {
    files = [File(path)];
  } else if (FileSystemEntity.isDirectorySync(path)) {
    files = Directory(path).listSync(recursive: true).whereType<File>();
  } else {
    return out;
  }
  for (final file in files) {
    if (!file.path.endsWith('.dart')) continue;
    for (final line in file.readAsLinesSync()) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('///')) continue;
      final text = trimmed.substring(3).trim();
      if (text.length > docLineMinLength) out.add(text);
    }
  }
  return out;
}

/// The baseline's records: every line that is neither blank nor a `#`
/// comment.
Set<String> readDocLineBaseline(File file) => {
  for (final line in file.readAsLinesSync())
    if (line.trim().isNotEmpty && !line.startsWith('#')) line,
};

/// [file] with [lines] dropped from its records, its comments and the order
/// of the records left kept.
void dropDocLineBaselineRecords(File file, Set<String> lines) {
  final kept = [
    for (final line in file.readAsLinesSync())
      if (!lines.contains(line)) line,
  ];
  file.writeAsStringSync('${kept.join('\n')}\n');
}

/// `code.duplicated-doc-lines`: see the library documentation.
class DuplicatedDocLinesRule extends CheckRule {
  const DuplicatedDocLinesRule();

  @override
  String get id => 'code.duplicated-doc-lines';

  @override
  int get version => 1;

  @override
  String get title =>
      'The doc lines forked sources state alike shrink and never grow';

  @override
  String get rationale =>
      'Sources forked from one another carry their explanations along; when '
      'only one is documentation-gated the other\'s copies drift with nothing '
      'saying so. A new shared line is a new fork; a gone one is progress the '
      'baseline records';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget();

  /// The configured sources lie outside the project too: read live.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**'], deterministic: false);

  static const _levels = {ConfigOrigin.project};

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'files',
      defaultValue: null,
      levels: _levels,
      description:
          'Two or more files or folders (every .dart file below a folder), '
          'relative to the project, whose shared doc lines are held to the '
          'baseline.',
    ),
    RuleParameter(
      'baseline',
      defaultValue: null,
      levels: _levels,
      description:
          'The committed file of the shared doc lines, relative to the '
          'project: one per line, blank lines and # comments ignored.',
    ),
  ];

  @override
  bool get fixes => true;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final config = _config(context);
    if (config == null) return const [];
    if (config.error != null) return [config.error!];
    final shared = config.shared();
    final baseline = readDocLineBaseline(config.baselineFile);
    final added = shared.difference(baseline).toList()..sort();
    final stale = baseline.difference(shared).toList()..sort();
    return [
      for (final line in added)
        RuleFinding(
          '$id.new',
          'a doc line newly stated in every one of ${config.files.join(', ')}: '
              'the copies will drift. Move what it explains to one place both '
              'cite, or, when the shared wording is meant, add it to the '
              'baseline by hand and say why in the commit',
          file: config.baselineName,
          evidence: line,
        ),
      for (final line in stale)
        RuleFinding(
          '$id.stale-baseline',
          'a baseline line no longer shared: drop it (buildkit :check --fix '
              '--rule $id), or the baseline goes on permitting it',
          file: config.baselineName,
          evidence: line,
          repeat: 'buildkit :check --fix --rule $id',
        ),
    ];
  }

  @override
  Future<RuleFixResult> fix(RuleContext context) async {
    final config = _config(context);
    if (config == null || config.error != null) return const RuleFixResult();
    final shared = config.shared();
    final stale = readDocLineBaseline(config.baselineFile).difference(shared);
    if (stale.isEmpty) return const RuleFixResult();
    dropDocLineBaselineRecords(config.baselineFile, stale);
    return RuleFixResult(written: [config.baselineName]);
  }

  /// The settings read, or null when the rule is not configured.
  _Config? _config(RuleContext context) {
    final files = context.parameters['files'];
    final baseline = context.parameters['baseline'];
    if (files == null && baseline == null) return null;
    final scope = context.scope.path;
    final prefix = scope.isEmpty ? '' : '$scope/';
    final dir = context.snapshot.absolute(scope);
    final buildFile = '${prefix}buildkit.yaml';
    RuleFinding bad(String message) =>
        RuleFinding('$id.bad-setting', message, file: buildFile);
    if (files is! List || files.length < 2 || files.any((f) => f is! String)) {
      return _Config.failed(bad('`files` names fewer than two paths'));
    }
    if (baseline is! String || baseline.isEmpty) {
      return _Config.failed(bad('`baseline` names no file'));
    }
    final paths = [for (final f in files) '$f'];
    for (final f in paths) {
      // Checked rather than inferred from an empty intersection: a checkout
      // missing one source would otherwise pass having compared nothing.
      final abs = p.normalize(p.join(dir, f));
      if (docCommentLines(abs).isEmpty) {
        return _Config.failed(
          bad('`$f` holds no doc line to compare (missing, or not cloned)'),
        );
      }
    }
    final baselineFile = File(p.join(dir, baseline));
    if (!baselineFile.existsSync()) {
      return _Config.failed(
        bad('no baseline at `$baseline`: write one (one shared line each)'),
      );
    }
    return _Config(
      [for (final f in paths) p.normalize(p.join(dir, f))],
      paths,
      baselineFile,
      '$prefix$baseline',
    );
  }
}

class _Config {
  _Config(this.absolute, this.files, this.baselineFile, this.baselineName)
    : error = null;

  _Config.failed(RuleFinding this.error)
    : absolute = const [],
      files = const [],
      baselineFile = File(''),
      baselineName = '';

  final List<String> absolute;
  final List<String> files;
  final File baselineFile;
  final String baselineName;
  final RuleFinding? error;

  /// The doc lines every source states.
  Set<String> shared() =>
      absolute.map(docCommentLines).reduce((a, b) => a.intersection(b));
}
