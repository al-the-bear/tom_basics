/// `docs.error-keys` — tom_core's check_doc_error_keys.py: a module
/// document's Error keys section, a package document and a module guide
/// against the keys the code raises, and a package's suite against the keys
/// its code raises; each fault raised once beside its clean twin, and the
/// script's false-positive guards.
///
/// Test IDs: AIBBAS-ERK-1..10.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/error_keys_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_erk_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void edit(String rel, String from, String to) {
    final text = File(p.join(root, rel)).readAsStringSync();
    expect(text.contains(from), isTrue, reason: 'no `$from` in $rel');
    write(rel, text.replaceFirst(from, to));
  }

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = ErrorKeysRule();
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

  /// A Tom library raising the `store.error` family: a thrown key, an
  /// `errorKey:` key, a key handed to a result (pass 2), an interpolated
  /// raise, and a configuration key of no raised family; its suite names
  /// every key.
  void package() {
    write('tom_fix/pubspec.yaml', 'name: tom_fix\n');
    write('tom_fix/lib/src/base/store/store.dart', '''
import 'store_keys.dart';

/// A store.
class TomStore {
  TomStore(super.key);

  void open() {
    throw TomException(
      'store.error.locked',
      'the store is locked',
    );
  }

  final validator = TomValidator(errorKey: 'store.error.invalid_url');

  TomResult find() => TomResult(error: 'store.error.not_found');

  void fail(String kind) => throw StoreError('store.error.\$kind.failed');

  final provider = config['store.providers'];

  void check() => throw StateError('cannot do that.now');
}
''');
    write('tom_fix/lib/src/base/store/store_keys.dart', '// keys\n');
    // A dartdoc example outside the module: no raise for the suite.
    write('tom_fix/lib/src/base/other/other.dart', '''
/// Use it so:
///
/// ```dart
/// throw TomException('payment.transfer.rejected');
/// ```
void other() {}
''');
    write('tom_fix/test/store_test.dart', '''
void main() {
  test('keys', () {
    expect(() => open(), throwsA(isA<TomException>()));
    expect(error, 'store.error.locked');
    expect(error, 'store.error.invalid_url');
    expect(error, 'store.error.disk.failed');
  });
}
''');
    write('docs/tom_fix_store.md', '''
# The store

On disk at `tom_fix/lib/src/base/store/` — 2 files.

## Overview

The store's `result.error` field carries the key.

## Error keys

| Key | When |
| --- | --- |
| `store.error.locked` / `invalid_url` | locked, or a bad URL |
| `store.error.not_found` | nothing there |
| `store.error.disk.failed` | the disk failed |

## Usage

`store.error.locked` again, outside the section, is not read.
''');
  }

  group('module documents', () {
    test('AIBBAS-ERK-1: an Error keys section naming every key the module '
        'raises is clean: the suffix shorthand, a key handed to a result, an '
        'instance of an interpolated raise, a field access and a '
        'configuration key of no raised family [2026-12-28]', () async {
      package();
      expect(
        await run('tom_fix', {
          'documents': ['../docs'],
        }),
        isEmpty,
      );
    });

    test('AIBBAS-ERK-2: a dropped key is absent, a mistyped one unknown; a '
        'dartdoc example is no raise [2026-12-28]', () async {
      package();
      edit(
        'docs/tom_fix_store.md',
        '| `store.error.not_found` | nothing there |\n',
        '| `store.error.not_fond` | nothing there |\n',
      );
      expect(
        await run('tom_fix', {
          'documents': ['../docs/*.md'],
        }),
        unorderedEquals([
          'docs.error-keys.absent store.error.not_found',
          'docs.error-keys.unknown store.error.not_fond',
        ]),
      );
    });

    test('AIBBAS-ERK-3: a document naming another package is judged against '
        'that package; documents stating no vocabulary are unread '
        '[2026-12-28]', () async {
      package();
      write('tom_other/pubspec.yaml', 'name: tom_other\n');
      edit(
        'docs/tom_fix_store.md',
        '| `store.error.locked` / `invalid_url` |',
        '| `store.error.locked` |',
      );
      expect(
        await run('tom_other', {
          'documents': ['../docs'],
          'untested': false,
        }),
        ['docs.error-keys.absent store.error.invalid_url'],
      );
      write('notes/plain.md', '# Notes\n\nNo vocabulary here.\n');
      expect(
        await run('tom_fix', {
          'documents': ['../notes'],
        }),
        ['docs.error-keys.unread ../notes'],
      );
    });
  });

  group('package documents', () {
    // A repository (`core/`) holding a folder of samples, found by name.
    void sample() {
      Directory(p.join(root, 'core/.git')).createSync(recursive: true);
      write('core/tom_samples/shop/pubspec.yaml', 'name: shop\n');
      write('core/tom_samples/shop/lib/shop.dart', '''
void a() => throw ShopException('shop.order.empty');
void b() => validate(errorKey: 'error.taxIdTaken');
''');
      write(
        'core/tom_samples/shop/bin/serve.dart',
        "void c() => throw ShopException('shop.order.closed');\n",
      );
      write(
        'core/tom_samples/shop/example/demo.dart',
        "void d() => throw ShopException('shop.order.demo');\n",
      );
      write('docs/shop.md', '''
# Shop

`tom_samples/shop/` — 3 files

An empty order answers shop.order.empty, a closed one `shop.order.closed`;
the demo raises `shop.order.demo`. A taken tax id renders error.taxIdTaken.

```text
It also teaches login.error.2fa.invalid-code, which the server raises.
```
''');
    }

    test('AIBBAS-ERK-4: a package document naming every key of lib/, bin/ '
        'and example/ anywhere (prose, code spans, fences) is clean; a '
        'framework key it does not raise is no fault [2026-12-28]', () async {
      sample();
      expect(
        await run('core/tom_samples/shop', {
          'documents': ['../../../docs'],
          'untested': false,
        }),
        isEmpty,
      );
    });

    test('AIBBAS-ERK-5: a key the package raises and its document never '
        'names is absent [2026-12-28]', () async {
      sample();
      edit('docs/shop.md', 'error.taxIdTaken.', 'a message.');
      expect(
        await run('core/tom_samples/shop', {
          'documents': ['../../../docs'],
          'untested': false,
        }),
        ['docs.error-keys.absent error.taxIdTaken'],
      );
    });
  });

  group('module guides', () {
    void guides() {
      write('tom_core/pubspec.yaml', 'name: tom_core\n');
      write(
        'tom_core/lib/src/base/prefs/prefs.dart',
        "export 'package:tom_core_base/src/base/prefs/prefs.dart';\n",
      );
      write('tom_core_base/pubspec.yaml', 'name: tom_core_base\n');
      write('tom_core_base/lib/src/base/prefs/prefs.dart', '''
void a() => throw TomException('preferences.store.closed');
void b() => throw TomException('preferences.value.invalid');
''');
      write(
        'tom_core/lib/src/base/clock/clock.dart',
        "void c() => throw TomException('clock.error.stopped');\n",
      );
      write('tom_core/lib/src/base/quiet/quiet.dart', 'void q() {}\n');
      write('tom_core/doc/prefs/prefs.md', '''
# Preferences

Call `preferences.getOr` or preferences.set to read and write.

### Outcomes

| Key | When |
| --- | --- |
| `preferences.store.closed` | the store is closed |

## Failure keys

- `preferences.value.invalid`: a value that does not convert.
''');
      write('tom_core/doc/quiet/quiet.md', '# Quiet\n\nNothing to raise.\n');
      write(
        'tom_core/test/all_test.dart',
        "const keys = ['preferences.store.closed', 'preferences.value.invalid', "
            "'clock.error.stopped'];\n",
      );
    }

    const modules = {'root': 'lib/src/base', 'document': 'doc/{m}/{m}.md'};

    test('AIBBAS-ERK-6: a guide naming every key of its module anywhere is '
        'clean, its method references are no unknown keys; the module\'s '
        'code is read in the alsoFrom package; a module without a guide or '
        'without raises is passed [2026-12-28]', () async {
      guides();
      expect(
        await run('tom_core', {
          'modules': modules,
          'alsoFrom': ['../tom_core_base'],
        }),
        isEmpty,
      );
    });

    test('AIBBAS-ERK-7: a key the module raises and its guide never names is '
        'absent; without alsoFrom the forwarded code raises nothing '
        '[2026-12-28]', () async {
      guides();
      edit(
        'tom_core/doc/prefs/prefs.md',
        '- `preferences.value.invalid`: a value',
        '- A value',
      );
      expect(
        await run('tom_core', {
          'modules': modules,
          'alsoFrom': ['../tom_core_base'],
        }),
        ['docs.error-keys.absent preferences.value.invalid'],
      );
      expect(await run('tom_core', {'modules': modules}), isEmpty);
    });
  });

  group('suites', () {
    test('AIBBAS-ERK-8: a key no test names is untested at its first raise; '
        'throwsA(isA<...>()) names no key, a dartdoc example raises '
        'nothing, an interpolated raise is covered by an instance, and '
        'testedBy adds a package\'s tests [2026-12-28]', () async {
      package();
      expect(await run('tom_fix'), isEmpty);
      edit(
        'tom_fix/test/store_test.dart',
        "    expect(error, 'store.error.disk.failed');\n",
        '',
      );
      edit(
        'tom_fix/test/store_test.dart',
        "    expect(error, 'store.error.locked');\n",
        '',
      );
      expect(await run('tom_fix'), [
        'docs.error-keys.untested store.error.\$kind.failed',
        'docs.error-keys.untested store.error.locked',
      ]);
      write('tom_fix_app/pubspec.yaml', 'name: tom_fix_app\n');
      write(
        'tom_fix_app/test/app_test.dart',
        "const keys = ['store.error.locked', 'store.error.ssd.failed'];\n",
      );
      expect(
        await run('tom_fix', {
          'testedBy': ['../tom_fix_app'],
        }),
        isEmpty,
      );
    });

    test(
      'AIBBAS-ERK-9: where the rule is on: a Tom library by default, an '
      'application or another package only with settings (untested: '
      'true), untested: false switches the suite check off [2026-12-28]',
      () async {
        write('shop/pubspec.yaml', 'name: shop\n');
        write(
          'shop/lib/shop.dart',
          "void a() => throw ShopException('shop.order.empty');\n",
        );
        expect(await run('shop'), isEmpty);
        expect(await run('shop', {'untested': true}), [
          'docs.error-keys.untested shop.order.empty',
        ]);
        write('tom_app/pubspec.yaml', 'name: tom_app\n');
        write(
          'tom_app/bin/app.dart',
          "void a() => throw AppException('app.start.failed');\n",
        );
        expect(await run('tom_app'), isEmpty);
        expect(await run('tom_app', {'untested': true}), [
          'docs.error-keys.untested app.start.failed',
        ]);
        package();
        edit('tom_fix/test/store_test.dart', 'store.error.locked', 'x');
        expect(await run('tom_fix'), [
          'docs.error-keys.untested store.error.locked',
        ]);
        expect(await run('tom_fix', {'untested': false}), isEmpty);
      },
    );
  });

  test('AIBBAS-ERK-10: families, interpolated patterns (`\$x` and `\${x}`), '
      'the section shorthand across a line break, and prose not read as a '
      'suffix [2026-12-28]', () {
    expect(errorKeyFamily('login.error.2fa.expired'), 'login.error');
    expect(errorKeyFamily('file_endpoint.invalid_id'), 'file_endpoint');
    expect(
      errorKeyMatches(
        r'authentication.2fa.$type.no_service',
        'authentication.2fa.totp.no_service',
      ),
      isTrue,
    );
    expect(
      errorKeyMatches(r'auth.${type}.missing', 'auth.sms-code.missing'),
      isTrue,
    );
    expect(errorKeyMatches(r'auth.$type.missing', 'auth.missing'), isFalse);
    expect(
      [
        for (final m in raisedKeys('''
throw TomException('a.b.c');
throw TomException(
  'a.b.d', 'x');
final v = TomValidator(errorKey: 'error.invalidUrl');
TomException(super.key);
throw StateError('cannot open.it');
'''))
          m.group(1),
      ],
      ['a.b.c', 'a.b.d', 'error.invalidUrl'],
    );
    expect(
      documentedErrorKeys('''
## Error keys

Raised as `oauth.provider.http_error`, `.bad_token`
and `malformed_json`; every backend's `get` is not a key, nor is
`field_encryption.dart`.

## Next
'''),
      {
        'oauth.provider.http_error',
        'oauth.provider.bad_token',
        'oauth.provider.malformed_json',
      },
    );
    expect(documentedErrorKeys('## Errors\n\n`a.b`\n'), isNull);
    expect(errorKeysNamedIn('see a.b.c. and `x.y-z`, not A.b or \$a.b'), {
      'a.b.c',
      'x.y-z',
    });
  });
}
