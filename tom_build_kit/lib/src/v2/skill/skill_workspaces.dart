/// `buildkit :skill-workspaces` (build_tom 04_wst1): the workspaces of a Tom
/// root (repos.yaml version 2) listed, registered, removed and resolved, as
/// the skill tom_workspaces does (the port of
/// `.claude/skills/_lib/tom_workspaces.py`; the skill keeps `--add`, which
/// clones with the skills' library).
///
/// A workspace is an entry of `kind: workspace`: a folder with its own
/// repos.yaml. The view is composed (tom_build_base `ReposManifest.read`): a
/// workspace that is not cloned is listed `absent` and nothing below it is
/// known. Started by a person only; never by a hook or a schedule.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../wssetup/wssetup.dart' show blockWritten;
import 'skill_repos.dart' show skillForHost;

/// A refusal of `:skill-workspaces`: its message, its exit code.
class SkillWorkspacesRefused implements Exception {
  const SkillWorkspacesRefused(this.message, [this.exitCode = 1]);
  final String message;
  final int exitCode;
  @override
  String toString() => message;
}

/// The git operations whose files show one in progress.
const _operations = [
  'MERGE_HEAD',
  'CHERRY_PICK_HEAD',
  'REVERT_HEAD',
  'BISECT_LOG',
  'rebase-merge',
  'rebase-apply',
];

({int code, String out}) _git(String path, List<String> args) {
  try {
    final r = Process.runSync('git', ['-C', path, ...args]);
    return (code: r.exitCode, out: '${r.stdout}'.trim());
  } on ProcessException catch (e) {
    return (code: 1, out: e.message);
  }
}

bool _isRepo(String path) =>
    FileSystemEntity.typeSync(p.join(path, '.git')) !=
    FileSystemEntityType.notFound;

/// The workspaces of one root.
class SkillWorkspaces {
  SkillWorkspaces(this.root, {StringSink? out, StringSink? err})
    : out = out ?? stdout,
      err = err ?? stderr;

  final String root;
  final StringSink out;
  final StringSink err;

  String get _manifest => p.join(root, kReposManifestFile);

  /// The composed view; [SkillWorkspacesRefused] naming every problem.
  ReposManifest view() {
    try {
      return ReposManifest.read(_manifest, root: root);
    } on ReposManifestException catch (e) {
      throw SkillWorkspacesRefused(
        e.problems.map((q) => 'tom_workspaces: $q').join('\n'),
      );
    } on FileSystemException catch (e) {
      throw SkillWorkspacesRefused(
        'tom_workspaces: $_manifest cannot be read: ${e.message}',
      );
    }
  }

  static List<RepoEntry> _workspaces(ReposManifest v) => [
    for (final e in v.entries)
      if (e.kind == RepoKind.workspace) e,
  ];

  /// The workspace entry [name] names: its path, or its last segment when
  /// unique.
  RepoEntry resolve(ReposManifest v, String name) {
    var n = name.trim();
    while (n.endsWith('/')) {
      n = n.substring(0, n.length - 1);
    }
    final ws = _workspaces(v);
    for (final e in ws) {
      if (e.path == n) return e;
    }
    final byName = [
      for (final e in ws)
        if (e.path.split('/').last == n) e,
    ];
    if (byName.length == 1) return byName.single;
    if (byName.isNotEmpty) {
      throw SkillWorkspacesRefused(
        "tom_workspaces: '$n' names ${byName.length} workspaces: "
        '${byName.map((e) => e.path).join(', ')} - give the path',
      );
    }
    throw SkillWorkspacesRefused(
      "tom_workspaces: '$n' is no workspace entry of repos.yaml (known: "
      '${ws.isEmpty ? 'none' : ws.map((e) => e.path).join(', ')})',
    );
  }

  /// One workspace's state: present, its branch and the one checked out,
  /// clean, ahead / behind its origin branch, its repositories for [host].
  Map<String, Object?> state(ReposManifest v, RepoEntry e, {String host = ''}) {
    final full = p.join(root, p.joinAll(e.path.split('/')));
    final below = [
      for (final r in v.entries)
        if (r.path.startsWith('${e.path}/') &&
            r.present &&
            skillForHost(r, host))
          r,
    ];
    final row = <String, Object?>{
      'path': e.path,
      'name': e.path.split('/').last,
      'url': e.url,
      'branch': e.branch,
      'parent': e.workspace.isEmpty ? '.' : e.workspace,
      'present': e.present,
    };
    if (!e.present) return row;
    final head = _git(full, ['symbolic-ref', '-q', '--short', 'HEAD']);
    row['checkedOut'] = head.out.isEmpty ? null : head.out;
    row['clean'] = _git(full, ['status', '--porcelain']).out.isEmpty;
    final counts = _git(full, [
      'rev-list',
      '--left-right',
      '--count',
      'HEAD...refs/remotes/origin/${e.branch}',
    ]);
    if (counts.code == 0 && counts.out.isNotEmpty) {
      final parts = counts.out.split(RegExp(r'\s+'));
      row['ahead'] = int.parse(parts[0]);
      row['behind'] = int.parse(parts[1]);
    } else {
      row['ahead'] = null;
      row['behind'] = null;
    }
    row['repositories'] = below.length;
    row['repositoriesPresent'] = below
        .where((r) => _isRepo(p.join(root, p.joinAll(r.path.split('/')))))
        .length;
    return row;
  }

  /// The list (text, or JSON with [json]); answers the exit code.
  int list({bool json = false, String host = ''}) {
    final v = view();
    final ws = _workspaces(v)..sort((a, b) => a.path.compareTo(b.path));
    final rows = [for (final e in ws) state(v, e, host: host)];
    if (json) {
      out.writeln(
        const JsonEncoder.withIndent(
          '  ',
        ).convert({'root': root, 'workspaces': rows}),
      );
      return 0;
    }
    if (rows.isEmpty) {
      out.writeln('tom_workspaces: repos.yaml lists no workspace');
      return 0;
    }
    for (final r in rows) {
      final nest = r['parent'] != '.' ? '  ' : '';
      if (r['present'] != true) {
        out.writeln(
          '$nest${r['path']}  absent  (branch ${r['branch']}; tom_workspaces '
          '--add ${r['name']})',
        );
        continue;
      }
      final ahead = r['ahead'] as int?;
      final behind = r['behind'] as int?;
      final sync = ahead == null
          ? '?'
          : (ahead == 0 && behind == 0
                ? 'level'
                : 'ahead $ahead, behind $behind');
      final on = (r['checkedOut'] as String?) ?? 'a detached HEAD';
      final branch = on == r['branch']
          ? '${r['branch']}'
          : '${r['branch']} (on $on)';
      out.writeln(
        '$nest${r['path']}  present  branch $branch  '
        '${r['clean'] == true ? 'clean' : 'NOT clean'}  $sync  '
        '${r['repositoriesPresent']}/${r['repositories']} repositories present',
      );
    }
    return 0;
  }

  static final _url = RegExp(r'^(git@[^:]+:.+|https://.+)$');

  static bool _badPath(String path) =>
      path.isEmpty ||
      path.startsWith('/') ||
      path.contains(r'\') ||
      path.endsWith('/') ||
      path.split('/').any((s) => s.isEmpty || s == '.' || s == '..') ||
      RegExp(r'^[A-Za-z]:').hasMatch(path);

  /// [text] with [row] appended to its `repos:` section (one row per line).
  static String insertRow(String text, String row) {
    final lines = text.split('\n');
    final start = lines.indexWhere(
      (l) => RegExp(r'^repos:\s*(\[\]\s*)?(#.*)?$').hasMatch(l),
    );
    if (start < 0) {
      return '${text.replaceAll(RegExp(r'\n+$'), '')}\nrepos:\n$row\n';
    }
    if (RegExp(r'^repos:\s*\[\]').hasMatch(lines[start])) {
      lines[start] = 'repos:';
      lines.insert(start + 1, row);
      return lines.join('\n');
    }
    var end = start + 1;
    var last = start;
    while (end < lines.length &&
        (lines[end].trim().isEmpty ||
            lines[end].startsWith(' ') ||
            lines[end].startsWith('\t'))) {
      if (lines[end].trimLeft().startsWith('- ')) last = end;
      end++;
    }
    lines.insert(last + 1, row);
    return lines.join('\n');
  }

  /// Registers a new `kind: workspace` entry [path] in the parent repos.yaml
  /// (the root's, or the deepest present workspace's holding it), brings the
  /// parent's generated ignore block in step and commits both by path in the
  /// parent repository (not pushed). Answers the exit code.
  int register(
    String path,
    String url, {
    String? description,
    String branch = 'main',
    bool dryRun = false,
  }) {
    final v = view();
    var rel = p.isAbsolute(path)
        ? p.relative(p.normalize(path), from: root).replaceAll(r'\', '/')
        : path.trim().replaceAll(r'\', '/');
    while (rel.startsWith('/')) {
      rel = rel.substring(1);
    }
    while (rel.endsWith('/')) {
      rel = rel.substring(0, rel.length - 1);
    }
    if (_badPath(rel)) {
      err.writeln('tom_workspaces: $rel: not a relative path inside the root');
      return 2;
    }
    if (!_url.hasMatch(url)) {
      err.writeln('tom_workspaces: $url: not a git@ or https:// URL');
      return 2;
    }
    final listed = {
      for (final e in v.entries) e.path,
      for (final l in v.links) l.path,
      ...v.unmanaged,
    };
    if (listed.contains(rel)) {
      err.writeln('tom_workspaces: $rel is listed already');
      return 1;
    }
    final absent = [
      for (final e in _workspaces(v))
        if (!e.present && rel.startsWith('${e.path}/')) e.path,
    ];
    if (absent.isNotEmpty) {
      err.writeln(
        'tom_workspaces: $rel lies in ${absent.first}, which is not on this '
        'host - its repos.yaml cannot be written here (tom_workspaces --add '
        '${absent.first})',
      );
      return 1;
    }
    var parent = '';
    for (final e in _workspaces(v)) {
      if (e.present &&
          rel.startsWith('${e.path}/') &&
          e.path.length > parent.length) {
        parent = e.path;
      }
    }
    final prepo = parent.isEmpty
        ? root
        : p.join(root, p.joinAll(parent.split('/')));
    final pfile = File(p.join(prepo, kReposManifestFile));
    final inner = parent.isEmpty ? rel : rel.substring(parent.length + 1);
    if (parent.isNotEmpty && !pfile.existsSync()) {
      err.writeln(
        'tom_workspaces: $parent has no repos.yaml yet - create it first '
        '(version 2, `workspace:`)',
      );
      return 1;
    }
    final fields = [
      'path: $inner',
      'url: $url',
      'kind: workspace',
      'branch: $branch',
      if (description != null && description.isNotEmpty)
        'description: ${jsonEncode(description)}',
    ];
    final row = '  - {${fields.join(', ')}}';
    final text = pfile.readAsStringSync();
    final next = insertRow(text, row);
    try {
      ReposManifest.parse(next, workspaceFile: parent.isNotEmpty);
    } on ReposManifestException catch (e) {
      for (final q in e.problems) {
        err.writeln('tom_workspaces: ${pfile.path}: $q');
      }
      err.writeln('tom_workspaces: nothing written');
      return 1;
    }
    if (dryRun) {
      out.writeln(
        'tom_workspaces: dry run - would write into '
        '${parent.isEmpty ? '' : '$parent/'}repos.yaml:\n$row',
      );
      return 0;
    }
    pfile.writeAsStringSync(next);
    final ReposManifest v2;
    try {
      v2 = ReposManifest.read(_manifest, root: root);
    } on ReposManifestException catch (e) {
      pfile.writeAsStringSync(text);
      for (final q in e.problems) {
        err.writeln('tom_workspaces: $q');
      }
      err.writeln('tom_workspaces: nothing written');
      return 1;
    }
    final wanted = v2.ignoreBlocks()[parent] ?? const <String>[];
    final gi = File(p.join(prepo, '.gitignore'));
    final before = gi.existsSync() ? gi.readAsStringSync() : '';
    final after = blockWritten(before, wanted);
    final changedGi = after != before;
    if (changedGi) gi.writeAsStringSync(after);
    final paths = [kReposManifestFile, if (changedGi) '.gitignore'];
    final msg =
        'repos.yaml: register the workspace $inner (tom_workspaces --register)'
        '\n\nA kind: workspace entry, $url on $branch; it is cloned with '
        'tom_workspaces --add $rel.';
    var r = _git(prepo, ['add', '--', ...paths]);
    if (r.code == 0) {
      r = _git(prepo, ['commit', '-q', '--only', '-m', msg, '--', ...paths]);
    }
    if (r.code != 0) {
      err.writeln(
        'tom_workspaces: the files are written but the commit failed in '
        '${parent.isEmpty ? '.' : parent}: ${r.out}',
      );
      return 1;
    }
    final sha = _git(prepo, ['rev-parse', '--short', 'HEAD']).out;
    out.writeln(
      'tom_workspaces: registered $rel in '
      '${parent.isEmpty ? '' : '$parent/'}repos.yaml, committed $sha in '
      '${parent.isEmpty ? 'the root' : parent} (${paths.join(', ')}); not '
      'pushed. Clone it with: tom_workspaces --add $rel',
    );
    return 0;
  }

  /// Every repository at or below [folder] (a `.git` folder or file),
  /// symlinks not followed.
  static List<String> reposIn(String folder) {
    final found = <String>[];
    void walk(String dir) {
      if (FileSystemEntity.typeSync(p.join(dir, '.git'), followLinks: false) !=
          FileSystemEntityType.notFound) {
        found.add(dir);
      }
      final List<FileSystemEntity> children;
      try {
        children = Directory(dir).listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final c in children) {
        if (c is Directory && p.basename(c.path) != '.git') walk(c.path);
      }
    }

    walk(folder);
    return found;
  }

  /// What keeps [repo] from being deleted: uncommitted or untracked work,
  /// commits on no remote, stashes, an operation in progress.
  static List<String> problemsOf(String repo) {
    final out = <String>[];
    final status = _git(repo, [
      'status',
      '--porcelain',
      '--untracked-files=all',
    ]);
    if (status.code != 0) {
      return ['git status failed - not a readable repository'];
    }
    final lines = status.out.isEmpty ? <String>[] : status.out.split('\n');
    final changed = [
      for (final l in lines)
        if (!l.startsWith('??')) l,
    ];
    final untracked = [
      for (final l in lines)
        if (l.startsWith('??')) l,
    ];
    String some(List<String> l) =>
        l.take(5).map((x) => x.substring(3)).join(', ') +
        (l.length > 5 ? ' ...' : '');
    if (changed.isNotEmpty) {
      out.add('${changed.length} uncommitted change(s): ${some(changed)}');
    }
    if (untracked.isNotEmpty) {
      out.add(
        '${untracked.length} untracked file(s) outside its ignores: '
        '${some(untracked)}',
      );
    }
    final unpushed = _git(repo, [
      'log',
      '--oneline',
      '--branches',
      'HEAD',
      '--not',
      '--remotes',
    ]).out;
    if (unpushed.isNotEmpty) {
      final n = unpushed.split('\n');
      out.add(
        '${n.length} commit(s) on no remote (unpushed): ${n.first}'
        '${n.length > 1 ? ' ...' : ''}',
      );
    }
    final stashes = _git(repo, ['stash', 'list']).out;
    if (stashes.isNotEmpty) {
      out.add(
        '${stashes.split('\n').length} stash(es) - /tom_stash_triage reads them',
      );
    }
    final gitdir = _git(repo, ['rev-parse', '--absolute-git-dir']).out;
    final ops = [
      for (final o in _operations)
        if (gitdir.isNotEmpty &&
            FileSystemEntity.typeSync(p.join(gitdir, o)) !=
                FileSystemEntityType.notFound)
          o,
    ];
    if (ops.isNotEmpty) {
      out.add('an operation in progress (${ops.join(', ')})');
    }
    return out;
  }

  /// Deletes the workspace [name]'s folder from this machine when every
  /// repository in it is clean, pushed, without stashes or an operation in
  /// progress; only the workspace's name typed (or [yesDelete]) deletes it.
  /// Answers the exit code.
  int remove(
    String name, {
    String? yesDelete,
    bool dryRun = false,
    String? Function()? readLine,
    bool? interactive,
  }) {
    final v = view();
    final e = resolve(v, name);
    final wname = e.path.split('/').last;
    final folder = p.normalize(p.join(root, p.joinAll(e.path.split('/'))));
    if (!e.present) {
      out.writeln(
        'tom_workspaces: ${e.path} is not on this host - nothing to remove',
      );
      return 0;
    }
    final cwd = p.normalize(Directory.current.path);
    if (cwd == folder || p.isWithin(folder, cwd)) {
      err.writeln(
        'tom_workspaces: the current folder $cwd lies in $folder - run it from '
        'outside the workspace',
      );
      return 1;
    }
    final found = reposIn(folder);
    final refused = <String>[
      for (final r in found)
        for (final q in problemsOf(r))
          '${p.relative(r, from: root).replaceAll(r'\', '/')}: $q',
    ];
    if (refused.isNotEmpty) {
      err.writeln(
        'tom_workspaces --remove ${e.path}: REFUSED - nothing was deleted:',
      );
      for (final q in refused) {
        err.writeln('  $q');
      }
      err.writeln(
        '  Commit and push (tom_local_push), or decide the work '
        '(tom_dirty_work), then run it again.',
      );
      return 1;
    }
    final clones = [
      for (final r in found) p.relative(r, from: folder).replaceAll(r'\', '/'),
    ];
    out.writeln(
      'This DELETES the folder $folder and every repository in it '
      '(${found.length} clones: ${clones.join(', ')}) from this machine. '
      'Everything is pushed; it can be cloned again with tom_workspaces --add '
      '$wname. Type the workspace name to delete it, anything else cancels.',
    );
    if (dryRun) {
      out.writeln(
        'tom_workspaces: dry run - every check passed; nothing was deleted',
      );
      return 0;
    }
    final canType =
        interactive ??
        (stdin.hasTerminal ||
            Platform.environment['TOM_WORKSPACES_PROMPT_STDIN'] == '1');
    String typed;
    if (yesDelete != null) {
      typed = yesDelete;
    } else if (canType) {
      out.write('Workspace name ($wname): ');
      typed = ((readLine ?? stdin.readLineSync)() ?? '').trim();
    } else {
      err.writeln(
        'tom_workspaces: no terminal to type the name into - refused; repeat '
        'the name with --yes-delete $wname to delete without one',
      );
      return 1;
    }
    if (typed != wname) {
      out.writeln(
        "tom_workspaces: '$typed' is not '$wname' - cancelled, nothing was "
        'deleted',
      );
      return 1;
    }
    Directory(folder).deleteSync(recursive: true);
    out.writeln(
      'tom_workspaces: deleted $folder (${found.length} clones). From now on '
      'reconcile, pull, push and the other skills skip ${e.path} on this host '
      '(presence decides); bring it back with tom_workspaces --add $wname.',
    );
    return 0;
  }
}
