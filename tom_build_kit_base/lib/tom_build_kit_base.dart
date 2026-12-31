/// The BKOM of the Tom build tools: the workspace as buildkit sees it — the
/// Tom root, its repositories and projects with their natures, discovered with
/// the configuration files they hold — and the typed build-file configuration
/// (`buildkit.yaml`, `buildkit_master.yaml`) with its schema declarations and
/// editor, the application locks and the tool cache.
///
/// Hand-written, beside the generated object models: buildkit works on the
/// workspace and keeps its own share of the workspace model, which the WSOM of
/// `tom_aibuild_base` extends.
library;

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
        schemaRefOf,
        yamlMapOf;
export 'src/model/discovery.dart'
    show
        ModelRoot,
        findModelRoot,
        kProjectFileNames,
        kTomRootFile,
        manifestProblems,
        projectFilesIn,
        repositoriesOf,
        tomRootDefaults,
        traverseProjects;
export 'src/model/discovery_problem.dart'
    show DiscoveryProblem, DiscoveryProblemCode;
export 'src/model/layout.dart'
    show Project, Repository, TomRoot, WorkspaceFolder, Worktree, WorktreeKind;
export 'src/model/paths.dart' show ModelPaths;
export 'src/model/project_identity.dart'
    show
        IdentityFinding,
        ProjectIdEntry,
        identityFindings,
        ownIdentityFindings,
        sharedIdentityFindings;
export 'src/model/wsom_files.dart'
    show WsomRead, readAiWorkspace, readReposFile, readTomRootFile;
export 'src/model/workspace_model.dart'
    show WorkspaceModel, WorkspaceModelException;
export 'src/tools/tool_cache.dart'
    show CompiledTool, ToolCache, ToolCacheException, toolCacheFolder;
