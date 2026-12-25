/// Pass 11, QUEST RECORDS (`ai.quest-records`): ported from
/// `_ai/schemas/test_quest_records.py`. Each case builds a small root
/// (repos.yaml, the `.tom` quest schema copied from the Tom root above the
/// package, `_ai/quests/...`) in a temp folder.
///
/// Test IDs: AIBBAS-TQR-1..33.
library;

import 'dart:convert';
import 'dart:io';

import 'package:json_schema/json_schema.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/quest_records.dart';

String? _liveTomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

const folderA = "type: folder\nkey: QA\nrepositories:\n  - code/app\n  - '.'\n";
const folderB = 'type: folder\nkey: QB\nrepositories: []\n';
const repoQ =
    'type: repo\nurl: git@github.com:o/q.git\nbranch: main\nrepositories: []\n';

void main() {
  final live = _liveTomRoot();
  final schemaFile = live == null ? null : p.join(live, questSchemaPath);
  final haveSchema = schemaFile != null && File(schemaFile).existsSync();
  final temps = <Directory>[];
  tearDown(() {
    for (final t in temps) {
      if (t.existsSync()) t.deleteSync(recursive: true);
    }
    temps.clear();
  });

  String tree(Map<String, String> files) {
    final root = Directory.systemTemp.createTempSync('aibb_tqr_');
    temps.add(root);
    Directory(p.join(root.path, '_ai', 'quests')).createSync(recursive: true);
    File(p.join(root.path, 'repos.yaml')).writeAsStringSync(
      'repos:\n  - {path: code/app, kind: code}\n'
      '  - {path: code/lib, kind: code}\n',
    );
    if (haveSchema) {
      File(p.join(root.path, questSchemaPath))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(File(schemaFile).readAsStringSync());
    }
    for (final e in files.entries) {
      File(p.join(root.path, '_ai', e.key))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    return root.path;
  }

  List<(String, String)> run(Map<String, String> files, {bool schema = true}) {
    final root = tree(files);
    return checkQuestRecords(p.join(root, '_ai'), root: root, schema: schema);
  }

  bool has(List<(String, String)> found, String path, String text) =>
      found.any((f) => f.$1 == path && f.$2.contains(text));

  test('AIBBAS-TQR-1: valid folder quests with known repositories report '
      'nothing (clean) [2026-12-25]', () {
    expect(
      run({'quests/a/quest.yaml': folderA, 'quests/b/quest.yaml': folderB}),
      isEmpty,
    );
  });

  test('AIBBAS-TQR-2: a quest folder without quest.yaml is named (missing) '
      '[2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml': folderA,
      'quests/b/overview.b.md': '# b\n',
    });
    expect(
      has(found, 'quests/b/quest.yaml', 'missing'),
      isTrue,
      reason: '$found',
    );
  });

  test('AIBBAS-TQR-3: an unknown repository is named; `.` and known ones '
      'are not (unknown_repo) [2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml':
          "type: folder\nkey: QA\nrepositories:\n  - code/gone\n  - '.'\n"
          '  - code/lib\n',
    });
    expect(has(found, 'quests/a/quest.yaml', '`code/gone` is no path'), isTrue);
    expect(
      found.any((f) => f.$2.contains('`.`') || f.$2.contains('code/lib')),
      isFalse,
      reason: '$found',
    );
  });

  group('schema', () {
    test('AIBBAS-TQR-4: an unknown type is named (schema_type) '
        '[2026-12-25]', () {
      final found = run({
        'quests/a/quest.yaml': 'type: shared\nrepositories: []\nowner: me\n',
      });
      expect(
        has(found, 'quests/a/quest.yaml', 'schema: type'),
        isTrue,
        reason: '$found',
      );
    });

    test('AIBBAS-TQR-5: an extra key is named (schema_extra_key) '
        '[2026-12-25]', () {
      final found = run({
        'quests/a/quest.yaml': 'type: shared\nrepositories: []\nowner: me\n',
      });
      expect(has(found, 'quests/a/quest.yaml', 'owner'), isTrue);
    });
  }, skip: haveSchema ? false : 'the quest schema is not above the package');

  test('AIBBAS-TQR-6: without the schema the hand checks still run '
      '(schema_off_hand_checks_run) [2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml': 'type: shared\nrepositories:\n  - code/gone\n',
    }, schema: false);
    expect(has(found, 'quests/a/quest.yaml', 'code/gone'), isTrue);
    expect(found.any((f) => f.$2.contains('schema:')), isFalse);
  });

  test('AIBBAS-TQR-7: a repo quest without its descriptor is named '
      '(descriptor_missing) [2026-12-25]', () {
    final found = run({'quests/r/quest.yaml': repoQ});
    expect(
      has(
        found,
        'quests/r/quest.yaml',
        'needs its descriptor quest_repos/r.quest.yaml',
      ),
      isTrue,
    );
  });

  test('AIBBAS-TQR-8: a matching descriptor, and one of a quest not '
      'checked out, are fine (descriptor_ok_and_not_checked_out) '
      '[2026-12-25]', () {
    final found = run({
      'quests/r/quest.yaml': repoQ,
      'quest_repos/r.quest.yaml': repoQ.replaceAll('[]', "\n  - '.'"),
      'quest_repos/far.quest.yaml': repoQ.replaceAll('q.git', 'far.git'),
    });
    expect(found, isEmpty);
  });

  test('AIBBAS-TQR-9: a stub at the old place quests/<q>.quest.yaml is '
      'not read (old_stub_place_ignored) [2026-12-25]', () {
    final found = run({
      'quests/r/quest.yaml': repoQ,
      'quests/r.quest.yaml': repoQ,
    });
    expect(has(found, 'quests/r/quest.yaml', 'needs its descriptor'), isTrue);
  });

  test('AIBBAS-TQR-10: a descriptor of a folder quest is named '
      '(descriptor_of_folder_quest) [2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml': folderA,
      'quest_repos/a.quest.yaml': folderA,
    });
    expect(
      has(found, 'quest_repos/a.quest.yaml', 'only for a repo-based quest'),
      isTrue,
    );
  });

  test('AIBBAS-TQR-11: a descriptor whose setup differs is named '
      '(descriptor_differs) [2026-12-25]', () {
    final found = run({
      'quests/r/quest.yaml': repoQ,
      'quest_repos/r.quest.yaml': repoQ.replaceAll('main', 'dev'),
    });
    expect(
      has(
        found,
        'quest_repos/r.quest.yaml',
        'differs from quests/r/quest.yaml (branch)',
      ),
      isTrue,
    );
  });

  test('AIBBAS-TQR-12: a leftover _ai/quests.yaml is not read '
      '(no_registry_read) [2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml': folderA,
      'quests/c/quest.yaml': folderB,
      'quests.yaml':
          'quests:\n  - { id: a, type: repo, url: x }\n'
          '  - { id: z, type: folder }\n',
    });
    expect(
      found.any((f) => f.$1.contains('quests.yaml') && !f.$1.contains('/')),
      isFalse,
    );
    expect(found.any((f) => f.$2.contains('quests.yaml')), isFalse);
  });

  const keyless = {
    'quests/a/quest.yaml': 'type: folder\nrepositories: []\n',
    'quests/b/quest.yaml': folderB,
    'quests/c/quest.yaml': 'type: folder\nkey: QB\nrepositories: []\n',
  };

  test('AIBBAS-TQR-13: a folder quest without key is named from format '
      'version 12 (key_missing) [2026-12-25]', () {
    final found = run({
      ...keyless,
      'format-version.yaml': 'version: 12\ndate: 2026-12-07\n',
    });
    expect(has(found, 'quests/a/quest.yaml', 'key: missing'), isTrue);
  });

  test('AIBBAS-TQR-14: before version 12 a missing key is no finding '
      '(key_missing_before_v12_is_fine) [2026-12-25]', () {
    final found = run({
      ...keyless,
      'format-version.yaml': 'version: 11\ndate: 2026-11-25\n',
    });
    expect(found.any((f) => f.$2.contains('key: missing')), isFalse);
  });

  test('AIBBAS-TQR-15: a key two quests share is named (key_twice) '
      '[2026-12-25]', () {
    final found = run({
      ...keyless,
      'format-version.yaml': 'version: 12\ndate: 2026-12-07\n',
    });
    expect(
      has(found, 'quests/c/quest.yaml', "key `QB` is quest b's key too"),
      isTrue,
    );
  });

  test('AIBBAS-TQR-16: a repo quest needs no key '
      '(key_not_needed_for_repo_quest) [2026-12-25]', () {
    final found = run({
      'quests/r/quest.yaml': repoQ,
      'quest_repos/r.quest.yaml': repoQ,
      'format-version.yaml': 'version: 12\n',
    });
    expect(found.any((f) => f.$2.contains('key')), isFalse);
  });

  const productsA =
      'type: folder\nkey: QA\nrepositories:\n  - code/app\nproducts:\n'
      '  - {id: app, name: App, folder: code/app/specs}\n'
      '  - {id: app, name: App again}\n'
      '  - {id: other, name: Other, folder: code/lib/specs}\n';
  const productsB =
      "type: folder\nkey: QB\nrepositories:\n  - '.'\nproducts:\n"
      '  - {id: b_app, name: B App, folder: code/app/specs}\n';
  List<(String, String)> products() =>
      run({'quests/a/quest.yaml': productsA, 'quests/b/quest.yaml': productsB});

  test('AIBBAS-TQR-17: a product id twice in a quest is named '
      '(product_id_twice) [2026-12-25]', () {
    expect(
      has(products(), 'quests/a/quest.yaml', 'the id `app` is there twice'),
      isTrue,
    );
  });

  test('AIBBAS-TQR-18: a product folder outside the quest\'s repositories '
      'is named (product_folder_outside) [2026-12-25]', () {
    expect(
      has(
        products(),
        'quests/a/quest.yaml',
        "`other`'s folder `code/lib/specs` lies in none",
      ),
      isTrue,
    );
  });

  test('AIBBAS-TQR-19: a folder two products share is named '
      '(product_folder_shared) [2026-12-25]', () {
    expect(
      has(
        products(),
        'quests/b/quest.yaml',
        "`b_app`'s folder `code/app/specs` is `app@a`'s folder too",
      ),
      isTrue,
    );
  });

  test('AIBBAS-TQR-20: a folder below a repository is fine '
      '(product_folder_inside_is_fine) [2026-12-25]', () {
    expect(products().any((f) => f.$2.contains("`app`'s folder")), isFalse);
  });

  test('AIBBAS-TQR-21: any folder under `.` is fine '
      '(product_folder_under_root_is_fine) [2026-12-25]', () {
    expect(has(products(), 'quests/b/quest.yaml', 'lies in none'), isFalse);
  });

  test('AIBBAS-TQR-22: a product at its repository\'s own folder is clean '
      '(products_clean) [2026-12-25]', () {
    expect(
      run({
        'quests/a/quest.yaml':
            'type: folder\nkey: QA\nrepositories:\n  - code/app\nproducts:\n'
            '  - {id: app, name: App, folder: code/app}\n',
      }),
      isEmpty,
    );
  });

  List<(String, String)> runSplit(Map<String, String> files) {
    final root = tree(files);
    File(p.join(root, 'repos.yaml')).writeAsStringSync(
      '  - {path: ws/one, kind: workspace}\n',
      mode: FileMode.append,
    );
    Directory(p.join(root, 'ws', 'one', 'inner')).createSync(recursive: true);
    File(p.join(root, 'ws', 'one', 'repos.yaml')).writeAsStringSync(
      'version: 2\nrepos:\n  - {path: tom_ai/vscode, kind: code}\n'
      '  - {path: inner, kind: workspace}\n',
    );
    File(
      p.join(root, 'ws', 'one', 'inner', 'repos.yaml'),
    ).writeAsStringSync('version: 2\nrepos:\n  - {path: deep, kind: code}\n');
    return checkQuestRecords(p.join(root, '_ai'), root: root);
  }

  test('AIBBAS-TQR-23: repositories of a cloned workspace\'s own repos.yaml, '
      'nested too, are known (workspace_repositories_known) [2026-12-25]', () {
    expect(
      runSplit({
        'quests/a/quest.yaml':
            'type: folder\nkey: QA\nrepositories:\n  - ws/one/tom_ai/vscode\n'
            '  - ws/one/inner/deep\n  - ws/one\n',
      }),
      isEmpty,
    );
  });

  test('AIBBAS-TQR-24: an unknown repository below a workspace is still '
      'named (workspace_unknown_named) [2026-12-25]', () {
    final found = runSplit({
      'quests/a/quest.yaml':
          'type: folder\nkey: QA\nrepositories:\n  - ws/one/tom_ai/gone\n',
    });
    expect(has(found, 'quests/a/quest.yaml', '`ws/one/tom_ai/gone`'), isTrue);
  });

  test('AIBBAS-TQR-25: a record that is no mapping, and one that does not '
      'read as YAML, are named [2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml': '- a\n- b\n',
      'quests/b/quest.yaml': 'type: [unclosed\n',
    });
    expect(has(found, 'quests/a/quest.yaml', 'is no mapping'), isTrue);
    expect(has(found, 'quests/b/quest.yaml', 'does not read as YAML'), isTrue);
  });

  test('AIBBAS-TQR-26: without the root\'s repos.yaml no repository is '
      'judged [2026-12-25]', () {
    final root = tree({
      'quests/a/quest.yaml': 'type: folder\nkey: QA\nrepositories: [x/y]\n',
    });
    File(p.join(root, 'repos.yaml')).deleteSync();
    expect(questRepoPaths(root), isNull);
    expect(checkQuestRecords(p.join(root, '_ai'), root: root), isEmpty);
  });

  group('schema messages', () {
    late Object? schemaJson;
    late JsonSchema schema;
    setUp(() {
      schemaJson = jsonDecode(File(schemaFile!).readAsStringSync());
      schema = JsonSchema.create(
        schemaJson!,
        schemaVersion: SchemaVersion.draft2020_12,
      );
    });
    List<String> errors(Object? data) => [
      for (final (where, message) in questSchemaErrors(
        schemaJson,
        schema,
        data,
      ))
        '$where: $message',
    ];

    test('AIBBAS-TQR-27: extra keys are one error naming them all, an '
        'unknown type names the enum, as jsonschema words them '
        '[2026-12-25]', () {
      expect(errors({'type': 'shared', 'owner': 1, 'x': 2}), [
        "(top): Additional properties are not allowed ('owner', 'x' were "
            'unexpected)',
        "type: 'shared' is not one of ['folder', 'repo', 'multi']",
      ]);
    });

    test('AIBBAS-TQR-28: a missing property is one error, and an if/then '
        'branch reports its own cause [2026-12-25]', () {
      expect(errors({'type': 'repo'}), ["(top): 'url' is a required property"]);
      expect(
        errors(<String, Object?>{}),
        unorderedEquals([
          "(top): 'type' is a required property",
          "(top): 'url' is a required property",
          "(top): 'repo' is a required property",
        ]),
      );
    });

    test('AIBBAS-TQR-29: nested errors carry their path, list indices '
        'sorted as numbers [2026-12-25]', () {
      expect(
        errors({
          'type': 'multi',
          'repo': {'name': 'a b'},
        }),
        [
          "repo: 'url' is a required property",
          "repo/name: 'a b' does not match '^[A-Za-z0-9_]+\$'",
        ],
      );
      expect(
        errors({
          'type': 'folder',
          'repositories': ['', 'a', 'a', 5],
        }),
        unorderedEquals([
          "repositories: ['', 'a', 'a', 5] has non-unique elements",
          "repositories/0: '' should be non-empty",
          r"repositories/0: '' does not match '^(\\.|[A-Za-z0-9_][A-Za-z0-9_./-]*)$'",
          "repositories/3: 5 is not of type 'string'",
        ]),
      );
    });

    test('AIBBAS-TQR-30: product and key errors as jsonschema words them '
        '[2026-12-25]', () {
      expect(
        errors({
          'type': 'folder',
          'products': [
            {'id': 'X'},
          ],
          'key': 'qq',
        }),
        unorderedEquals([
          "key: 'qq' does not match '^[A-Z][A-Z0-9]{1,5}\$'",
          "products/0: 'name' is a required property",
          "products/0/id: 'X' does not match '^[a-z][a-z0-9_]*\$'",
        ]),
      );
    });
  }, skip: haveSchema ? false : 'the quest schema is not above the package');

  test('AIBBAS-TQR-31: pyRepr writes values as Python repr does '
      '[2026-12-25]', () {
    expect(pyRepr("it's"), '"it\'s"');
    expect(pyRepr(r'a\b'), r"'a\\b'");
    expect(pyRepr([true, null, 1.0, 'x']), "[True, None, 1.0, 'x']");
    expect(pyRepr({'k': 1}), "{'k': 1}");
  });

  test('AIBBAS-TQR-32: YAML 1.1 booleans are read as the guard read them '
      '(a `type: yes` is no string) [2026-12-25]', () {
    final found = run({
      'quests/a/quest.yaml': 'type: yes\nkey: QA\nrepositories: []\n',
    }, schema: haveSchema);
    if (haveSchema) {
      expect(
        has(found, 'quests/a/quest.yaml', 'True is not one of'),
        isTrue,
        reason: '$found',
      );
    }
    expect(found.any((f) => f.$2.contains('key: missing')), isFalse);
  });

  test('AIBBAS-TQR-33: the rule maps each finding to a quest-record finding '
      'on the Tom-root-relative file [2026-12-25]', () {
    final root = tree({'quests/b/overview.b.md': '# b\n'});
    final f = questRecordFindings(root, '_ai');
    expect(
      [for (final x in f) '${x.kind} ${x.path}'],
      ['quest-record _ai/quests/b/quest.yaml'],
    );
  });
}
