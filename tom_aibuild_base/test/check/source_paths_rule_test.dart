/// `docs.source-paths` — tom_core's check_doc_source_paths.py: a
/// `**Source:**` pointer names a path on disk (against the repository, the
/// Tom root, the configured roots, or the packages a `**Package:**` line
/// names), and a backticked module directory exists or is recorded as gone.
/// The script's falsification cases are ported: the historical stale part
/// header, the `iding/` directory git never tracked, a planted absent and
/// unrecorded directory, a nested package cited from two places (present
/// and missing), a covered absence, a `.dart` path, and the record read
/// only from where it is configured.
///
/// Test IDs: AIBBAS-SRC-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/source_paths_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_src_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void dir(String rel) =>
      Directory(p.join(root, rel)).createSync(recursive: true);

  /// Runs the rule on the repository `repo` (not a git checkout: its walked
  /// Markdown stands in for the tracked).
  Future<List<String>> run([Map<String, Object?> settings = const {}]) async {
    const rule = SourcePathsRule();
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.repository, 'repo'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'repo',
          files: listScopeFiles(root, p.join(root, 'repo')),
        ),
      ),
    );
    return [
      for (final f in findings) '${f.code} ${f.file}:${f.line} ${f.evidence}',
    ];
  }

  /// A repository of two packages: tom_ui (its forms moved from
  /// `tomclient/forms/` to `forms/`) and tom_kernel.
  void repository() {
    write('repo/tom_ui/pubspec.yaml', 'name: tom_ui\n');
    write('repo/tom_ui/lib/src/forms/tom_form.dart', 'class TomForm {}\n');
    write('repo/tom_ui/lib/src/observing/observer.dart', '\n');
    write('repo/tom_kernel/pubspec.yaml', 'name: tom_kernel\n');
    write('repo/tom_kernel/lib/src/observable/observable.dart', '\n');
  }

  test('AIBBAS-SRC-1: the historical fault: a part header naming the moved '
      '`lib/src/tomclient/forms/` is unresolved while its subsection, naming '
      'where the forms went, is not; a hard line break after the pointer '
      'is no part of it [2026-12-28]', () async {
    repository();
    write('repo/tom_ui/doc/state.md', '''
# State management

## Part 2: Forms

**Source:** `tom_ui/lib/src/tomclient/forms/`

### Binding

**Source:** `tom_ui/lib/src/forms/`
''');
    expect(await run(), [
      'docs.source-paths.unresolved repo/tom_ui/doc/state.md:5 '
          'tom_ui/lib/src/tomclient/forms/',
    ]);
  });

  test('AIBBAS-SRC-2: a pointer resolves against the repository, the Tom '
      'root and the configured roots; a package-relative path only under a '
      '**Package:** line naming the package in backticks, at most three '
      'lines above [2026-12-28]', () async {
    repository();
    write('sibling/uam_sample/lib/main.dart', '\n');
    write('repo/doc/pointers.md', '''
# Pointers

**Source:** `tom_ui/lib/src/forms/tom_form.dart` and `tom_kernel/lib/src/observable/`

**Source:** `repo/tom_ui/lib/src/observing/`

**Source:** `uam_sample/lib/main.dart`

**Package:** `tom_kernel`

**Status:** current
**Source:** `lib/src/observable/observable.dart`

**Packages:** `tom_ui`, `tom_kernel`
**Source:** `lib/src/forms/` and `lib/src/observable/`

Text.

**Source:** `lib/src/observing/observer.dart`

**Package:** tom_ui
**Source:** `lib/src/observing/observer.dart`

**Package:** `tom_ui`
x
y
z
**Source:** `lib/src/observing/observer.dart`

**Package:** `tom_kernel`
**Source:** `lib/src/gone.dart`
''');
    expect(await run(), [
      'docs.source-paths.unresolved repo/doc/pointers.md:7 '
          'uam_sample/lib/main.dart',
      'docs.source-paths.unresolved repo/doc/pointers.md:19 '
          'lib/src/observing/observer.dart',
      'docs.source-paths.unresolved repo/doc/pointers.md:22 '
          'lib/src/observing/observer.dart',
      'docs.source-paths.unresolved repo/doc/pointers.md:28 '
          'lib/src/observing/observer.dart',
      'docs.source-paths.unresolved repo/doc/pointers.md:31 '
          'lib/src/gone.dart',
    ]);
    expect(
      await run({
        'roots': ['../sibling'],
      }),
      hasLength(4),
      reason: 'the sibling repository resolves uam_sample/',
    );
  });

  test('AIBBAS-SRC-3: the message names the packages a pointer was read '
      'relative to; a fenced block is not read; test fixtures are excluded '
      '[2026-12-28]', () async {
    repository();
    write('repo/tom_kernel/README.md', '''
# Kernel

**Package:** `tom_kernel`
**Source:** `lib/src/gone/`

```markdown
**Source:** `lib/src/also_gone/`
```
''');
    write('repo/test/fixtures/doc.md', '**Source:** `nowhere/`\n');
    const rule = SourcePathsRule();
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.repository, 'repo'),
        parameters: {for (final x in rule.parameters) x.name: x.defaultValue},
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'repo',
          files: listScopeFiles(root, p.join(root, 'repo')),
        ),
      ),
    );
    expect(
      [for (final f in findings) f.message],
      [
        'the **Source:** pointer `lib/src/gone/` (relative to tom_kernel) names '
            'nothing on disk',
      ],
    );
  });

  test(
    'AIBBAS-SRC-4: the `iding/` fault: a module directory git never '
    'tracked is absent, and is a fault until a removal record names it; '
    'a record naming it without backticks does not count [2026-12-28]',
    () async {
      repository();
      write('repo/tom_ui/doc/review_findings.md', '''
# Review findings

The id helpers in `lib/src/tomclient/iding/` were never used.
''');
      write('records/removed.md', '# Removed\n\n- `camera`\n- iding\n');
      final records = {
        'removalRecords': ['../records'],
      };
      const fault =
          'docs.source-paths.unrecorded repo/tom_ui/doc/review_findings.md:3 '
          'lib/src/tomclient/iding/';
      expect(await run(), [fault]);
      expect(await run(records), [fault]);
      write('records/removed.md', '# Removed\n\n- `camera`\n- `iding`\n');
      expect(await run(records), isEmpty);
      expect(await run({'directoryClaims': false}), isEmpty);
    },
  );

  test('AIBBAS-SRC-5: a planted absent directory is a fault; one that exists, '
      'an absent one the record covers, and a `.dart` path (the pointer '
      'check\'s) are not; a package-relative claim outside every package is '
      'not judged [2026-12-28]', () async {
    repository();
    write('repo/tom_ui/README.md', '''
# UI

- `lib/src/forms/` holds the forms.
- `lib/src/planted_absent/` holds nothing.
- `lib/src/camera/` was removed.
- `lib/src/forms/tom_form.dart` and `lib/src/gone/x.dart` are files.
- `tom_kernel/lib/src/observable/` and `tom_kernel/lib/src/scanning/`.
''');
    write('repo/README.md', '`lib/src/anything/` is read in no package.\n');
    write('records/removed.md', '`camera`\n');
    expect(
      await run({
        'removalRecords': ['../records/*.md'],
      }),
      [
        'docs.source-paths.unrecorded repo/tom_ui/README.md:4 '
            'lib/src/planted_absent/',
        'docs.source-paths.unrecorded repo/tom_ui/README.md:7 '
            'tom_kernel/lib/src/scanning/',
      ],
    );
  });

  test('AIBBAS-SRC-6: a nested package is found by its name wherever the '
      'claim is written: present, it passes from both places; missing, it is '
      'reported from both [2026-12-28]', () async {
    repository();
    write('repo/tom_samples/advanced_ops_server/pubspec.yaml', 'name: x\n');
    dir('repo/tom_samples/advanced_ops_server/lib/src/jobs');
    write(
      'repo/tom_samples/advanced_ops_server/README.md',
      'Jobs live in `advanced_ops_server/lib/src/jobs/`.\n',
    );
    write(
      'repo/tom_ui/doc/notes.md',
      '- Cites `advanced_ops_server/lib/src/jobs/`.\n',
    );
    expect(await run(), isEmpty);
    Directory(
      p.join(root, 'repo/tom_samples/advanced_ops_server/lib/src/jobs'),
    ).deleteSync();
    expect(await run(), [
      'docs.source-paths.unrecorded '
          'repo/tom_samples/advanced_ops_server/README.md:1 '
          'advanced_ops_server/lib/src/jobs/',
      'docs.source-paths.unrecorded repo/tom_ui/doc/notes.md:1 '
          'advanced_ops_server/lib/src/jobs/',
    ]);
  });

  test('AIBBAS-SRC-7: the record is read only where it is configured — a '
      'name the repository\'s own README carries covers nothing — and as a '
      'file, a folder (its `*.md`) or a glob [2026-12-28]', () async {
    repository();
    write('repo/tom_ui/README.md', '`lib/src/qrcode/` was removed.\n');
    write('repo/README.md', 'Removed: `qrcode`.\n');
    write('records/a/history.md', 'Removed: `qrcode`.\n');
    write('records/a/history.txt', 'Removed: `other`.\n');
    const fault =
        'docs.source-paths.unrecorded repo/tom_ui/README.md:1 '
        'lib/src/qrcode/';
    expect(await run(), [fault]);
    for (final entry in [
      '../records/a/history.md',
      '../records/a',
      '../records/a/hist*.md',
    ]) {
      expect(
        await run({
          'removalRecords': [entry],
        }),
        isEmpty,
        reason: entry,
      );
    }
    expect(
      await run({
        'removalRecords': ['../records/a/*.txt'],
      }),
      [fault],
    );
  });

  test('AIBBAS-SRC-8: the readers: pointers with their packages, and '
      'directory claims, outside fences; a **Source:** line holds pointers, '
      'not claims [2026-12-28]', () {
    expect(
      [
        for (final (line, paths, packages) in sourcePointers(
          '**Package:** `a`\n\n**Source:** `lib/x.dart` and `lib/y/`\n'
          '```\n**Source:** `z`\n```\n',
        ))
          '$line $paths $packages',
      ],
      ['3 [lib/x.dart, lib/y/] [a]'],
    );
    expect(
      directoryClaims(
        '`lib/src/a/` `pkg/lib/src/b/c/` `lib/src/d.dart` `Lib/src/e/`\n'
        '```\n`lib/src/f/`\n```\n**Source:** `lib/src/g/`\n',
      ),
      [(1, 'lib/src/a'), (1, 'pkg/lib/src/b/c')],
    );
  });

  test('AIBBAS-SRC-9: a pointer to a sibling of its document resolves; one '
      'to a sibling of another folder does not [2026-12-29]', () async {
    write('repo/quests/webwork/research_a.md', '# A\n');
    write(
      'repo/quests/webwork/plan.md',
      '# Plan\n\n**Source:** `research_a.md` §1\n',
    );
    write(
      'repo/quests/other/plan.md',
      '# Plan\n\n**Source:** `research_a.md`\n',
    );
    expect(await run(), [
      'docs.source-paths.unresolved repo/quests/other/plan.md:3 research_a.md',
    ]);
  });

  test('AIBBAS-SRC-10: a changelog records older states: the folder a '
      'release removed is no claim there [2026-12-29]', () async {
    repository();
    write(
      'repo/tom_ui/CHANGELOG.md',
      '# 2.0.0\n\n- `lib/src/tomclient/` removed\n',
    );
    write('repo/tom_ui/doc/x.md', '# X\n\nSee `lib/src/tomclient/`.\n');
    expect(await run(), [
      'docs.source-paths.unrecorded repo/tom_ui/doc/x.md:3 lib/src/tomclient/',
    ]);
  });
}
