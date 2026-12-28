/// `docs.dart-samples` — tom_core's check_doc_samples.py, its behaviour
/// ported: the five faults and their correct twins, the skips that keep the
/// rule from crying wolf, the placement of a document outside the package by
/// its name and of any document by its marker.
///
/// Test IDs: AIBBAS-DSA-1..12.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_dsa_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// `<code> <evidence> <file>:<line>` of every finding.
  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = DartSamplesRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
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
      for (final f in findings) '${f.code} ${f.evidence} ${f.file}:${f.line}',
    ];
  }

  /// tom_fix: a named-only const constructor, an all-required positional
  /// one, one with an optional group, one positional-then-named, and a name
  /// declared two ways across files.
  void package() {
    write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
    write('tom_fix/lib/src/a.dart', '''
class TomNamed {
  const TomNamed({required this.a, this.b = 1});
  final int a;
  final int b;
}

class TomPos {
  TomPos(this.a, this.b);
  TomPos.single(this.a) : b = 0;
  final int a;
  final int b;
}

class TomOpt {
  TomOpt(this.a, [this.b]);
  final int a;
  final int? b;
}

class TomVar {
  const TomVar(this.a, {this.b});
  final int a;
  final int? b;
}

class TomDup {
  TomDup(this.a);
  final int a;
}
''');
    write('tom_fix/lib/src/b.dart', '''
class TomDup {
  TomDup({required this.a});
  final int a;
}
''');
    // Generated files are nobody's declarations.
    write('tom_fix/lib/src/a.g.dart', '''
class TomOpt {
  TomOpt({required this.a});
}
''');
  }

  String doc(String body) => '# Doc\n\n```dart\n$body\n```\n';

  test('AIBBAS-DSA-1: calls in the declared shapes are clean '
      '[2026-12-28]', () async {
    package();
    write(
      'tom_fix/README.md',
      doc('''
final a = TomNamed(a: 1, b: 2);
const b = TomNamed(a: 1);
final c = const TomNamed(a: 1);
final d = TomPos(f(1, 2), [1, 2]);
final e = TomPos.single(1);
final f = TomOpt(1);
final g = TomOpt(1, 2);
final h = const TomVar(1, b: 2);
final i = TomPos(1, 2,);
final j = TomPos((x) => x, 2);'''),
    );
    expect(await run('tom_fix'), isEmpty);
  });

  test('AIBBAS-DSA-2: a positional argument to a named-only constructor is '
      'POSITIONAL [2026-12-28]', () async {
    package();
    write('tom_fix/doc/guide.md', doc('final a = TomNamed(1);'));
    expect(await run('tom_fix'), [
      'docs.dart-samples.positional TomNamed tom_fix/doc/guide.md:4',
    ]);
  });

  test('AIBBAS-DSA-3: a named first argument to a positional constructor is '
      'NAMED [2026-12-28]', () async {
    package();
    write('tom_fix/doc/guide.md', doc('final a = TomPos(a: 1, b: 2);'));
    expect(await run('tom_fix'), [
      'docs.dart-samples.named TomPos tom_fix/doc/guide.md:4',
    ]);
  });

  test('AIBBAS-DSA-4: ARITY only for an all-required positional list; a '
      'comparison abandons the count [2026-12-28]', () async {
    package();
    write(
      'tom_fix/doc/guide.md',
      doc('''
final a = TomPos(1);
final b = TomPos.single(1, 2);
final c = TomOpt(1, 2, 3);
final d = TomVar(1, 2, 3);
final e = TomPos(x < y);'''),
    );
    expect(await run('tom_fix'), [
      'docs.dart-samples.arity TomPos tom_fix/doc/guide.md:4',
      'docs.dart-samples.arity TomPos.single tom_fix/doc/guide.md:5',
    ]);
  });

  test('AIBBAS-DSA-5: a quoted signature of the wrong kind is SIGNATURE; '
      'one of the right kind, elided, is clean [2026-12-28]', () async {
    package();
    write(
      'tom_fix/doc/guide.md',
      doc('''
TomNamed(int a, int b)
TomPos({required int a})
TomNamed({required int a, ...})
TomPos(int a, int b)'''),
    );
    expect(await run('tom_fix'), [
      'docs.dart-samples.signature TomNamed tom_fix/doc/guide.md:4',
      'docs.dart-samples.signature TomPos tom_fix/doc/guide.md:5',
    ]);
  });

  test('AIBBAS-DSA-6: const of a class without a const constructor is '
      'CONST, in both written forms; a quoted const signature is no const '
      'call [2026-12-28]', () async {
    package();
    write(
      'tom_fix/doc/guide.md',
      doc('''
final a = const TomPos(1, 2);
const TomPos b = TomPos(1, 2);
const TomPos({required int a});
final c = const TomVar(1);'''),
    );
    expect(await run('tom_fix'), [
      'docs.dart-samples.const TomPos tom_fix/doc/guide.md:4',
      'docs.dart-samples.const TomPos tom_fix/doc/guide.md:5',
      // The quoted signature is no const call; its kind is still a claim.
      'docs.dart-samples.signature TomPos tom_fix/doc/guide.md:6',
    ]);
  });

  test('AIBBAS-DSA-7: object patterns, elided argument lists, map literals '
      'and comments are not judged [2026-12-28]', () async {
    package();
    write(
      'tom_fix/doc/guide.md',
      doc('''
switch (value) {
  case TomPos(:final a):
  case TomNamed(var a):
  case TomNamed(a: var x):
}
final b = TomNamed(...);
final c = TomPos(…);
final d = TomPos({'a': 1}, 2);
// or TomNamed(1)
final e = 'TomNamed(1)';'''),
    );
    expect(await run('tom_fix'), isEmpty);
  });

  test('AIBBAS-DSA-8: a name declared two ways across files is not judged; '
      'a generated file declares nothing [2026-12-28]', () async {
    package();
    write(
      'tom_fix/doc/guide.md',
      doc('''
final a = TomDup(1);
final b = TomDup(a: 1);
final c = TomOpt(a: 1);'''),
    );
    expect(await run('tom_fix'), [
      'docs.dart-samples.named TomOpt tom_fix/doc/guide.md:6',
    ]);
  });

  test(
    'AIBBAS-DSA-9: a nested package\'s documents and declarations are '
    'its own; a document without a dart fence is not read [2026-12-28]',
    () async {
      package();
      write('tom_fix/example/nested/pubspec.yaml', 'name: nested\n');
      write(
        'tom_fix/example/nested/lib/n.dart',
        'class TomNested {\n  TomNested({required this.a});\n}\n',
      );
      write('tom_fix/example/nested/README.md', doc('TomNamed(1);'));
      write('tom_fix/doc/guide.md', doc('final a = TomNested(1);'));
      write('tom_fix/doc/plain.md', '# Plain\n\n```\nTomNamed(1);\n```\n');
      expect(await run('tom_fix'), isEmpty);
    },
  );

  group('placement outside the package', () {
    void others() {
      package();
      write('tom_other/pubspec.yaml', 'name: tom_other\n');
      write(
        'tom_other/lib/o.dart',
        'class TomOtherThing {\n  TomOtherThing({required this.a});\n}\n',
      );
      write('tom_other_ext/pubspec.yaml', 'name: tom_other_ext\n');
      write(
        'tom_other_ext/lib/o.dart',
        'class TomOtherThing {\n  TomOtherThing(this.a);\n}\n',
      );
    }

    const completion = '../_ai/quests/tom_core/completion/*.md';

    test('AIBBAS-DSA-10: a completion document is judged against the package '
        'its name places it in, by the longest prefix; one nothing places is '
        'not judged [2026-12-28]', () async {
      others();
      const dir = '_ai/quests/tom_core/completion';
      write(
        '$dir/tom_other_changes.md',
        doc('TomOtherThing(1);\nTomNamed(1);'),
      );
      write('$dir/tom_other_ext_notes.md', doc('TomOtherThing(1);'));
      write('$dir/misc_notes.md', doc('TomNamed(1);'));
      expect(
        await run('tom_fix', {
          'documents': [completion],
        }),
        [
          'docs.dart-samples.positional TomOtherThing $dir/tom_other_changes.md:4',
        ],
      );
    });

    test('AIBBAS-DSA-11: a marker judges a document against the union of '
        'its packages; a name they declare differently is skipped; an entry '
        'that is no package is PACKAGE [2026-12-28]', () async {
      others();
      write('tom_group/inner/pubspec.yaml', 'name: inner\n');
      write(
        'tom_group/inner/lib/i.dart',
        'class TomInner {\n  TomInner({required this.a});\n}\n',
      );
      write(
        'tom_fix/doc/multi.md',
        '# Multi\n\n'
            '<!-- doc-samples: packages tom_fix, tom_other, tom_group/inner, '
            'tom_nope -->\n\n'
            '```dart\nTomOtherThing(1);\nTomNamed(1);\nTomInner(1);\n```\n',
      );
      write(
        'tom_fix/doc/clash.md',
        '<!-- doc-samples: packages tom_other, tom_other_ext -->\n\n'
            '```dart\nTomOtherThing(1);\nTomOtherThing(a: 1);\n```\n',
      );
      expect(await run('tom_fix'), [
        'docs.dart-samples.package tom_nope tom_fix/doc/multi.md:1',
        'docs.dart-samples.positional TomOtherThing tom_fix/doc/multi.md:6',
        'docs.dart-samples.positional TomNamed tom_fix/doc/multi.md:7',
        'docs.dart-samples.positional TomInner tom_fix/doc/multi.md:8',
      ]);
    });

    test('AIBBAS-DSA-12: a marker on a completion document wins over its '
        'name; an application package runs only when configured '
        '[2026-12-28]', () async {
      others();
      const dir = '_ai/quests/tom_core/completion';
      write(
        '$dir/tom_other_changes.md',
        '<!-- doc-samples: packages tom_other_ext -->\n\n'
            '```dart\nTomOtherThing(1);\nTomOtherThing(a: 1);\n```\n',
      );
      expect(
        await run('tom_fix', {
          'documents': [completion],
        }),
        ['docs.dart-samples.named TomOtherThing $dir/tom_other_changes.md:5'],
      );
      write('tom_fix/bin/main.dart', 'void main() {}\n');
      write('tom_fix/doc/guide.md', doc('TomNamed(1);'));
      expect(await run('tom_fix'), isEmpty);
      expect(
        await run('tom_fix', {
          'documents': ['doc'],
        }),
        ['docs.dart-samples.positional TomNamed tom_fix/doc/guide.md:4'],
      );
    });
  });
}
