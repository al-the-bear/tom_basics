/// `docs.api-names` beyond names: the shapes a span names a type in (type
/// arguments, arguments, a family's prefix), `Type.member` judged against
/// the type and its supertypes, member tables, existence tables, history
/// sections and globs among the documents — the checks of tom_core's
/// `check_doc_phantom_names.py`, `check_member_attributions.py` (its
/// self-test ported) and `check_unimplemented_claims.py`, made general; and
/// the type index they read.
///
/// Test IDs: AIBBAS-APN-1..12.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  group('the shapes of a span', () {
    test('AIBBAS-APN-1: type arguments and arguments are read as the own name '
        'they follow; a family is read by its prefix [2026-12-27]', () {
      const own = ['Tom'];
      expect(apiNamesOf('TomList<E>', own, calls: false), [('TomList', null)]);
      expect(apiNamesOf('TomMap<K, V>', own, calls: false), [('TomMap', null)]);
      expect(apiNamesOf('TomStore.open(path)', own, calls: false), [
        ('TomStore', null),
        ('TomStore', 'open'),
      ]);
      expect(apiNamesOf('TomForm<T>.of(context)', own, calls: false), [
        ('TomForm', null),
        ('TomForm', 'of'),
      ]);
      expect(apiNamesOf('TomFoo(bar: 1)', own, calls: false), [
        ('TomFoo', null),
      ]);
      // Not own, and a call with arguments only for own names.
      expect(apiNamesOf('List<E>', own, calls: false), isEmpty);
      expect(apiNamesOf('run(x)', own, calls: true), isEmpty);
      expect(familyOf('TomAnimated*', own), 'TomAnimated');
      expect(familyOf('TomCupertinoForm…', own), 'TomCupertinoForm');
      expect(familyOf('TomN...', own), 'TomN');
      expect(familyOf('Tom*', own), isNull);
      expect(familyOf('Other*', own), isNull);
    });
  });

  group('the type index', () {
    test('AIBBAS-APN-2: a brace or a declaration inside a string or a comment '
        'is not read; line count and length are kept [2026-12-27]', () {
      const source = '''
class TomA {
  // class TomGhost { void ghost() {} }
  final s = '}';
  void kept() {}
}
''';
      final masked = maskLiterals(source);
      expect(masked.length, source.length);
      expect(masked.split('\n').length, source.split('\n').length);
      final index = DartTypeIndex.of({'/w/pkg/lib/a.dart': source});
      expect(index.closure('TomA'), containsAll(['s', 'kept']));
      expect(index.declares('TomGhost'), isFalse);
    });

    test('AIBBAS-APN-3: the member pattern reads the shapes that defeated it '
        'once: a generic return type, a record type, a parameter with a '
        'default, a body modifier, a method named sync [2026-12-27]', () {
      const source = '''
class TomB {
  static List<dynamic>? list(String a) => [];
  static (TomB, bool) start(int x) => (TomB(), true);
  static ({String schema, List<int> divergences}) read(String s) => throw 0;
  Color? color(String? basePath, [String suffix = '']) => null;
  void begin() async {}
  void sync() {}
  int get count => 0;
  TomB();
  const TomB.unscoped();
}
''';
      final index = DartTypeIndex.of({'/w/pkg/lib/b.dart': source});
      final members = index.types['TomB']!.single.members;
      expect(
        members,
        containsAll([
          'list',
          'start',
          'read',
          'color',
          'begin',
          'sync',
          'count',
          'unscoped',
        ]),
      );
      expect(members, isNot(contains('suffix')));
      expect(members, isNot(contains('async')));
    });

    test('AIBBAS-APN-4: enum constants (a semicolon in a comment ends no '
        'list), extension members on their type, Object\'s and Enum\'s '
        'members; a closure that leaves the workspace is unknown, the SDK '
        'completes one [2026-12-27]', () {
      const source = '''
enum TomState {
  /// Reserved; not used yet.
  none,
  active(1);

  const TomState([this.level = 0]);
  final int level;
}
class TomC extends TomD with TomM {}
class TomD {
  void fromD() {}
}
mixin TomM {
  void fromM() {}
}
extension TomCExtra on TomC {
  void extra() {}
}
class TomWidget extends StatelessWidget {}
extension TomContextSize on BuildContext {
  double get width => 0;
}
class TomZoned extends DateTime {
  void convertToTzSameInstant() {}
}
''';
      final sdk = <String, String>{
        '/sdk/core/date_time.dart': '''
class DateTime implements Comparable<DateTime> {
  DateTime toUtc() => this;
}
abstract interface class Comparable<T> {
  int compareTo(T other);
}
''',
      };
      final index = DartTypeIndex.of({'/w/pkg/lib/c.dart': source}, sdk: sdk);
      expect(
        index.closure('TomState'),
        containsAll(['none', 'active', 'level', 'index', 'name', 'values']),
      );
      expect(
        index.closure('TomC'),
        containsAll(['fromD', 'fromM', 'extra', 'toString', 'hashCode']),
      );
      expect(index.closure('TomWidget'), isNull);
      // Known only through an extension: not declared, its walk unknown.
      expect(index.declares('BuildContext'), isFalse);
      expect(index.closure('BuildContext'), isNull);
      expect(
        index.closure('TomZoned'),
        containsAll(['toUtc', 'compareTo', 'convertToTzSameInstant']),
      );
      expect(index.typeNames, containsAll(['TomState', 'TomC', 'TomCExtra']));
    });
  });

  group('docs.api-names with members and existence', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_apn_');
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
      const rule = ApiNamesRule();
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
      return [for (final f in findings) '${f.code} ${f.evidence}'];
    }

    void package() {
      write('pkg/pubspec.yaml', 'name: tom_pkg\n');
      write('pkg/lib/ctr.dart', '''
/// The resolvers.
class TomCtr {
  static double? doubleVal(String key) => null;
  static String? textOrNull(String key) => null;
}
class TomStyleResolvers {
  static int? intVal(String key) => null;
}
class TomNodeBase extends StatelessWidget {}
class TomTimezone {
  static TomTimezone? fromName(String name) => null;
}
class TomZonedDate extends TomTimezoned {}
class TomTimezoned extends DateTime {
  TomTimezoned convertToTzSameInstant(TomTimezone t) => this;
}
class TomEmptyState {}
void tomConsumesForm() {}
''');
    }

    test('AIBBAS-APN-5: an invented member is absent; a real member on the '
        'wrong (real, visible) type is member; an inherited member and a '
        'member of a type whose walk leaves the workspace pass; without '
        '`members` the wrong type passes [2026-12-27]', () async {
      package();
      write('pkg/README.md', '''
`TomCtr.doubleVal`, `TomCtr.doubleValue`, `TomStyleResolvers.doubleVal`,
`TomZonedDate.convertToTzSameInstant`, `TomNodeBase.doubleVal`.
''');
      expect(await run('pkg', {'members': true}), [
        'docs.api-names.absent TomCtr.doubleValue',
        'docs.api-names.member TomStyleResolvers.doubleVal',
      ]);
      expect(await run('pkg'), ['docs.api-names.absent TomCtr.doubleValue']);
    });

    test('AIBBAS-APN-6: a record document is not judged for members '
        '[2026-12-27]', () async {
      package();
      write('pkg/doc/migration.md', '''
<!-- record: the migration as it ran -->
# Migration

`TomStyleResolvers.doubleVal` moved to `TomCtr`.
''');
      expect(await run('pkg', {'members': true}), isEmpty);
    });

    group('member tables (check_member_attributions.py\'s self-test)', () {
      const table = ['| Method | Returns |', '| --- | --- |'];
      Future<List<String>> tableFaults(List<String> lines) async {
        package();
        write('pkg/doc/t.md', '${lines.join('\n')}\n');
        return run('pkg', {
          'members': true,
          'documents': ['doc'],
        });
      }

      test('AIBBAS-APN-7: a declared member passes, a renamed one is '
          'member, also when the owner is a heading two levels up and when '
          'the walk runs through the SDK [2026-12-27]', () async {
        expect(
          await tableFaults([
            '### `TomTimezone`',
            '',
            ...table,
            '| `fromName(String name)` | `TomTimezone?` |',
          ]),
          isEmpty,
        );
        expect(
          await tableFaults([
            '### `TomTimezone`',
            '',
            ...table,
            '| `fromNameOrNull(String name)` | `TomTimezone?` |',
          ]),
          ['docs.api-names.member TomTimezone.fromNameOrNull'],
        );
        expect(
          await tableFaults([
            '### `TomTimezone`',
            '#### Static methods',
            '',
            ...table,
            '| `fromNameOrNull(String name)` | `TomTimezone?` |',
          ]),
          ['docs.api-names.member TomTimezone.fromNameOrNull'],
        );
        final sdk = sdkLibraryRoot();
        expect(sdk, isNotNull, reason: 'the Dart SDK is needed here');
        expect(
          await tableFaults([
            '### `TomZonedDate`',
            '',
            ...table,
            '| `toUtc()` | `DateTime` |',
          ]),
          isEmpty,
        );
        expect(
          await tableFaults([
            '### `TomZonedDate`',
            '',
            ...table,
            '| `convertToTimezone(TomTimezone t)` | `TomZonedDate` |',
          ]),
          ['docs.api-names.member TomZonedDate.convertToTimezone'],
        );
      });

      test('AIBBAS-APN-8: a foreign member on a type whose walk leaves the '
          'workspace, a table that lists no members, a named argument, a '
          'top-level name of the owner\'s package and the owner named by the '
          'lead-in pass [2026-12-27]', () async {
        expect(
          await tableFaults([
            '### `TomNodeBase`',
            '',
            ...table,
            '| `createElement()` | `StatelessElement` |',
          ]),
          isEmpty,
        );
        expect(
          await tableFaults([
            '### `TomTimezone`',
            '',
            '| Key | Raised when |',
            '| --- | --- |',
            '| `fromNameOrNull` | never |',
          ]),
          isEmpty,
        );
        expect(
          await tableFaults([
            '### `TomTimezone`',
            '',
            '| Field | Builds |',
            '| --- | --- |',
            '| `cron:` | a schedule |',
          ]),
          isEmpty,
        );
        expect(
          await tableFaults([
            '### `TomTimezone`',
            '',
            ...table,
            '| `tomConsumesForm()` | `void` |',
          ]),
          isEmpty,
        );
        expect(
          await tableFaults([
            '## Resolving',
            '',
            '`TomCtr` resolves a key:',
            '',
            ...table,
            '| `textOrNull(String key)` | `String?` |',
          ]),
          isEmpty,
        );
      });
    });

    test('AIBBAS-APN-9: history sections are not read, their kept '
        'subsections are [2026-12-27]', () async {
      expect(
        blankHistory(
          [
            '## Current API',
            '`kept`',
            '## What changed',
            '`dropped`',
            '### `TomUIGroup` is gone',
            '`dropped too`',
            '### What is still open',
            '`kept again`',
          ].join('\n'),
          sections: const ['What changed'],
          keep: const ['What is still open'],
        ).split('\n'),
        [
          '## Current API',
          '`kept`',
          '## What changed',
          '',
          '###',
          '',
          '### What is still open',
          '`kept again`',
        ],
      );
      package();
      write('pkg/doc/c.md', '''
## Current

`TomCtr.textOrNull`

## What changed

`TomCtr.resolveResourceOrNull` was renamed.

### What is still open

`TomGone`
''');
      expect(
        await run('pkg', {
          'members': true,
          'documents': ['doc'],
          'history': {
            'sections': ['What changed'],
            'keep': ['What is still open'],
          },
        }),
        ['docs.api-names.absent TomGone'],
      );
    });

    test('AIBBAS-APN-10: an existence table denying a declared own type is '
        'denied; a status column, a type not built, a prose mention and a '
        'qualified verdict are read as written (check_unimplemented_claims.py) '
        '[2026-12-27]', () async {
      expect(tableCells('|'), isEmpty);
      expect(tableCells('| a | `b` |'), ['a', '`b`']);
      package();
      write('pkg/doc/plan.md', '''
| Widget | Implemented | Notes |
| --- | --- | --- |
| `TomEmptyState` | **No — superseded** | |
| `TomRadioGroup` | No | not built |
| `TomCtr` | Yes, but not on web | |

| Widget | Status |
| --- | --- |
| `TomEmptyState` | No |
|

TomEmptyState is not implemented.
''');
      expect(
        await run('pkg', {
          'existence': true,
          'documents': ['doc'],
        }),
        [
          'docs.api-names.absent TomRadioGroup',
          'docs.api-names.denied TomEmptyState',
        ],
      );
    });

    test('AIBBAS-APN-11: a family needs a code name with its prefix; a '
        'documents entry may name files by a pattern in its last segment '
        '[2026-12-27]', () async {
      package();
      write('corpus/tom_pkg_one.md', '`TomStyle*` and `TomNone*`\n');
      write('corpus/tom_pkg_two.md', '`TomGone`\n');
      write('corpus/other_pkg.md', '`TomElsewhere`\n');
      expect(
        await run('pkg', {
          'documents': ['../corpus/tom_pkg_*.md'],
        }),
        ['docs.api-names.absent TomNone', 'docs.api-names.absent TomGone'],
      );
    });

    test('AIBBAS-APN-12: the workspace index reads lib/ of every package, '
        'leaves generated files and tests out, and answers the top-level '
        'names of the owner\'s package [2026-12-27]', () {
      package();
      write('pkg/lib/x.reflection.dart', 'class TomGenerated {}\n');
      write('pkg/test/t_test.dart', 'class TomInTest {}\n');
      final index = DartTypeIndex.workspace(root);
      expect(index.declares('TomCtr'), isTrue);
      expect(index.declares('TomGenerated'), isFalse);
      expect(index.declares('TomInTest'), isFalse);
      expect(index.topLevelOfOwner('TomCtr'), contains('tomConsumesForm'));
    });
  });
}
