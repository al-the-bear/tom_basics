/// The current-state rules (workspace_tooling DP-part-rules-6 (a)): a
/// package's shipped text — its `lib/`, `doc/` and `README.md` — is read
/// **as is**, by someone holding the package and nothing else
/// (`documentation_guidelines.md` § 3: history only in the documents meant
/// for it, such as `CHANGELOG.md`).
///
/// - `docs.as-is`: no work-item ids (`tcincb154_ahzj`, `RCK13`, `RC-24`,
///   `Todo 9`, `plan step 4`) and no history narration (`used to return`,
///   `before the fix`, `formerly`, `as before`, a sentence starting
///   `Previously`) in the prose of the shipped files;
/// - `docs.no-ai-citations`: no citation of the AI-state layer — a path under
///   `_ai/` (or one of its own folders written without it), or the bare name
///   of a document that exists under `_ai/quests/` and nowhere in the
///   package's repository. `_ai` is a separate repository, absent from any
///   checkout of the package.
///
/// The prose of a file is what a reader reads as text: the comments of code
/// (`//`, `///`), the lines of Markdown outside fenced blocks (link targets,
/// URLs and HTML comments left out), the drawn text and comments of an SVG
/// figure, the lines of a script, SQL or YAML file; code spans are code. A
/// token shaped like an id
/// (letters then digits, lower-case or ALL-CAPS) is a work-item id unless
/// its stem is a word of the vocabulary (`knownStems`, `knownCaps`): the
/// vocabulary is a closed set of words, so a new quest prefix is reported
/// without anyone adding it. Ported from tom_core's
/// `check_comments_read_as_is.py` and `check_doc_ai_citations.py`.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The shipped text of a package, relative to it.
const defaultShippedRoots = ['lib', 'doc', 'README.md'];

/// The file kinds read.
const shippedTextExtensions = {
  '.dart',
  '.ts',
  '.js',
  '.mjs',
  '.md',
  '.sh',
  '.sql',
  '.svg',
  '.yaml',
};

/// Files that are history by definition, and generated code (repaired by
/// regenerating, never by editing).
final _exemptName = RegExp(
  r'(^CHANGELOG\.md$|\.(b|g|freezed|mocks|gr|reflection|versioner)\.dart$)',
);

/// Lower-case stems that take a numeric suffix in ordinary prose and
/// published vocabulary; every other stem of an id-shaped token is reported.
const defaultKnownStems = [
  // tom_core's vocabulary (check_comments_read_as_is.py).
  'abc', 'address', 'aes', 'api', 'arg', 'argon', 'arm', 'avc', 'base',
  'black', 'code', 'col', 'command', 'container', 'data', 'db', 'dec', 'demo',
  'ean', 'ec', 'ed', 'element', 'es', 'fade', 'field', 'flex', 'form', 'gcm',
  'gsm', 'hs', 'http', 'image', 'iso', 'keepass', 'layer', 'legiondary',
  'level', 'libpkcs', 'list', 'map', 'march', 'material', 'md', 'mp', 'name',
  'names', 'oauth', 'operant', 'opt', 'pass', 'pdf', 'person', 'phase',
  'pkcs', 'prefix', 'python', 'row', 'rs', 'rsa', 'scope', 'scores', 'sha',
  'shade', 'sigusr', 'softhsm', 'libsofthsm', 'spacer', 'sqlite', 'step',
  'street', 'strongpass', 'subtitle', 'time', 'total', 'tz', 'ucs', 'utf',
  'value', 'west', 'white', 'win', 'woff', 'wrap', 'xmlenc',
  // Data types, architectures, encodings and maths.
  'aarch', 'amd', 'float', 'ia', 'int', 'uint', 'latin', 'cp', 'unicode',
  'log', 'ln', 'kernel', 'advapi', 'ipv', 'ext', 'net',
  // Algorithms, codecs and formats.
  'adler', 'bm', 'bz', 'bzip', 'chacha', 'xchacha', 'poly', 'ebur',
  'libebur', 'ffdhe', 'fts', 'hvc', 'mlkem', 'mldsa', 'nistp', 'sec',
  'spake', 'tpm', 'vec', 'vp',
  // Tools, libraries, licences and standards.
  'arc', 'catch', 'eastus', 'gemma', 'gstreamer', 'libgstreamer',
  'iproute', 'mpl', 'nose', 'saml', 'sbt', 'soc', 'tap', 'winsqlite',
  'riscv', 'libbzip', 'fc', 'mac', 'macpro',
  // Identifiers and placeholders prose names (`session1`, `<mode1>`).
  'age', 'exec', 'format', 'key', 'macroname', 'matrix', 'mode', 'node',
  'pkg', 'server', 'session', 'tier',
];

/// ALL-CAPS names a reader can look up: hash and cipher families, media,
/// container and encoding standards, SQL types, signal names.
const defaultKnownCaps = [
  'AES',
  'AWS',
  'EC',
  'ES',
  'FB',
  'FF',
  'HS',
  'INT',
  'ISO',
  'MD',
  'MGF',
  'MP',
  'PDF',
  'PKCS',
  'POP',
  'RFC',
  'RGBA',
  'RS',
  'RT',
  'SHA',
  'SIGUSR',
  'SKU',
  'USR',
  'UTF',
  'X',
  'ZIP',
  'ARM',
  'AS',
  'BM',
  'BZIP',
  'CTAP',
  'DDR',
  'FIDO',
  'FTS',
  'GZIP',
  'HL',
  'IAL',
  'IP',
  'KDBX',
  'MLDSA',
  'MLKEM',
  'PBES',
  'PBKDF',
  'PS',
  'PSD',
  'SAML',
  'SOC',
  'SPAKE',
  'TLS',
  'TPM',
  'TS',
  'VP',
  'VT',
  'CC',
  'CF',
  'ED',
  'EDE',
  'FS',
  'RC',
  'RE',
  'SEV',
];

/// A work-item id in lower case: letters, then digits, optionally the date
/// code the id generator appends (`tcincb154_ahzj`).
final _idShape = RegExp(r'\b([a-z]{2,12})\d+(_[a-zäñößü]{4})?\b');

/// The same in capitals (`RCK13`), as a whole run only — a camelCase
/// identifier (`addressLine1`) never matches.
final _capsShape = RegExp(r'\b([A-Z]{2,12})\d+\b');

/// Hyphenated plan ids (`RC-24`, `D-A3`, `D-RC5-b`); not `G-` guideline
/// ids, `TC-` testkit ids or a bare `C-5` concept code.
final _planId = RegExp(r'\b(RC-\d+|D-(?:RC)?[A-Z]?\d+)\b');

/// A pointer at a numbered row of a plan (`Todo 9`, `plan step 4`).
final _workItemPointer = RegExp(r'\b(Todo|plan step)\s+#?\d+\b');

/// Past-indicative narration about the code's own history.
final _narration = RegExp(
  r'\b(used to (be|been|return|claim|carry|call|stand|reflect|throw|write'
  r'|test|exercise|live|sit|happen|recurse|appear)'
  r'|(before|after|prior to) the fix'
  r'|as before'
  r'|formerly)\b',
  caseSensitive: false,
);

/// The sentence-initial half of the narration rule (case-sensitive).
final _narrationCased = RegExp(
  r'\bPreviously\b(?!-)'
  r'|\bpreviously\s+(the|a|an|it|this|that|these|those|they|we)\b',
);

/// A testkit id in the leading `ID: description` position of a test name:
/// the baseline's join key, exempt.
final _testkitIdPosition = RegExp(r'''['"]\s*[a-z]+\d+(-(?:\d+|\$\w+))?:\s''');

final _codeComment = RegExp(r'(?<![:\w])//+(.*)$');
final _testName = RegExp(
  r'''\b(?:test|group|testWidgets)\s*\(\s*(['"])(.*?)\1''',
);
final _svgComment = RegExp(r'<!--(.*?)(?:-->|$)|^(.*?)-->');
final _svgTag = RegExp(r'<[^>]*>?|^[^<]*>');
final _url = RegExp(r'\b[a-z][a-z0-9+.-]*://\S+');
final _linkTarget = RegExp(r'\]\([^)]*\)');
final _htmlComment = RegExp(r'<!--.*?-->');

/// The comment text and drawn text on one line of an SVG figure.
List<String> svgProse(String line) {
  final found = [
    for (final m in _svgComment.allMatches(line))
      for (final g in [m.group(1), m.group(2)])
        if (g != null && g.isNotEmpty) g,
  ];
  var rest = line.replaceAll(_svgComment, ' ');
  if (rest.contains('{') || rest.contains('}') || rest.contains('=')) {
    // A style rule, or a tag's attributes continued from the line above.
    rest = rest.trimLeft().startsWith('<') ? rest.replaceAll(_svgTag, ' ') : '';
  } else {
    rest = rest.replaceAll(_svgTag, ' ');
  }
  return [...found, rest];
}

/// Whether [t] (a trimmed line) opens or closes a fenced block, given the
/// open [fence]; answers the new fence (`''` outside one) or null when [t]
/// is no fence line.
String? _fenceLine(String t, String fence) {
  final open = RegExp(r'^(`{3,}|~{3,})').firstMatch(t);
  if (open == null) return null;
  if (fence.isEmpty) return open.group(1);
  return t.startsWith(fence) ? '' : fence;
}

/// The prose of every line of [text] (a file with [extension]), by line
/// (1-based); a line without prose is left out. A doc comment's fenced or
/// indented code is code, not prose.
Map<int, List<String>> proseLines(String extension, String text) {
  final out = <int, List<String>>{};
  final lines = text.split('\n');
  var fence = '';
  var commentFence = '';
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final List<String> prose;
    switch (extension) {
      case '.dart' || '.ts' || '.js' || '.mjs':
        var comment = _codeComment.firstMatch(line)?.group(1);
        if (comment != null) {
          final t = comment.trim();
          final f = _fenceLine(t, commentFence);
          if (f != null) {
            commentFence = f;
            comment = null;
          } else if (commentFence.isNotEmpty ||
              comment.startsWith('    ') ||
              comment.startsWith(' \t')) {
            comment = null;
          }
        }
        prose = [?comment, ?_testName.firstMatch(line)?.group(2)];
      case '.svg':
        prose = svgProse(line);
      case '.md':
        final f = _fenceLine(line.trimLeft(), fence);
        if (f != null) {
          fence = f;
          continue;
        }
        if (fence.isNotEmpty) continue;
        prose = [
          line
              .replaceAll(_htmlComment, ' ')
              .replaceAll(_linkTarget, ']')
              .replaceAll(_url, ' '),
        ];
      default:
        prose = [line.replaceAll(_url, ' ')];
    }
    final kept = [
      for (final s in prose)
        if (s.trim().isNotEmpty) s,
    ];
    if (kept.isNotEmpty) out[i + 1] = kept;
  }
  return out;
}

final _codeSpan = RegExp(r'`[^`]*`');
final _longRun = RegExp(r'\S{60,}');

/// Whether the id-shaped match [m] of [chunk] is no prose word: a file
/// extension or a tool name's suffix (`.ps1`, `markdownlint-cli2`), a hex
/// colour (`#ff0000`), a version (`gstreamer1.0`, `TLS1.2`).
bool _notAWord(RegExpMatch m, String chunk, {required bool caps}) {
  final before = m.start == 0 ? '' : chunk[m.start - 1];
  final after = chunk.substring(m.end);
  if (before == '#' || before == '.') return true;
  if (!caps && before == '-') return true;
  return RegExp(r'^\.\d').hasMatch(after);
}

/// The ids [text] defines itself: the first cell of a table row, the first
/// word of a heading (`| GFEAT01 | ... |`, `### TOP26 — ...`). A document
/// that defines its ids is read as is.
Set<String> definedIds(String text) => {
  for (final m in RegExp(
    r'^\s*(?:\|\s*`?|#{1,6}\s+)([A-Za-z]+\d+[\w-]*)',
    multiLine: true,
  ).allMatches(text))
    m.group(1)!,
};

/// The first fault of a line's [prose]: `(kind, token)`, or null. A token
/// in [defined] (the file's own ids) is none.
(String, String)? asIsFault(
  List<String> prose,
  Set<String> knownStems,
  Set<String> knownCaps, {
  Set<String> defined = const {},
}) {
  final chunks = <String>[];
  for (final raw in prose) {
    if (_testkitIdPosition.hasMatch(raw)) continue;
    // Code spans hold identifiers and quoted shapes; long runs are data.
    final chunk = raw.replaceAll(_codeSpan, ' ').replaceAll(_longRun, ' ');
    chunks.add(chunk);
    for (final (shape, known, caps) in [
      (_idShape, knownStems, false),
      (_capsShape, knownCaps, true),
    ]) {
      for (final m in shape.allMatches(chunk)) {
        if (known.contains(m.group(1)) ||
            defined.contains(m.group(0)) ||
            _notAWord(m, chunk, caps: caps)) {
          continue;
        }
        return ('work-item-id', m.group(0)!);
      }
    }
  }
  final line = chunks.join(' ');
  for (final (kind, pattern) in [
    ('plan-id', _planId),
    ('pointer', _workItemPointer),
    ('narration', _narration),
    ('narration', _narrationCased),
  ]) {
    final m = pattern.firstMatch(line);
    if (m != null) return (kind, m.group(0)!);
  }
  return null;
}

const _messages = {
  'work-item-id':
      'names a work item the reader of the package cannot resolve; say what '
      'the code does instead (a todo may name the file, not the other way '
      'round)',
  'plan-id': 'names a plan row the reader of the package cannot resolve',
  'pointer': 'points at a numbered plan row the reader cannot resolve',
  'narration':
      'narrates the code\'s history; say what it does now and why (history '
      'goes to CHANGELOG.md)',
};

/// The shipped files of [context]'s package: the files at or below its
/// `roots`, of the kinds read, minus generated files, changelogs and the
/// `exclude` globs; relative to the Tom root.
List<String> shippedFiles(RuleContext context) {
  final s = context.snapshot;
  final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
  final roots = stringList(context.parameters['roots'], defaultShippedRoots);
  final excludes = [
    for (final g in stringList(context.parameters['exclude'], const []))
      Glob(g, context: p.posix),
  ];
  return [
    for (final f in s.files)
      if (f.startsWith(prefix))
        if (f.substring(prefix.length) case final rel
            when roots.any((r) => rel == r || rel.startsWith('$r/')) &&
                shippedTextExtensions.contains(p.extension(rel)) &&
                !_exemptName.hasMatch(p.basename(rel)) &&
                !excludes.any((g) => g.matches(rel)))
          f,
  ];
}

const _rootsParameter = RuleParameter(
  'roots',
  defaultValue: defaultShippedRoots,
  levels: _levels,
  description: 'The shipped text, relative to the package: folders and files.',
);

const _excludeParameter = RuleParameter(
  'exclude',
  defaultValue: <String>[],
  levels: _levels,
  description:
      'Globs (relative to the package) of shipped files not judged: a file '
      'whose subject is the convention itself.',
);

/// Where the shipped-text rules run: the packages of the workspace's own
/// repositories (a fork's text is its upstream's).
const _shippedTarget = RuleTarget(
  repositoryKinds: {'code', 'workspace'},
  fileGlobs: ['lib/**', 'doc/**', 'README.md'],
);

/// `docs.as-is`.
class DocsAsIsRule extends CheckRule {
  const DocsAsIsRule();

  @override
  String get id => 'docs.as-is';

  @override
  int get version => 1;

  @override
  String get title => 'Shipped text names no work item and narrates no history';

  @override
  String get rationale =>
      'workspace_tooling DP-part-rules-6 (a); '
      'documentation_guidelines.md § 3: documents state the current state, history only in the '
      'documents meant for it (CHANGELOG.md)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => _shippedTarget;

  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['lib/**', 'doc/**', 'README.md'],
    pathParameters: ['roots'],
  );

  @override
  List<RuleParameter> get parameters => const [
    _rootsParameter,
    _excludeParameter,
    RuleParameter(
      'knownStems',
      defaultValue: defaultKnownStems,
      levels: _levels,
      description:
          'Lower-case words that take a numeric suffix in ordinary prose '
          '(`utf8`, `sha256`): an id-shaped token with another stem is a '
          'work-item id.',
    ),
    RuleParameter(
      'knownCaps',
      defaultValue: defaultKnownCaps,
      levels: _levels,
      description: 'ALL-CAPS names a reader can look up (`SHA256`, `RFC7231`).',
    ),
    RuleParameter(
      'extraStems',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'More lower-case words, added to `knownStems` (a package\'s own '
          'published vocabulary).',
    ),
    RuleParameter(
      'extraCaps',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'More ALL-CAPS names, added to `knownCaps` (a model\'s published '
          'section ids, `SBP00`).',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final stems = {
      ...stringList(context.parameters['knownStems'], defaultKnownStems),
      ...stringList(context.parameters['extraStems'], const []),
    };
    final caps = {
      ...stringList(context.parameters['knownCaps'], defaultKnownCaps),
      ...stringList(context.parameters['extraCaps'], const []),
    };
    final out = <RuleFinding>[];
    for (final file in shippedFiles(context)) {
      final text = context.snapshot.text(file);
      if (text == null) continue;
      final defined = definedIds(text);
      for (final e in proseLines(p.extension(file), text).entries) {
        final fault = asIsFault(e.value, stems, caps, defined: defined);
        if (fault == null) continue;
        out.add(
          RuleFinding(
            'docs.as-is.${fault.$1}',
            '`${fault.$2}` ${_messages[fault.$1]}',
            file: file,
            line: e.key,
            evidence: fault.$2,
          ),
        );
      }
    }
    return out;
  }
}

/// A path into the AI-state layer, with or without `_ai/`.
RegExp _aiPath(List<String> folders) => RegExp(
  '(?<![\\w/])(?:${folders.map(RegExp.escape).join('|')})/[\\w./{}-]+',
);

/// The AI path [m] without the sentence's closing punctuation.
String _aiPathText(RegExpMatch m) =>
    m.group(0)!.replaceFirst(RegExp(r'[.,]+$'), '');

/// Whether the AI path [m] of [line] describes the layout rather than
/// citing a document: one folder of it (`_ai/roles/`), or a folder followed
/// by a placeholder (`_ai/quests/<quest>/quest.yaml`).
bool _layoutPath(RegExpMatch m, String line) {
  final path = _aiPathText(m);
  final after = line.substring(m.end);
  if (after.startsWith('<') || after.startsWith('*')) return true;
  final segments = path.split('/').where((x) => x.isNotEmpty).toList();
  return segments.length <= 2 && path.endsWith('/');
}

/// The layout's own files a component reads wherever it runs: a quest's
/// record, a session's live trail.
const defaultRuntimeNames = ['quest.yaml', 'live-trail.md'];

/// A bare document name (`deferred.<quest>.md` written out).
final _documentName = RegExp(r'(?<![\w/.-])[\w.-]+\.(?:md|yaml)\b');

final Map<String, Set<String>?> _questNames = {};
final Map<String, Set<String>> _repositoryNames = {};

Set<String> _walkNames(String root, Set<String> skip, {required bool follow}) {
  final names = <String>{};
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: follow);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (!skip.contains(name)) walk(e);
      } else {
        names.add(name);
      }
    }
  }

  walk(Directory(root));
  return names;
}

/// The names of the documents under `<tomRoot>/_ai/quests/` (each quest's
/// machine-local `history/` left out), read once per isolate; null when the
/// quest tree is not there.
Set<String>? questDocumentNames(String tomRoot) =>
    _questNames.putIfAbsent(tomRoot, () {
      final quests = p.join(tomRoot, '_ai', 'quests');
      if (!Directory(quests).existsSync()) return null;
      return {
        for (final n in _walkNames(quests, {'history'}, follow: true))
          if (n.endsWith('.md') || n.endsWith('.yaml')) n,
      };
    });

/// The repository holding [dir] (its nearest folder with `.git`).
String _repositoryOf(String dir) {
  for (var d = dir; ; d = p.dirname(d)) {
    if (FileSystemEntity.typeSync(p.join(d, '.git')) !=
        FileSystemEntityType.notFound) {
      return d;
    }
    if (p.dirname(d) == d) return dir;
  }
}

/// Every file name of the repository holding [dir], read once per isolate.
Set<String> repositoryFileNames(String dir) {
  final repo = _repositoryOf(dir);
  return _repositoryNames.putIfAbsent(
    repo,
    () => _walkNames(repo, const {
      '.git',
      '.dart_tool',
      'build',
      'node_modules',
      '_ai',
    }, follow: false),
  );
}

/// `docs.no-ai-citations`.
class DocsNoAiCitationsRule extends CheckRule {
  const DocsNoAiCitationsRule();

  @override
  String get id => 'docs.no-ai-citations';

  @override
  int get version => 1;

  @override
  String get title => 'Shipped text cites no document of the AI-state layer';

  @override
  String get rationale =>
      'workspace_tooling DP-part-rules-6 (a): `_ai` is a separate '
      'repository, absent from a checkout of the package, so a shipped file '
      'that defers to a document there strands its reader';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => _shippedTarget;

  /// The quest documents are an input beyond the package: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['lib/**', 'doc/**', 'README.md'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    _rootsParameter,
    _excludeParameter,
    RuleParameter(
      'aiFolders',
      defaultValue: ['_ai', 'quests', 'completion'],
      levels: _levels,
      description:
          'The AI-state layer\'s folder and its own folders written without '
          'it: a path starting with one is a citation.',
    ),
    RuleParameter(
      'runtimePaths',
      defaultValue: ['_ai/trail/'],
      levels: _levels,
      description:
          'Prefixes of `_ai` paths a component operates on in whichever '
          'workspace it runs in (the prompt trail): no citation.',
    ),
    RuleParameter(
      'runtimeNames',
      defaultValue: defaultRuntimeNames,
      levels: _levels,
      description:
          'Names of the layout\'s own files a component reads in whichever '
          'workspace it runs in (a quest\'s record, a live trail): no '
          'citation.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final quest = questDocumentNames(s.tomRoot);
    if (quest == null) {
      throw const RuleCannotRun(
        'the _ai quest tree is not here: quest document names cannot be '
        'checked',
      );
    }
    final reachable = repositoryFileNames(s.absolute(context.scope.path));
    final aiPath = _aiPath(
      stringList(context.parameters['aiFolders'], const ['_ai']),
    );
    final runtime = stringList(context.parameters['runtimePaths'], const [
      '_ai/trail/',
    ]);
    final runtimeNames = stringList(
      context.parameters['runtimeNames'],
      defaultRuntimeNames,
    ).toSet();
    final out = <RuleFinding>[];
    for (final file in shippedFiles(context)) {
      final text = s.text(file);
      if (text == null) continue;
      for (final e in proseLines(p.extension(file), text).entries) {
        final line = e.value.join(' ');
        final path = aiPath
            .allMatches(line)
            .where((m) => !_layoutPath(m, line))
            .map(_aiPathText)
            .where((m) => !runtime.any(m.startsWith))
            .firstOrNull;
        if (path != null) {
          out.add(
            RuleFinding(
              'docs.no-ai-citations.path',
              '`$path` is a path into the AI-state layer, which a reader of '
                  'the package does not have',
              file: file,
              line: e.key,
              evidence: path,
            ),
          );
          continue;
        }
        final name = _documentName
            .allMatches(line)
            .map((m) => m.group(0)!)
            .where(
              (n) =>
                  quest.contains(n) &&
                  !reachable.contains(n) &&
                  !runtimeNames.contains(n),
            )
            .firstOrNull;
        if (name != null) {
          out.add(
            RuleFinding(
              'docs.no-ai-citations.name',
              '`$name` is a quest document, which a reader of the package '
                  'cannot open',
              file: file,
              line: e.key,
              evidence: name,
            ),
          );
        }
      }
    }
    return out;
  }
}
