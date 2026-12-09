// Copyright (c) 2026. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The directory whose `pubspec.lock` and `.dart_tool/package_config.json`
/// resolve [projectDir]: the workspace root for a member of a Dart pub
/// workspace, the project itself otherwise.
///
/// A workspace member (`resolution: workspace`) has neither file: pub keeps
/// one of each at the workspace root. Found, in order:
///
/// 1. through `.dart_tool/pub/workspace_ref.json`, which pub writes into a
///    member (`{"workspaceRoot": "<path relative to .dart_tool/pub>"}`), when
///    that root holds a package config;
/// 2. the project itself when it has its own package config;
/// 3. for a pubspec declaring `resolution: workspace` (resolved before pub
///    wrote the reference, or the reference was removed), the nearest
///    directory above it holding a package config.
///
/// A project that is neither resolved nor a workspace member answers itself,
/// never a stranger's resolution from a parent directory. The answer is
/// absolute and normalised.
String pubResolutionRoot(String projectDir) {
  final dir = p.normalize(p.absolute(projectDir));
  final fromReference = _rootFromWorkspaceRef(dir);
  if (fromReference != null) return fromReference;
  if (_hasPackageConfig(dir) || !_declaresWorkspaceResolution(dir)) return dir;
  var current = p.dirname(dir);
  while (true) {
    if (_hasPackageConfig(current)) return current;
    final parent = p.dirname(current);
    if (parent == current) return dir;
    current = parent;
  }
}

String? _rootFromWorkspaceRef(String dir) {
  final pubDir = p.join(dir, '.dart_tool', 'pub');
  final reference = File(p.join(pubDir, 'workspace_ref.json'));
  if (!reference.existsSync()) return null;
  try {
    final json = jsonDecode(reference.readAsStringSync());
    final root = json is Map ? json['workspaceRoot'] : null;
    if (root is! String) return null;
    final resolved = p.normalize(p.join(pubDir, root));
    return _hasPackageConfig(resolved) ? resolved : null;
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

bool _hasPackageConfig(String dir) =>
    File(p.join(dir, '.dart_tool', 'package_config.json')).existsSync();

bool _declaresWorkspaceResolution(String dir) {
  final pubspec = File(p.join(dir, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return false;
  return RegExp(
    r'^resolution:\s*workspace\s*$',
    multiLine: true,
  ).hasMatch(pubspec.readAsStringSync());
}
