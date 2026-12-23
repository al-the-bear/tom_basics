/// Rule scripts are read-only (part D4rt and DCli of workspace_tooling): a
/// rule script (`check(CheckContext c)`) that calls a DCli operation which
/// writes files or runs a process fails with the call named; step scripts
/// and `buildkit :dcli` scripts keep them. The guard sits in the bridges: the
/// interpreter the engine creates ([GuardedD4rt]) wraps each such function,
/// extension member and class member as the generated registration hands it
/// over, and the wrapper refuses the call while [ScriptGuard.readOnly] is
/// set.
library;

import 'package:tom_d4rt/d4rt.dart';

/// DCli's top-level functions that write files, run a process or change the
/// process (`run`, `start`, `fetch`, `replace`, ...).
const dcliWriteFunctions = {
  'backupFile',
  'copy',
  'copyTree',
  'createDir',
  'createSymLink',
  'createTempDir',
  'createTempFile',
  'delete',
  'deleteDir',
  'deleteSymlink',
  'fetch',
  'fetchMultiple',
  'fixTemplatePubspec',
  'move',
  'moveDir',
  'moveTree',
  'replace',
  'restoreFile',
  'run',
  'showEditor',
  'start',
  'startFromArgs',
  'touch',
  'withFileProtectionAsync',
  'withOpenFile',
  'withTempDirAsync',
};

/// DCli's extension members that write a file or run the string as a
/// command, by extension.
const dcliWriteExtensionMembers = {
  'StringAsProcess': {
    'append',
    'firstLine',
    'forEach',
    'lastLine',
    'parser',
    'run',
    'start',
    'toList',
    'toParagraph',
    'truncate',
    'write',
  },
};

/// DCli's classes whose members write files or run tools: every
/// constructor, static method and method of them is refused.
const dcliWriteClasses = {
  'DartProject',
  'DartScript',
  'DartSdk',
  'FileSync',
  'NamedLock',
  'PackedResource',
  'PubCache',
  'Remote',
  'Resources',
};

/// What a refused call throws; the interpreter reports its message with the
/// script's line.
class ReadOnlyScriptError extends Error {
  ReadOnlyScriptError(this.operation);

  /// The call, e.g. `copy` or `String.write`.
  final String operation;

  @override
  String toString() =>
      'a rule script is read-only: `$operation` writes files or runs a '
      'process (step scripts may call it)';
}

/// The guard's switch: set while a rule script runs.
abstract final class ScriptGuard {
  static bool readOnly = false;

  static void _check(String operation) {
    if (readOnly) throw ReadOnlyScriptError(operation);
  }
}

/// The interpreter the engine creates: it wraps DCli's write operations as
/// the bridges register them, so that [ScriptGuard.readOnly] refuses them.
class GuardedD4rt extends D4rt {
  GuardedD4rt();

  /// The guarded registrations, `<name>` or `<Extension>.<member>` or
  /// `<Class>`; what tests read.
  final Set<String> guarded = {};

  /// The libraries the DCli bridges register under: the barrel and its
  /// sub-package barrels (`dcli_core`, ...).
  static bool _isDcli(String library) =>
      library.startsWith('package:tom_dcli/') ||
      library.startsWith('package:dcli');

  @override
  void registertopLevelFunction(
    String? name,
    NativeFunctionImpl function,
    String library, {
    String? sourceUri,
    String? signature,
  }) {
    var wrapped = function;
    if (_isDcli(library) && dcliWriteFunctions.contains(name)) {
      guarded.add(name!);
      wrapped = (visitor, positional, named, typeArgs) {
        ScriptGuard._check(name);
        return function(visitor, positional, named, typeArgs);
      };
    }
    super.registertopLevelFunction(
      name,
      wrapped,
      library,
      sourceUri: sourceUri,
      signature: signature,
    );
  }

  @override
  void registerBridgedExtension(
    BridgedExtensionDefinition definition,
    String library, {
    String? sourceUri,
  }) {
    final members = _isDcli(library)
        ? dcliWriteExtensionMembers[definition.name]
        : null;
    if (members == null) {
      super.registerBridgedExtension(definition, library, sourceUri: sourceUri);
      return;
    }
    final on = definition.onTypeName;
    String what(String member) => '$on.$member';
    guarded.addAll([
      for (final m in members)
        if (definition.methods.containsKey(m) ||
            definition.getters.containsKey(m))
          '${definition.name}.$m',
    ]);
    super.registerBridgedExtension(
      BridgedExtensionDefinition(
        name: definition.name,
        onTypeName: definition.onTypeName,
        onTypeNullable: definition.onTypeNullable,
        setters: definition.setters,
        getters: {
          for (final e in definition.getters.entries)
            e.key: members.contains(e.key)
                ? (visitor, target) {
                    ScriptGuard._check(what(e.key));
                    return e.value(visitor, target);
                  }
                : e.value,
        },
        methods: {
          for (final e in definition.methods.entries)
            e.key: members.contains(e.key)
                ? (visitor, target, positional, named, typeArgs) {
                    ScriptGuard._check(what(e.key));
                    return e.value(
                      visitor,
                      target,
                      positional,
                      named,
                      typeArgs,
                    );
                  }
                : e.value,
        },
      ),
      library,
      sourceUri: sourceUri,
    );
  }

  @override
  void registerBridgedClassLazy(
    String name,
    Type nativeType,
    BridgedClass Function() thunk,
    String library, {
    String? sourceUri,
  }) {
    if (!_isDcli(library) || !dcliWriteClasses.contains(name)) {
      super.registerBridgedClassLazy(
        name,
        nativeType,
        thunk,
        library,
        sourceUri: sourceUri,
      );
      return;
    }
    guarded.add(name);
    super.registerBridgedClassLazy(
      name,
      nativeType,
      () {
        final c = thunk();
        c.constructors = {
          for (final e in c.constructors.entries)
            e.key: (visitor, positional, named) {
              ScriptGuard._check(e.key.isEmpty ? name : '$name.${e.key}');
              return e.value(visitor, positional, named);
            },
        };
        c.staticMethods = {
          for (final e in c.staticMethods.entries)
            e.key: (visitor, positional, named, typeArgs) {
              ScriptGuard._check('$name.${e.key}');
              return e.value(visitor, positional, named, typeArgs);
            },
        };
        c.methods = {
          for (final e in c.methods.entries)
            e.key: (visitor, target, positional, named, typeArgs) {
              ScriptGuard._check('$name.${e.key}');
              return e.value(visitor, target, positional, named, typeArgs);
            },
        };
        return c;
      },
      library,
      sourceUri: sourceUri,
    );
  }
}
