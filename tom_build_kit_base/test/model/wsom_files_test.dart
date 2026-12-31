/// The workspace model's WSOM files read into the generated `tom_aiom_dart`
/// classes, on the fixture tree (fixture.dart): `.tom/tom_root.yaml`, every
/// `repos.yaml`, the AI workspaces, and the `_ai` folder resolved through a
/// link once.
///
/// Test IDs: AIBBAS-WSF-1..7.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import 'fixture.dart';

void main() {
  late ModelFixture f;

  Future<WorkspaceModel> discover(String rel) =>
      WorkspaceModel.discover(f.abs(rel), host: 'h1');

  setUp(() => f = ModelFixture.create());
  tearDown(() => f.delete());

  test('AIBBAS-WSF-1: .tom/tom_root.yaml is read into a TomRootFile; the '
      'root\'s defaults come from it', () async {
    final m = await discover('wa');
    final read = m.tomRootRecord;
    expect(read.problems, isEmpty);
    expect(read.record!.version, 1);
    expect(read.record!.defaults!.ai, '_ai');
    expect(m.root.defaults, {'ai': '_ai'});
    expect(m.root.aiFolder, '_ai');
  });

  test('AIBBAS-WSF-2: every repos.yaml is read into a ReposFile, by its '
      'folder: the root\'s and each present workspace\'s own', () async {
    final m = await discover('wa');
    expect(m.reposFiles.keys, unorderedEquals(['', 'wa']));
    final root = m.reposFiles['']!;
    expect(root.problems, isEmpty);
    expect(root.record!.root!.branch, 'main');
    expect(
      [for (final e in root.record!.repos) e.path],
      ['_ai', 'tools', 'wa', 'wc', 'wc/below', 'gone', 'other'],
    );
    final wa = m.reposFiles['wa']!.record!;
    expect(wa.workspace!.description, 'Workspace a.');
    expect([for (final e in wa.repos) e.path], ['pkg/one']);
    expect([for (final u in wa.unmanaged!) u.path], ['scratch']);
    expect(m.wsomProblems, isEmpty);
  });

  test('AIBBAS-WSF-3: the AI workspaces are read into AiWorkspace records, '
      'by name; none without the folder', () async {
    var m = await discover('wa');
    expect(m.aiWorkspaces, isEmpty);
    f.write('_ai/workspaces/tom_agent_container.yaml', 'quests: [q1, q2]\n');
    f.write('_ai/workspaces/other.yaml', 'quests: []\n');
    f.write('_ai/workspaces/notes.md', '# not a workspace\n');
    m = await discover('wa');
    expect(m.aiWorkspaces.keys, ['other', 'tom_agent_container']);
    expect(m.aiWorkspaces['tom_agent_container']!.record!.quests, ['q1', 'q2']);
    expect(m.wsomProblems, isEmpty);
  });

  test('AIBBAS-WSF-4: the _ai folder is resolved through a link once: a model '
      'discovered inside the workspace names the real clone', () async {
    final m = await discover('wa');
    final real = Directory(f.abs('_ai')).resolveSymbolicLinksSync();
    expect(m.aiFolder, real);
    expect(identical(m.aiFolder, m.aiFolder), isTrue);
    // A root whose _ai is itself a symlink onto another clone.
    final other = Directory.systemTemp.createTempSync('aibb_wsf_ai_');
    addTearDown(() => other.deleteSync(recursive: true));
    Directory(f.abs('_ai')).deleteSync(recursive: true);
    Link(f.abs('_ai')).createSync(other.path);
    final linked = await discover('wa');
    expect(linked.aiFolder, other.resolveSymbolicLinksSync());
    expect(
      p.equals(linked.paths.join(linked.root.aiFolder), f.abs('_ai')),
      isTrue,
    );
  });

  test('AIBBAS-WSF-5: a WSOM file the generated reader refuses is a '
      'wsomInvalid problem, not part of the discovery problems; the root\'s '
      'defaults still read', () async {
    f.write(
      '.tom/tom_root.yaml',
      'version: 1\ndefaults:\n  ai: _ai\nfuture_key: x\n',
    );
    f.write('_ai/workspaces/broken.yaml', 'quests: notalist\n');
    final m = await discover('wa');
    expect(m.tomRootRecord.record, isNull);
    expect(m.root.defaults, {'ai': '_ai'});
    expect(
      [for (final x in m.wsomProblems) '${x.code.name} ${x.path}'],
      [
        'wsomInvalid .tom/tom_root.yaml',
        'wsomInvalid _ai/workspaces/broken.yaml',
      ],
    );
    expect(m.wsomProblems.first.message, contains('unknownField'));
    expect(
      m.problems.where((x) => x.code == DiscoveryProblemCode.wsomInvalid),
      isEmpty,
    );
  });

  test('AIBBAS-WSF-6: a record that reads but breaks its definition\'s rules '
      'comes back with its problems', () async {
    f.write('.tom/tom_root.yaml', 'version: 0\n');
    final m = await discover('wa');
    expect(m.tomRootRecord.record!.version, 0);
    expect(m.tomRootRecord.problems.single.message, contains('/version'));
  });

  test('AIBBAS-WSF-7: the readers never throw: a missing file gives no record '
      'and no problem; no YAML and no mapping are problems', () {
    final dir = Directory.systemTemp.createTempSync('aibb_wsf_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final missing = readTomRootFile(p.join(dir.path, 'none.yaml'));
    expect(
      [missing.record, missing.problems, missing.exists],
      [null, isEmpty, false],
    );
    File(p.join(dir.path, 'bad.yaml')).writeAsStringSync('a: [\n');
    expect(
      readReposFile(
        p.join(dir.path, 'bad.yaml'),
        problemPath: 'bad.yaml',
      ).problems.single.toString(),
      startsWith('wsomInvalid bad.yaml: no YAML'),
    );
    File(p.join(dir.path, 'list.yaml')).writeAsStringSync('- a\n');
    expect(
      readAiWorkspace(p.join(dir.path, 'list.yaml')).problems.single.message,
      'no YAML mapping',
    );
    File(p.join(dir.path, 'empty.yaml')).writeAsStringSync('');
    final empty = readTomRootFile(p.join(dir.path, 'empty.yaml'));
    expect(empty.record, isNotNull);
    expect(empty.problems, isEmpty);
  });
}
