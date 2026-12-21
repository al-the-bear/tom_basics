/// The D4rt part of tom_aibuild_base: the embedded interpreter, the DCli
/// bridges, and the facade of the workspace model with its bridges, for
/// buildkit's and testkit's D4rt rules and eval callbacks.
///
/// Kept apart from `package:tom_aibuild_base/tom_aibuild_base.dart`, so a
/// consumer of the model alone does not compile the interpreter. The
/// interpreter, the bridges and the facade are not part of the package yet:
/// this library exports the model only.
library;

export 'tom_aibuild_base.dart';
