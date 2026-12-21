import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  group('scanForDartProjects always-skip directories', () {
    late Directory tempWorkspace;

    setUp(() {
      tempWorkspace = Directory.systemTemp.createTempSync('scan_skip_ws_');

      // A real, top-level project that must always be discovered.
      _writeProject(tempWorkspace.path, 'real_project');

      // Scratch / artifact directories that must never be descended into.
      // `ztmp` is the workspace's canonical gitignored scratch dir — full
      // project copies routinely accumulate there and must not be built.
      _writeProject(p.join(tempWorkspace.path, 'ztmp'), 'scratch_copy');
      _writeProject(p.join(tempWorkspace.path, 'build'), 'build_copy');
      _writeProject(p.join(tempWorkspace.path, '__pycache__'), 'cache_copy');
    });

    tearDown(() {
      if (tempWorkspace.existsSync()) {
        tempWorkspace.deleteSync(recursive: true);
      }
    });

    test('recursive scan skips ztmp and other always-skip dirs', () {
      final found = scanForDartProjects(tempWorkspace.path, recursive: true);
      final names = found.map(p.basename).toList();

      expect(names, contains('real_project'));
      expect(
        names,
        isNot(contains('scratch_copy')),
        reason: 'projects under ztmp/ must never be scanned',
      );
      expect(names, isNot(contains('build_copy')));
      expect(names, isNot(contains('cache_copy')));
    });

    test('ztmp is registered as an always-skip directory', () {
      expect(kAlwaysSkipDirectories, contains('ztmp'));
    });
  });

  group('findWorkspaceRootOrNull', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('ws_root_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    String dir(String rel) =>
        (Directory(p.join(tmp.path, rel))..createSync(recursive: true)).path;
    void file(String rel) => File(p.join(tmp.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');

    test('the nearest buildkit_master.yaml at or above the start is the '
        'root', () {
      file('ws/buildkit_master.yaml');
      expect(findWorkspaceRootOrNull(dir('ws/a/b')), p.join(tmp.path, 'ws'));
      expect(findWorkspaceRootOrNull(dir('ws')), p.join(tmp.path, 'ws'));
    });

    test('a nested workspace wins over the one around it', () {
      file('ws/buildkit_master.yaml');
      file('ws/inner/buildkit_master.yaml');
      expect(
        findWorkspaceRootOrNull(dir('ws/inner/pkg')),
        p.join(tmp.path, 'ws', 'inner'),
      );
    });

    test('the retired markers below the root mark nothing', () {
      file('ws/buildkit_master.yaml');
      file('ws/a/tom_workspace.yaml');
      file('ws/a/tom.code-workspace');
      dir('ws/a/.tom_metadata');
      expect(findWorkspaceRootOrNull(dir('ws/a/b')), p.join(tmp.path, 'ws'));
    });

    test('without buildkit_master.yaml there is no root: null, not the '
        'start path', () {
      file('ws/tom_workspace.yaml');
      file('ws/tom.code-workspace');
      expect(findWorkspaceRootOrNull(dir('ws/a')), isNull);
    });

    test('the walk does not leave an unmanaged clone: inside one without a '
        'buildkit_master.yaml of its own there is no root [2026-12-21]', () {
      file('root/buildkit_master.yaml');
      File(p.join(tmp.path, 'root', 'repos.yaml')).writeAsStringSync(
        'unmanaged:\n  - {path: ws/clone, notes: "a tool\'s own clone"}\n',
      );
      expect(findWorkspaceRootOrNull(dir('root/ws/clone/pkg')), isNull);
      expect(findWorkspaceRootOrNull(dir('root/ws/clone')), isNull);
      expect(
        findWorkspaceRootOrNull(dir('root/ws/other')),
        p.join(tmp.path, 'root'),
      );
      file('root/ws/clone/buildkit_master.yaml');
      expect(
        findWorkspaceRootOrNull(dir('root/ws/clone/pkg')),
        p.join(tmp.path, 'root', 'ws', 'clone'),
      );
    });

    test('the deprecated findWorkspaceRoot keeps its start-path fallback', () {
      final start = dir('lonely');
      // ignore: deprecated_member_use_from_same_package
      expect(findWorkspaceRoot(start), start);
    });
  });

  group('validateProjectPathsWithinRoot', () {
    final root = p.normalize(p.absolute(p.join('home', 'user', 'workspace')));

    test('returns null when there are no project patterns', () {
      expect(validateProjectPathsWithinRoot([], root), isNull);
    });

    test('accepts project ids / names / globs (non-absolute patterns)', () {
      // These are filters resolved against the scanned tree; they can only
      // match inside the workspace, so they are never rejected.
      expect(
        validateProjectPathsWithinRoot([
          'tom_build_kit',
          'my_project',
          'tom_*',
          'sub/project',
        ], root),
        isNull,
      );
    });

    test('accepts an absolute path equal to the execution root', () {
      expect(validateProjectPathsWithinRoot([root], root), isNull);
    });

    test('accepts an absolute path within the execution root', () {
      final inside = p.join(root, 'packages', 'inner');
      expect(validateProjectPathsWithinRoot([inside], root), isNull);
    });

    test('rejects an absolute path outside the execution root', () {
      final outside = p.normalize(p.absolute(p.join('tmp', 'evil_project')));
      final error = validateProjectPathsWithinRoot([outside], root);
      expect(error, isNotNull);
      // The message must let callers/tests recognise the rejection.
      final lower = error!.toLowerCase();
      expect(lower, contains('outside'));
      expect(lower, contains('path'));
      expect(lower, contains('within'));
      expect(error, contains(outside));
    });

    test(
      'rejects on the first offending absolute path among many patterns',
      () {
        final inside = p.join(root, 'ok_project');
        final outside = p.normalize(p.absolute(p.join('elsewhere', 'bad')));
        final error = validateProjectPathsWithinRoot([
          'some_id',
          inside,
          outside,
        ], root);
        expect(error, isNotNull);
        expect(error, contains(outside));
      },
    );

    group('through a symbolic link', () {
      late Directory base;
      late String realRoot;
      late String linkedRoot;
      late String outsideDir;

      setUp(() {
        // Canonical base, so the link below is the only indirection.
        base = Directory(
          Directory.systemTemp
              .createTempSync('project_paths_link_')
              .resolveSymbolicLinksSync(),
        );
        realRoot = p.join(base.path, 'real_ws');
        Directory(p.join(realRoot, '_build')).createSync(recursive: true);
        linkedRoot = p.join(base.path, 'linked_ws');
        Link(linkedRoot).createSync(realRoot);
        outsideDir = p.join(base.path, 'elsewhere');
        Directory(outsideDir).createSync();
      });

      tearDown(() => base.deleteSync(recursive: true));

      // macOS: /var is a link to /private/var. The cwd a tool reports is the
      // resolved path while a caller passes the path it was given, so the root
      // and an absolute --project path can name the same directory through
      // different spellings.
      test('accepts a project under the root named through the link', () {
        expect(
          validateProjectPathsWithinRoot([
            p.join(linkedRoot, '_build'),
          ], realRoot),
          isNull,
        );
      });

      test('accepts a project named by its real path under a linked root', () {
        expect(
          validateProjectPathsWithinRoot([
            p.join(realRoot, '_build'),
          ], linkedRoot),
          isNull,
        );
      });

      test('still rejects a link that points outside the root', () {
        final escape = p.join(realRoot, 'escape');
        Link(escape).createSync(outsideDir);
        expect(validateProjectPathsWithinRoot([escape], realRoot), isNotNull);
      });
    });
  });

  group('validateScanPathWithinRoot', () {
    final root = p.normalize(p.absolute(p.join('home', 'user', 'workspace')));

    test('accepts an absolute scan equal to the execution root', () {
      expect(validateScanPathWithinRoot(root, root), isNull);
    });

    test('accepts an absolute scan within the execution root', () {
      final inside = p.join(root, 'packages', 'inner');
      expect(validateScanPathWithinRoot(inside, root), isNull);
    });

    test('rejects an absolute scan outside the execution root', () {
      final outside = p.normalize(p.absolute(p.join('tmp')));
      final error = validateScanPathWithinRoot(outside, root);
      expect(error, isNotNull);
      final lower = error!.toLowerCase();
      expect(lower, contains('outside'));
      expect(lower, contains('path'));
      expect(lower, contains('within'));
      expect(error, contains(outside));
    });

    test('accepts a relative scan that resolves inside the root (cwd)', () {
      // The scanner resolves a relative scan against the current directory,
      // so use the real cwd as the root and `.` as the scan.
      final cwd = Directory.current.path;
      expect(validateScanPathWithinRoot('.', cwd), isNull);
    });

    test('rejects a relative scan that escapes the root via ..', () {
      // cwd is the root; `../..` walks above it and must be rejected.
      final cwd = Directory.current.path;
      final error = validateScanPathWithinRoot(p.join('..', '..'), cwd);
      expect(error, isNotNull);
      expect(error!.toLowerCase(), contains('outside'));
    });
  });

  group('validateProjectPathsExist', () {
    late Directory tempRoot;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('ws_proj_exist_');
      // A real project directory under the root.
      Directory(p.join(tempRoot.path, '_build')).createSync(recursive: true);
      Directory(
        p.join(tempRoot.path, 'core', 'tom_core_kernel'),
      ).createSync(recursive: true);
    });

    tearDown(() {
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    test('returns null when there are no project patterns', () {
      expect(validateProjectPathsExist([], tempRoot.path), isNull);
    });

    test('ignores id / name patterns (no separator)', () {
      // Non-path patterns may match zero projects legitimately — never errored.
      expect(
        validateProjectPathsExist([
          'tom_core_kernel',
          'does_not_exist_anywhere',
        ], tempRoot.path),
        isNull,
      );
    });

    test('ignores glob path patterns (may match zero legitimately)', () {
      expect(
        validateProjectPathsExist([
          'core/*',
          '**/tom_core_*',
          'devops/**',
        ], tempRoot.path),
        isNull,
      );
    });

    test('accepts a relative path pattern that exists under the root', () {
      expect(validateProjectPathsExist(['_build'], tempRoot.path), isNull);
      expect(
        validateProjectPathsExist(['core/tom_core_kernel'], tempRoot.path),
        isNull,
      );
    });

    test('rejects a non-glob relative path pattern that does not exist', () {
      final error = validateProjectPathsExist([
        '_build/nonexistent',
      ], tempRoot.path);
      expect(error, isNotNull);
      expect(error!.toLowerCase(), contains('not found'));
      expect(error, contains('_build/nonexistent'));
    });

    test('accepts an absolute path that exists', () {
      final inside = p.join(tempRoot.path, '_build');
      expect(validateProjectPathsExist([inside], tempRoot.path), isNull);
    });

    test('rejects an absolute path within the root that does not exist', () {
      final inside = p.join(tempRoot.path, 'missing', 'project');
      final error = validateProjectPathsExist([inside], tempRoot.path);
      expect(error, isNotNull);
      expect(error!.toLowerCase(), contains('not found'));
    });

    test('rejects on the first missing path among several patterns', () {
      final error = validateProjectPathsExist([
        '_build',
        'core/missing_one',
        'core/tom_core_kernel',
      ], tempRoot.path);
      expect(error, isNotNull);
      expect(error, contains('core/missing_one'));
    });
  });
}

/// Create a directory [name] under [parent] containing a minimal pubspec so it
/// is recognised as a Dart project.
void _writeProject(String parent, String name) {
  final dir = Directory(p.join(parent, name));
  dir.createSync(recursive: true);
  File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: $name\n');
}
