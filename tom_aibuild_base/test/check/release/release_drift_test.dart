/// The release drift (lib/src/check/release/release_drift.dart), behind the
/// rule `release.drift`: RDR2–RDR7 hold the acknowledgement and publish
/// records, the ignore list, the .pubignore reading and the verdict (moved
/// from tom_specs_clitool, tom_specs checksplit5).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  group('RDR2: the acknowledgement block', () {
    test('an absent block reads as an empty one', () {
      final dir = Directory.systemTemp.createTempSync('drift_ack');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File(p.join(dir.path, 'm.yaml'))
        ..writeAsStringSync('release_set: {}\n');
      expect(loadAcknowledgedDrift(f.path), isEmpty);
    });

    test('reasons are read and trimmed', () {
      final dir = Directory.systemTemp.createTempSync('drift_ack2');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File(p.join(dir.path, 'm.yaml'))
        ..writeAsStringSync(
          'release_set: {}\n'
          'unpublished_drift:\n'
          '  tom_thing: >-\n'
          '    behind on purpose\n',
        );
      expect(loadAcknowledgedDrift(f.path), {'tom_thing': 'behind on purpose'});
    });
  });

  group('RDR3: what is not counted as drift', () {
    test('the ignore list names only non-shipped paths', () {
      // Pinned because a path added here silently shrinks what the gate sees.
      expect(releaseDriftIgnoredPaths, [
        'pubspec.lock',
        'testlog/',
        '.dart_tool/',
      ]);
    });
  });

  group('RDR5: a path .pubignore names is not published, so not drift', () {
    test('directory entries cover everything beneath them', () {
      expect(isPubIgnored('tool/validate_samples.dart', ['tool/']), isTrue);
      expect(isPubIgnored('tools/x.dart', ['tool/']), isFalse);
    });

    test('file entries match exactly, and as a directory prefix', () {
      const entries = ['test/conformance_test.dart', 'doc/api'];
      expect(isPubIgnored('test/conformance_test.dart', entries), isTrue);
      expect(isPubIgnored('test/other_test.dart', entries), isFalse);
      expect(isPubIgnored('doc/api/index.html', entries), isTrue);
    });

    test('a glob is read literally, so it fails safe', () {
      // Unsupported syntax must leave a file COUNTED as drift rather than
      // silently excuse it: an over-excusing gate hides exactly what it exists
      // to report.
      expect(isPubIgnored('lib/a.g.dart', ['*.g.dart']), isFalse);
    });

    test('comments and blank lines are not entries', () {
      final dir = Directory.systemTemp.createTempSync('pubignore');
      addTearDown(() => dir.deleteSync(recursive: true));
      File(
        p.join(dir.path, '.pubignore'),
      ).writeAsStringSync('# why\n\ntool/\n  test/x.dart  \n');
      expect(readPubIgnore(dir.path), ['tool/', 'test/x.dart']);
    });

    test('no .pubignore means nothing is excused', () {
      final dir = Directory.systemTemp.createTempSync('pubignore_none');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(readPubIgnore(dir.path), isEmpty);
    });
  });

  group('RDR7: a hidden path is never published, so not drift', () {
    test('a dot-named file or directory at any depth is hidden', () {
      // pub leaves every dot-named file and directory out of the archive, so a
      // change to `.gitignore` (or `.pubignore` itself) is no unpublished change.
      expect(isPubHidden('.gitignore'), isTrue);
      expect(isPubHidden('.pubignore'), isTrue);
      expect(isPubHidden('test/fixtures/.hidden/a.yaml'), isTrue);
      expect(isPubHidden('lib/src/a.dart'), isFalse);
      expect(isPubHidden('doc/a.md'), isFalse);
    });
  });

  group('RDR4: the verdict', () {
    test('drift is a violation only when it is not acknowledged', () {
      const drifted = PackageDrift(
        package: 'a',
        directory: 'x/a',
        version: '1.0.0',
        versionCommit: 'abc',
        changedFiles: ['x/a/lib/a.dart'],
        acknowledgedReason: null,
      );
      const excused = PackageDrift(
        package: 'b',
        directory: 'x/b',
        version: '1.0.0',
        versionCommit: 'abc',
        changedFiles: ['x/b/lib/b.dart'],
        acknowledgedReason: 'published on demand',
      );
      const clean = PackageDrift(
        package: 'c',
        directory: 'x/c',
        version: '1.0.0',
        versionCommit: 'abc',
        changedFiles: [],
        acknowledgedReason: null,
      );
      expect(drifted.isViolation, isTrue);
      expect(excused.isViolation, isFalse);
      expect(clean.isViolation, isFalse);
    });

    test('a version no commit ever set is a violation, not a clean pass', () {
      // The failure mode this closes: an unreadable or uncommitted version
      // yields no anchor, so a "no files changed" answer would be an artefact
      // of finding nothing to compare rather than a statement about the tree.
      const orphan = PackageDrift(
        package: 'a',
        directory: 'x/a',
        version: '9.9.9',
        versionCommit: null,
        changedFiles: [],
        acknowledgedReason: null,
      );
      expect(orphan.isViolation, isTrue);
    });
  });
  group('RDR6: a recorded publish moves the anchor', () {
    test('the published_from block is read; absent means none', () {
      final dir = Directory.systemTemp.createTempSync('drift_pub');
      addTearDown(() => dir.deleteSync(recursive: true));
      final none = File(p.join(dir.path, 'a.yaml'))
        ..writeAsStringSync('release_set: {}\n');
      expect(loadPublishedFrom(none.path), isEmpty);
      final f = File(p.join(dir.path, 'm.yaml'))
        ..writeAsStringSync(
          'release_set: {}\n'
          'published_from:\n'
          '  tom_thing: {version: 1.2.3, commit: abc123}\n',
        );
      final records = loadPublishedFrom(f.path);
      expect(records['tom_thing']!.version, '1.2.3');
      expect(records['tom_thing']!.commit, 'abc123');
    });

    test('an unquoted hash that YAML reads as a number is not a record', () {
      final dir = Directory.systemTemp.createTempSync('drift_pub_num');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File(p.join(dir.path, 'm.yaml'))
        ..writeAsStringSync(
          'release_set: {}\n'
          'published_from:\n'
          "  tom_thing: {version: '1.2.3', commit: 5e903509}\n",
        );
      expect(loadPublishedFrom(f.path), isEmpty);
    });

    test('a record for the current version replaces the version commit', () {
      const record = PublishRecord(version: '1.2.3', commit: 'pub');
      expect(
        chooseDriftAnchor(
          versionCommit: 'bump',
          currentVersion: '1.2.3',
          record: record,
          isAncestorOfHead: (_) => true,
        ),
        'pub',
      );
    });

    test('a record for another version is ignored: a bump supersedes it', () {
      const record = PublishRecord(version: '1.2.2', commit: 'pub');
      expect(
        chooseDriftAnchor(
          versionCommit: 'bump',
          currentVersion: '1.2.3',
          record: record,
          isAncestorOfHead: (_) => true,
        ),
        'bump',
      );
    });

    test('a record naming a commit not in HEAD\'s history is ignored', () {
      // A typo or a rewritten history must fall back to the stricter anchor,
      // never excuse drift against a commit nobody can diff from.
      const record = PublishRecord(version: '1.2.3', commit: 'gone');
      expect(
        chooseDriftAnchor(
          versionCommit: 'bump',
          currentVersion: '1.2.3',
          record: record,
          isAncestorOfHead: (_) => false,
        ),
        'bump',
      );
    });

    test('no version commit stays no anchor, whatever the record says', () {
      const record = PublishRecord(version: '1.2.3', commit: 'pub');
      expect(
        chooseDriftAnchor(
          versionCommit: null,
          currentVersion: '1.2.3',
          record: record,
          isAncestorOfHead: (_) => true,
        ),
        isNull,
      );
    });
  });
}
