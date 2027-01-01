/// A Tom root built in a temporary folder for the model's tests: never the
/// live workspace.
///
/// ```text
/// <root>/                      .tom/tom_root.yaml, .tom/fleet.yaml, repos.yaml
///   _ai/                       kind ai: quests/q1 (record, todos, a DocSpecs
///                              document), quest_repos/q2.quest.yaml
///   tools/                     kind code, with a run worktree
///                              .worktrees/run1 and a release worktree
///                              beside it (tools@release-1.2.0)
///   stray/                     a clone no repos.yaml lists
///   wa/                        kind workspace: its own repos.yaml,
///                              buildkit_master.yaml, a symlink _ai -> ../_ai
///     pkg/one/                 kind code: a Dart package, project_id ONE
///     pkg/two/                 a Dart package, project_id `bad-id`
///     pkg/skipped/             under buildkit_skip.yaml
///     scratch/                 unmanaged clone
///   wc/                        kind workspace, not cloned: wc/below is out
///   gone/                      kind code, listed but not cloned
///   other/                     kind code, hosts: [elsewhere], not cloned
/// ```
library;

import 'dart:io';

import 'package:path/path.dart' as p;

const _u = 'git@example.org:o';

const rootReposFile =
    '''
version: 2
root: {url: "$_u/root.git", branch: main}
repos:
  - {path: _ai, url: "$_u/ai.git", kind: ai, branch: main}
  - {path: tools, url: "$_u/tools.git", kind: code, branch: main, description: "The tools."}
  - {path: wa, url: "$_u/wa.git", kind: workspace, branch: main, description: "Workspace a."}
  - {path: wc, url: "$_u/wc.git", kind: workspace, branch: main}
  - {path: wc/below, url: "$_u/below.git", kind: code, branch: main}
  - {path: gone, url: "$_u/gone.git", kind: code, branch: main}
  - {path: other, url: "$_u/other.git", kind: code, branch: main, hosts: [elsewhere]}
''';

const waReposFile =
    '''
version: 2
workspace: {description: "Workspace a."}
repos:
  - {path: pkg/one, url: "$_u/one.git", kind: code, branch: dev}
unmanaged:
  - {path: scratch, notes: "a tool's own clone"}
''';

/// The fixture tree; [root] is its absolute, symlink-free path.
class ModelFixture {
  ModelFixture._(this._tmp, this.root);

  final Directory _tmp;
  final String root;

  /// Builds the tree. [rootRepos] replaces the root's `repos.yaml`.
  static ModelFixture create({String rootRepos = rootReposFile}) {
    final tmp = Directory.systemTemp.createTempSync('aibb_model_');
    final root = p.join(tmp.resolveSymbolicLinksSync(), 'root');
    final f = ModelFixture._(tmp, root);
    f._build(rootRepos);
    return f;
  }

  void delete() => _tmp.deleteSync(recursive: true);

  /// The absolute path of root-relative [rel].
  String abs(String rel) => p.joinAll([root, ...rel.split('/')]);

  void write(String rel, String text) => File(abs(rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void gitInit(String rel) {
    final dir = abs(rel);
    Directory(dir).createSync(recursive: true);
    final r = Process.runSync('git', ['init', '-q', dir]);
    if (r.exitCode != 0) throw StateError('git init $rel: ${r.stderr}');
  }

  /// A worktree's `.git` file (no real worktree needed for the walk).
  void gitFile(String rel) => write('$rel/.git', 'gitdir: /nowhere\n');

  void _build(String rootRepos) {
    for (final rel in ['', '_ai', 'tools', 'stray', 'wa', 'wa/pkg/one']) {
      gitInit(rel);
    }
    gitInit('wa/scratch');
    gitFile('tools/.worktrees/run1');
    gitFile('tools@release-1.2.0');
    write('.tom/tom_root.yaml', 'version: 1\ndefaults:\n  ai: _ai\n');
    write('.tom/fleet.yaml', _fleet);
    write('repos.yaml', rootRepos);
    write('wa/repos.yaml', waReposFile);
    write(
      'wa/buildkit_master.yaml',
      '# yaml-language-server: \$schema=../.tom/json-schema/buildkit/'
          'buildkit_master.schema.json\nnavigation:\n  exclude: [pkg/two]\n',
    );
    write('wa/pkg/one/pubspec.yaml', 'name: one_pkg\nversion: 1.0.0\n');
    write('wa/pkg/one/lib/one.dart', '');
    write(
      'wa/pkg/one/buildkit.yaml',
      '# yaml-language-server: \$schema=x.json\nproject_id: ONE\n'
          'natures: [tom-framework]\nfuture_key: kept\n',
    );
    write('wa/pkg/two/pubspec.yaml', 'name: two_pkg\n');
    write('wa/pkg/two/buildkit.yaml', 'project_id: bad-id\n');
    write('wa/pkg/skipped/pubspec.yaml', 'name: skipped_pkg\n');
    write('wa/pkg/skipped/buildkit_skip.yaml', '');
    write('wa/docs/guide.md', '# Guide\n');
    write('wa/hidden/tom_skip.yaml', '');
    write('wa/hidden/secret.md', '# not walked\n');
    write('wa/scratch/notes.md', '# unmanaged\n');
    // A relative target in the platform's form: Windows keeps `/` in a
    // symlink's target and does not resolve it (the hosts' `_ai` mounts are
    // native symlinks with `\` targets).
    Link(abs('wa/_ai')).createSync(p.join('..', '_ai'));
    _buildAi();
  }

  void _buildAi() {
    write(
      '_ai/quests/q1/quest.yaml',
      'type: folder\nkey: QA\nrepositories: [tools]\n'
          'products:\n  - {id: prod, name: Prod, folder: tools, '
          'projects: [ONE]}\n',
    );
    write(
      '_ai/quests/q1/todos.q1.todo.yaml',
      'todos:\n  - id: t1_aaaa-first\n    title: First\n    status: '
          'not-started\n',
    );
    write('_ai/quests/q1/broken.todo.yaml', '- not a mapping\n');
    write(
      '_ai/quests/q1/spec.docspecs.md',
      '<!-- docspec: idea-blueprint/1.0 -->\n# Spec\n',
    );
    write('_ai/quests/q1/plain.md', '# Plain\n');
    write('_ai/quests/bad/quest.yaml', 'type: [unclosed\n');
    write(
      '_ai/quest_repos/q2.quest.yaml',
      'type: repo\nurl: "$_u/q2.git"\nkey: QB\n',
    );
  }
}

const _fleet = '''
version: 1
driver: h1
private_names: [secret-host]
hosts:
  - {id: h1, hostnames: ["h1*"], ssh: me@10.0.0.1, root: /r, shell: bash, ai: true, build: true, platform: darwin-arm64}
  - {id: h2, hostnames: ["h2*"], root: /s, platform: linux-x64}
''';
