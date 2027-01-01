/// The workspace model of the Tom build tools: the root, the workspace
/// folders, the repositories, the projects and the AI state of a Tom
/// workspace, discovered in one pass on tom_build_base's readers
/// ([WorkspaceModel.discover]).
///
/// This library holds the model, its typed configuration (with the schema
/// declarations the build files' JSON schemas are written from) and the rule
/// types; it imports neither D4rt, DCli nor the analyzer. The D4rt part is the library
/// `package:tom_aibuild_base/d4rt.dart`.
library;

export 'src/ai/ai_state.dart' show AiState;
export 'src/ai/document.dart'
    show DocSpecHeader, MarkdownDocument, docSpecHeaderOf;
export 'src/ai/fleet.dart' show FleetHost, FleetSetup;
export 'src/ai/quest.dart' show Quest, QuestProduct, QuestTodoFile, QuestType;
export 'src/check/builtin_rules.dart' show builtinRules;
export 'src/check/check_runner.dart'
    show
        CheckOptions,
        CheckRun,
        CheckRunner,
        CheckSelection,
        ConditionEvaluator;
export 'src/check/rule.dart'
    show
        CheckRule,
        RuleCannotRun,
        RuleContext,
        RuleFinding,
        RuleFixResult,
        RuleInputs,
        RuleParameter,
        RuleRunClass,
        RuleScope,
        RuleTarget,
        StagedUse;
export 'src/check/rules/ai/ai_layout.dart' show AiLayoutRule;
export 'src/check/rules/ai/commit_scope.dart' show AiCommitScopeRule;
export 'src/check/rules/ai/corpus.dart'
    show AiCorpus, AiFinding, TodoParseError, parseTodoYaml, todosOf;
export 'src/check/rules/ai/document_claims.dart' show AiQuotationsRule;
export 'src/check/rules/ai/quest_records.dart' show AiQuestRecordsRule;
export 'src/check/rules/ai/todo_artefacts.dart' show AiArtefactsRule;
export 'src/check/rules/ai/todo_blocking.dart' show AiBlockingRule;
export 'src/check/rules/ai/todo_claims.dart' show AiClaimsRule, repairHeader;
export 'src/check/rules/ai/todo_dispatch.dart' show AiDispatchRule, resetStatus;
export 'src/check/rules/ai/todo_ownership.dart' show AiOwnershipRule;
export 'src/check/rules/ai/todo_references.dart' show AiReferencesRule;
export 'src/check/rules/ai/todo_release.dart'
    show AiReleasesAdvisoryRule, AiReleasesRule;
export 'src/check/rules/ai/todo_scope.dart' show AiScopeRule;
export 'src/check/rules/ai/todo_schema_guard.dart'
    show AiCommitGuardAdvisoryRule, AiCommitGuardRule;
export 'src/check/rules/ai/todo_shape.dart' show AiShapeRule;
export 'src/check/rules/schemas_fresh_rule.dart'
    show SchemasFreshRule, schemaFilePaths;
export 'src/check/rules/dart_analyze_rule.dart'
    show DartAnalyzeRule, parseMachineLine;
export 'src/check/rules/dart_format_rule.dart'
    show
        DartFormatPackageRule,
        DartFormatRule,
        defaultFormatDirectories,
        defaultFormatExcludes,
        formatFindings;
export 'src/check/rules/generated_fresh_rule.dart' show GeneratedFreshRule;
export 'src/check/rules/dartdoc_references_rule.dart'
    show
        DartdocReferencesRule,
        docPackageUris,
        generatedDartSuffixes,
        isGeneratedDart,
        privateCodeIdentifiers,
        privateDocReferences,
        suppressedDocLines;
export 'src/check/rules/vanished_names_rule.dart'
    show
        VanishedNamesRule,
        codeNames,
        codeWords,
        declaredTypes,
        judgePublic,
        pastFramedNames,
        publicReferences;
export 'src/check/rules/link_rules.dart'
    show
        AbsoluteLinkRule,
        AnchorLinkRule,
        DeadLinkRule,
        GuidelineLinkRule,
        LinkFault,
        LinkKind,
        LinkRule,
        ReferenceLinkRule,
        danglingReferences,
        defaultLinkExcludes,
        documentAnchors,
        linkRules,
        markdownLinks,
        notClonedRepositories;
export 'src/check/markdown_links.dart';
export 'src/check/rules/api_name_claims.dart'
    show
        DeniedClaim,
        MemberFault,
        blankHistory,
        cellMember,
        deniedClaims,
        familyOf,
        globFiles,
        isRecordDocument,
        memberTableFaults,
        tableCells;
export 'src/check/apidocs/api_summary_check.dart'
    show
        ApiSummaryFinding,
        ApiSummaryReport,
        apiSummaryFilesOf,
        checkApiSummary,
        kApiSummaryDir;
export 'src/check/apidocs/api_reference_modules.dart'
    show
        ApiModuleLayout,
        ApiReferenceFinding,
        ApiReferencePackage,
        abbreviatedEntries,
        checkApiReferenceModules,
        memberNameOf,
        sourceListOf,
        withoutBlockComments;
export 'src/check/apidocs/api_reference_writer.dart'
    show fillApiReference, furtherMembersHeading;
export 'src/check/apidocs/api_signatures.dart' show Tally, checkApiSignatures;
export 'src/check/apidocs/exported_api.dart'
    show ExportedSymbol, exportedSymbolsOf, exportedTopLevelOf;
export 'src/check/rules/api_signatures_rule.dart' show ApiSignaturesRule;
export 'src/check/rules/api_summary_rule.dart' show ApiSummaryRule;
export 'src/check/rules/attributions_rule.dart' show AttributionsRule;
export 'src/check/rules/section_refs_rule.dart' show SectionRefsRule;
export 'src/check/rules/source_paths_rule.dart' show SourcePathsRule;
export 'src/check/rules/line_citations_rule.dart' show LineCitationsRule;
export 'src/check/rules/toc_rule.dart' show TocRule;
export 'src/check/rules/svg_wellformed_rule.dart' show SvgWellformedRule;
export 'src/check/rules/readme_status_rule.dart' show ReadmeStatusRule;
export 'src/check/rules/pubspec_boilerplate_rule.dart'
    show PubspecBoilerplateRule;
export 'src/check/rules/dartdoc_build_rule.dart' show DartdocBuildRule;
export 'src/check/rules/generated_analyze_rule.dart' show GeneratedAnalyzeRule;
export 'src/check/rules/dart_compiles_rule.dart' show DartCompilesRule;
export 'src/check/rules/shipped_imports_rule.dart' show ShippedImportsRule;
export 'src/check/rules/dartdoc_coverage_rule.dart'
    show DartdocCoverageRule, DocCoverage, measureDocCoverage;
export 'src/check/rules/shipped_paths_rule.dart'
    show
        EscapingPathLiteral,
        ShippedPathsRule,
        defaultShippedScriptDirs,
        findEscapingPathLiterals,
        notAPathMarker;
export 'src/check/citations/citation_coverage.dart';
export 'src/check/citations/register_ids.dart';
export 'src/check/citations/section_citations.dart';
export 'src/check/citations/todo_citations.dart';
export 'src/check/rules/citation_rules.dart'
    show RegisterIdsRule, TodoCitationsRule;
export 'src/check/rules/cli_options_rule.dart'
    show CliOptionsRule, cliTableRows, declaredCliCommands;
export 'src/check/rules/duplicated_doc_lines_rule.dart'
    show
        DuplicatedDocLinesRule,
        docCommentLines,
        docLineMinLength,
        readDocLineBaseline;
export 'src/check/rules/bundled_copies_rule.dart' show BundledCopiesRule;
export 'src/check/rules/release_set_rules.dart'
    show ReleaseArchiveIgnoresRule, ReleaseClosureRule, ReleaseDriftRule;
export 'src/check/release/release_closure.dart';
export 'src/check/release/release_drift.dart';
export 'src/check/release/pub_archive_ignores.dart';
export 'src/check/rules/downstream_rule.dart' show DownstreamRule;
export 'src/check/rules/dart_blocks_rule.dart' show DartBlocksRule;
export 'src/check/rules/dart_samples_rule.dart' show DartSamplesRule;
export 'src/check/rules/doc_inventory_rules.dart'
    show
        ClassInventoryRegion,
        ClassInventoryRule,
        DependenciesRule,
        KindsRule,
        ModuleDependenciesRule,
        OverviewTypesRule,
        TestInventoryRule;
export 'src/check/rules/doc_inventory_support.dart'
    show DeclarationKinds, declarationOf, moduleSource, packageNamed;
export 'src/check/rules/error_keys_rule.dart' show ErrorKeysRule;
export 'src/check/rules/api_names_rule.dart'
    show
        ApiNamesRule,
        apiNamesOf,
        documentFiles,
        enumValues,
        jsonValues,
        tableColumn;
export 'src/check/rules/dart_type_index.dart'
    show DartTypeIndex, DartTypeInfo, maskLiterals, sdkLibraryRoot;
export 'src/check/rules/config_reference_rule.dart'
    show
        ConfigReferenceRule,
        documentedVariables,
        environmentNamesIn,
        inSpans,
        screamingSnake;
export 'src/check/rules/doc_queries.dart'
    show
        DocMarker,
        QueryBase,
        QueryException,
        docMarkers,
        markdownTable,
        regionItems,
        runQuery;
export 'src/check/rules/marker_rules.dart'
    show DocsFiguresRule, DocsIndexRule, statedFigure;
export 'src/check/rules/prerequisites_rule.dart'
    show
        DocsPrerequisitesRule,
        declaredSecretVariables,
        isSecretShaped,
        secretInstructions;
export 'src/check/rules/current_state_rules.dart'
    show
        DocsAsIsRule,
        DocsNoAiCitationsRule,
        asIsFault,
        defaultKnownCaps,
        defaultKnownStems,
        defaultRuntimeNames,
        defaultShippedRoots,
        definedIds,
        proseLines,
        questDocumentNames,
        shippedFiles,
        svgProse;
export 'src/check/rules/project_identity.dart'
    show
        IdentityFinding,
        ProjectIdEntry,
        ProjectIdRule,
        ProjectIdUniqueRule,
        identityFindings,
        ownIdentityFindings,
        questKeys,
        sharedIdentityFindings;
export 'src/check/rules/fork_rules.dart'
    show
        ForkEntry,
        ForkNamesRule,
        ForkPinsRule,
        GithubResolver,
        PubspecDependency,
        askGithub,
        forkPinFindings,
        githubRepository,
        pubspecDependencies,
        scopeRepos;
export 'src/check/rules/build_file_rules.dart'
    show
        BuildFileSchemaRule,
        BuildMasterSchemaRule,
        buildFileFindings,
        schemaLine;
export 'src/check/rules/test_roots_rule.dart'
    show
        CloneRootRule,
        cloneRootFindings,
        defaultCloneRootPackages,
        stripDartComments;
export 'src/check/rules/retired_references_rule.dart'
    show
        RetiredBuildReferencesRule,
        RetiredFamily,
        retiredFamilies,
        retiredReferences;
export 'src/check/rules/version_stamp_rule.dart' show VersionStampRule;
export 'src/check/rules/quest_record_rules.dart'
    show
        QuestRecordsRule,
        QuestShortDescriptionsRule,
        datedSections,
        namedIds,
        questRecordGaps,
        repositoriesLine,
        repositoryNames,
        todoBaseId;
export 'src/check/rules/todo_rules.dart'
    show
        TodoBlocksRule,
        TodoModelSchemaRule,
        additiveOptionalFields,
        dartPatternConstant,
        enumWires,
        itemFields,
        schemaTodoIdPattern,
        todoModelFindings;
export 'src/check/rules/lock_rules.dart'
    show
        LocksCurrentRule,
        LocksPathRule,
        LocksSdkRule,
        LocksTrackedRule,
        SdkLockFinding,
        sdkLockFindings;
export 'src/check/rules/markdown_lint_rule.dart'
    show
        MarkdownLintRule,
        defaultMarkdownlintVersion,
        markdownlintCommand,
        markdownlintInstallDir,
        parseMarkdownlintLine;
export 'src/check/rules/rule_process.dart' show dartNatures;
export 'src/check/rules/artifact_rules.dart'
    show
        DocsRunnerOutputRule,
        MachinePathsRule,
        TrackedGeneratedRule,
        machinePaths,
        runnerOutputReason,
        trackedGeneratedReason;
export 'src/check/rules/docspecs_rule.dart'
    show DocSpecsRule, docspecDeclaration, docspecSchemaFile;
export 'src/check/rules/json_schema_rule.dart'
    show JsonSchemaRule, namedSchema, readDocument, yamlLine;
export 'src/check/rules/table_paths_rule.dart' show TablePathsRule;
export 'src/check/rules/code_pattern_rules.dart'
    show
        AnalyzerExcludesRule,
        ForbiddenPattern,
        ForbiddenPatternsRule,
        analyzerExcludes,
        analyzerGlob,
        blankCommentsAndStrings;
export 'src/check/rules/generator_skew_rule.dart'
    show
        GeneratorSkewRule,
        bridgeConsumers,
        bridgeWriters,
        compareGeneratorVersions,
        generatorSkew,
        resolvedGenerator;
export 'src/check/rules/tracked_files.dart'
    show gitTrackedFiles, readTrackedText;
export 'src/check/markdown.dart'
    show
        MarkdownCodeBlock,
        MarkdownHeading,
        MarkdownLink,
        MarkdownOutline,
        markdownAnchor;
export 'src/check/snapshot.dart' show HashCache, ScopeSnapshot, listScopeFiles;
export 'src/check/verdict_cache.dart'
    show CachedVerdict, VerdictCache, verdictCacheFolder, verdictKey;
export 'src/config/checks_config.dart'
    show
        CheckException,
        CheckSeverity,
        ChecksConfig,
        ConfigProblem,
        ScriptRuleDeclaration,
        ToolRuleDeclaration;
export 'src/config/config_edit.dart'
    show
        ConfigEditException,
        ConfigEditOp,
        ConfigEditResult,
        configFileKindOf,
        configSchemaOf,
        editConfigFile,
        parseConfigValue,
        parsePointer;
export 'src/config/config_editor.dart' show ConfigEditor;
export 'src/config/schema_files.dart'
    show
        SchemaFileResult,
        buildkitSchemaDocuments,
        buildkitSchemaFolder,
        renderSchema,
        writeSchemaFiles;
export 'src/config/project_tools.dart'
    show ProjectTool, toolNamePattern, toolsKey;
export 'src/config/bundle_native_config.dart'
    show
        BundleNativeConfig,
        BundleNativeFile,
        bundleIdentifierPattern,
        bundleNativeKey;
export 'src/config/package_release_config.dart'
    show
        DebPackage,
        MacosPackage,
        MsixPackage,
        PackageConfig,
        PackageCopy,
        ReleaseEntry,
        VsixPackage,
        packageKey,
        packageKinds,
        releaseKey,
        releaseKinds;
export 'src/config/profiles_config.dart'
    show
        ApplicationConfig,
        BenchEntry,
        BuildProfile,
        RunProfile,
        applicationKey,
        applicationPlatforms,
        benchKey,
        buildProfilesKey,
        runConfigurations,
        runProfilesKey;
export 'src/config/regenerate_config.dart'
    show
        RegenerateEntry,
        regenerateGlobError,
        regenerateKey,
        regenerateKinds,
        siblingBase;
export 'src/config/test_families.dart'
    show
        CompanionApp,
        CompanionStage,
        ConformanceConfig,
        ExampleEntry,
        ExamplesConfig,
        FamilyCommand,
        GoldenConfig,
        GoldenWriter,
        MemcheckTarget,
        PlatformTarget,
        conformanceKey,
        defaultCompanionLogs,
        defaultCompanionRunId,
        defaultDriveCommand,
        defaultFileTimeout,
        defaultIdleTimeout,
        examplesKey,
        goldenKey,
        leakCheckers,
        platformSystems,
        stageTimes;
export 'src/config/test_profiles.dart'
    show
        ComposeService,
        ImageService,
        PathSetting,
        ServiceReadiness,
        TestProfile,
        TestService,
        defaultReadyTimeout,
        parseDuration,
        profileNamePattern,
        testProfilesKey;
export 'src/config/schema_node.dart' show SchemaDocument, SchemaNode;
export 'src/config/schema_validator.dart'
    show SchemaViolation, plainJson, pointerSegment, validateSchema;
export 'src/config/schemas/buildkit_master_schema.dart'
    show buildkitMasterSchema;
export 'src/config/schemas/buildkit_schema.dart' show buildkitSchema;
export 'src/config/schemas/deploy_units_schema.dart'
    show deployKey, deployUnitFormats, deployUnitPlatforms;
export 'src/config/schemas/model_schema.dart' show buildkitModelSchema;
export 'src/config/schemas/checks_schema.dart'
    show checksKey, ruleIdPattern, scopesKey;
export 'src/config/typed_config.dart'
    show
        ConfigOrigin,
        NavigationConfig,
        NavigationSettings,
        ProjectConfig,
        RepositoryScope,
        RuleSettings,
        Setting,
        WorkspaceConfig,
        schemaDefault;
export 'src/locks/applications.dart';
export 'src/locks/lock_currency.dart';
export 'src/locks/lock_repair.dart';
export 'src/locks/path_entries.dart';
export 'src/locks/pub_dev.dart';
export 'src/locks/pub_lock.dart';
export 'src/model/config_file.dart'
    show
        ConfigFile,
        ConfigFileKind,
        kMasterConfigFile,
        kProjectConfigFile,
        schemaRefOf;
export 'src/model/discovery.dart'
    show ModelRoot, findModelRoot, kProjectFileNames, kTomRootFile;
export 'src/model/discovery_problem.dart'
    show DiscoveryProblem, DiscoveryProblemCode;
export 'src/model/model_json.dart' show modelJsonFormatVersion, modelToJson;
export 'src/model/build_artefacts.dart';
export 'src/model/generated_kinds.dart';
export 'src/model/layout.dart'
    show Project, Repository, TomRoot, WorkspaceFolder, Worktree, WorktreeKind;
export 'src/model/paths.dart' show ModelPaths;
export 'src/stats/script_stats.dart';
export 'src/tools/tool_cache.dart'
    show CompiledTool, ToolCache, ToolCacheException, toolCacheFolder;
export 'src/tools/tool_rules.dart' show ToolRule, toolRulesOf;
export 'src/model/workspace_model.dart'
    show WorkspaceModel, WorkspaceModelException;
