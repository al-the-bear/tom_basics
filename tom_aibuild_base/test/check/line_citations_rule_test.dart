/// `docs.line-citations` — tom_core's check_source_citations.py: a comment,
/// figure or guide cites a line number instead of naming a thing. The
/// script's falsification cases in both directions (planted `cross` and
/// `self` faults, every non-Dart target in both hosts and every spelling;
/// permalinks, stack frames, anchors, ports, hosts, geometry and Dart code
/// silent), the scope boundary of navigating Markdown, the figure that
/// collected five citations, and the replay of the nine pins tom_core
/// 32e54157 removed beside their repaired forms.
///
/// Test IDs: AIBBAS-LCI-1..11.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_lci_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = LineCitationsRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          'enabled': true,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );
    return [
      for (final f in findings)
        '${f.code.split('.').last} ${f.file!.substring(project.length + 1)}'
            ':${f.line}',
    ];
  }

  /// A package whose files carry every kind of file a citation may name.
  void package(String name) {
    write('$name/pubspec.yaml', 'name: $name\n');
    write('$name/lib/$name.dart', 'class TomForm {}\n');
    for (final f in [
      'doc/audit.md',
      'db/schema.sql',
      'config/app.yaml',
      'tool/gen.py',
      'doc/figure.svg',
      'doc/notes.markdown',
    ]) {
      write('$name/$f', '\n');
    }
  }

  test('AIBBAS-LCI-1: a planted `self` and `cross` fault in a Dart comment, '
      'and the original `self` fault, are reported; their named forms are '
      'not [2026-12-28]', () async {
    package('pkg');
    write('pkg/lib/src/a.dart', '''
// Per the class contract (lines 13-17): only a `disabled` parent
/// caps its subtree; see tom_form.dart:214 for the rest.
// Per the class contract (`TomForm`): only a `disabled` parent
/// caps its subtree; see `TomForm.validate` for the rest.
void f() {}
''');
    expect(await run('pkg'), [
      'self lib/src/a.dart:1',
      'cross lib/src/a.dart:2',
    ]);
  });

  test('AIBBAS-LCI-2: every non-Dart target (.md, .sql, .yaml, .py, .svg) '
      'in both hosts, path-prefixed, with a spaced colon and upper-case, is '
      'a `cross` citation; the longest extension wins (`.markdown`) '
      '[2026-12-28]', () async {
    package('pkg');
    const targets = [
      'audit.md:496',
      'schema.sql:12',
      'app.yaml:3',
      'gen.py:40',
      'figure.svg:7',
      'notes.markdown:12',
      '../tom_core_server/doc/audit.md:496',
      'audit.md : 496',
      'AUDIT.MD:496',
      'Schema.SQL :12',
    ];
    write(
      'pkg/lib/src/b.dart',
      [
        for (final t in targets) '/// The reason is in `$t`.',
        'void f() {}',
      ].join('\n'),
    );
    write(
      'pkg/doc/guide.md',
      [for (final t in targets) 'The reason is in `$t`.'].join('\n'),
    );
    expect(await run('pkg'), [
      for (var i = 1; i <= targets.length; i++) 'cross doc/guide.md:$i',
      for (var i = 1; i <= targets.length; i++) 'cross lib/src/b.dart:$i',
    ]);
  });

  test(
    'AIBBAS-LCI-3: the stable forms and non-citations are silent: a '
    'pinned permalink, a `file://` stack frame, an anchor link, '
    '§"Section Name", `server.port: 8080`, `127.0.0.1:3307`, a line 2 '
    'pixels wide, a file named without a line, a bare `:12`, and a '
    'citation that is Dart code rather than a comment [2026-12-28]',
    () async {
      package('pkg');
      const prose = [
        'See https://github.com/o/r/blob/0a1b2c3/lib/src/x.dart:807 for it.',
        '#0 Foo.bar (file:///Users/me/pkg/lib/foo.dart:12:5)',
        'See [audit.md · Why](../doc/audit.md#why-the-publisher-is-not-a-job).',
        '`audit.md` §"Why the publisher is not a scheduled job" gives it.',
        'Set `server.port: 8080` in the YAML example.',
        'The database listens on `127.0.0.1:3307`.',
        'Draw a line 2 pixels wide under the heading.',
        'The schema is in `schema.sql`; the server in `tom_form.dart`.',
        'and the rest at `:809`.',
      ];
      write('pkg/README.md', prose.join('\n'));
      write(
        'pkg/lib/src/c.dart',
        [
          for (final line in prose) '/// $line',
          "const where = 'audit.md:496';",
          "final see = 'see line 12'; // the code, not the comment",
          '//// see line 12 in a quadruple-slash banner',
        ].join('\n'),
      );
      expect(await run('pkg'), isEmpty);
    },
  );

  test('AIBBAS-LCI-4: every `self` shape: a plural range with each dash, a '
      'parenthesis, and each pointing word; a bare singular `line 2` is not '
      'one [2026-12-28]', () async {
    package('pkg');
    const shapes = [
      'lines 13-17',
      'lines 13 – 17',
      'Lines 13—17',
      '(line 12)',
      '( lines 12-14)',
      'see line 12',
      'per line 12',
      'at line 12',
      'in lines 12',
      'from line 12',
      'cf. line 12',
      'cf line 12',
    ];
    write(
      'pkg/doc/self.md',
      [
        for (final s in shapes) 'As said $s, it holds.',
        'It is the line 2 of the poem.',
      ].join('\n'),
    );
    expect(await run('pkg'), [
      for (var i = 1; i <= shapes.length; i++) 'self doc/self.md:$i',
    ]);
  });

  test('AIBBAS-LCI-5: Markdown is read where it navigates: a README '
      'anywhere, a page under any `doc/` folder, fenced blocks included; '
      'not other Markdown, a CHANGELOG, nor `_agent_guidelines/` '
      '[2026-12-28]', () async {
    package('pkg');
    const fault = 'see tom_form.dart:214';
    write('pkg/README.md', 'Intro.\n\n```dart\n// $fault\n```\n');
    write('pkg/example/README.md', fault);
    write('pkg/example/doc/deep/page.md', fault);
    write('pkg/notes.md', fault);
    write('pkg/doc/CHANGELOG.md', fault);
    write('pkg/CHANGELOG.md', fault);
    write('pkg/_agent_guidelines/rules.md', fault);
    write('pkg/doc/_agent_guidelines/rules.md', fault);
    expect(await run('pkg'), [
      'cross README.md:4',
      'cross example/README.md:1',
      'cross example/doc/deep/page.md:1',
    ]);
  });

  test('AIBBAS-LCI-6: the parameters move the boundary: `guides` lets a '
      'sample package\'s guides in, `exclude` keeps a page explaining the '
      'rule out, `documentNames` and `docFolders` replace the defaults '
      '[2026-12-28]', () async {
    package('pkg');
    const fault = 'see tom_form.dart:214';
    write('pkg/guides/01_intro.md', fault);
    write('pkg/README.md', fault);
    write('pkg/handbook/a.md', fault);
    write('pkg/INDEX.md', fault);
    expect(await run('pkg'), ['cross README.md:1']);
    expect(
      await run('pkg', {
        'guides': ['**.md'],
        'exclude': ['README.md'],
      }),
      [
        'cross INDEX.md:1',
        'cross guides/01_intro.md:1',
        'cross handbook/a.md:1',
      ],
    );
    expect(
      await run('pkg', {
        'documentNames': ['INDEX.md'],
        'docFolders': ['handbook'],
      }),
      ['cross INDEX.md:1', 'cross handbook/a.md:1'],
    );
  });

  test('AIBBAS-LCI-7: a figure is read on every line, the XML comment and '
      'the drawn `<text>` alike: the five citations '
      'advanced_09_grade_data_path.svg collected [2026-12-28]', () async {
    package('pkg');
    write('pkg/assets/advanced_09_grade_data_path.svg', '''
<svg xmlns="http://www.w3.org/2000/svg" width="800" height="400">
  <!-- grade read at tom_grade_resolver.dart:118-131; layer: tom_core_kernel/lib/src/acl/acl_layer.dart:42 -->
  <!-- the default closes at grade_defaults.dart:57 -->
  <text x="10" y="20">tom_grade_resolver.dart:118</text>
  <text x="10" y="40">acl_layer.dart:42</text>
  <text x="10" y="60">The grade resolver decides the field's grade.</text>
</svg>
''');
    expect(await run('pkg'), [
      'cross assets/advanced_09_grade_data_path.svg:2',
      'cross assets/advanced_09_grade_data_path.svg:3',
      'cross assets/advanced_09_grade_data_path.svg:4',
      'cross assets/advanced_09_grade_data_path.svg:5',
    ]);
  });

  test('AIBBAS-LCI-8: the nine pins advanced_ops_server carried until '
      'tom_core 32e54157 — Markdown targets the rule then passed over — are '
      'all found; their repaired forms are silent [2026-12-28]', () async {
    package('advanced_ops_server');
    const rows = [
      '| the anchor publisher is not a scheduled job | `audit.md:496` | '
          '`lib/src/ops_anchoring.dart` + `test/ops_anchor_test.dart` '
          'asserts that no `@TomScheduledJob` declares it |',
      '| the outbox puts retries on the job queue | `messaging.md:317` | a '
          'job composes, a *second* scheduler delivers |',
      '| a mail names a template key, never a subject | `messaging.md:435` '
          '| the digest holds no user-facing string |',
      '| an export\'s only seam is storage | `export.md:394` | the weekly '
          'report lands in the same `tom_blob` pair |',
    ];
    const comments = [
      '/// `messaging.md:308` states that the outbox puts retries on the job '
          'queue.',
      '/// `export.md:394` narrows the export module\'s dependency on storage '
          'to one',
      '/// `audit.md:496` gives the reason, and this server is where it '
          'stops being an',
      '/// `messaging.md:308` says the outbox puts retries on the job queue.',
      '/// `export.md:394` narrows the seam to storage: rendering produces '
          'bytes, and',
    ];
    write('advanced_ops_server/README.md', rows.join('\n'));
    write(
      'advanced_ops_server/lib/src/ops_jobs.dart',
      [
        for (final c in comments) '$c\nvoid f${comments.indexOf(c)}() {}',
      ].join('\n'),
    );
    expect(await run('advanced_ops_server'), [
      for (var i = 1; i <= 4; i++) 'cross README.md:$i',
      for (var i = 0; i < 5; i++) 'cross lib/src/ops_jobs.dart:${2 * i + 1}',
    ]);

    write('advanced_ops_server/README.md', '''
| the anchor publisher is not a scheduled job | [audit.md · Why the publisher is not a scheduled job](../../tom_core_server/doc/audit.md#why-the-publisher-is-not-a-scheduled-job) | asserted |
| the outbox puts retries on the job queue | [messaging.md · Delivery Semantics: One Retry Mechanism](../../tom_core_server/doc/messaging.md#delivery-semantics-one-retry-mechanism) | shown |
| a mail names a template key, never a subject | [messaging.md · Application Email: A Template Key, Not a Body](../../tom_core_server/doc/messaging.md#application-email-a-template-key-not-a-body) | rendered |
| an export's only seam is storage | [export.md · Storage: A Deliberately Narrow Seam](../../tom_core_server/doc/export.md#storage-a-deliberately-narrow-seam) | stored |
''');
    write('advanced_ops_server/lib/src/ops_jobs.dart', '''
/// `messaging.md` §"Delivery Semantics: One Retry Mechanism" states that the
/// outbox puts retries on the job queue.
/// `export.md` §"Storage: A Deliberately Narrow Seam" narrows the export
/// module's dependency on storage to one interface.
/// `audit.md` §"Why the publisher is not a scheduled job" gives the reason,
/// and the distinction is the whole of the meet in `codespecs_mapping.md`
/// §5.26.
void f() {}
''');
    expect(await run('advanced_ops_server'), isEmpty);
  });

  test('AIBBAS-LCI-9: the extension vocabulary is read off the tree: an '
      'extension no file carries is no citation until a file carries it, '
      'or `extensions` names it [2026-12-28]', () async {
    package('pkg');
    write('pkg/doc/a.md', 'see report.xyz:12\n');
    expect(await run('pkg'), isEmpty);
    expect(
      await run('pkg', {
        'extensions': ['.xyz'],
      }),
      ['cross doc/a.md:1'],
    );
    write('pkg/data/one.XYZ', '\n');
    expect(await run('pkg'), ['cross doc/a.md:1']);
  });

  test('AIBBAS-LCI-10: the default vocabulary is the git repository holding '
      'the package, not the package; `vocabulary` names other folders '
      '[2026-12-28]', () async {
    package('repo/pkg');
    Directory(p.join(root, 'repo', '.git')).createSync(recursive: true);
    write('repo/other_pkg/migrations/001.sqlx', '\n');
    write('elsewhere/thing.qqq', '\n');
    write('repo/pkg/doc/a.md', 'see 001.sqlx:4\nsee thing.qqq:9\n');
    expect(await run('repo/pkg'), ['cross doc/a.md:1']);
    expect(
      await run('repo/pkg', {
        'vocabulary': ['.', '../../elsewhere'],
      }),
      ['cross doc/a.md:2'],
    );
  });

  test(
    'AIBBAS-LCI-11: generated Dart files are not read [2026-12-28]',
    () async {
      package('pkg');
      const fault = '/// see tom_form.dart:214\nvoid f() {}\n';
      for (final f in [
        'a.reflection.dart',
        'b_generated.dart',
        'c_bridges.dart',
        'd.g.dart',
        'e.dart',
      ]) {
        write('pkg/lib/$f', fault);
      }
      expect(await run('pkg'), ['cross lib/e.dart:1']);
    },
  );

  test('AIBBAS-LCI-12: the rule is opt-in: `enabled` (default false) switches '
      'it on [2026-12-28]', () async {
    write('pkg/pubspec.yaml', 'name: pkg\n');
    write('pkg/lib/a.dart', '// See layout.md:3 for the rows.\nclass A {}\n');
    write('pkg/layout.md', '# Layout\n');
    expect(await run('pkg', {'enabled': false}), isEmpty);
    expect(await run('pkg'), hasLength(1));
  });
}
