/// Pass 4, QUOTATIONS (`ai.quotations`): ported from
/// `_ai/schemas/test_document_claims.py`.
///
/// The Python cases read a real file of the tree; these build a code
/// workspace in a temp folder (a `tom_ai/core` with the quoted file), so a
/// case asserts the matcher on known lines. The corpus case
/// (AIBBAS-TQU-10) reads the live tree and is skipped where there is none.
///
/// Test IDs: AIBBAS-TQU-1..19.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/document_claims.dart';

const quotedFile =
    'tom_ai/core/tom_core_server/example/little_things/'
    'little_things_example.dart';

const _source = '''
// A source file the documents quote.
import 'package:tom_core_server/tom_core_server.dart';

void main() {
  final server = TomServer();
  server.register(LittleThings());
  final answer = server.ask('six times seven');
  print(answer); // 42
  server.close();
}
''';

String? _liveTomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

void main() {
  late Directory tmp;
  late String workspace;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_tqu_');
    workspace = p.join(tmp.path, 'ws');
    final f = File(p.join(workspace, quotedFile));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(_source);
  });
  tearDown(() {
    tmp.deleteSync(recursive: true);
    forgetCorpusCaches();
  });

  /// Four consecutive significant lines of the quoted file.
  List<String> sourceLines() => [
    for (final l in _source.split('\n'))
      if (l.trim().isNotEmpty) l,
  ].sublist(3, 7);

  String document(List<String> body, [String claim = quotedFile]) =>
      '# probe\n\n```dart\n${body.join('\n')}\n```\n\nFrom `$claim`.\n';

  String captionDocument(List<String> body, [String claim = quotedFile]) =>
      '# probe\n\n```dart\n${body.join('\n')}\n```\n\n*(from `$claim`)*\n';

  List<AiFinding> findingsFor(String text) {
    final found = <AiFinding>[];
    checkDocument('_ai/quests/probe.md', text, [workspace], found);
    return found;
  }

  test('AIBBAS-TQU-1: a block that is in the file, unchanged, reports '
      'nothing (verbatim) [2026-12-25]', () {
    expect(findingsFor(document(sourceLines())), isEmpty);
  });

  test('AIBBAS-TQU-2: a block that is nowhere in the file is reported '
      '(fabricated) [2026-12-25]', () {
    final f = findingsFor(document(['final x = notInTheFile;']));
    expect(f, hasLength(1));
    expect(f.single.kind, 'quotation-not-in-source');
    expect(f.single.path, '_ai/quests/probe.md');
    expect(f.single.field, 'line 3');
    expect(f.single.target, quotedFile);
  });

  test('AIBBAS-TQU-3: the file\'s own lines, reversed, are reported '
      '(wrong_order) [2026-12-25]', () {
    expect(
      findingsFor(document(sourceLines().reversed.toList())),
      hasLength(1),
    );
  });

  test('AIBBAS-TQU-4: a gap in the middle of a quotation is not a defect '
      '(abridged) [2026-12-25]', () {
    final l = sourceLines();
    expect(findingsFor(document([l.first, l.last])), isEmpty);
  });

  test('AIBBAS-TQU-5: a trailing comment the document added is not a '
      'defect (annotated) [2026-12-25]', () {
    expect(
      findingsFor(document(['${sourceLines().first}  // added here'])),
      isEmpty,
    );
  });

  test('AIBBAS-TQU-6: an explicit elision marker is skipped (elision) '
      '[2026-12-25]', () {
    final l = sourceLines();
    expect(findingsFor(document([l.first, '// ...', l.last])), isEmpty);
  });

  test('AIBBAS-TQU-7: one fabricated line among true ones is still '
      'reported (one_wrong_line) [2026-12-25]', () {
    final l = sourceLines();
    expect(
      findingsFor(document([...l.sublist(0, 2), 'nope();', ...l.sublist(2)])),
      hasLength(1),
    );
  });

  test('AIBBAS-TQU-8: a path the check cannot resolve is not called a '
      'broken quotation (unresolvable_claim_is_silent) [2026-12-25]', () {
    expect(
      findingsFor(document(['anything at all;'], 'no/such/file.dart')),
      isEmpty,
    );
  });

  test('AIBBAS-TQU-9: only `From` claims quotation; "Adapted from" claims '
      'nothing (marker_is_narrow) [2026-12-25]', () {
    expect(
      findingsFor(
        '# probe\n\n```dart\nfinal x = notInTheFile;\n```\n\n'
        'Adapted from `$quotedFile`.\n',
      ),
      isEmpty,
    );
  });

  final live = _liveTomRoot();
  test('AIBBAS-TQU-10: the real corpus has attributed blocks that resolve, so '
      'the pass is not vacuous (the_corpus_is_actually_read) [2026-12-25]', () {
    final roots = [
      for (final r in codeRoots(live!)) r.isEmpty ? live : p.join(live, r),
    ];
    expect(roots, isNotEmpty);
    final quests = Directory(p.join(live, '_ai', 'quests'));
    var attributed = 0;
    for (final e in quests.listSync(recursive: true, followLinks: false)) {
      if (e is! File || !e.path.endsWith('.md')) continue;
      if (isQuotationTrail(e.path)) continue;
      if (p
          .split(p.relative(e.path, from: quests.path))
          .any((s) => s.startsWith('.'))) {
        continue;
      }
      final text = e.readAsStringSync();
      final rs = [for (final w in roots) ...searchRoots(text, w)];
      for (final claim in attributions(text.split('\n')).values) {
        if (resolveClaim(claim, rs) != null) attributed++;
      }
    }
    expect(attributed, greaterThanOrEqualTo(5));
  }, skip: live == null ? 'no Tom root above the package' : false);

  test('AIBBAS-TQU-11: `*(from `path`)*` attributes a block as `From` does '
      '(caption_form_is_read) [2026-12-25]', () {
    expect(
      findingsFor(captionDocument(['final x = notInTheFile;'])),
      hasLength(1),
    );
  });

  test('AIBBAS-TQU-12: a source line the formatter split in two is caught '
      '(a_rewrapped_source_line_is_caught) [2026-12-25]', () {
    final l = sourceLines();
    final joined = ['${l[0]} ${l[1].trim()}', ...l.sublist(2)];
    expect(unplacedLine(l, joined), isNotNull);
  });

  test('AIBBAS-TQU-13: attributions that resolve to nothing are a finding '
      'of the run (an_unread_corpus_is_a_finding) [2026-12-25]', () {
    final r = checkQuotations({
      '_ai/quests/probe.md': document(sourceLines()),
    }, const []);
    expect(r.attributed, 1);
    expect(r.compared, 0);
    expect([for (final f in r.findings) f.kind], ['quotation-corpus-unread']);
    expect(r.findings.single.path, isNull);
  });

  test('AIBBAS-TQU-14: codeRoots finds the workspace from a root above it '
      '(a_workspace_is_found_from_the_fleet_root) [2026-12-25]', () {
    expect(codeRoots(tmp.path), ['ws']);
    final fleet = p.join(tmp.path, 'fleet', 'org', 'team');
    Directory(
      p.join(fleet, 'ws2', 'tom_ai', 'core'),
    ).createSync(recursive: true);
    expect(codeRoots(p.join(tmp.path, 'fleet')), ['org/team/ws2']);
  });

  test('AIBBAS-TQU-15: the build-tool tests\' workspace clone is no code '
      'root (a_test_workspace_clone_is_not_a_code_root) [2026-12-25]', () {
    final base = p.join(tmp.path, 'clone');
    for (final name in ['ws', 'ws_testclone']) {
      Directory(
        p.join(base, name, 'tom_ai', 'core'),
      ).createSync(recursive: true);
      Directory(p.join(base, name, '.git')).createSync(recursive: true);
    }
    File(
      p.join(base, 'ws_testclone', '.git', 'tom_workspace_clone.json'),
    ).writeAsStringSync('{}');
    expect(codeRoots(base), ['ws']);
  });

  test('AIBBAS-TQU-16: a marker after a closing fence attributes the block '
      'above, not the next block (one marker, one block) [2026-12-25]', () {
    final text =
        '# probe\n\n```dart\n${sourceLines().join('\n')}\n```\n\n'
        'From `$quotedFile`.\n\n```sh\ndart run x.dart\n```\n';
    expect(findingsFor(text), isEmpty);
    expect(attributions(text.split('\n')).keys.single, (2, 7));
  });

  test('AIBBAS-TQU-17: a package-relative claim resolves through the '
      'document\'s path-on-disk sentence [2026-12-25]', () {
    final text =
        'The package is `tom_core_server/example/` — on disk.\n\n'
        '```dart\nnope();\n```\n\nFrom `little_things/little_things_example.dart`.\n';
    final f = findingsFor(text);
    expect(f, hasLength(1));
    expect(f.single.target, 'little_things/little_things_example.dart');
  });

  test('AIBBAS-TQU-18: a trail document is never judged [2026-12-25]', () {
    final r = checkQuotations(
      {
        '_ai/quests/q/history/old.md': document(['nope();']),
      },
      [workspace],
    );
    expect(r.attributed, 0);
    expect(r.findings, isEmpty);
  });

  test('AIBBAS-TQU-19: the finding message cuts the missing line at 70 '
      'characters, and CRLF documents are read as text mode reads them '
      '[2026-12-25]', () {
    final long = 'x' * 100;
    final f = findingsFor(document([long]).replaceAll('\n', '\r\n'));
    expect(f, hasLength(1));
    expect(f.single.detail, contains('`${'x' * 70}`'));
    expect(
      f.single.toRuleFinding('ai.quotations').code,
      'ai.quotations.quotation-not-in-source',
    );
  });
}
