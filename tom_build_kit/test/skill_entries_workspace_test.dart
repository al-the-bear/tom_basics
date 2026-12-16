// BK-SKE: the entries the `:skill-*` commands walk (skillEntries) on a
// repos.yaml version 2 tree: a workspace is walked like code, an absent one
// not at all. The tree is built in the system temp folder, never the live
// workspace.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/skill/skill_common.dart';

void main() {
  late Directory tmp;
  late String root;

  void gitInit(String rel) {
    final dir = rel.isEmpty ? root : p.join(root, rel);
    Directory(dir).createSync(recursive: true);
    final r = Process.runSync('git', ['init', '-q', dir]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_ske_');
    root = p.join(tmp.path, 'root');
    gitInit('');
    gitInit('wa');
    File(p.join(root, 'repos.yaml')).writeAsStringSync('''
version: 2
root: {url: git@example.org:o/root.git, branch: main}
repos:
  - {path: tools, url: git@example.org:o/tools.git, kind: code, branch: main}
  - {path: wa, url: git@example.org:o/wa.git, kind: workspace, branch: main}
  - {path: wc, url: git@example.org:o/wc.git, kind: workspace, branch: main}
  - {path: bin, url: git@example.org:o/bin.git, kind: binaries, branch: main}
''');
    File(p.join(root, 'wa', 'repos.yaml')).writeAsStringSync('''
version: 2
workspace: {description: "workspace a"}
repos:
  - {path: one, url: git@example.org:o/one.git, kind: code, branch: main}
  - {path: f, url: git@example.org:o/f.git, kind: fork, branch: tom/1}
''');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('BK-SKE-1: code takes the workspaces, an absent workspace is never '
      'walked, the order is repos.py\'s [2026-12-16]', () {
    final set = RepoSet.load(root: root, host: 'h1');
    final code = skillEntries(set, kinds: {'code', 'fork', 'upstream'});
    expect(
      [for (final e in code) '${e.rel}:${e.kind}'],
      ['wa/f:fork', 'wa/one:code', 'tools:code', 'wa:workspace'],
    );
    expect(
      [for (final e in skillEntries(set)) e.rel],
      ['wa/f', 'wa/one', 'bin', 'tools', 'wa'],
      reason: 'every kind, still without the absent wc',
    );
    expect(
      [
        for (final e in skillEntries(set, kinds: {'binaries'})) e.rel,
      ],
      ['bin'],
    );
  });
}
