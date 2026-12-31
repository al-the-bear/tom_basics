/// `release.bundled-copies` on a scratch source repository and a scratch
/// project holding the three kinds of copy the VS Code extension bundles of
/// ai_build (packed packages with a commit record and recorded values,
/// copied resources, a per-platform binary whose sources a
/// `pubspec_overrides.yaml` widens): a source change making each stale, a
/// repack making it fresh, a missing record and an unmeasured one
/// (tom_specs checksplit11, the cases of `tomspecs :gate-extension-bundles`).
///
/// Test IDs: AIBBAS-BUN-1..8.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

const _resources = {
  'resources/codespecs/vocabulary.dart': 'tom_code_specs/lib/vocabulary.dart',
  'resources/codespecs/mapping.md': 'tom_core_codespecs/doc/mapping.md',
};

/// The extension's configuration, as its `buildkit.yaml` holds it.
final _settings = <String, Object?>{
  'source': '../ai_build',
  'copies': [
    {
      'name': 'som-packages',
      'kind': 'commit',
      'record': 'vendor/tom_som/versions.json',
      'commit': 'aiBuild.head',
      'dirty': 'aiBuild.dirty',
      'sources': [
        'tom_som_typescript_runtime',
        'tom_som_typescript_v0',
        ':(exclude,glob)*/test/**',
        ':(exclude,glob)*/tests/**',
      ],
      'values': [
        {
          'record': 'tom_som_typescript_runtime',
          'file': 'tom_som_typescript_runtime/package.json',
          'field': 'version',
        },
        {
          'record': 'modelHash',
          'file': 'tom_som_typescript_v0/meta/spec_model.meta.json',
          'field': 'modelHash',
        },
      ],
      'repack': 'npm run som:pack -- --from-head',
    },
    {
      'name': 'codespecs',
      'kind': 'file',
      'files': _resources,
      'repack': 'node scripts/build-som-packages.cjs --catalog-only',
    },
    {
      'name': 'tomspecs',
      'kind': 'commit',
      'record': 'bin/*/tomspecs.build.json',
      'commit': 'clitool.head',
      'dirty': 'clitool.dirty',
      'sources': [
        ':(glob)tom_specs_clitool/lib/**/*.dart',
        'tom_specs_clitool/bin/tomspecs.dart',
        'tom_specs_clitool/pubspec.yaml',
      ],
      'overrides': 'tom_specs_clitool/pubspec_overrides.yaml',
      'repack': 'npm run codespecs:build -- --from-head',
    },
  ],
};

void main() {
  late Directory tmp;
  late String root;
  late String aiBuild;
  late String extension;

  String git(List<String> args) {
    final r = Process.runSync('git', [
      '-C',
      aiBuild,
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@example.org',
      ...args,
    ]);
    if (r.exitCode != 0) fail('git ${args.join(' ')}: ${r.stderr}');
    return (r.stdout as String).trim();
  }

  void put(String base, String rel, String text) => File(p.join(base, rel))
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  String commit(String message) {
    git(['add', '-A']);
    git(['commit', '-q', '-m', message]);
    return git(['rev-parse', 'HEAD']);
  }

  void packSom(String head, {bool dirty = false, bool record = true}) => put(
    extension,
    'vendor/tom_som/versions.json',
    jsonEncode({
      'tom_som_typescript_runtime': '1.0.0',
      'modelHash': 'h1',
      if (record) 'aiBuild': {'head': head, 'dirty': dirty},
    }),
  );

  void buildBinary(String head, {bool dirty = false}) => put(
    extension,
    'bin/darwin-arm64/tomspecs.build.json',
    jsonEncode({
      'clitool': {'head': head, 'dirty': dirty},
    }),
  );

  void copyResources() {
    for (final e in _resources.entries) {
      final to = File(p.join(extension, e.key))
        ..parent.createSync(recursive: true);
      File(p.join(aiBuild, e.value)).copySync(to.path);
    }
  }

  Future<List<String>> run([Map<String, Object?>? settings]) async {
    const rule = BundledCopiesRule();
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.project, 'ext'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...(settings ?? _settings),
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'ext',
          files: const [],
        ),
      ),
    );
    return [
      for (final f in findings)
        '${f.code.split('.').last} ${f.evidence} | ${f.message} | ${f.repeat}',
    ];
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_bundled_');
    root = tmp.resolveSymbolicLinksSync();
    aiBuild = p.join(root, 'ai_build');
    extension = p.join(root, 'ext');
    Directory(aiBuild).createSync();
    Directory(extension).createSync();
    git(['init', '-q']);
    put(
      aiBuild,
      'tom_som_typescript_runtime/package.json',
      jsonEncode({'version': '1.0.0'}),
    );
    put(aiBuild, 'tom_som_typescript_runtime/src/index.ts', 'export {};\n');
    put(
      aiBuild,
      'tom_som_typescript_v0/meta/spec_model.meta.json',
      jsonEncode({'modelHash': 'h1'}),
    );
    for (final source in _resources.values) {
      put(aiBuild, source, 'v1 of $source\n');
    }
    put(aiBuild, 'tom_specs_clitool/lib/a.dart', 'void a() {}\n');
    put(aiBuild, 'tom_specs_clitool/lib/notes.txt', 'x\n');
    put(aiBuild, 'tom_specs_clitool/bin/tomspecs.dart', 'void main() {}\n');
    put(aiBuild, 'tom_specs_clitool/pubspec.yaml', 'name: x\n');
    put(
      aiBuild,
      'tom_specs_clitool/pubspec_overrides.yaml',
      'dependency_overrides:\n  r:\n    path: ../tom_som_dart_runtime\n',
    );
    put(aiBuild, 'tom_som_dart_runtime/lib/r.dart', 'void r() {}\n');
    put(aiBuild, 'tom_som_dart_runtime/test/r_test.dart', 'void main() {}\n');
    final head = commit('initial');
    packSom(head);
    copyResources();
    buildBinary(head);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('AIBBAS-BUN-1: fresh copies pass; unconfigured the rule does '
      'nothing [2026-12-31]', () async {
    expect(await run(), isEmpty);
    expect(await run(const {}), isEmpty);
  });

  test('AIBBAS-BUN-2: a source change makes the packed packages stale, '
      'naming the file and the repack; a test-only change does not; the '
      'repack makes them fresh [2026-12-31]', () async {
    put(aiBuild, 'tom_som_typescript_runtime/tests/t.ts', 'x\n');
    commit('test only');
    expect(await run(), isEmpty);
    put(
      aiBuild,
      'tom_som_typescript_runtime/src/index.ts',
      'export const x = 1;\n',
    );
    final head = commit('runtime change');
    final found = await run();
    expect(found, hasLength(1));
    expect(
      found.single,
      startsWith('stale som-packages | som-packages: 1 file(s) changed'),
    );
    expect(found.single, contains('tom_som_typescript_runtime/src/index.ts'));
    expect(found.single, endsWith('npm run som:pack -- --from-head (in ext)'));
    packSom(head);
    expect(await run(), isEmpty);
  });

  test('AIBBAS-BUN-3: a recorded value that HEAD no longer holds is stale; '
      'a copy taken from uncommitted changes is stale [2026-12-31]', () async {
    put(
      aiBuild,
      'tom_som_typescript_v0/meta/spec_model.meta.json',
      jsonEncode({'modelHash': 'h2'}),
    );
    final head = commit('model');
    expect(await run(), [contains('modelHash h1 recorded, h2 at HEAD')]);
    packSom(head, dirty: true);
    put(
      aiBuild,
      'tom_som_typescript_v0/meta/spec_model.meta.json',
      jsonEncode({'modelHash': 'h1'}),
    );
    commit('model back');
    expect(await run(), [contains('uncommitted changes')]);
  });

  test('AIBBAS-BUN-4: a record without a commit is unmeasured; a missing '
      'record is missing [2026-12-31]', () async {
    packSom('', record: false);
    expect(await run(), [startsWith('unmeasured som-packages')]);
    File(p.join(extension, 'vendor/tom_som/versions.json')).deleteSync();
    expect(await run(), [startsWith('missing som-packages')]);
  });

  test('AIBBAS-BUN-5: a changed resource source is stale until copied '
      'again; a deleted copy is missing [2026-12-31]', () async {
    put(aiBuild, 'tom_code_specs/lib/vocabulary.dart', 'v2\n');
    commit('vocabulary');
    expect(await run(), [
      startsWith(
        'stale codespecs:vocabulary.dart | codespecs:vocabulary.dart: differs ',
      ),
    ]);
    copyResources();
    expect(await run(), isEmpty);
    File(p.join(extension, 'resources/codespecs/mapping.md')).deleteSync();
    expect(await run(), [startsWith('missing codespecs:mapping.md')]);
  });

  test(
    'AIBBAS-BUN-6: the binary is stale when the clitool or a sibling its '
    'overrides name changes, not on a sibling\'s tests or a non-Dart file '
    'in lib; per platform; the rebuild makes it fresh [2026-12-31]',
    () async {
      put(
        aiBuild,
        'tom_som_dart_runtime/test/r_test.dart',
        'void main() {1;}\n',
      );
      put(aiBuild, 'tom_specs_clitool/lib/notes.txt', 'y\n');
      commit('sibling test');
      expect(await run(), isEmpty);
      put(aiBuild, 'tom_som_dart_runtime/lib/r.dart', 'void r() {1;}\n');
      final head = commit('sibling lib');
      final found = await run();
      expect(found, [
        startsWith(
          'stale tomspecs darwin-arm64 | tomspecs darwin-arm64: 1 file',
        ),
      ]);
      expect(found.single, contains('tom_som_dart_runtime/lib/r.dart'));
      buildBinary(head);
      expect(await run(), isEmpty);
      buildBinary(head, dirty: true);
      expect(await run(), [startsWith('stale tomspecs darwin-arm64')]);
    },
  );

  test('AIBBAS-BUN-7: no record matching the platform pattern is missing; '
      'a commit the source lacks is unmeasured [2026-12-31]', () async {
    Directory(p.join(extension, 'bin')).deleteSync(recursive: true);
    expect(await run(), [startsWith('missing tomspecs')]);
    buildBinary('0123456789abcdef0123456789abcdef01234567');
    expect(await run(), [
      allOf(startsWith('unmeasured tomspecs darwin-arm64'), contains('not in')),
    ]);
  });

  test('AIBBAS-BUN-8: a source that is no git checkout, or a copy without a '
      'kind, is a bad setting [2026-12-31]', () async {
    expect(await run({'source': '../nope', 'copies': const []}), [
      startsWith('bad-setting'),
    ]);
    expect(
      await run({
        'source': '../ai_build',
        'copies': [
          {'name': 'x'},
        ],
      }),
      [startsWith('bad-setting')],
    );
  });
}
