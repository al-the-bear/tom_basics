/// `buildkit :md-links` and `:md-relink` (the executors over tom_aibuild_base's
/// `markdown_links.dart`): the listing with its verdicts and `--dead` exit
/// code, the JSON form, a relink written and a dry run, and the usage errors
/// (tom_specs checksplit9).
///
/// Test IDs: BLDKIT-MDL-1..5.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/executors/md_links_executor.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_mdlinks_');
    root = tmp.resolveSymbolicLinksSync();
    File(p.join(root, 'docs', 'b.md'))
      ..createSync(recursive: true)
      ..writeAsStringSync('# B\n\n## Part\n');
    File(p.join(root, 'step', 'a.md'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '[b](b.md) [part](../docs/b.md#part) [no](../docs/b.md#nope)\n',
      );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('BLDKIT-MDL-1: the links are listed with their verdicts; --dead lists '
      'only the dead ones and fails [2026-12-31]', () async {
    final out = StringBuffer();
    final all = await MdLinksExecutor(
      out: out,
    ).executeWithoutTraversal(CliArgs(positionalArgs: [p.join(root, 'step')]));
    expect(all.success, isTrue);
    expect(
      '$out',
      contains('DEAD  ${p.join(root, 'step', 'a.md')}:1  b.md  (noFile)'),
    );
    expect(
      '$out',
      contains('OK    ${p.join(root, 'step', 'a.md')}:1  ../docs/b.md#part'),
    );
    expect('$out', contains('(noAnchor)'));
    expect('$out', contains('md-links: 3 link(s), 2 dead'));

    final dead = StringBuffer();
    final result = await MdLinksExecutor(out: dead).executeWithoutTraversal(
      CliArgs(
        positionalArgs: [p.join(root, 'step')],
        extraOptions: const {'dead': true},
      ),
    );
    expect(result.success, isFalse);
    expect(result.exitCode, 1);
    expect('$dead', isNot(contains('OK ')));
  });

  test('BLDKIT-MDL-2: --json prints the links [2026-12-31]', () async {
    final out = StringBuffer();
    await MdLinksExecutor(out: out).executeWithoutTraversal(
      CliArgs(
        positionalArgs: [p.join(root, 'step', 'a.md')],
        extraOptions: const {'json': true},
      ),
    );
    final links = (jsonDecode('$out') as Map)['links'] as List;
    expect(
      [for (final l in links) (l as Map)['dead']],
      ['noFile', null, 'noAnchor'],
    );
  });

  test('BLDKIT-MDL-3: --map rewrites the links; --dry-run writes nothing '
      '[2026-12-31]', () async {
    final a = File(p.join(root, 'step', 'a.md'));
    final before = a.readAsStringSync();
    final map = {
      'map': ['b.md=${p.join(root, 'docs', 'b.md')}'],
    };
    final dry = StringBuffer();
    await MdRelinkExecutor(out: dry).executeWithoutTraversal(
      CliArgs(
        positionalArgs: [p.join(root, 'step')],
        extraOptions: {...map, 'dry-run': true},
      ),
    );
    expect('$dry', contains('would move  1 link(s)'));
    expect(a.readAsStringSync(), before);

    final out = StringBuffer();
    final result = await MdRelinkExecutor(out: out).executeWithoutTraversal(
      CliArgs(positionalArgs: [p.join(root, 'step')], extraOptions: map),
    );
    expect(result.success, isTrue);
    expect(
      a.readAsStringSync(),
      '[b](../docs/b.md) [part](../docs/b.md#part) [no](../docs/b.md#nope)\n',
    );
    expect('$out', contains('md-relink: 1 link(s) in 1 file(s)'));
  });

  test('BLDKIT-MDL-4: a mapping that is no <name>=<location>, no mapping or '
      'no path is a usage error [2026-12-31]', () async {
    for (final args in [
      CliArgs(
        positionalArgs: [p.join(root, 'step')],
        extraOptions: const {
          'map': ['b.md'],
        },
      ),
      CliArgs(positionalArgs: [p.join(root, 'step')]),
      const CliArgs(
        extraOptions: {
          'map': ['b.md=x.md'],
        },
      ),
    ]) {
      final result = await MdRelinkExecutor(out: StringBuffer())
          .executeWithoutTraversal(args);
      expect(result.exitCode, 2);
    }
  });

  test('BLDKIT-MDL-5: a path that does not exist is a usage error, not an '
      'empty listing [2026-12-31]', () async {
    final result = await MdLinksExecutor(out: StringBuffer())
        .executeWithoutTraversal(
          CliArgs(positionalArgs: [p.join(root, 'absent')]),
        );
    expect(result.exitCode, 2);
  });
}
