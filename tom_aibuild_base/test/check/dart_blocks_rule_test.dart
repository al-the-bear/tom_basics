/// `docs.dart-blocks`: the fence reading, the elision desugaring, the
/// chunking and classification of a mixed block, the wrappers, the quote
/// probes, the context barrels, which resolution errors claim the
/// framework, and one end-to-end run over a synthetic package — tom_core's
/// check_doc_dart_blocks.py (the expected values are the script's own
/// answers for the same inputs).
///
/// Test IDs: AIBBAS-DBL-1..13.
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/dart_blocks_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

typedef R = DartBlocksRule;

const _preamble =
    "import 'dart:async';\n"
    "import 'dart:convert';\n"
    "import 'dart:io';\n"
    "import 'dart:math';\n"
    "import 'dart:typed_data';\n";

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_dbl_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  group('extraction and translation', () {
    test('AIBBAS-DBL-1: every ```dart fence with its first content line and '
        'its marker; ```dartx is a fence with info `x` [2026-12-28]', () {
      final fences = R.fencedDart(
        'x\n```dart\na;\n```\n```dart complete\nb;\n```\n'
        '  ```dart intended extra\nc;\n```\n```dart quote\n```\n'
        '```dartx\nd;\n```',
      );
      expect(
        [for (final f in fences) (f.line, f.body, f.marker)],
        [
          (3, 'a;', null),
          (6, 'b;', 'complete'),
          (9, 'c;', 'intended'),
          (12, '', 'quote'),
          (14, 'd;', null),
        ],
      );
    });

    test('AIBBAS-DBL-2: `{ ... }` becomes an empty type body or collection, '
        'a throwing function body after a parameter list or `else` '
        '[2026-12-28]', () {
      expect(R.desugar('class A { ... }'), 'class A {}');
      expect(
        R.desugar('void f() { ... }'),
        'void f() { throw UnimplementedError(); }',
      );
      expect(R.desugar('final m = { ... };'), 'final m = {};');
      expect(
        R.desugar('if (x) {...} else { ... }'),
        'if (x) { throw UnimplementedError(); } else '
        '{ throw UnimplementedError(); }',
      );
      expect(R.desugar('foo(a, { ... })'), 'foo(a, {})');
      // `async` stands between the list and the body: not a body position.
      expect(
        R.desugar('Future<int> g() async { ... }'),
        'Future<int> g() async {}',
      );
    });

    test('AIBBAS-DBL-3: chunks end at a top-level `;` or `}` unless a '
        'continuation keyword follows; strings and comments do not move the '
        'depth [2026-12-28]', () {
      expect(
        R.chunks(
          "try { a(); } catch (e) { b(); }\nfinal s = '}';\n// c }\n"
          'class A { void m() {} }\nfoo()',
        ),
        [
          'try { a(); } catch (e) { b(); }',
          "\nfinal s = '}';",
          '\n// c }\nclass A { void m() {} }',
          '\nfoo()',
        ],
      );
    });

    test('AIBBAS-DBL-4: is_declaration, is_top_function, is_variable and '
        'variable_name classify as the script does [2026-12-28]', () {
      final cases = <String, (bool, bool, bool, String?)>{
        'class A {}': (true, false, false, null),
        '@tomReflector\nclass A {}': (true, false, false, null),
        'abstract base class A {}': (true, false, false, null),
        'if (x) { y(); }': (false, true, false, null),
        'void main() { }': (true, true, false, null),
        'print(xs.map((e) => e));': (false, false, false, null),
        'final x = 1;': (true, false, true, 'x'),
        'final x = await f();': (false, false, false, 'x'),
        "String f(int a) => '';": (true, true, false, null),
        '// note\nfinal y = 2;': (true, false, true, 'y'),
        'x = 3;': (false, false, false, 'x'),
        'await f();': (false, false, false, null),
      };
      for (final MapEntry(key: chunk, value: want) in cases.entries) {
        expect(
          (
            R.isDeclaration(chunk),
            R.isTopFunction(chunk),
            R.isVariable(chunk),
            R.variableName(chunk),
          ),
          want,
          reason: chunk,
        );
      }
    });

    test('AIBBAS-DBL-5: hoisted imports and each wrapper; a mixed block '
        'keeps a variable with the statements unless a declaration reads it '
        '[2026-12-28]', () {
      const head = "${_preamble}import 'package:tom_fix/tom_fix.dart';\n";
      final want = {
        'mixed': '$head\n\nFuture<Object?> _sample() async {x()\n}\n',
        'top': '$head\nx()\n',
        'fn': '$head\nFuture<Object?> _sample() async {\nx()\n}\n',
        'member': '$head\nabstract class _Sample {\nx()\n}\n',
        'expr':
            '$head\nFuture<Object?> _sample() async {\n'
            '  final _value = x();\n}\n',
        'annotation': '$head\nx()\nclass _Annotated {}\n',
      };
      expect(R.wrappers, want.keys.toList());
      for (final w in R.wrappers) {
        expect(R.build('x()', w, ['tom_fix']), want[w], reason: w);
      }
      expect(
        R.build(
          "import 'package:x/x.dart';\nclass A {}\nfinal a = A();\n"
              'final s = 1;\nint f() => s;\nprint(a);',
          'mixed',
          ['tom_fix', R.materialUi],
        ),
        "${_preamble}import 'package:tom_fix/tom_fix.dart';\n"
        "import 'package:material_ui/material_ui.dart';\n"
        "import 'package:x/x.dart';\n\nclass A {}\nint f() => s;\n"
        'final s = 1;\nFuture<Object?> _sample() async {\nprint(a);\n'
        'final a = A();\n}\n',
      );
    });

    test('AIBBAS-DBL-6: the slug of a sample [2026-12-28]', () {
      expect(R.slug('doc/My-Guide.md', 12), 'doc_my_guide_12');
      expect(R.slug('README.md', 3), 'readme_3');
    });
  });

  group('quotes', () {
    test('AIBBAS-DBL-7: member_name reads a declaration line [2026-12-28]', () {
      final cases = <String, String?>{
        'Future<bool> save();': 'save',
        'T? value = x;': 'value',
        'final List<A<B>> items;': 'items',
        'bool get isOpen => _o;': 'isOpen',
        'static const TomX empty = TomX();': 'empty',
        'void Function() callback;': null,
        'List<(double, X)> pairs();': 'pairs',
        'final x;': 'x',
        'TomValidationResult validate() => const TomValidationSuccess();':
            'validate',
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        expect(R.memberName(key), value, reason: key);
      }
    });

    test('AIBBAS-DBL-8: quoted members and supertypes, constructors, '
        'setters, operators, privates, bodies and continuations left out; '
        'the probe library [2026-12-28]', () {
      const q = '''
class TomForm<T> extends TomBase<T> with TomMixin implements Other, TomField {
  TomForm(this.x) : super();
  factory TomForm.named() => TomForm(1);
  const TomForm.c();
  @override
  Future<bool> save();
  static TomForm of(Object o) => throw '';
  bool get dirty => false;
  set value(int v) {}
  bool operator ==(Object o) => true;
  void _private();
  String describe() {
    final inner = 1;
    return '';
  }
  final int count =
      compute();
  void multi(
    int a,
  );
}
class Plain { void notQuoted(); }
mixin TomMix on TomBase { void mixed(); }
''';
      expect(R.quotedMembers(q), [
        ('TomForm', 'save', false),
        ('TomForm', 'of', true),
        ('TomForm', 'dirty', false),
        ('TomForm', 'describe', false),
        ('TomForm', 'count', false),
        ('TomForm', 'multi', false),
      ]);
      expect(R.quotedSupertypes(q), [
        ('TomForm', 'TomBase'),
        ('TomForm', 'TomMixin'),
        ('TomForm', 'TomField'),
        ('TomMix', 'TomBase'),
      ]);
      expect(
        R.quoteProbe([('TomA', 'm', false), ('TomA', 's', true)], ['tom_fix'], [
          ('TomA', 'TomB'),
        ]),
        "${_preamble}import 'package:tom_fix/tom_fix.dart';\n\n"
        'void _probe0(TomA target) { target.m; }\n'
        'void _probe1() { TomA.s; }\n'
        'TomB _super0(TomA target) => target;\n',
      );
    });
  });

  group('context and claims', () {
    test('AIBBAS-DBL-9: the context barrels: own, kernel with its io library, '
        'material for Flutter, an application its tom_* dependencies\' '
        'barrels [2026-12-28]', () {
      write(
        'tom_k/pubspec.yaml',
        'name: tom_k\ndependencies:\n'
            '  tom_core_kernel: ^1.0.0\n',
      );
      write('tom_k/lib/tom_k.dart', '');
      expect(R.contextPackages(p.join(root, 'tom_k'), 'tom_k'), [
        'tom_k',
        R.kernel,
        R.kernelIo,
      ]);
      write(
        'tom_f/pubspec.yaml',
        'name: tom_f\ndependencies:\n'
            '  flutter:\n    sdk: flutter\n  tom_core_kernel: ^1.0.0\n',
      );
      write('tom_f/lib/tom_f.dart', '');
      expect(R.contextPackages(p.join(root, 'tom_f'), 'tom_f'), [
        'tom_f',
        R.kernel,
        R.materialUi,
      ]);
      write('tom_core_kernel/pubspec.yaml', 'name: tom_core_kernel\n');
      write('tom_core_kernel/lib/tom_core_kernel.dart', '');
      expect(
        R.contextPackages(p.join(root, 'tom_core_kernel'), 'tom_core_kernel'),
        ['tom_core_kernel', R.kernelIo],
      );
      write(
        'tom_app/pubspec.yaml',
        'name: tom_app\ndependencies:\n'
            '  tom_k:\n    path: ../tom_k\n  tom_nobarrel: any\n'
            'dev_dependencies:\n  tom_f: any\n',
      );
      write('tom_nobarrel/pubspec.yaml', 'name: tom_nobarrel\n');
      expect(R.contextPackages(p.join(root, 'tom_app'), 'tom_app'), ['tom_k']);
    });

    test('AIBBAS-DBL-10: claims_framework: a quoted Tom name, an argument to '
        'a Tom callee, an implicit-this member in a Tom subclass count; '
        'their fictional twins do not [2026-12-28]', () {
      DartDiagnostic at(String name, String source, String token, String code) {
        final file = p.join(root, '$name.dart');
        write('$name.dart', source);
        final offset = source.indexOf(token);
        return {
          'code': code,
          'problemMessage': 'x',
          'location': {
            'file': file,
            'range': {
              'start': {'offset': offset},
              'end': {'offset': offset + token.length},
            },
          },
        };
      }

      const sub = 'class C extends TomActionController {\n';
      final cases = <String, (DartDiagnostic, bool)>{
        'message': (
          {
            'code': 'undefined_method',
            'problemMessage':
                "The method 'close' isn't defined for the type 'TomThing'.",
          },
          true,
        ),
        'argument': (
          at(
            'arg',
            "final t = TomActionTransaction(lable: 'p');\n",
            'lable',
            'undefined_named_parameter',
          ),
          true,
        ),
        'fiction argument': (
          at(
            'fic',
            'final t = Fiction(colour: 1);\n',
            'colour',
            'undefined_named_parameter',
          ),
          false,
        ),
        'inherited': (
          at(
            'inh',
            "$sub  void probe() { resolveResource('l'); }\n}\n",
            'resolveResource',
            'undefined_method',
          ),
          true,
        ),
        'plain class': (
          at(
            'pla',
            "class C {\n  void probe() { resolveResource('l'); }\n}\n",
            'resolveResource',
            'undefined_method',
          ),
          false,
        ),
        'PascalCase': (
          at(
            'pas',
            '$sub  void probe() { SelfForm(); }\n}\n',
            'SelfForm',
            'undefined_method',
          ),
          false,
        ),
        'explicit receiver': (
          at(
            'rec',
            '$sub  void probe() { other.resolveResource(); }\n}\n',
            'resolveResource',
            'undefined_method',
          ),
          false,
        ),
        'annotation only': (
          at(
            'ann',
            '@TomComponent()\nclass C implements Mine {\n'
                "  void probe() { resolveResource('l'); }\n}\n",
            'resolveResource',
            'undefined_method',
          ),
          false,
        ),
        'bare identifier': (
          at(
            'ide',
            '$sub  void probe() { print(countries); }\n}\n',
            'countries',
            'undefined_identifier',
          ),
          false,
        ),
      };
      for (final MapEntry(key: what, value: (d, want)) in cases.entries) {
        expect(R.claimsFramework(d), want, reason: what);
      }
      final syntax = {'type': 'SYNTACTIC_ERROR', 'code': 'expected_token'};
      final fiction = {
        'type': 'COMPILE_TIME_ERROR',
        'code': 'undefined_identifier',
      };
      final (parse, claimed) = R.partition([syntax, fiction]);
      expect(parse, [syntax]);
      expect(claimed, isEmpty);
      final (_, whole) = R.partition([syntax, fiction], isComplete: true);
      expect(whole, [fiction]);
    });

    test('AIBBAS-DBL-11: the documents: doc/**.md, *.md and lib/**.md, '
        'without the excluded paths [2026-12-28]', () {
      for (final f in [
        'pkg/doc/b.md',
        'pkg/doc/a/x.md',
        'pkg/doc/api/s.md',
        'pkg/doc/notes.txt',
        'pkg/README.md',
        'pkg/lib/src/m/readme.md',
        'pkg/test/t.md',
      ]) {
        write(f, '');
      }
      final pkg = p.join(root, 'pkg');
      String rel(String f) => p.relative(f, from: pkg);
      expect(R.documents(pkg, ['doc/api']).map(rel), [
        'README.md',
        'doc/a/x.md',
        'doc/b.md',
        'lib/src/m/readme.md',
      ]);
      expect(R.documents(pkg, ['doc', 'README.md']).map(rel), [
        'lib/src/m/readme.md',
      ]);
    });
  });

  group('the rule', () {
    Future<List<RuleFinding>> run(
      String project, [
      Map<String, Object?> settings = const {},
    ]) => const DartBlocksRule().check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in const DartBlocksRule().parameters)
            x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );

    void package() {
      write(
        'tom_fix/pubspec.yaml',
        'name: tom_fix\npublish_to: none\nenvironment:\n  sdk: ^3.10.0\n',
      );
      write(
        'tom_fix/lib/tom_fix.dart',
        'class TomThing {\n  void open() {}\n}\n',
      );
      write('tom_fix/doc/a.md', '''
# A

```dart
final thing = TomThing();
thing.open();
```

```dart
TomThing().close();
```

```dart
final x = ;
```

```dart intended
TomThing().open();
```

```dart quote
class TomThing {
  void open();
  void shut();
}
```

```dart
import 'package:other/other.dart';
TomThing().nothing();
```
''');
      write('tom_fix/doc/api/s.md', '```dart\nTomThing().gone();\n```\n');
    }

    test('AIBBAS-DBL-12: off unless enabled [2026-12-28]', () async {
      package();
      expect(await run('tom_fix'), isEmpty);
    });

    test('AIBBAS-DBL-13: a synthetic package end to end: a framework fault, '
        'a block that parses nowhere, an intended block that names nothing '
        'unbuilt and a misquote are reported, the good block, the foreign '
        'import and doc/api are not, and exactly the failing samples are '
        'left [2026-12-28]', () async {
      package();
      final findings = await run('tom_fix', {'enabled': true});
      expect(
        [for (final f in findings) '${f.code} ${f.file}:${f.line}'],
        unorderedEquals([
          'docs.dart-blocks.framework tom_fix/doc/a.md:9',
          'docs.dart-blocks.parse tom_fix/doc/a.md:13',
          'docs.dart-blocks.intended tom_fix/doc/a.md:17',
          'docs.dart-blocks.quote tom_fix/doc/a.md:21',
        ]),
        reason: findings.map((f) => f.message).join('\n'),
      );
      expect(
        findings.firstWhere((f) => f.code.endsWith('.framework')).evidence,
        contains("'close'"),
      );
      expect(
        findings.firstWhere((f) => f.code.endsWith('.quote')).evidence,
        contains("'shut'"),
      );
      final samples = Directory(
        p.join(R.scratchFor(p.join(root, 'tom_fix')), 'lib', 'samples'),
      );
      expect([for (final f in samples.listSync()) p.basename(f.path)]..sort(), [
        'doc_a_13.dart',
        'doc_a_17.dart',
        'doc_a_21.dart',
        'doc_a_9.dart',
      ]);
    });
  });
}
