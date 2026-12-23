// D4rt Bridge - Generated file, do not edit
// Dartscript registration for tom_aibuild_base
// Generated: 2026-12-22T23:11:02.959674 by tom_d4rt_generator 1.81.0

/// D4rt Bridge Registration for tom_aibuild_base
library;

import 'package:tom_d4rt/d4rt.dart';
import 'scripting_bridges.b.dart' as scripting_bridges;
import 'dcli_bridges.b.dart' as dcli_bridges;
import 'path_bridges.b.dart' as path_bridges;
import 'relaxers.b.dart' as relaxer_factories;

/// Combined bridge registration for tom_aibuild_base.
class AibuildD4rtBridges {
  /// Register all bridges with D4rt interpreter.
  static void register([D4rt? interpreter]) {
    final d4rt = interpreter ?? D4rt();

    scripting_bridges.ScriptingBridge.registerBridges(
      d4rt,
      'package:tom_aibuild_base/scripting.dart',
    );
    // Register under sub-package barrels for direct imports
    for (final barrel
        in scripting_bridges.ScriptingBridge.subPackageBarrels()) {
      scripting_bridges.ScriptingBridge.registerBridges(
        d4rt,
        barrel,
        onlyOwnPackage: true,
      );
    }
    dcli_bridges.DcliBridge.registerBridges(d4rt, 'package:tom_dcli/dcli.dart');
    // Register under sub-package barrels for direct imports
    for (final barrel in dcli_bridges.DcliBridge.subPackageBarrels()) {
      dcli_bridges.DcliBridge.registerBridges(
        d4rt,
        barrel,
        onlyOwnPackage: true,
      );
    }
    path_bridges.PathBridge.registerBridges(d4rt, 'package:path/path.dart');
    // Register under sub-package barrels for direct imports
    for (final barrel in path_bridges.PathBridge.subPackageBarrels()) {
      path_bridges.PathBridge.registerBridges(
        d4rt,
        barrel,
        onlyOwnPackage: true,
      );
    }

    // RC-2: Register generic constructor factories
    relaxer_factories.registerGenericConstructors();
    // GEN-079: Register relaxer wrapper factories
    relaxer_factories.registerRelaxers();
  }

  /// Get import block for all modules.
  static String getImportBlock() {
    final buffer = StringBuffer();
    buffer.writeln(scripting_bridges.ScriptingBridge.getImportBlock());
    buffer.writeln(dcli_bridges.DcliBridge.getImportBlock());
    buffer.writeln(path_bridges.PathBridge.getImportBlock());
    return buffer.toString();
  }
}
