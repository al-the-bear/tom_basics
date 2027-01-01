/// `release.bundled-copies`: the copies a project bundles of another
/// repository's files (packed packages, copied resources, a compiled binary)
/// are what that repository's committed HEAD holds, each with the command
/// that repacks it (tom_specs checksplit10/11: the VS Code extension's copies
/// of ai_build, formerly `tomspecs :gate-extension-bundles`).
///
/// A copy is one of two kinds, configured in the project's `buildkit.yaml`:
///
/// * **`commit`** — a record file (JSON) names the source commit the copy
///   was taken at (`commit`, a dotted key) and whether it held uncommitted
///   changes (`dirty`). Stale when a file under `sources` (git pathspecs,
///   relative to the source repository, `:(glob)` and `:(exclude)` magic
///   included) differs between that commit and HEAD, when the copy was dirty,
///   or when a recorded value differs from the one a JSON file holds at HEAD
///   (`values`). A record without a commit, or naming one the repository
///   lacks, cannot be compared (`.unmeasured`). `record` may hold one `*`
///   segment: one copy per match, named by the matched segment. `overrides`
///   names a `pubspec_overrides.yaml` at HEAD: each sibling it names by path
///   adds `<sibling>/lib/**.dart` and `<sibling>/pubspec.yaml` to `sources`.
/// * **`file`** — each copied file is compared byte for byte with its source
///   at HEAD (`files`: copy in the project → source in the repository).
///
/// HEAD is the reference because a repack takes the committed state, so
/// another session's working-tree edit is not reported as a due repack. The
/// rule reads git and files and writes nothing.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;

import '../rule.dart';

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// How many changed files a finding names.
const _fileLimit = 5;

/// `release.bundled-copies`.
class BundledCopiesRule extends CheckRule {
  const BundledCopiesRule();

  @override
  String get id => 'release.bundled-copies';

  @override
  int get version => 1;

  @override
  String get title => 'A bundled copy is what its source repository holds';

  @override
  String get rationale =>
      'tom_specs checksplit11: the VS Code extension bundles packages, '
      'resources and a binary taken from ai_build; a copy behind ai_build\'s '
      'HEAD ships what the source no longer says, and the record of each '
      'copy names the commit it was taken at and the command that repacks it';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget();

  /// It reads another repository's git history: never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['buildkit.yaml'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'source',
      defaultValue: null,
      levels: _levels,
      description:
          'The source repository the copies are taken from (a git checkout), '
          'relative to the project.',
    ),
    RuleParameter(
      'copies',
      defaultValue: null,
      levels: _levels,
      description:
          'The bundled copies: each {name, kind: commit|file, repack}; a '
          'commit copy {record, commit, dirty?, sources, overrides?, '
          'values?: [{record, file, field}]}, a file copy {files: {copy: '
          'source}}. Paths of record and files relative to the project, of '
          'sources, overrides and value files to the source repository.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final source = context.parameters['source'];
    final copies = context.parameters['copies'];
    if (source == null && copies == null) return const [];
    final project = context.snapshot.absolute(context.scope.path);
    if (source is! String || copies is! List) {
      return [_badSetting(context, 'give source (a path) and copies (a list)')];
    }
    final repo = p.normalize(p.join(project, source));
    final git = _Git(repo);
    if (git.head() == null) {
      return [_badSetting(context, '$source is no git checkout with a HEAD')];
    }
    final out = <RuleFinding>[];
    for (final copy in copies) {
      if (copy is! Map) {
        out.add(_badSetting(context, 'a copy is a map: $copy'));
        continue;
      }
      final statuses = switch (copy['kind']) {
        'commit' => _commitCopies(git, project, copy),
        'file' => _fileCopies(git, project, copy),
        _ => null,
      };
      if (statuses == null || copy['name'] is! String) {
        out.add(
          _badSetting(
            context,
            'a copy needs a name and kind commit or file: $copy',
          ),
        );
        continue;
      }
      for (final s in statuses) {
        if (s.state == null) continue;
        out.add(
          RuleFinding(
            'release.bundled-copies.${s.state}',
            '${s.name}: ${s.detail}${_files(s.changed)}',
            file: s.file == null ? null : '${context.scope.path}/${s.file}',
            evidence: s.name,
            repeat: '${copy['repack']} (in ${context.scope.path})',
          ),
        );
      }
    }
    return out;
  }

  RuleFinding _badSetting(RuleContext context, String message) => RuleFinding(
    'release.bundled-copies.bad-setting',
    message,
    file: '${context.scope.path}/buildkit.yaml',
  );
}

String _files(List<String> changed) {
  if (changed.isEmpty) return '';
  final shown = changed.take(_fileLimit).join(', ');
  final more = changed.length > _fileLimit
      ? ' and ${changed.length - _fileLimit} more'
      : '';
  return ': $shown$more';
}

/// One copy and how it stands: [state] null when it is fresh, else
/// `stale`, `unmeasured` or `missing`.
class _Status {
  const _Status(
    this.name,
    this.state,
    this.detail, {
    this.file,
    this.changed = const [],
  });

  final String name;
  final String? state;
  final String detail;

  /// The record or copy, relative to the project.
  final String? file;
  final List<String> changed;
}

List<String> _strings(Object? v) => [
  if (v is List)
    for (final x in v) '$x',
];

Object? _at(Object? json, String? dotted) {
  if (dotted == null) return null;
  var cur = json;
  for (final key in dotted.split('.')) {
    if (cur is! Map) return null;
    cur = cur[key];
  }
  return cur;
}

List<_Status> _commitCopies(_Git git, String project, Map<Object?, Object?> c) {
  final name = '${c['name']}';
  final record = c['record'];
  if (record is! String) {
    return [_Status(name, 'missing', 'the copy names no record file')];
  }
  final segments = p.posix.split(record);
  final star = segments.indexOf('*');
  if (star < 0) {
    return [_commitCopy(git, project, c, name, record)];
  }
  final parent = Directory(p.joinAll([project, ...segments.take(star)]));
  final matches = <String>[
    if (parent.existsSync())
      for (final d in parent.listSync().whereType<Directory>())
        if (File(p.joinAll([d.path, ...segments.skip(star + 1)])).existsSync())
          p.basename(d.path),
  ]..sort();
  if (matches.isEmpty) {
    return [
      _Status(name, 'missing', 'no $record: never built here', file: null),
    ];
  }
  return [
    for (final m in matches)
      _commitCopy(
        git,
        project,
        c,
        '$name $m',
        p.posix.joinAll([
          ...segments.take(star),
          m,
          ...segments.skip(star + 1),
        ]),
      ),
  ];
}

_Status _commitCopy(
  _Git git,
  String project,
  Map<Object?, Object?> c,
  String name,
  String recordPath,
) {
  final file = File(p.join(project, recordPath));
  if (!file.existsSync()) {
    return _Status(name, 'missing', 'no $recordPath: never packed');
  }
  final Object? record;
  try {
    record = jsonDecode(file.readAsStringSync());
  } on FormatException {
    return _Status(
      name,
      'unmeasured',
      '$recordPath is no JSON',
      file: recordPath,
    );
  }
  final reasons = <String>[];
  for (final v in c['values'] is List ? c['values'] as List : const []) {
    if (v is! Map) continue;
    final text = git.showText('${v['file']}');
    final atHead = text == null ? null : _at(_tryJson(text), '${v['field']}');
    final recorded = _at(record, '${v['record']}');
    if (atHead != recorded) {
      reasons.add('${v['record']} $recorded recorded, $atHead at HEAD');
    }
  }
  final from = _at(record, c['commit'] as String?);
  if (from is! String || !git.hasCommit(from)) {
    return _Status(
      name,
      reasons.isEmpty ? 'unmeasured' : 'stale',
      [
        ...reasons,
        from is! String
            ? '$recordPath records no commit (taken before it did)'
            : 'the recorded commit ${_short(from)} is not in the source',
      ].join('; '),
      file: recordPath,
    );
  }
  final sources = [
    ..._strings(c['sources']),
    if (c['overrides'] is String)
      ..._overrideSources(git, c['overrides'] as String),
  ];
  final changed = git.changedSince(from, sources);
  if (changed.isNotEmpty) {
    reasons.add('${changed.length} file(s) changed since ${_short(from)}');
  }
  if (_at(record, c['dirty'] as String?) == true) {
    reasons.add('taken from uncommitted changes at ${_short(from)}');
  }
  return reasons.isEmpty
      ? _Status(name, null, 'taken at ${_short(from)}')
      : _Status(
          name,
          'stale',
          reasons.join('; '),
          file: recordPath,
          changed: changed,
        );
}

Object? _tryJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// The sources of the siblings a `pubspec_overrides.yaml` at HEAD names by
/// path, as pathspecs relative to the source repository.
List<String> _overrideSources(_Git git, String overrides) {
  final text = git.showText(overrides);
  if (text == null) return const [];
  final pathLine = RegExp(r'''^\s+path:\s*['"]?([^'"#\s]+)['"]?''');
  final base = p.posix.dirname(overrides);
  return [
    for (final line in text.split('\n'))
      if (pathLine.firstMatch(line) case final m?)
        if (p.posix.normalize(p.posix.join(base, m[1])) case final sibling
            when !sibling.startsWith('..')) ...[
          ':(glob)$sibling/lib/**/*.dart',
          '$sibling/pubspec.yaml',
        ],
  ];
}

List<_Status> _fileCopies(_Git git, String project, Map<Object?, Object?> c) {
  final name = '${c['name']}';
  final files = c['files'];
  if (files is! Map) {
    return [_Status(name, 'missing', 'the copy names no files')];
  }
  final out = <_Status>[];
  for (final e in files.entries) {
    final copyPath = '${e.key}';
    final sourcePath = '${e.value}';
    final label = '$name:${p.posix.basename(copyPath)}';
    final copy = File(p.join(project, copyPath));
    if (!copy.existsSync()) {
      out.add(_Status(label, 'missing', 'no $copyPath'));
      continue;
    }
    final atHead = git.showBytes(sourcePath);
    if (atHead == null) {
      out.add(
        _Status(
          label,
          'unmeasured',
          '$sourcePath is not at the source\'s HEAD',
          file: copyPath,
        ),
      );
      continue;
    }
    final same = _sameBytes(copy.readAsBytesSync(), atHead);
    out.add(
      same
          ? _Status(label, null, 'equal to $sourcePath')
          : _Status(
              label,
              'stale',
              'differs from $sourcePath at HEAD',
              file: copyPath,
              changed: [sourcePath],
            ),
    );
  }
  return out;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _short(String commit) =>
    commit.length > 8 ? commit.substring(0, 8) : commit;

/// The git questions the rule asks of the source repository.
class _Git {
  _Git(this.root);

  final String root;

  ProcessResult _run(List<String> args, {bool binary = false}) =>
      Process.runSync('git', [
        '-C',
        root,
        ...args,
      ], stdoutEncoding: binary ? null : utf8);

  String? head() {
    if (!Directory(root).existsSync()) return null;
    final r = _run(['rev-parse', 'HEAD']);
    return r.exitCode == 0 ? (r.stdout as String).trim() : null;
  }

  bool hasCommit(String commit) =>
      _run(['cat-file', '-e', '$commit^{commit}']).exitCode == 0;

  List<int>? showBytes(String path) {
    final r = _run(['show', 'HEAD:./$path'], binary: true);
    return r.exitCode == 0 ? r.stdout as List<int> : null;
  }

  String? showText(String path) {
    final bytes = showBytes(path);
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  /// Files under [pathspecs] that differ between [from] and HEAD, relative
  /// to [root], sorted.
  List<String> changedSince(String from, List<String> pathspecs) {
    if (pathspecs.isEmpty) return const [];
    final r = _run([
      'diff',
      '--name-only',
      '--relative',
      from,
      'HEAD',
      '--',
      ...pathspecs,
    ]);
    if (r.exitCode != 0) return const [];
    return [
      for (final l in (r.stdout as String).split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ]..sort();
  }
}
