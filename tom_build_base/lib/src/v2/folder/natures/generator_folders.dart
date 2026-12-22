import '../fs_folder.dart';
import 'declared_natures.dart';

/// The generator natures: a project whose `buildkit.yaml` (or `build.yaml`)
/// configures one of the framework's code generators. They are declared
/// natures ([builtinNatureDeclarationsYaml], declared by tom_build_base on
/// behalf of `d4rtgen` and `reflectiongenerator`); the detector gives them
/// these types so code can also test for them by type.
///
/// A generator nature is always beside the project's language nature
/// (`dart_package`, `flutter`, ...): a D4rt or reflection package is a Dart
/// package too.

/// The declared nature `d4rt`: D4rt bridge generation is configured
/// (`buildkit.yaml` has a `d4rtgen:` section, the section `:d4rtgen`
/// reads).
class D4rtGeneratorFolder extends DeclaredNatureFolder {
  D4rtGeneratorFolder(super.fsFolder, super.declaration);

  /// Whether the folder has the nature `d4rt`, as declared for it
  /// ([NatureRegistry.forFolder]).
  static bool configuredIn(String dirPath) =>
      hasDeclaredNature(dirPath, 'd4rt');

  @override
  String toString() => 'D4rtGeneratorFolder($path)';
}

/// The declared nature `reflection`: reflection generation is configured
/// (`buildkit.yaml` has a `tom_reflection_generator:` or `tom_reflector:`
/// section, or `build.yaml` configures the `tom_reflection` builder, the
/// configuration the reflection generator reads when the buildkit section
/// is missing).
class ReflectionGeneratorFolder extends DeclaredNatureFolder {
  ReflectionGeneratorFolder(super.fsFolder, super.declaration);

  /// Whether the folder has the nature `reflection`, as declared for it.
  static bool configuredIn(String dirPath) =>
      hasDeclaredNature(dirPath, 'reflection');

  @override
  String toString() => 'ReflectionGeneratorFolder($path)';
}

/// The folder of a declared nature: the generator natures by their types,
/// any other as a [DeclaredNatureFolder].
DeclaredNatureFolder createDeclaredNatureFolder(
  FsFolder folder,
  NatureDeclaration declaration,
) => switch (declaration.name) {
  'd4rt' => D4rtGeneratorFolder(folder, declaration),
  'reflection' => ReflectionGeneratorFolder(folder, declaration),
  _ => DeclaredNatureFolder(folder, declaration),
};
