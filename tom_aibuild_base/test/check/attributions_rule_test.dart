/// `docs.attributions` — tom_core's check_doc_attributions.py: prose naming
/// a source file and then, still talking about it, a type the file has not
/// got; the two historical faults beside their repaired twins, and each rule
/// bounding a claim (the citation's sentence, the anaphoric next sentence,
/// negations, every cited file, the export walk).
///
/// Test IDs: AIBBAS-ATT-1..9.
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
    tmp = Directory.systemTemp.createTempSync('aibb_att_');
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
    const rule = AttributionsRule();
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
    return [for (final f in findings) '${f.code} ${f.evidence} ${f.line}'];
  }

  /// A Tom library with two screens, a form, a barrel and a part.
  void package() {
    write('tom_ui/pubspec.yaml', 'name: tom_ui\n');
    write('tom_ui/lib/screens/grants_screen.dart', '''
class GrantsScreen {
  Widget build() => TomDataTable(rows: []);
}
''');
    write('tom_ui/lib/screens/board_screen.dart', '''
// Re-runs when the TomDropdownButton changes.
class BoardScreen {
  void initState() {}
}
''');
    write('tom_ui/lib/screens/login_screen.dart', 'class LoginScreen {}\n');
    write('tom_ui/lib/forms/login_form.dart', 'class TomForm {}\n');
    write('tom_ui/lib/src/custom/tom_custom.dart', '''
export 'radio.dart';
part 'tree.part.dart';
''');
    write('tom_ui/lib/src/custom/radio.dart', 'class TomRadioGroupItem {}\n');
    write('tom_ui/lib/src/custom/tree.part.dart', 'class TomAuthTreeNode {}\n');
  }

  test('AIBBAS-ATT-1: the two historical faults: a type claimed of a file '
      'that holds another is misattributed, in the citation\'s sentence and '
      'in an anaphoric next sentence; their repaired twins are clean '
      '[2026-12-28]', () async {
    package();
    write('tom_ui/README.md', '''
# UI

`lib/screens/grants_screen.dart` is a `TomDataTable` of roles (rows) x keys.

`lib/screens/board_screen.dart` shows the board. It re-runs when the
`TomDropdownButton` changes.
''');
    expect(await run('tom_ui'), isEmpty);
    write('tom_ui/README.md', '''
# UI

`lib/screens/grants_screen.dart` is a `DataTable` of roles (rows) x keys.

`lib/screens/board_screen.dart` shows the board. It re-runs when the
`DropdownButtonFormField` changes.
''');
    expect(await run('tom_ui'), [
      'docs.attributions.misattributed DataTable 3',
      'docs.attributions.misattributed DropdownButtonFormField 6',
    ]);
  });

  test('AIBBAS-ATT-2: a name left of the citation, and a next sentence that '
      'names its own subject, are not judged [2026-12-28]', () async {
    package();
    write('tom_ui/doc/screens.md', '''
Each rail destination is a thin `StatelessWidget` configuring `GrantsScreen`
(`lib/screens/grants_screen.dart`). Create and edit open an editor bound to a
`UserDraft`.

`lib/screens/board_screen.dart` renders it. This holds a `RoleDraft`.
''');
    expect(await run('tom_ui'), [
      'docs.attributions.misattributed RoleDraft 5',
    ]);
  });

  test('AIBBAS-ATT-3: a name under a negation is a contrast, not a claim '
      '[2026-12-28]', () async {
    package();
    write('tom_ui/doc/screens.md', '''
`lib/screens/login_screen.dart` carries no `TomForm` of its own, and builds
a raw `StatelessWidget` rather than `Column`. It is a `LoginPanel`.
''');
    expect(await run('tom_ui'), [
      'docs.attributions.misattributed LoginPanel 2',
    ]);
  });

  test('AIBBAS-ATT-4: a claim is judged against every file it cites, and a '
      'barrel contains what it exports and its parts [2026-12-28]', () async {
    package();
    write('tom_ui/doc/screens.md', '''
`lib/screens/login_screen.dart` is a bound `TomForm`
(`lib/forms/login_form.dart`).

Exported from `lib/src/custom/tom_custom.dart`, together with
`TomAuthTreeNode`, `TomRadioGroupItem` and `TomColorPicker`.
''');
    expect(await run('tom_ui'), [
      'docs.attributions.misattributed TomColorPicker 5',
    ]);
  });

  test(
    'AIBBAS-ATT-5: list items and table rows are claims of their own; '
    'fences, contrast mentions without a cited file, non-type spans '
    '(VARCHAR) and an unresolved citation are not judged [2026-12-28]',
    () async {
      package();
      write('tom_ui/doc/screens.md', '''
- `lib/screens/login_screen.dart` mounts the form.
- A `TomMessenger` wraps the `ScaffoldMessenger`.

| File | Holds |
| --- | --- |
| `lib/screens/grants_screen.dart` | `TomDataTable` |
| `lib/screens/board_screen.dart` | `TomTabs`, a `VARCHAR` column |

```dart
// `lib/screens/login_screen.dart` builds a `Scaffold`.
```

`lib/screens/missing_screen.dart` is a `TomGhost`.
''');
      expect(await run('tom_ui'), [
        'docs.attributions.misattributed TomTabs 7',
      ]);
    },
  );

  test(
    'AIBBAS-ATT-6: a changelog and _agent_guidelines/ make no as-is '
    'claim; a nested package\'s documents are its own [2026-12-28]',
    () async {
      package();
      const fault = '`lib/screens/login_screen.dart` is a `TomWizard`.\n';
      write('tom_ui/CHANGELOG.md', fault);
      write('tom_ui/_agent_guidelines/plan.md', fault);
      write('tom_ui/example/pubspec.yaml', 'name: tom_ui_example\n');
      write('tom_ui/example/README.md', fault);
      expect(await run('tom_ui'), isEmpty);
      write('tom_ui/example/lib/screens/login_screen.dart', 'class X {}\n');
      expect(await run('tom_ui/example'), [
        'docs.attributions.misattributed TomWizard 1',
      ]);
    },
  );

  test('AIBBAS-ATT-7: a cited path resolves package-relative, lib-relative '
      'and as <package>/<path> of another package [2026-12-28]', () async {
    package();
    write('tom_base/pubspec.yaml', 'name: tom_base\n');
    write('tom_base/lib/src/store.dart', 'class TomStore {}\n');
    write('tom_ui/doc/screens.md', '''
`screens/login_screen.dart` is a `LoginScreen`.

`tom_base/lib/src/store.dart` declares `TomStore` and `TomCache`.
''');
    expect(await run('tom_ui'), ['docs.attributions.misattributed TomCache 3']);
  });

  test('AIBBAS-ATT-8: a forwarding library is read as the file it forwards '
      'to [2026-12-28]', () async {
    package();
    write('tom_base/pubspec.yaml', 'name: tom_base\n');
    write('tom_base/lib/src/clock.dart', 'class TomClock {}\n');
    write(
      'tom_ui/lib/src/clock.dart',
      "// Moved.\nexport 'package:tom_base/src/clock.dart';\n",
    );
    write(
      'tom_ui/README.md',
      '`lib/src/clock.dart` declares `TomClock`, not a `TomTimer`. '
          'It is a `TomWatch`.\n',
    );
    expect(await run('tom_ui'), ['docs.attributions.misattributed TomWatch 1']);
  });

  test('AIBBAS-ATT-9: a package outside the Tom names or an application is '
      'read only when its documents are set [2026-12-28]', () async {
    write('shop/pubspec.yaml', 'name: shop\n');
    write('shop/lib/shop.dart', 'class Shop {}\n');
    write('shop/README.md', '`lib/shop.dart` declares `Shop` and `Cart`.\n');
    expect(await run('shop'), isEmpty);
    expect(
      await run('shop', {
        'documents': ['.'],
      }),
      ['docs.attributions.misattributed Cart 1'],
    );
    expect(
      await run('shop', {
        'documents': ['README.md'],
      }),
      ['docs.attributions.misattributed Cart 1'],
    );
  });
}
