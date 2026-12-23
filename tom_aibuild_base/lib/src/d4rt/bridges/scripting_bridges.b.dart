// D4rt Bridge - Generated file, do not edit
// Sources: 2 files
// Generated: 2026-12-22T23:11:02.497847 by tom_d4rt_generator 1.81.0

// ignore_for_file: unused_import, deprecated_member_use, prefer_function_declarations_over_variables, implementation_imports, sort_child_properties_last, non_constant_identifier_names, avoid_function_literals_in_foreach_calls, invalid_use_of_protected_member, unnecessary_non_null_assertion, invalid_use_of_visible_for_testing_member, unnecessary_cast, unused_local_variable, no_leading_underscores_for_local_identifiers, prefer_is_empty, unnecessary_question_mark, unreachable_switch_case, unintended_html_in_doc_comment, empty_constructor_bodies, prefer_const_constructors_in_immutables, prefer_final_fields, unused_field, must_call_super, no_logic_in_create_state, use_key_in_widget_constructors, annotate_overrides, non_const_argument_for_const_parameter, unnecessary_import
// ignore_for_file: type=lint, strict_raw_type, inference_failure_on_instance_creation, inference_failure_on_function_invocation

import 'package:tom_d4rt/d4rt.dart';
import 'package:tom_d4rt/tom_d4rt.dart';
import 'dart:async';

import 'package:tom_aibuild_base/src/check/markdown.dart'
    as $tom_aibuild_base_1;
import 'package:tom_aibuild_base/src/check/rule.dart' as $tom_aibuild_base_2;
import 'package:tom_aibuild_base/src/check/snapshot.dart'
    as $tom_aibuild_base_3;
import 'package:tom_aibuild_base/src/d4rt/facade.dart' as $tom_aibuild_base_4;
import 'package:tom_aibuild_base/src/model/layout.dart' as $tom_aibuild_base_5;
import 'package:tom_aibuild_base/src/model/workspace_model.dart'
    as $tom_aibuild_base_6;

/// Bridge class for scripting module.
class ScriptingBridge {
  /// Returns all bridge class definitions.
  ///
  /// Eager — building every class. Prefer [bridgeClassThunks] +
  /// [bridgeClassTypes] for lazy registration (Step #17); this remains
  /// for diagnostics and callers that need the full list.
  static List<BridgedClass> bridgeClasses() {
    return [
      _createMarkdownHeadingBridge(),
      _createMarkdownLinkBridge(),
      _createMarkdownCodeBlockBridge(),
      _createMarkdownOutlineBridge(),
      _createScriptProjectBridge(),
      _createScriptWorkspaceBridge(),
      _createCheckContextBridge(),
      _createEvalContextBridge(),
      _createStepContextBridge(),
    ];
  }

  /// Returns deferred factory thunks keyed by class name.
  ///
  /// Each thunk builds one class's [BridgedClass] on demand. Plugs into
  /// the interpreter's lazy registry via [registerBridges] (Step #17).
  static Map<String, BridgedClass Function()> bridgeClassThunks() {
    return {
      'MarkdownHeading': _createMarkdownHeadingBridge,
      'MarkdownLink': _createMarkdownLinkBridge,
      'MarkdownCodeBlock': _createMarkdownCodeBlockBridge,
      'MarkdownOutline': _createMarkdownOutlineBridge,
      'ScriptProject': _createScriptProjectBridge,
      'ScriptWorkspace': _createScriptWorkspaceBridge,
      'CheckContext': _createCheckContextBridge,
      'EvalContext': _createEvalContextBridge,
      'StepContext': _createStepContextBridge,
    };
  }

  /// Returns native [Type]s keyed by class name, parallel to
  /// [bridgeClassThunks] (Step #17). Used to register the native-type
  /// lookup thunk without building the BridgedClass.
  static Map<String, Type> bridgeClassTypes() {
    return {
      'MarkdownHeading': $tom_aibuild_base_1.MarkdownHeading,
      'MarkdownLink': $tom_aibuild_base_1.MarkdownLink,
      'MarkdownCodeBlock': $tom_aibuild_base_1.MarkdownCodeBlock,
      'MarkdownOutline': $tom_aibuild_base_1.MarkdownOutline,
      'ScriptProject': $tom_aibuild_base_4.ScriptProject,
      'ScriptWorkspace': $tom_aibuild_base_4.ScriptWorkspace,
      'CheckContext': $tom_aibuild_base_4.CheckContext,
      'EvalContext': $tom_aibuild_base_4.EvalContext,
      'StepContext': $tom_aibuild_base_4.StepContext,
    };
  }

  /// Returns a map of class names to their canonical source URIs.
  ///
  /// Used for deduplication when the same class is exported through
  /// multiple barrels (e.g., tom_core_kernel and tom_core_server).
  static Map<String, String> classSourceUris() {
    return {
      'MarkdownHeading': 'package:tom_aibuild_base/src/check/markdown.dart',
      'MarkdownLink': 'package:tom_aibuild_base/src/check/markdown.dart',
      'MarkdownCodeBlock': 'package:tom_aibuild_base/src/check/markdown.dart',
      'MarkdownOutline': 'package:tom_aibuild_base/src/check/markdown.dart',
      'ScriptProject': 'package:tom_aibuild_base/src/d4rt/facade.dart',
      'ScriptWorkspace': 'package:tom_aibuild_base/src/d4rt/facade.dart',
      'CheckContext': 'package:tom_aibuild_base/src/d4rt/facade.dart',
      'EvalContext': 'package:tom_aibuild_base/src/d4rt/facade.dart',
      'StepContext': 'package:tom_aibuild_base/src/d4rt/facade.dart',
    };
  }

  /// Returns a map of class names to their flattened (transitive)
  /// native supertype names (superclasses, interfaces and mixins).
  ///
  /// Fed to `BridgedClass.registerSupertypes` so interpreted subclasses
  /// of bridged classes pass `is`/subtype checks against bridged
  /// ancestors and the interface-proxy supertype walk resolves up the
  /// chain.
  static Map<String, List<String>> classSupertypes() {
    return {};
  }

  /// Returns a map of type alias names to their target class names.
  ///
  /// Type aliases like `typedef MaterialStateProperty<T> = WidgetStateProperty<T>`
  /// are registered so that code using the alias name can resolve to the
  /// bridged class under its canonical name.
  static Map<String, String> classAliases() {
    return {};
  }

  /// Returns the list of function typedef names declared in this library.
  ///
  /// Function typedefs like `typedef VoidCallback = void Function()` are
  /// registered so that they can be used as type arguments in D4rt scripts.
  static List<String> functionTypedefs() {
    return [];
  }

  /// Positional arity of each function typedef in [functionTypedefs].
  static Map<String, ({int required, int max})> functionTypedefArity() {
    return {};
  }

  /// Returns all bridged enum definitions.
  static List<BridgedEnumDefinition> bridgedEnums() {
    return [];
  }

  /// Returns a map of enum names to their canonical source URIs.
  ///
  /// Used for deduplication when the same enum is exported through
  /// multiple barrels (e.g., tom_core_kernel and tom_core_server).
  static Map<String, String> enumSourceUris() {
    return {};
  }

  /// Returns all bridged extension definitions.
  static List<BridgedExtensionDefinition> bridgedExtensions() {
    return [];
  }

  /// Returns a map of extension identifiers to their canonical source URIs.
  static Map<String, String> extensionSourceUris() {
    return {};
  }

  /// GEN-107: Library re-exports declared by the bridged source
  /// libraries. Each tuple mirrors a Dart `export '…'` directive.
  /// Consumed by `registerBridges` via `D4rt.registerLibraryReExport`
  /// (mirrored on `D4rtRunner` in tom_d4rt_ast).
  static List<
    ({String source, String target, Set<String>? show, Set<String>? hide})
  >
  bridgeReExports() {
    return [
      (
        source: 'package:tom_aibuild_base/scripting.dart',
        target: 'package:tom_aibuild_base/src/check/markdown.dart',
        show: {
          'MarkdownCodeBlock',
          'MarkdownOutline',
          'MarkdownHeading',
          'MarkdownLink',
        },
        hide: null,
      ),
      (
        source: 'package:tom_aibuild_base/scripting.dart',
        target: 'package:tom_aibuild_base/src/d4rt/facade.dart',
        show: {
          'CheckContext',
          'EvalContext',
          'ScriptProject',
          'ScriptWorkspace',
          'StepContext',
        },
        hide: null,
      ),
    ];
  }

  /// Registers all bridges with an interpreter.
  ///
  /// [importPath] is the package import path that D4rt scripts will use
  /// to access these classes (e.g., 'package:my_package/my_package.dart').
  ///
  /// With [onlyOwnPackage] (a sub-package barrel, [subPackageBarrels]),
  /// only the declarations whose source is in [importPath]'s package are
  /// registered: a script importing that barrel sees what the package
  /// declares, not the whole module. (Without it, a module bridging one
  /// `package:characters` extension would put all of its classes under
  /// `package:characters/characters.dart`, which `widgets.dart` re-exports.)
  static void registerBridges(
    D4rt interpreter,
    String importPath, {
    bool onlyOwnPackage = false,
  }) {
    final String? ownPrefix = onlyOwnPackage
        ? 'package:${importPath.substring('package:'.length).split('/').first}/'
        : null;
    bool include(String? sourceUri) =>
        ownPrefix == null ||
        (sourceUri != null && sourceUri.startsWith(ownPrefix));
    // Step #17 — register deferred factory thunks (not pre-built
    // BridgedClass objects): a script touching N of the M classes
    // materializes ≈N (each thunk builds its class on first resolve).
    final classThunks = bridgeClassThunks();
    final classTypes = bridgeClassTypes();
    final classSources = classSourceUris();
    for (final entry in classThunks.entries) {
      if (!include(classSources[entry.key])) continue;
      interpreter.registerBridgedClassLazy(
        entry.key,
        classTypes[entry.key]!,
        entry.value,
        importPath,
        sourceUri: classSources[entry.key],
      );
    }

    // Register the flattened native supertype table so
    // interpreted subclasses pass subtype checks against bridged
    // ancestors. Idempotent — safe to call per barrel.
    BridgedClass.registerSupertypes(classSupertypes());

    // GEN-107: Register library re-exports
    for (final r in bridgeReExports()) {
      interpreter.registerLibraryReExport(
        r.source,
        r.target,
        show: r.show,
        hide: r.hide,
      );
    }
  }

  /// Returns a map of global function names to their native implementations.
  static Map<String, NativeFunctionImpl> globalFunctions() {
    return {};
  }

  /// Returns a map of global function names to their canonical source URIs.
  static Map<String, String> globalFunctionSourceUris() {
    return {};
  }

  /// Returns a map of global function names to their display signatures.
  static Map<String, String> globalFunctionSignatures() {
    return {};
  }

  /// Returns the list of canonical source library URIs.
  ///
  /// These are the actual source locations of all elements in this bridge,
  /// used for deduplication when the same libraries are exported through
  /// multiple barrels.
  static List<String> sourceLibraries() {
    return [
      'package:tom_aibuild_base/src/check/markdown.dart',
      'package:tom_aibuild_base/src/d4rt/facade.dart',
    ];
  }

  /// Returns the import statement needed for D4rt scripts.
  ///
  /// Use this in your D4rt initialization script to make all
  /// bridged classes available to scripts.
  static String getImportBlock() {
    return "import 'package:tom_aibuild_base/scripting.dart';";
  }

  /// Returns barrel import URIs for sub-packages discovered through re-exports.
  ///
  /// When a module follows re-exports into sub-packages (e.g., dcli re-exports
  /// dcli_core), D4rt scripts may import those sub-packages directly.
  /// These barrels need to be registered with the interpreter separately
  /// so that module resolution finds content for those URIs.
  static List<String> subPackageBarrels() {
    return [];
  }
}

// =============================================================================
// MarkdownHeading Bridge
// =============================================================================

BridgedClass _createMarkdownHeadingBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_1.MarkdownHeading,
    name: 'MarkdownHeading',
    isAssignable: (v) => v is $tom_aibuild_base_1.MarkdownHeading,
    constructors: {
      '': (visitor, positional, named) {
        D4.requireMinArgs(positional, 3, 'MarkdownHeading');
        final level = D4.getRequiredArg<int>(
          positional,
          0,
          'level',
          'MarkdownHeading',
        );
        final text = D4.getRequiredArg<String>(
          positional,
          1,
          'text',
          'MarkdownHeading',
        );
        final line = D4.getRequiredArg<int>(
          positional,
          2,
          'line',
          'MarkdownHeading',
        );
        return $tom_aibuild_base_1.MarkdownHeading(level, text, line);
      },
    },
    getters: {
      'level': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownHeading>(
            target,
            'MarkdownHeading',
          )
          .level,
      'text': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownHeading>(
            target,
            'MarkdownHeading',
          )
          .text,
      'line': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownHeading>(
            target,
            'MarkdownHeading',
          )
          .line,
      'anchor': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownHeading>(
            target,
            'MarkdownHeading',
          )
          .anchor,
    },
    methods: {
      'toString': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_1.MarkdownHeading>(
          target,
          'MarkdownHeading',
        );
        return t.toString();
      },
    },
    constructorSignatures: {
      '': 'MarkdownHeading(int level, String text, int line)',
    },
    methodSignatures: {'toString': 'String toString()'},
    getterSignatures: {
      'level': 'int get level',
      'text': 'String get text',
      'line': 'int get line',
      'anchor': 'String get anchor',
    },
  );
}

// =============================================================================
// MarkdownLink Bridge
// =============================================================================

BridgedClass _createMarkdownLinkBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_1.MarkdownLink,
    name: 'MarkdownLink',
    isAssignable: (v) => v is $tom_aibuild_base_1.MarkdownLink,
    constructors: {
      '': (visitor, positional, named) {
        D4.requireMinArgs(positional, 3, 'MarkdownLink');
        final text = D4.getRequiredArg<String>(
          positional,
          0,
          'text',
          'MarkdownLink',
        );
        final target_ = D4.getRequiredArg<String>(
          positional,
          1,
          'target',
          'MarkdownLink',
        );
        final line = D4.getRequiredArg<int>(
          positional,
          2,
          'line',
          'MarkdownLink',
        );
        final image = D4.getNamedArgWithDefault<bool>(named, 'image', false);
        return $tom_aibuild_base_1.MarkdownLink(
          text,
          target_,
          line,
          image: image,
        );
      },
    },
    getters: {
      'text': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .text,
      'target': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .target,
      'line': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .line,
      'image': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .image,
      'isExternal': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .isExternal,
      'path': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .path,
      'anchor': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownLink>(
            target,
            'MarkdownLink',
          )
          .anchor,
    },
    methods: {
      'toString': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_1.MarkdownLink>(
          target,
          'MarkdownLink',
        );
        return t.toString();
      },
    },
    constructorSignatures: {
      '': 'MarkdownLink(String text, String target, int line, {bool image = false})',
    },
    methodSignatures: {'toString': 'String toString()'},
    getterSignatures: {
      'text': 'String get text',
      'target': 'String get target',
      'line': 'int get line',
      'image': 'bool get image',
      'isExternal': 'bool get isExternal',
      'path': 'String get path',
      'anchor': 'String? get anchor',
    },
  );
}

// =============================================================================
// MarkdownCodeBlock Bridge
// =============================================================================

BridgedClass _createMarkdownCodeBlockBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_1.MarkdownCodeBlock,
    name: 'MarkdownCodeBlock',
    isAssignable: (v) => v is $tom_aibuild_base_1.MarkdownCodeBlock,
    constructors: {
      '': (visitor, positional, named) {
        D4.requireMinArgs(positional, 3, 'MarkdownCodeBlock');
        final language = D4.getRequiredArg<String>(
          positional,
          0,
          'language',
          'MarkdownCodeBlock',
        );
        final text = D4.getRequiredArg<String>(
          positional,
          1,
          'text',
          'MarkdownCodeBlock',
        );
        final line = D4.getRequiredArg<int>(
          positional,
          2,
          'line',
          'MarkdownCodeBlock',
        );
        return $tom_aibuild_base_1.MarkdownCodeBlock(language, text, line);
      },
    },
    getters: {
      'language': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownCodeBlock>(
            target,
            'MarkdownCodeBlock',
          )
          .language,
      'text': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownCodeBlock>(
            target,
            'MarkdownCodeBlock',
          )
          .text,
      'line': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownCodeBlock>(
            target,
            'MarkdownCodeBlock',
          )
          .line,
    },
    methods: {
      'toString': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_1.MarkdownCodeBlock>(
          target,
          'MarkdownCodeBlock',
        );
        return t.toString();
      },
    },
    constructorSignatures: {
      '': 'MarkdownCodeBlock(String language, String text, int line)',
    },
    methodSignatures: {'toString': 'String toString()'},
    getterSignatures: {
      'language': 'String get language',
      'text': 'String get text',
      'line': 'int get line',
    },
  );
}

// =============================================================================
// MarkdownOutline Bridge
// =============================================================================

BridgedClass _createMarkdownOutlineBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_1.MarkdownOutline,
    name: 'MarkdownOutline',
    isAssignable: (v) => v is $tom_aibuild_base_1.MarkdownOutline,
    constructors: {
      '': (visitor, positional, named) {
        D4.requireMinArgs(positional, 3, 'MarkdownOutline');
        if (positional.isEmpty) {
          throw ArgumentError(
            'MarkdownOutline: Missing required argument "headings" at position 0',
          );
        }
        final headings = D4.coerceList<$tom_aibuild_base_1.MarkdownHeading>(
          positional[0],
          'headings',
        );
        if (positional.length <= 1) {
          throw ArgumentError(
            'MarkdownOutline: Missing required argument "links" at position 1',
          );
        }
        final links = D4.coerceList<$tom_aibuild_base_1.MarkdownLink>(
          positional[1],
          'links',
        );
        if (positional.length <= 2) {
          throw ArgumentError(
            'MarkdownOutline: Missing required argument "codeBlocks" at position 2',
          );
        }
        final codeBlocks = D4.coerceList<$tom_aibuild_base_1.MarkdownCodeBlock>(
          positional[2],
          'codeBlocks',
        );
        return $tom_aibuild_base_1.MarkdownOutline(headings, links, codeBlocks);
      },
    },
    getters: {
      'headings': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownOutline>(
            target,
            'MarkdownOutline',
          )
          .headings,
      'links': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownOutline>(
            target,
            'MarkdownOutline',
          )
          .links,
      'codeBlocks': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownOutline>(
            target,
            'MarkdownOutline',
          )
          .codeBlocks,
      'anchors': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_1.MarkdownOutline>(
            target,
            'MarkdownOutline',
          )
          .anchors,
    },
    methods: {
      'heading': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_1.MarkdownOutline>(
          target,
          'MarkdownOutline',
        );
        D4.requireMinArgs(positional, 1, 'heading');
        final text = D4.getRequiredArg<String>(
          positional,
          0,
          'text',
          'heading',
        );
        return t.heading(text);
      },
    },
    staticMethods: {
      'parse': (visitor, positional, named, typeArgs) {
        D4.requireMinArgs(positional, 1, 'parse');
        final source = D4.getRequiredArg<String>(
          positional,
          0,
          'source',
          'parse',
        );
        return $tom_aibuild_base_1.MarkdownOutline.parse(source);
      },
    },
    constructorSignatures: {
      '': 'MarkdownOutline(List<MarkdownHeading> headings, List<MarkdownLink> links, List<MarkdownCodeBlock> codeBlocks)',
    },
    methodSignatures: {'heading': 'MarkdownHeading? heading(String text)'},
    getterSignatures: {
      'headings': 'List<MarkdownHeading> get headings',
      'links': 'List<MarkdownLink> get links',
      'codeBlocks': 'List<MarkdownCodeBlock> get codeBlocks',
      'anchors': 'Set<String> get anchors',
    },
    staticMethodSignatures: {'parse': 'MarkdownOutline parse(String source)'},
  );
}

// =============================================================================
// ScriptProject Bridge
// =============================================================================

BridgedClass _createScriptProjectBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_4.ScriptProject,
    name: 'ScriptProject',
    isAssignable: (v) => v is $tom_aibuild_base_4.ScriptProject,
    constructors: {
      '': (visitor, positional, named) {
        final id = D4.getRequiredNamedArg<String>(named, 'id', 'ScriptProject');
        final name = D4.getRequiredNamedArg<String>(
          named,
          'name',
          'ScriptProject',
        );
        final path = D4.getRequiredNamedArg<String>(
          named,
          'path',
          'ScriptProject',
        );
        final folder = D4.getRequiredNamedArg<String>(
          named,
          'folder',
          'ScriptProject',
        );
        final language = D4.getNamedArgWithDefault<String>(
          named,
          'language',
          '',
        );
        final primaryNature = D4.getNamedArgWithDefault<String>(
          named,
          'primaryNature',
          '',
        );
        final natures = named.containsKey('natures') && named['natures'] != null
            ? D4.coerceList<String>(named['natures'], 'natures')
            : const <String>[];
        final version = D4.getOptionalNamedArg<String?>(named, 'version');
        final description = D4.getOptionalNamedArg<String?>(
          named,
          'description',
        );
        final repository = D4.getOptionalNamedArg<String?>(named, 'repository');
        return $tom_aibuild_base_4.ScriptProject(
          id: id,
          name: name,
          path: path,
          folder: folder,
          language: language,
          primaryNature: primaryNature,
          natures: natures,
          version: version,
          description: description,
          repository: repository,
        );
      },
      'of': (visitor, positional, named) {
        D4.requireMinArgs(positional, 1, 'ScriptProject');
        final project = D4.getRequiredArg<$tom_aibuild_base_5.Project>(
          positional,
          0,
          'project',
          'ScriptProject',
        );
        return $tom_aibuild_base_4.ScriptProject.of(project);
      },
    },
    getters: {
      'id': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .id,
      'name': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .name,
      'path': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .path,
      'folder': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .folder,
      'language': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .language,
      'primaryNature': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .primaryNature,
      'natures': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .natures,
      'version': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .version,
      'description': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .description,
      'repository': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptProject>(
            target,
            'ScriptProject',
          )
          .repository,
    },
    methods: {
      'hasNature': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.ScriptProject>(
          target,
          'ScriptProject',
        );
        D4.requireMinArgs(positional, 1, 'hasNature');
        final nature = D4.getRequiredArg<String>(
          positional,
          0,
          'nature',
          'hasNature',
        );
        return t.hasNature(nature);
      },
      'toString': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.ScriptProject>(
          target,
          'ScriptProject',
        );
        return t.toString();
      },
    },
    constructorSignatures: {
      '': 'ScriptProject({required String id, required String name, required String path, required String folder, String language = \'\', String primaryNature = \'\', List<String> natures = const [], String? version, String? description, String? repository})',
      'of': 'factory ScriptProject.of(Project project)',
    },
    methodSignatures: {
      'hasNature': 'bool hasNature(String nature)',
      'toString': 'String toString()',
    },
    getterSignatures: {
      'id': 'String get id',
      'name': 'String get name',
      'path': 'String get path',
      'folder': 'String get folder',
      'language': 'String get language',
      'primaryNature': 'String get primaryNature',
      'natures': 'List<String> get natures',
      'version': 'String? get version',
      'description': 'String? get description',
      'repository': 'String? get repository',
    },
  );
}

// =============================================================================
// ScriptWorkspace Bridge
// =============================================================================

BridgedClass _createScriptWorkspaceBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_4.ScriptWorkspace,
    name: 'ScriptWorkspace',
    isAssignable: (v) => v is $tom_aibuild_base_4.ScriptWorkspace,
    constructors: {
      '': (visitor, positional, named) {
        final root = D4.getRequiredNamedArg<String>(
          named,
          'root',
          'ScriptWorkspace',
        );
        final folder = D4.getRequiredNamedArg<String>(
          named,
          'folder',
          'ScriptWorkspace',
        );
        if (!named.containsKey('projects') || named['projects'] == null) {
          throw ArgumentError(
            'ScriptWorkspace: Missing required named argument "projects"',
          );
        }
        final projects = D4.coerceList<$tom_aibuild_base_4.ScriptProject>(
          named['projects'],
          'projects',
        );
        return $tom_aibuild_base_4.ScriptWorkspace(
          root: root,
          folder: folder,
          projects: projects,
        );
      },
      'of': (visitor, positional, named) {
        D4.requireMinArgs(positional, 1, 'ScriptWorkspace');
        final model = D4.getRequiredArg<$tom_aibuild_base_6.WorkspaceModel>(
          positional,
          0,
          'model',
          'ScriptWorkspace',
        );
        return $tom_aibuild_base_4.ScriptWorkspace.of(model);
      },
    },
    getters: {
      'root': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptWorkspace>(
            target,
            'ScriptWorkspace',
          )
          .root,
      'folder': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptWorkspace>(
            target,
            'ScriptWorkspace',
          )
          .folder,
      'projects': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.ScriptWorkspace>(
            target,
            'ScriptWorkspace',
          )
          .projects,
    },
    methods: {
      'project': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.ScriptWorkspace>(
          target,
          'ScriptWorkspace',
        );
        D4.requireMinArgs(positional, 1, 'project');
        final idOrPath = D4.getRequiredArg<String>(
          positional,
          0,
          'idOrPath',
          'project',
        );
        return t.project(idOrPath);
      },
      'withNature': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.ScriptWorkspace>(
          target,
          'ScriptWorkspace',
        );
        D4.requireMinArgs(positional, 1, 'withNature');
        final nature = D4.getRequiredArg<String>(
          positional,
          0,
          'nature',
          'withNature',
        );
        return t.withNature(nature);
      },
    },
    constructorSignatures: {
      '': 'ScriptWorkspace({required String root, required String folder, required List<ScriptProject> projects})',
      'of': 'factory ScriptWorkspace.of(WorkspaceModel model)',
    },
    methodSignatures: {
      'project': 'ScriptProject? project(String idOrPath)',
      'withNature': 'List<ScriptProject> withNature(String nature)',
    },
    getterSignatures: {
      'root': 'String get root',
      'folder': 'String get folder',
      'projects': 'List<ScriptProject> get projects',
    },
  );
}

// =============================================================================
// CheckContext Bridge
// =============================================================================

BridgedClass _createCheckContextBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_4.CheckContext,
    name: 'CheckContext',
    isAssignable: (v) => v is $tom_aibuild_base_4.CheckContext,
    constructors: {
      '': (visitor, positional, named) {
        D4.requireMinArgs(positional, 3, 'CheckContext');
        final scope = D4.getRequiredArg<$tom_aibuild_base_2.RuleScope>(
          positional,
          0,
          '_scope',
          'CheckContext',
        );
        final snapshot = D4.getRequiredArg<$tom_aibuild_base_3.ScopeSnapshot>(
          positional,
          1,
          '_snapshot',
          'CheckContext',
        );
        if (positional.length <= 2) {
          throw ArgumentError(
            'CheckContext: Missing required argument "parameters" at position 2',
          );
        }
        final parameters = D4.coerceMap<String, Object?>(
          positional[2],
          'parameters',
        );
        final project = D4
            .getOptionalNamedArg<$tom_aibuild_base_4.ScriptProject?>(
              named,
              'project',
            );
        return $tom_aibuild_base_4.CheckContext(
          scope,
          snapshot,
          parameters,
          project: project,
        );
      },
    },
    getters: {
      'parameters': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.CheckContext>(
            target,
            'CheckContext',
          )
          .parameters,
      'project': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.CheckContext>(
            target,
            'CheckContext',
          )
          .project,
      'scope': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.CheckContext>(
            target,
            'CheckContext',
          )
          .scope,
      'folder': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.CheckContext>(
            target,
            'CheckContext',
          )
          .folder,
      'findingCount': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.CheckContext>(
            target,
            'CheckContext',
          )
          .findingCount,
    },
    methods: {
      'files': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        final glob = D4.getOptionalArgWithDefault<String>(
          positional,
          0,
          'glob',
          '**',
        );
        return t.files(glob);
      },
      'exists': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 1, 'exists');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'exists');
        return t.exists(path);
      },
      'text': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 1, 'text');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'text');
        return t.text(path);
      },
      'lines': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 1, 'lines');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'lines');
        return t.lines(path);
      },
      'yaml': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 1, 'yaml');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'yaml');
        return t.yaml(path);
      },
      'section': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 2, 'section');
        final path = D4.getRequiredArg<String>(
          positional,
          0,
          'path',
          'section',
        );
        final heading = D4.getRequiredArg<String>(
          positional,
          1,
          'heading',
          'section',
        );
        return t.section(path, heading);
      },
      'markdown': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 1, 'markdown');
        final path = D4.getRequiredArg<String>(
          positional,
          0,
          'path',
          'markdown',
        );
        return t.markdown(path);
      },
      'lineOf': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 2, 'lineOf');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'lineOf');
        final needle = D4.getRequiredArg<String>(
          positional,
          1,
          'needle',
          'lineOf',
        );
        return t.lineOf(path, needle);
      },
      'finding': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        D4.requireMinArgs(positional, 2, 'finding');
        final code = D4.getRequiredArg<String>(
          positional,
          0,
          'code',
          'finding',
        );
        final message = D4.getRequiredArg<String>(
          positional,
          1,
          'message',
          'finding',
        );
        final file = D4.getOptionalNamedArg<String?>(named, 'file');
        final line = D4.getOptionalNamedArg<int?>(named, 'line');
        final evidence = D4.getOptionalNamedArg<String?>(named, 'evidence');
        t.finding(code, message, file: file, line: line, evidence: evidence);
        return null;
      },
      'takeFindings': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.CheckContext>(
          target,
          'CheckContext',
        );
        return t.takeFindings();
      },
    },
    constructorSignatures: {
      '': 'CheckContext(RuleScope _scope, ScopeSnapshot _snapshot, Map<String, Object?> parameters, {ScriptProject? project})',
    },
    methodSignatures: {
      'files': 'List<String> files([String glob = \'**\'])',
      'exists': 'bool exists(String path)',
      'text': 'String? text(String path)',
      'lines': 'List<String> lines(String path)',
      'yaml': 'Object? yaml(String path)',
      'section': 'String? section(String path, String heading)',
      'markdown': 'MarkdownOutline? markdown(String path)',
      'lineOf': 'int? lineOf(String path, String needle)',
      'finding':
          'void finding(String code, String message, {String? file, int? line, String? evidence})',
      'takeFindings': 'List<RuleFinding> takeFindings()',
    },
    getterSignatures: {
      'parameters': 'Map<String, Object?> get parameters',
      'project': 'ScriptProject? get project',
      'scope': 'String get scope',
      'folder': 'String get folder',
      'findingCount': 'int get findingCount',
    },
  );
}

// =============================================================================
// EvalContext Bridge
// =============================================================================

BridgedClass _createEvalContextBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_4.EvalContext,
    name: 'EvalContext',
    isAssignable: (v) => v is $tom_aibuild_base_4.EvalContext,
    constructors: {
      '': (visitor, positional, named) {
        final folder = D4.getRequiredNamedArg<String>(
          named,
          'folder',
          'EvalContext',
        );
        final project = D4
            .getOptionalNamedArg<$tom_aibuild_base_4.ScriptProject?>(
              named,
              'project',
            );
        final env = D4.coerceMapOrNull<String, String>(named['env'], 'env');
        return $tom_aibuild_base_4.EvalContext(
          folder: folder,
          project: project,
          env: env,
        );
      },
    },
    getters: {
      'folder': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.EvalContext>(
            target,
            'EvalContext',
          )
          .folder,
      'project': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.EvalContext>(
            target,
            'EvalContext',
          )
          .project,
      'env': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.EvalContext>(
            target,
            'EvalContext',
          )
          .env,
    },
    methods: {
      'tool': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.EvalContext>(
          target,
          'EvalContext',
        );
        D4.requireMinArgs(positional, 1, 'tool');
        final name = D4.getRequiredArg<String>(positional, 0, 'name', 'tool');
        return t.tool(name);
      },
      'exists': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.EvalContext>(
          target,
          'EvalContext',
        );
        D4.requireMinArgs(positional, 1, 'exists');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'exists');
        return t.exists(path);
      },
      'succeeds': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.EvalContext>(
          target,
          'EvalContext',
        );
        D4.requireMinArgs(positional, 1, 'succeeds');
        final command = D4.getRequiredArg<String>(
          positional,
          0,
          'command',
          'succeeds',
        );
        final args = positional.length > 1 && positional[1] != null
            ? D4.coerceList<String>(positional[1], 'args')
            : const <String>[];
        return t.succeeds(command, args);
      },
    },
    constructorSignatures: {
      '': 'EvalContext({required String folder, ScriptProject? project, Map<String, String>? env})',
    },
    methodSignatures: {
      'tool': 'bool tool(String name)',
      'exists': 'bool exists(String path)',
      'succeeds':
          'bool succeeds(String command, [List<String> args = const []])',
    },
    getterSignatures: {
      'folder': 'String get folder',
      'project': 'ScriptProject? get project',
      'env': 'Map<String, String> get env',
    },
  );
}

// =============================================================================
// StepContext Bridge
// =============================================================================

BridgedClass _createStepContextBridge() {
  return BridgedClass(
    nativeType: $tom_aibuild_base_4.StepContext,
    name: 'StepContext',
    isAssignable: (v) => v is $tom_aibuild_base_4.StepContext,
    constructors: {
      '': (visitor, positional, named) {
        final workspace = D4
            .getRequiredNamedArg<$tom_aibuild_base_4.ScriptWorkspace>(
              named,
              'workspace',
              'StepContext',
            );
        final folder = D4.getRequiredNamedArg<String>(
          named,
          'folder',
          'StepContext',
        );
        final args = named.containsKey('args') && named['args'] != null
            ? D4.coerceList<String>(named['args'], 'args')
            : const <String>[];
        final output = D4.getOptionalNamedArg<StringSink?>(named, 'output');
        return $tom_aibuild_base_4.StepContext(
          workspace: workspace,
          folder: folder,
          args: args,
          output: output,
        );
      },
    },
    getters: {
      'workspace': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.StepContext>(
            target,
            'StepContext',
          )
          .workspace,
      'folder': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.StepContext>(
            target,
            'StepContext',
          )
          .folder,
      'args': (visitor, target) => D4
          .validateTarget<$tom_aibuild_base_4.StepContext>(
            target,
            'StepContext',
          )
          .args,
    },
    methods: {
      'log': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.StepContext>(
          target,
          'StepContext',
        );
        D4.requireMinArgs(positional, 1, 'log');
        final message = D4.getRequiredArg<String>(
          positional,
          0,
          'message',
          'log',
        );
        t.log(message);
        return null;
      },
      'write': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.StepContext>(
          target,
          'StepContext',
        );
        D4.requireMinArgs(positional, 2, 'write');
        final path = D4.getRequiredArg<String>(positional, 0, 'path', 'write');
        final text = D4.getRequiredArg<String>(positional, 1, 'text', 'write');
        return t.write(path, text);
      },
      'tool': (visitor, target, positional, named, typeArgs) {
        final t = D4.validateTarget<$tom_aibuild_base_4.StepContext>(
          target,
          'StepContext',
        );
        D4.requireMinArgs(positional, 2, 'tool');
        final name = D4.getRequiredArg<String>(positional, 0, 'name', 'tool');
        if (positional.length <= 1) {
          throw ArgumentError(
            'tool: Missing required argument "args" at position 1',
          );
        }
        final args = D4.coerceList<String>(positional[1], 'args');
        return t.tool(name, args);
      },
    },
    constructorSignatures: {
      '': 'StepContext({required ScriptWorkspace workspace, required String folder, List<String> args = const [], StringSink? output})',
    },
    methodSignatures: {
      'log': 'void log(String message)',
      'write': 'bool write(String path, String text)',
      'tool': 'Future<int> tool(String name, List<String> args)',
    },
    getterSignatures: {
      'workspace': 'ScriptWorkspace get workspace',
      'folder': 'String get folder',
      'args': 'List<String> get args',
    },
  );
}
