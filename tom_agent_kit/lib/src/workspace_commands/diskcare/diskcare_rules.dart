/// The deleting rules of `:diskcare`. Each looks only at the places the
/// walk found (DiskcareScan) and decides delete, keep (with the reason) or
/// ask. Nothing a process holds is deleted, nothing git tracks, nothing
/// outside the list.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'diskcare_model.dart';
import 'diskcare_scan.dart';
import 'diskcare_system.dart';

/// The names checked-in tooling gives its scratch in a ztmp (al_the_bear
/// diskcare2's criteria, step 5).
final List<RegExp> ztmpToolNamed = [
  RegExp(r'^som_suites_\d+_\d+$'),
  RegExp(r'^tom_[a-z_]+_\d{8}_\d{6}(_\d+)?(_[a-z]+)?(\.[a-z]+)+$'),
  RegExp(r'^fixture_[a-z_]+\.\d+$'),
  RegExp(r'^(publish_stage|publish_scan|published_tests|dependents_check)$'),
  RegExp(r'^\d{6}_(push_ai|fleet_status)\.log$'),
  RegExp(r'^tom_extension_debug\.[a-z0-9_]+\.log$'),
  RegExp(r'^(test_[a-z0-9_]+|[a-z0-9_]+_tests?)$'),
];

/// The context every rule reads.
class DiskcareContext {
  DiskcareContext({
    required this.scan,
    required this.system,
    required this.limits,
    required this.open,
    required this.processes,
    required this.todos,
    required this.history,
  });

  final DiskcareScan scan;
  final DiskcareSystem system;
  final DiskcareLimits limits;
  final OpenPaths open;
  final List<String> processes;
  final DiskcareTodos todos;
  final DiskcareHistory history;

  DateTime get now => system.now();

  /// Whether a running command matches [pattern].
  bool running(RegExp pattern) => processes.any(pattern.hasMatch);

  final Map<String, Set<String>> _tracked = {};

  /// The top-level entries of [folder] that git tracks in its repository.
  Future<Set<String>> trackedIn(String folder) async {
    final cached = _tracked[folder];
    if (cached != null) return cached;
    final repo = repositoryOf(folder, scan.root);
    final names = <String>{};
    if (repo != null) {
      final rel = p.relative(folder, from: repo);
      final r = await system.run('git', ['-C', repo, 'ls-files', '--', rel]);
      for (final line in r.stdout.split('\n')) {
        if (line.trim().isEmpty) continue;
        final inside = p.relative(p.join(repo, line.trim()), from: folder);
        names.add(p.split(inside).first);
      }
    }
    return _tracked[folder] = names;
  }

  Set<String>? _referenced;

  /// The ztmp entries a tracked file of a repository names (`ztmp/<name>`).
  Future<Set<String>> referenced() async {
    final cached = _referenced;
    if (cached != null) return cached;
    final repos = <String>{
      for (final z in [...scan.ztmps, scan.root]) ?repositoryOf(z, scan.root),
    };
    final names = <String>{};
    final ref = RegExp(r'ztmp/([A-Za-z0-9_.@-]+)');
    for (final repo in repos) {
      final r = await system.run('git', [
        '-C',
        repo,
        'grep',
        '-ohE',
        r'ztmp/[A-Za-z0-9_.@-]+',
      ]);
      for (final m in ref.allMatches(r.stdout)) {
        names.add(m[1]!);
      }
    }
    for (final m in ref.allMatches(todos.openText)) {
      names.add(m[1]!);
    }
    return _referenced = names;
  }
}

/// The newest modification time of a file at or below [path] (lstat:
/// symbolic links are not followed). Folders' own times do not count: a
/// build creating `build/` touches its project folder without changing a
/// source. A folder without files answers its own time; null when [path]
/// is gone.
DateTime? newestBelow(String path, {Set<String> skip = const {}}) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  if (type != FileSystemEntityType.directory) {
    return File(path).statSync().modified;
  }
  DateTime? newest;
  void walk(Directory dir) {
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      if (skip.contains(p.basename(e.path))) continue;
      if (e is Directory) {
        walk(e);
        continue;
      }
      final t = FileStat.statSync(e.path).modified;
      if (newest == null || t.isAfter(newest!)) newest = t;
    }
  }

  walk(Directory(path));
  return newest ?? FileStat.statSync(path).modified;
}

/// diskcare1's rule: the publish probes and hand-made copies of earlier
/// published-tests runs in the root's ztmp, untouched for a day.
Future<List<DiskcareAction>> publishScratchRule(DiskcareContext c) async {
  final actions = <DiskcareAction>[];
  final ztmp = p.join(c.scan.root, 'ztmp');
  final day = c.now.subtract(const Duration(hours: 24));
  final candidates = <String>[];
  final probes = Directory(p.join(ztmp, 'dependents_check'));
  if (probes.existsSync()) {
    for (final e in probes.listSync()) {
      if (e is Directory) candidates.add(e.path);
    }
  }
  final copy = RegExp(r'^published_tests_\d{8}_\d{6}$');
  if (Directory(ztmp).existsSync()) {
    for (final e in Directory(ztmp).listSync()) {
      if (e is Directory && copy.hasMatch(p.basename(e.path))) {
        candidates.add(e.path);
      }
    }
  }
  for (final path in candidates) {
    final newest = newestBelow(path);
    if (c.open.holds(path)) {
      actions.add(_keep('publish-scratch', path, 'a process holds it'));
    } else if (newest != null && newest.isAfter(day)) {
      actions.add(_keep('publish-scratch', path, 'written in the last day'));
    } else {
      actions.add(
        DiskcareAction(
          rule: 'publish-scratch',
          target: path,
          decision: DiskcareDecision.delete,
          reason: 'an earlier publish run left it',
        ),
      );
    }
  }
  return actions;
}

/// diskcare2's criteria for every top-level entry of every ztmp.
Future<List<DiskcareAction>> ztmpRule(DiskcareContext c) async {
  final actions = <DiskcareAction>[];
  final referenced = await c.referenced();
  final quests = c.todos.quests.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final questNamed = RegExp(
    '^(${quests.map(RegExp.escape).join('|')})_\\d{6}_',
  );
  final dateNamed = RegExp(r'^\d{6}_');
  final recent = c.now.subtract(Duration(days: c.limits.ztmpRecentDays));
  final toolAge = c.now.subtract(Duration(hours: c.limits.toolNamedHours));
  final isRootZtmp = p.join(c.scan.root, 'ztmp');
  for (final ztmp in c.scan.ztmps) {
    final tracked = await c.trackedIn(ztmp);
    List<FileSystemEntity> entries;
    try {
      entries = Directory(ztmp).listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      if (name.startsWith('.')) continue;
      // The publish scratch has its own rule.
      if (ztmp == isRootZtmp &&
          (name == 'dependents_check' || name.startsWith('published_tests'))) {
        continue;
      }
      DiskcareAction keep(String why) => _keep('ztmp', e.path, why);
      DiskcareAction delete(String why) => DiskcareAction(
        rule: 'ztmp',
        target: e.path,
        decision: DiskcareDecision.delete,
        reason: why,
      );
      if (tracked.contains(name)) {
        actions.add(keep('tracked by git'));
      } else if (c.open.holds(e.path)) {
        actions.add(keep('a process holds it'));
      } else if (DiskcareTodos.names(name, c.todos.openIds)) {
        actions.add(keep('names an open todo'));
      } else if (referenced.contains(name)) {
        actions.add(keep('a tracked file or an open todo names it'));
      } else if (ztmpToolNamed.any((r) => r.hasMatch(name))) {
        final newest = newestBelow(e.path);
        actions.add(
          newest != null && newest.isAfter(toolAge)
              ? keep(
                  'tool-named, written in the last '
                  '${c.limits.toolNamedHours} hours',
                )
              : delete('tool-named scratch, untouched'),
        );
      } else {
        final newest = newestBelow(e.path);
        if (newest != null && newest.isAfter(recent)) {
          actions.add(
            keep(
              'written in the last ${c.limits.ztmpRecentDays} '
              'days',
            ),
          );
        } else if ((quests.isNotEmpty && questNamed.hasMatch(name)) ||
            dateNamed.hasMatch(name) ||
            DiskcareTodos.names(name, c.todos.allIds)) {
          actions.add(delete('named by the rule, its todo closed'));
        } else {
          actions.add(
            DiskcareAction(
              rule: 'ztmp',
              target: e.path,
              decision: DiskcareDecision.ask,
              reason: 'purpose unclear: not named by the rule',
            ),
          );
        }
      }
    }
  }
  return actions;
}

/// diskcare5's limit: a Rust target folder above its size goes when no
/// cargo or rustc runs and nothing holds it.
Future<List<DiskcareAction>> rustTargetRule(
  DiskcareContext c,
  Map<String, int> sizes,
) async {
  final building = c.running(RegExp(r'(^|/)(cargo|rustc)(\s|$)'));
  return [
    for (final t in c.scan.rustTargets)
      if ((sizes[t] ?? 0) <= c.limits.rustTargetBytes)
        _keep('rust-target', t, 'within the limit', bytes: sizes[t] ?? 0)
      else if (building)
        _keep('rust-target', t, 'cargo or rustc runs', bytes: sizes[t] ?? 0)
      else if (c.open.holds(t))
        _keep('rust-target', t, 'a process holds it', bytes: sizes[t] ?? 0)
      else
        DiskcareAction(
          rule: 'rust-target',
          target: t,
          decision: DiskcareDecision.delete,
          reason: 'above ${diskcareBytes(c.limits.rustTargetBytes)}',
          bytes: sizes[t] ?? 0,
        ),
  ];
}

/// The Go build cache above its limit is cleaned with `go clean -cache`
/// when no go command runs.
Future<List<DiskcareAction>> goCacheRule(
  DiskcareContext c,
  String? cache,
  int size,
) async {
  if (cache == null) return const [];
  if (size <= c.limits.goCacheBytes) {
    return [_keep('go-cache', cache, 'within the limit', bytes: size)];
  }
  if (c.running(RegExp(r'(^|/)go (build|test|run|vet|install|generate)\b'))) {
    return [_keep('go-cache', cache, 'a go command runs', bytes: size)];
  }
  return [
    DiskcareAction(
      rule: 'go-cache',
      target: cache,
      decision: DiskcareDecision.delete,
      reason: 'above ${diskcareBytes(c.limits.goCacheBytes)}',
      bytes: size,
      command: const ['go', 'clean', '-cache'],
    ),
  ];
}

/// The `build/` and `.dart_tool/` of a Dart project whose sources did not
/// change for [DiskcareLimits.projectIdleDays] days (decision 1). The
/// project's last change is measured on its sources, never on its build
/// output; git-tracked content and folders a process holds stay.
Future<List<DiskcareAction>> projectBuildRule(
  DiskcareContext c,
  Map<String, int> sizes,
) async {
  final idle = c.now.subtract(Duration(days: c.limits.projectIdleDays));
  const output = {
    'build',
    '.dart_tool',
    'testlog',
    'ztmp',
    'target',
    'node_modules',
    '.git',
  };
  final actions = <DiskcareAction>[];
  for (final project in c.scan.dartProjects) {
    final folders = [
      for (final f in ['build', '.dart_tool'])
        if (Directory(p.join(project, f)).existsSync()) p.join(project, f),
    ];
    if (folders.isEmpty) continue;
    final changed = newestBelow(project, skip: output);
    final tracked = await c.trackedIn(project);
    for (final f in folders) {
      final bytes = sizes[f] ?? 0;
      if (changed != null && changed.isAfter(idle)) {
        actions.add(
          _keep(
            'project-build',
            f,
            'sources changed in the last '
                '${c.limits.projectIdleDays} days',
            bytes: bytes,
          ),
        );
      } else if (tracked.contains(p.basename(f))) {
        actions.add(_keep('project-build', f, 'tracked by git', bytes: bytes));
      } else if (c.open.holds(f) || c.open.holds(project)) {
        actions.add(
          _keep('project-build', f, 'a process holds it', bytes: bytes),
        );
      } else {
        actions.add(
          DiskcareAction(
            rule: 'project-build',
            target: f,
            decision: DiskcareDecision.delete,
            reason: 'sources unchanged for ${c.limits.projectIdleDays} days',
            bytes: bytes,
          ),
        );
      }
    }
  }
  return actions;
}

/// One Docker image as `docker image ls` lists it.
class DockerImage {
  const DockerImage(this.id, this.repository, this.tag, this.created);

  final String id;
  final String repository;
  final String tag;
  final DateTime? created;

  bool get tagged => tag != '<none>' && repository != '<none>';

  /// Pulled by digest: a repository but no tag (kept).
  bool get byDigest => repository != '<none>' && tag == '<none>';
  String get name => '$repository:$tag';
}

/// Docker images no container used for [DiskcareLimits.dockerUnusedDays]
/// days since the history first saw them, removed by name and tag (an untagged build leftover by id); never
/// a prune, never -f, never an image pulled by digest, never one a
/// container (running or stopped) uses. Also records today's use in the
/// history and ages the build cache.
Future<List<DiskcareAction>> dockerRule(DiskcareContext c) async {
  final info = await c.system.run('docker', ['info', '--format', '{{.ID}}']);
  if (!info.ok) {
    return [_keep('docker', 'docker', 'the docker daemon does not answer')];
  }
  final today = diskcareDate(c.now);
  final used = <String>{};
  final ps = await c.system.run('docker', ['ps', '-a', '-q', '--no-trunc']);
  final containers = [
    for (final l in ps.stdout.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  if (containers.isNotEmpty) {
    final inspect = await c.system.run('docker', [
      'inspect',
      '-f',
      '{{.Image}}',
      ...containers,
    ]);
    for (final l in inspect.stdout.split('\n')) {
      if (l.trim().isNotEmpty) used.add(l.trim());
    }
  }
  for (final id in used) {
    c.history.dockerSeen[id] = today;
  }
  final ls = await c.system.run('docker', [
    'image',
    'ls',
    '--no-trunc',
    '--format',
    '{{.ID}}\t{{.Repository}}\t{{.Tag}}\t{{.CreatedAt}}',
  ]);
  final images = <DockerImage>[];
  for (final l in ls.stdout.split('\n')) {
    final f = l.split('\t');
    if (f.length < 4) continue;
    final created = DateTime.tryParse(
      f[3].length >= 19 ? f[3].substring(0, 19).replaceFirst(' ', 'T') : f[3],
    );
    images.add(DockerImage(f[0], f[1], f[2], created));
  }
  final cutoff = c.now.subtract(Duration(days: c.limits.dockerUnusedDays));
  final cutoffDate = diskcareDate(cutoff);
  final actions = <DiskcareAction>[];
  for (final img in images) {
    final label = img.tagged ? img.name : img.id;
    if (used.contains(img.id)) {
      actions.add(_keep('docker-image', label, 'a container uses it'));
      continue;
    }
    if (img.byDigest) {
      actions.add(_keep('docker-image', label, 'pulled by digest'));
      continue;
    }
    // An image's build date says nothing about when it came here or was
    // last used (a pulled image is built upstream, often weeks before): an
    // image the history has not seen yet starts its 7 days today.
    final seen = c.history.dockerSeen[img.id];
    if (seen == null) {
      c.history.dockerSeen[img.id] = today;
      actions.add(_keep('docker-image', label, 'first seen today'));
      continue;
    }
    final recent =
        (img.created != null && img.created!.isAfter(cutoff)) ||
        seen.compareTo(cutoffDate) > 0;
    if (recent) {
      actions.add(
        _keep(
          'docker-image',
          label,
          'used or built in the last '
              '${c.limits.dockerUnusedDays} days',
        ),
      );
      continue;
    }
    actions.add(
      DiskcareAction(
        rule: 'docker-image',
        target: label,
        decision: DiskcareDecision.delete,
        reason: 'unused for ${c.limits.dockerUnusedDays} days',
        command: ['docker', 'rmi', label],
      ),
    );
  }
  actions.add(
    DiskcareAction(
      rule: 'docker-build-cache',
      target: 'docker build cache',
      decision: DiskcareDecision.delete,
      reason: 'older than ${c.limits.dockerUnusedDays} days',
      command: [
        'docker',
        'builder',
        'prune',
        '-f',
        '--filter',
        'until=${c.limits.dockerUnusedDays * 24}h',
      ],
    ),
  );
  return actions;
}

DiskcareAction _keep(String rule, String target, String why, {int bytes = 0}) =>
    DiskcareAction(
      rule: rule,
      target: target,
      decision: DiskcareDecision.keep,
      reason: why,
      bytes: bytes,
    );
