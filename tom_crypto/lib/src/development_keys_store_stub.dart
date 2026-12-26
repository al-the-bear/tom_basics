/// The file store of [TomDevelopmentKeys] where there is no file system (the
/// web): there are no development keys there.
library;

import 'development_keys_exception.dart';

/// Null: no home directory on this platform.
String? tomDefaultDevelopmentKeysDirectory() => null;

/// Null: no file system on this platform.
String? tomReadExistingDevelopmentFile(String directory, String name) => null;

/// Throws: no file system on this platform to keep development keys in.
String tomReadOrCreateDevelopmentFile(
  String directory,
  String name,
  String Function() create,
) => throw TomDevelopmentKeysException(
  TomDevelopmentKeysException.unavailable,
  'Development keys are generated into a file of the user, and this platform '
  'has no file system. Configure real keys.',
);
