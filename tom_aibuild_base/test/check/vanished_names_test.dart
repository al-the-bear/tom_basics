/// `dartdoc.vanished-names`, with tom_core's `check_dartdoc_refs.py`
/// self-test ported (the public references and the past-framed names) and
/// the rule on the fixture tree: the vocabulary is the whole repository's,
/// and its packages' dependencies', only Dart packages' files are judged,
/// `ownPrefixes` is a setting.
///
/// Test IDs: AIBBAS-VAN-1..6.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

// check_dartdoc_refs.py's SELF_TEST_SOURCE: a member renamed from
// `describeAnchoring` to `describe`, with what each check must not report
// around it — a name that exists, a dotted SDK member, a markdown link,
// inline code and a fenced block.
const _selfTest = '''
/// Anchoring, described by [describe].
///
/// Renamed from [describeAnchoring], which now names nothing at all.
/// The private helper [_fold] is here; [_gone] is not.
/// A member of a type we declare is judged: [OpsAnchoring.describe] resolves,
/// [OpsAnchoring.describeAnchoring] does not.
/// A member of a type we do not declare is not judged, however it is
/// spelled: [RandomAccessFile.lockSync], [RandomAccessFile.lockNothing].
/// A markdown [link](https://example.com) is not a reference.
/// Inline `[notARef]` is code, not a reference.
/// The legacy `AnchorSink` was replaced by `TomAuditAnchor`.
///
/// ```dart
/// [alsoNotARef]
/// ```
library;

class OpsAnchoring {
  String describe() => _fold('x');
}

String _fold(String s) => s;
TomAuditAnchor? anchor;
''';

void main() {
  group('check_dartdoc_refs.py self-test, ported', () {
    test('AIBBAS-VAN-1: declared types and the public references, private '
        'ones left to dartdoc.references [2026-12-23]', () {
      expect(declaredTypes(_selfTest), {'OpsAnchoring'});
      expect(
        [
          for (final (line, name, _, _) in publicReferences(_selfTest))
            (line, name),
        ],
        [
          (1, 'describe'),
          (3, 'describeAnchoring'),
          (5, 'OpsAnchoring.describe'),
          (6, 'OpsAnchoring.describeAnchoring'),
          (8, 'RandomAccessFile.lockSync'),
          (8, 'RandomAccessFile.lockNothing'),
        ],
      );
    });

    test('AIBBAS-VAN-2: four references judged, the two RandomAccessFile '
        'members not; two name nothing anywhere [2026-12-23]', () {
      final (judged, hits) = judgePublic(
        _selfTest,
        codeWords(_selfTest),
        declaredTypes(_selfTest),
      );
      expect(judged, 4);
      expect(hits, [
        (3, 'describeAnchoring'),
        (6, 'OpsAnchoring.describeAnchoring'),
      ]);
    });

    test('AIBBAS-VAN-3: past-framed names, and the one that appears in no '
        'code [2026-12-23]', () {
      final framed = pastFramedNames(_selfTest);
      expect(framed, [(11, 'AnchorSink'), (11, 'TomAuditAnchor')]);
      final names = codeNames(_selfTest);
      expect(
        [
          for (final (_, n) in framed)
            if (!names.contains(n)) n,
        ],
        ['AnchorSink'],
      );
      // An own-prefixed head that appears nowhere is judged; another
      // prefix's is not.
      const own = '/// See [TomGone.save] and [OtherGone.save].\nvoid x() {}\n';
      expect(judgePublic(own, codeWords(own), const {}).$2, [
        (1, 'TomGone.save'),
      ]);
      expect(
        judgePublic(own, codeWords(own), const {}, ownPrefixes: const []).$2,
        isEmpty,
      );
    });
  });

  group('on the fixture tree', () {
    late ModelFixture f;
    late Directory cache;

    setUp(() {
      f = ModelFixture.create();
      cache = Directory.systemTemp.createTempSync('aibb_van_');
    });
    tearDown(() {
      f.delete();
      cache.deleteSync(recursive: true);
    });

    Future<CheckRun> check() async {
      final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
      return CheckRunner(
        model,
        rules: const [VanishedNamesRule()],
        options: CheckOptions(
          useCache: false,
          toolVersion: 'test',
          cacheFolder: p.join(cache.path, 'verdicts'),
          hashCacheFile: p.join(cache.path, 'hashes.json'),
        ),
      ).run();
    }

    List<String> findings(CheckRun run, String scope) => [
      for (final i in run.record.items)
        if (i.scope.path == scope)
          for (final x in i.findings)
            '${x.code} ${x.location!.file}:${x.location!.line} ${x.evidence}',
    ];

    test('AIBBAS-VAN-4: the vocabulary is the repository\'s: a name another '
        'package of it declares is no finding; generated files are no '
        'vocabulary; a file outside every package is not judged '
        '[2026-12-23]', () async {
      f.write('wa/pkg/two/lib/a.dart', '''
/// Uses [Shared] from a sibling, [Vanished], [Generated] and
/// the legacy `OldSink`.
void a() {}
''');
      f.write('wa/pkg/three/pubspec.yaml', 'name: three\n');
      f.write('wa/pkg/three/lib/shared.dart', 'class Shared {}\n');
      f.write('wa/pkg/three/lib/gen.g.dart', 'class Generated {}\n');
      f.write('wa/tool/loose.dart', '/// Names [Nowhere].\nvoid main() {}\n');
      final run = await check();
      final item = run.record.items.singleWhere((i) => i.scope.path == '.');
      expect(item.scope.kind, ResultScopeKind.repository);
      expect(findings(run, '.'), [
        'dartdoc.vanished-names.public wa/pkg/two/lib/a.dart:1 Vanished',
        'dartdoc.vanished-names.public wa/pkg/two/lib/a.dart:1 Generated',
        'dartdoc.vanished-names.superseded wa/pkg/two/lib/a.dart:2 OldSink',
      ]);
    });

    test('AIBBAS-VAN-5: ownPrefixes is a setting; the rule can be switched '
        'off in checks: [2026-12-23]', () async {
      f.write(
        'wa/pkg/two/lib/a.dart',
        '/// [TomGone.save], [AcmeGone.save].\nvoid a() {}\n',
      );
      final plain = await check();
      expect(findings(plain, '.'), [
        'dartdoc.vanished-names.public wa/pkg/two/lib/a.dart:1 TomGone.save',
      ]);
      f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    dartdoc.vanished-names: {ownPrefixes: [Tom, Acme]}
''');
      final both = await check();
      expect(findings(both, '.'), hasLength(2));
      f.write('wa/buildkit_master.yaml', '''
checks:
  off:
    dartdoc.vanished-names: "not measured here yet"
''');
      final off = await check();
      expect(
        off.record.items.singleWhere((i) => i.scope.path == '.').status,
        ResultStatus.skip,
      );
    });

    test('AIBBAS-VAN-6: a name of a package the judged package depends on '
        '(another repository, through its package config) is no finding; '
        'without a resolution it is [2026-12-23]', () async {
      // pkg/one is a repository of its own: its names are not wa's code.
      f.write('wa/pkg/one/lib/one.dart', 'abstract class OneFileSystem {}\n');
      f.write(
        'wa/pkg/two/lib/a.dart',
        '/// A [OneFileSystem] over storage; the legacy `OneFileSystem`.\n'
            'void a() {}\n',
      );
      final unresolved = await check();
      expect(findings(unresolved, '.'), [
        'dartdoc.vanished-names.public wa/pkg/two/lib/a.dart:1 OneFileSystem',
        'dartdoc.vanished-names.superseded wa/pkg/two/lib/a.dart:1 OneFileSystem',
      ]);
      f.write('wa/pkg/two/.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "two_pkg", "rootUri": "../", "packageUri": "lib/"},
  {"name": "one_pkg", "rootUri": "../../one/", "packageUri": "lib/"}
]}
''');
      final resolved = await check();
      expect(findings(resolved, '.'), isEmpty);
    });
  });
}
