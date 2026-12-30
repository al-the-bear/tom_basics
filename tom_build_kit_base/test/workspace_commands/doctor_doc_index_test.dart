/// `:doctor` (the pub cache and the package configs; ported from
/// `_bin/check_pub_cache.sh` and `_bin/test_check_package_configs.py`) and
/// `:doc-index` (the package section of `_doc/README.md`; what
/// `_bin/doc_package_index.py` did).
///
/// Test IDs: BK-DRC-1..8, BK-DIX-1..5.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/doc_index.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/doctor.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('bk_drc_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(tmp.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  group('package roots', () {
    test('BK-DRC-1: a POSIX file URI, percent escapes decoded '
        '[2026-12-27]', () {
      expect(
        packageRootPath('/x', 'file:///home/a/pub/args-2.7.0/', windows: false),
        '/home/a/pub/args-2.7.0/',
      );
      expect(
        packageRootPath('/x', 'file:///home/a%20b/pkg/', windows: false),
        '/home/a b/pkg/',
      );
    });

    test('BK-DRC-2: a relative URI resolves against the config folder '
        '[2026-12-27]', () {
      expect(packageRootPath('/r/p/.dart_tool', '../', windows: false), '/r/p');
    });

    test('BK-DRC-3: a Windows drive URI has no leading slash (the defect '
        'found on legiondary01) [2026-12-27]', () {
      expect(
        packageRootPath(
          r'C:\x',
          'file:///C:/Users/alexi/Pub/Cache/args-2.7.0/',
          windows: true,
        ),
        startsWith(r'C:\Users\alexi\Pub\Cache\args-2.7.0'),
      );
    });
  });

  group('package configs', () {
    test('BK-DRC-4: a root that is gone, one without a pubspec, and an '
        'unreadable config are reported [2026-12-27]', () {
      write('pkgs/ok/pubspec.yaml', 'name: ok\n');
      Directory(p.join(tmp.path, 'pkgs', 'empty')).createSync(recursive: true);
      write(
        'proj/.dart_tool/package_config.json',
        '{"configVersion": 2, "packages": ['
            '{"name": "ok", "rootUri": "../../pkgs/ok/"}, '
            '{"name": "empty", "rootUri": "../../pkgs/empty/"}, '
            '{"name": "gone", "rootUri": "../../pkgs/gone/"}]}',
      );
      final found = packageConfigProblems(
        p.join(tmp.path, 'proj', '.dart_tool', 'package_config.json'),
      );
      expect(
        [for (final f in found) '${f.name}: ${f.reason}'],
        ['empty: no pubspec.yaml — delete it, then pub get', 'gone: gone'],
      );
      write('bad/.dart_tool/package_config.json', '{not json');
      expect(
        packageConfigProblems(
          p.join(tmp.path, 'bad', '.dart_tool', 'package_config.json'),
        ).single.reason,
        startsWith('unreadable config'),
      );
    });

    test('BK-DRC-5: the walk skips .git, node_modules, build, and _ai and '
        'ztmp at its root [2026-12-27]', () {
      for (final d in ['a', 'b/c', 'node_modules/x', '_ai', 'ztmp', 'build']) {
        write('$d/.dart_tool/package_config.json', '{}');
      }
      write('deep/_ai/.dart_tool/package_config.json', '{}');
      expect(
        [
          for (final c in packageConfigs(tmp.path))
            p.relative(p.dirname(p.dirname(c)), from: tmp.path),
        ],
        ['a', 'b/c', 'deep/_ai'],
      );
    });
  });

  group('the pub cache', () {
    test('BK-DRC-6: an empty package folder and one without a pubspec are '
        'damage; a hidden folder is no package; _temp leftovers are counted '
        '[2026-12-27]', () {
      write('cache/hosted/pub.dev/ok-1.0.0/pubspec.yaml', 'name: ok\n');
      Directory(p.join(tmp.path, 'cache', 'hosted', 'pub.dev', 'empty-1.0.0'))
          .createSync(recursive: true);
      write('cache/hosted/pub.dev/nospec-1.0.0/lib/a.dart', '');
      write('cache/hosted/pub.dev/.cache/x', '');
      write('cache/_temp/dir1/x', '');
      final r = checkPubCache(p.join(tmp.path, 'cache'))!;
      expect(r.total, 3);
      expect(
        [for (final f in r.damaged) '${f.name} — ${f.reason}'],
        ['empty-1.0.0 — directory is empty', 'nospec-1.0.0 — no pubspec.yaml'],
      );
      expect(r.temps, 1);
      expect(checkPubCache(p.join(tmp.path, 'none')), isNull);
    });

    test('BK-DRC-7: the cache is PUB_CACHE, else under HOME [2026-12-27]', () {
      expect(pubCacheFolder({'PUB_CACHE': '/c'}), '/c');
      if (!Platform.isWindows) {
        expect(pubCacheFolder({'HOME': '/h'}), '/h/.pub-cache');
      }
    });

    test('BK-DRC-8: the command reports both views and fails on damage; '
        'healthy passes [2026-12-27]', () async {
      write('cache/hosted/pub.dev/ok-1.0.0/pubspec.yaml', 'name: ok\n');
      write('ws/buildkit_master.yaml', '');
      final out = StringBuffer();
      final healthy = await DoctorExecutor(
        out: out,
        environment: {'PUB_CACHE': p.join(tmp.path, 'cache')},
      ).executeWithoutTraversal(CliArgs(root: p.join(tmp.path, 'ws')));
      expect(healthy.success, isTrue, reason: '$out');
      expect('$out', contains('doctor: healthy'));
      write(
        'ws/p/.dart_tool/package_config.json',
        '{"packages": [{"name": "gone", "rootUri": "../../gone/"}]}',
      );
      final broken = await DoctorExecutor(
        out: out,
        environment: {'PUB_CACHE': p.join(tmp.path, 'cache')},
      ).executeWithoutTraversal(CliArgs(root: p.join(tmp.path, 'ws')));
      expect(broken.exitCode, 1);
      expect('$out', contains('gone: '));
      final noCache =
          await DoctorExecutor(
            out: StringBuffer(),
            environment: {'PUB_CACHE': p.join(tmp.path, 'nothing')},
          ).executeWithoutTraversal(
            CliArgs(
              root: p.join(tmp.path, 'ws'),
              extraOptions: {'path': 'none'},
            ),
          );
      expect(noCache.exitCode, 2);
    });
  });

  group(':doc-index', () {
    List<DocIndexPackage> listed(List<String> paths) => docIndexPackages(
      tmp.path,
      paths,
      tracksFiles: (folder) => File(p.join(folder, 'tracked')).existsSync(),
    );

    test('BK-DIX-1: the packages under tom_ai/, samples, fixtures and test '
        'packages left out, sorted by group and name [2026-12-27]', () {
      for (final path in [
        'tom_ai/basics/b_pkg',
        'tom_ai/basics/a_pkg',
        'tom_ai/core/c',
        'tom_ai/core/c/example',
        'tom_ai/core/fixtures/f',
        'tom_ai/core/c_samples',
        'tom_ai/d4rt/d_test',
        'other/x',
      ]) {
        write('$path/pubspec.yaml', 'name: ${p.basename(path)}\n');
      }
      write('tom_ai/core/named/pubspec.yaml', 'name: named_example\n');
      expect(
        [
          for (final pkg in listed([
            'tom_ai/basics/b_pkg',
            'tom_ai/basics/a_pkg',
            'tom_ai/core/c',
            'tom_ai/core/c/example',
            'tom_ai/core/fixtures/f',
            'tom_ai/core/c_samples',
            'tom_ai/d4rt/d_test',
            'tom_ai/core/named',
            'tom_ai/core/no_pubspec',
            'other/x',
          ]))
            '${pkg.group}/${pkg.name}',
        ],
        ['basics/a_pkg', 'basics/b_pkg', 'core/c'],
      );
    });

    test('BK-DIX-2: README, doc/ (only when git tracks a file in it) and '
        'published [2026-12-27]', () {
      write('tom_ai/g/a/pubspec.yaml', 'name: a\npublish_to: none\n');
      write('tom_ai/g/a/README.md', '');
      write('tom_ai/g/a/doc/guide.md', '');
      write('tom_ai/g/b/pubspec.yaml', 'name: b\n');
      write('tom_ai/g/b/doc/tracked', '');
      final pkgs = listed(['tom_ai/g/a', 'tom_ai/g/b']);
      expect(
        [pkgs[0].readme, pkgs[0].doc, pkgs[0].published],
        [true, false, false],
      );
      expect(
        [pkgs[1].readme, pkgs[1].doc, pkgs[1].published],
        [false, true, true],
      );
    });

    test('BK-DIX-3: the section: one table per group, the group title '
        'linking its README when there is one [2026-12-27]', () {
      write('tom_ai/basics/README.md', '');
      final section = docIndexSection(tmp.path, const [
        DocIndexPackage(
          group: 'basics',
          name: 'a',
          path: 'tom_ai/basics/a',
          readme: true,
          doc: false,
          published: true,
        ),
        DocIndexPackage(
          group: 'core',
          name: 'c',
          path: 'tom_ai/core/c',
          readme: false,
          doc: true,
          published: false,
        ),
      ]);
      expect(section, startsWith(docIndexStart));
      expect(section, endsWith(docIndexEnd));
      expect(section, contains('2 Dart and Flutter packages, 1 of them'));
      expect(section, contains('### [`basics/`](../tom_ai/basics/README.md)'));
      expect(section, contains('### `core/`'));
      expect(
        section,
        contains('| `a` | [README](../tom_ai/basics/a/README.md) | — | yes |'),
      );
      expect(
        section,
        contains('| `c` | — | [doc/](../tom_ai/core/c/doc/) | no |'),
      );
    });

    test('BK-DIX-4: only the section between the markers is replaced; no '
        'markers, no replacement [2026-12-27]', () {
      const text =
          'Head\n$docIndexStart\nold\n$docIndexEnd\nTail written by hand\n';
      expect(
        replaceDocIndexSection(text, '$docIndexStart\nnew\n$docIndexEnd'),
        'Head\n$docIndexStart\nnew\n$docIndexEnd\nTail written by hand\n',
      );
      expect(replaceDocIndexSection('no markers', 'x'), isNull);
    });

    test('BK-DIX-5: without markers the command does not measure; with them '
        '--check says stale, a run writes, --check then passes '
        '[2026-12-27]', () async {
      write('ws/buildkit_master.yaml', '');
      write('ws/_doc/README.md', '# Docs\n');
      final root = p.join(tmp.path, 'ws');
      final out = StringBuffer();
      expect(
        (await DocIndexExecutor(out: out)
                .executeWithoutTraversal(CliArgs(root: root)))
            .exitCode,
        2,
      );
      write('ws/_doc/README.md', '# Docs\n\n$docIndexStart\n$docIndexEnd\n');
      write('ws/tom_ai/g/a/pubspec.yaml', 'name: a\nversion: 1.0.0\n');
      final stale = await DocIndexExecutor(out: out).executeWithoutTraversal(
        CliArgs(root: root, extraOptions: {'check': true}),
      );
      expect(stale.exitCode, 1, reason: '$out');
      expect(
        (await DocIndexExecutor(out: out)
                .executeWithoutTraversal(CliArgs(root: root)))
            .success,
        isTrue,
      );
      expect(
        File(p.join(root, '_doc', 'README.md')).readAsStringSync(),
        contains('| `a` |'),
      );
      final current = await DocIndexExecutor(out: out).executeWithoutTraversal(
        CliArgs(root: root, extraOptions: {'check': true}),
      );
      expect(current.success, isTrue, reason: '$out');
    });
  });
}
