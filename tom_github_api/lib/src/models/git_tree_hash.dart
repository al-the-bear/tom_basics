/// Git's tree object ids, computed as git computes them: what lets a caller
/// that knows a tree's listing describe a change to it without asking.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// A file of a tree: its mode as git writes it (`100644`, `100755`,
/// `120000`, `160000`) and its object id.
typedef GitTreeLeaf = ({String mode, String sha});

/// The object ids of every tree of the files [leaves] (path → leaf, paths
/// `/`-separated): each folder by its path, the root as `''`.
Map<String, String> gitTreeShas(Map<String, GitTreeLeaf> leaves) {
  // folder → name → leaf, or null for a subfolder.
  final folders = <String, Map<String, GitTreeLeaf?>>{'': {}};
  for (final leaf in leaves.entries) {
    final parts = leaf.key.split('/');
    var folder = '';
    for (var i = 0; i < parts.length - 1; i++) {
      final child = folder.isEmpty ? parts[i] : '$folder/${parts[i]}';
      folders[folder]![parts[i]] = null;
      folders.putIfAbsent(child, () => {});
      folder = child;
    }
    folders[folder]![parts.last] = leaf.value;
  }
  final shas = <String, String>{};
  String hash(String folder) {
    final children = folders[folder]!;
    // Git orders a tree's entries by name, a subfolder's as if its name
    // ended in `/`.
    final names = children.keys.toList()
      ..sort((a, b) {
        final ka = children[a] == null ? '$a/' : a;
        final kb = children[b] == null ? '$b/' : b;
        return _compareBytes(utf8.encode(ka), utf8.encode(kb));
      });
    final body = BytesBuilder(copy: false);
    for (final name in names) {
      final leaf = children[name];
      final path = folder.isEmpty ? name : '$folder/$name';
      final mode = leaf == null ? '40000' : leaf.mode;
      final sha = leaf == null ? hash(path) : leaf.sha;
      body
        ..add(utf8.encode('$mode $name'))
        ..addByte(0)
        ..add(_hexBytes(sha));
    }
    final content = body.takeBytes();
    final sha = sha1.convert([
      ...utf8.encode('tree ${content.length}'),
      0,
      ...content,
    ]).toString();
    shas[folder] = sha;
    return sha;
  }

  hash('');
  return shas;
}

int _compareBytes(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}

Uint8List _hexBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i + 1 < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
