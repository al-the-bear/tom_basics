/// The live parity run of the `_ai` scope (build_tom 02_wst10; the parity
/// period of the `_ai` hook compares it with the Python guard): every rule of
/// the scope run through the check runner over the Tom root, its findings
/// written as JSON lines (`rule`, `code`, `file`).
///
/// Skipped unless `TOM_AI_PARITY_OUT` names the file to write;
/// `TOM_AI_PARITY_ROOT` names the Tom root (default: the folder above the
/// package holding the `_ai` clone itself, not a link onto it).
///
/// Test IDs: AIBBAS-TPA-1.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart' show ResultStatus;

String? _tomRoot() {
  final given = Platform.environment['TOM_AI_PARITY_ROOT'];
  if (given != null) return given;
  var dir = Directory.current.absolute.path;
  while (true) {
    // The Tom root holds the `_ai` clone itself; a workspace folder holds
    // a link onto it.
    final ai = p.join(dir, '_ai');
    if (Directory(p.join(ai, 'schemas')).existsSync() &&
        !FileSystemEntity.isLinkSync(ai)) {
      return dir;
    }
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

void main() {
  final out = Platform.environment['TOM_AI_PARITY_OUT'];
  test(
    'AIBBAS-TPA-1: the _ai scope through the runner, findings written for '
    'the parity review',
    () async {
      final root = _tomRoot()!;
      final model = await WorkspaceModel.discover(root, projectRoot: root);
      final run = await CheckRunner(
        model,
        rules: [
          for (final r in builtinRules)
            if (r.id.startsWith('ai.')) r,
        ],
        options: const CheckOptions(
          selection: CheckSelection(scopes: ['_ai']),
          useCache: false,
          toolVersion: 'parity',
        ),
      ).run();
      final lines = <String>[];
      for (final item in run.record.items) {
        if (item.status == ResultStatus.error ||
            item.status == ResultStatus.skip) {
          lines.add(
            jsonEncode({
              'rule': item.id,
              'status': item.status.name,
              'reason': item.reason,
            }),
          );
        }
        for (final f in item.findings) {
          lines.add(
            jsonEncode({
              'rule': f.ruleId,
              'code': f.code,
              'file': f.location?.file,
            }),
          );
        }
      }
      File(out!).writeAsStringSync('${lines.join('\n')}\n');
      expect(run.record.items, isNotEmpty);
    },
    skip: out == null ? 'TOM_AI_PARITY_OUT is not set' : false,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
