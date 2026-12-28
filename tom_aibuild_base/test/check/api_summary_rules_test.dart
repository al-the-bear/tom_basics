/// `docs.api-summary` and `docs.api-signatures`: the module checks of an API
/// reference and their repair, the re-exported packages a reference
/// documents as its own, the rule's findings, and the signatures a summary
/// quotes against the element model — tom_core's check_api_reference.py,
/// fill_api_reference.py and check_api_signatures.py (their self-tests
/// ported).
///
/// Test IDs: AIBBAS-APS-1..10.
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
    tmp = Directory.systemTemp.createTempSync('aibb_aps_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String read(String rel) => File(p.join(root, rel)).readAsStringSync();

  /// A package with one module `alpha` (a class, an enum, a function) and a
  /// complete reference.
  void package() {
    write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
    write('tom_fix/lib/tom_fix.dart', '''
export 'src/tombase/alpha/a.dart';
export 'src/tombase/alpha/b.dart';
''');
    write('tom_fix/lib/src/tombase/alpha/a.dart', '''
/// A thing.
class TomThing {
  /// Its count.
  final int count = 0;

  /// Opens it.
  void open() {}
}

/// The modes.
enum TomMode {
  on,
  off,
}
''');
    write('tom_fix/lib/src/tombase/alpha/b.dart', '''
/// Makes a thing.
TomThing makeThing() => TomThing();
''');
    write('tom_fix/doc/api/api_summary_index.md', '''
# Index

[api_summary_alpha.md](api_summary_alpha.md)

| Type | Kind |
| --- | --- |
| `TomThing` | class |
| `TomMode` | enum |
| `makeThing` | function |
''');
    write('tom_fix/doc/api/api_summary_alpha.md', '''
# Alpha

Sources: `lib/src/tombase/alpha/a.dart`, `lib/src/tombase/alpha/b.dart`.

## Classes

### TomThing

| Member | Description |
| --- | --- |
| `count` | its count |
| `open` | opens it |

## Enums

### TomMode

`on`, `off`.

## Global Functions and Constants

| Name | Description |
| --- | --- |
| `makeThing` | makes a thing |
''');
  }

  ApiReferencePackage fixture() => ApiReferencePackage(
    p.join(root, 'tom_fix'),
    'tom_fix',
    const ApiModuleLayout(layer: 'tombase'),
  );

  List<String> codes() => [
    for (final f in checkApiReferenceModules(fixture()))
      '${f.code} ${f.subject}',
  ];

  test('AIBBAS-APS-1: Source lists, comment blanking and member lines read '
      'as the reference suite reads them [2026-12-27]', () {
    expect(
      sourceListOf(
        'Source: `lib/src/tombase/a/x.dart`.\n\nProse `lib/src/tombase/a/y.dart`.',
        'tombase',
      ),
      ['a/x.dart'],
    );
    const bulleted =
        'Sources:\n\n- `lib/src/tombase/a/x.dart`\n- `y.dart`\n\nProse `z.dart`.';
    expect(sourceListOf(bulleted, 'tombase'), ['a/x.dart', 'a/y.dart']);
    expect(abbreviatedEntries(bulleted, 'tombase'), ['y.dart']);
    const wrapped = 'Sources: `lib/src/tombase/a/x.dart`,\n`y.dart`.\n\n';
    expect(sourceListOf(wrapped, 'tombase'), ['a/x.dart', 'a/y.dart']);
    expect(sourceListOf('Source: `orphan.dart`.\n\n', 'tombase'), isEmpty);
    expect(abbreviatedEntries('Source: `orphan.dart`.\n\n', 'tombase'), [
      'orphan.dart',
    ]);
    expect(sourceListOf('# No source line\n', 'tombase'), isNull);
    expect(
      withoutBlockComments('/// a `/*` marker\nclass A {}\n'),
      '/// a `/*` marker\nclass A {}\n',
    );
    expect(
      withoutBlockComments("var s = '/*';\nclass A {}\n"),
      "var s = '/*';\nclass A {}\n",
    );
    expect(withoutBlockComments('/* one\ntwo */class A {}'), '\nclass A {}');
    expect(memberNameOf('  ) async => grant;'), isNull);
    expect(memberNameOf('  final int count = 0;'), 'count');
    expect(memberNameOf('  Future<void> open(String name) async {'), 'open');
  });

  test('AIBBAS-APS-2: a complete reference has no finding; each convention '
      'broken once is reported once [2026-12-27]', () {
    package();
    expect(codes(), isEmpty);

    // An exported file the Source list leaves out, a bare entry, a name the
    // summary and the index never give, a function and an enum unlisted.
    write('tom_fix/lib/src/tombase/alpha/c.dart', '''
/// Another.
class TomOther {}

/// Counts.
int countThings() => 0;

/// More.
enum TomExtra { one }
''');
    write('tom_fix/lib/tom_fix.dart', '''
export 'src/tombase/alpha/a.dart';
export 'src/tombase/alpha/b.dart';
export 'src/tombase/alpha/c.dart';
''');
    expect(
      codes(),
      unorderedEquals([
        'source alpha/c.dart',
        'index TomExtra',
        'index TomOther',
        'index countThings',
        'unnamed TomExtra',
        'unnamed TomOther',
        'unnamed countThings',
        'functions countThings',
        'enums TomExtra',
        'enums TomExtra',
      ]),
    );
  });

  test('AIBBAS-APS-3: a summary without a module, a module without a summary, '
      'an unlinked summary and a member its section never names '
      '[2026-12-27]', () {
    package();
    write('tom_fix/doc/api/api_summary_ghost.md', '# Ghost\n');
    write('tom_fix/lib/src/tombase/beta/d.dart', '/// D.\nclass TomBeta {}\n');
    write('tom_fix/lib/tom_fix.dart', '''
export 'src/tombase/alpha/a.dart';
export 'src/tombase/alpha/b.dart';
export 'src/tombase/beta/d.dart';
''');
    File(
      p.join(root, 'tom_fix/doc/api/api_summary_alpha.md'),
    ).writeAsStringSync(
      read(
        'tom_fix/doc/api/api_summary_alpha.md',
      ).replaceFirst('| `open` | opens it |\n', ''),
    );
    expect(
      codes(),
      unorderedEquals([
        'orphan-summary ghost',
        'no-summary beta',
        'members TomThing.open',
      ]),
    );
  });

  test('AIBBAS-APS-4: the repair writes what the checks miss and leaves '
      'what a person wrote; the checks are clean after it [2026-12-27]', () {
    package();
    write('tom_fix/lib/src/tombase/beta/d.dart', '''
/// The beta thing.
class TomBeta {
  /// Runs it.
  void run() {}
}
''');
    write(
      'tom_fix/lib/src/tombase/alpha/c.dart',
      '/// Counts.\nint countThings() => 0;\n',
    );
    write('tom_fix/lib/tom_fix.dart', '''
export 'src/tombase/alpha/a.dart';
export 'src/tombase/alpha/b.dart';
export 'src/tombase/alpha/c.dart';
export 'src/tombase/beta/d.dart';
''');
    File(
      p.join(root, 'tom_fix/doc/api/api_summary_alpha.md'),
    ).writeAsStringSync(
      read(
        'tom_fix/doc/api/api_summary_alpha.md',
      ).replaceFirst('| `open` | opens it |\n', ''),
    );
    expect(codes(), isNotEmpty);
    final dry = fillApiReference(fixture(), dryRun: true);
    expect(dry, isNotEmpty);
    expect(
      File(p.join(root, 'tom_fix/doc/api/api_summary_beta.md')).existsSync(),
      isFalse,
    );
    final written = fillApiReference(fixture());
    expect(
      written.map(p.basename),
      containsAll([
        'api_summary_alpha.md',
        'api_summary_beta.md',
        'api_summary_index.md',
      ]),
    );
    expect(codes(), isEmpty);
    final alpha = read('tom_fix/doc/api/api_summary_alpha.md');
    expect(alpha, contains('| `count` | its count |'));
    expect(alpha, contains(furtherMembersHeading));
    expect(alpha, contains('`countThings`'));
    expect(
      read('tom_fix/doc/api/api_summary_beta.md'),
      contains('### TomBeta'),
    );
  });

  test('AIBBAS-APS-5: a package documenting the API it re-exports from '
      'another package (alsoFrom) has no stale name; without alsoFrom it '
      'has [2026-12-27]', () {
    write('tom_base_part/pubspec.yaml', 'name: tom_base_part\n');
    write('tom_base_part/lib/tom_base_part.dart', "export 'src/x.dart';\n");
    write('tom_base_part/lib/src/x.dart', '/// Moved.\nclass TomMoved {}\n');
    write('tom_whole/pubspec.yaml', 'name: tom_whole\n');
    write(
      'tom_whole/lib/tom_whole.dart',
      "export 'package:tom_base_part/tom_base_part.dart';\n"
          "export 'src/own.dart';\n",
    );
    write('tom_whole/lib/src/own.dart', '/// Own.\nclass TomOwn {}\n');
    write('tom_whole/doc/api/api_summary_whole.md', '''
# Whole

### TomOwn

### TomMoved
''');
    final without = checkApiSummary(p.join(root, 'tom_whole'), 'tom_whole');
    expect(without.stale.map((f) => f.symbol), ['TomMoved']);
    final with_ = checkApiSummary(
      p.join(root, 'tom_whole'),
      'tom_whole',
      alsoFrom: [p.join(root, 'tom_base_part')],
    );
    expect(with_.clean, isTrue, reason: '${with_.missing} ${with_.stale}');
  });

  test('AIBBAS-APS-6: the rule reports the module checks and the names, a '
      'name once; without settings a package with summaries gets the names '
      'only [2026-12-27]', () async {
    package();
    write(
      'tom_fix/lib/src/tombase/alpha/c.dart',
      '/// Other.\nclass TomOther {}\n',
    );
    write('tom_fix/lib/tom_fix.dart', '''
export 'src/tombase/alpha/a.dart';
export 'src/tombase/alpha/b.dart';
export 'src/tombase/alpha/c.dart';
''');
    const rule = ApiSummaryRule();
    Future<List<String>> run(Map<String, Object?> settings) async {
      final findings = await rule.check(
        RuleContext(
          scope: RuleScope(RuleRunClass.project, 'tom_fix'),
          parameters: {
            for (final x in rule.parameters) x.name: x.defaultValue,
            ...settings,
          },
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: 'tom_fix',
            files: listScopeFiles(root, p.join(root, 'tom_fix')),
          ),
        ),
      );
      return [for (final f in findings) '${f.code} ${f.evidence}'];
    }

    expect(await run(const {}), ['docs.api-summary.missing TomOther']);
    expect(
      await run(const {
        'modules': {'layer': 'tombase'},
      }),
      unorderedEquals([
        'docs.api-summary.source alpha/c.dart',
        'docs.api-summary.index TomOther',
        'docs.api-summary.unnamed TomOther',
      ]),
    );
  });

  group('docs.api-signatures (check_api_signatures.py\'s self-test)', () {
    late String pkg;
    setUp(() {
      pkg = p.join(root, 'tom_sig');
      write('tom_sig/pubspec.yaml', '''
name: tom_sig
environment:
  sdk: ^3.10.0
''');
      write('tom_sig/lib/tom_sig.dart', '''
/// A component.
class TomComponent {
  /// The component of [type].
  const TomComponent(Type type);

  /// Looks up [key].
  String? lookUp(String key, {bool autoLog = false}) => null;
}

/// Makes clients.
abstract interface class TomFactory {}

/// A point.
class TomPoint {
  /// A point at [x], [y].
  const TomPoint(this.x, this.y);

  /// A point from [json].
  factory TomPoint.fromJson(Map<String, Object?> json) => const TomPoint(0, 0);

  /// The origin.
  TomPoint.origin() : x = 0, y = 0;

  /// The horizontal coordinate.
  final int x;

  /// The vertical coordinate.
  final int y;
}

/// Makes a point.
typedef TomPointMaker =
    TomPoint Function({required int x, required int y});

/// Keys.
abstract final class TomKeys {
  /// Registers [key].
  static void register(String key, {bool replace = false}) {}

  /// The keys.
  static Iterable<String> get keys => const [];
}
''');
      final got = Process.runSync(
        'dart',
        ['pub', 'get', '--offline'],
        workingDirectory: pkg,
        runInShell: Platform.isWindows,
      );
      expect(got.exitCode, 0, reason: '${got.stdout}${got.stderr}');
    });

    const clean = '''
# Sig

### TomComponent

```dart
const TomComponent(Type type)
```

```dart
String? lookUp(
  String key, {
  bool autoLog = false,
})
```

### TomFactory

```dart
abstract interface class TomFactory
```
''';

    Future<List<String>> faults(String summary) async {
      write('tom_sig/doc/api/api_summary_sig.md', summary);
      final sdk = sdkLibraryRoot();
      expect(sdk, isNotNull);
      final tally = await checkApiSignatures(
        pkg,
        p.join(pkg, 'doc', 'api'),
        'tom_sig',
        sdkPath: p.dirname(sdk!),
      );
      expect(tally, isNotNull);
      return tally!.faults;
    }

    test('AIBBAS-APS-7: quoted signatures that hold report nothing; a usage '
        'sample is counted and not compared [2026-12-27]', () async {
      expect(await faults(clean), isEmpty);
      expect(
        await faults(
          '### TomComponent\n\n```dart\nfinal c = TomComponent(int);\n```\n',
        ),
        isEmpty,
      );
    });

    // A summary that ends every quoted declaration with `;`, the convention of
    // the TomSpecs summaries: each quote is compared, not taken for a sample.
    const semicolons = '''
# Sig

### TomPoint

```dart
const TomPoint(this.x, this.y);
factory TomPoint.fromJson(Map<String, Object?> json);
TomPoint.origin();
final int x;
```

```dart
typedef TomPointMaker =
    TomPoint Function({required int x, required int y});
```

```dart
abstract final class TomKeys {
  static void register(String key, {bool replace = false});
  static Iterable<String> get keys;
}
```
''';

    Future<Tally> tally(String summary) async {
      write('tom_sig/doc/api/api_summary_sig.md', summary);
      return (await checkApiSignatures(
        pkg,
        p.join(pkg, 'doc', 'api'),
        'tom_sig',
        sdkPath: p.dirname(sdkLibraryRoot()!),
      ))!;
    }

    test('AIBBAS-APS-9: quotes ending in `;` are compared, a typedef under a '
        'type heading and a type quoted whole included; each damaged once is '
        'reported [2026-12-28]', () async {
      final clean = await tally(semicolons);
      expect(clean.faults, isEmpty);
      expect(clean.programs, 0);
      expect(clean.members, 8);
      final cases = {
        'const TomPoint(this.x, this.y);': (
          'TomPoint(this.x, this.y);',
          'is const, quoted without it',
        ),
        'factory TomPoint.fromJson(': (
          'TomPoint.fromJson(',
          'is a factory, quoted as generative',
        ),
        'final int x;': ('final String x;', '`int`, quoted as `String`'),
        '{required int x, required int y}': (
          '{required int x, int? y}',
          'quoted as',
        ),
        'abstract final class TomKeys': (
          'abstract class TomKeys',
          'quoted as `abstract class`',
        ),
        '{bool replace = false}': ('{bool replace = true}', 'defaults to'),
      };
      for (final MapEntry(key: old, value: (replacement, expected))
          in cases.entries) {
        final got = (await tally(
          semicolons.replaceFirst(old, replacement),
        )).faults;
        expect(
          got.any((f) => f.contains(expected)),
          isTrue,
          reason: '$old -> $replacement: $got',
        );
      }
    });

    test('AIBBAS-APS-10: usage samples are counted and not compared: a call, '
        'an assignment, an await, import lines; a truncated quote is a fault '
        '[2026-12-28]', () async {
      const samples = '''
### TomPoint

```dart
final p = TomPoint.fromJson({'x': 1});
```

```dart
registerPoints();
final origin = await loadOrigin();
```

```dart
import 'package:tom_sig/tom_sig.dart';
```
''';
      final got = await tally(samples);
      expect(got.faults, isEmpty);
      expect(got.programs, 3);
      expect(got.members, 0);
      final truncated = await tally(
        '### TomPoint\n\n```dart\nTomPoint.fromJson(Map<String, Object?> json\n```\n',
      );
      expect(
        truncated.faults.single,
        contains('does not parse as a signature'),
      );
    });

    test(
      'AIBBAS-APS-8: a parameter type, a named parameter, const and a '
      'class\'s modifiers, each damaged once, are reported [2026-12-27]',
      () async {
        final cases = {
          '  String key, {\n': (
            '  int key, {\n',
            'is `String`, quoted as `int`',
          ),
          '  bool autoLog = false,\n': (
            '  bool autoLogging = false,\n',
            'no named parameter `autoLogging`',
          ),
          'const TomComponent(Type type)': (
            'TomComponent(Type type)',
            'is const, quoted without it',
          ),
          'abstract interface class TomFactory': (
            'abstract class TomFactory',
            'quoted as `abstract class`',
          ),
        };
        for (final MapEntry(key: old, value: (replacement, expected))
            in cases.entries) {
          final got = await faults(clean.replaceFirst(old, replacement));
          expect(
            got.any((f) => f.contains(expected)),
            isTrue,
            reason: '$old -> $replacement: $got',
          );
        }
      },
    );
  });
}
