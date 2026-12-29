/// The annotation vocabulary of the object models, for a definition package
/// to import: plain const classes with no dependency, so a definition never
/// pulls in the analyzer. The generator side imports
/// `package:tom_om_generator_base/tom_om_generator_base.dart`, which exports
/// them too.
library;

export 'src/vocabulary.dart';
