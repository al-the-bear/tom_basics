/// The D4rt part of the workspace tooling (DP-part-model-7): the
/// source-based interpreter `tom_d4rt` with the bridges of the scripting
/// facade, DCli and path; the engine each isolate keeps warm
/// ([ScriptEngine]); rules written as scripts ([ScriptRule],
/// [scriptRulesOf]); eval callbacks for conditions ([scriptConditions]);
/// and the pipeline step `d4rt <script>` ([d4rtStepHandler]).
///
/// Kept apart from `tom_aibuild_base.dart`, so a tool that only reads the
/// model does not load the interpreter.
library;

export 'scripting.dart';
export 'src/d4rt/script_engine.dart'
    show
        ScriptEngine,
        ScriptEngineExtension,
        ScriptException,
        ScriptHost,
        allowedScriptImports,
        checkScriptImports,
        checkScriptRequirements,
        combineScriptSources,
        compareVersions,
        evalHangLimit,
        evalTimeLimit,
        facadeTypes,
        scriptingLibrary,
        skewMessage;
export 'src/d4rt/script_guard.dart'
    show
        ReadOnlyScriptError,
        dcliWriteClasses,
        dcliWriteExtensionMembers,
        dcliWriteFunctions;
export 'src/d4rt/script_rules.dart'
    show ScriptRule, d4rtStepHandler, scriptConditions, scriptRulesOf;
