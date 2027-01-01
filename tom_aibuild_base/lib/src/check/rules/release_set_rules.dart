/// The release-set rules (repository): a release set — a fixed set of
/// packages released together, named by a release-set manifest — holds its
/// dependency closure (`release.closure`), says why a member is behind what
/// pub.dev carries (`release.drift`), and ships every file git tracks
/// (`release.archive-ignores`).
///
/// Each rule reads the manifest its setting `manifest` names (a path relative
/// to the repository the rule runs on); without it the rule does nothing, so
/// the rules are opt-in per repository. The manifest's format is
/// `doc/check_runner.md` § The release-set manifest; the members' directories
/// in it are relative to the workspace folder holding the repository (the
/// nearest folder above it with a `buildkit_master.yaml`, else the Tom
/// root).
///
/// The rules came from tom_specs_clitool's gates `:gate-release-closure`,
/// `:gate-release-drift` and its archive-ignore test (tom_specs checksplit5);
/// the libraries behind them are `../release/`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart'
    show findWorkspaceRootOrNull;
import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;
import 'package:yaml/yaml.dart';

import '../release/pub_archive_ignores.dart';
import '../release/release_closure.dart';
import '../release/release_drift.dart';
import '../rule.dart';

const _levels = {ConfigOrigin.workspace, ConfigOrigin.repository};

const _manifestParameter = RuleParameter(
  'manifest',
  defaultValue: null,
  levels: _levels,
  description:
      'The release-set manifest, relative to the repository (unset: the rule '
      'does nothing). Its members\' directories are relative to the workspace '
      'folder (the nearest buildkit_master.yaml above the repository).',
);

/// The manifest at the repository's setting, or null when unset.
String? _manifestPath(RuleContext context) {
  final m = context.parameters['manifest'];
  if (m is! String || m.isEmpty) return null;
  return p.join(context.snapshot.absolute(context.scope.path), m);
}

/// The folder the manifest's member directories are relative to: the
/// workspace folder holding the repository (its nearest
/// `buildkit_master.yaml`), else the Tom root.
String _workspaceRoot(RuleContext context) =>
    findWorkspaceRootOrNull(context.snapshot.absolute(context.scope.path)) ??
    context.snapshot.tomRoot;

/// The manifest file as the findings name it (workspace-relative).
String _manifestFile(RuleContext context) {
  final scope = context.scope.path;
  final m = context.parameters['manifest'] as String;
  return scope.isEmpty ? m : '$scope/$m';
}

/// A finding for a manifest that does not read.
RuleFinding _unreadable(String rule, RuleContext context, Object error) =>
    RuleFinding(
      '$rule.manifest',
      'the release-set manifest does not read: $error',
      file: _manifestFile(context),
    );

/// `release.closure`: no member reaches a forbidden package, every edge out
/// of the set is an approved crossing or third-party, a `path:` dependency
/// resolves to the member's own directory, and every listed directory
/// exists.
class ReleaseClosureRule extends CheckRule {
  const ReleaseClosureRule();

  @override
  String get id => 'release.closure';

  @override
  int get version => 1;

  @override
  String get title => 'The release set holds its dependency closure';

  @override
  String get rationale =>
      'A package excluded from a release is excluded only if no member '
      'reaches it through its dependency graph: one edge pulls the excluded '
      'plane back in; an edge out of the set is either an approved, published '
      'crossing or third-party';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget();

  /// The pubspecs and overrides of every member and crossing: read live.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['**/pubspec.yaml', '**/pubspec_overrides.yaml', '**.yaml'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [_manifestParameter];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final path = _manifestPath(context);
    if (path == null) return const [];
    final ReleaseManifest manifest;
    try {
      manifest = ReleaseManifest.load(path);
    } on FormatException catch (e) {
      return [_unreadable(id, context, e.message)];
    }
    final report = checkReleaseClosure(
      manifest: manifest,
      workspaceRoot: _workspaceRoot(context),
    );
    return [
      for (final v in report.violations)
        RuleFinding(
          '$id.${_kebab(v.kind.name)}',
          v.describe(),
          file: _manifestFile(context),
          evidence: '${v.from} -> ${v.to}',
        ),
    ];
  }
}

/// `release.drift`: every member is at the tree of the commit its current
/// version was published from (the commit that set the version, or the
/// manifest's `published_from:` record), or the manifest's
/// `unpublished_drift:` says why not.
class ReleaseDriftRule extends CheckRule {
  const ReleaseDriftRule();

  @override
  String get id => 'release.drift';

  @override
  int get version => 1;

  @override
  String get title =>
      'Every release-set member is at its published tree, or says why not';

  @override
  String get rationale =>
      'A member changed since the commit its version was published from has '
      'unpublished changes that nothing on pub.dev reports; the manifest\'s '
      'unpublished_drift: records why a member is knowingly behind';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget();

  /// The git history of every member: read live.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [_manifestParameter];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final path = _manifestPath(context);
    if (path == null) return const [];
    final ReleaseDriftReport report;
    try {
      report = computeReleaseDrift(
        workspaceRoot: _workspaceRoot(context),
        manifestPath: path,
      );
    } on FormatException catch (e) {
      return [_unreadable(id, context, e.message)];
    }
    final file = _manifestFile(context);
    return [
      for (final d in report.violations)
        if (d.versionCommit == null)
          RuleFinding(
            '$id.no-version-commit',
            '${d.package} ${d.version}: no commit set this version, so there '
                'is nothing to measure its drift from; commit the version, or '
                'record why under unpublished_drift:',
            file: file,
            evidence: d.directory,
          )
        else
          RuleFinding(
            '$id.unacknowledged',
            '${d.package} ${d.version}: ${d.changedFiles.length} file(s) '
                'changed since ${d.versionCommit!.substring(0, 8)} '
                '(${d.changedFiles.take(3).join(', ')}'
                '${d.changedFiles.length > 3 ? ', ...' : ''}); publish it at a '
                'new version, or record why it is behind under '
                'unpublished_drift:',
            file: file,
            evidence: d.directory,
          ),
      for (final k in report.unknownAcknowledgements)
        RuleFinding(
          '$id.unknown-acknowledgement',
          'unpublished_drift: names $k, which the release set does not hold',
          file: file,
          evidence: k,
        ),
    ];
  }
}

/// `release.archive-ignores`: no file git tracks in a member is left out of
/// its archive by a `.gitignore` (asked of `dart pub publish --dry-run`).
class ReleaseArchiveIgnoresRule extends CheckRule {
  const ReleaseArchiveIgnoresRule();

  @override
  String get id => 'release.archive-ignores';

  @override
  int get version => 1;

  @override
  String get title =>
      'No file git tracks is dropped from a member\'s archive by a .gitignore';

  @override
  String get rationale =>
      'git and pub read ignore negations differently, so a tracked file can '
      'be missing from the archive pub uploads; only pub can say what it '
      'ships. A file meant to stay out belongs in the .pubignore';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget();

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    _manifestParameter,
    RuleParameter(
      'dart',
      defaultValue: 'dart',
      levels: _levels,
      description: 'The dart executable the dry runs are made with.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final path = _manifestPath(context);
    if (path == null) return const [];
    final ReleaseManifest manifest;
    try {
      manifest = ReleaseManifest.load(path);
    } on FormatException catch (e) {
      return [_unreadable(id, context, e.message)];
    }
    final root = _workspaceRoot(context);
    final dart = '${context.parameters['dart'] ?? 'dart'}';
    final out = <RuleFinding>[];
    for (final MapEntry(key: name, value: dir) in manifest.releaseSet.entries) {
      final absolute = p.join(root, dir);
      final pubspec = File(p.join(absolute, 'pubspec.yaml'));
      if (!pubspec.existsSync()) continue;
      final y = loadYaml(pubspec.readAsStringSync());
      if (y is YamlMap && y['publish_to'] == 'none') continue;
      final r = await checkPubArchiveIgnores(
        absolute,
        packageName: name,
        dartExecutable: dart,
      );
      if (!r.ran) {
        out.add(
          RuleFinding(
            '$id.not-run',
            '$name: dart pub publish --dry-run did not list the archive, so '
                'what it leaves out is unknown: ${_lastLine(r.output)}',
            file: '$dir/pubspec.yaml',
          ),
        );
        continue;
      }
      for (final f in r.ignoredFiles) {
        out.add(
          RuleFinding(
            '$id.dropped',
            '$name: $f is tracked by git but a .gitignore drops it from the '
                'archive; un-ignore it, or name it in the .pubignore when it '
                'is meant to stay out',
            file: '$dir/$f',
            evidence: f,
          ),
        );
      }
    }
    return out;
  }
}

String _kebab(String camel) =>
    camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '-${m[0]!.toLowerCase()}');

String _lastLine(String output) {
  final lines = [
    for (final l in output.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  return lines.isEmpty ? 'no output' : lines.last;
}
