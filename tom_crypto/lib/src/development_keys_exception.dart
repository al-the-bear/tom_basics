/// The exception of [TomDevelopmentKeys].
library;

import 'package:tom_basics/tom_basics.dart';

/// Thrown when the development keys of this user and machine cannot be read
/// or generated.
class TomDevelopmentKeysException extends TomBaseException {
  /// Creates the exception; [key] is one of the keys below.
  TomDevelopmentKeysException(
    super.key,
    super.defaultUserMessage, {
    super.parameters,
    super.stack,
    super.rootException,
  });

  /// `development_keys.unavailable`: no home directory, no file system (the
  /// web), the file cannot be made owner-only, or another process holds the
  /// lock too long.
  static const String unavailable = 'development_keys.unavailable';

  /// `development_keys.unreadable`: the file exists and is not a development
  /// keys file this version reads. Delete it to generate a new set.
  static const String unreadable = 'development_keys.unreadable';
}
