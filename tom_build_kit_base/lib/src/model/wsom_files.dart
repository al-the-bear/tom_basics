/// The WSOM files read into the generated classes of `tom_aiom_dart`: the
/// Tom root's marker `.tom/tom_root.yaml` ([TomRootFile]), each `repos.yaml`
/// ([ReposFile]) and the AI workspaces `_ai/workspaces/<workspace>.yaml`
/// ([AiWorkspace]).
///
/// A read never throws: a file that cannot be read, is no YAML mapping, or
/// that the generated reader refuses gives no record and a
/// [DiscoveryProblem]; a record that reads but breaks a rule of its
/// definition (the generated `validate`) comes back with its problems. The
/// files are written by their own editors (the config editor, the
/// extension), which keep comments and key order; this side only reads.
library;

import 'dart:io';

import 'package:tom_aiom_dart/tom_aiom_dart.dart'
    show AiWorkspace, AiomFormatException, AiomIssue, ReposFile, TomRootFile;
import 'package:yaml/yaml.dart';

import 'discovery_problem.dart';

/// One WSOM file as read: the record (null when it does not read) and what
/// is wrong with it.
class WsomRead<T> {
  const WsomRead(this.path, this.record, this.problems);

  /// The file, absolute.
  final String path;

  /// The record; null when the file is missing or does not read.
  final T? record;

  /// What is wrong: why it does not read, or the rules the record breaks
  /// (`DiscoveryProblemCode.wsomInvalid` at [WsomRead]'s problem path, with
  /// the JSON Pointer in the message).
  final List<DiscoveryProblem> problems;

  /// Whether the file exists.
  bool get exists => File(path).existsSync();
}

/// `.tom/tom_root.yaml` [path] as a [TomRootFile]. A missing file is no
/// problem (its content is optional: every key has a default). Problems
/// name [problemPath] (the root-relative path; default [path]).
WsomRead<TomRootFile> readTomRootFile(String path, {String? problemPath}) =>
    _read(path, problemPath, TomRootFile.fromJson, (r) => r.validate());

/// A `repos.yaml` [path] as a [ReposFile].
WsomRead<ReposFile> readReposFile(String path, {String? problemPath}) =>
    _read(path, problemPath, ReposFile.fromJson, (r) => r.validate());

/// An AI workspace `_ai/workspaces/<workspace>.yaml` [path] as an
/// [AiWorkspace].
WsomRead<AiWorkspace> readAiWorkspace(String path, {String? problemPath}) =>
    _read(path, problemPath, AiWorkspace.fromJson, (r) => r.validate());

WsomRead<T> _read<T>(
  String path,
  String? problemPath,
  T Function(Map<String, Object?> json, [String path]) fromJson,
  List<AiomIssue> Function(T record) validate,
) {
  final file = File(path);
  if (!file.existsSync()) return WsomRead(path, null, const []);
  DiscoveryProblem problem(String message) => DiscoveryProblem(
    DiscoveryProblemCode.wsomInvalid,
    problemPath ?? path,
    message,
  );
  final Object? doc;
  try {
    doc = loadYaml(file.readAsStringSync());
  } on FileSystemException catch (e) {
    return WsomRead(path, null, [problem('cannot be read: ${e.message}')]);
  } on YamlException catch (e) {
    return WsomRead(path, null, [problem('no YAML: ${e.message}')]);
  }
  // An empty file is an empty record.
  final json = doc == null ? <String, Object?>{} : _plainYaml(doc);
  if (json is! Map<String, Object?>) {
    return WsomRead(path, null, [problem('no YAML mapping')]);
  }
  try {
    final record = fromJson(json);
    return WsomRead(path, record, [
      for (final issue in validate(record))
        problem(
          '${issue.code} at "${issue.path}"'
          '${issue.message.isEmpty ? '' : ': ${issue.message}'}',
        ),
    ]);
  } on AiomFormatException catch (e) {
    return WsomRead(path, null, [
      problem(
        '${e.code} at "${e.path}"${e.message.isEmpty ? '' : ': ${e.message}'}',
      ),
    ]);
  }
}

/// [yaml] (a value `package:yaml` read) as plain JSON values: maps with
/// string keys, lists, strings, numbers, booleans and null.
Object? _plainYaml(Object? yaml) => switch (yaml) {
  final YamlMap m => <String, Object?>{
    for (final e in m.entries) '${e.key}': _plainYaml(e.value),
  },
  final YamlList l => [for (final v in l) _plainYaml(v)],
  final YamlScalar s => s.value,
  final Map<Object?, Object?> m => <String, Object?>{
    for (final e in m.entries) '${e.key}': _plainYaml(e.value),
  },
  final List<Object?> l => [for (final v in l) _plainYaml(v)],
  _ => yaml,
};
